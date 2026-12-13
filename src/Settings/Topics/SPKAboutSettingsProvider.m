#import "SPKStrings.h"
#import "SPKAboutSettingsProvider.h"

#import "../../AssetUtils.h"
#import "../../Tweak.h"
#import "../../Utils.h"
#import "../SPKTopicSettingsSupport.h"

@implementation SPKAboutSettingsProvider

+ (SPKSetting *)rootSetting {
    // Larger, bolder title so it reads in balance with the 45pt Ko-fi icon.
    SPKSetting *donate = [SPKSetting linkCellWithTitle:SPKL(@"ABOUT_GENERAL_DONATE_WAFFLE_TITLE")
                                              subtitle:@""
                                              imageUrl:@"https://cdn.prod.website-files.com/5c14e387dab576fe667689cf/670f5a01229bf8a18f97a3c1_favion.png"
                                                   url:@"https://ko-fi.com/sparkle_ig"];
    donate.userInfo = @{
        @"titleFont" : [UIFont systemFontOfSize:20.0 weight:UIFontWeightSemibold],
        @"remoteImageCircular" : @NO
    };

    return SPKTopicNavigationSetting(SPKL(@"ABOUT_TITLE"), @"info", 24.0, @[
        SPKTopicSection(@"Ursta", @[ // SPK_I18N_IGNORE: app name
            [SPKSetting staticCellWithTitle:@"عبدالباسط خضير (AbdDev)" // SPK_I18N_IGNORE: developer name
                                   subtitle:@"مطوّر Ursta" // SPK_I18N_IGNORE: developer credit
                                       icon:SPKSettingsIcon(@"person")],
            [SPKSetting linkCellWithTitle:@"GitHub — O87l/Ursta" // SPK_I18N_IGNORE: account name
                                 subtitle:@"المصدر والتحديثات" // SPK_I18N_IGNORE: link subtitle
                                 imageUrl:@"https://i.imgur.com/BBUNzeP.png"
                                      url:@"https://github.com/O87l/Ursta"],
            [SPKSetting linkCellWithTitle:@"Telegram — ABD" // SPK_I18N_IGNORE: account name
                                 subtitle:@"@ipafilesfor" // SPK_I18N_IGNORE: account handle
                                 imageUrl:@"https://upload.wikimedia.org/wikipedia/commons/thumb/8/82/Telegram_logo.svg/960px-Telegram_logo.svg.png"
                                      url:@"https://t.me/ipafilesfor"],
            [SPKSetting linkCellWithTitle:@"TikTok — عبدالباسط خضير" // SPK_I18N_IGNORE: account name
                                 subtitle:@"@087.n" // SPK_I18N_IGNORE: account handle
                                       icon:SPKSettingsIcon(@"person")
                                      url:@"https://www.tiktok.com/@087.n"],
            [SPKSetting linkCellWithTitle:@"الموقع الرسمي" // SPK_I18N_IGNORE: link title
                                 subtitle:@"o87l.github.io" // SPK_I18N_IGNORE: site address
                                       icon:SPKSettingsIcon(@"app")
                                      url:@"https://o87l.github.io"]
        ],
                        nil),
        SPKTopicSection(SPKL(@"ABOUT_SUPPORT_HEADER"), @[
            SPKSettingWithHelp(donate, SPKL(@"ABOUT_SUPPORT_DONATE_HELP"))
        ],
                        nil),
        SPKTopicSection(SPKL(@"ABOUT_INFORMATION_HEADER"), @[
            [SPKSetting staticCellWithTitle:SPKL(@"ABOUT_INFORMATION_SPARKLE_TITLE")
                                   subtitle:SPKVersionString
                                       icon:SPKSettingsIcon(@"action")],
            [SPKSetting staticCellWithTitle:SPKL(@"ABOUT_INFORMATION_INSTAGRAM_TITLE")
                                   subtitle:[SPKUtils IGVersionString]
                                       icon:SPKSettingsIcon(@"app")],
            [SPKSetting staticCellWithTitle:SPKL(@"ABOUT_INFORMATION_BUNDLE_ID_TITLE")
                                   subtitle:[[NSBundle mainBundle] bundleIdentifier]
                                       icon:SPKSettingsIcon(@"key")]
        ],
                        nil),
        SPKTopicSection(@"", @[
            [SPKSetting linkCellWithTitle:SPKL(@"ABOUT_INFORMATION_WAFFLE_TITLE")
                                 subtitle:SPKL(@"ABOUT_INFORMATION_SPARKLE_DEVELOPER_SUBTITLE")
                                 imageUrl:@"https://avatars.githubusercontent.com/u/117626247?v=4"
                                      url:@"https://github.com/efibalogh"],
            [SPKSetting linkCellWithTitle:SPKL(@"ABOUT_INFORMATION_VIEW_SOURCE_CODE_TITLE")
                                 subtitle:SPKL(@"ABOUT_INFORMATION_TAP_OPEN_GITHUB_SUBTITLE")
                                 imageUrl:@"https://i.imgur.com/BBUNzeP.png"
                                      url:@"https://github.com/efibalogh/sparkle-ig"]
        ],
                        nil),
        SPKTopicSection(SPKL(@"ABOUT_COMMUNITY_HEADER"), @[
            [SPKSetting linkCellWithTitle:SPKL(@"ABOUT_COMMUNITY_TELEGRAM_CHANNEL_TITLE")
                                 subtitle:SPKL(@"ABOUT_COMMUNITY_JOIN_COMMUNITY_UPDATES_SUPPORT_SUBTITLE")
                                 imageUrl:@"https://upload.wikimedia.org/wikipedia/commons/thumb/8/82/Telegram_logo.svg/960px-Telegram_logo.svg.png"
                                      url:@"https://t.me/sparkle_ig"],
        ],
                        nil),
        SPKTopicSection(SPKL(@"ABOUT_CREDITS_HEADER"), @[
            [SPKSetting linkCellWithTitle:SPKL(@"ABOUT_CREDITS_SOCUUL_SCINSTA_TITLE")
                                 subtitle:SPKL(@"ABOUT_CREDITS_BASE_PROJECT_SPARKLE_BUILT_SUBTITLE")
                                 imageUrl:@"https://i.imgur.com/c9CbytZ.png"
                                      url:@"https://github.com/SoCuul/SCInsta"],
            [SPKSetting linkCellWithTitle:SPKL(@"ABOUT_CREDITS_RYUK_RYUKGRAM_TITLE")
                                 subtitle:SPKL(@"ABOUT_CREDITS_CODE_INSPIRATION_HELP_SUBTITLE")
                                 imageUrl:@"https://avatars.githubusercontent.com/u/51106560?v=4"
                                      url:@"https://github.com/faroukbmiled/"],
            [SPKSetting linkCellWithTitle:SPKL(@"ABOUT_CREDITS_N3D1117_INSTASANE_TITLE")
                                 subtitle:SPKL(@"ABOUT_CREDITS_FOLLOWING_FEED_MODE_SUBTITLE")
                                 imageUrl:@"https://avatars.githubusercontent.com/u/11541888?v=4"
                                      url:@"https://github.com/n3d1117/InstaSane"],
            [SPKSetting linkCellWithTitle:SPKL(@"ABOUT_CREDITS_ASDFZXCVBN_ZXPLUGINSINJECT_TITLE")
                                 subtitle:SPKL(@"ABOUT_CREDITS_FIXES_SIDELOADED_INSTALLS_SUBTITLE")
                                 imageUrl:@"https://avatars.githubusercontent.com/u/109937991?v=4"
                                      url:@"https://github.com/asdfzxcvbn/zxPluginsInject"]
        ],
                        nil),
        SPKTopicSection(@"", @[
            [SPKSetting staticCellWithTitle:@"@grxphxnx" // SPK_I18N_IGNORE: contributor name
                                   subtitle:SPKL(@"ABOUT_CREDITS_LOCALIZATION_SUBTITLE")
                                   imageUrl:@"https://avatars.githubusercontent.com/u/26267688?v=4"]
        ],
                        nil)
    ]);
}

@end
