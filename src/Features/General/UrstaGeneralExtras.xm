#import "../../InstagramHeaders.h"
#import "../../Utils.h"
#import <AVFoundation/AVFoundation.h>

// Ursta general extras. Each hook below sits on a surface that already exists
// in this codebase or in public AVFoundation/UIKit API:
//
//  - Max-quality playback: AVPlayerItem's own bitrate/resolution caps are
//    forced back to "no cap" (0 / CGSizeZero) whenever Instagram sets them,
//    so adaptive playback is free to pick its highest rendition.
//  - Reopen where you left off: the tab surfaces IGTabBarController already
//    exposes (tabStringFromSurfaceIntent, _tabBarSurfaces,
//    setSelectedTabBarSurface:animated:) are used to remember the last
//    selected tab and reselect it once on the next launch.
//  - Hide Instagram Plus upsells: the same aura_upsell_button accessibility
//    identifier the story-viewer hide already matches, applied app-wide.
//  - Hide app badge number: UIApplication's own badge setter/getter (public
//    UIKit API) are forced to 0, so no count ever lands on the icon.
//  - Keep music playing: AVAudioSession's public category setters get
//    MixWithOthers added for the Playback category, so starting a video no
//    longer stops music from another app.
//  - Hide story comments: the IGStoryCommentsSwift preview/faceswarm views
//    (the floating comments over a story; captions are a separate view and
//    stay) are kept hidden, resolved by qualified Swift name and only hooked
//    when the class is present.
//
// The installer runs unconditionally and every hook self-gates on its pref,
// so toggling takes effect without a restart (same pattern as
// HideViewerPlusButton).

static NSString *const kUrstaMaxQualityPlaybackKey = @"ursta_general_max_quality_playback";
static NSString *const kUrstaReopenLastTabKey = @"ursta_general_reopen_last_tab";
static NSString *const kUrstaLastTabKey = @"ursta_general_last_tab";
static NSString *const kUrstaHidePlusUpsellsKey = @"ursta_general_hide_plus_upsells";
static NSString *const kUrstaAuraUpsellButtonIdentifier = @"aura_upsell_button";
static NSString *const kUrstaHideAppBadgeKey = @"ursta_general_hide_app_badge";
static NSString *const kUrstaKeepMusicPlayingKey = @"ursta_general_keep_music_playing";
static NSString *const kUrstaHideStoryCommentsKey = @"ursta_stories_hide_comments";

static inline BOOL UrstaMaxQualityPlaybackEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaMaxQualityPlaybackKey];
}

static inline BOOL UrstaReopenLastTabEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaReopenLastTabKey];
}

static inline BOOL UrstaHidePlusUpsellsEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaHidePlusUpsellsKey] ||
           [SPKUtils getBoolPref:@"ursta_plus_unlock"];
}

static inline BOOL UrstaHideAppBadgeEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaHideAppBadgeKey];
}

static inline BOOL UrstaKeepMusicPlayingEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaKeepMusicPlayingKey];
}

static inline BOOL UrstaHideStoryCommentsEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaHideStoryCommentsKey];
}

#pragma mark - Reopen where you left off (last tab)

static NSString *UrstaTabStringForSurface(id surface) {
    if (!surface || ![surface respondsToSelector:@selector(tabStringFromSurfaceIntent)]) {
        return nil;
    }
    @try {
        id tab = [surface tabStringFromSurfaceIntent];
        if (![tab isKindOfClass:[NSString class]]) {
            return nil;
        }
        // Only the five real tabs are remembered; the Create launcher and any
        // unknown surface carry no tab string worth restoring.
        static NSSet<NSString *> *restorableTabs;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            restorableTabs = [NSSet setWithObjects:@"FEED", @"CLIPS", @"DIRECT", @"SEARCH", @"PROFILE", nil];
        });
        return [restorableTabs containsObject:tab] ? tab : nil;
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static void UrstaRememberSelectedSurface(id surface) {
    if (!UrstaReopenLastTabEnabled()) {
        return;
    }
    NSString *tab = UrstaTabStringForSurface(surface);
    if (tab.length > 0) {
        SPKPreferenceSetObject(tab, kUrstaLastTabKey);
    }
}

static BOOL sUrstaRestoredLastTab = NO;

