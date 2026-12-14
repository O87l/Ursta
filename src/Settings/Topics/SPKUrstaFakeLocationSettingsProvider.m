#import "SPKStrings.h"
#import "SPKUrstaFakeLocationSettingsProvider.h"

#import "../../Features/General/UrstaFakeLocation.h"
#import "../../Utils.h"
#import "../SPKTopicSettingsSupport.h"

@implementation SPKUrstaFakeLocationSettingsProvider

+ (SPKSetting *)rootSetting {
    // Master switch: plain pref-backed (so the value persists per account
    // like every other toggle) plus the change notification that re-drives
    // location managers already asking for updates.
    SPKSetting *enabled = [SPKSetting switchCellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_ENABLED_TITLE")
                                                     icon:SPKSettingsIcon(@"map")
                                              defaultsKey:kUrstaFakeLocationEnabledKey];
    enabled.helpText = SPKL(@"URSTA_FAKE_LOCATION_ENABLED_HELP");
    enabled.reloadsTableOnSwitchChange = YES;
    enabled.action = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:UrstaFakeLocationDidChangeNotification object:nil];
    };

    SPKSetting *preset = [SPKSetting menuCellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_PRESET_TITLE")
                                                  icon:SPKSettingsIcon(@"pin")
                                                  menu:UrstaFakeLocationPresetMenu()];
    preset.defaultsKey = kUrstaFakeLocationPresetKey;
    preset.helpText = SPKL(@"URSTA_FAKE_LOCATION_PRESET_HELP");
    preset.enabledProvider = ^BOOL {
        return UrstaFakeLocationEnabled();
    };

    // Custom coordinate fields only exist while the Custom preset is picked;
    // hiddenProvider also makes menuChanged: rebuild the page, so picking
    // Custom reveals them immediately.
    BOOL (^customPresetSelected)(void) = ^BOOL {
        return [[SPKUtils getStringPref:kUrstaFakeLocationPresetKey] isEqualToString:@"custom"];
    };

    SPKSetting *latitude = [SPKSetting textFieldCellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_LATITUDE_TITLE")
                                                  placeholder:@"33.3152" // SPK_I18N_IGNORE: example coordinate
                                                 keyboardType:UIKeyboardTypeNumbersAndPunctuation
                                                  defaultsKey:kUrstaFakeLocationLatitudeKey];
    latitude.helpText = SPKL(@"URSTA_FAKE_LOCATION_LATITUDE_HELP");
    latitude.enabledProvider = ^BOOL {
        return UrstaFakeLocationEnabled();
    };
    latitude.hiddenProvider = ^BOOL {
        return !customPresetSelected();
    };

    SPKSetting *longitude = [SPKSetting textFieldCellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_LONGITUDE_TITLE")
                                                   placeholder:@"44.3661" // SPK_I18N_IGNORE: example coordinate
                                                  keyboardType:UIKeyboardTypeNumbersAndPunctuation
                                                   defaultsKey:kUrstaFakeLocationLongitudeKey];
    longitude.helpText = SPKL(@"URSTA_FAKE_LOCATION_LONGITUDE_HELP");
    longitude.enabledProvider = ^BOOL {
        return UrstaFakeLocationEnabled();
    };
    longitude.hiddenProvider = ^BOOL {
        return !customPresetSelected();
    };

    NSArray *sections = @[
        SPKTopicSection(SPKL(@"URSTA_FAKE_LOCATION_HEADER"), @[ enabled, preset, latitude, longitude ], nil),
    ];

    SPKSetting *root = SPKTopicNavigationSetting(SPKL(@"URSTA_FAKE_LOCATION_TITLE"), @"map", 24.0, sections);
    root.searchKeywords = @"fake location gps spoof coordinates map baghdad dubai";
    return root;
}

@end
