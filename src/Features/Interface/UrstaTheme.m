#import "UrstaTheme.h"

#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>

#import "SPKStrings.h"
#import "../../App/SPKStabilityGuard.h"
#import "../../Shared/Account/SPKAccountManager.h"
#import "../../Utils.h"

NSString *const kUrstaThemeEnabledKey = @"ursta_theme_enabled";
NSString *const kUrstaThemePresetKey = @"ursta_theme_preset";
NSString *const kUrstaThemeGradientKey = @"ursta_theme_gradient";
NSString *const kUrstaThemeChatKey = @"ursta_theme_chat";
NSNotificationName const UrstaThemeDidChangeNotification = @"UrstaThemeDidChangeNotification";

// MARK: - Presets
//
// Each preset is a primary/secondary pair. The primary becomes the accent
// tint (window, tab bar selection, navigation/tool bars, tab-bar buttons);
// the secondary is used for the tab bar's unselected items, giving the
// two-tone feel of a gradient. The optional purple gradient background
// (below) paints only well-known UIKit surfaces -- window, root view, and
// UITableView/UICollectionView backgrounds -- never guessed private
// Instagram view structure, so opaque Instagram cells/headers still cover
// it where Instagram paints its own background.

typedef struct {
    const char *identifier;
    const char *titleKey;
    CGFloat primaryRed, primaryGreen, primaryBlue;
    CGFloat secondaryRed, secondaryGreen, secondaryBlue;
} UrstaThemePreset;

static const UrstaThemePreset kUrstaThemePresets[] = {
    {"sunset", "URSTA_THEME_PRESET_SUNSET", 0.882, 0.188, 0.424, 0.969, 0.467, 0.216},
    {"ocean", "URSTA_THEME_PRESET_OCEAN", 0.000, 0.584, 0.965, 0.000, 0.776, 1.000},
    {"violet", "URSTA_THEME_PRESET_VIOLET", 0.486, 0.227, 0.929, 0.925, 0.282, 0.600},
    {"emerald", "URSTA_THEME_PRESET_EMERALD", 0.020, 0.588, 0.412, 0.204, 0.827, 0.600},
    {"crimson", "URSTA_THEME_PRESET_CRIMSON", 0.882, 0.114, 0.282, 0.984, 0.443, 0.522},
    {"amber", "URSTA_THEME_PRESET_AMBER", 0.851, 0.467, 0.024, 0.984, 0.749, 0.141},
};
static const NSUInteger kUrstaThemePresetCount = sizeof(kUrstaThemePresets) / sizeof(kUrstaThemePresets[0]);

static const UrstaThemePreset *UrstaThemeCurrentPreset(void) {
    NSString *identifier = [SPKUtils getStringPref:kUrstaThemePresetKey];
    for (NSUInteger i = 0; i < kUrstaThemePresetCount; i++) {
        if ([identifier isEqualToString:@(kUrstaThemePresets[i].identifier)]) {
            return &kUrstaThemePresets[i];
        }
    }
    // Unset or unknown (e.g. a preset removed in a later build): first preset.
    return &kUrstaThemePresets[0];
}

static UIColor *UrstaThemePrimaryColor(const UrstaThemePreset *preset) {
    return [UIColor colorWithRed:preset->primaryRed green:preset->primaryGreen blue:preset->primaryBlue alpha:1.0];
}

static UIColor *UrstaThemeSecondaryColor(const UrstaThemePreset *preset) {
    return [UIColor colorWithRed:preset->secondaryRed green:preset->secondaryGreen blue:preset->secondaryBlue alpha:1.0];
}

// MARK: - Settings menu

// Two-tone dot so the picker shows the pair, not just a name.
static UIImage *UrstaThemePresetDotImage(const UrstaThemePreset *preset) {
    CGSize size = CGSizeMake(18.0, 18.0);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGRect rect = CGRectMake(1.0, 1.0, size.width - 2.0, size.height - 2.0);
        UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:rect];
        [circle addClip];
        [UrstaThemePrimaryColor(preset) setFill];
        UIRectFill(CGRectMake(0.0, 0.0, size.width / 2.0, size.height));
        [UrstaThemeSecondaryColor(preset) setFill];
        UIRectFill(CGRectMake(size.width / 2.0, 0.0, size.width / 2.0, size.height));
        (void)context;
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