static void UrstaRestoreLastTabIfNeeded(IGTabBarController *controller) {
    if (sUrstaRestoredLastTab || !UrstaReopenLastTabEnabled() || !controller) {
        return;
    }
    NSString *savedTab = [SPKUtils getStringPref:kUrstaLastTabKey];
    if (savedTab.length == 0) {
        sUrstaRestoredLastTab = YES;
        return;
    }
    NSArray *surfaces = [SPKUtils getIvarForObj:controller name:"_tabBarSurfaces"];
    if (![surfaces isKindOfClass:[NSArray class]] || surfaces.count == 0) {
        // Surfaces are not built yet (early launch / pre-login); retry on the
        // next appearance instead of consuming the one restore attempt.
        return;
    }
    sUrstaRestoredLastTab = YES;

    // Deferred so the launch-tab logic in Navigation's own viewWillAppear has
    // already run; reopening where you left off wins over it when enabled.
    __weak IGTabBarController *weakController = controller;
    dispatch_async(dispatch_get_main_queue(), ^{
        IGTabBarController *strongController = weakController;
        if (!strongController || !UrstaReopenLastTabEnabled()) {
            return;
        }
        id selectedSurface = [strongController respondsToSelector:@selector(selectedTabBarSurface)]
                                 ? [strongController selectedTabBarSurface]
                                 : nil;
        if ([UrstaTabStringForSurface(selectedSurface) isEqualToString:savedTab]) {
            return;
        }
        NSArray *currentSurfaces = [SPKUtils getIvarForObj:strongController name:"_tabBarSurfaces"];
        if (![currentSurfaces isKindOfClass:[NSArray class]]) {
            return;
        }
        for (id surface in currentSurfaces) {
            if ([UrstaTabStringForSurface(surface) isEqualToString:savedTab]) {
                if ([strongController respondsToSelector:@selector(setSelectedTabBarSurface:animated:)]) {
                    [strongController setSelectedTabBarSurface:surface animated:NO];
                    SPKLog(@"General", @"[Ursta] Reopened on last tab %@", savedTab);
                }
                return;
            }
        }
    });
}

%group UrstaGeneralExtrasHooks

#pragma mark - Max-quality playback

%hook AVPlayerItem

- (void)setPreferredPeakBitRate:(double)preferredPeakBitRate {
    // 0 means "no bitrate cap" for AVPlayerItem.
    %orig(UrstaMaxQualityPlaybackEnabled() ? 0 : preferredPeakBitRate);
}

- (void)setPreferredMaximumResolution:(CGSize)preferredMaximumResolution {
    // CGSizeZero means "no resolution cap" for AVPlayerItem.
    %orig(UrstaMaxQualityPlaybackEnabled() ? CGSizeZero : preferredMaximumResolution);
}

%end

#pragma mark - Reopen where you left off

%hook IGTabBarController

// Both overloads exist across IG versions (see Navigation.xm); whichever one
// a build routes selection through, the last tab is remembered.
- (void)_setSelectedTabBarSurface:(IGMainAppSurfaceIntent *)surface
                   isTabBarAction:(BOOL)isTabBarAction
                         animated:(BOOL)animated
                 navigationAction:(NSUInteger)navigationAction
                skipMainFeedFetch:(BOOL)skipMainFeedFetch {
    %orig;
    UrstaRememberSelectedSurface(surface);
}

- (void)_setSelectedTabBarSurface:(IGMainAppSurfaceIntent *)surface
                   isTabBarAction:(BOOL)isTabBarAction
                         animated:(BOOL)animated
                 navigationAction:(NSUInteger)navigationAction
                skipMainFeedFetch:(BOOL)skipMainFeedFetch
                  animateIndicator:(BOOL)animateIndicator {
    %orig;
    UrstaRememberSelectedSurface(surface);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UrstaRestoreLastTabIfNeeded(self);
}

%end

#pragma mark - Hide Instagram Plus upsells

%hook IGTapButton

- (void)setAccessibilityIdentifier:(NSString *)identifier {
    %orig(identifier);

    if ([identifier isEqualToString:kUrstaAuraUpsellButtonIdentifier] && UrstaHidePlusUpsellsEnabled()) {
        ((UIView *)self).hidden = YES;
        SPKLog(@"General", @"[Ursta] Hid Instagram Plus upsell button");
    }
}

