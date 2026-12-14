#import "SPKStrings.h"
#import "SPKInterfaceSettingsProvider.h"
#import "../../Shared/Fonts/SPKFontManager.h"
#import "../../Shared/UI/SPKChrome.h"
#import "../SPKFontPickerViewController.h"
#import "../../Utils.h"
#import "../SPKPreferenceAvailability.h"
#import "../SPKPreferences.h"
#import "../SPKTopicSettingsSupport.h"
#import "../../Features/Interface/UrstaTheme.h"
#import "../../Shared/Navigation/SPKTabConfiguration.h"
#import "../SPKTabEditorViewController.h"
#import "SPKNotificationSettingsProvider.h"

@implementation SPKInterfaceSettingsProvider

+ (SPKSetting *)rootSetting {
    NSMutableArray *sections = [NSMutableArray arrayWithArray:@[
        SPKTopicSection(SPKL(@"URSTA_THEME_HEADER"), @[
            ({
                // Ursta accent theme: plain pref-backed switch (so turning it
                // on also runs the feature installers) + a preset menu gated
                // on it. Both post the change notification the theme engine
                // observes; turning the switch off restores original tints.
                SPKSetting *theme = [SPKSetting switchCellWithTitle:SPKL(@"URSTA_THEME_TITLE")
                                                               icon:SPKSettingsSystemIcon(@"paintpalette", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                        defaultsKey:kUrstaThemeEnabledKey];
                theme.helpText = SPKL(@"URSTA_THEME_HELP");
                theme.reloadsTableOnSwitchChange = YES;
                theme.action = ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
                };
                theme;
            }),
            ({
                SPKSetting *preset = [SPKSetting menuCellWithTitle:SPKL(@"URSTA_THEME_PRESET_TITLE")
                                                              icon:SPKSettingsSystemIcon(@"paintpalette.fill", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                              menu:UrstaThemePresetMenu()];
                preset.defaultsKey = kUrstaThemePresetKey;
                preset.enabledProvider = ^BOOL {
                    return [SPKUtils getBoolPref:kUrstaThemeEnabledKey];
                };
                preset.helpText = SPKL(@"URSTA_THEME_PRESET_HELP");
                preset;
            }),
            ({
                // Full purple gradient background on the main surfaces
                // (window/root/table/collection backgrounds). Gated on the
                // master theme switch; turning it off restores the exact
                // original backgrounds.
                SPKSetting *gradient = [SPKSetting switchCellWithTitle:SPKL(@"URSTA_THEME_GRADIENT_TITLE")
                                                                   icon:SPKSettingsSystemIcon(@"paintbrush.fill", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                            defaultsKey:kUrstaThemeGradientKey];
                gradient.enabledProvider = ^BOOL {
                    return [SPKUtils getBoolPref:kUrstaThemeEnabledKey];
                };
                gradient.helpText = SPKL(@"URSTA_THEME_GRADIENT_HELP");
                gradient.action = ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
                };
                gradient;
            }),
            ({
                // Chat theme: the same purple gradient plus the accent tint
                // inside DM threads only.
                SPKSetting *chat = [SPKSetting switchCellWithTitle:SPKL(@"URSTA_THEME_CHAT_TITLE")
                                                               icon:SPKSettingsSystemIcon(@"bubble.left.and.bubble.right.fill", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                        defaultsKey:kUrstaThemeChatKey];
                chat.enabledProvider = ^BOOL {
                    return [SPKUtils getBoolPref:kUrstaThemeEnabledKey];
                };
                chat.helpText = SPKL(@"URSTA_THEME_CHAT_HELP");
                chat.action = ^{
                    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
                };
                chat;
            }),
            ({
                SPKSetting *bg = [SPKSetting buttonCellWithTitle:SPKL(@"URSTA_THEME_BG_IMAGE_TITLE")
                                                       subtitle:UrstaThemeHasBackgroundImage() ? SPKL(@"URSTA_THEME_BG_IMAGE_SET") : @""
                                                           icon:SPKSettingsSystemIcon(@"photo", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                         action:^{ UrstaThemePickBackgroundImage(); }];
                bg.helpText = SPKL(@"URSTA_THEME_BG_IMAGE_HELP");
                bg;
            }),
            ({
                SPKSetting *dim = [SPKSetting stepperCellWithTitle:SPKL(@"URSTA_THEME_BG_DIM_TITLE")
                                                         subtitle:@""
                                                             icon:SPKSettingsSystemIcon(@"circle.lefthalf.filled", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                      defaultsKey:kUrstaThemeBackgroundDimKey
                                                              min:0 max:90 step:5
                                                            label:@"%" singularLabel:@"%"];
                dim.helpText = SPKL(@"URSTA_THEME_BG_DIM_HELP");
                dim.action = ^{ [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil]; };
                dim;
            }),
            ({
                SPKSetting *remove = [SPKSetting buttonCellWithTitle:SPKL(@"URSTA_THEME_BG_REMOVE_TITLE")
                                                           subtitle:@""
                                                               icon:SPKSettingsSystemIcon(@"trash", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                             action:^{ UrstaThemeRemoveBackgroundImage(); }];
                remove;
            }),
        ],
                        nil),
        SPKTopicSection(SPKL(@"INTERFACE_NOTIFICATIONS_HEADER"), @[
            SPKSettingWithHelp([SPKSetting navigationCellWithTitle:SPKL(@"INTERFACE_NOTIFICATIONS_HEADER")
                                           subtitle:@""
                                               icon:SPKSettingsIcon(@"notification")
                                        navSections:[SPKNotificationSettingsProvider sections]],
                               SPKL(@"INTERFACE_NOTIFICATIONS_HELP"))
        ],
                        nil),
        SPKTopicSection(SPKL(@"INTERFACE_TABS_HEADER"), @[
            SPKSettingWithHelp([SPKSetting navigationCellWithTitle:SPKL(@"INTERFACE_TABS_TAB_EDITOR_TITLE")
                                           subtitle:@""
                                               icon:SPKSettingsIcon(@"edit")
                                     viewController:[[SPKTabEditorViewController alloc] init]],
                               SPKL(@"INTERFACE_TABS_TAB_EDITOR_HELP")),
        ],
                        nil),
        SPKTopicSection(SPKL(@"INTERFACE_APPEARANCE_HEADER"), @[
            ({
                SPKSetting *appFont = [SPKSetting navigationCellWithTitle:SPKL(@"FONT_APP_FONT_TITLE")
                                                                 subtitle:@""
                                                                     icon:SPKSettingsIcon(@"text")
                                                           viewController:[[SPKFontPickerViewController alloc] init]];
                appFont.accessoryTextProvider = ^NSString * {
                    return [SPKFontManager selectedFamilyName] ?: SPKL(@"FONT_DEFAULT_ROW_TITLE");
                };
                appFont.helpText = SPKL(@"INTERFACE_APPEARANCE_APP_FONT_HELP");
                appFont;
            }),
        ],
                        nil),
        SPKTopicSection(SPKL(@"INTERFACE_EXPLORE_SEARCH_HEADER"), @[
            ({
                SPKSetting *s = [SPKSetting switchCellWithTitle:SPKL(@"INTERFACE_EXPLORE_SEARCH_HIDE_EXPLORE_POSTS_GRID_TITLE")
                                                           icon:SPKSettingsIcon(@"explore_grid")
                                                    defaultsKey:@"interface_hide_explore_grid"];
                s.switchChangeHandler = ^(BOOL isOn) {
                    SPKPreferenceSetObject(@(isOn), @"interface_hide_explore_grid");
                    [[NSNotificationCenter defaultCenter] postNotificationName:SPKHideExploreGridPreferenceDidChangeNotification object:nil];
                };
                s.helpText = SPKL(@"INTERFACE_EXPLORE_SEARCH_HIDE_EXPLORE_GRID_HELP");
                s;
            }),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"INTERFACE_EXPLORE_SEARCH_HIDE_TRENDING_SEARCHES_TITLE")
                                           icon:SPKSettingsIcon(@"trending")
                                    defaultsKey:@"interface_hide_trending_searches"
                                requiresRestart:YES],
                               SPKL(@"INTERFACE_EXPLORE_SEARCH_HIDE_TRENDING_SEARCHES_HELP")),
            SPKSettingWithHelp([SPKSetting switchCellWithTitle:SPKL(@"INTERFACE_EXPLORE_SEARCH_OPEN_CLIPBOARD_LINK_TITLE")
                                           icon:SPKSettingsIcon(@"link")
                                    defaultsKey:@"interface_open_clipboard_link"],
                               SPKL(@"INTERFACE_EXPLORE_SEARCH_OPEN_CLIPBOARD_LINK_HELP"))
        ],
                        nil),
        SPKTopicSection(SPKL(@"INTERFACE_CAPTURE_HEADER"), @[
            ({
                SPKSetting *s = [SPKSetting switchCellWithTitle:SPKL(@"INTERFACE_CAPTURE_HIDE_UI_CAPTURE_TITLE")
                                                           icon:nil
                                                    defaultsKey:@"interface_hide_ui_on_capture"];
                s.switchChangeHandler = ^(BOOL isOn) {
                    [[NSUserDefaults standardUserDefaults] setBool:isOn forKey:@"interface_hide_ui_on_capture"];
                    [[NSNotificationCenter defaultCenter] postNotificationName:SPKHideUIOnCapturePreferenceDidChangeNotification object:nil];
                };
                s.helpText = SPKL(@"INTERFACE_CAPTURE_HIDE_UI_CAPTURE_HELP");
                s;
            })
        ],
                        nil)
    ]];

    {
        // Tab Bar Behavior is shared by both presentations: it configures the
        // scroll behavior of the (pill/glass) tab bar and is enabled whenever
        // the Liquid Glass pref is on.
        SPKSetting *(^tabBarBehaviorCell)(void) = ^SPKSetting * {
            SPKSetting *tabBarBehavior = [SPKSetting menuCellWithTitle:SPKL(@"INTERFACE_CAPTURE_TAB_BAR_BEHAVIOR_TITLE")
                                                                  icon:nil
                                                                  menu:SPKLiquidGlassTabBarStateMenu()];
            tabBarBehavior.defaultsKey = kSPKPrefInterfaceLiquidGlassTabBarMode;
            tabBarBehavior.enabledProvider = ^BOOL {
                return [SPKUtils getBoolPref:kSPKPrefInterfaceLiquidGlass];
            };
            tabBarBehavior.helpText = SPKL(@"INTERFACE_TAB_BAR_BEHAVIOR_HELP");
            return tabBarBehavior;
        };

        // Messages-only tab bar / header button rows apply on every iOS
        // version, so both branches below include them.
        SPKSetting *(^hideTabBarInMessagesCell)(void) = ^SPKSetting * {
            return [SPKSetting switchCellWithTitle:SPKL(@"URSTA_INTERFACE_MESSAGES_ONLY_HIDE_TAB_BAR_TITLE")
                                          subtitle:SPKL(@"URSTA_INTERFACE_MESSAGES_ONLY_HIDE_TAB_BAR_SUBTITLE")
                                       defaultsKey:@"interface_hide_tab_bar_in_messages_only"];
        };
        SPKSetting *(^showHeaderButtonInMessagesCell)(void) = ^SPKSetting * {
            return [SPKSetting switchCellWithTitle:SPKL(@"URSTA_INTERFACE_MESSAGES_ONLY_HEADER_BUTTON_TITLE")
                                          subtitle:SPKL(@"URSTA_INTERFACE_MESSAGES_ONLY_HEADER_BUTTON_SUBTITLE")
                                       defaultsKey:@"interface_show_header_button_in_messages_only"];
        };

        if (SYSTEM_VERSION_GREATER_THAN_OR_EQUAL_TO(@"26.0")) {
            // Full Liquid Glass: real glass material, progressive blur, tab bar.
            SPKSetting *liquidGlass = [SPKSetting switchCellWithTitle:SPKL(@"INTERFACE_CAPTURE_LIQUID_GLASS_TITLE")
                                                          defaultsKey:kSPKPrefInterfaceLiquidGlass
                                                      requiresRestart:YES];
            liquidGlass.switchValueProvider = ^BOOL {
                return [SPKUtils getBoolPref:kSPKPrefInterfaceLiquidGlass];
            };
            liquidGlass.helpText = SPKL(@"INTERFACE_LIQUID_GLASS_HELP");
            liquidGlass.switchChangeHandler = ^(BOOL isOn) {
                [[NSUserDefaults standardUserDefaults] setBool:isOn forKey:kSPKPrefInterfaceLiquidGlass];
                [SPKUtils showRestartConfirmation];
            };
            SPKSetting *progressiveBlur = [SPKSetting switchCellWithTitle:SPKL(@"INTERFACE_CAPTURE_PROGRESSIVE_BLUR_TITLE")
                                                             defaultsKey:kSPKPrefInterfaceProgressiveBlur
                                                          requiresRestart:YES];
            progressiveBlur.helpText = SPKL(@"INTERFACE_PROGRESSIVE_BLUR_HELP");

            [sections addObject:SPKTopicSection(SPKL(@"INTERFACE_LIQUID_GLASS_BLUR_HEADER"), @[
                          liquidGlass,
                          progressiveBlur,
                          tabBarBehaviorCell(),
                          hideTabBarInMessagesCell(),
                          showHeaderButtonInMessagesCell(),
                      ],
                                                nil)];
        } else {
            // Pre-iOS 26 can't render the glass material, but the same tab bar
            // experiment gates still reshape the bar into the floating pill.
            // Expose that as a focused toggle sharing the Liquid Glass pref.
            SPKSetting *pillTabBar = [SPKSetting switchCellWithTitle:SPKL(@"INTERFACE_LIQUID_GLASS_BLUR_PILL_SHAPED_TAB_BAR_TITLE")
                                                        defaultsKey:kSPKPrefInterfaceLiquidGlass
                                                    requiresRestart:YES];
            pillTabBar.switchValueProvider = ^BOOL {
                return [SPKUtils getBoolPref:kSPKPrefInterfaceLiquidGlass];
            };
            pillTabBar.helpText = SPKL(@"INTERFACE_PILL_TAB_BAR_HELP");
            pillTabBar.switchChangeHandler = ^(BOOL isOn) {
                [[NSUserDefaults standardUserDefaults] setBool:isOn forKey:kSPKPrefInterfaceLiquidGlass];
                [SPKUtils showRestartConfirmation];
            };

            [sections addObject:SPKTopicSection(SPKL(@"INTERFACE_TAB_BAR_HEADER"), @[
                          pillTabBar,
                          tabBarBehaviorCell(),
                          hideTabBarInMessagesCell(),
                          showHeaderButtonInMessagesCell(),
                      ],
                                                nil)];
        }
    }

    return SPKTopicNavigationSetting(SPKL(@"INTERFACE_TITLE"), @"interface", 24.0, sections);
}

@end
