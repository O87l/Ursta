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
// with no repost icon; 2.7.1's force-visible and 2.7.2's injected
// fallback both failed to put an icon on screen. Why the fallback could
// silently not show, and what now guards each path:
//   1. The shouldShowRepostButton hook was a plain %hook on
//      IGSundialViewerUFIViewModel. Like the vertical UFI itself (IG 436+),
//      that class is Swift-mangled on current IG, so Logos resolved nil and
//      the hook silently never installed. It is bound to a runtime-
//      resolved class (skipped, without burning the install, if absent).
//   2. Unhiding the native button only helps if IG actually created it.
//      When the native gate says no, the icon button is never added (the
//      count is a separate lazy button, which is why the number stayed).
//   3. The old native-visible test was too lax: a native button that
//      exists in the hierarchy with an image and a >=8pt frame counted
//      as "visible" even if its centre sat outside the UFI's bounds, its
//      imageView was collapsed to zero, or it was stacked exactly under
//      the count — each renders as count-without-icon while suppressing
//      the injected fallback. The test below checks all three.
//   4. The old bounds gate (UFI height >= 120) could block injection
//      forever on a compact/overflow rail layout. Injection is now
//      anchor-driven: it proceeds as soon as the count, the native
//      button, or the neighbouring rail icons give a real slot.
//   5. The icon-scan slot fallback counted our own Ursta button (above
//      Like) as a rail icon, shifting the like/comment/repost indices.
//      Ursta tags are excluded from the scan.
//   6. Ensure only ran from this file's UFI hooks plus a one-shot
//      didMoveToWindow fallback; if this group failed to bind (a nil
//      class elsewhere in the group), nothing retried after layout.
//      ReelsActionButton.xm now also calls Ensure on every UFI layout.
// So: prefer the native icon (unhide + retint), else inject exactly one
// repost button over the repost slot (native frame if usable, else
// directly above the count, else the comment/send gap) wired to the
// UFI's own didTapRepostButton handler. It removes itself the moment a
// real native icon appears.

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
    // ufi-prefixed names mirror the known ufiLikeButton; container names
    // mirror the feed bar's _lazyRepostButtonContainer. First hit wins,
    // and every candidate is unwrapped from its lazy container.
    return SPKReelsRailViewForNames(ufi, @[ @"ufiRepostButton", @"repostButton" ],
                                    @[ @"_ufiRepostButton", @"ufiRepostButton",
                                       @"repostButton", @"_repostButton",
                                       @"lazyRepostButton", @"_lazyRepostButton",
                                       @"_lazyRepostButtonContainer",
                                       @"lazyRepostButtonContainer" ]);
}