- (void)setHidden:(BOOL)hidden {
    if (!hidden && UrstaHidePlusUpsellsEnabled() &&
        [self.accessibilityIdentifier isEqualToString:kUrstaAuraUpsellButtonIdentifier]) {
        %orig(YES);
        return;
    }
    %orig(hidden);
}

%end

#pragma mark - Hide app badge number

%hook UIApplication

- (void)setApplicationIconBadgeNumber:(NSInteger)applicationIconBadgeNumber {
    %orig(UrstaHideAppBadgeEnabled() ? 0 : applicationIconBadgeNumber);
}

- (NSInteger)applicationIconBadgeNumber {
    return UrstaHideAppBadgeEnabled() ? 0 : %orig;
}

%end

#pragma mark - Keep music playing

%hook AVAudioSession

// Only the Playback category is touched: recording categories keep
// Instagram's own options so camera/mic flows are unchanged.
- (BOOL)setCategory:(AVAudioSessionCategory)category
        withOptions:(AVAudioSessionCategoryOptions)options
              error:(NSError **)outError {
    if (UrstaKeepMusicPlayingEnabled() &&
        [category isEqualToString:AVAudioSessionCategoryPlayback]) {
        options |= AVAudioSessionCategoryOptionMixWithOthers;
    }
    return %orig(category, options, outError);
}

- (BOOL)setCategory:(AVAudioSessionCategory)category
               mode:(AVAudioSessionMode)mode
            options:(AVAudioSessionCategoryOptions)options
              error:(NSError **)outError {
    if (UrstaKeepMusicPlayingEnabled() &&
        [category isEqualToString:AVAudioSessionCategoryPlayback]) {
        options |= AVAudioSessionCategoryOptionMixWithOthers;
    }
    return %orig(category, mode, options, outError);
}

- (BOOL)setCategory:(AVAudioSessionCategory)category
              error:(NSError **)outError {
    // The options-less variant would reset the category without mixing;
    // route it through the options variant (hooked above) instead.
    if (UrstaKeepMusicPlayingEnabled() &&
        [category isEqualToString:AVAudioSessionCategoryPlayback]) {
        return [self setCategory:category
                     withOptions:AVAudioSessionCategoryOptionMixWithOthers
                           error:outError];
    }
    return %orig(category, outError);
}

%end

%end

#pragma mark - Hide story comments

// Floating comment previews over a story. The captions view
// (IGStoryCommentsCaptionsView) is deliberately not hooked: story captions
// are the author's text, not comments.
@interface IGStoryCommentsPreviewView : UIView
@end

@interface IGStoryCommentsFaceswarmView : UIView
@end

%group UrstaHideStoryCommentsPreviewHooks

%hook IGStoryCommentsPreviewView

- (void)didMoveToWindow {
    %orig;
    if (UrstaHideStoryCommentsEnabled()) {
        ((UIView *)self).hidden = YES;
    }
}

- (void)setHidden:(BOOL)hidden {
    %orig(hidden || UrstaHideStoryCommentsEnabled());
}

%end

%end

%group UrstaHideStoryCommentsFaceswarmHooks

%hook IGStoryCommentsFaceswarmView

- (void)didMoveToWindow {
    %orig;
    if (UrstaHideStoryCommentsEnabled()) {
        ((UIView *)self).hidden = YES;
    }
}

- (void)setHidden:(BOOL)hidden {
    %orig(hidden || UrstaHideStoryCommentsEnabled());
}

%end

%end

extern "C" void SPKInstallUrstaGeneralExtrasHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaGeneralExtrasHooks);

        Class previewClass = SPKResolveIGClass(@"IGStoryCommentsSwift.IGStoryCommentsPreviewView",
                                               @"IGStoryCommentsPreviewView");
        if (previewClass != nil) {
            %init(UrstaHideStoryCommentsPreviewHooks,
                  IGStoryCommentsPreviewView = previewClass);
        }
        Class faceswarmClass = SPKResolveIGClass(@"IGStoryCommentsSwift.IGStoryCommentsFaceswarmView",
                                                 @"IGStoryCommentsFaceswarmView");
        if (faceswarmClass != nil) {
            %init(UrstaHideStoryCommentsFaceswarmHooks,
                  IGStoryCommentsFaceswarmView = faceswarmClass);
        }
    });
}
