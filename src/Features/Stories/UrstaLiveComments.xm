#import "../../Utils.h"
#import <objc/runtime.h>

// Hide live comments (nearest safe partial for anonymous live viewing).
//
// Anonymous live viewing itself is NOT implemented: this codebase has no
// live hooks at all, and the RyukGram string dump only proves the feature
// exists (pref key `live_anonymous_view`) — it contains no join/heartbeat
// endpoint or viewer-registration selector to hook. Blindly dropping a
// guessed "join" request could just as easily break live playback (the
// join/info response may carry the stream manifest or comment token), and
// blocking only a heartbeat could still leave the initial join visible in
// the viewer list. That needs on-device request inspection first; see
// FEATURES.md ("Live") for the blocker write-up.
//
// What IS safely hookable: `IGLiveCommentsContainerViewController` (class
// name present in the RyukGram dump, alongside its `live_hide_comments`
// pref). Hiding its view removes the comment stream over a live, including
// the "X joined" notices that render inside it. Only standard
// UIViewController lifecycle methods are hooked, the installer no-ops when
// the class is absent, and the hook self-gates on the pref so toggling
// needs no restart. This does NOT hide you from the broadcaster: you still
// appear in the viewer list exactly as before.

@interface IGLiveCommentsContainerViewController : UIViewController
- (void)ursta_applyLiveCommentsVisibility;
@end

static NSString *const kUrstaLiveHideCommentsKey = @"ursta_live_hide_comments";
static const void *kUrstaLiveCommentsHiddenByUsKey = &kUrstaLiveCommentsHiddenByUsKey;

static inline BOOL UrstaLiveHideCommentsEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaLiveHideCommentsKey];
}

%group UrstaLiveCommentsHooks

%hook IGLiveCommentsContainerViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self ursta_applyLiveCommentsVisibility];
}

- (void)viewWillLayoutSubviews {
    %orig;
    // Instagram may unhide the container while laying out the live UI;
    // re-applying here keeps the pref authoritative without fighting
    // Instagram's own hiding when the pref is off (see below).
    [self ursta_applyLiveCommentsVisibility];
}

%new
- (void)ursta_applyLiveCommentsVisibility {
    if (UrstaLiveHideCommentsEnabled()) {
        if (!self.view.hidden) {
            self.view.hidden = YES;
            objc_setAssociatedObject(self, kUrstaLiveCommentsHiddenByUsKey, @YES,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SPKLog(@"General", @"[Ursta] Live comments hidden");
        }
    } else if (objc_getAssociatedObject(self, kUrstaLiveCommentsHiddenByUsKey)) {
        // Only undo our own hiding; if Instagram hid the container itself
        // (e.g. the viewer tapped to dismiss comments), leave it alone.
        self.view.hidden = NO;
        objc_setAssociatedObject(self, kUrstaLiveCommentsHiddenByUsKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%end

%end

extern "C" void SPKInstallUrstaLiveCommentsHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        if (!objc_getClass("IGLiveCommentsContainerViewController")) {
            SPKLog(@"General", @"[Ursta] IGLiveCommentsContainerViewController not present; live-comments hide unavailable");
            return;
        }
        %init(UrstaLiveCommentsHooks);
    });
}