UIMenu *UrstaThemePresetMenu(void) {
    NSMutableArray<UIMenuElement *> *children = [NSMutableArray arrayWithCapacity:kUrstaThemePresetCount];
    for (NSUInteger i = 0; i < kUrstaThemePresetCount; i++) {
        const UrstaThemePreset *preset = &kUrstaThemePresets[i];
        // Same property-list contract as SPKMenuCommand in
        // SPKTopicSettingsSupport: menuChanged: persists value under
        // defaultsKey (per-account effective key) and the menu rebuild marks
        // the saved value with a checkmark + button title.
        [children addObject:[UICommand commandWithTitle:SPKL(@(preset->titleKey))
                                                  image:UrstaThemePresetDotImage(preset)
                                                 action:@selector(menuChanged:)
                                           propertyList:@{
                                               @"defaultsKey" : kUrstaThemePresetKey,
                                               @"value" : @(preset->identifier),
                                           }]];
    }
    return [UIMenu menuWithChildren:children];
}

// MARK: - Apply / revert
//
// Every view we tint gets an associated state dictionary holding the tint it
// had before the theme first touched it and the tint we last applied. The
// original is captured only once, so switching presets never "restores" to a
// previous accent. On revert we only write the original back if the view
// still shows our applied color — if Instagram recolored it meanwhile (dark
// mode flip, selection change), its newer color wins and we leave it alone.

static const void *kUrstaThemeStateKey = &kUrstaThemeStateKey;
static NSString *const kUrstaThemeOriginalTint = @"originalTint";
static NSString *const kUrstaThemeAppliedTint = @"appliedTint";
static NSString *const kUrstaThemeOriginalUnselectedTint = @"originalUnselectedTint";
static NSString *const kUrstaThemeAppliedUnselectedTint = @"appliedUnselectedTint";
static NSString *const kUrstaThemeOriginalBackground = @"originalBackground";
static NSString *const kUrstaThemeGradientLayer = @"gradientLayer";
static NSString *const kUrstaThemeOriginalBackgroundView = @"originalBackgroundView";
static NSString *const kUrstaThemeAppliedBackgroundView = @"appliedBackgroundView";
static NSString *const kUrstaThemeGradientScope = @"gradientScope";

// Which option put a gradient on a view, so turning one option off removes
// exactly its gradients and leaves the other's alone.
enum {
    UrstaThemeGradientScopeMain = 1 << 0,
    UrstaThemeGradientScopeChat = 1 << 1,
};

// Weak: views Instagram discards drop out on their own.
static NSHashTable<UIView *> *UrstaThemeTintedViews(void) {
    static NSHashTable<UIView *> *views;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        views = [NSHashTable weakObjectsHashTable];
    });
    return views;
}

static NSMutableDictionary *UrstaThemeStateForView(UIView *view, BOOL create) {
    NSMutableDictionary *state = objc_getAssociatedObject(view, kUrstaThemeStateKey);
    if (!state && create) {
        state = [NSMutableDictionary dictionary];
        state[kUrstaThemeOriginalTint] = view.tintColor ?: (id)[NSNull null];
        if ([view isKindOfClass:[UITabBar class]]) {
            state[kUrstaThemeOriginalUnselectedTint] = ((UITabBar *)view).unselectedItemTintColor ?: (id)[NSNull null];
        }
        objc_setAssociatedObject(view, kUrstaThemeStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [UrstaThemeTintedViews() addObject:view];
    }
    return state;
}

static void UrstaThemeTintView(UIView *view, UIColor *primary, UIColor *secondary) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, YES);
    state[kUrstaThemeAppliedTint] = primary;
    view.tintColor = primary;
    if ([view isKindOfClass:[UITabBar class]]) {
        state[kUrstaThemeAppliedUnselectedTint] = secondary;
        ((UITabBar *)view).unselectedItemTintColor = secondary;
    }
}

