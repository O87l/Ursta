#import "../../InstagramHeaders.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import "../../Utils.h"

static inline BOOL SPKHideFeedRepostEnabled(void) {
    return [SPKUtils getBoolPref:@"feed_hide_repost_btn"];
}

static inline BOOL SPKHideReelsRepostEnabled(void) {
    return [SPKUtils getBoolPref:@"reels_hide_repost_btn"];
}

static void SPKHideFeedRepostButtons(id view) {
    if (!SPKHideFeedRepostEnabled())
        return;

    for (NSString *ivarName in @[ @"_repostView", @"_undoRepostButton" ]) {
        id candidate = [SPKUtils getIvarForObj:view name:ivarName.UTF8String];
        if ([candidate isKindOfClass:[UIView class]]) {
            ((UIView *)candidate).hidden = YES;
        }
    }

    for (NSString *ivarName in @[ @"_lazyRepostButtonContainer", @"_lazyUndoRepostButtonContainer" ]) {
        id container = [SPKUtils getIvarForObj:view name:ivarName.UTF8String];
        if (container) {
            if ([container respondsToSelector:@selector(setIsHidden:)]) {
                [container setIsHidden:YES];
            }
            if ([container respondsToSelector:@selector(viewIfLoaded)]) {
                UIView *innerView = [container viewIfLoaded];
                if (innerView) {
                    innerView.hidden = YES;
                }
            }
        }
    }
}

// MARK: - Reels repost rail repair
//
// Defect (2026-12-15, IG 458): the reels rail showed the repost COUNT (44)
// with no repost icon, and 2.7.1's force-visible did not take. Two dead
// paths explain that:
//   1. The shouldShowRepostButton hook was a plain %hook on
//      IGSundialViewerUFIViewModel. Like the vertical UFI itself (IG 436+),
//      that class is Swift-mangled on current IG, so Logos resolved nil and
//      the hook silently never installed. It is now bound to a runtime-
//      resolved class (and skipped, without burning the install, if the
//      class is absent).
//   2. Unhiding the native button only helps if IG actually created it.
//      When the native gate says no, the icon button is never added (the
//      count is a separate lazy button, which is why the number stayed).
//      So when no visible native icon exists on a laid-out rail, we inject
//      our own repost button over the repost slot (anchored to the native
//      button's frame if present, else directly above the count) wired to
//      the UFI's own didTapRepostButton handler. It removes itself the
//      moment a real native icon appears.

static NSInteger const kSPKUrstaRepostButtonTag = 921344;
static CGFloat const kSPKUrstaRepostButtonSize = 44.0;

