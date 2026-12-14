#import "SPKStrings.h"
#import "SPKUrstaFeatureLabSettingsProvider.h"

#import "../../Features/Interface/UrstaFeatureLab.h"
#import "../SPKTopicSettingsSupport.h"

// Feature Lab: only Instagram experiment gates already referenced by name in
// this codebase are listed (the Liquid Glass navigation experiment helper
// and the floating-tab-bar C symbol, both in LiquidGlass.xm). There is no
// generic gatekeeper / mobileconfig / feature-flag surface referenced in
// src/ or InstagramHeaders.h, so no other flag names are invented here; new
// entries belong in this list only once a gate is verified on-device and
// referenced by a hook. Each toggle forces its single gate on independently
// of the main Liquid Glass preference and needs a restart, because the
// hooks install at launch.

@implementation SPKUrstaFeatureLabSettingsProvider

+ (SPKSetting *)rootSetting {
    SPKSetting *about = [SPKSetting staticCellWithTitle:SPKL(@"URSTA_FEATURE_LAB_ABOUT_TITLE")
                                               subtitle:SPKL(@"URSTA_FEATURE_LAB_ABOUT_SUBTITLE")
                                                   icon:SPKSettingsIcon(@"beaker")];
    about.helpText = SPKL(@"URSTA_FEATURE_LAB_ABOUT_HELP");

    NSArray *sections = @[
        SPKTopicSection(SPKL(@"URSTA_FEATURE_LAB_HEADER"), @[
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"URSTA_FEATURE_LAB_LIQUID_GLASS_NAV_TITLE")
                                                          icon:SPKSettingsIcon(@"beaker")
                                                   defaultsKey:kUrstaFeatureLabLiquidGlassNavKey
                                               requiresRestart:YES],
                               SPKL(@"URSTA_FEATURE_LAB_LIQUID_GLASS_NAV_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"URSTA_FEATURE_LAB_LIQUID_GLASS_HOME_HEADER_TITLE")
                                                          icon:SPKSettingsIcon(@"home")
                                                   defaultsKey:kUrstaFeatureLabLiquidGlassHomeHeaderKey
                                               requiresRestart:YES],
                               SPKL(@"URSTA_FEATURE_LAB_LIQUID_GLASS_HOME_HEADER_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"URSTA_FEATURE_LAB_FLOATING_TAB_BAR_TITLE")
                                                          icon:SPKSettingsIcon(@"flag")
                                                   defaultsKey:kUrstaFeatureLabFloatingTabBarKey
                                               requiresRestart:YES],
                               SPKL(@"URSTA_FEATURE_LAB_FLOATING_TAB_BAR_HELP")),
        ],
                        nil),
        SPKTopicSection(@"", @[ about ], nil),
    ];

    SPKSetting *root = SPKTopicNavigationSetting(SPKL(@"URSTA_FEATURE_LAB_TITLE"), @"beaker", 24.0, sections);
    root.searchKeywords = @"feature lab experiment flags gatekeeper hidden beta";
    return root;
}

@end
