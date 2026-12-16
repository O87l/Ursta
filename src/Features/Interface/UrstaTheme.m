#import "UrstaTheme.h"

#import <objc/runtime.h>
#import <string.h>
#import <QuartzCore/QuartzCore.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import "SPKStrings.h"
#import "../../App/SPKStabilityGuard.h"
#import "../../Shared/Account/SPKAccountManager.h"
#import "../../Utils.h"

NSString *const kUrstaThemeEnabledKey = @"ursta_theme_enabled";
NSString *const kUrstaThemePresetKey = @"ursta_theme_preset";
NSString *const kUrstaThemeGradientKey = @"ursta_theme_gradient";
NSString *const kUrstaThemeChatKey = @"ursta_theme_chat";
NSString *const kUrstaThemeBackgroundDimKey = @"ursta_theme_bg_dim";
NSNotificationName const UrstaThemeDidChangeNotification = @"UrstaThemeDidChangeNotification";

// MARK: - Presets
//
// Each preset is a primary/secondary pair. The primary becomes the accent
// tint (window, tab bar selection, navigation/tool bars, tab-bar buttons);
// the secondary is used for the tab bar's unselected items, giving the
// two-tone feel of a gradient. The optional purple gradient background
// (below) paints only well-known UIKit surfaces -- the root view and
// UITableView/UICollectionView backgrounds, never the window itself and
// never guessed private Instagram view structure -- so opaque Instagram
// cells/headers still cover it where Instagram paints its own background.
// While the gradient is on, the bars switch to a purple background with
// white/lavender items so text and icons stay readable on the purple.

typedef struct {
    const char *identifier;
    const char *titleKey;
    CGFloat primaryRed, primaryGreen, primaryBlue;
    CGFloat secondaryRed, secondaryGreen, secondaryBlue;
    // Background gradient stops (top, middle, bottom), dark enough for
    // white text. This is the ONLY background paint: it lives behind
    // content (see container below), never on surfaces or cells.
    CGFloat topRed, topGreen, topBlue;
    CGFloat midRed, midGreen, midBlue;
    CGFloat bottomRed, bottomGreen, bottomBlue;
} UrstaThemePreset;

static const UrstaThemePreset kUrstaThemePresets[] = {
    {"purple", "URSTA_THEME_PRESET_PURPLE", 0.518, 0.230, 0.920, 0.917, 0.441, 0.980, 0.066, 0.019, 0.130, 0.212, 0.073, 0.405, 0.516, 0.162, 0.864},
    {"violet", "URSTA_THEME_PRESET_VIOLET", 0.748, 0.230, 0.920, 0.980, 0.441, 0.863, 0.102, 0.019, 0.130, 0.322, 0.073, 0.405, 0.707, 0.162, 0.864},
    {"lavender", "URSTA_THEME_PRESET_LAVENDER", 0.403, 0.230, 0.920, 0.827, 0.441, 0.980, 0.047, 0.019, 0.130, 0.155, 0.073, 0.405, 0.420, 0.162, 0.864},
    {"indigo", "URSTA_THEME_PRESET_INDIGO", 0.230, 0.230, 0.920, 0.693, 0.441, 0.980, 0.019, 0.019, 0.130, 0.073, 0.073, 0.405, 0.277, 0.162, 0.864},
    {"navy", "URSTA_THEME_PRESET_NAVY", 0.230, 0.437, 0.920, 0.531, 0.441, 0.980, 0.015, 0.041, 0.100, 0.056, 0.133, 0.313, 0.131, 0.178, 0.702},
    {"ocean", "URSTA_THEME_PRESET_OCEAN", 0.230, 0.633, 0.920, 0.441, 0.504, 0.980, 0.019, 0.084, 0.130, 0.073, 0.267, 0.405, 0.162, 0.382, 0.864},
    {"sky", "URSTA_THEME_PRESET_SKY", 0.230, 0.782, 0.920, 0.441, 0.621, 0.980, 0.019, 0.108, 0.130, 0.073, 0.339, 0.405, 0.162, 0.506, 0.864},
    {"teal", "URSTA_THEME_PRESET_TEAL", 0.230, 0.920, 0.897, 0.441, 0.746, 0.980, 0.019, 0.130, 0.127, 0.073, 0.405, 0.394, 0.162, 0.641, 0.864},
    {"mint", "URSTA_THEME_PRESET_MINT", 0.230, 0.920, 0.690, 0.441, 0.908, 0.980, 0.019, 0.130, 0.093, 0.073, 0.405, 0.294, 0.162, 0.864, 0.659},
    {"emerald", "URSTA_THEME_PRESET_EMERALD", 0.230, 0.920, 0.518, 0.441, 0.980, 0.917, 0.019, 0.130, 0.066, 0.073, 0.405, 0.212, 0.162, 0.864, 0.516},
    {"forest", "URSTA_THEME_PRESET_FOREST", 0.230, 0.920, 0.322, 0.441, 0.980, 0.764, 0.015, 0.100, 0.026, 0.056, 0.313, 0.090, 0.131, 0.702, 0.287},
    {"lime", "URSTA_THEME_PRESET_LIME", 0.552, 0.920, 0.230, 0.441, 0.980, 0.441, 0.071, 0.130, 0.019, 0.228, 0.405, 0.073, 0.315, 0.864, 0.162},
    {"olive", "URSTA_THEME_PRESET_OLIVE", 0.828, 0.920, 0.230, 0.657, 0.980, 0.441, 0.116, 0.130, 0.019, 0.361, 0.405, 0.073, 0.545, 0.864, 0.162},
    {"gold", "URSTA_THEME_PRESET_GOLD", 0.920, 0.759, 0.230, 0.854, 0.980, 0.441, 0.100, 0.080, 0.015, 0.313, 0.253, 0.056, 0.702, 0.582, 0.131},
    {"amber", "URSTA_THEME_PRESET_AMBER", 0.920, 0.621, 0.230, 0.962, 0.980, 0.441, 0.130, 0.082, 0.019, 0.405, 0.261, 0.073, 0.864, 0.603, 0.162},
    {"sunset", "URSTA_THEME_PRESET_SUNSET", 0.920, 0.460, 0.230, 0.980, 0.872, 0.441, 0.130, 0.057, 0.019, 0.405, 0.183, 0.073, 0.864, 0.468, 0.162},
    {"coral", "URSTA_THEME_PRESET_CORAL", 0.920, 0.322, 0.230, 0.980, 0.764, 0.441, 0.130, 0.034, 0.019, 0.405, 0.117, 0.073, 0.864, 0.353, 0.162},
    {"crimson", "URSTA_THEME_PRESET_CRIMSON", 0.920, 0.230, 0.403, 0.980, 0.558, 0.441, 0.130, 0.019, 0.047, 0.405, 0.073, 0.155, 0.864, 0.162, 0.191},
    {"pink", "URSTA_THEME_PRESET_PINK", 0.920, 0.230, 0.632, 0.980, 0.441, 0.504, 0.130, 0.019, 0.084, 0.405, 0.073, 0.267, 0.864, 0.162, 0.382},
    {"magenta", "URSTA_THEME_PRESET_MAGENTA", 0.920, 0.230, 0.863, 0.980, 0.441, 0.684, 0.130, 0.019, 0.121, 0.405, 0.073, 0.377, 0.864, 0.162, 0.574},
    {"custom", "URSTA_THEME_PRESET_CUSTOM", 0.486, 0.227, 0.929, 0.753, 0.518, 0.988, 0.051, 0.010, 0.100, 0.166, 0.036, 0.325, 0.333, 0.090, 0.689},
};
static const NSUInteger kUrstaThemePresetCount = sizeof(kUrstaThemePresets) / sizeof(kUrstaThemePresets[0]);

static const UrstaThemePreset *UrstaThemeCurrentPreset(void) {
    NSString *identifier = [SPKUtils getStringPref:kUrstaThemePresetKey];
    if ([SPKUtils getBoolPref:@"ursta_theme_daynight_auto"]) {
        BOOL dark = UIScreen.mainScreen.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
        NSString *autoID = [SPKUtils getStringPref:dark ? @"ursta_theme_night_preset" : @"ursta_theme_day_preset"];
        if (autoID.length)
            identifier = autoID;
    }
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

// MARK: - Dedicated theme page API

static UIImage *UrstaThemePresetSwatchImage(const UrstaThemePreset *preset) {
    CGSize size = CGSizeMake(44.0, 30.0);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGRect rect = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
        UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:7.0];
        [clip addClip];
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        NSArray *colors = @[
            (__bridge id)[UIColor colorWithRed:preset->topRed green:preset->topGreen blue:preset->topBlue alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:preset->midRed green:preset->midGreen blue:preset->midBlue alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:preset->bottomRed green:preset->bottomGreen blue:preset->bottomBlue alpha:1.0].CGColor,
        ];
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, (const CGFloat[]){0.0, 0.42, 1.0});
        CGContextDrawLinearGradient(context.CGContext, gradient,
                                    CGPointMake(0, 0), CGPointMake(size.width, size.height), 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
        [UrstaThemePrimaryColor(preset) setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(size.width - 14.0, size.height - 14.0, 9.0, 9.0)] fill];
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

NSArray<NSDictionary *> *UrstaThemePresetInfos(void) {
    NSMutableArray *infos = [NSMutableArray arrayWithCapacity:kUrstaThemePresetCount];
    for (NSUInteger i = 0; i < kUrstaThemePresetCount; i++) {
        const UrstaThemePreset *preset = &kUrstaThemePresets[i];
        [infos addObject:@{
            @"identifier" : @(preset->identifier),
            @"title" : SPKL(@(preset->titleKey)),
            @"swatch" : UrstaThemePresetSwatchImage(preset),
            @"primary" : [UIColor colorWithRed:preset->primaryRed green:preset->primaryGreen blue:preset->primaryBlue alpha:1],
            @"top" : [UIColor colorWithRed:preset->topRed green:preset->topGreen blue:preset->topBlue alpha:1],
            @"mid" : [UIColor colorWithRed:preset->midRed green:preset->midGreen blue:preset->midBlue alpha:1],
            @"bottom" : [UIColor colorWithRed:preset->bottomRed green:preset->bottomGreen blue:preset->bottomBlue alpha:1],
        }];
    }
    return infos;
}

NSString *UrstaThemeSelectedPresetID(void) {
    return @(UrstaThemeCurrentPreset()->identifier);
}

void UrstaThemeSelectPreset(NSString *identifier) {
    // Selecting a preset is an explicit "show me this theme": turn the
    // master switch and the background on so the choice is visible at
    // once instead of silently doing nothing (the old wallpaper bug).
    SPKPreferenceSetObject(identifier, kUrstaThemePresetKey);
    SPKPreferenceSetObject(@YES, kUrstaThemeEnabledKey);
    SPKPreferenceSetObject(@YES, kUrstaThemeGradientKey);
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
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
static NSString *const kUrstaThemeGradientContainer = @"gradientContainer";
static NSString *const kUrstaThemeOriginalBackgroundView = @"originalBackgroundView";
static NSString *const kUrstaThemeAppliedBackgroundView = @"appliedBackgroundView";
static NSString *const kUrstaThemeGradientScope = @"gradientScope";
// Bar appearances, keyed by appearance slot name (@"standardAppearance",
// @"scrollEdgeAppearance", ...): originals hold UIBarAppearance or NSNull,
// applied holds the exact appearance objects we installed.
static NSString *const kUrstaThemeOriginalAppearances = @"originalAppearances";
static NSString *const kUrstaThemeAppliedAppearances = @"appliedAppearances";
static NSString *const kUrstaThemeAppliedAppearanceSignature = @"appliedAppearanceSignature";
// Custom Instagram tab bars (plain UIViews, no appearance API): their
// backgroundColor, recorded/applied like everything else.
static NSString *const kUrstaThemeOriginalBarBackground = @"originalBarBackground";
static NSString *const kUrstaThemeAppliedBarBackground = @"appliedBarBackground";
// Marks a tint applied by the chat theme (thread root / composer), so it
// can be restored when the chat theme turns off even if the view is no
// longer recognisable as a chat surface (or no longer in a window).
static NSString *const kUrstaThemeChatTint = @"chatTint";
// Forced dark interface style on root/thread views while their gradient
// is on (light-mode text would be unreadable on the dark purple):
// original/applied UIUserInterfaceStyle plus which option(s) want it.
static NSString *const kUrstaThemeOriginalOverrideStyle = @"originalOverrideStyle";
static NSString *const kUrstaThemeAppliedOverrideStyle = @"appliedOverrideStyle";
static NSString *const kUrstaThemeOverrideScope = @"overrideScope";
static NSString *const kUrstaThemePaintOriginal = @"paintOriginal";
static NSString *const kUrstaThemePaintApplied = @"paintApplied";
static NSString *const kUrstaThemePaintLayerOriginal = @"paintLayerOriginal";
static NSString *const kUrstaThemePaintLayerApplied = @"paintLayerApplied";
static NSString *const kUrstaThemePaintEffectOriginal = @"paintEffectOriginal";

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
    // After a tint restore the originals are dropped (below), so the next
    // tint captures whatever the view shows then, not a stale original.
    if (!state[kUrstaThemeOriginalTint]) {
        state[kUrstaThemeOriginalTint] = view.tintColor ?: (id)[NSNull null];
    }
    if ([view isKindOfClass:[UITabBar class]] &&
        !state[kUrstaThemeOriginalUnselectedTint]) {
        state[kUrstaThemeOriginalUnselectedTint] =
            ((UITabBar *)view).unselectedItemTintColor ?: (id)[NSNull null];
    }
    state[kUrstaThemeAppliedTint] = primary;
    view.tintColor = primary;
    if ([view isKindOfClass:[UITabBar class]]) {
        state[kUrstaThemeAppliedUnselectedTint] = secondary;
        ((UITabBar *)view).unselectedItemTintColor = secondary;
    }
}

// Restores only the tint (and tab-bar unselected tint), leaving any
// gradient/bar state on the view intact. Used when one option turns off
// (chat tint, a bar landing on an excluded system surface) while the
// theme as a whole stays on. Same contract as everywhere: an original is
// written back only over the exact color we applied.
static void UrstaThemeRestoreTint(UIView *view) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
    if (!state) {
        return;
    }
    UIColor *applied = state[kUrstaThemeAppliedTint];
    if (applied && [view.tintColor isEqual:applied]) {
        id original = state[kUrstaThemeOriginalTint];
        view.tintColor = [original isKindOfClass:[UIColor class]] ? original : nil;
    }
    if ([view isKindOfClass:[UITabBar class]]) {
        UITabBar *tabBar = (UITabBar *)view;
        UIColor *appliedUnselected = state[kUrstaThemeAppliedUnselectedTint];
        if (appliedUnselected &&
            [tabBar.unselectedItemTintColor isEqual:appliedUnselected]) {
            id original = state[kUrstaThemeOriginalUnselectedTint];
            tabBar.unselectedItemTintColor =
                [original isKindOfClass:[UIColor class]] ? original : nil;
        }
    }
    [state removeObjectForKey:kUrstaThemeAppliedTint];
    [state removeObjectForKey:kUrstaThemeOriginalTint];
    [state removeObjectForKey:kUrstaThemeAppliedUnselectedTint];
    [state removeObjectForKey:kUrstaThemeOriginalUnselectedTint];
    [state removeObjectForKey:kUrstaThemeChatTint];
}

