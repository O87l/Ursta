#import "SPKStrings.h"
#import "TweakSettings.h"

#import "../Features/Profile/UrstaFollowRequests.h"
#import "../Shared/Stories/UrstaStoriesArchiveStore.h"
#import "../Shared/Stories/UrstaStoriesArchiveViewController.h"
#import "../Tweak.h"
#import "SPKTopicSettingsSupport.h"
#import "Topics/SPKAboutSettingsProvider.h"
#import "Topics/SPKDataSettingsProvider.h"
#import "Topics/SPKDeclutterSettingsProvider.h"
#import "Topics/SPKDownloadsSettingsProvider.h"
#import "Topics/SPKFeedSettingsProvider.h"
#import "Topics/SPKGallerySettingsProvider.h"
#import "Topics/SPKGeneralSettingsProvider.h"
#import "Topics/SPKHookBisectSettingsProvider.h"
#import "Topics/SPKInstantsSettingsProvider.h"
#import "Topics/SPKInterfaceSettingsProvider.h"
#import "Topics/SPKMessagesSettingsProvider.h"
#import "Topics/SPKProfileAnalyzerSettingsProvider.h"
#import "Topics/SPKProfileSettingsProvider.h"
#import "Topics/SPKReelsSettingsProvider.h"
#import "Topics/SPKStoriesSettingsProvider.h"
#import "Topics/SPKToolsSettingsProvider.h"
#import "Topics/SPKUrstaFakeLocationSettingsProvider.h"
#import "Topics/SPKUrstaFeatureLabSettingsProvider.h"
#import "Topics/SPKUrstaSecurityConfirmSettingsProviders.h"
#import "Topics/SPKUrstaThemeSettingsProvider.h"

// Settings root, organized RyukGram-style (clean-room layout): a header card,
// then grouped sections — Instagram, Privacy & Control, Extras, Appearance,
// App, About. Every row keeps its existing provider; only grouping, titles,
// «جديد» badges and the two promoted rows (stories archive, follow requests)
// are new here.

static SPKSetting *SPKUrstaRootBadge(SPKSetting *setting) {
    setting.badgeText = SPKL(@"URSTA_ROOT_NEW_BADGE");
    return setting;
}

static SPKSetting *SPKUrstaRootRetitle(SPKSetting *setting, NSString *title) {
    setting.title = title;
    return setting;
}

@implementation SPKTweakSettings