static id SPKReelsObjectForSelector(id obj, SEL selector) {
    if (!obj || ![obj respondsToSelector:selector])
        return nil;
    @try {
        return ((id (*)(id, SEL))objc_msgSend)(obj, selector);
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

// IGLazyView-style wrappers expose the real view via viewIfLoaded; plain
// views pass through. Anything else is not a rail view.
static UIView *SPKReelsUnwrapLazyView(id candidate) {
    if ([candidate isKindOfClass:[UIView class]])
        return (UIView *)candidate;
    id inner = SPKReelsObjectForSelector(candidate, @selector(viewIfLoaded));
    return [inner isKindOfClass:[UIView class]] ? (UIView *)inner : nil;
}

static UIView *SPKReelsRailViewForNames(id ufi, NSArray<NSString *> *selectorNames,
                                       NSArray<NSString *> *ivarNames) {
    for (NSString *name in selectorNames) {
        UIView *view = SPKReelsUnwrapLazyView(SPKReelsObjectForSelector(ufi, NSSelectorFromString(name)));
        if (view)
            return view;
    }
    for (NSString *name in ivarNames) {
        UIView *view = SPKReelsUnwrapLazyView([SPKUtils getIvarForObj:ufi name:name.UTF8String]);
        if (view)
            return view;
    }
    return nil;
}

static UIView *SPKReelsNativeRepostButton(id ufi) {
    return SPKReelsRailViewForNames(ufi, @[ @"repostButton" ],
                                    @[ @"repostButton", @"_repostButton",
                                       @"lazyRepostButton", @"_lazyRepostButton" ]);
}

static UIView *SPKReelsRepostCountView(id ufi) {
    return SPKReelsRailViewForNames(ufi, @[ @"repostCountButton", @"lazyRepostCountButton" ],
                                    @[ @"lazyRepostCountButton", @"_lazyRepostCountButton",
                                       @"repostCountButton", @"_repostCountButton" ]);
}

static BOOL SPKViewIsDescendantOfView(UIView *view, UIView *ancestor) {
    for (UIView *current = view; current; current = current.superview) {
        if (current == ancestor)
            return YES;
    }
    return NO;
}

static BOOL SPKViewTreeHasImage(UIView *view, NSInteger depth) {
    if (!view || depth > 4)
        return NO;
    if ([view isKindOfClass:[UIImageView class]] && ((UIImageView *)view).image)
        return YES;
    if ([view isKindOfClass:[UIButton class]]) {
        UIButton *button = (UIButton *)view;
        if ([button imageForState:UIControlStateNormal] || button.currentImage)
            return YES;
    }
    if (view.layer.contents)
        return YES;
    for (UIView *subview in view.subviews) {
        if (SPKViewTreeHasImage(subview, depth + 1))
            return YES;
    }
    return NO;
}

// Unhide the native button and every container between it and the UFI
// (a hidden lazy container leaves exactly the count-without-icon defect),
// and restore a white tint if a clear/black tint made the glyph invisible.
static void SPKUnhideReelsRepostButton(UIView *ufi, UIView *button) {
    for (UIView *current = button; current && current != ufi; current = current.superview) {
        current.hidden = NO;
        if (current.alpha < 0.01)
            current.alpha = 1.0;
    }
    if ([button isKindOfClass:[UIButton class]]) {
        UIImageView *imageView = ((UIButton *)button).imageView;
        imageView.hidden = NO;
        if (imageView.alpha < 0.01)
            imageView.alpha = 1.0;
        UIColor *tint = imageView.tintColor ?: button.tintColor;
        CGFloat r = 0, g = 0, b = 0, a = 0;
        if (!tint || ([tint getRed:&r green:&g blue:&b alpha:&a] &&
                      (a < 0.05 || (r < 0.05 && g < 0.05 && b < 0.05)))) {
            button.tintColor = [UIColor whiteColor];
            imageView.tintColor = [UIColor whiteColor];
        }
    }
}

static BOOL SPKReelsNativeRepostIconVisible(UIView *ufi, UIView *button) {
    if (!button || !SPKViewIsDescendantOfView(button, ufi))
        return NO;
    for (UIView *current = button; current && current != ufi; current = current.superview) {
        if (current.hidden || current.alpha < 0.05)
            return NO;
    }
    CGRect frame = [button convertRect:button.bounds toView:ufi];
    if (CGRectGetWidth(frame) < 8.0 || CGRectGetHeight(frame) < 8.0)
        return NO;
    return SPKViewTreeHasImage(button, 0);
}

static BOOL SPKTriggerReelsRepost(UIView *ufi) {
    // Same handler variants the action button uses (IG 436+ dropped the
    // underscore/argument). Calling the UFI's own handler keeps the native
    // flow (and the confirm-repost hook in Tweak.x) in charge.
    NSArray<NSString *> *noArg = @[ @"didTapRepostButton", @"_didTapRepostButton" ];
    NSArray<NSString *> *oneArg = @[ @"didTapRepostButton:", @"_didTapRepostButton:" ];
    for (id target = ufi; target; target = [target nextResponder]) {
        for (NSString *name in noArg) {
            SEL selector = NSSelectorFromString(name);
            if ([target respondsToSelector:selector]) {
                ((void (*)(id, SEL))objc_msgSend)(target, selector);
                return YES;
            }
        }
        for (NSString *name in oneArg) {
            SEL selector = NSSelectorFromString(name);
            if ([target respondsToSelector:selector]) {
                ((void (*)(id, SEL, id))objc_msgSend)(target, selector, nil);
                return YES;
            }
        }
        if ([target isKindOfClass:[UIViewController class]])
            break;
    }
    return NO;
}

static UIButton *SPKUrstaInjectedRepostButton(UIView *ufi) {
    UIButton *existing = (UIButton *)[ufi viewWithTag:kSPKUrstaRepostButtonTag];
    if ([existing isKindOfClass:[UIButton class]] && existing.superview == ufi)
        return existing;
    [existing removeFromSuperview];

    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.tag = kSPKUrstaRepostButtonTag;
    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:27.0 weight:UIImageSymbolWeightSemibold];
    UIImage *icon = [UIImage systemImageNamed:@"arrow.2.squarepath" withConfiguration:config];
    [button setImage:[icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
            forState:UIControlStateNormal];
    button.tintColor = [UIColor whiteColor];
    button.imageView.tintColor = [UIColor whiteColor];
    button.backgroundColor = [UIColor clearColor];
    button.layer.shadowColor = [UIColor blackColor].CGColor;
    button.layer.shadowOpacity = 0.24;
    button.layer.shadowRadius = 1.8;
    button.layer.shadowOffset = CGSizeMake(0.0, 1.0);
    button.accessibilityLabel = @"Repost";
    __weak UIView *weakUFI = ufi;
    [button addAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
               SPKTriggerReelsRepost(weakUFI);
           }]
        forControlEvents:UIControlEventTouchUpInside];
    [ufi addSubview:button];
    return button;
}

