#import "SPKStrings.h"
#import "SPKUrstaThemeSettingsProvider.h"

#import "../../Features/Interface/UrstaTheme.h"
#import "../../Utils.h"
#import "../SPKTopicSettingsSupport.h"

// Dedicated Ursta Theme page (top-level entry in settings, per user order:
// the theme gets its own interface, not buried rows inside Interface).
// Preview swatches for every gradient preset, gallery wallpaper + dimming,
// chat theme, and the master on/off. Theme is OFF by default; selecting a
// preset or picking a wallpaper turns it on so the choice shows at once.
// The background only ever sits behind content -- see UrstaTheme.m.

@implementation SPKUrstaThemeSettingsProvider

+ (SPKSetting *)rootSetting {
    SPKSetting *master = [SPKSetting switchCellWithTitle:SPKL(@"URSTA_THEME_TITLE")
                                                    icon:SPKSettingsSystemIcon(@"paintpalette", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                             defaultsKey:kUrstaThemeEnabledKey];
    master.helpText = SPKL(@"URSTA_THEME_HELP");
    master.reloadsTableOnSwitchChange = YES;
    master.action = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
    };

    NSMutableArray *presetRows = [NSMutableArray array];
    for (NSDictionary *info in UrstaThemePresetInfos()) {
        NSString *identifier = info[@"identifier"];
        SPKSetting *row = [SPKSetting buttonCellWithTitle:info[@"title"]
                                                 subtitle:@""
                                                     icon:info[@"swatch"]
                                                   action:^{ UrstaThemeSelectPreset(identifier); }];
        row.accessoryTextProvider = ^NSString * {
            return [UrstaThemeSelectedPresetID() isEqualToString:identifier] ? @"✓" : @"";
        };
        [presetRows addObject:row];
    }

    SPKSetting *gradient = [SPKSetting switchCellWithTitle:SPKL(@"URSTA_THEME_GRADIENT_TITLE")
                                                       icon:SPKSettingsSystemIcon(@"paintbrush.fill", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                defaultsKey:kUrstaThemeGradientKey];
    gradient.helpText = SPKL(@"URSTA_THEME_GRADIENT_HELP");
    gradient.action = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
    };

    SPKSetting *chat = [SPKSetting switchCellWithTitle:SPKL(@"URSTA_THEME_CHAT_TITLE")
                                                   icon:SPKSettingsSystemIcon(@"bubble.left.and.bubble.right.fill", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                            defaultsKey:kUrstaThemeChatKey];
    chat.helpText = SPKL(@"URSTA_THEME_CHAT_HELP");
    chat.action = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
    };

    SPKSetting *wallpaper = [SPKSetting buttonCellWithTitle:SPKL(@"URSTA_THEME_BG_IMAGE_TITLE")
                                                   subtitle:UrstaThemeHasBackgroundImage() ? SPKL(@"URSTA_THEME_BG_IMAGE_SET") : @""
                                                       icon:SPKSettingsSystemIcon(@"photo", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                     action:^{ UrstaThemePickBackgroundImage(); }];
    wallpaper.helpText = SPKL(@"URSTA_THEME_BG_IMAGE_HELP");

    SPKSetting *dim = [SPKSetting stepperCellWithTitle:SPKL(@"URSTA_THEME_BG_DIM_TITLE")
                                              subtitle:@""
                                                  icon:SPKSettingsSystemIcon(@"circle.lefthalf.filled", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                           defaultsKey:kUrstaThemeBackgroundDimKey
                                                   min:0 max:90 step:5
                                                 label:@"%" singularLabel:@"%"];
    dim.helpText = SPKL(@"URSTA_THEME_BG_DIM_HELP");
    dim.action = ^{ [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil]; };

    SPKSetting *remove = [SPKSetting buttonCellWithTitle:SPKL(@"URSTA_THEME_BG_REMOVE_TITLE")
                                                subtitle:@""
                                                    icon:SPKSettingsSystemIcon(@"trash", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                  action:^{ UrstaThemeRemoveBackgroundImage(); }];

    NSArray *sections = @[
        SPKTopicSection(SPKL(@"URSTA_THEME_HEADER"), @[ master ], nil),
        SPKTopicSection(SPKL(@"URSTA_THEME_PRESETS_HEADER"), presetRows, nil),
        SPKTopicSection(SPKL(@"URSTA_THEME_BG_HEADER"), @[ gradient, chat, wallpaper, dim, remove ], nil),
    ];

    SPKSetting *root = SPKTopicNavigationSetting(SPKL(@"URSTA_THEME_HEADER"), @"interface", 24.0, sections);
    root.icon = SPKSettingsSystemIcon(@"paintpalette.fill", 24.0, UIImageSymbolWeightRegular);
    root.searchKeywords = @"theme themes gradient wallpaper background colors ثيم سمة خلفية ألوان";
    return root;
}

@end