// Forces dark appearance on a root/thread view while its gradient is on,
// so Instagram's dynamic colors resolve to their dark variants (light
// text on the dark purple) instead of light-mode black-on-purple. The
// trait propagates to subviews; presented sheets and the keyboard hang
// off the window, not the root view, and are unaffected. The exact
// original style is recorded and restored, but only while the view still
// shows the dark style we applied -- if Instagram set its own override
// meanwhile, that newer value is adopted as the original on the next
// apply and wins on removal.
static void UrstaThemeApplyDarkOverride(UIView *view, NSUInteger scope) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, YES);
    state[kUrstaThemeOverrideScope] = @(scope);
    NSNumber *applied = state[kUrstaThemeAppliedOverrideStyle];
    if (applied && view.overrideUserInterfaceStyle == (UIUserInterfaceStyle)applied.integerValue) {
        return; // Already showing our override; original already recorded.
    }
    state[kUrstaThemeOriginalOverrideStyle] = @(view.overrideUserInterfaceStyle);
    state[kUrstaThemeAppliedOverrideStyle] = @(UIUserInterfaceStyleDark);
    view.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
}

static void UrstaThemeRemoveDarkOverride(UIView *view) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
    NSNumber *applied = state[kUrstaThemeAppliedOverrideStyle];
    if (!applied) {
        return;
    }
    if (view.overrideUserInterfaceStyle == (UIUserInterfaceStyle)applied.integerValue) {
        NSNumber *original = state[kUrstaThemeOriginalOverrideStyle];
        view.overrideUserInterfaceStyle = original
            ? (UIUserInterfaceStyle)original.integerValue
            : UIUserInterfaceStyleUnspecified;
    }
    [state removeObjectForKey:kUrstaThemeOriginalOverrideStyle];
    [state removeObjectForKey:kUrstaThemeAppliedOverrideStyle];
    [state removeObjectForKey:kUrstaThemeOverrideScope];
}

// MARK: - Purple gradient background
//
// RyukGram-style dark purple, top to bottom: #1a0533 -> #2e0a5a -> #4a1482.
// The gradient lives in a dedicated container view, never as a bare layer
// on the painted view: the container's layoutSubviews keeps the gradient
// layer exactly filling its bounds, so rotation/resize cannot leave an
// unpainted strip or a stale frame spilling outside the view (a bare
// CAGradientLayer frame, and a layer inside an autoresizing container,
// both stay at their initial size). For the root/thread view the container
// is inserted as the bottom subview with layer zPosition -1000, so content
// Instagram inserts later -- even at subview index 0 -- still draws above
// it. For UITableView/UICollectionView, whose own layer scrolls with the
// content, the container is installed as the backgroundView, which UIKit
// keeps fixed behind the cells. The painted view's own backgroundColor is
// cleared so the gradient shows through transparent areas; opaque cells
// and headers are never touched and keep covering it.
//
// Restore contract (same as tints): the exact original backgroundColor /
// backgroundView are recorded and written back on removal, but only while
// the view still shows what we applied. If Instagram repainted meanwhile,
// its newer value is adopted as the original on the next apply and wins
// on removal.

static NSArray<UIColor *> *UrstaThemeGradientColorsForView(UIView *view);

// Sample the 3-stop gradient (locations 0 / 0.42 / 1, matching the
// gradient layer) at a vertical position. Direct paint used to return
// the middle stop for every surface, so the whole screen read as one
// flat layer (ابو العبد 2026-12-15: RyukGram's purple is clearly
// divided dark-top -> vivid-bottom, ours was one flat red). Sampling by
// each surface's on-screen Y restores that division.
static UIColor *UrstaThemeSampleGradientColor(NSArray<UIColor *> *colors, CGFloat t) {
    if (colors.count == 0) return nil;
    if (colors.count == 1) return colors.firstObject;
    t = MIN(1.0, MAX(0.0, t));
    static const CGFloat locations[3] = {0.0, 0.42, 1.0};
    NSUInteger segment = 0;
    if (colors.count == 3 && t > locations[1]) segment = 1;
    CGFloat start = colors.count == 3 ? locations[segment]
                                      : (CGFloat)segment / (colors.count - 1);
    CGFloat end = colors.count == 3 ? locations[segment + 1]
                                    : (CGFloat)(segment + 1) / (colors.count - 1);
    CGFloat fraction = end > start ? (t - start) / (end - start) : 0.0;
    fraction = MIN(1.0, MAX(0.0, fraction));
    CGFloat r1 = 0, g1 = 0, b1 = 0, a1 = 0, r2 = 0, g2 = 0, b2 = 0, a2 = 0;
    if (![colors[segment] getRed:&r1 green:&g1 blue:&b1 alpha:&a1] ||
        ![colors[segment + 1] getRed:&r2 green:&g2 blue:&b2 alpha:&a2])
        return colors[segment];
    return [UIColor colorWithRed:r1 + (r2 - r1) * fraction
                           green:g1 + (g2 - g1) * fraction
                            blue:b1 + (b2 - b1) * fraction
                           alpha:a1 + (a2 - a1) * fraction];
}

// Vertical position of a view's centre on screen, 0 (top) .. 1 (bottom).
static CGFloat UrstaThemeGradientTForView(UIView *view) {
    UIWindow *window = view.window;
    if (!view || !window || window.bounds.size.height <= 0 ||
        view.bounds.size.height <= 0)
        return 0.42;
    CGRect frame = [view convertRect:view.bounds toView:window];
    return MIN(1.0, MAX(0.0, CGRectGetMidY(frame) / window.bounds.size.height));
}

static UIColor *UrstaThemeBarBackgroundColor(BOOL isTabBar) {
    // Bars take the gradient color at their own height: navigation bar
    // near the dark top stop, tab bar near the vivid bottom stop, so
    // the division continues through the bars instead of both sitting
    // on the flat middle color.
    return UrstaThemeSampleGradientColor(UrstaThemeGradientColorsForView(nil),
                                         isTabBar ? 0.98 : 0.03);
}

// Unselected tab items / secondary bar content on the themed bars.
static UIColor *UrstaThemeBarSecondaryColor(void) {
    return UrstaThemeSecondaryColor(UrstaThemeCurrentPreset());
}

static CAGradientLayer *UrstaThemePurpleGradientLayer(void) {
    CAGradientLayer *layer = [CAGradientLayer layer];
    layer.name = @"ursta.theme.gradient";
    layer.locations = @[ @0.0, @0.42, @1.0 ];
    layer.startPoint = CGPointMake(0.5, 0.0);
    layer.endPoint = CGPointMake(0.5, 1.0);
    layer.opaque = YES;
    layer.needsDisplayOnBoundsChange = YES;
    return layer;
}

// MARK: - Custom + per-surface colors
//
// The user can design their own gradient (three stops, UIColorPicker) and
// give each main surface (feed/profile/explore/reels/messages) its own
// color, from which a dark 3-stop gradient is derived. Stored as #RRGGBB
// strings in prefs; absent = preset colors.

static UIColor *UrstaThemeColorFromHex(NSString *hex) {
    if (hex.length != 7 || ![hex hasPrefix:@"#"]) return nil;
    unsigned int value = 0;
    if (![[NSScanner scannerWithString:[hex substringFromIndex:1]] scanHexInt:&value]) return nil;
    return [UIColor colorWithRed:((value >> 16) & 0xFF) / 255.0
                           green:((value >> 8) & 0xFF) / 255.0
                            blue:(value & 0xFF) / 255.0 alpha:1.0];
}
static NSString *UrstaThemeHexFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return nil;
    return [NSString stringWithFormat:@"#%02X%02X%02X",
            (unsigned)(r * 255), (unsigned)(g * 255), (unsigned)(b * 255)];
}
static UIColor *UrstaThemeScaledColor(UIColor *color, CGFloat factor) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [color getRed:&r green:&g blue:&b alpha:&a];
    return [UIColor colorWithRed:MIN(1.0, r * factor) green:MIN(1.0, g * factor)
                            blue:MIN(1.0, b * factor) alpha:1.0];
}
// Which main surface a view belongs to, by nearest view-controller class
// name (IG classes are name-checked elsewhere in this file the same way).
static NSString *UrstaThemeSurfaceForView(UIView *view) {
    UIViewController *vc = [SPKUtils nearestViewControllerForView:view];
    // Walk up container controllers: the tab/nav container's class says
    // nothing, the child screen's does.
    for (UIViewController *c = vc; c; c = c.parentViewController) {
        NSString *name = NSStringFromClass([c class]);
        if ([name containsString:@"Direct"] || [name containsString:@"Thread"] ||
            [name containsString:@"Inbox"]) return @"messages";
        if ([name containsString:@"Clips"] || [name containsString:@"Reels"]) return @"reels";
        if ([name containsString:@"Explore"] || [name containsString:@"Search"]) return @"explore";
        if ([name containsString:@"Profile"]) return @"profile";
        if ([name containsString:@"Feed"] || [name containsString:@"MainFeed"] ||
            [name containsString:@"Home"]) return @"feed";
    }
    return nil;
}
static NSArray<UIColor *> *UrstaThemeGradientColorsForView(UIView *view) {
    const UrstaThemePreset *preset = UrstaThemeCurrentPreset();
    // Per-surface color wins over everything on that surface.
    NSString *surface = view ? UrstaThemeSurfaceForView(view) : nil;
    if (surface) {
        UIColor *base = UrstaThemeColorFromHex(
            [SPKUtils getStringPref:[@"ursta_theme_surface_" stringByAppendingString:surface]]);
        if (base) {
            return @[UrstaThemeScaledColor(base, 0.22), UrstaThemeScaledColor(base, 0.58),
                     UrstaThemeScaledColor(base, 1.12)];
        }
    }
    if (strcmp(preset->identifier, "custom") == 0) {
        UIColor *top = UrstaThemeColorFromHex([SPKUtils getStringPref:@"ursta_theme_custom_top"]);
        UIColor *mid = UrstaThemeColorFromHex([SPKUtils getStringPref:@"ursta_theme_custom_mid"]);
        UIColor *bottom = UrstaThemeColorFromHex([SPKUtils getStringPref:@"ursta_theme_custom_bottom"]);
        if (top || mid || bottom) {
            UIColor *fallbackMid = mid ?: top ?: bottom;
            return @[top ?: UrstaThemeScaledColor(fallbackMid, 0.4), fallbackMid,
                     bottom ?: UrstaThemeScaledColor(fallbackMid, 1.5)];
        }
    }
    return @[
        [UIColor colorWithRed:preset->topRed green:preset->topGreen blue:preset->topBlue alpha:1.0],
        [UIColor colorWithRed:preset->midRed green:preset->midGreen blue:preset->midBlue alpha:1.0],
        [UIColor colorWithRed:preset->bottomRed green:preset->bottomGreen blue:preset->bottomBlue alpha:1.0],
    ];
}

// Direct-paint color for a surface: the gradient sampled at that view's
// on-screen height (per-page color if set, custom designer, else preset).
// Transparency
// never reached Instagram's opaque surfaces on device (feed stayed pure
// black, only the tab bar themed), so large neutral backdrops are painted
// this color outright; the gradient/wallpaper container remains behind.
// Wallpaper caches. PaintColor runs on the setBackgroundColor: hot path,
// so the active check is cached for 2s -- but the cache MUST be dropped
// the moment a wallpaper is written/removed, and at every full apply.
// Without that, the first apply after picking read the stale "no
// wallpaper" value (checked <2s earlier while browsing settings) and
// direct-painted solid theme color over the new wallpaper.
static UIImage *UrstaThemeCachedBackgroundImage;
static NSDate *UrstaThemeCachedBackgroundDate;
static unsigned long long UrstaThemeCachedBackgroundSize;
static BOOL UrstaThemeWallpaperCacheValid;
static BOOL UrstaThemeWallpaperCachedActive;
static NSTimeInterval UrstaThemeWallpaperCheckedAt;
static UIImage *UrstaThemeBackgroundImage(void);
static void UrstaThemeInvalidateWallpaperCache(BOOL dropDecodedImage) {
    UrstaThemeWallpaperCacheValid = NO;
    if (dropDecodedImage) {
        UrstaThemeCachedBackgroundImage = nil;
        UrstaThemeCachedBackgroundDate = nil;
        UrstaThemeCachedBackgroundSize = 0;
    }
}
static BOOL UrstaThemeWallpaperActive(void) {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (!UrstaThemeWallpaperCacheValid || now - UrstaThemeWallpaperCheckedAt > 2.0) {
        UrstaThemeWallpaperCheckedAt = now;
        UrstaThemeWallpaperCacheValid = YES;
        // Decodable image, not mere file existence: a corrupt/zero-byte
        // file must not clear every surface onto the bare gradient.
        UrstaThemeWallpaperCachedActive = UrstaThemeBackgroundImage() != nil;
    }
    return UrstaThemeWallpaperCachedActive;
}
// Profile surfaces (ابو العبد 2026-12-15 screenshot): black band behind
// name/stats header, black segmented tab bar (grid/reels/repost/tagged),
// gray dashboard card + Edit/Share buttons opaque over the wallpaper.
// Those escape the generic candidate rules (buttons/controls excluded,
// rounded label-wrapping cards treated as chips, card gray above the
// neutral gate), so profile-scoped surfaces get their own allowance.
static BOOL UrstaThemeViewIsInProfileSurface(UIView *view) {
    for (UIView *ancestor = view; ancestor && ![ancestor isKindOfClass:[UIWindow class]];
         ancestor = ancestor.superview) {
        if (strstr(class_getName([ancestor class]), "Profile"))
            return YES;
    }
    for (UIViewController *vc = [SPKUtils nearestViewControllerForView:view];
         vc; vc = vc.parentViewController) {
        if (strstr(class_getName([vc class]), "Profile"))
            return YES;
    }
    return NO;
}

// Card/button-shaped profile surface: dashboard card, Edit/Share
// buttons. Painted translucent over wallpaper (readable, photo shows
// through) and theme-colored in gradient mode, instead of the clear
// paint plain backdrops get.
static BOOL UrstaThemeViewIsProfileCardOrButton(UIView *view) {
    CGFloat width = view.bounds.size.width;
    CGFloat height = view.bounds.size.height;
    if (height < 28.0 || height > 220.0 || width < 60.0)
        return NO;
    if (view.layer.cornerRadius < 6.0 &&
        !([view isKindOfClass:[UIControl class]] && height <= 64.0))
        return NO;
    return UrstaThemeViewIsInProfileSurface(view);
}

static UIColor *UrstaThemePaintColorForView(UIView *view) {
    // Wallpaper set: surfaces go transparent so the image container
    // behind them shows. Solid direct-paint covered the wallpaper
    // entirely (picked from gallery, never visible). Gradient-only
    // mode keeps direct paint, which is what finally themed IG.
    if (UrstaThemeWallpaperActive()) {
        // Profile cards/buttons stay translucent, not clear: fully
        // clear left their text floating on the photo, opaque gray
        // covered it. Plain backdrops (header band, segmented bar)
        // still clear completely.
        if (view && UrstaThemeViewIsProfileCardOrButton(view))
            return [UIColor colorWithWhite:0.0 alpha:0.28];
        return [UIColor clearColor];
    }
    // A tall full-width backdrop painted one sampled color would cover
    // the screen with a single flat layer. When a gradient container
    // sits on it or an ancestor, clear it instead so the container's
    // divided gradient shows; smaller surfaces sample the gradient at
    // their own on-screen height, so top surfaces are dark and bottom
    // surfaces vivid, like RyukGram.
    if (view && view.window &&
        view.bounds.size.height >= 0.65 * view.window.bounds.size.height &&
        view.bounds.size.width >= 0.85 * view.window.bounds.size.width) {
        for (UIView *ancestor = view; ancestor && ![ancestor isKindOfClass:[UIWindow class]];
             ancestor = ancestor.superview) {
            if (UrstaThemeStateForView(ancestor, NO)[kUrstaThemeGradientContainer])
                return [UIColor clearColor];
        }
    }
    return UrstaThemeSampleGradientColor(UrstaThemeGradientColorsForView(view),
                                         UrstaThemeGradientTForView(view));
}
static BOOL UrstaThemePaintingInternal;
static void UrstaThemeRefreshGradientColors(CAGradientLayer *layer) {
    NSMutableArray *colors = [NSMutableArray array];
    for (UIColor *color in UrstaThemeGradientColorsForView(nil)) {
        [colors addObject:(__bridge id)color.CGColor];
    }
    layer.colors = colors;
}

