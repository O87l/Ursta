#import "../../InstagramHeaders.h"
#import <objc/message.h>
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

%hook IGSundialViewerUFIViewModel
- (BOOL)shouldShowRepostButton {
    // Force visible while hide pref off: returning %orig left the icon
    // missing on device (IG's own gate said NO, count still showed).
    return !SPKHideReelsRepostEnabled();
}
%end

// Defect (2026-12-15): reels showed the repost COUNT with no icon. The
// count is a separate lazy button, so anything that hid/alpha'd the icon
// button alone (a stale hide state, theme/declutter passes) left exactly
// that. While the hide pref is off, actively keep icon + count visible.
static void SPKEnsureReelsRepostIconVisible(id ufi) {
    if (SPKHideReelsRepostEnabled())
        return;
    id button = nil;
    if ([ufi respondsToSelector:@selector(repostButton)]) {
        button = ((id (*)(id, SEL))objc_msgSend)(ufi, @selector(repostButton));
    }
    if (!button) {
        button = [SPKUtils getIvarForObj:ufi name:"repostButton"];
    }
    if (!button && [ufi isKindOfClass:[UIView class]]) {
        // Fallback: scan subviews for a repost-named button/container.
        NSMutableArray<UIView *> *stack =
            [NSMutableArray arrayWithArray:((UIView *)ufi).subviews];
        while (stack.count > 0 && !button) {
            UIView *sub = stack.lastObject;
            [stack removeLastObject];
            NSString *name = NSStringFromClass([sub class]);
            NSString *label = sub.accessibilityLabel ?: @"";
            if ([name localizedCaseInsensitiveContainsString:@"repost"] ||
                [label localizedCaseInsensitiveContainsString:@"repost"]) {
                button = sub;
                break;
            }
            [stack addObjectsFromArray:sub.subviews];
        }
    }
    if ([button isKindOfClass:[UIView class]]) {
        UIView *view = (UIView *)button;
        view.hidden = NO;
        if (view.alpha < 0.01) view.alpha = 1.0;
        if ([view isKindOfClass:[UIButton class]]) {
            UIImageView *imageView = ((UIButton *)view).imageView;
            imageView.hidden = NO;
            if (imageView.alpha < 0.01) imageView.alpha = 1.0;
            // A clear/black tint on a template icon renders it invisible
            // over video; restore white like the other UFI icons.
            UIColor *tint = imageView.tintColor ?: view.tintColor;
            CGFloat r = 0, g = 0, b = 0, a = 0;
            if (!tint || ([tint getRed:&r green:&g blue:&b alpha:&a] &&
                          (a < 0.05 || (r < 0.05 && g < 0.05 && b < 0.05)))) {
                view.tintColor = [UIColor whiteColor];
                imageView.tintColor = [UIColor whiteColor];
            }
        }
    }
}

%hook IGSundialViewerVerticalUFI
- (void)layoutSubviews {
    %orig;
    SPKEnsureReelsRepostIconVisible(self);
}
- (void)configureWithViewModel:(id)model {
    %orig;
    SPKEnsureReelsRepostIconVisible(self);
}
%end

%end

extern "C" void SPKInstallHideRepostButtonHooksIfEnabled(void) {
    // Always installed: the reels hook also keeps the repost icon visible
    // while the hide pref is off (count-without-icon defect).
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKHideRepostButtonHooks, IGSundialViewerVerticalUFI = SPKReelsVerticalUFIClass());
    });
}