// Where the repost icon belongs, in UFI coordinates: over the native
// button's own frame when it exists (image-less/hidden case), else
// directly above the count, else in the gap between the 2nd and 3rd
// visible rail icons (like / comment / [repost] / send), else mid-rail.
static CGPoint SPKReelsRepostSlotCenter(UIView *ufi, UIView *nativeButton, UIView *countView) {
    if (nativeButton && SPKViewIsDescendantOfView(nativeButton, ufi)) {
        CGRect frame = [nativeButton convertRect:nativeButton.bounds toView:ufi];
        if (CGRectGetHeight(frame) >= 20.0)
            return CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    }
    if (countView && SPKViewIsDescendantOfView(countView, ufi)) {
        CGRect frame = [countView convertRect:countView.bounds toView:ufi];
        if (CGRectGetHeight(frame) >= 6.0)
            return CGPointMake(CGRectGetMidX(frame),
                               CGRectGetMinY(frame) - kSPKUrstaRepostButtonSize / 2.0);
    }
    NSMutableArray<NSNumber *> *iconCentersY = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithArray:ufi.subviews];
    while (stack.count > 0) {
        UIView *sub = stack.lastObject;
        [stack removeLastObject];
        if (sub.tag == kSPKUrstaRepostButtonTag || sub.hidden || sub.alpha < 0.05)
            continue;
        if ([sub isKindOfClass:[UIButton class]] && SPKViewTreeHasImage(sub, 0)) {
            CGRect frame = [sub convertRect:sub.bounds toView:ufi];
            if (CGRectGetHeight(frame) >= 20.0 && CGRectGetWidth(frame) >= 20.0)
                [iconCentersY addObject:@(CGRectGetMidY(frame))];
            continue;
        }
        [stack addObjectsFromArray:sub.subviews];
    }
    [iconCentersY sortUsingSelector:@selector(compare:)];
    CGFloat centerX = CGRectGetMidX(ufi.bounds);
    if (iconCentersY.count >= 3)
        return CGPointMake(centerX, (iconCentersY[1].doubleValue + iconCentersY[2].doubleValue) / 2.0);
    return CGPointMake(centerX, CGRectGetMidY(ufi.bounds));
}