@interface UrstaThemeGradientContainerView : UIView
@property (nonatomic, strong, readonly) CAGradientLayer *gradientLayer;
@property (nonatomic, strong, readonly) UIImageView *imageView;
@property (nonatomic, strong, readonly) UIView *dimView;
- (void)refreshBackground;
@end

static NSString *UrstaThemeBackgroundImagePath(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    return [docs stringByAppendingPathComponent:@"UrstaThemeBackground.jpg"];
}
BOOL UrstaThemeHasBackgroundImage(void) {
    return [[NSFileManager defaultManager] fileExistsAtPath:UrstaThemeBackgroundImagePath()];
}
static UIImage *UrstaThemeBackgroundImage(void) {
    NSString *path = UrstaThemeBackgroundImagePath();
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    NSDate *date = attrs[NSFileModificationDate];
    unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
    if (!date || size == 0) {
        UrstaThemeCachedBackgroundImage = nil;
        UrstaThemeCachedBackgroundDate = nil;
        UrstaThemeCachedBackgroundSize = 0;
        return nil;
    }
    // Keyed by modification date AND size; write/remove also drop the
    // decoded image explicitly, so a same-timestamp replacement in this
    // process can never serve the previous wallpaper.
    if (!UrstaThemeCachedBackgroundImage ||
        ![UrstaThemeCachedBackgroundDate isEqualToDate:date] ||
        UrstaThemeCachedBackgroundSize != size) {
        UrstaThemeCachedBackgroundImage = [UIImage imageWithContentsOfFile:path];
        UrstaThemeCachedBackgroundDate = date;
        UrstaThemeCachedBackgroundSize = size;
        if (!UrstaThemeCachedBackgroundImage) {
            SPKLog(@"UrstaTheme", @"Wallpaper file exists (%llu bytes) but does not decode", size);
        }
    }
    return UrstaThemeCachedBackgroundImage;
}

@implementation UrstaThemeGradientContainerView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _gradientLayer = UrstaThemePurpleGradientLayer();
        _gradientLayer.frame = self.bounds;
        [self.layer addSublayer:_gradientLayer];
        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.clipsToBounds = YES;
        _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_imageView];
        _dimView = [[UIView alloc] initWithFrame:self.bounds];
        _dimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_dimView];
        [self refreshBackground];
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    return self;
}

- (void)refreshBackground {
    NSMutableArray *colors = [NSMutableArray array];
    for (UIColor *color in UrstaThemeGradientColorsForView(self.superview ?: self)) {
        [colors addObject:(__bridge id)color.CGColor];
    }
    self.gradientLayer.colors = colors;
    UIImage *image = UrstaThemeBackgroundImage();
    self.imageView.image = image;
    self.imageView.hidden = !image;
    self.gradientLayer.hidden = image != nil;
    CGFloat dim = [SPKUtils getDoublePref:kUrstaThemeBackgroundDimKey];
    dim = dim > 1.0 ? dim/100.0 : MAX(0.0, dim); // 0 means no dimming
    self.dimView.backgroundColor = [UIColor colorWithWhite:0 alpha:image ? dim : 0];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    // No implicit animation: the gradient must track bounds changes
    // (rotation, split view, keyboard-driven resize) in the same frame.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.gradientLayer.frame = self.bounds;
    [CATransaction commit];
    // Explicit frames, not autoresizing alone: a container created at
    // zero/small bounds (scroll backgroundView, pre-layout root) must
    // still stretch the wallpaper + dim exactly over its final bounds.
    self.imageView.frame = self.bounds;
    self.dimView.frame = self.bounds;
}

@end

static BOOL UrstaThemeIsScrollSurface(UIView *view) {
    return [view isKindOfClass:[UITableView class]] || [view isKindOfClass:[UICollectionView class]];
}

static void UrstaThemeApplyGradient(UIView *view, NSUInteger scope) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, YES);
    state[kUrstaThemeGradientScope] = @(scope);
    UrstaThemeGradientContainerView *container = state[kUrstaThemeGradientContainer];
    if (!container) {
        if (!state[kUrstaThemeOriginalBackground]) {
            state[kUrstaThemeOriginalBackground] = view.backgroundColor ?: (id)[NSNull null];
        }
        container = [[UrstaThemeGradientContainerView alloc] initWithFrame:view.bounds];
        state[kUrstaThemeGradientContainer] = container;
    } else if (![view.backgroundColor isEqual:[UIColor clearColor]]) {
        // We left this view clear; anything else (a color, or nil) is
        // Instagram repainting meanwhile. Adopt it as the value to
        // restore instead of clobbering it with the stale original.
        state[kUrstaThemeOriginalBackground] = view.backgroundColor ?: (id)[NSNull null];
    }
    // A container of ours that is not the recorded one can only be a
    // leftover; two stacked gradients would double-paint and the stray
    // could outlive the theme. Remove it, never stack.
    for (UIView *subview in [view.subviews copy]) {
        if (subview != container &&
            [subview isKindOfClass:[UrstaThemeGradientContainerView class]]) {
            [subview removeFromSuperview];
        }
    }
    if (UrstaThemeIsScrollSurface(view)) {
        UIView *currentBackgroundView = [view isKindOfClass:[UITableView class]]
                                            ? ((UITableView *)view).backgroundView
                                            : ((UICollectionView *)view).backgroundView;
        if (currentBackgroundView != container) {
            // First install, or Instagram replaced the backgroundView
            // while the theme was on: whatever is there now is the value
            // to restore, then the gradient goes back behind the cells.
            state[kUrstaThemeOriginalBackgroundView] = currentBackgroundView ?: (id)[NSNull null];
            state[kUrstaThemeAppliedBackgroundView] = container;
            container.frame = view.bounds;
            if ([view isKindOfClass:[UITableView class]]) {
                ((UITableView *)view).backgroundView = container;
            } else {
                ((UICollectionView *)view).backgroundView = container;
            }
        }
    } else {
        if (container.superview != view) {
            // Pin to the edges with constraints (not autoresizing + a
            // frame set here): the container then tracks every resize
            // exactly, including ones no apply pass observes. Constraints
            // to the old superview die with removeFromSuperview, so
            // re-adding them on each fresh insert cannot accumulate.
            container.translatesAutoresizingMaskIntoConstraints = NO;
            [view insertSubview:container atIndex:0];
            [NSLayoutConstraint activateConstraints:@[
                [container.topAnchor constraintEqualToAnchor:view.topAnchor],
                [container.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],
                [container.bottomAnchor constraintEqualToAnchor:view.bottomAnchor],
                [container.trailingAnchor constraintEqualToAnchor:view.trailingAnchor],
            ]];
        }
        // Behind every sibling regardless of insertion order, so content
        // Instagram inserts at index 0 later is never covered.
        container.layer.zPosition = -1000.0;
    }
    [container refreshBackground];
    view.backgroundColor = [UIColor clearColor];
}

static void UrstaThemeRemoveGradient(UIView *view) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
    if (!state) {
        return;
    }
    UrstaThemeGradientContainerView *container = state[kUrstaThemeGradientContainer];
    if (container) {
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
        // Covers the root/thread container and any scroll container
        // Instagram detached from the backgroundView slot.
        [container removeFromSuperview];
    }
    // Restore the background only while the view still shows the clear
    // color we applied; a repaint by Instagram (including nil) wins.
    if ([view.backgroundColor isEqual:[UIColor clearColor]] &&
        state[kUrstaThemeOriginalBackground]) {
        id original = state[kUrstaThemeOriginalBackground];
        view.backgroundColor = [original isKindOfClass:[UIColor class]] ? original : nil;
    }
    [state removeObjectForKey:kUrstaThemeGradientContainer];
    [state removeObjectForKey:kUrstaThemeOriginalBackground];
    [state removeObjectForKey:kUrstaThemeOriginalBackgroundView];
    [state removeObjectForKey:kUrstaThemeAppliedBackgroundView];
    [state removeObjectForKey:kUrstaThemeGradientScope];
}

// MARK: - Purple bar backgrounds
//
// Only well-known UIKit bars, only while the main gradient is on: an
// opaque purple appearance (lighter than the gradient top) with white
// titles/selected items and lavender unselected items. This is the one
// place "lighter purple cards/buttons" is safe -- cells and content
// buttons are Instagram's and are never painted. If Instagram drives a
// bar through a per-view-controller appearance (navigationItem /
// tabBarItem), that bar simply keeps Instagram's look; nothing here
// guesses at it. Instagram's custom tab bar is handled separately below.
//
// Same restore contract as tints: originals recorded once, a newer
// appearance installed by Instagram is adopted as the original on the
// next apply and is never overwritten on removal.

static NSArray<NSString *> *UrstaThemeBarAppearanceSlots(UIView *view) {
    if ([view isKindOfClass:[UITabBar class]]) {
        return @[ @"standardAppearance", @"scrollEdgeAppearance" ];
    }
    // UINavigationBar / UIToolbar.
    return @[ @"standardAppearance", @"compactAppearance",
              @"scrollEdgeAppearance", @"compactScrollEdgeAppearance" ];
}

static UIBarAppearance *UrstaThemePurpleBarAppearance(UIView *view) {
    BOOL isTabBar = [view isKindOfClass:[UITabBar class]];
    Class appearanceClass = isTabBar ? [UITabBarAppearance class]
                            : [view isKindOfClass:[UINavigationBar class]]
                                  ? [UINavigationBarAppearance class]
                                  : [UIToolbarAppearance class];
    UIBarAppearance *appearance = [[appearanceClass alloc] init];
    if (UrstaThemeWallpaperActive()) {
        // Wallpaper mode: bars go transparent so the image runs under
        // them instead of ending at two solid strips. Item/title colors
        // below stay white/secondary over the dimmed image.
        [appearance configureWithTransparentBackground];
        appearance.backgroundColor = [UIColor clearColor];
        appearance.shadowColor = [UIColor clearColor];
    } else {
        [appearance configureWithOpaqueBackground];
        appearance.backgroundColor = UrstaThemeBarBackgroundColor(isTabBar);
        appearance.shadowColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    }
    if (isTabBar) {
        UITabBarAppearance *tabAppearance = (UITabBarAppearance *)appearance;
        for (UITabBarItemAppearance *itemAppearance in @[
                 tabAppearance.stackedLayoutAppearance,
                 tabAppearance.inlineLayoutAppearance,
                 tabAppearance.compactInlineLayoutAppearance,
             ]) {
            itemAppearance.normal.iconColor = UrstaThemeBarSecondaryColor();
            itemAppearance.normal.titleTextAttributes =
                @{NSForegroundColorAttributeName : UrstaThemeBarSecondaryColor()};
            itemAppearance.selected.iconColor = [UIColor whiteColor];
            itemAppearance.selected.titleTextAttributes =
                @{NSForegroundColorAttributeName : [UIColor whiteColor]};
        }
    } else if ([view isKindOfClass:[UINavigationBar class]]) {
        UINavigationBarAppearance *navAppearance = (UINavigationBarAppearance *)appearance;
        navAppearance.titleTextAttributes =
            @{NSForegroundColorAttributeName : [UIColor whiteColor]};
        navAppearance.largeTitleTextAttributes =
            @{NSForegroundColorAttributeName : [UIColor whiteColor]};
    }
    return appearance;
}

static void UrstaThemeApplyBarBackground(UIView *view) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, YES);
    NSMutableDictionary *originals = state[kUrstaThemeOriginalAppearances];
    NSMutableDictionary *applied = state[kUrstaThemeAppliedAppearances];
    if (!originals) {
        originals = [NSMutableDictionary dictionary];
        state[kUrstaThemeOriginalAppearances] = originals;
    }
    if (!applied) {
        applied = [NSMutableDictionary dictionary];
        state[kUrstaThemeAppliedAppearances] = applied;
    }
    // Signature of what the appearance should look like now. Without it
    // the "already ours" check below froze the bars at the first preset
    // (and at opaque when a wallpaper was picked) until theme off/on.
    UIColor *desired = UrstaThemeWallpaperActive()
        ? [UIColor clearColor]
        : UrstaThemeBarBackgroundColor([view isKindOfClass:[UITabBar class]]);
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [desired getRed:&r green:&g blue:&b alpha:&a];
    NSString *signature = [NSString stringWithFormat:@"%.3f/%.3f/%.3f/%.3f", r, g, b, a];
    BOOL signatureChanged =
        ![state[kUrstaThemeAppliedAppearanceSignature] isEqualToString:signature];
    for (NSString *slot in UrstaThemeBarAppearanceSlots(view)) {
        id current = [view valueForKey:slot];
        if (current && current == applied[slot]) {
            if (!signatureChanged) {
                continue; // Already showing our current appearance.
            }
            // Ours, but stale (preset/wallpaper changed): replace it and
            // keep the recorded original -- never adopt our own old
            // appearance as the value to restore.
        } else {
            // First install, or Instagram installed a newer appearance:
            // whatever is there now is the value to restore.
            originals[slot] = current ?: (id)[NSNull null];
        }
        UIBarAppearance *appearance = UrstaThemePurpleBarAppearance(view);
        applied[slot] = appearance;
        [view setValue:appearance forKey:slot];
    }
    state[kUrstaThemeAppliedAppearanceSignature] = signature;
}

static void UrstaThemeRemoveBarBackground(UIView *view) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
    NSMutableDictionary *applied = state[kUrstaThemeAppliedAppearances];
    if (!applied) {
        return;
    }
    NSMutableDictionary *originals = state[kUrstaThemeOriginalAppearances];
    for (NSString *slot in UrstaThemeBarAppearanceSlots(view)) {
        if ([view valueForKey:slot] == applied[slot]) {
            id original = originals[slot];
            [view setValue:([original isKindOfClass:[UIBarAppearance class]] ? original : nil)
                    forKey:slot];
        }
        // Otherwise Instagram replaced the appearance meanwhile; its
        // newer value wins and is left alone.
    }
    [state removeObjectForKey:kUrstaThemeOriginalAppearances];
    [state removeObjectForKey:kUrstaThemeAppliedAppearances];
    [state removeObjectForKey:kUrstaThemeAppliedAppearanceSignature];
}

// Instagram's tab bar is a custom UIView (IGTabBar / the iOS 26 Liquid
// Glass bar, both declared in InstagramHeaders.h), not a UITabBar, so the
// appearance above cannot paint it. Its backgroundColor can: a view's
// backgroundColor always draws behind its subviews, so this cannot cover
// the buttons -- worst case Instagram's own opaque background subview
// covers the purple and the bar keeps its look, best case the purple
// shows through a translucent/material background. Bar-sized bounds only,
// so a same-class view reused as a full-screen container is never painted.
static BOOL UrstaThemeIsCustomTabBar(UIView *view, NSArray<Class> *tabBarClasses) {
    if (view.bounds.size.height <= 0.0 || view.bounds.size.height > 160.0 ||
        view.bounds.size.width < view.bounds.size.height) {
        return NO;
    }
    for (Class tabBarClass in tabBarClasses) {
        if ([view isKindOfClass:tabBarClass]) {
            return YES;
        }
    }
    return NO;
}

static void UrstaThemeApplyCustomTabBarBackground(UIView *view) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, YES);
    // Clear in wallpaper mode so the image runs under the tab bar.
    UIColor *color = UrstaThemeWallpaperActive()
        ? [UIColor clearColor] : UrstaThemeBarBackgroundColor(YES);
    if ([view.backgroundColor isEqual:color] &&
        [state[kUrstaThemeAppliedBarBackground] isEqual:color]) {
        return;
    }
    // Record the original only when the current color is not our own
    // previous paint: on a preset/wallpaper change the old code recorded
    // the old theme color as the "original" and restored to it.
    if (![view.backgroundColor isEqual:state[kUrstaThemeAppliedBarBackground]]) {
        state[kUrstaThemeOriginalBarBackground] = view.backgroundColor ?: (id)[NSNull null];
    }
    state[kUrstaThemeAppliedBarBackground] = color;
    view.backgroundColor = color;
}