static UIView *SPKReelsRepostCountView(id ufi) {
    return SPKReelsRailViewForNames(ufi, @[ @"ufiRepostCountButton", @"repostCountButton",
                                            @"lazyRepostCountButton" ],
                                    @[ @"_ufiRepostCountButton", @"ufiRepostCountButton",
                                       @"lazyRepostCountButton", @"_lazyRepostCountButton",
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
        // tintColor is never nil (it inherits), so the old `?:` fallback
        // never fired; judge the effective tint directly. A template
        // glyph tinted clear/near-black on video is invisible.
        UIColor *tint = imageView.tintColor;
        CGFloat r = 0, g = 0, b = 0, a = 0;
        if (!tint || ([tint getRed:&r green:&g blue:&b alpha:&a] &&
                      (a < 0.05 || (r < 0.05 && g < 0.05 && b < 0.05)))) {
            button.tintColor = [UIColor whiteColor];
            imageView.tintColor = [UIColor whiteColor];
        }
        // A collapsed imageView (zero frame inside a sized button) is
        // another count-without-icon shape; let the button lay it out.
        if (imageView.image && CGRectGetHeight(imageView.frame) < 8.0)
            [button setNeedsLayout];
    }
}

// Strict on purpose (see header note 3): anything short of a glyph the
// user can actually see must fall through to the injected button.
static BOOL SPKReelsNativeRepostIconVisible(UIView *ufi, UIView *button, UIView *countView) {
    if (!button || !SPKViewIsDescendantOfView(button, ufi))
        return NO;
    for (UIView *current = button; current && current != ufi; current = current.superview) {
        if (current.hidden || current.alpha < 0.05)
            return NO;
    }
    CGRect frame = [button convertRect:button.bounds toView:ufi];
    if (CGRectGetWidth(frame) < 8.0 || CGRectGetHeight(frame) < 8.0)
        return NO;
    // Centre outside the rail = parked offscreen / collapsed slot, even
    // though the button "exists" with an image.
    CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    if (!CGRectContainsPoint(CGRectInset(ufi.bounds, -2.0, -2.0), center))
        return NO;
    // Stacked exactly under the count: the number shows, the glyph
    // doesn't (or is unreadable behind it).
    if (countView && countView != button && SPKViewIsDescendantOfView(countView, ufi)) {
        CGRect countFrame = [countView convertRect:countView.bounds toView:ufi];
        if (CGRectGetHeight(countFrame) >= 6.0 &&
            ABS(CGRectGetMidY(countFrame) - center.y) < 14.0)
            return NO;
    }
    if ([button isKindOfClass:[UIButton class]]) {
        UIImageView *imageView = ((UIButton *)button).imageView;
        if (!imageView.image && ![((UIButton *)button) imageForState:UIControlStateNormal])
            return SPKViewTreeHasImage(button, 0);
        if (imageView.image && (imageView.hidden || imageView.alpha < 0.05 ||
                                CGRectGetWidth(imageView.frame) < 8.0 ||
                                CGRectGetHeight(imageView.frame) < 8.0))
            return NO;
        return YES;
    }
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

// Every injected repost button anywhere in the rail subtree (a stale
// one nested by an earlier build must not survive as a duplicate).
static NSArray<UIButton *> *SPKUrstaInjectedRepostButtons(UIView *ufi) {
    NSMutableArray<UIButton *> *found = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithArray:ufi.subviews];
    while (stack.count > 0) {
        UIView *sub = stack.lastObject;
        [stack removeLastObject];
        if (sub.tag == kSPKUrstaRepostButtonTag && [sub isKindOfClass:[UIButton class]])
            [found addObject:(UIButton *)sub];
        [stack addObjectsFromArray:sub.subviews];
    }
    return found;
}

// ابو العبد (2026-12-15): the injected fallback must carry IG's OWN
// repost glyph, not an SF symbol lookalike («ايقونة اعادة نشر هاي مو
// اصلية»). Asset names verified in IG 458's Assets.car: repostufi-light /
// repostufi-dark (the UFI rail glyph), repost-light / repost-dark,
// unrepostufi-*. The rail sits over video, so the light (white) variant
// is the one IG itself shows there; template rendering + white tint
// matches the neighbouring rail icons. SF symbol only if the catalog
// lookup somehow fails.
static UIImage *SPKUrstaNativeRepostIcon(void) {
    static UIImage *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UIImage *icon = [UIImage imageNamed:@"repostufi-light"];
        if (!icon)
            icon = [UIImage imageNamed:@"repost-light"];
        if (icon && icon.size.height > 0) {
            // Rail glyphs render ~28pt tall; normalize the catalog image
            // to that height, preserving aspect, so it lines up with
            // like/comment/send instead of floating at catalog size.
            CGFloat targetHeight = 28.0;
            if (fabs(icon.size.height - targetHeight) > 0.5) {
                CGFloat ratio = targetHeight / icon.size.height;
                CGSize size = CGSizeMake(round(icon.size.width * ratio), targetHeight);
                UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
                format.opaque = NO;
                UIGraphicsImageRenderer *renderer =
                    [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
                icon = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                    (void)context;
                    [icon drawInRect:CGRectMake(0, 0, size.width, size.height)];
                }];
            }
        }
        if (!icon) {
            UIImageSymbolConfiguration *config =
                [UIImageSymbolConfiguration configurationWithPointSize:27.0
                                                                weight:UIImageSymbolWeightSemibold];
            icon = [UIImage systemImageNamed:@"arrow.2.squarepath" withConfiguration:config];
        }
        cached = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    });
    return cached;
}

