#import "../../InstagramHeaders.h"
#import "../../Utils.h"

// Gold Reels top toolbar — REMOVED at ابو العبد's order (2026-12-15):
// «مجموعة أزرار لواجهة ريلز مالها دور كل واحد بجهة» — the scattered gold
// row (menu / share / history arrows / رجوع) is gone. The rail keeps the
// native buttons plus ONE Ursta glass button above Like, whose menu
// carries every action this toolbar used to expose (see
// ReelsActionButton.xm). This file now only guarantees no toolbar view
// is ever created or left behind, whatever the stored pref says.
//
// NOTE: the registered default for ursta_reels_top_toolbar still lives in
// SPKCore.m (outside this file's edit scope) and should be flipped to NO
// there; it no longer matters functionally because the installer below
// never builds the toolbar, and the settings toggle is inert until its
// row is removed from SPKReelsSettingsProvider.

static NSInteger const kSPKReelsToolbarTag = 921343;

// Remove a toolbar left by an older build in the same process. Direct
// subviews only, matched by class name: a recursive viewWithTag: search
// from the nav bar's superview also matches the PiP button, which shared
// tag 921343 — that collision could delete the wrong button (or make the
// old installer think a toolbar already existed and skip installing).
static void SPKRemoveReelsTopToolbar(UIView *bar) {
    UIView *host = bar.superview;
    if (!host)
        return;
    for (UIView *subview in [host.subviews copy]) {
        if (subview.tag == kSPKReelsToolbarTag &&
            [NSStringFromClass([subview class]) isEqualToString:@"SPKReelsTopToolbar"]) {
            [subview removeFromSuperview];
        }
    }
}

%group SPKReelsTopToolbarHooks

%hook _TtC33IGSundialViewerNavigationBarSwift28IGSundialViewerNavigationBar
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window)
        SPKRemoveReelsTopToolbar((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    SPKRemoveReelsTopToolbar((UIView *)self);
}
%end

%hook IGSundialViewerNavigationBarOld
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window)
        SPKRemoveReelsTopToolbar((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    SPKRemoveReelsTopToolbar((UIView *)self);
}
%end

%end

extern "C" void SPKInstallReelsTopToolbarHooksIfEnabled(void) {
    // Installed unconditionally (not gated on the old pref): the hooks
    // only strip a leftover toolbar, they never create one.
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKReelsTopToolbarHooks);
    });
}