extern "C" void SPKUrstaEnsureReelsRepostRail(UIView *ufi) {
    if (![ufi isKindOfClass:[UIView class]])
        return;
    UIButton *injected = (UIButton *)[ufi viewWithTag:kSPKUrstaRepostButtonTag];
    if (![injected isKindOfClass:[UIButton class]])
        injected = nil;

    if (SPKHideReelsRepostEnabled()) {
        [injected removeFromSuperview];
        return;
    }

    UIView *nativeButton = SPKReelsNativeRepostButton(ufi);
    if (nativeButton)
        SPKUnhideReelsRepostButton(ufi, nativeButton);

    if (SPKReelsNativeRepostIconVisible(ufi, nativeButton)) {
        [injected removeFromSuperview];
        return;
    }

    // Rail not laid out yet (pre-render / zero height): wait for a real
    // layout pass instead of guessing a slot and flickering.
    if (CGRectGetHeight(ufi.bounds) < 120.0 || CGRectGetWidth(ufi.bounds) < 30.0)
        return;

    UIView *countView = SPKReelsRepostCountView(ufi);
    if (countView)
        SPKUnhideReelsRepostButton(ufi, countView);

    UIButton *button = SPKUrstaInjectedRepostButton(ufi);
    CGPoint center = SPKReelsRepostSlotCenter(ufi, nativeButton, countView);
    CGRect frame = CGRectMake(center.x - kSPKUrstaRepostButtonSize / 2.0,
                              center.y - kSPKUrstaRepostButtonSize / 2.0,
                              kSPKUrstaRepostButtonSize, kSPKUrstaRepostButtonSize);
    if (!CGRectEqualToRect(button.frame, frame))
        button.frame = frame;
    button.hidden = NO;
    button.alpha = 1.0;
    if (ufi.subviews.lastObject != button)
        [ufi bringSubviewToFront:button];
}

%group SPKHideRepostButtonHooks

%hook IGUFIButtonBarView
- (void)updateUFIWithButtonsConfig:(id)config interactionCountProvider:(id)provider {
    %orig(config, provider);
    SPKHideFeedRepostButtons(self);
}
%end

%hook IGUFIInteractionCountsView
- (void)updateUFIWithButtonsConfig:(id)config interactionCountProvider:(id)provider {
    %orig(config, provider);
    SPKHideFeedRepostButtons(self);
}
%end

%hook IGSundialViewerVerticalUFI
- (void)layoutSubviews {
    %orig;
    SPKUrstaEnsureReelsRepostRail((UIView *)self);
}
- (void)configureWithViewModel:(id)model {
    %orig;
    SPKUrstaEnsureReelsRepostRail((UIView *)self);
}
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window)
        SPKUrstaEnsureReelsRepostRail((UIView *)self);
}
%end

%end

// Separate group: the view-model class may not exist under any known name
// on a given IG build; binding it inside the main group would put the
// whole group's %init at the mercy of a nil class.
%group SPKReelsRepostViewModelHooks

%hook IGSundialViewerUFIViewModel
- (BOOL)shouldShowRepostButton {
    // Force visible while hide pref off: returning %orig left the icon
    // missing on device (IG's own gate said NO, count still showed).
    return !SPKHideReelsRepostEnabled();
}
%end

%end

static Class SPKReelsUFIViewModelClass(void) {
    Class cls = SPKResolveIGClass(@"IGSundialViewerUFI.IGSundialViewerUFIViewModel",
                                  @"IGSundialViewerUFIViewModel");
    if (!cls)
        cls = SPKResolveIGClass(@"IGSundialViewerVerticalUFI.IGSundialViewerUFIViewModel", nil);
    return cls;
}

extern "C" void SPKInstallHideRepostButtonHooksIfEnabled(void) {
    // Always installed: the reels hook also keeps the repost icon visible
    // while the hide pref is off (count-without-icon defect). If the UFI
    // class is not registered yet, bail WITHOUT burning the once token so
    // the next surface phase (feed installs before reels) can retry —
    // binding nil here would silently kill every hook in the group.
    Class ufiClass = SPKReelsVerticalUFIClass();
    if (!ufiClass)
        return;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKHideRepostButtonHooks, IGSundialViewerVerticalUFI = ufiClass);
        Class viewModelClass = SPKReelsUFIViewModelClass();
        if (viewModelClass)
            %init(SPKReelsRepostViewModelHooks, IGSundialViewerUFIViewModel = viewModelClass);
    });
}
