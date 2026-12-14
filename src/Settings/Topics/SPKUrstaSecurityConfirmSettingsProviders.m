#import "SPKStrings.h"
#import "SPKUrstaSecurityConfirmSettingsProviders.h"
#import "../../App/SPKStartupHooks.h"
#import "../../AssetUtils.h"
#import "../../Shared/Gallery/SPKGalleryLockViewController.h"
#import "../../Shared/Settings/SPKSettingsLockManager.h"
#import "../../Shared/UI/SPKIGAlertPresenter.h"
#import "../../Utils.h"
#import "../SPKSettingsViewController.h"
#import "../SPKTopicSettingsSupport.h"

static UIViewController *UrstaSecPresenter(void) {
    UIWindow *window = UIApplication.sharedApplication.keyWindow
                           ?: UIApplication.sharedApplication.windows.firstObject;
    UIViewController *p = window.rootViewController;
    while (p.presentedViewController) p = p.presentedViewController;
    return p;
}
static void UrstaSecReload(UIViewController *p) {
    SPKSettingsViewController *vc = nil;
    if ([p isKindOfClass:SPKSettingsViewController.class]) vc = (SPKSettingsViewController *)p;
    else if ([p isKindOfClass:UINavigationController.class]) {
        UIViewController *top = ((UINavigationController *)p).topViewController;
        if ([top isKindOfClass:SPKSettingsViewController.class]) vc = (SPKSettingsViewController *)top;
    }
    [vc.tableView reloadData];
}

// Ghost Mode master switch: snapshot the seven subkey values when turning on
// so turning it off restores the user's prior choices instead of clobbering
// them all to NO. The snapshot lives in prefs (same per-account scoping as
// the subkeys) so either Ghost Mode row (here or Messages) can restore it.
// Raw SPKPreferenceObjectForKey reads, not getBoolPref:, so the snapshot
// holds the stored values even while the master kill switch overlay would
// report registered defaults.
static void UrstaGhostModeApply(void) {
    static NSString *const snapshotKey = @"ursta_ghost_mode_prior_values";
    NSArray<NSString *> *keys = @[ @"msgs_disable_typing",
                                   @"msgs_manual_seen",
                                   @"msgs_manual_visual_seen",
                                   @"stories_manual_seen",
                                   @"msgs_disable_screenshot_detection",
                                   @"msgs_hide_vanish_screenshot",
                                   @"instants_allow_screenshot" ];
    if ([SPKPreferenceObjectForKey(@"ursta_ghost_mode") boolValue]) {
        NSMutableDictionary *prior = [NSMutableDictionary dictionary];
        for (NSString *key in keys) {
            prior[key] = @([SPKPreferenceObjectForKey(key) boolValue]);
        }
        SPKPreferenceSetObject(prior, snapshotKey);
        for (NSString *key in keys) {
            SPKPreferenceSetObject(@YES, key);
        }
    } else {
        id snapshot = SPKPreferenceObjectForKey(snapshotKey);
        NSDictionary *prior = [snapshot isKindOfClass:[NSDictionary class]] ? snapshot : nil;
        for (NSString *key in keys) {
            id value = prior[key];
            // No snapshot (Ghost Mode was turned on by an older build):
            // fall back to turning the subkeys off.
            SPKPreferenceSetObject([value respondsToSelector:@selector(boolValue)] ? @([value boolValue]) : @NO, key);
        }
        SPKPreferenceSetObject(@{}, snapshotKey);
    }
    // switchChanged installs feature hooks before row.action runs, i.e.
    // before the subkeys above are written; install again now that they
    // hold their new values.
    SPKInstallEnabledFeatureHooks();
}