static void UrstaThemeRemoveCustomTabBarBackground(UIView *view) {
    NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
    UIColor *applied = state[kUrstaThemeAppliedBarBackground];
    if (!applied) {
        return;
    }
    if ([view.backgroundColor isEqual:applied]) {
        id original = state[kUrstaThemeOriginalBarBackground];
        view.backgroundColor = [original isKindOfClass:[UIColor class]] ? original : nil;
    }
    [state removeObjectForKey:kUrstaThemeOriginalBarBackground];
    [state removeObjectForKey:kUrstaThemeAppliedBarBackground];
}


// Direct paint (see walk): originals recorded, restored on off. Only
// backgroundColor/layer backdrop are painted -- both draw behind subviews,
// so content is never covered (the 2.0 bug was an opaque overlay view).
static BOOL UrstaThemeColorIsNeutralBackdrop(UIColor *color, UITraitCollection *traits);
// Keyboard appearance is applied PER INSTANCE, never via the global
// [UITextView appearance] proxy: crash log 2026-12-15 11:16 shows the
// appearance invocation machinery (_UIAppearance _applyInvocationsTo:window:
// -> PushNextClassForSettingIMP -> NSMutableDictionary initWithContentsOfFile:)
// aborting when the DM composer UITextView entered the window during a
// navigation transition. Per-instance setting has no such path.
static UIKeyboardAppearance UrstaThemeCachedKeyboardAppearance = UIKeyboardAppearanceDefault;
static void UrstaThemeApplyKeyboardAppearanceToView(UIView *view) {
    if ([view isKindOfClass:[UITextField class]])
        ((UITextField *)view).keyboardAppearance = UrstaThemeCachedKeyboardAppearance;
    else if ([view isKindOfClass:[UITextView class]])
        ((UITextView *)view).keyboardAppearance = UrstaThemeCachedKeyboardAppearance;
    else if ([view isKindOfClass:[UISearchBar class]])
        ((UISearchBar *)view).keyboardAppearance = UrstaThemeCachedKeyboardAppearance;
}
// Feed top header: full-width visual-effect bar pinned near the top.
// Its material renders ABOVE backgroundColor, so painting alone left
// the black strip ابو العبد reported; PaintView must drop the effect
// (recorded, restored in RemovePaint) like profile cards.
static BOOL UrstaThemeViewIsTopHeaderEffect(UIView *view) {
    UIWindow *window = view.window;
    if (!window || ![view isKindOfClass:[UIVisualEffectView class]])
        return NO;
    return view.bounds.size.width >= window.bounds.size.width * 0.85 &&
           view.bounds.size.height >= 36.0 &&
           view.bounds.size.height <= 140.0 &&
           [view convertPoint:CGPointZero toView:window].y <= 140.0;
}
static void UrstaThemePaintView(UIView *view, UIColor *color){
    UrstaThemeApplyKeyboardAppearanceToView(view);
    NSMutableDictionary *state=UrstaThemeStateForView(view,YES);
    UrstaThemePaintingInternal=YES;
    if([view.backgroundColor isEqual:color] && state[kUrstaThemePaintApplied]){
        // Already the desired color (preset/wallpaper switch where IG or
        // a previous paint landed on it): refresh the applied record so
        // removal still recognises -- and restores over -- this color.
        state[kUrstaThemePaintApplied]=color;
    } else {
        // Record original only first time / when IG repainted over us;
        // never record our own applied color as the original.
        if(![view.backgroundColor isEqual:state[kUrstaThemePaintApplied]])
            state[kUrstaThemePaintOriginal]=view.backgroundColor?:(id)[NSNull null];
        state[kUrstaThemePaintApplied]=color; view.backgroundColor=color;
    }
    // Instagram/SwiftUI surfaces may paint via layer.backgroundColor
    // instead of view.backgroundColor; paint a neutral layer backdrop
    // the same theme color so it cannot keep covering the theme.
    if(view.layer.backgroundColor){
        UIColor *layerColor=[UIColor colorWithCGColor:view.layer.backgroundColor];
        id layerApplied=state[kUrstaThemePaintLayerApplied];
        if([layerColor isEqual:color] && layerApplied){
            state[kUrstaThemePaintLayerApplied]=color;
        } else if(![layerColor isEqual:color] &&
           (UrstaThemeColorIsNeutralBackdrop(layerColor, view.traitCollection) ||
            [layerColor isEqual:[UIColor clearColor]] ||
            (layerApplied && [layerColor isEqual:layerApplied]))){
            if(!layerApplied || ![layerColor isEqual:layerApplied])
                state[kUrstaThemePaintLayerOriginal]=layerColor;
            state[kUrstaThemePaintLayerApplied]=color;
            view.layer.backgroundColor=color.CGColor;
        }
    }
    // A profile dashboard card may be a UIVisualEffectView: its material
    // renders above backgroundColor, so painting alone leaves the gray
    // blur opaque over the wallpaper. Drop the effect while painted
    // (original recorded, restored in RemovePaint); the translucent /
    // theme backgroundColor above becomes the card surface.
    if([view isKindOfClass:[UIVisualEffectView class]] &&
       (UrstaThemeViewIsProfileCardOrButton(view) ||
        UrstaThemeViewIsTopHeaderEffect(view))){
        UIVisualEffectView *effectView=(UIVisualEffectView *)view;
        if(effectView.effect && !state[kUrstaThemePaintEffectOriginal])
            state[kUrstaThemePaintEffectOriginal]=effectView.effect;
        effectView.effect=nil;
    }
    UrstaThemePaintingInternal=NO;
}
static void UrstaThemeRemovePaint(UIView *view){
    NSMutableDictionary *state=UrstaThemeStateForView(view,NO);
    if(!state) return;
    UrstaThemePaintingInternal=YES;
    UIColor *applied=state[kUrstaThemePaintApplied];
    if(applied && [view.backgroundColor isEqual:applied]){
        id o=state[kUrstaThemePaintOriginal];
        view.backgroundColor=[o isKindOfClass:[UIColor class]]?o:nil;
    }
    id layerApplied=state[kUrstaThemePaintLayerApplied];
    if(layerApplied){
        // Restore only over the layer color we applied (or clear, the
        // pre-paint strategy); a repaint by Instagram meanwhile wins.
        UIColor *current=view.layer.backgroundColor
            ? [UIColor colorWithCGColor:view.layer.backgroundColor] : nil;
        if(!current || [current isEqual:[UIColor clearColor]] ||
           [current isEqual:layerApplied]){
            UIColor *o=state[kUrstaThemePaintLayerOriginal];
            view.layer.backgroundColor=[o isKindOfClass:[UIColor class]]?o.CGColor:NULL;
        }
    }
    UrstaThemePaintingInternal=NO;
    [state removeObjectForKey:kUrstaThemePaintOriginal];
    [state removeObjectForKey:kUrstaThemePaintApplied];
    [state removeObjectForKey:kUrstaThemePaintLayerOriginal];
    [state removeObjectForKey:kUrstaThemePaintLayerApplied];
    if([view isKindOfClass:[UIVisualEffectView class]] &&
       state[kUrstaThemePaintEffectOriginal]){
        ((UIVisualEffectView *)view).effect=state[kUrstaThemePaintEffectOriginal];
    }
    [state removeObjectForKey:kUrstaThemePaintEffectOriginal];
}
static BOOL UrstaThemeViewIsExcludedSurface(UIView *view);
// MARK: - Backdrop direct paint
//
// The gradient/wallpaper sits behind content, but Instagram paints its
// surfaces opaque black (feed/profile/explore/reels) -- only chat and the
// tab area let it show. While the theme background is on, large
// full-width views whose background is a neutral backdrop color
// (near-black in dark mode, near-white in light) are made transparent so
// the theme shows through. Media, buttons/controls, labels, bars and our
// own/system surfaces are never touched; originals are recorded and
// restored exactly (same PaintView contract as cells).

static BOOL UrstaThemeColorIsNeutralBackdrop(UIColor *color, UITraitCollection *traits) {
    if (!color) return NO;
    UIColor *resolved = traits ? [color resolvedColorWithTraitCollection:traits] : color;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![resolved getRed:&r green:&g blue:&b alpha:&a]) return NO;
    if (a < 0.9) return NO; // translucent scrim over media: keep it
    CGFloat hi = MAX(r, MAX(g, b)), lo = MIN(r, MIN(g, b));
    if (hi - lo > 0.07) return NO; // saturated: a real color, keep it
    // Near-black/near-white PLUS Instagram's secondary/tertiary grays
    // (dark #1c1c1e-#2c2c2e, light #d1d1d6-#f2f2f2). The old hi<0.12 /
    // lo>0.88 gate left every elevated card, search field, segmented
    // track and header strip uncolored. Mid grays stay untouched.
    return hi <= 0.30 || lo >= 0.75;
}

// Profile card/button grays (dashboard card, Edit/Share) run lighter
// than the backdrop gate; still strictly neutral, never saturated.
static BOOL UrstaThemeColorIsProfileSurfaceGray(UIColor *color, UITraitCollection *traits) {
    if (!color) return NO;
    UIColor *resolved = traits ? [color resolvedColorWithTraitCollection:traits] : color;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![resolved getRed:&r green:&g blue:&b alpha:&a]) return NO;
    if (a < 0.9) return NO;
    CGFloat hi = MAX(r, MAX(g, b)), lo = MIN(r, MIN(g, b));
    if (hi - lo > 0.07) return NO;
    return hi <= 0.45 || lo >= 0.65;
}

static BOOL UrstaThemeViewBackgroundIsPaintable(UIView *view) {
    UIColor *color = view.backgroundColor;
    if (!color || [color isEqual:[UIColor clearColor]])
        return YES;
    if (UrstaThemeColorIsNeutralBackdrop(color, view.traitCollection))
        return YES;
    return UrstaThemeViewIsInProfileSurface(view) &&
           UrstaThemeColorIsProfileSurfaceGray(color, view.traitCollection);
}

// A label within a few levels: the mark of a button/bubble/chip when a
// small rounded neutral view wraps one. Depth-limited; only consulted
// for small rounded views, never for full-width surfaces.
static BOOL UrstaThemeViewHasLabelDescendant(UIView *view, NSInteger depth) {
    if (depth <= 0) return NO;
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:[UILabel class]]) return YES;
        if (UrstaThemeViewHasLabelDescendant(subview, depth - 1)) return YES;
    }
    return NO;
}

