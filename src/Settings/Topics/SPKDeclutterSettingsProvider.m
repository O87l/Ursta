#import "SPKStrings.h"
#import "SPKDeclutterSettingsProvider.h"

#import "../SPKTopicSettingsSupport.h"
#import "SPKFeedSettingsProvider.h"
#import "SPKGeneralSettingsProvider.h"
#import "SPKInterfaceSettingsProvider.h"
#import "SPKMessagesSettingsProvider.h"
#import "SPKProfileSettingsProvider.h"
#import "SPKReelsSettingsProvider.h"
#import "SPKStoriesSettingsProvider.h"
#import "SPKToolsSettingsProvider.h"
#import "SPKUrstaSecurityConfirmSettingsProviders.h"

// Declutter: every existing "hide" switch in one place, grouped by area.
//
// The rows are harvested live from the other providers' freshly built
// sections instead of being re-declared here, so each switch keeps its exact
// title, subtitle, help text, defaults key, requiresRestart flag and any
// custom switchChangeHandler (e.g. the app-badge and explore-grid side
// effects) — toggling from Declutter is identical to toggling on the
// original page, and a hide switch added to any harvested provider shows up
// here automatically. A row is a hide switch when it is a switch cell whose
// defaults key contains "_hide_" (all current keys match: feed_hide_*,
// general_hide_*, msgs_hide_*, ursta_reels_hide_*, ...). Duplicates across
// providers (msgs_hide_vanish_screenshot also lives in Security & Privacy)
// keep only their first occurrence.

static void SPKDeclutterCollectHideSwitches(NSArray *sections,
                                            NSMutableArray<SPKSetting *> *rows,
                                            NSMutableSet<NSString *> *seenKeys,
                                            NSUInteger depth) {
    if (depth > 4)
        return;
    for (NSDictionary *section in sections) {
        NSArray *sectionRows = [section[@"rows"] isKindOfClass:[NSArray class]] ? section[@"rows"] : @[];
        for (SPKSetting *row in sectionRows) {
            if (![row isKindOfClass:[SPKSetting class]])
                continue;
            if (row.type == SPKTableCellSwitch &&
                row.defaultsKey.length > 0 &&
                [row.defaultsKey containsString:@"_hide_"] &&
                ![seenKeys containsObject:row.defaultsKey]) {
                [seenKeys addObject:row.defaultsKey];
                [rows addObject:row];
            }
            // Stories/Messages expose their sections via searchSectionsProvider
            // (their root rows push a view controller); other topics nest
            // sub-pages in navSections. Walk both, like settings search does.
            NSArray *childSections = row.navSections.count > 0
                                         ? row.navSections
                                         : (row.searchSectionsProvider ? row.searchSectionsProvider() : nil);
            if (childSections.count > 0)
                SPKDeclutterCollectHideSwitches(childSections, rows, seenKeys, depth + 1);
        }
    }
}

@implementation SPKDeclutterSettingsProvider

+ (SPKSetting *)rootSetting {
    // Area order mirrors the settings root: General, Feed, Stories, Reels,
    // Messages, Profile, Interface, Tools, then Security & Privacy (today it
    // only duplicates a Messages switch, so its section is skipped as empty;
    // it stays in the list so a future unique hide switch there is picked up).
    NSArray<NSDictionary *> *areas = @[
        @{@"header" : SPKL(@"GENERAL_TITLE"), @"root" : [SPKGeneralSettingsProvider rootSetting]},
        @{@"header" : SPKL(@"FEED_TITLE"), @"root" : [SPKFeedSettingsProvider rootSetting]},
        @{@"header" : SPKL(@"STORIES_OTHER_STORIES_TITLE"), @"root" : [SPKStoriesSettingsProvider rootSetting]},
        @{@"header" : SPKL(@"REELS_TITLE"), @"root" : [SPKReelsSettingsProvider rootSetting]},
        @{@"header" : SPKL(@"MESSAGES_CONFIRMATION_MESSAGES_TITLE"), @"root" : [SPKMessagesSettingsProvider rootSetting]},
        @{@"header" : SPKL(@"PROFILE_TITLE"), @"root" : [SPKProfileSettingsProvider rootSetting]},
        @{@"header" : SPKL(@"INTERFACE_TITLE"), @"root" : [SPKInterfaceSettingsProvider rootSetting]},
        @{@"header" : SPKL(@"TOOLS_TITLE"), @"root" : [SPKToolsSettingsProvider rootSetting]},
        @{@"header" : SPKL(@"URSTA_SECURITY_PRIVACY_TITLE"), @"root" : [SPKUrstaSecurityPrivacySettingsProvider rootSetting]},
    ];

    NSMutableArray *sections = [NSMutableArray array];
    NSMutableSet<NSString *> *seenKeys = [NSMutableSet set];
    for (NSDictionary *area in areas) {
        SPKSetting *areaRoot = area[@"root"];
        NSArray *areaSections = areaRoot.navSections.count > 0
                                    ? areaRoot.navSections
                                    : (areaRoot.searchSectionsProvider ? areaRoot.searchSectionsProvider() : nil);
        NSMutableArray<SPKSetting *> *rows = [NSMutableArray array];
        SPKDeclutterCollectHideSwitches(areaSections, rows, seenKeys, 0);
        if (rows.count > 0)
            [sections addObject:SPKTopicSection(area[@"header"], rows, nil)];
    }

    SPKSetting *root = SPKTopicNavigationSetting(SPKL(@"URSTA_DECLUTTER_TITLE"), @"eye_off", 24.0, sections);
    root.subtitle = SPKL(@"URSTA_DECLUTTER_SUBTITLE");
    root.helpText = SPKL(@"URSTA_DECLUTTER_HELP");
    root.searchKeywords = @"declutter hide hidden clean interface remove ads suggested";
    return root;
}

@end