// MARK: - Purple gradient background
//
// A CAGradientLayer inserted behind everything the view already draws
// (sublayer 0), or -- for UITableView/UICollectionView, whose layer scrolls
// with the content -- inside a container installed as the view's
// backgroundView, which UIKit keeps fixed behind the cells. The view's own
// backgroundColor is cleared so the gradient shows through, and the exact
// original backgroundColor/backgroundView are recorded and restored on
// removal, but only if the view still shows what we applied (Instagram may
// have repainted meanwhile; its newer value wins).

static CAGradientLayer *UrstaThemePurpleGradientLayer(void) {
    CAGradientLayer *layer = [CAGradientLayer layer];
    layer.name = @"ursta.theme.gradient";
    layer.colors = @[
        (__bridge id)[UIColor colorWithRed:0.165 green:0.039 blue:0.369 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.486 green:0.227 blue:0.929 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithRed:0.576 green:0.145 blue:0.757 alpha:1.0].CGColor,
    ];
    layer.locations = @[ @0.0, @0.55, @1.0 ];
    layer.startPoint = CGPointMake(0.0, 0.0);
    layer.endPoint = CGPointMake(1.0, 1.0);
    layer.autoresizingMask = 18; // kCALayerWidthSizable | kCALayerHeightSizable
    return layer;
}

static BOOL UrstaThemeIsScrollSurface(UIView *view) {
    return [view isKindOfClass:[UITableView class]] || [view isKindOfClass:[UICollectionView class]];
}

static void UrstaThemeApplyGradient(UIView *view, NSUInteger scope) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, YES);
    state[kUrstaThemeGradientScope] = @(scope);
    if (!state[kUrstaThemeOriginalBackground]) {
        state[kUrstaThemeOriginalBackground] = view.backgroundColor ?: (id)[NSNull null];
    }
    CAGradientLayer *layer = state[kUrstaThemeGradientLayer];
    if (!layer) {
        layer = UrstaThemePurpleGradientLayer();
        state[kUrstaThemeGradientLayer] = layer;
        if (UrstaThemeIsScrollSurface(view)) {
            UIView *container = [[UIView alloc] initWithFrame:view.bounds];
            container.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            container.userInteractionEnabled = NO;
            layer.frame = container.bounds;
            [container.layer addSublayer:layer];
            if ([view isKindOfClass:[UITableView class]]) {
                UITableView *table = (UITableView *)view;
                state[kUrstaThemeOriginalBackgroundView] = table.backgroundView ?: (id)[NSNull null];
                state[kUrstaThemeAppliedBackgroundView] = container;
                table.backgroundView = container;
            } else {
                UICollectionView *collection = (UICollectionView *)view;
                state[kUrstaThemeOriginalBackgroundView] = collection.backgroundView ?: (id)[NSNull null];
                state[kUrstaThemeAppliedBackgroundView] = container;
                collection.backgroundView = container;
            }
        } else {
            layer.frame = view.bounds;
            [view.layer insertSublayer:layer atIndex:0];
        }
    } else if (!UrstaThemeIsScrollSurface(view)) {
        layer.frame = view.bounds;
    }
    view.backgroundColor = [UIColor clearColor];
}

static void UrstaThemeRemoveGradient(UIView *view) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
    CAGradientLayer *layer = state[kUrstaThemeGradientLayer];
    if (!layer) {
        return;
    }
    [layer removeFromSuperlayer];
    UIView *appliedBackgroundView = state[kUrstaThemeAppliedBackgroundView];
    if (appliedBackgroundView) {
        id original = state[kUrstaThemeOriginalBackgroundView];
        UIView *restore = [original isKindOfClass:[UIView class]] ? original : nil;
        if ([view isKindOfClass:[UITableView class]] &&
            ((UITableView *)view).backgroundView == appliedBackgroundView) {
            ((UITableView *)view).backgroundView = restore;
        } else if ([view isKindOfClass:[UICollectionView class]] &&
                   ((UICollectionView *)view).backgroundView == appliedBackgroundView) {
            ((UICollectionView *)view).backgroundView = restore;
        }
    }
    if (!view.backgroundColor || [view.backgroundColor isEqual:[UIColor clearColor]]) {
        id original = state[kUrstaThemeOriginalBackground];
        view.backgroundColor = [original isKindOfClass:[UIColor class]] ? original : nil;
    }
    [state removeObjectForKey:kUrstaThemeGradientLayer];
    [state removeObjectForKey:kUrstaThemeOriginalBackground];
    [state removeObjectForKey:kUrstaThemeOriginalBackgroundView];
    [state removeObjectForKey:kUrstaThemeAppliedBackgroundView];
    [state removeObjectForKey:kUrstaThemeGradientScope];
}

