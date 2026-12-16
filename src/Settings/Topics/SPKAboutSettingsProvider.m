#import "SPKStrings.h"
#import "SPKAboutSettingsProvider.h"

#import "../../AssetUtils.h"
#import "../../Tweak.h"
#import "../../Utils.h"
#import "../SPKTopicSettingsSupport.h"

// The IPA patcher renames the bundle to com.abddev.ursta, but some signing
// flows restore the original ID — always show the Ursta identity.
static NSString *UrstaDisplayBundleID(void) {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
    if ([bid hasPrefix:@"com.burbn.instagram"]) {
        return [@"com.abddev.ursta" stringByAppendingString:[bid substringFromIndex:@"com.burbn.instagram".length]];
    }
    return bid.length ? bid : @"com.abddev.ursta";
}

@implementation SPKAboutSettingsProvider

+ (SPKSetting *)rootSetting {
    return SPKTopicNavigationSetting(SPKL(@"ABOUT_TITLE"), @"info", 24.0, @[
        SPKTopicSection(@"Ursta", @[ // SPK_I18N_IGNORE: app name
            [SPKSetting staticCellWithTitle:@"عبدالباسط خضير (AbdDev)" // SPK_I18N_IGNORE: developer name
                                   subtitle:@"مطوّر Ursta" // SPK_I18N_IGNORE: developer credit
                                       icon:SPKSettingsIcon(@"user_circle")]
        ],
                        nil),
        SPKTopicSection(@"حسابات المطوّر", @[ // SPK_I18N_IGNORE: section title
            // All account rows use the same 24pt glyph canvas
            // (SPKSettingsSystemIcon normalizes into the settings icon
            // square). Remote logo images rendered at 45pt next to 24pt
            // glyphs -- oversized GitHub, filled Telegram circle, tiny
            // TikTok note. One style, one size, no network dependency.
            [SPKSetting linkCellWithTitle:@"GitHub — O87l/Ursta" // SPK_I18N_IGNORE: account name
                                 subtitle:@"المصدر والتحديثات" // SPK_I18N_IGNORE: link subtitle
                                       icon:SPKSettingsSystemIcon(@"chevron.left.forwardslash.chevron.right", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                      url:@"https://github.com/O87l/Ursta"],
            [SPKSetting linkCellWithTitle:@"Telegram — ABD" // SPK_I18N_IGNORE: account name
                                 subtitle:@"@ipafilesfor" // SPK_I18N_IGNORE: account handle
                                       icon:SPKSettingsSystemIcon(@"paperplane", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                      url:@"https://t.me/ipafilesfor"],
            [SPKSetting linkCellWithTitle:@"TikTok — عبدالباسط خضير" // SPK_I18N_IGNORE: account name
                                 subtitle:@"@087.n" // SPK_I18N_IGNORE: account handle
                                       icon:SPKSettingsSystemIcon(@"music.note", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                      url:@"https://www.tiktok.com/@087.n"],
            [SPKSetting linkCellWithTitle:@"Instagram — عبدالباسط خضير" // SPK_I18N_IGNORE: account name
                                 subtitle:@"@087.e" // SPK_I18N_IGNORE: account handle
                                       icon:SPKSettingsSystemIcon(@"camera", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                      url:@"https://instagram.com/087.e"],
            [SPKSetting linkCellWithTitle:@"الموقع الرسمي" // SPK_I18N_IGNORE: link title
                                 subtitle:@"o87l.github.io" // SPK_I18N_IGNORE: site address
                                       icon:SPKSettingsSystemIcon(@"globe", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                      url:@"https://o87l.github.io"]
        ],
                        nil),
        SPKTopicSection(SPKL(@"ABOUT_INFORMATION_HEADER"), @[
            [SPKSetting staticCellWithTitle:@"Ursta" // SPK_I18N_IGNORE: app name
                                   subtitle:SPKVersionString
                                       icon:[SPKAssetUtils urstaMarkIcon]],
            [SPKSetting staticCellWithTitle:SPKL(@"ABOUT_INFORMATION_INSTAGRAM_TITLE")
                                   subtitle:([NSBundle.mainBundle objectForInfoDictionaryKey:@"UrstaBaseVersion"] ?: [SPKUtils IGVersionString])
                                       icon:SPKSettingsIcon(@"app")],
            [SPKSetting staticCellWithTitle:SPKL(@"ABOUT_INFORMATION_BUNDLE_ID_TITLE")
                                   subtitle:UrstaDisplayBundleID()
                                       icon:SPKSettingsIcon(@"key")]
        ],
                        nil),
        SPKTopicSection(@"", @[
            [SPKSetting staticCellWithTitle:@"GPL-3.0" // SPK_I18N_IGNORE: license name
                                   subtitle:@"Based on Sparkle (GPL-3.0)" // SPK_I18N_IGNORE: license attribution
                                       icon:SPKSettingsIcon(@"info")],
            // Flaticon free license requires attribution for the reels
            // options glyph ابو العبد chose (2026-12-16).
            [SPKSetting linkCellWithTitle:@"Flaticon" // SPK_I18N_IGNORE: attribution name
                                 subtitle:@"Reels options icon — flaticon.com" // SPK_I18N_IGNORE: attribution
                                       icon:[SPKAssetUtils reelsOptionsIcon]
                                      url:@"https://www.flaticon.com/free-icon/menu_12786872"]
        ],
                        nil)
    ]);
}

@end