static UIButton *SPKUrstaInjectedRepostButton(UIView *ufi) {
    UIButton *keeper = nil;
    for (UIButton *candidate in SPKUrstaInjectedRepostButtons(ufi)) {
        if (!keeper && candidate.superview == ufi) {
            keeper = candidate;
        } else {
            [candidate removeFromSuperview];
        }
    }
    if (keeper)
        return keeper;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.tag = kSPKUrstaRepostButtonTag;
    // Frame-positioned on every layout pass; never constraint-driven, so
    // a stack-view rail cannot collapse or relocate it.
    button.translatesAutoresizingMaskIntoConstraints = YES;
    button.userInteractionEnabled = YES;
    button.layer.zPosition = 1000.0;
    [button setImage:SPKUrstaNativeRepostIcon() forState:UIControlStateNormal];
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

// Where the repost icon belongs, in UFI coordinates: directly above the
// count (native order: icon over its count), else over the native
// button's own frame when that frame is actually on the rail, else in
// the gap between the 2nd and 3rd visible native rail icons
// (like / comment / [repost] / send). Returns NO when no anchor is laid
// out yet — the caller waits for the next layout pass instead of
// guessing (and instead of the old fixed bounds-height gate, which
// could wait forever).
static BOOL SPKReelsRepostSlotCenter(UIView *ufi, UIView *nativeButton, UIView *countView,
                                     CGPoint *outCenter) {
    if (countView && SPKViewIsDescendantOfView(countView, ufi)) {
        CGRect frame = [countView convertRect:countView.bounds toView:ufi];
        if (CGRectGetHeight(frame) >= 6.0 && CGRectGetWidth(frame) >= 6.0) {
            *outCenter = CGPointMake(CGRectGetMidX(frame),
                                     CGRectGetMinY(frame) - kSPKUrstaRepostButtonSize / 2.0 + 2.0);
            return YES;
        }
    }
    if (nativeButton && SPKViewIsDescendantOfView(nativeButton, ufi)) {
        CGRect frame = [nativeButton convertRect:nativeButton.bounds toView:ufi];
        CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        if (CGRectGetHeight(frame) >= 20.0 &&
            CGRectContainsPoint(CGRectInset(ufi.bounds, -2.0, -2.0), center)) {
            *outCenter = center;
            return YES;
        }
    }
    NSMutableArray<NSNumber *> *iconCentersY = [NSMutableArray array];
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithArray:ufi.subviews];
    while (stack.count > 0) {
        UIView *sub = stack.lastObject;
        [stack removeLastObject];
        // Exclude every Ursta-injected button (action 921342 above Like,
        // toolbar/PiP 921343, this repost button 921344): counting our
        // own button shifted the native icon indices and put the slot
        // between Like and Comment.
        if ((sub.tag >= 921341 && sub.tag <= 921345) || sub.hidden || sub.alpha < 0.05)
            continue;
        if ([sub isKindOfClass:[UIButton class]] && SPKViewTreeHasImage(sub, 0)) {
            CGRect frame = [sub convertRect:sub.bounds toView:ufi];
            if (CGRectGetHeight(frame) >= 20.0 && CGRectGetWidth(frame) >= 20.0 &&
                CGRectContainsPoint(ufi.bounds, CGPointMake(CGRectGetMidX(frame),
                                                            CGRectGetMidY(frame))))
                [iconCentersY addObject:@(CGRectGetMidY(frame))];
            continue;
        }
        [stack addObjectsFromArray:sub.subviews];
    }
    [iconCentersY sortUsingSelector:@selector(compare:)];
    if (iconCentersY.count >= 3) {
        *outCenter = CGPointMake(CGRectGetMidX(ufi.bounds),
                                 (iconCentersY[1].doubleValue + iconCentersY[2].doubleValue) / 2.0);
        return YES;
    }
    return NO;
}

extern "C" void SPKUrstaEnsureReelsRepostRail(UIView *ufi) {
    if (![ufi isKindOfClass:[UIView class]])
        return;

    if (SPKHideReelsRepostEnabled()) {
        for (UIButton *injected in SPKUrstaInjectedRepostButtons(ufi))
            [injected removeFromSuperview];
        return;
    }

    UIView *nativeButton = SPKReelsNativeRepostButton(ufi);
    if (nativeButton)
        SPKUnhideReelsRepostButton(ufi, nativeButton);
    UIView *countView = SPKReelsRepostCountView(ufi);
    if (countView)
        SPKUnhideReelsRepostButton(ufi, countView);

    if (SPKReelsNativeRepostIconVisible(ufi, nativeButton, countView)) {
        for (UIButton *injected in SPKUrstaInjectedRepostButtons(ufi))
            [injected removeFromSuperview];
        return;
    }

    // No anchor laid out yet (pre-render): wait for the next layout
    // pass. Anchor-driven, not bounds-driven — a compact rail whose
    // icons overflow its bounds still gets its repost icon.
    CGPoint center = CGPointZero;
    if (!SPKReelsRepostSlotCenter(ufi, nativeButton, countView, &center))
        return;

    UIButton *button = SPKUrstaInjectedRepostButton(ufi);
    CGRect frame = CGRectMake(center.x - kSPKUrstaRepostButtonSize / 2.0,
                              center.y - kSPKUrstaRepostButtonSize / 2.0,
                              kSPKUrstaRepostButtonSize, kSPKUrstaRepostButtonSize);
    if (!CGRectEqualToRect(button.frame, frame))
        button.frame = frame;
    button.hidden = NO;
    button.alpha = 1.0;
    button.userInteractionEnabled = YES;
    // The slot can sit partly above the rail's top edge on compact
    // layouts; never let the rail clip its own repost icon.
    ufi.clipsToBounds = NO;
    ufi.layer.masksToBounds = NO;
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
