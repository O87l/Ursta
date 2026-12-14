#import "../../InstagramHeaders.h"
#import "../../Utils.h"
#import "UrstaNotificationHistory.h"

static inline BOOL SPKHideFeedSuggestedUsers(void) {
    return [SPKUtils getBoolPref:@"general_hide_suggested_users_feed"];
}

static inline BOOL SPKHideProfileSuggestedUsers(void) {
    return [SPKUtils getBoolPref:@"general_hide_suggested_users_profile"];
}

static inline BOOL SPKHideActivitySuggestedUsers(void) {
    return [SPKUtils getBoolPref:@"general_hide_suggested_users_activity"];
}

static inline BOOL SPKHideFollowListSuggestedUsers(void) {
    return [SPKUtils getBoolPref:@"general_hide_suggested_users_follow_lists"];
}

static inline BOOL SPKHideSubscriptionSuggestedUsers(void) {
    return [SPKUtils getBoolPref:@"general_hide_suggested_users_subscriptions"];
}

%group SPKNoSuggestedUsersHooks

// "Welcome to instagram" suggested users in feed
%hook IGSuggestedUnitViewModel
- (id)initWithAYMFModel:(id)arg1 headerViewModel:(id)arg2 {
    if (SPKHideFeedSuggestedUsers()) {
        SPKLog(@"General", @"[Sparkle] Hiding suggested users: main feed welcome section");

        return nil;
    }

    return %orig;
}
%end

%hook IGSuggestionsUnitViewModel
- (id)initWithAYMFModel:(id)arg1 headerViewModel:(id)arg2 {
    if (SPKHideFeedSuggestedUsers()) {
        SPKLog(@"General", @"[Sparkle] Hiding suggested users: main feed welcome section");

        return nil;
    }

    return %orig;
}
%end