@implementation SPKUrstaSecurityPrivacySettingsProvider
+ (SPKSetting *)rootSetting {
    SPKSetting *ghost = [SPKSetting switchCellWithTitle:SPKL(@"GHOST_MODE_TITLE")
                                                   icon:SPKSettingsIcon(@"eye")
                                            defaultsKey:@"ursta_ghost_mode"];
    ghost.helpText = SPKL(@"GHOST_MODE_HELP");
    ghost.reloadsTableOnSwitchChange = YES;
    ghost.action = ^{
        UrstaGhostModeApply();
    };
    SPKSetting *lockSwitch = [SPKSetting switchCellWithTitle:SPKL(@"TOOLS_GENERAL_SETTINGS_PASSCODE_LOCK_TITLE")
                                                        icon:SPKSettingsIcon(@"lock")
                                                 defaultsKey:@""];
    lockSwitch.switchValueProvider = ^BOOL { return [SPKSettingsLockManager sharedManager].isLockEnabled; };
    lockSwitch.switchChangeHandler = ^(BOOL enabled) {
        SPKSettingsLockManager *m = [SPKSettingsLockManager sharedManager];
        UIViewController *p = UrstaSecPresenter();
        if (enabled && !m.isLockEnabled) {
            [SPKGalleryLockViewController presentMode:SPKGalleryLockModeSetPasscode forManager:m fromViewController:p
                                           completion:^(__unused BOOL s) { UrstaSecReload(p); }];
            return;
        }
        if (!enabled && m.isLockEnabled) {
            [SPKIGAlertPresenter presentAlertFromViewController:p
                                                          title:SPKL(@"SETTINGS_TOOLS_DISABLE_SETTINGS_PASSCODE_TEXT")
                                                        message:SPKL(@"SETTINGS_TOOLS_SPARKLE_SETTINGS_NO_LONGER_REQUIRE_AUTHENTICATION_OPEN_TEXT")
                                                        actions:@[
                [SPKIGAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_CANCEL") style:SPKIGAlertActionStyleCancel
                                          handler:^{ UrstaSecReload(p); }],
                [SPKIGAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_DISABLE") style:SPKIGAlertActionStyleDestructive
                                          handler:^{ [m removePasscode]; UrstaSecReload(p); }],
            ]];
        }
    };
    lockSwitch.helpText = SPKL(@"TOOLS_SETTINGS_LOCK_PASSCODE_HELP");
    SPKSetting *change = [SPKSetting buttonCellWithTitle:SPKL(@"TOOLS_GENERAL_CHANGE_SETTINGS_PASSCODE_TITLE")
                                                subtitle:nil icon:SPKSettingsIcon(@"key")
                                                  action:^{
        [SPKGalleryLockViewController presentMode:SPKGalleryLockModeChangePasscode
                                       forManager:[SPKSettingsLockManager sharedManager]
                               fromViewController:UrstaSecPresenter()
                                       completion:^(__unused BOOL s) {}];
    }];
    change.enabledProvider = ^BOOL { return [SPKSettingsLockManager sharedManager].isLockEnabled; };
    return SPKTopicNavigationSetting(SPKL(@"URSTA_SECURITY_PRIVACY_TITLE"), @"lock", 24.0, @[
        SPKTopicSection(SPKL(@"GHOST_MODE_TITLE"), @[ghost], nil),
        SPKTopicSection(SPKL(@"TOOLS_SETTINGS_LOCK_HEADER"), @[lockSwitch, change], nil),
    ]);
}
@end

@implementation SPKUrstaConfirmActionsSettingsProvider
+ (SPKSetting *)rootSetting {
    return SPKTopicNavigationSetting(SPKL(@"URSTA_CONFIRM_ACTIONS_TITLE"), @"check", 24.0, @[
        SPKTopicSection(SPKL(@"URSTA_CONFIRM_ACTIONS_TITLE"), @[
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"GENERAL_SHARING_CONFIRM_CREATE_GROUP_TITLE") icon:SPKSettingsIcon(@"group") defaultsKey:@"general_confirm_create_group"], SPKL(@"GENERAL_SHARING_CONFIRM_CREATE_GROUP_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"GENERAL_SHARING_CONFIRM_SENDING_POST_TITLE") icon:SPKSettingsIcon(@"messages") defaultsKey:@"general_confirm_send"], SPKL(@"GENERAL_SHARING_CONFIRM_SENDING_POST_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"GENERAL_COMMENTS_CONFIRM_COMMENT_LIKE_TITLE") icon:SPKSettingsIcon(@"heart") defaultsKey:@"general_comments_confirm_like"], SPKL(@"GENERAL_COMMENTS_CONFIRM_COMMENT_LIKE_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_AUDIO_CALL_TITLE") icon:SPKSettingsIcon(@"call") defaultsKey:@"msgs_confirm_audio_call"], SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_AUDIO_CALL_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VIDEO_CALL_TITLE") icon:SPKSettingsIcon(@"video") defaultsKey:@"msgs_confirm_video_call"], SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VIDEO_CALL_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"FEED_CONFIRMATION_CONFIRM_DOUBLE_TAP_TITLE") icon:SPKSettingsIcon(@"heart") defaultsKey:@"msgs_confirm_double_tap"], SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_DOUBLE_TAP_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_REACTIONS_TITLE") icon:SPKSettingsIcon(@"reactions") defaultsKey:@"msgs_confirm_reaction"], SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_REACTIONS_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VOICE_MESSAGES_TITLE") icon:SPKSettingsIcon(@"voice") defaultsKey:@"msgs_confirm_voice_msg"], SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VOICE_MESSAGES_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_FOLLOW_REQUESTS_TITLE") icon:SPKSettingsIcon(@"user_request") defaultsKey:@"msgs_confirm_follow_request"], SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_FOLLOW_REQUESTS_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VANISH_MODE_TITLE") icon:SPKSettingsIcon(@"vanish") defaultsKey:@"msgs_confirm_vanish_mode"], SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VANISH_MODE_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_CHANGING_THEME_TITLE") icon:SPKSettingsIcon(@"palette") defaultsKey:@"msgs_confirm_theme_change"], SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_CHANGING_THEME_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"MESSAGES_DELETED_MESSAGES_CONFIRM_INBOX_REFRESH_TITLE") icon:SPKSettingsIcon(@"arrow_cw") defaultsKey:@"msgs_confirm_refresh"], SPKL(@"MESSAGES_DELETED_MESSAGES_CONFIRM_INBOX_REFRESH_HELP")),
        ], nil),
    ]);
}
@end