static BOOL UrstaThemeViewIsBackdropCandidate(UIView *view) {
    UIWindow *window = view.window;
    if (!window || window.windowLevel != UIWindowLevelNormal || view == window) return NO;
    CGFloat windowWidth = window.bounds.size.width;
    if (windowWidth <= 0) return NO;
    CGFloat width = view.bounds.size.width;
    CGFloat height = view.bounds.size.height;
    // Thin full-width neutral strips are the black separator between
    // feed posts (ابو العبد 2026-12-15 screenshot): height gate must not
    // exclude them. Narrow thin views stay excluded (hairlines/dividers
    // inside content keep their color).
    BOOL thinFullWidthStrip = width >= windowWidth * 0.85 && height >= 0.5;
    if (width < windowWidth * 0.08 || (height < 8.0 && !thinFullWidthStrip))
        return NO;
    // Feed top header (Instagram wordmark bar) is a full-width visual
    // effect view pinned near the top; it stayed pure black while the
    // feed below divided. Treat it like a profile card: effect dropped
    // while painted, original restored on theme-off.
    BOOL topHeaderEffect = NO;
    if ([view isKindOfClass:[UIVisualEffectView class]] &&
        width >= windowWidth * 0.85 && height >= 36.0 && height <= 140.0) {
        CGFloat topY = [view convertPoint:CGPointZero toView:window].y;
        topHeaderEffect = topY <= 140.0;
    }
    if ([view isKindOfClass:[UrstaThemeGradientContainerView class]] ||
        [view isKindOfClass:[UIImageView class]] ||
        ([view isKindOfClass:[UIVisualEffectView class]] &&
         !UrstaThemeViewIsProfileCardOrButton(view) && !topHeaderEffect) ||
        [view isKindOfClass:[UINavigationBar class]] ||
        [view isKindOfClass:[UITabBar class]] ||
        [view isKindOfClass:[UIToolbar class]]) return NO;
    if (view.layer.contents) return NO; // image-backed layer: media
    // class_getName, not NSStringFromClass: this runs on hot paths.
    const char *className = class_getName([view class]);
    if (strncmp(className, "SPK", 3) == 0 ||
        strncmp(className, "Ursta", 5) == 0) return NO;
    // Profile allowance (see UrstaThemeViewIsInProfileSurface): the
    // header band and segmented tab bar are full-width neutral
    // containers, the dashboard card / Edit / Share are rounded
    // card/button surfaces. All paint/clear like backdrops; neutrality
    // is still enforced by the caller, and menu/settings exclusions
    // still apply after this check.
    if (UrstaThemeViewIsProfileCardOrButton(view))
        return YES;
    if (width >= windowWidth * 0.85 && height >= 20.0 &&
        ![view isKindOfClass:[UIImageView class]] &&
        UrstaThemeViewIsInProfileSurface(view))
        return YES;
    // Instagram's custom tab bar + its buttons are painted by the bar
    // path (own original/applied records); backdrop paint here would
    // double-record and strand a theme color on restore. Plain-view
    // IG buttons (IGDSButton etc.) are buttons, not backdrops.
    if (strcmp(className, "IGTabBar") == 0 ||
        strcmp(className, "IGLiquidGlassInteractiveTabBar") == 0 ||
        strcmp(className, "IGNativeTabBar") == 0 ||
        strstr(className, "Button") != NULL) return NO;
    // Ancestor guards, one pass: our own surfaces, plain-view buttons,
    // media/effect containers, and controls. The only control children
    // allowed are a segmented/search bar's full-bounds track/background
    // (the selected-segment pill and segment labels stay untouched).
    for (UIView *ancestor = view.superview;
         ancestor && ancestor != window; ancestor = ancestor.superview) {
        const char *ancestorName = class_getName([ancestor class]);
        if (strncmp(ancestorName, "SPK", 3) == 0 ||
            strncmp(ancestorName, "Ursta", 5) == 0 ||
            strstr(ancestorName, "Button") != NULL) return NO;
        if ([ancestor isKindOfClass:[UIImageView class]]) return NO;
        // A neutral full-width strip inside an effect view (the feed
        // header's inner black band / post separator under a blur) is
        // still a backdrop; narrow content inside blur stays untouched.
        if ([ancestor isKindOfClass:[UIVisualEffectView class]] &&
            width < windowWidth * 0.85) return NO;
        if ([ancestor isKindOfClass:[UIControl class]]) {
            BOOL trackLike =
                ([ancestor isKindOfClass:[UISegmentedControl class]] ||
                 [ancestor isKindOfClass:[UISearchBar class]]) &&
                width >= ancestor.bounds.size.width * 0.90 &&
                height >= ancestor.bounds.size.height * 0.80;
            if (!trackLike) return NO;
            break; // track/background of a bar-like control: paintable
        }
    }
    // Bar-like controls whose own background is the backdrop: search
    // bar, segmented track, text fields (search/comment/composer).
    // Only the background is painted; text/placeholder colors are not.
    if ([view isKindOfClass:[UISearchBar class]] ||
        [view isKindOfClass:[UISegmentedControl class]] ||
        [view isKindOfClass:[UITextField class]]) {
        return height >= 20.0;
    }
    if ([view isKindOfClass:[UIControl class]]) return NO;
    // Labels/text views: IG paints black bands behind «Liked by»,
    // «1 week ago», «Messages»/«Requests» headers. Only their neutral
    // background is painted (ShouldPaintBackdrop checks neutrality);
    // text color is never touched. Clear-background labels never
    // qualify, so the width gate can be small.
    if ([view isKindOfClass:[UILabel class]] ||
        [view isKindOfClass:[UITextView class]]) {
        return height >= 11.0;
    }
    // Collection/table supplementary views and section headers/footers,
    // however narrow or short: their neutral background is a backdrop.
    if ([view isKindOfClass:[UICollectionReusableView class]] ||
        [view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        return YES;
    }
    // Any other neutral-background view from 8% of the window width:
    // roots, hosting views, scroll surfaces, cell background stacks,
    // header strips, cards, composer bars. Two button-shaped guards
    // for narrow views, so plain-view buttons/chips/bubbles keep their
    // own background (and their text stays readable on it):
    if (width < windowWidth * 0.70 && height <= 64.0) {
        CGFloat radius = view.layer.cornerRadius;
        if (radius >= height * 0.5 - 1.5) return NO; // pill/chip
        if (radius >= 6.0 && UrstaThemeViewHasLabelDescendant(view, 3)) return NO;
    }
    return YES;
}

// Presented sheet/popover branch (comments, share, IG sheets): leave its
// backdrop alone -- no dark override runs there, so light-mode sheet text
// would sit unreadable on the theme. Our settings are excluded separately.
static BOOL UrstaThemeViewIsInPresentedSheet(UIView *view) {
    UIViewController *nearest = [SPKUtils nearestViewControllerForView:view];
    if (!nearest.presentingViewController || nearest.parentViewController ||
        nearest.modalPresentationStyle == UIModalPresentationNone ||
        nearest == view.window.rootViewController) {
        return NO;
    }
    for (UIView *a = view; a; a = a.superview) {
        if (a == view.window.rootViewController.view) return NO;
    }
    return YES;
}

// Menus/popovers/action sheets (ابو العبد 2026-12-15: tapping the reels
// button showed a transparent menu, wallpaper photo through it, text
// unreadable). UIMenu/context-menu rows are collection cells, and the
// cell-paint paths never had the presented-sheet check, so menu rows and
// platter backdrops were clear-painted in wallpaper mode (theme-colored
// in gradient mode), killing the solid material behind the text. Any
// view inside a menu/popover hierarchy is excluded from every paint
// path; the system's own material background stays, rows stay readable.
static BOOL UrstaThemeViewIsInMenuOrPopover(UIView *view) {
    for (UIView *ancestor = view; ancestor && ![ancestor isKindOfClass:[UIWindow class]];
         ancestor = ancestor.superview) {
        const char *name = class_getName([ancestor class]);
        if (strstr(name, "ContextMenu") || strstr(name, "UIMenu") ||
            strstr(name, "Popover") || strstr(name, "ActionSheet") ||
            strstr(name, "UIAlert") || strstr(name, "MenuPlatter") ||
            strstr(name, "_UIPlatter")) {
            return YES;
        }
    }
    for (UIViewController *vc = [SPKUtils nearestViewControllerForView:view];
         vc; vc = vc.parentViewController) {
        if (vc.modalPresentationStyle == UIModalPresentationPopover) {
            return YES;
        }
        const char *name = class_getName([vc class]);
        if (strstr(name, "ContextMenu") || strstr(name, "Popover") ||
            strncmp(name, "_UI", 3) == 0) {
            return YES;
        }
    }
    return NO;
}

// Full candidate check incl. excluded surfaces and modal sheets (a sheet's
// white/black backdrop clearing would leave its text on the gradient).
static BOOL UrstaThemeShouldPaintBackdrop(UIView *view) {
    // Neutrality first: this runs for every view entering a window and
    // on the setBackgroundColor: hot path, and most views are clear or
    // saturated. The candidate/excluded ancestor walks only run for
    // views that could actually paint.
    BOOL neutral = UrstaThemeColorIsNeutralBackdrop(view.backgroundColor, view.traitCollection);
    if (!neutral && view.layer.backgroundColor) {
        neutral = UrstaThemeColorIsNeutralBackdrop(
            [UIColor colorWithCGColor:view.layer.backgroundColor], view.traitCollection);
    }
    // Already painted by us: keep painting (theme color is non-neutral,
    // so without this the next pass would strip its own paint).
    if (!neutral && UrstaThemeViewIsInProfileSurface(view)) {
        neutral = UrstaThemeColorIsProfileSurfaceGray(view.backgroundColor,
                                                      view.traitCollection) ||
                  (view.layer.backgroundColor &&
                   UrstaThemeColorIsProfileSurfaceGray(
                       [UIColor colorWithCGColor:view.layer.backgroundColor],
                       view.traitCollection));
    }
    BOOL alreadyPainted = UrstaThemeStateForView(view, NO)[kUrstaThemePaintApplied] != nil;
    // Top feed header effect view: its backgroundColor is clear (the
    // material does the painting), so neutrality never passes and the
    // bar stayed black. Full-width + near-top is enough evidence.
    if (!neutral && [view isKindOfClass:[UIVisualEffectView class]] &&
        view.window && view.bounds.size.width >= view.window.bounds.size.width * 0.85 &&
        view.bounds.size.height >= 36.0 && view.bounds.size.height <= 140.0 &&
        [view convertPoint:CGPointZero toView:view.window].y <= 140.0) {
        neutral = YES;
    }
    if (!neutral && !alreadyPainted) return NO;
    if (!UrstaThemeViewIsBackdropCandidate(view)) return NO;
    if (UrstaThemeViewIsExcludedSurface(view)) return NO;
    if (UrstaThemeViewIsInPresentedSheet(view)) return NO;
    if (UrstaThemeViewIsInMenuOrPopover(view)) return NO;
    return YES;
}

static BOOL UrstaThemeCachedPaintOn;
static void UrstaThemeRestoreView(UIView *view) {
    UrstaThemeRemovePaint(view);
    UrstaThemeRemoveGradient(view);
    UrstaThemeRemoveBarBackground(view);
    UrstaThemeRemoveCustomTabBarBackground(view);
    UrstaThemeRemoveDarkOverride(view);
    // Only writes an original back over the exact color we applied. A view
    // we never tinted (gradient-only state) or one Instagram recolored
    // meanwhile keeps its current tint -- restoring there would clobber
    // Instagram's newer color with a stale captured one.
    UrstaThemeRestoreTint(view);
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

// Our own settings surfaces stay unpainted so they remain readable. The
// nearest view controller alone is not enough: a scroll surface inside
// settings may report the navigation controller, so every ancestor up to
// the window is checked. A presented settings hierarchy is a separate
// branch, so this cannot exclude Instagram surfaces underneath it.
static BOOL UrstaThemeViewIsOwnSettings(UIView *view) {
    // Ancestor class walk (our container/preview/settings views), then
    // the view's own controller chain. The Ursta prefix matters: the
    // gradient container's dim view is a full-screen black view that
    // the backdrop painter would otherwise clear at high dim values,
    // and the wallpaper preview must never be repainted either.
    for (UIView *ancestor = view; ancestor && ![ancestor isKindOfClass:[UIWindow class]];
         ancestor = ancestor.superview) {
        const char *name = class_getName([ancestor class]);
        if (strncmp(name, "SPK", 3) == 0 || strncmp(name, "Ursta", 5) == 0) {
            return YES;
        }
    }
    for (UIViewController *vc = [SPKUtils nearestViewControllerForView:view];
         vc; vc = vc.parentViewController) {
        NSString *name = NSStringFromClass([vc class]);
        if ([name hasPrefix:@"SPK"] || [name hasPrefix:@"Ursta"]) {
            return YES;
        }
    }
    return NO;
}

// Surfaces the gradient must never paint: our own settings, and system
// sheets/pickers (share sheet, photo picker, ...) whose tables and
// collections would otherwise turn purple with system-colored text on
// top. Instagram's own controllers are IG-prefixed and unaffected.
// Real system sheets/pickers by name. A blanket "UI" prefix also matched
// UIHostingController (Instagram's SwiftUI profile/feed surfaces) and
// UINavigationController/UITabBarController (the root itself), which is
// why the theme only ever reached the tab bar: every screen root was
// "excluded". Hosting and container controllers are Instagram surfaces
// and must paint; only these system controllers stay untouched.
static BOOL UrstaThemeClassIsSystemSheet(NSString *className) {
    static NSSet<NSString *> *systemSheets;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        systemSheets = [NSSet setWithArray:@[
            @"UIActivityViewController", @"UIAlertController",
            @"UIImagePickerController", @"UIDocumentPickerViewController",
            @"UIDocumentBrowserViewController", @"UIPrintInteractionController",
            @"UICloudSharingController", @"UIColorPickerViewController",
            @"UIFontPickerViewController", @"UIReferenceLibraryViewController",
            @"MFMailComposeViewController", @"MFMessageComposeViewController",
            @"PHPickerViewController", @"SFSafariViewController",
            @"CNContactPickerViewController", @"EKEventEditViewController",
            @"QLPreviewController",
        ]];
    });
    return [systemSheets containsObject:className] ||
           [className hasPrefix:@"_UI"] || [className hasPrefix:@"PH"];
}

static BOOL UrstaThemeViewIsExcludedSurface(UIView *view) {
    if (UrstaThemeViewIsOwnSettings(view)) {
        return YES;
    }
    // Walk the controller chain: a hosting controller embedded in a
    // system sheet is still that sheet's surface.
    for (UIViewController *vc = [SPKUtils nearestViewControllerForView:view];
         vc; vc = vc.parentViewController) {
        if (UrstaThemeClassIsSystemSheet(NSStringFromClass([vc class]))) {
            return YES;
        }
    }
    return NO;
}

// A table/collection nested inside a cell (carousel, grid row) is content,
// not a top-level surface: painting it would put purple behind one cell's
// content and clear its background. Only top-level scroll surfaces paint.
static BOOL UrstaThemeViewHasCellAncestor(UIView *view) {
    for (UIView *ancestor = view.superview; ancestor;
         ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:[UITableViewCell class]] ||
            [ancestor isKindOfClass:[UICollectionViewCell class]]) {
            return YES;
        }
    }
    return NO;
}

// Recognised WITHOUT the chat-theme gate, so turning the chat theme off
// can still find these views and restore their tint.
static BOOL UrstaThemeViewIsChatTintSurface(UIView *view, Class threadClass,
                                            Class composerClass) {
    if (UrstaThemeViewIsThreadRoot(view, threadClass)) {
        return YES;
    }
    return composerClass && [view isKindOfClass:composerClass] &&
           UrstaThemeViewIsInThread(view, threadClass);
}

// Bar variant of the excluded-surface check. A bar's nearest view
// controller is its container (navigation/tab controller), so the whole
// responder chain is walked and plain UIKit containers are transparent:
// a share sheet's bar resolves through its UINavigationController to
// UIActivityViewController and is excluded, while Instagram's bars
// resolve through their containers to IG controllers and are not. Our
// own settings (SPK) are reported separately by the caller, which keeps
// the preset tint there instead of restoring.
static BOOL UrstaThemeBarIsOnExcludedSystemSurface(UIView *view) {
    for (UIResponder *responder = view; responder;
         responder = responder.nextResponder) {
        if (![responder isKindOfClass:[UIViewController class]]) {
            continue;
        }
        UIViewController *controller = (UIViewController *)responder;
        if ([controller isKindOfClass:[UINavigationController class]] ||
            [controller isKindOfClass:[UITabBarController class]] ||
            [controller isKindOfClass:[UISplitViewController class]] ||
            [controller isKindOfClass:[UIPageViewController class]]) {
            continue;
        }
        NSString *className = NSStringFromClass([controller class]);
        if (UrstaThemeClassIsSystemSheet(className)) {
            return YES;
        }
        // First real (non-container) controller decides: Instagram's own
        // screen means the bar is Instagram's, whatever sits above it.
        return NO;
    }
    return NO;
}

// Cells and supplementary/header-footer views: paint the view and its
// contentView when nil/clear/neutral (or already ours). Media cells with
// a saturated background keep it; their neutral subviews are reached by
// the backdrop candidate check. paintSubtree is for the didMoveToWindow
// fast path, where no full walk follows; the walk visits subviews itself.
static BOOL UrstaThemeViewIsCellLike(UIView *view) {
    return [view isKindOfClass:[UITableViewCell class]] ||
           [view isKindOfClass:[UICollectionViewCell class]] ||
           [view isKindOfClass:[UICollectionReusableView class]] ||
           [view isKindOfClass:[UITableViewHeaderFooterView class]];
}
static void UrstaThemePaintCellLike(UIView *view, BOOL paintSubtree) {
    // Menu/popover rows are cells too: never paint them (see
    // UrstaThemeViewIsInMenuOrPopover) -- solid material stays readable.
    if (UrstaThemeViewIsInMenuOrPopover(view)) return;
    UIColor *paint = UrstaThemePaintColorForView(view);
    if (UrstaThemeViewBackgroundIsPaintable(view) ||
        UrstaThemeStateForView(view, NO)[kUrstaThemePaintApplied])
        UrstaThemePaintView(view, paint);
    UIView *contentView = nil;
    if ([view isKindOfClass:[UITableViewCell class]])
        contentView = ((UITableViewCell *)view).contentView;
    else if ([view isKindOfClass:[UICollectionViewCell class]])
        contentView = ((UICollectionViewCell *)view).contentView;
    else if ([view isKindOfClass:[UITableViewHeaderFooterView class]])
        contentView = ((UITableViewHeaderFooterView *)view).contentView;
    if (contentView && (UrstaThemeViewBackgroundIsPaintable(contentView) ||
        UrstaThemeStateForView(contentView, NO)[kUrstaThemePaintApplied]))
        UrstaThemePaintView(contentView, paint);
    if (!paintSubtree) return;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithArray:view.subviews];
    while (stack.count > 0) {
        UIView *sub = stack.lastObject;
        [stack removeLastObject];
        if (UrstaThemeShouldPaintBackdrop(sub)) {
            UrstaThemePaintView(sub, UrstaThemePaintColorForView(sub));
        }
        [stack addObjectsFromArray:sub.subviews];
    }
}