static void UrstaThemeRestoreView(UIView *view) {
    UrstaThemeRemoveGradient(view);
    NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
    if (!state) {
        return;
    }
    UIColor *applied = state[kUrstaThemeAppliedTint];
    if (!applied || [view.tintColor isEqual:applied]) {
        id original = state[kUrstaThemeOriginalTint];
        view.tintColor = [original isKindOfClass:[UIColor class]] ? original : nil;
    }
    if ([view isKindOfClass:[UITabBar class]]) {
        UITabBar *tabBar = (UITabBar *)view;
        UIColor *appliedUnselected = state[kUrstaThemeAppliedUnselectedTint];
        if (!appliedUnselected || [tabBar.unselectedItemTintColor isEqual:appliedUnselected]) {
            id original = state[kUrstaThemeOriginalUnselectedTint];
            tabBar.unselectedItemTintColor = [original isKindOfClass:[UIColor class]] ? original : nil;
        }
    }
    objc_setAssociatedObject(view, kUrstaThemeStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void UrstaThemeRevertAll(void) {
    NSHashTable<UIView *> *views = UrstaThemeTintedViews();
    for (UIView *view in views.allObjects) {
        UrstaThemeRestoreView(view);
    }
    [views removeAllObjects];
}

// The DM thread controller class is already relied on elsewhere in the
// tweak (MessageSeenButtons hooks IGDirectThreadViewController), so using
// it to recognise a chat surface guesses nothing new. Resolved by name and
// nil-checked: if it disappears, the chat theme simply does not apply.
static BOOL UrstaThemeViewIsInThread(UIView *view, Class threadClass) {
    if (!threadClass) {
        return NO;
    }
    UIViewController *nearest = [SPKUtils nearestViewControllerForView:view];
    return [nearest isKindOfClass:threadClass];
}

static BOOL UrstaThemeViewIsThreadRoot(UIView *view, Class threadClass) {
    if (!threadClass) {
        return NO;
    }
    // A view controller's own view has the controller as next responder.
    UIResponder *responder = view.nextResponder;
    return [responder isKindOfClass:threadClass] &&
           ((UIViewController *)responder).view == view;
}

// Our own settings surfaces stay unpainted so they remain readable.
static BOOL UrstaThemeViewIsOwnSettings(UIView *view) {
    UIViewController *nearest = [SPKUtils nearestViewControllerForView:view];
    return [NSStringFromClass([nearest class]) hasPrefix:@"SPK"];
}

// Iterative walk (feed hierarchies are deep). Only the window itself and
// known UIKit bars / Instagram's tab-bar buttons are tinted; everything else
// inherits the window tint where Instagram left its own tint unset. The
// gradient, when on, additionally paints the window, the root view and
// table/collection backgrounds; the chat theme paints the DM thread's root
// view and its table/collection backgrounds and tints the thread/composer.
static void UrstaThemeApplyToWindow(UIWindow *window, UIColor *primary, UIColor *secondary,
                                    Class tabButtonClass, Class threadClass, Class composerClass,
                                    BOOL gradientOn, BOOL chatOn) {
    UrstaThemeTintView(window, primary, secondary);
    if (gradientOn) {
        UrstaThemeApplyGradient(window, UrstaThemeGradientScopeMain);
    } else {
        UrstaThemeRemoveGradient(window);
    }
    UIView *rootView = window.rootViewController.view;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
    while (stack.count > 0) {
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        if (view != window) {
            BOOL isThreadRoot = chatOn && UrstaThemeViewIsThreadRoot(view, threadClass);
            if ([view isKindOfClass:[UITabBar class]] ||
                [view isKindOfClass:[UINavigationBar class]] ||
                [view isKindOfClass:[UIToolbar class]] ||
                (tabButtonClass && [view isKindOfClass:tabButtonClass]) ||
                isThreadRoot ||
                (chatOn && composerClass && [view isKindOfClass:composerClass] &&
                 UrstaThemeViewIsInThread(view, threadClass))) {
                UrstaThemeTintView(view, primary, secondary);
            }
            BOOL isScrollSurface = UrstaThemeIsScrollSurface(view);
            if (view == rootView || isScrollSurface || isThreadRoot) {
                BOOL inThread = isThreadRoot ||
                                (isScrollSurface && UrstaThemeViewIsInThread(view, threadClass));
                NSUInteger scope = 0;
                if (view == rootView || isScrollSurface) {
                    scope |= UrstaThemeGradientScopeMain;
                }
                if (inThread) {
                    scope |= UrstaThemeGradientScopeChat;
                }
                BOOL desired = ((gradientOn && (scope & UrstaThemeGradientScopeMain)) ||
                                (chatOn && (scope & UrstaThemeGradientScopeChat))) &&
                               !UrstaThemeViewIsOwnSettings(view);
                if (desired) {
                    UrstaThemeApplyGradient(view, scope);
                } else {
                    UrstaThemeRemoveGradient(view);
                }
            }
        }
        [stack addObjectsFromArray:view.subviews];
    }
}

static void UrstaThemeApplyOnMainQueue(void) {
    // getBoolPref already honors the master "disable all" overlay via the
    // registered default (NO); safe-startup mode is checked explicitly.
    if (![SPKUtils getBoolPref:kUrstaThemeEnabledKey] || SPKStabilityGuardIsSafeStartupMode()) {
        UrstaThemeRevertAll();
        return;
    }
    const UrstaThemePreset *preset = UrstaThemeCurrentPreset();
    UIColor *primary = UrstaThemePrimaryColor(preset);
    UIColor *secondary = UrstaThemeSecondaryColor(preset);
    BOOL gradientOn = [SPKUtils getBoolPref:kUrstaThemeGradientKey];
    BOOL chatOn = [SPKUtils getBoolPref:kUrstaThemeChatKey];
    // Gradients on views no longer in a window (discarded screens) cannot be
    // reached by the walk; drop the ones whose option just turned off.
    for (UIView *view in UrstaThemeTintedViews().allObjects) {
        NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
        if (!state[kUrstaThemeGradientLayer]) {
            continue;
        }
        NSUInteger scope = [state[kUrstaThemeGradientScope] unsignedIntegerValue];
        BOOL keep = (gradientOn && (scope & UrstaThemeGradientScopeMain)) ||
                    (chatOn && (scope & UrstaThemeGradientScopeChat));
        if (!keep) {
            UrstaThemeRemoveGradient(view);
        }
    }
    // Resolved by name and nil-checked: if a future Instagram renames the
    // classes, tab buttons fall back to inheriting the window tint and the
    // chat theme does not apply.
    Class tabButtonClass = objc_getClass("IGTabBarButton");
    Class threadClass = NSClassFromString(@"IGDirectThreadViewController");
    Class composerClass = objc_getClass("IGDirectComposer");
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            UrstaThemeApplyToWindow(window, primary, secondary, tabButtonClass,
                                    threadClass, composerClass, gradientOn, chatOn);
        }
    }
    SPKLog(@"UrstaTheme", @"Applied preset %s gradient=%d chat=%d",
           preset->identifier, gradientOn, chatOn);
}

void UrstaThemeApply(void) {
    if ([NSThread isMainThread]) {
        UrstaThemeApplyOnMainQueue();
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            UrstaThemeApplyOnMainQueue();
        });
    }
}

void SPKInstallUrstaThemeHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        // No swizzling: re-apply on the moments new windows/bars can appear
        // or the effective preference can change. New bars pushed between
        // applies still inherit the window tint.
        for (NSNotificationName name in @[
                 UrstaThemeDidChangeNotification,
                 UIApplicationDidBecomeActiveNotification,
                 UIWindowDidBecomeVisibleNotification,
                 SPKAccountDidChangeNotification,
             ]) {
            [center addObserverForName:name
                                object:nil
                                 queue:[NSOperationQueue mainQueue]
                            usingBlock:^(__unused NSNotification *note) {
                                UrstaThemeApplyOnMainQueue();
                            }];
        }
        UrstaThemeApplyOnMainQueue();
    });
}
