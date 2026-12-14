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
    // Live preview: the row icon becomes the picked wallpaper thumbnail
    // (iconProvider re-evaluates on every table reload, incl. the
    // viewWillAppear reload after the picker dismisses).
    wallpaper.iconProvider = ^UIImage * {
        return UrstaThemeBackgroundImageThumbnail()
            ?: SPKSettingsSystemIcon(@"photo", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular);
    };
    wallpaper.accessoryTextProvider = ^NSString * {
        return UrstaThemeHasBackgroundImage() ? @"✓" : @"";
    };

    SPKSetting *preview = [SPKSetting staticCellWithTitle:SPKL(@"URSTA_THEME_BG_PREVIEW_TITLE")
                                                 subtitle:SPKL(@"URSTA_THEME_BG_IMAGE_SET")
                                                     icon:nil];
    preview.iconProvider = ^UIImage * { return UrstaThemeBackgroundImageThumbnail(); };
    preview.hiddenProvider = ^BOOL { return !UrstaThemeHasBackgroundImage(); };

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

    // Custom designer: three gradient stops via UIColorPicker.
    NSMutableArray *customRows = [NSMutableArray array];
    for (NSArray *stop in @[
             @[ @"URSTA_THEME_CUSTOM_TOP", @"ursta_theme_custom_top" ],
             @[ @"URSTA_THEME_CUSTOM_MID", @"ursta_theme_custom_mid" ],
             @[ @"URSTA_THEME_CUSTOM_BOTTOM", @"ursta_theme_custom_bottom" ],
         ]) {
        NSString *key = stop[1];
        SPKSetting *row = [SPKSetting buttonCellWithTitle:SPKL(stop[0])
                                                 subtitle:@""
                                                     icon:SPKSettingsSystemIcon(@"eyedropper", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                   action:^{ UrstaThemePickColorForKey(key, YES); }];
        row.accessoryTextProvider = ^NSString * {
            return UrstaThemeHasColorForKey(key) ? @"✓" : @"";
        };
        [customRows addObject:row];
    }

    // Per-page colors: feed/profile/explore/reels/messages.
    NSMutableArray *surfaceRows = [NSMutableArray array];
    for (NSArray *surface in @[
             @[ @"URSTA_THEME_SURFACE_FEED", @"ursta_theme_surface_feed" ],
             @[ @"URSTA_THEME_SURFACE_PROFILE", @"ursta_theme_surface_profile" ],
             @[ @"URSTA_THEME_SURFACE_EXPLORE", @"ursta_theme_surface_explore" ],
             @[ @"URSTA_THEME_SURFACE_REELS", @"ursta_theme_surface_reels" ],
             @[ @"URSTA_THEME_SURFACE_MESSAGES", @"ursta_theme_surface_messages" ],
         ]) {
        NSString *key = surface[1];
        SPKSetting *row = [SPKSetting buttonCellWithTitle:SPKL(surface[0])
                                                 subtitle:@""
                                                     icon:SPKSettingsSystemIcon(@"paintbrush.pointed", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                   action:^{ UrstaThemePickColorForKey(key, NO); }];
        row.accessoryTextProvider = ^NSString * {
            return UrstaThemeHasColorForKey(key) ? @"✓" : @"";
        };
        [surfaceRows addObject:row];
    }

    SPKSetting *resetColors = [SPKSetting buttonCellWithTitle:SPKL(@"URSTA_THEME_CUSTOM_RESET")
                                                     subtitle:@""
                                                         icon:SPKSettingsSystemIcon(@"arrow.counterclockwise", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                       action:^{ UrstaThemeResetCustomColors(); }];

    NSArray *sections = @[
        SPKTopicSection(SPKL(@"URSTA_THEME_HEADER"), @[ master ], nil),
        SPKTopicSection(SPKL(@"URSTA_THEME_PRESETS_HEADER"), presetRows, nil),
        SPKTopicSection(SPKL(@"URSTA_THEME_BG_HEADER"), @[ gradient, chat, preview, wallpaper, dim, remove ], nil),
        SPKTopicSection(SPKL(@"URSTA_THEME_CUSTOM_HEADER"), customRows, nil),
        SPKTopicSection(SPKL(@"URSTA_THEME_SURFACES_HEADER"), surfaceRows, nil),
        SPKTopicSection(SPKL(@"URSTA_THEME_CUSTOM_HEADER"), @[ resetColors ], nil),
    ];

    SPKSetting *root = SPKTopicNavigationSetting(SPKL(@"URSTA_THEME_HEADER"), @"interface", 24.0, sections);
    root.icon = SPKSettingsSystemIcon(@"paintpalette.fill", 24.0, UIImageSymbolWeightRegular);
    root.searchKeywords = @"theme themes gradient wallpaper background colors ثيم سمة خلفية ألوان";
    return root;
}

@end