// Iterative walk (feed hierarchies are deep). Only the window itself and
// known UIKit bars / Instagram's tab-bar buttons are tinted; everything else
// inherits the window tint where Instagram left its own tint unset. The
// gradient, when on, additionally paints the root view and
// table/collection backgrounds (never the window) and gives the bars a
// purple background with white/lavender items; the chat theme paints the
// DM thread's root view and its table/collection backgrounds and tints
// the thread/composer white/lavender on the purple.
static void UrstaThemeApplyToWindow(UIWindow *window, UIColor *primary, UIColor *secondary,
                                    Class tabButtonClass, NSArray<Class> *tabBarClasses,
                                    Class threadClass, Class composerClass,
                                    BOOL gradientOn, BOOL chatOn) {
    if (window.windowLevel != UIWindowLevelNormal) {
        // Keyboard, alert and other system windows: never tint or paint
        // them, and revert anything of ours that landed there while the
        // window was (or appeared) normal.
        NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
        while (stack.count > 0) {
            UIView *view = stack.lastObject;
            [stack removeLastObject];
            if (UrstaThemeStateForView(view, NO)) {
                UrstaThemeRestoreView(view);
            }
            [stack addObjectsFromArray:view.subviews];
        }
        return;
    }
    UrstaThemeTintView(window, primary, secondary);
    // Guaranteed backdrop: the gradient/wallpaper container also lives in
    // the window BEHIND the root view (index 0, zPosition -1000, pinned),
    // so any surface cleared to transparent always has the theme behind
    // it even if its own root/scroll gradient never installed. It is
    // behind the root view, never above content; our settings present
    // above the root and their own opaque background is SPK-excluded
    // from clearing, so they stay readable. Removed when the background
    // turns off (and by RevertAll via the window's recorded state).
    if (gradientOn || chatOn) {
        NSMutableDictionary *windowState = UrstaThemeStateForView(window, YES);
        UrstaThemeGradientContainerView *backdrop =
            windowState[kUrstaThemeGradientContainer];
        if (!backdrop) {
            backdrop = [[UrstaThemeGradientContainerView alloc]
                initWithFrame:window.bounds];
            windowState[kUrstaThemeGradientContainer] = backdrop;
            windowState[kUrstaThemeGradientScope] =
                @(UrstaThemeGradientScopeMain);
        }
        if (backdrop.superview != window) {
            backdrop.translatesAutoresizingMaskIntoConstraints = NO;
            [window insertSubview:backdrop atIndex:0];
            [NSLayoutConstraint activateConstraints:@[
                [backdrop.topAnchor constraintEqualToAnchor:window.topAnchor],
                [backdrop.leadingAnchor constraintEqualToAnchor:window.leadingAnchor],
                [backdrop.bottomAnchor constraintEqualToAnchor:window.bottomAnchor],
                [backdrop.trailingAnchor constraintEqualToAnchor:window.trailingAnchor],
            ]];
        }
        backdrop.layer.zPosition = -1000.0;
        [backdrop refreshBackground];
    } else {
        UrstaThemeRemoveGradient(window);
    }
    UIView *rootView = window.rootViewController.view;
    // On the purple bars/gradient a preset accent can be unreadable
    // (violet on purple), so bars and chat surfaces use white selected /
    // lavender unselected while their gradient is on. The window tint --
    // and with it content buttons -- keeps the preset accent.
    UIColor *barPrimary = gradientOn ? [UIColor whiteColor] : primary;
    UIColor *barSecondary = gradientOn ? UrstaThemeBarSecondaryColor() : secondary;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
    while (stack.count > 0) {
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        if (view != window) {
            // Detected without the chatOn gate: with the chat theme off
            // these views must still be found so their chat tint and
            // gradient are restored instead of leaking.
            BOOL isThreadRoot = UrstaThemeViewIsThreadRoot(view, threadClass);
            BOOL isBar = [view isKindOfClass:[UITabBar class]] ||
                         [view isKindOfClass:[UINavigationBar class]] ||
                         [view isKindOfClass:[UIToolbar class]];
            BOOL isTabButton = tabButtonClass && [view isKindOfClass:tabButtonClass];
            BOOL isCustomTabBar = UrstaThemeIsCustomTabBar(view, tabBarClasses);
            BOOL isChatSurface = isThreadRoot ||
                (composerClass && [view isKindOfClass:composerClass] &&
                 UrstaThemeViewIsInThread(view, threadClass));
            // Own settings bars are not painted purple, so they also keep
            // the preset tint -- white on their unpainted background
            // would make their buttons invisible. Bars on excluded
            // system surfaces (share sheet, pickers, alerts) are neither
            // painted nor tinted: their tint is restored outright.
            BOOL ownSettingsBar = (isBar || isTabButton || isCustomTabBar) &&
                                  UrstaThemeViewIsOwnSettings(view);
            BOOL excludedBar = (isBar || isTabButton || isCustomTabBar) &&
                               !ownSettingsBar &&
                               UrstaThemeBarIsOnExcludedSystemSurface(view);
            if (excludedBar) {
                UrstaThemeRestoreTint(view);
            } else if (isBar || isTabButton || isCustomTabBar) {
                UrstaThemeTintView(view,
                                   ownSettingsBar ? primary : barPrimary,
                                   ownSettingsBar ? secondary : barSecondary);
            } else if (isChatSurface) {
                if (chatOn) {
                    UrstaThemeTintView(view, [UIColor whiteColor],
                                       UrstaThemeBarSecondaryColor());
                    UrstaThemeStateForView(view, YES)[kUrstaThemeChatTint] = @YES;
                } else if (UrstaThemeStateForView(view, NO)[kUrstaThemeChatTint]) {
                    UrstaThemeRestoreTint(view);
                }
            }
            if (isBar || isCustomTabBar) {
                // Own settings and excluded system bars keep their own
                // background; every other bar is purple exactly while
                // the main gradient is on, and restored the moment it
                // turns off.
                BOOL paintBar = gradientOn && !ownSettingsBar && !excludedBar;
                if (isBar) {
                    if (paintBar) {
                        UrstaThemeApplyBarBackground(view);
                    } else {
                        UrstaThemeRemoveBarBackground(view);
                    }
                }
                if (isCustomTabBar) {
                    if (paintBar) {
                        UrstaThemeApplyCustomTabBarBackground(view);
                    } else {
                        UrstaThemeRemoveCustomTabBarBackground(view);
                    }
                }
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
                BOOL excluded = UrstaThemeViewIsExcludedSurface(view) ||
                                UrstaThemeViewIsInMenuOrPopover(view);
                // Only top-level scroll surfaces paint; a table/collection
                // nested in a cell is that cell's content.
                BOOL nestedInCell = isScrollSurface &&
                                    UrstaThemeViewHasCellAncestor(view);
                BOOL desired = ((gradientOn && (scope & UrstaThemeGradientScopeMain)) ||
                                (chatOn && (scope & UrstaThemeGradientScopeChat))) &&
                               !excluded && !nestedInCell;
                if (desired) {
                    UrstaThemeApplyGradient(view, scope);
                } else {
                    UrstaThemeRemoveGradient(view);
                }
                // Root/thread views force dark appearance while their
                // gradient is on, so light-mode dynamic colors do not
                // render black-on-purple. Scroll surfaces inherit the
                // trait from the root/thread view above them.
                NSUInteger overrideScope = 0;
                if (view == rootView && gradientOn) {
                    overrideScope |= UrstaThemeGradientScopeMain;
                }
                if (isThreadRoot && chatOn) {
                    overrideScope |= UrstaThemeGradientScopeChat;
                }
                if (overrideScope && !excluded) {
                    UrstaThemeApplyDarkOverride(view, overrideScope);
                } else if (view == rootView || isThreadRoot) {
                    UrstaThemeRemoveDarkOverride(view);
                }
            }
        }

            // Direct paint: transparency never reached IG's opaque
            // surfaces (feed stayed black). Neutral backdrops (from 8%
            // of the window width) and neutral cells/supplementary
            // views are painted the theme color outright -- or cleared
            // in wallpaper mode; media/buttons/text are never
            // candidates, and a view's backgroundColor always draws
            // behind its subviews, so content stays on top.
            if ((gradientOn || chatOn) && view != window &&
                !UrstaThemeViewIsExcludedSurface(view) &&
                !UrstaThemeViewIsInMenuOrPopover(view) &&
                UrstaThemeViewIsCellLike(view)) {
                UrstaThemePaintCellLike(view, NO);
            } else if ((gradientOn || chatOn) && UrstaThemeShouldPaintBackdrop(view)) {
                UrstaThemePaintView(view, UrstaThemePaintColorForView(view));
            } else if (UrstaThemeStateForView(view, NO)[kUrstaThemePaintApplied]) {
                // Theme off, or surface became excluded/ineligible.
                UrstaThemeRemovePaint(view);
            }
        [stack addObjectsFromArray:view.subviews];
    }
}

// MARK: - Re-apply on navigation
//
// Pushing a screen creates new bars/tables/collections that no
// notification announces. A single UIView didMoveToWindow hook watches
// for exactly the surface classes the walk paints/tints and schedules a
// coalesced re-apply; everything else (including our own gradient
// container, a plain UIView) is filtered out before any work happens, so
// applying -- which only inserts that container, sets backgroundViews,
// tints and appearances, never adds a window or a filtered surface --
// cannot retrigger itself. The hook is installed unconditionally but
// self-gates on a cached enabled flag (one load, no preference read) so
// it costs nothing while the theme is off and starts working the moment
// the settings toggle applies the theme. A UIWindow
// traitCollectionDidChange hook covers light/dark flips the same way;
// the dark override is set on root/thread views, never the window, so it
// cannot feed back into that hook either.

static BOOL UrstaThemeEnabledCached;
static BOOL UrstaThemeApplying;
static BOOL UrstaThemeReapplyPending;
static BOOL UrstaThemeReapplyNeededAfterApply;

static void UrstaThemeApplyOnMainQueue(void);
static void UrstaThemeApplyOnMainQueueBody(void);

static void UrstaThemeScheduleReapply(void) {
    if (!UrstaThemeEnabledCached || UrstaThemeReapplyPending) {
        return;
    }
    if (UrstaThemeApplying) {
        // A filtered surface landed mid-apply, after the walk may have
        // passed it: run once more when this apply finishes.
        UrstaThemeReapplyNeededAfterApply = YES;
        return;
    }
    UrstaThemeReapplyPending = YES;
    // Debounced: a push animation adds its surfaces over several frames;
    // one apply after they settle replaces one per surface.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.08 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       UrstaThemeReapplyPending = NO;
                       if (UrstaThemeEnabledCached) {
                           UrstaThemeApplyOnMainQueue();
                       }
                   });
}

static void UrstaThemeApplyOnMainQueue(void) {
    if (UrstaThemeApplying) {
        UrstaThemeReapplyNeededAfterApply = YES;
        return;
    }
    UrstaThemeApplying = YES;
    UrstaThemeApplyOnMainQueueBody();
    UrstaThemeApplying = NO;
    if (UrstaThemeReapplyNeededAfterApply) {
        UrstaThemeReapplyNeededAfterApply = NO;
        UrstaThemeScheduleReapply();
    }
}

typedef void (*UrstaThemeVoidIMP)(id, SEL);
static UrstaThemeVoidIMP UrstaThemeOriginalDidMoveToWindow;

static void UrstaThemeDidMoveToWindow(UIView *view, SEL _cmd) {
    if (UrstaThemeOriginalDidMoveToWindow) {
        UrstaThemeOriginalDidMoveToWindow(view, _cmd);
    }
    if (!UrstaThemeEnabledCached) {
        return;
    }
    UIWindow *window = view.window;
    if (!window || window.windowLevel != UIWindowLevelNormal) {
        return;
    }
    UrstaThemeApplyKeyboardAppearanceToView(view);
    if (UrstaThemeCachedPaintOn && !UrstaThemeViewIsExcludedSurface(view) &&
        !UrstaThemeViewIsInMenuOrPopover(view)) {
        if (UrstaThemeViewIsCellLike(view)) {
            // Paint the cell/supplementary view and its neutral
            // backdrop stack so the theme shows between/around content
            // while scrolling, without a full walk per reused cell.
            UrstaThemePaintCellLike(view, YES);
            return;
        }
        if (UrstaThemeShouldPaintBackdrop(view)) {
            UrstaThemePaintView(view, UrstaThemePaintColorForView(view));
        }
    }
    if (![view isKindOfClass:[UITableView class]] &&
        ![view isKindOfClass:[UICollectionView class]] &&
        ![view isKindOfClass:[UINavigationBar class]] &&
        ![view isKindOfClass:[UIToolbar class]] &&
        ![view isKindOfClass:[UITabBar class]]) {
        return;
    }
    // Cell-nested scroll surfaces churn on every reuse and are never
    // painted; they must not schedule applies either.
    if (UrstaThemeViewHasCellAncestor(view)) {
        return;
    }
    UrstaThemeScheduleReapply();
}

typedef void (*UrstaThemeTraitIMP)(id, SEL, UITraitCollection *);
static UrstaThemeTraitIMP UrstaThemeOriginalTraitCollectionDidChange;

static void UrstaThemeTraitCollectionDidChange(UIWindow *window, SEL _cmd,
                                               UITraitCollection *previous) {
    if (UrstaThemeOriginalTraitCollectionDidChange) {
        UrstaThemeOriginalTraitCollectionDidChange(window, _cmd, previous);
    }
    if (!UrstaThemeEnabledCached ||
        window.windowLevel != UIWindowLevelNormal ||
        previous.userInterfaceStyle == window.traitCollection.userInterfaceStyle) {
        return;
    }
    UrstaThemeScheduleReapply();
}

// Same manual swizzle shape as SPKIGAlertPresenter: add the method to the
// class if it only inherits it, otherwise replace its implementation;
// either way the original IMP is kept and always called first.
static void UrstaThemeSwizzle(Class cls, SEL selector, IMP replacement,
                              IMP *original) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method) {
        return;
    }
    const char *types = method_getTypeEncoding(method);
    IMP originalIMP = method_getImplementation(method);
    if (class_addMethod(cls, selector, replacement, types)) {
        *original = originalIMP;
    } else {
        *original = method_setImplementation(method, replacement);
    }
}


// MARK: - Semantic color layer (RyukGram analysis 2026-12-16)
//
// RyukGram themes at IG's color source instead of painting views, which
// is why its gradient reaches headers/separators our paint walk misses
// (black strips). First step here: swizzle UIKit's semantic color
// factories so any surface IG colors from them inherits the theme.
// Strictly gated: theme enabled + paint on + no wallpaper (wallpaper
// mode clears surfaces onto the image instead). Originals always kept
// and returned whenever the gate is off, so turning the theme off
// restores stock colors for every future lookup. The positioned paint
// walk stays: it alone knows each surface's Y in the divided gradient.
typedef UIColor *(*UrstaThemeColorIMP)(id, SEL);
static BOOL UrstaThemeSemanticActive(void) {
    return UrstaThemeEnabledCached && UrstaThemeCachedPaintOn &&
           !UrstaThemeWallpaperActive();
}
static UIColor *UrstaThemeSemanticBackground(CGFloat t, CGFloat scale) {
    UIColor *base = UrstaThemeSampleGradientColor(
        UrstaThemeGradientColorsForView(nil), t);
    if (!base)
        return nil;
    return scale == 1.0 ? base : UrstaThemeScaledColor(base, scale);
}
#define URSTA_SEMANTIC_COLOR(NAME, EXPR)                                       \
    static UrstaThemeColorIMP UrstaThemeOriginal_##NAME;                       \
    static UIColor *UrstaThemeSemantic_##NAME(id self, SEL _cmd) {             \
        if (UrstaThemeSemanticActive()) {                                      \
            UIColor *color = (EXPR);                                           \
            if (color)                                                         \
                return color;                                                  \
        }                                                                      \
        return UrstaThemeOriginal_##NAME(self, _cmd);                          \
    }
URSTA_SEMANTIC_COLOR(systemBackgroundColor,
                     UrstaThemeSemanticBackground(0.42, 1.0))
URSTA_SEMANTIC_COLOR(secondarySystemBackgroundColor,
                     UrstaThemeSemanticBackground(0.42, 1.18))
URSTA_SEMANTIC_COLOR(tertiarySystemBackgroundColor,
                     UrstaThemeSemanticBackground(0.42, 1.36))
URSTA_SEMANTIC_COLOR(systemGroupedBackgroundColor,
                     UrstaThemeSemanticBackground(0.30, 1.0))
URSTA_SEMANTIC_COLOR(secondarySystemGroupedBackgroundColor,
                     UrstaThemeSemanticBackground(0.42, 1.18))
URSTA_SEMANTIC_COLOR(tertiarySystemGroupedBackgroundColor,
                     UrstaThemeSemanticBackground(0.42, 1.36))
URSTA_SEMANTIC_COLOR(separatorColor,
                     [UIColor colorWithWhite:1.0 alpha:0.18])
URSTA_SEMANTIC_COLOR(opaqueSeparatorColor,
                     UrstaThemeSemanticBackground(0.42, 1.45))
URSTA_SEMANTIC_COLOR(labelColor, [UIColor whiteColor])
URSTA_SEMANTIC_COLOR(secondaryLabelColor,
                     [UIColor colorWithWhite:1.0 alpha:0.72])
URSTA_SEMANTIC_COLOR(tertiaryLabelColor,
                     [UIColor colorWithWhite:1.0 alpha:0.48])