// Suggested users in profile header
%hook IGProfileHeaderView
- (id)objectsForListAdapter:(id)arg1 {
    NSArray *originalObjs = %orig();
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (id obj in originalObjs) {
        BOOL shouldHide = NO;

        if (SPKHideProfileSuggestedUsers()) {
            if ([obj isKindOfClass:%c(IGProfileChainingModel)]) {
                SPKLog(@"General", @"[Sparkle] Hiding suggested users: profile header");

                shouldHide = YES;
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return [filteredObjs copy];
}
%end

// Notification history: readable text from an activity row view model.
// Known keys only, one level into a nested text view model, longest string
// wins (the sentence, not the username). Anything unreadable returns nil and
// the row is simply not logged — no guessing at private layouts beyond this.
static NSString *SPKActivityRowText(id obj) {
    static NSArray<NSString *> *keys;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keys = @[ @"text", @"title", @"subtitle", @"message", @"body",
                  @"attributedText", @"attributedTitle", @"descriptionText" ];
    });
    NSString *best = nil;
    NSMutableArray *candidates = [NSMutableArray arrayWithObject:obj];
    for (NSString *key in @[ @"textViewModel", @"viewModel", @"model", @"item" ]) {
        @try {
            id nested = [obj valueForKey:key];
            if (nested != nil && nested != obj)
                [candidates addObject:nested];
        } @catch (__unused NSException *exception) {
        }
    }
    for (id candidate in candidates) {
        for (NSString *key in keys) {
            @try {
                id value = [candidate valueForKey:key];
                NSString *string = nil;
                if ([value isKindOfClass:[NSString class]])
                    string = value;
                else if ([value isKindOfClass:[NSAttributedString class]])
                    string = [(NSAttributedString *)value string];
                string = [string stringByTrimmingCharactersInSet:
                                       NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (string.length > best.length)
                    best = string;
            } @catch (__unused NSException *exception) {
            }
        }
    }
    // A real activity sentence mentions an actor and an action; a bare
    // username or section label is not history.
    return best.length >= 12 && [best containsString:@" "] ? best : nil;
}

// Notifications/activity feed
%hook IGActivityFeedViewController
- (id)objectsForListAdapter:(id)arg1 {
    NSArray *originalObjs = %orig();
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (id obj in originalObjs) {
        BOOL shouldHide = NO;

        // Section header
        if ([obj isKindOfClass:%c(IGLabelItemViewModel)]) {
            // Suggested for you
            if ([[obj valueForKey:@"tag"] intValue] == 2) { // 2 == Suggested Users
                if (SPKHideActivitySuggestedUsers()) {
                    SPKLog(@"General", @"[Sparkle] Hiding suggested users (header: activity feed)");

                    shouldHide = YES;
                }
            }
        }

        // Suggested user
        else if ([obj isKindOfClass:%c(IGDiscoverPeopleItemConfiguration)]) {
            if (SPKHideActivitySuggestedUsers()) {
                SPKLog(@"General", @"[Sparkle] Hiding suggested users: (user: activity feed)");

                shouldHide = YES;
            }
        }

        // "See all" button
        else if ([obj isKindOfClass:%c(IGSeeAllItemConfiguration)]) {
            if (SPKHideActivitySuggestedUsers()) {
                SPKLog(@"General", @"[Sparkle] Hiding suggested users: (see all: activity feed)");

                shouldHide = YES;
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    if ([UrstaNotificationHistoryStore isEnabled]) {
        NSMutableArray<NSString *> *texts = [NSMutableArray array];
        for (id obj in filteredObjs) {
            if ([obj isKindOfClass:%c(IGLabelItemViewModel)]
                || [obj isKindOfClass:%c(IGDiscoverPeopleItemConfiguration)]
                || [obj isKindOfClass:%c(IGSeeAllItemConfiguration)])
                continue;
            NSString *text = SPKActivityRowText(obj);
            if (text.length > 0)
                [texts addObject:text];
        }
        if (texts.count > 0)
            [UrstaNotificationHistoryStore recordActivityTexts:texts];
    }

    return [filteredObjs copy];
}
%end

// Profile "following" and "followers" tabs
%hook IGFollowListViewController
- (id)objectsForListAdapter:(id)arg1 {
    NSArray *originalObjs = %orig(arg1);
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (IGStoryTrayViewModel *obj in originalObjs) {
        BOOL shouldHide = NO;

        if (SPKHideFollowListSuggestedUsers()) {

            // Suggested user
            if ([obj isKindOfClass:%c(IGDiscoverPeopleItemConfiguration)]) {
                SPKLog(@"General", @"[Sparkle] Hiding suggested users: follow list suggested user");

                shouldHide = YES;
            }

            // Section header
            else if ([obj isKindOfClass:%c(IGLabelItemViewModel)]) {

                // "Suggested for you" search results header
                if ([[obj valueForKey:@"labelTitle"] isEqualToString:@"Suggested for you"]) {
                    shouldHide = YES;
                }

            }

            // See all suggested users
            else if ([obj isKindOfClass:%c(IGSeeAllItemConfiguration)] && ((IGSeeAllItemConfiguration *)obj).destination == 4) {
                SPKLog(@"General", @"[Sparkle] Hiding suggested users: follow list suggested user");

                shouldHide = YES;
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return [filteredObjs copy];
}
%end

%hook IGSegmentedTabControl
- (void)setSegments:(id)segments {
    NSArray *originalObjs = segments;
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (IGStoryTrayViewModel *obj in originalObjs) {
        BOOL shouldHide = NO;

        if (SPKHideFollowListSuggestedUsers()) {
            if ([obj isKindOfClass:%c(IGFindUsersViewController)]) {
                SPKLog(@"General", @"[Sparkle] Hiding suggested users: find users segmented tab");

                shouldHide = YES;
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return %orig([filteredObjs copy]);
}
%end

// Suggested subscriptions
%hook IGFanClubSuggestedUsersDataSource
- (id)initWithUserSession:(id)arg1 delegate:(id)arg2 {
    if (SPKHideSubscriptionSuggestedUsers()) {
        return nil;
    }

    return %orig(arg1, arg2);
}
%end

// Follow request/discover section (accessed through notifications page)
// Demangled name: IGFriendingCenter.IGFriendingCenterViewController
%hook _TtC17IGFriendingCenter31IGFriendingCenterViewController
- (id)objectsForListAdapter:(id)arg1 {
    NSArray *originalObjs = %orig(arg1);
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (IGStoryTrayViewModel *obj in originalObjs) {
        BOOL shouldHide = NO;

        if (SPKHideActivitySuggestedUsers()) {

            // Suggested user
            if ([obj isKindOfClass:%c(IGDiscoverPeopleItemConfiguration)]) {
                SPKLog(@"General", @"[Sparkle] Hiding suggested users: follow list suggested user");

                shouldHide = YES;
            }

            // Section header
            else if ([obj isKindOfClass:%c(IGLabelItemViewModel)]) {

                // "Suggested for you" search results header
                if ([[obj valueForKey:@"labelTitle"] isEqualToString:@"Suggested for you"]) {
                    shouldHide = YES;
                }
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return [filteredObjs copy];
}
%end

%hook IGProfileActionBarViewModel
- (id)initWithIdentifier:(id)arg1
                       rows:(id)arg2
        allActionsToDisplay:(id)arg3
            overflowActions:(id)arg4
       actionToBadgeInfoMap:(id)arg5
         allBusinessActions:(id)arg6
    overflowBusinessActions:(id)arg7
        contactSheetActions:(id)arg8
                       user:(id)arg9
      sponsoredInfoProvider:(id)arg10
     profileBackgroundColor:(id)arg11 {
    NSArray *rows = arg2;
    NSOrderedSet *allActions = [arg3 copy];
    NSOrderedSet *overflowActions = [arg4 copy];

    if (SPKHideProfileSuggestedUsers()) {
        NSPredicate *predicate = [NSPredicate predicateWithFormat:@"NOT (SELF IN %@)", @[ @(3) ]];

        // Actions sets
        allActions = [allActions filteredOrderedSetUsingPredicate:predicate];
        overflowActions = [overflowActions filteredOrderedSetUsingPredicate:predicate];

        // Rows of actions sets
        NSMutableArray *filteredRows = [NSMutableArray new];
        for (NSOrderedSet *set in rows) {
            [filteredRows addObject:[set filteredOrderedSetUsingPredicate:predicate]];
        }
        rows = [filteredRows copy];
    }

    return %orig(arg1, rows, allActions, overflowActions, arg5, arg6, arg7, arg8, arg9, arg10, arg11);
}
%end

%end

void SPKInstallNoSuggestedUsersHooksIfEnabled(void) {
    if (!SPKHideFeedSuggestedUsers() &&
        !SPKHideProfileSuggestedUsers() &&
        !SPKHideActivitySuggestedUsers() &&
        !SPKHideFollowListSuggestedUsers() &&
        !SPKHideSubscriptionSuggestedUsers() &&
        ![UrstaNotificationHistoryStore isEnabled]) {
        return;
    }

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKNoSuggestedUsersHooks,
                       IGSuggestionsUnitViewModel = SPKResolveIGClass(@"IGSuggestionsUnit.IGSuggestionsUnitViewModel", @"IGSuggestionsUnitViewModel"),
                       IGProfileHeaderView = SPKResolveIGClass(@"IGProfileHeader.IGProfileHeaderView", @"IGProfileHeaderView"));
    });
}