+ (NSArray *)sections {
    // Header card: Ursta identity + settings profiles.
    SPKSetting *identity = [SPKSetting navigationCellWithTitle:@"Ursta" // SPK_I18N_IGNORE: app name
                                                      subtitle:[NSString stringWithFormat:SPKL(@"URSTA_ROOT_IDENTITY_SUBTITLE_FORMAT"), SPKVersionString ?: @""]
                                                          icon:SPKSettingsSystemIcon(@"sparkles", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                   navSections:[SPKAboutSettingsProvider rootSetting].navSections];
    SPKSetting *profiles = SPKUrstaRootRetitle([SPKDataSettingsProvider rootSetting], SPKL(@"URSTA_ROOT_PROFILES_TITLE"));
    profiles.accessoryTextProvider = ^NSString * {
        return SPKL(@"URSTA_ROOT_PROFILES_DEFAULT");
    };

    // Promoted extras rows (also reachable inside Stories / Profile).
    SPKSetting *storiesArchive = [SPKSetting navigationCellWithTitle:SPKL(@"URSTA_STORIES_ARCHIVE_TITLE")
                                                            subtitle:@""
                                                                icon:SPKSettingsIcon(@"story")
                                                      viewController:[[UrstaStoriesArchiveViewController alloc] init]];
    storiesArchive.accessoryTextProvider = ^NSString * {
        return [NSString stringWithFormat:@"%lu", (unsigned long)[UrstaStoriesArchiveStore archivedStoryCount]];
    };
    SPKSetting *followRequests = [SPKSetting navigationCellWithTitle:SPKL(@"URSTA_FOLLOW_REQUESTS_TITLE")
                                                            subtitle:@""
                                                                icon:SPKSettingsIcon(@"user_follow")
                                                      viewController:[[UrstaFollowRequestsViewController alloc] init]];
    followRequests.accessoryTextProvider = ^NSString * {
        return [NSString stringWithFormat:@"%lu", (unsigned long)[UrstaFollowRequestsStore entryCount]];
    };

    SPKSetting *about = SPKUrstaRootBadge([SPKAboutSettingsProvider rootSetting]);
    about.subtitle = SPKL(@"URSTA_ROOT_ABOUT_SUBTITLE");

    return @[
        @{
            @"header" : @"",
            @"rows" : @[ identity, profiles ]
        },
        @{
            @"header" : SPKL(@"URSTA_ROOT_INSTAGRAM_HEADER"),
            @"rows" : @[
                [SPKGeneralSettingsProvider rootSetting],
                [SPKFeedSettingsProvider rootSetting],
                SPKUrstaRootBadge([SPKStoriesSettingsProvider rootSetting]),
                SPKUrstaRootBadge([SPKReelsSettingsProvider rootSetting]),
                SPKUrstaRootBadge([SPKMessagesSettingsProvider rootSetting]),
                [SPKInstantsSettingsProvider rootSetting],
                SPKUrstaRootBadge([SPKProfileSettingsProvider rootSetting])
            ]
        },
        @{
            @"header" : SPKL(@"URSTA_ROOT_PRIVACY_HEADER"),
            @"rows" : @[
                [SPKUrstaSecurityPrivacySettingsProvider rootSetting],
                SPKUrstaRootBadge([SPKUrstaConfirmActionsSettingsProvider rootSetting])
            ]
        },
        @{
            @"header" : SPKL(@"URSTA_ROOT_EXTRAS_HEADER"),
            @"rows" : @[
                [SPKProfileAnalyzerSettingsProvider rootSetting],
                SPKUrstaRootBadge(storiesArchive),
                SPKUrstaRootBadge(followRequests),
                SPKUrstaRootBadge(SPKUrstaRootRetitle([SPKDownloadsSettingsProvider rootSetting], SPKL(@"URSTA_ROOT_MEDIA_SAVING_TITLE"))),
                SPKUrstaRootBadge([SPKGallerySettingsProvider rootSetting]),
                [SPKUrstaFakeLocationSettingsProvider rootSetting],
                SPKUrstaRootBadge([SPKUrstaFeatureLabSettingsProvider rootSetting]),
                SPKUrstaRootBadge([SPKDeclutterSettingsProvider rootSetting])
            ]
        },
        @{
            @"header" : SPKL(@"URSTA_ROOT_APPEARANCE_HEADER"),
            @"rows" : @[
                SPKUrstaRootBadge([SPKInterfaceSettingsProvider rootSetting]),
                SPKUrstaRootBadge([SPKUrstaThemeSettingsProvider rootSetting])
            ]
        },
        @{
            @"header" : SPKL(@"URSTA_ROOT_APP_HEADER"),
            @"rows" : @[
                SPKUrstaRootBadge(SPKUrstaRootRetitle([SPKDataSettingsProvider rootSetting], SPKL(@"URSTA_ROOT_BACKUP_TITLE"))),
                SPKUrstaRootBadge(SPKUrstaRootRetitle([SPKToolsSettingsProvider rootSetting], SPKL(@"URSTA_ROOT_ADVANCED_TITLE"))),
                SPKUrstaRootBadge(SPKUrstaRootRetitle([SPKHookBisectSettingsProvider rootSetting], SPKL(@"URSTA_ROOT_DEBUG_TITLE")))
            ]
        },
        @{
            @"header" : @"",
            @"rows" : @[ about ]
        }
    ];
}

+ (NSString *)title {
    return SPKL(@"ABOUT_INFORMATION_SPARKLE_TITLE");
}

@end