#undef URSTA_SEMANTIC_COLOR

static void UrstaThemeSwizzleClassMethod(Class cls, SEL selector,
                                         IMP replacement, IMP *original) {
    Method method = cls ? class_getClassMethod(cls, selector) : NULL;
    if (!method)
        return;
    Class meta = object_getClass(cls);
    const char *types = method_getTypeEncoding(method);
    IMP originalIMP = method_getImplementation(method);
    if (class_addMethod(meta, selector, replacement, types)) {
        *original = originalIMP;
    } else {
        *original = method_setImplementation(method, replacement);
    }
}

static void UrstaThemeInstallSemanticColorHooks(void) {
#define URSTA_INSTALL_SEMANTIC(NAME)                                           \
    UrstaThemeSwizzleClassMethod(                                              \
        [UIColor class], @selector(NAME),                                      \
        (IMP)UrstaThemeSemantic_##NAME,                                        \
        (IMP *)&UrstaThemeOriginal_##NAME)
    URSTA_INSTALL_SEMANTIC(systemBackgroundColor);
    URSTA_INSTALL_SEMANTIC(secondarySystemBackgroundColor);
    URSTA_INSTALL_SEMANTIC(tertiarySystemBackgroundColor);
    URSTA_INSTALL_SEMANTIC(systemGroupedBackgroundColor);
    URSTA_INSTALL_SEMANTIC(secondarySystemGroupedBackgroundColor);
    URSTA_INSTALL_SEMANTIC(tertiarySystemGroupedBackgroundColor);
    URSTA_INSTALL_SEMANTIC(separatorColor);
    URSTA_INSTALL_SEMANTIC(opaqueSeparatorColor);
    URSTA_INSTALL_SEMANTIC(labelColor);
    URSTA_INSTALL_SEMANTIC(secondaryLabelColor);
    URSTA_INSTALL_SEMANTIC(tertiaryLabelColor);
#undef URSTA_INSTALL_SEMANTIC
}

typedef void (*UrstaThemeAppearIMP)(id, SEL, BOOL);
static UrstaThemeAppearIMP UrstaThemeOriginalViewWillAppear;
static void UrstaThemeViewWillAppear(UIViewController *vc, SEL _cmd, BOOL animated){
    if(UrstaThemeOriginalViewWillAppear) UrstaThemeOriginalViewWillAppear(vc,_cmd,animated);
    if(UrstaThemeEnabledCached) UrstaThemeScheduleReapply();
}
typedef void (*UrstaThemeSetBgIMP)(id, SEL, UIColor *);
static UrstaThemeSetBgIMP UrstaThemeOriginalSetBackgroundColor;
static void UrstaThemeSetBackgroundColor(UIView *view, SEL _cmd, UIColor *color) {
    // Hot path: cheap gates first, original always called.
    // Exception guard: this swizzle runs inside IG's own layout (e.g.
    // opening the comments sheet); a theme failure must never crash IG.
    @try {
    if (!UrstaThemePaintingInternal && UrstaThemeCachedPaintOn && color &&
        (UrstaThemeColorIsNeutralBackdrop(color, view.traitCollection) ||
         (UrstaThemeViewIsInProfileSurface(view) &&
          UrstaThemeColorIsProfileSurfaceGray(color, view.traitCollection))) &&
        UrstaThemeViewIsBackdropCandidate(view) &&
        !UrstaThemeViewIsExcludedSurface(view) &&
        !UrstaThemeViewIsInPresentedSheet(view) &&
        !UrstaThemeViewIsInMenuOrPopover(view)) {
        // IG repainting a large surface neutral/black: paint theme color
        // instead, recording IG's color as the restore original.
        NSMutableDictionary *state = UrstaThemeStateForView(view, YES);
        UIColor *paint = UrstaThemePaintColorForView(view);
        if (!paint) { UrstaThemeOriginalSetBackgroundColor(view, _cmd, color); return; }
        state[kUrstaThemePaintOriginal] = color;
        state[kUrstaThemePaintApplied] = paint;
        UrstaThemeOriginalSetBackgroundColor(view, _cmd, paint);
        if (view.layer.backgroundColor) {
            UIColor *layerColor =
                [UIColor colorWithCGColor:view.layer.backgroundColor];
            if (UrstaThemeColorIsNeutralBackdrop(layerColor, view.traitCollection) ||
                [layerColor isEqual:[UIColor clearColor]]) {
                if (![layerColor isEqual:state[kUrstaThemePaintLayerApplied]])
                    state[kUrstaThemePaintLayerOriginal] = layerColor;
                state[kUrstaThemePaintLayerApplied] = paint;
                view.layer.backgroundColor = paint.CGColor;
            }
        }
        return;
    }
    } @catch (__unused NSException *exception) {
    }
    UrstaThemeOriginalSetBackgroundColor(view, _cmd, color);
}

static void UrstaThemeInstallNavigationHooks(void) {
    UrstaThemeInstallSemanticColorHooks();
    UrstaThemeSwizzle([UIView class], @selector(setBackgroundColor:),
                      (IMP)UrstaThemeSetBackgroundColor,
                      (IMP *)&UrstaThemeOriginalSetBackgroundColor);
    UrstaThemeSwizzle([UIViewController class], @selector(viewWillAppear:),
                      (IMP)UrstaThemeViewWillAppear,(IMP *)&UrstaThemeOriginalViewWillAppear);
    UrstaThemeSwizzle([UIView class], @selector(didMoveToWindow),
                      (IMP)UrstaThemeDidMoveToWindow,
                      (IMP *)&UrstaThemeOriginalDidMoveToWindow);
    UrstaThemeSwizzle([UIWindow class],
                      @selector(traitCollectionDidChange:),
                      (IMP)UrstaThemeTraitCollectionDidChange,
                      (IMP *)&UrstaThemeOriginalTraitCollectionDidChange);
}

static void UrstaThemeApplyAppearanceAndKeyboard(void) {
    NSString *appearance = [SPKUtils getStringPref:@"ursta_theme_appearance"];
    UIUserInterfaceStyle style = UIUserInterfaceStyleUnspecified;
    if ([appearance isEqualToString:@"light"])
        style = UIUserInterfaceStyleLight;
    else if ([appearance isEqualToString:@"dark"])
        style = UIUserInterfaceStyleDark;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]])
            continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows)
            if (window.windowLevel == UIWindowLevelNormal)
                window.overrideUserInterfaceStyle = style;
    }
    NSString *keyboard = [SPKUtils getStringPref:@"ursta_theme_keyboard"];
    UIKeyboardAppearance kb = UIKeyboardAppearanceDefault;
    if ([keyboard isEqualToString:@"dark"])
        kb = UIKeyboardAppearanceDark;
    else if ([keyboard isEqualToString:@"light"])
        kb = UIKeyboardAppearanceLight;
    // No global appearance proxies (see crash note above): cache the
    // value; the theme walk applies it per text-input instance.
    UrstaThemeCachedKeyboardAppearance = kb;
}

static void UrstaThemeApplyOnMainQueueBody(void) {
    UrstaThemeApplyAppearanceAndKeyboard();
    // getBoolPref already honors the master "disable all" overlay via the
    // registered default (NO); safe-startup mode is checked explicitly.
    if (![SPKUtils getBoolPref:kUrstaThemeEnabledKey] || SPKStabilityGuardIsSafeStartupMode()) {
        UrstaThemeEnabledCached = NO;
        UrstaThemeCachedPaintOn = NO;
        UrstaThemeRevertAll();
        return;
    }
    UrstaThemeEnabledCached = YES;
    // Every full apply re-checks the wallpaper file once (the 2s cache
    // then serves the hot path), so a just-written/removed wallpaper
    // can never be painted over by a stale active flag.
    UrstaThemeInvalidateWallpaperCache(NO);
    const UrstaThemePreset *preset = UrstaThemeCurrentPreset();
    UIColor *primary = UrstaThemePrimaryColor(preset);
    UIColor *secondary = UrstaThemeSecondaryColor(preset);
    // A set wallpaper implies the background is on: the file's
    // existence is explicit user intent, and the container/paint-clear
    // must not silently vanish because the gradient toggle (a separate
    // switch in another settings page) is off. The master switch above
    // still gates everything. Removing the wallpaper returns control
    // to the gradient toggle.
    BOOL wallpaperOn = UrstaThemeWallpaperActive();
    BOOL gradientOn = [SPKUtils getBoolPref:kUrstaThemeGradientKey] || wallpaperOn;
    BOOL chatOn = [SPKUtils getBoolPref:kUrstaThemeChatKey];
    UrstaThemeCachedPaintOn = gradientOn || chatOn;
    // Resolved by name and nil-checked: if a future Instagram renames the
    // classes, tab buttons fall back to inheriting the window tint and the
    // chat theme does not apply.
    Class tabButtonClass = objc_getClass("IGTabBarButton");
    // Custom tab-bar implementations declared in InstagramHeaders.h;
    // resolved by name and nil-checked like the rest.
    NSMutableArray<Class> *tabBarClasses = [NSMutableArray array];
    for (NSString *name in @[ @"IGTabBar", @"IGLiquidGlassInteractiveTabBar",
                              @"IGNativeTabBar" ]) {
        Class tabBarClass = NSClassFromString(name);
        if (tabBarClass) {
            [tabBarClasses addObject:tabBarClass];
        }
    }
    Class threadClass = NSClassFromString(@"IGDirectThreadViewController");
    Class composerClass = objc_getClass("IGDirectComposer");
    // Gradients/bar backgrounds/chat tints/dark overrides on views no
    // longer in a window (discarded screens) cannot be reached by the
    // walk; drop the ones whose option just turned off -- or whose view
    // stopped being a chat surface -- so a reused view cannot resurface
    // still painted or white-tinted.
    for (UIView *view in UrstaThemeTintedViews().allObjects) {
        NSMutableDictionary *state = UrstaThemeStateForView(view, NO);
        if (!state) {
            continue;
        }
        if (!gradientOn) {
            UrstaThemeRemoveBarBackground(view);
            UrstaThemeRemoveCustomTabBarBackground(view);
        }
        if (state[kUrstaThemeChatTint] &&
            (!chatOn ||
             !UrstaThemeViewIsChatTintSurface(view, threadClass, composerClass))) {
            UrstaThemeRestoreTint(view);
        }
        if (state[kUrstaThemeAppliedOverrideStyle]) {
            NSUInteger overrideScope =
                [state[kUrstaThemeOverrideScope] unsignedIntegerValue];
            BOOL keepOverride =
                (gradientOn && (overrideScope & UrstaThemeGradientScopeMain)) ||
                (chatOn && (overrideScope & UrstaThemeGradientScopeChat));
            if (!keepOverride) {
                UrstaThemeRemoveDarkOverride(view);
            }
        }
        if (!state[kUrstaThemeGradientContainer]) {
            continue;
        }
        NSUInteger scope = [state[kUrstaThemeGradientScope] unsignedIntegerValue];
        BOOL keep = (gradientOn && (scope & UrstaThemeGradientScopeMain)) ||
                    (chatOn && (scope & UrstaThemeGradientScopeChat));
        if (!keep) {
            UrstaThemeRemoveGradient(view);
        }
    }
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            UrstaThemeApplyToWindow(window, primary, secondary, tabButtonClass,
                                    tabBarClasses, threadClass, composerClass,
                                    gradientOn, chatOn);
        }
    }
    SPKLog(@"UrstaTheme", @"Applied preset %s gradient=%d chat=%d wallpaper=%d",
           preset->identifier, gradientOn, chatOn, wallpaperOn);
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
        // Re-apply on the moments new windows can appear or the
        // effective preference can change, plus the navigation hooks
        // above for surfaces pushed between those moments. No Instagram
        // class is swizzled -- only UIView/UIWindow, gated on the theme
        // being enabled.
        UrstaThemeInstallNavigationHooks();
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

// MARK: - Custom background image picker + preview
//
// ابو العبد (2026-12-15): picking a wallpaper from the gallery must show a
// preview first («خلي معاينة ويقدر يشوفها») — full-screen image as the app
// background mock with a live dim slider; the file is written and the theme
// enabled only on Apply. Cancel changes nothing.

// A view controller that can actually present right now, or nil while a
// presentation/dismissal is in flight. The old top-VC walk returned the
// PHPicker itself while it was being dismissed (loadObject completes
// fast, dismissal takes ~0.35s), so presenting the preview on it was
// silently dropped by UIKit and picking a wallpaper did nothing at all.
static UIViewController *UrstaThemePresentableTopViewController(void) {
    UIWindow *keyWindow = nil;
    UIWindow *fallbackWindow = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.windowLevel != UIWindowLevelNormal ||
                window.hidden || !window.rootViewController) continue;
            if (window.isKeyWindow) keyWindow = window;
            else if (!fallbackWindow) fallbackWindow = window;
        }
    }
    UIViewController *top = (keyWindow ?: fallbackWindow).rootViewController;
    while (top.presentedViewController) {
        if (top.presentedViewController.isBeingDismissed) return nil;
        top = top.presentedViewController;
    }
    if (!top || top.isBeingDismissed || top.isBeingPresented ||
        !top.view.window) {
        return nil;
    }
    return top;
}

// Present with retries while transitions settle. onFailure runs only
// after every attempt failed, so callers can fall back (wallpaper:
// apply directly) instead of silently losing the user's pick.
static void UrstaThemePresentViewController(UIViewController *viewController,
                                            NSInteger attemptsLeft,
                                            BOOL (^isFinished)(void),
                                            void (^onFailure)(void)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (viewController.presentingViewController ||
            viewController.view.window) {
            return; // Already presented by an earlier attempt.
        }
        UIViewController *top = UrstaThemePresentableTopViewController();
        if (top) {
            [top presentViewController:viewController animated:YES completion:nil];
            // Verify on the next runloop that it really landed: a
            // presentation UIKit drops (presenter mid-transition) never
            // sets presentingViewController. Checking later than this
            // would mistake a fast user cancel for a dropped present
            // and re-present what they just dismissed.
            dispatch_async(dispatch_get_main_queue(), ^{
                if (viewController.presentingViewController ||
                    viewController.view.window ||
                    (isFinished && isFinished())) {
                    return;
                }
                if (attemptsLeft > 0) {
                    UrstaThemePresentViewController(viewController, attemptsLeft - 1, isFinished, onFailure);
                } else if (onFailure) {
                    onFailure();
                }
            });
            return;
        }
        if (attemptsLeft > 0) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                UrstaThemePresentViewController(viewController, attemptsLeft - 1, isFinished, onFailure);
            });
        } else {
            SPKLog(@"UrstaTheme", @"No presentable view controller for %@",
                   NSStringFromClass([viewController class]));
            if (onFailure) onFailure();
        }
    });
}

