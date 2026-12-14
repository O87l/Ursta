#import "SPKStrings.h"
#import "SPKUrstaSecurityConfirmSettingsProviders.h"
#import "../../Shared/Settings/SPKGhostMode.h"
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


#pragma mark - Ghost Mode schedule & exceptions UI

static NSString *UrstaGhostTimeString(NSInteger minutes) {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateStyle = NSDateFormatterNoStyle;
    formatter.timeStyle = NSDateFormatterShortStyle;
    NSString *language = SPKStrings.languageOverride;
    if (language.length)
        formatter.locale = [NSLocale localeWithLocaleIdentifier:language];
    NSDate *midnight = [NSCalendar.currentCalendar startOfDayForDate:[NSDate date]];
    return [formatter stringFromDate:[midnight dateByAddingTimeInterval:minutes * 60]];
}

// Wheel time picker for one schedule edge; every change persists and
// re-evaluates the schedule immediately, so the effect is visible as soon
// as the user goes back.
@interface UrstaGhostTimePickerViewController : UIViewController
- (instancetype)initWithTitle:(NSString *)title isStart:(BOOL)isStart;
@end

@implementation UrstaGhostTimePickerViewController {
    BOOL _isStart;
}

- (instancetype)initWithTitle:(NSString *)title isStart:(BOOL)isStart {
    self = [super init];
    if (self) {
        self.title = title;
        _isStart = isStart;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    UIDatePicker *picker = [[UIDatePicker alloc] init];
    picker.datePickerMode = UIDatePickerModeTime;
    picker.preferredDatePickerStyle = UIDatePickerStyleWheels;
    picker.minuteInterval = 1;
    picker.tintColor = [SPKUtils SPKColor_InstagramBlue];
    NSInteger minutes = _isStart ? SPKGhostModeScheduleStartMinutes() : SPKGhostModeScheduleEndMinutes();
    NSDate *midnight = [NSCalendar.currentCalendar startOfDayForDate:[NSDate date]];
    picker.date = [midnight dateByAddingTimeInterval:minutes * 60];
    [picker addTarget:self action:@selector(timeChanged:) forControlEvents:UIControlEventValueChanged];
    picker.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:picker];
    [NSLayoutConstraint activateConstraints:@[
        [picker.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [picker.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [picker.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:16],
        [picker.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-16],
    ]];
}

- (void)doneTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)timeChanged:(UIDatePicker *)picker {
    NSDateComponents *parts = [NSCalendar.currentCalendar components:(NSCalendarUnitHour | NSCalendarUnitMinute)
                                                           fromDate:picker.date];
    NSInteger minutes = parts.hour * 60 + parts.minute;
    if (_isStart)
        SPKGhostModeSetScheduleStartMinutes(minutes);
    else
        SPKGhostModeSetScheduleEndMinutes(minutes);
}

@end

static void UrstaGhostPushTimePicker(NSString *title, BOOL isStart) {
    UIViewController *picker = [[UrstaGhostTimePickerViewController alloc] initWithTitle:title isStart:isStart];
    UIViewController *presenter = UrstaSecPresenter();
    UINavigationController *nav = [presenter isKindOfClass:UINavigationController.class]
                                      ? (UINavigationController *)presenter
                                      : presenter.navigationController;
    if (nav) {
        [nav pushViewController:picker animated:YES];
    } else {
        UINavigationController *wrapper = [[UINavigationController alloc] initWithRootViewController:picker];
        picker.navigationItem.rightBarButtonItem =
            [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                          target:picker
                                                          action:@selector(doneTapped)];
        [presenter presentViewController:wrapper animated:YES completion:nil];
    }
}

static SPKSetting *UrstaGhostTimeRow(NSString *title, BOOL isStart) {
    SPKSetting *row = [SPKSetting buttonCellWithTitle:title
                                             subtitle:nil
                                                 icon:SPKSettingsIcon(@"clock")
                                               action:^{
                                                   UrstaGhostPushTimePicker(title, isStart);
                                               }];
    row.accessoryTextProvider = ^NSString * {
        return UrstaGhostTimeString(isStart ? SPKGhostModeScheduleStartMinutes()
                                            : SPKGhostModeScheduleEndMinutes());
    };
    row.enabledProvider = ^BOOL {
        return [SPKPreferenceObjectForKey(SPKGhostModeScheduleEnabledKey) boolValue];
    };
    return row;
}

static SPKSetting *UrstaGhostDaysRow(void) {
    NSArray<NSString *> *dayTitles = @[ SPKL(@"GHOST_MODE_DAY_SUNDAY"), SPKL(@"GHOST_MODE_DAY_MONDAY"),
                                        SPKL(@"GHOST_MODE_DAY_TUESDAY"), SPKL(@"GHOST_MODE_DAY_WEDNESDAY"),
                                        SPKL(@"GHOST_MODE_DAY_THURSDAY"), SPKL(@"GHOST_MODE_DAY_FRIDAY"),
                                        SPKL(@"GHOST_MODE_DAY_SATURDAY") ];
    NSMutableArray<SPKSetting *> *rows = [NSMutableArray array];
    // Display order follows the calendar's first weekday; the mask bit is
    // always (weekday - 1) with 1 = Sunday.
    NSInteger firstWeekday = NSCalendar.currentCalendar.firstWeekday;
    for (NSInteger offset = 0; offset < 7; offset++) {
        NSInteger weekday = (firstWeekday - 1 + offset) % 7 + 1;
        SPKSetting *row = [SPKSetting switchCellWithTitle:dayTitles[weekday - 1]
                                                     icon:SPKSettingsIcon(@"calendar")
                                              defaultsKey:@""];
        row.switchValueProvider = ^BOOL {
            return (SPKGhostModeScheduleDaysMask() & (1 << (weekday - 1))) != 0;
        };
        row.switchChangeHandler = ^(BOOL isOn) {
            NSInteger mask = SPKGhostModeScheduleDaysMask();
            if (isOn)
                mask |= (1 << (weekday - 1));
            else
                mask &= ~(1 << (weekday - 1));
            SPKGhostModeSetScheduleDaysMask(mask);
        };
        [rows addObject:row];
    }
    SPKSetting *days = [SPKSetting navigationCellWithTitle:SPKL(@"GHOST_MODE_SCHEDULE_DAYS_TITLE")
                                                  subtitle:@""
                                                      icon:SPKSettingsIcon(@"calendar")
                                               navSections:@[ SPKTopicSection(@"", rows, nil) ]];
    days.accessoryTextProvider = ^NSString * {
        NSInteger mask = SPKGhostModeScheduleDaysMask();
        if (mask == 0x7F)
            return SPKL(@"GHOST_MODE_SCHEDULE_DAYS_EVERY_DAY");
        if (mask == 0)
            return SPKL(@"GHOST_MODE_SCHEDULE_DAYS_NONE");
        return [NSString stringWithFormat:@"%ld/7", (long)__builtin_popcount((unsigned)mask)];
    };
    days.enabledProvider = ^BOOL {
        return [SPKPreferenceObjectForKey(SPKGhostModeScheduleEnabledKey) boolValue];
    };
    return days;
}

static SPKSetting *UrstaGhostExceptionRow(NSString *title, NSString *iconName, NSString *defaultsKey) {
    SPKSetting *row = [SPKSetting switchCellWithTitle:title
                                                 icon:SPKSettingsIcon(iconName)
                                          defaultsKey:defaultsKey];
    row.action = ^{
        SPKGhostModeReapplyExceptions();
    };
    return row;
}

@implementation SPKUrstaSecurityPrivacySettingsProvider
+ (SPKSetting *)rootSetting {
    SPKSetting *ghost = [SPKSetting switchCellWithTitle:SPKL(@"GHOST_MODE_TITLE")
                                                   icon:SPKSettingsIcon(@"eye")
                                            defaultsKey:SPKGhostModeEnabledKey];
    ghost.helpText = SPKL(@"GHOST_MODE_HELP");
    ghost.reloadsTableOnSwitchChange = YES;
    ghost.action = ^{
        SPKGhostModeApplyManualToggle();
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
    SPKSetting *schedule = [SPKSetting switchCellWithTitle:SPKL(@"GHOST_MODE_SCHEDULE_ENABLE_TITLE")
                                                      icon:SPKSettingsIcon(@"clock")
                                               defaultsKey:SPKGhostModeScheduleEnabledKey];
    schedule.helpText = SPKL(@"GHOST_MODE_SCHEDULE_ENABLE_HELP");
    schedule.reloadsTableOnSwitchChange = YES;
    schedule.action = ^{
        SPKGhostModeEvaluateSchedule();
    };
    return SPKTopicNavigationSetting(SPKL(@"URSTA_SECURITY_PRIVACY_TITLE"), @"lock", 24.0, @[
        SPKTopicSection(SPKL(@"GHOST_MODE_TITLE"), @[ghost], nil),
        SPKTopicSection(SPKL(@"GHOST_MODE_SCHEDULE_HEADER"), @[
            schedule,
            UrstaGhostTimeRow(SPKL(@"GHOST_MODE_SCHEDULE_START_TITLE"), YES),
            UrstaGhostTimeRow(SPKL(@"GHOST_MODE_SCHEDULE_END_TITLE"), NO),
            UrstaGhostDaysRow(),
        ],
                        SPKL(@"GHOST_MODE_SCHEDULE_FOOTER")),
        SPKTopicSection(SPKL(@"GHOST_MODE_EXCEPTIONS_HEADER"), @[
            UrstaGhostExceptionRow(SPKL(@"GHOST_MODE_EXCEPT_TYPING_TITLE"), @"keyboard", SPKGhostModeExceptTypingKey),
            UrstaGhostExceptionRow(SPKL(@"GHOST_MODE_EXCEPT_SEEN_TITLE"), @"eye", SPKGhostModeExceptSeenKey),
            UrstaGhostExceptionRow(SPKL(@"GHOST_MODE_EXCEPT_STORY_TITLE"), @"story", SPKGhostModeExceptStoryKey),
            UrstaGhostExceptionRow(SPKL(@"GHOST_MODE_EXCEPT_ACTIVITY_TITLE"), @"activity", SPKGhostModeExceptActivityKey),
        ],
                        SPKL(@"GHOST_MODE_EXCEPTIONS_FOOTER")),
        SPKTopicSection(SPKL(@"TOOLS_SETTINGS_LOCK_HEADER"), @[lockSwitch, change], nil),
    ]);
}
@end

@implementation SPKUrstaConfirmActionsSettingsProvider
+ (SPKSetting *)rootSetting {
    return SPKTopicNavigationSetting(SPKL(@"URSTA_CONFIRM_ACTIONS_TITLE"), @"check", 24.0, @[
        SPKTopicSection(SPKL(@"URSTA_CONFIRM_UNDO_HEADER"), @[
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"URSTA_CONFIRM_UNDO_TITLE") icon:SPKSettingsIcon(@"undo_circle") defaultsKey:@"ursta_confirm_undo_enabled"], SPKL(@"URSTA_CONFIRM_UNDO_HELP")),
            SPKSettingWithHelp([SPKSetting stepperCellWithTitle:SPKL(@"URSTA_CONFIRM_UNDO_DELAY_TITLE")
                                                       subtitle:@""
                                                           icon:SPKSettingsIcon(@"clock")
                                                    defaultsKey:@"ursta_confirm_undo_delay_seconds"
                                                            min:2
                                                            max:15
                                                           step:1
                                                          label:SPKL(@"MESSAGES_ACTIVITY_REFRESH_INTERVAL_UNIT_PLURAL")
                                                  singularLabel:SPKL(@"MESSAGES_ACTIVITY_REFRESH_INTERVAL_UNIT_SINGULAR")],
                               SPKL(@"URSTA_CONFIRM_UNDO_DELAY_HELP")),
        ], nil),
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