static void UrstaThemeApplyPickedWallpaper(UIImage *image, CGFloat dim) {
    if (!image || image.size.width <= 0 || image.size.height <= 0) {
        SPKLog(@"UrstaTheme", @"Wallpaper apply: empty image, nothing written");
        return;
    }
    dim = MIN(0.8, MAX(0.0, dim));
    // Always redraw at scale 1 capped to 1600px: normalizes EXIF
    // orientation (a portrait pick must not come back rotated) and
    // guarantees a CGImage-backed bitmap JPEG encoding cannot fail on.
    CGFloat maxDim = 1600.0;
    CGFloat scale = MIN(1.0, maxDim / MAX(image.size.width, image.size.height));
    CGSize size = CGSizeMake(MAX(1.0, image.size.width * scale),
                             MAX(1.0, image.size.height * scale));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1.0;
    format.opaque = YES;
    UIImage *normalized = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [image drawInRect:CGRectMake(0, 0, size.width, size.height)];
            (void)c;
        }];
    NSData *data = UIImageJPEGRepresentation(normalized ?: image, 0.85);
    NSString *path = UrstaThemeBackgroundImagePath();
    [[NSFileManager defaultManager]
        createDirectoryAtPath:[path stringByDeletingLastPathComponent]
        withIntermediateDirectories:YES attributes:nil error:nil];
    NSError *writeError = nil;
    BOOL written = data.length > 0 &&
        [data writeToFile:path options:NSDataWritingAtomic error:&writeError];
    // Verify the file on disk decodes before enabling anything: a
    // written-but-unreadable file would clear surfaces onto nothing.
    UIImage *verify = written ? [UIImage imageWithContentsOfFile:path] : nil;
    SPKLog(@"UrstaTheme", @"Wallpaper apply written=%d bytes=%lu verified=%d dim=%.2f error=%@",
           written, (unsigned long)data.length, verify != nil, dim, writeError);
    if (!verify) return;
    UrstaThemeInvalidateWallpaperCache(YES);
    // A picked wallpaper must show immediately, even if the theme
    // master/background switches were off: turn on everything it needs
    // instead of hiding behind two switches. Written to both the
    // effective (per-account) and global keys, because the wallpaper
    // file itself is global: if the account PK was unresolved at pick
    // time the write would land global while a later per-account read
    // saw an explicit off, and the wallpaper would never show. Other
    // accounts' explicit values still win over the global value.
    NSNumber *storedDim = @(dim >= 0.02 ? dim * 100.0 : dim);
    SPKPreferenceSetObject(@YES, kUrstaThemeEnabledKey);
    SPKPreferenceSetObject(@YES, kUrstaThemeGradientKey);
    SPKPreferenceSetObject(storedDim, kUrstaThemeBackgroundDimKey);
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:@YES forKey:kUrstaThemeEnabledKey];
    [defaults setObject:@YES forKey:kUrstaThemeGradientKey];
    [defaults setObject:storedDim forKey:kUrstaThemeBackgroundDimKey];
    [defaults synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
    // Belt and braces: apply directly too, in case the change observer
    // was never registered. Apply is idempotent.
    UrstaThemeApply();
}

@interface UrstaWallpaperPreviewViewController : UIViewController
@property (nonatomic, strong) UIImage *wallpaperImage;
/// Set the moment Apply/Cancel is tapped, so the presentation retry
/// logic never mistakes a quick cancel for a dropped presentation.
@property (nonatomic) BOOL urstaDidFinishHandling;
@end

@implementation UrstaWallpaperPreviewViewController {
    UIImageView *_imageView;
    UIView *_dimView;
    UISlider *_dimSlider;
    UILabel *_titleLabel;
    UILabel *_dimLabel;
    UIButton *_applyButton;
    UIButton *_cancelButton;
    UIView *_mockTabBar;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    _imageView = [[UIImageView alloc] initWithImage:self.wallpaperImage];
    _imageView.contentMode = UIViewContentModeScaleAspectFill;
    _imageView.clipsToBounds = YES;
    [self.view addSubview:_imageView];

    _dimView = [[UIView alloc] init];
    [self.view addSubview:_dimView];

    // Mock app chrome so readability over the wallpaper can be judged:
    // a title, two translucent content cards and a floating tab-bar pill.
    _titleLabel = [[UILabel alloc] init];
    _titleLabel.text = SPKL(@"URSTA_THEME_BG_PREVIEW_TITLE");
    _titleLabel.font = [UIFont boldSystemFontOfSize:22.0];
    _titleLabel.textColor = [UIColor whiteColor];
    _titleLabel.shadowColor = [UIColor colorWithWhite:0 alpha:0.5];
    _titleLabel.shadowOffset = CGSizeMake(0, 1);
    [self.view addSubview:_titleLabel];

    for (NSInteger i = 0; i < 2; i++) {
        UIView *card = [[UIView alloc] init];
        card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
        card.layer.cornerRadius = 16.0;
        card.tag = 100 + i;
        [self.view addSubview:card];
    }

    _mockTabBar = [[UIView alloc] init];
    _mockTabBar.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    _mockTabBar.layer.cornerRadius = 28.0;
    _mockTabBar.layer.borderWidth = 0.5;
    _mockTabBar.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    [self.view addSubview:_mockTabBar];

    _dimLabel = [[UILabel alloc] init];
    _dimLabel.text = SPKL(@"URSTA_THEME_BG_DIM_TITLE");
    _dimLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
    _dimLabel.textColor = [UIColor whiteColor];
    _dimLabel.shadowColor = [UIColor colorWithWhite:0 alpha:0.5];
    _dimLabel.shadowOffset = CGSizeMake(0, 1);
    [self.view addSubview:_dimLabel];

    CGFloat dim = [SPKUtils getDoublePref:kUrstaThemeBackgroundDimKey];
    dim = dim > 1.0 ? dim / 100.0 : MAX(0.0, dim); // 0 means no dimming
    _dimSlider = [[UISlider alloc] init];
    _dimSlider.minimumValue = 0.0;
    _dimSlider.maximumValue = 0.8;
    _dimSlider.value = (float)MIN(dim, 0.8);
    [_dimSlider addTarget:self action:@selector(dimSliderChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_dimSlider];
    [self dimSliderChanged];

    _cancelButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_cancelButton setTitle:SPKL(@"ALERT_ACTION_CANCEL") forState:UIControlStateNormal];
    _cancelButton.titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    [_cancelButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _cancelButton.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    _cancelButton.layer.cornerRadius = 24.0;
    [_cancelButton addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_cancelButton];

    _applyButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [_applyButton setTitle:SPKL(@"URSTA_THEME_BG_APPLY_TITLE") forState:UIControlStateNormal];
    _applyButton.titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightBold];
    [_applyButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _applyButton.backgroundColor = [UIColor systemBlueColor];
    _applyButton.layer.cornerRadius = 24.0;
    [_applyButton addTarget:self action:@selector(applyTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_applyButton];
}

- (void)dimSliderChanged {
    _dimView.backgroundColor = [UIColor colorWithWhite:0 alpha:_dimSlider.value];
}

- (void)applyTapped {
    self.urstaDidFinishHandling = YES;
    UIImage *image = self.wallpaperImage;
    CGFloat dim = _dimSlider.value;
    [self dismissViewControllerAnimated:YES completion:^{
        UrstaThemeApplyPickedWallpaper(image, dim);
    }];
}

- (void)cancelTapped {
    self.urstaDidFinishHandling = YES;
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    CGFloat margin = 20.0;
    CGFloat width = bounds.size.width - margin * 2.0;
    CGFloat safeTop = self.view.safeAreaInsets.top;
    CGFloat safeBottom = self.view.safeAreaInsets.bottom;

    _imageView.frame = bounds;
    _dimView.frame = bounds;
    _titleLabel.frame = CGRectMake(margin, safeTop + 16.0, width, 30.0);

    CGFloat cardY = safeTop + 70.0;
    for (NSInteger i = 0; i < 2; i++) {
        UIView *card = [self.view viewWithTag:100 + i];
        card.frame = CGRectMake(margin, cardY + i * 116.0, width, 100.0);
    }

    CGFloat buttonsY = bounds.size.height - safeBottom - 64.0;
    CGFloat buttonWidth = (width - 12.0) / 2.0;
    _cancelButton.frame = CGRectMake(margin, buttonsY, buttonWidth, 48.0);
    _applyButton.frame = CGRectMake(margin + buttonWidth + 12.0, buttonsY, buttonWidth, 48.0);

    _dimSlider.frame = CGRectMake(margin, buttonsY - 44.0, width, 32.0);
    _dimLabel.frame = CGRectMake(margin, buttonsY - 72.0, width, 22.0);
    _mockTabBar.frame = CGRectMake(margin + 30.0, buttonsY - 140.0, width - 60.0, 56.0);
}

@end

@interface UrstaThemePickerDelegate : NSObject <PHPickerViewControllerDelegate>
@end
@implementation UrstaThemePickerDelegate

- (void)presentPreviewForImage:(UIImage *)image {
    if (!image) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UrstaWallpaperPreviewViewController *preview =
            [[UrstaWallpaperPreviewViewController alloc] init];
        preview.wallpaperImage = image;
        preview.modalPresentationStyle = UIModalPresentationFullScreen;
        // Retry while the picker dismissal / settings transitions
        // settle; if the preview truly cannot present, apply the pick
        // directly with the current dim instead of losing it silently.
        UrstaThemePresentViewController(preview, 8,
            ^BOOL { return preview.urstaDidFinishHandling; },
            ^{
                SPKLog(@"UrstaTheme", @"Wallpaper preview could not present; applying directly");
                CGFloat dim = [SPKUtils getDoublePref:kUrstaThemeBackgroundDimKey];
                dim = dim > 1.0 ? dim / 100.0 : MAX(0.0, dim);
                UrstaThemeApplyPickedWallpaper(image, dim);
            });
    });
}

// Load the picked image through every representation the provider
// offers, in order: UIImage object, then data for each registered
// image type (a provider may register only public.heic/jpeg/png, for
// which a public.image data request can fail), then a file copy.
- (void)loadImageFromProvider:(NSItemProvider *)provider
                   typeIndex:(NSUInteger)typeIndex
                  completion:(void (^)(UIImage * _Nullable))completion {
    NSArray<NSString *> *types = provider.registeredTypeIdentifiers;
    if (typeIndex >= types.count) {
        completion(nil);
        return;
    }
    NSString *type = types[typeIndex];
    UTType *utType = [UTType typeWithIdentifier:type];
    if (![utType conformsToType:UTTypeImage]) {
        [self loadImageFromProvider:provider typeIndex:typeIndex + 1 completion:completion];
        return;
    }
    [provider loadDataRepresentationForTypeIdentifier:type
                                    completionHandler:^(NSData *data, NSError *error) {
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        SPKLog(@"UrstaTheme", @"Wallpaper load type=%@ bytes=%lu image=%d err=%@",
               type, (unsigned long)data.length, image != nil, error);
        if (image) {
            completion(image);
            return;
        }
        [provider loadFileRepresentationForTypeIdentifier:type
                                        completionHandler:^(NSURL *url, NSError *fileError) {
            // The file is deleted when this handler returns: read now.
            NSData *fileData = url ? [NSData dataWithContentsOfURL:url] : nil;
            UIImage *fileImage = fileData.length ? [UIImage imageWithData:fileData] : nil;
            SPKLog(@"UrstaTheme", @"Wallpaper file load type=%@ bytes=%lu image=%d err=%@",
                   type, (unsigned long)fileData.length, fileImage != nil, fileError);
            if (fileImage) {
                completion(fileImage);
            } else {
                [self loadImageFromProvider:provider typeIndex:typeIndex + 1 completion:completion];
            }
        }];
    }];
}

- (void)loadPickedImage:(PHPickerResult *)result {
    NSItemProvider *provider = result.itemProvider;
    [provider loadObjectOfClass:[UIImage class]
              completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
        if ([object isKindOfClass:[UIImage class]] &&
            ((UIImage *)object).size.width > 0) {
            [self presentPreviewForImage:(UIImage *)object];
            return;
        }
        SPKLog(@"UrstaTheme", @"Wallpaper loadObject failed: %@ types=%@",
               error, provider.registeredTypeIdentifiers);
        [self loadImageFromProvider:provider typeIndex:0
                         completion:^(UIImage * _Nullable image) {
            if (image) {
                [self presentPreviewForImage:image];
            } else {
                SPKLog(@"UrstaTheme", @"Wallpaper pick could not be loaded in any representation");
            }
        }];
    }];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    PHPickerResult *result = results.firstObject;
    // Sequence load + preview AFTER dismissal completes. The old code
    // dismissed and loaded in parallel; the load usually won, and the
    // preview presentation landed on the still-dismissing picker and
    // was dropped -- picking a wallpaper appeared to do nothing.
    [picker dismissViewControllerAnimated:YES completion:^{
        if (result) [self loadPickedImage:result];
    }];
}
@end

void UrstaThemePickBackgroundImage(void) {
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.filter = [PHPickerFilter imagesFilter];
    config.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    // One shared delegate for the process: picker.delegate is weak, and
    // replacing a static delegate on every pick could drop the delegate
    // of a picker still on screen.
    static UrstaThemePickerDelegate *delegate;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ delegate = [UrstaThemePickerDelegate new]; });
    picker.delegate = delegate;
    UrstaThemePresentViewController(picker, 8, nil, ^{
        SPKLog(@"UrstaTheme", @"Wallpaper picker could not present");
    });
}
UIImage *UrstaThemeBackgroundImageThumbnail(void) {
    UIImage *image = UrstaThemeBackgroundImage();
    if (!image) return nil;
    CGSize size = CGSizeMake(44.0, 30.0);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
    return [[renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGRect rect = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
        [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:7.0] addClip];
        CGFloat scale = MAX(size.width / image.size.width, size.height / image.size.height);
        CGSize draw = CGSizeMake(image.size.width * scale, image.size.height * scale);
        [image drawInRect:CGRectMake((size.width - draw.width) / 2.0,
                                     (size.height - draw.height) / 2.0, draw.width, draw.height)];
        (void)context;
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

// MARK: - Custom color designer (UIColorPicker)

@interface UrstaThemeColorPickerDelegate : NSObject <UIColorPickerViewControllerDelegate>
@property (nonatomic, copy) NSString *prefKey;
@property (nonatomic) BOOL selectsCustomPreset;
@end
@implementation UrstaThemeColorPickerDelegate
- (void)colorPickerViewControllerDidSelectColor:(UIColorPickerViewController *)viewController {
    NSString *hex = UrstaThemeHexFromColor(viewController.selectedColor);
    if (!hex || !self.prefKey) return;
    SPKPreferenceSetObject(hex, self.prefKey);
    if (self.selectsCustomPreset) {
        SPKPreferenceSetObject(@"custom", kUrstaThemePresetKey);
    }
    SPKPreferenceSetObject(@YES, kUrstaThemeEnabledKey);
    SPKPreferenceSetObject(@YES, kUrstaThemeGradientKey);
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
}
@end

void UrstaThemePickColorForKey(NSString *prefKey, BOOL selectsCustomPreset) {
    UIColorPickerViewController *picker = [[UIColorPickerViewController alloc] init];
    picker.supportsAlpha = NO;
    UIColor *current = UrstaThemeColorFromHex([SPKUtils getStringPref:prefKey]);
    if (current) picker.selectedColor = current;
    static UrstaThemeColorPickerDelegate *delegate;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ delegate = [UrstaThemeColorPickerDelegate new]; });
    delegate.prefKey = prefKey;
    delegate.selectsCustomPreset = selectsCustomPreset;
    picker.delegate = delegate;
    UrstaThemePresentViewController(picker, 8, nil, ^{
        SPKLog(@"UrstaTheme", @"Color picker could not present");
    });
}

BOOL UrstaThemeHasColorForKey(NSString *prefKey) {
    return UrstaThemeColorFromHex([SPKUtils getStringPref:prefKey]) != nil;
}

void UrstaThemeResetCustomColors(void) {
    for (NSString *key in @[@"ursta_theme_custom_top", @"ursta_theme_custom_mid",
                            @"ursta_theme_custom_bottom", @"ursta_theme_surface_feed",
                            @"ursta_theme_surface_profile", @"ursta_theme_surface_explore",
                            @"ursta_theme_surface_reels", @"ursta_theme_surface_messages"]) {
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:SPKEffectivePreferenceKey(key)];
    }
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
}

void UrstaThemeRemoveBackgroundImage(void) {
    [[NSFileManager defaultManager] removeItemAtPath:UrstaThemeBackgroundImagePath() error:nil];
    // Drop both caches before applying, or the stale "wallpaper active"
    // flag keeps surfaces cleared onto the gradient for up to 2s and
    // the decoded image could be served again from the thumbnail.
    UrstaThemeInvalidateWallpaperCache(YES);
    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
    UrstaThemeApply();
}
