#import "SPKGhostMode.h"

#import <UIKit/UIKit.h>

#import "../../App/SPKStartupHooks.h"
#import "../../Utils.h"
#import "../Account/SPKAccountManager.h"

NSString *const SPKGhostModeEnabledKey = @"ursta_ghost_mode";
NSString *const SPKGhostModeScheduleEnabledKey = @"ursta_ghost_schedule_enabled";
NSString *const SPKGhostModeExceptTypingKey = @"ursta_ghost_except_typing";
NSString *const SPKGhostModeExceptSeenKey = @"ursta_ghost_except_seen";
NSString *const SPKGhostModeExceptStoryKey = @"ursta_ghost_except_story";
NSString *const SPKGhostModeExceptActivityKey = @"ursta_ghost_except_activity";

// Snapshot of the subkeys' values from before Ghost Mode turned on.
static NSString *const kSPKGhostSnapshotKey = @"ursta_ghost_mode_prior_values";
// YES while the schedule (not the user) is the reason Ghost Mode is on; the
// schedule only ever turns off a Ghost Mode it turned on itself.
static NSString *const kSPKGhostScheduleActiveKey = @"ursta_ghost_schedule_active";
// Epoch seconds until which a manual turn-off inside a schedule window
// suppresses the schedule re-turning Ghost Mode on. 0 = no override.
static NSString *const kSPKGhostScheduleOverrideUntilKey = @"ursta_ghost_schedule_override_until";
static NSString *const kSPKGhostScheduleStartKey = @"ursta_ghost_schedule_start_minutes";
static NSString *const kSPKGhostScheduleEndKey = @"ursta_ghost_schedule_end_minutes";
static NSString *const kSPKGhostScheduleDaysKey = @"ursta_ghost_schedule_days_mask";

static const NSInteger kSPKGhostDefaultStartMinutes = 22 * 60;
static const NSInteger kSPKGhostDefaultEndMinutes = 7 * 60;
static const NSInteger kSPKGhostAllDaysMask = 0x7F;

#pragma mark - Subkeys & exceptions

// The seven ghost subkeys grouped by the feature an exception opts out.
// "Activity" covers the screenshot-detection trio: there is no dedicated
// hide-activity-status subkey in the ghost set, so those three are the
// remaining activity signals Ghost Mode suppresses.
static NSDictionary<NSString *, NSArray<NSString *> *> *SPKGhostSubkeysByException(void) {
    static NSDictionary *groups;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        groups = @{
            SPKGhostModeExceptTypingKey : @[ @"msgs_disable_typing" ],
            SPKGhostModeExceptSeenKey : @[ @"msgs_manual_seen", @"msgs_manual_visual_seen" ],
            SPKGhostModeExceptStoryKey : @[ @"stories_manual_seen" ],
            SPKGhostModeExceptActivityKey : @[ @"msgs_disable_screenshot_detection",
                                               @"msgs_hide_vanish_screenshot",
                                               @"instants_allow_screenshot" ],
        };
    });
    return groups;
}

static NSArray<NSString *> *SPKGhostAllSubkeys(void) {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSArray<NSString *> *group in SPKGhostSubkeysByException().allValues)
        [keys addObjectsFromArray:group];
    return keys;
}

static BOOL SPKGhostPrefBool(NSString *key) {
    // Raw reads, not getBoolPref:, so state transitions see the stored
    // values even while the master kill-switch overlay would report
    // registered defaults.
    id value = SPKPreferenceObjectForKey(key);
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

static NSDictionary *SPKGhostSnapshot(void) {
    id snapshot = SPKPreferenceObjectForKey(kSPKGhostSnapshotKey);
    return [snapshot isKindOfClass:[NSDictionary class]] ? snapshot : nil;
}

// Force every non-excepted subkey on; excepted ones go back to their
// snapshotted prior value (NO when there is no snapshot, e.g. Ghost Mode
// was turned on by a build without exceptions).
static void SPKGhostForceSubkeys(void) {
    NSDictionary *prior = SPKGhostSnapshot();
    [SPKGhostSubkeysByException() enumerateKeysAndObjectsUsingBlock:^(NSString *exceptionKey, NSArray<NSString *> *subkeys, __unused BOOL *stop) {
        BOOL excepted = SPKGhostPrefBool(exceptionKey);
        for (NSString *key in subkeys) {
            if (excepted) {
                id value = prior[key];
                SPKPreferenceSetObject([value respondsToSelector:@selector(boolValue)] ? @([value boolValue]) : @NO, key);
            } else {
                SPKPreferenceSetObject(@YES, key);
            }
        }
    }];
}

// Snapshot the current subkey values, then force them. Only ever called on
// an off → on transition, so the snapshot never captures forced values.
static void SPKGhostTurnOn(void) {
    // A live snapshot means Ghost Mode is already on (or was left on): keep
    // the original priors instead of snapshotting the forced values.
    if (SPKGhostSnapshot().count == 0) {
        NSMutableDictionary *prior = [NSMutableDictionary dictionary];
        for (NSString *key in SPKGhostAllSubkeys())
            prior[key] = @(SPKGhostPrefBool(key));
        SPKPreferenceSetObject(prior, kSPKGhostSnapshotKey);
    }
    SPKGhostForceSubkeys();
}

// Restore the snapshot (subkeys with no snapshot fall back to off, matching
// a Ghost Mode turned on by an older build) and clear it.
static void SPKGhostTurnOff(void) {
    NSDictionary *prior = SPKGhostSnapshot();
    for (NSString *key in SPKGhostAllSubkeys()) {
        id value = prior[key];
        SPKPreferenceSetObject([value respondsToSelector:@selector(boolValue)] ? @([value boolValue]) : @NO, key);
    }
    SPKPreferenceSetObject(@{}, kSPKGhostSnapshotKey);
}

static void SPKGhostInstallHooks(void) {
    // switchChanged installs feature hooks before row.action runs, i.e.
    // before the subkeys above are written; install again now that they
    // hold their new values. Installers are idempotent.
    SPKInstallEnabledFeatureHooks();
}

#pragma mark - Schedule window

static NSInteger SPKGhostClampMinutes(id value, NSInteger fallback) {
    if (![value respondsToSelector:@selector(integerValue)])
        return fallback;
    NSInteger minutes = [value integerValue];
    return MIN(MAX(minutes, 0), 1439);
}

NSInteger SPKGhostModeScheduleStartMinutes(void) {
    return SPKGhostClampMinutes(SPKPreferenceObjectForKey(kSPKGhostScheduleStartKey), kSPKGhostDefaultStartMinutes);
}

NSInteger SPKGhostModeScheduleEndMinutes(void) {
    return SPKGhostClampMinutes(SPKPreferenceObjectForKey(kSPKGhostScheduleEndKey), kSPKGhostDefaultEndMinutes);
}

NSInteger SPKGhostModeScheduleDaysMask(void) {
    id value = SPKPreferenceObjectForKey(kSPKGhostScheduleDaysKey);
    if (![value respondsToSelector:@selector(integerValue)])
        return kSPKGhostAllDaysMask;
    return [value integerValue] & kSPKGhostAllDaysMask;
}

static BOOL SPKGhostDaySelected(NSInteger weekday) {
    return (SPKGhostModeScheduleDaysMask() & (1 << (weekday - 1))) != 0;
}

// Whether `date` falls inside the schedule window. Overnight windows
// (end < start) belong to the day they start: the small hours check
// yesterday's selection. start == end is the whole selected day.
static BOOL SPKGhostDateInWindow(NSDate *date) {
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDateComponents *parts = [calendar components:(NSCalendarUnitWeekday | NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:date];
    NSInteger start = SPKGhostModeScheduleStartMinutes();
    NSInteger end = SPKGhostModeScheduleEndMinutes();
    NSInteger now = parts.hour * 60 + parts.minute;
    if (start == end)
        return SPKGhostDaySelected(parts.weekday);
    if (start < end)
        return SPKGhostDaySelected(parts.weekday) && now >= start && now < end;
    if (now >= start)
        return SPKGhostDaySelected(parts.weekday);
    if (now < end) {
        NSInteger yesterday = parts.weekday == 1 ? 7 : parts.weekday - 1;
        return SPKGhostDaySelected(yesterday);
    }
    return NO;
}

// The instant the window containing `date` ends (for the manual-override
// suppression). Only meaningful when SPKGhostDateInWindow(date) is YES.
static NSDate *SPKGhostWindowEndDate(NSDate *date) {
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSInteger start = SPKGhostModeScheduleStartMinutes();
    NSInteger end = SPKGhostModeScheduleEndMinutes();
    NSDate *midnight = [calendar startOfDayForDate:date];
    if (start == end)
        return [calendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:midnight options:0];
    NSDate *endToday = [midnight dateByAddingTimeInterval:end * 60];
    if (start > end) {
        NSDateComponents *parts = [calendar components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:date];
        if (parts.hour * 60 + parts.minute >= start)
            return [calendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:endToday options:0];
    }
    return endToday;
}

// Seconds until the next window edge (start or end) after `date`, scanning
// a few days out so day selection is covered. Capped at an hour so clock /
// time-zone changes and account switches are picked up even if no edge is
// near; floored so a boundary just crossed doesn't spin.
static NSTimeInterval SPKGhostSecondsToNextEdge(NSDate *date) {
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDate *midnight = [calendar startOfDayForDate:date];
    NSTimeInterval best = 3600;
    for (NSInteger dayOffset = 0; dayOffset <= 8; dayOffset++) {
        NSDate *day = [calendar dateByAddingUnit:NSCalendarUnitDay value:dayOffset toDate:midnight options:0];
        for (NSNumber *edge in @[ @(SPKGhostModeScheduleStartMinutes()), @(SPKGhostModeScheduleEndMinutes()) ]) {
            NSDate *edgeDate = [day dateByAddingTimeInterval:edge.integerValue * 60];
            NSTimeInterval delta = [edgeDate timeIntervalSinceDate:date];
            if (delta > 0 && delta < best)
                best = delta;
        }
    }
    // Fire just past the edge so the minute-granular window check sees the
    // new side of it.
    return MAX(best + 1, 5);
}

#pragma mark - Evaluation

static NSTimer *sSPKGhostTimer;

static void SPKGhostArmTimer(void) {
    [sSPKGhostTimer invalidate];
    sSPKGhostTimer = nil;
    if (!SPKGhostPrefBool(SPKGhostModeScheduleEnabledKey))
        return;
    NSTimeInterval interval = SPKGhostSecondsToNextEdge([NSDate date]);
    sSPKGhostTimer = [NSTimer scheduledTimerWithTimeInterval:interval
                                                      repeats:NO
                                                        block:^(__unused NSTimer *timer) {
                                                            SPKGhostModeEvaluateSchedule();
                                                        }];
}

void SPKGhostModeEvaluateSchedule(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SPKGhostModeEvaluateSchedule();
        });
        return;
    }
    NSDate *now = [NSDate date];
    BOOL ghostOn = SPKGhostPrefBool(SPKGhostModeEnabledKey);
    BOOL scheduleOwned = SPKGhostPrefBool(kSPKGhostScheduleActiveKey);

    if (!SPKGhostPrefBool(SPKGhostModeScheduleEnabledKey)) {
        // Disabling the schedule ends a schedule-owned Ghost Mode; a manual
        // one is left alone.
        if (scheduleOwned && ghostOn) {
            SPKGhostTurnOff();
            SPKPreferenceSetObject(@NO, SPKGhostModeEnabledKey);
            SPKGhostInstallHooks();
            SPKLog(@"GhostMode", @"Schedule disabled; Ghost Mode off");
        }
        if (scheduleOwned)
            SPKPreferenceSetObject(@NO, kSPKGhostScheduleActiveKey);
        SPKPreferenceSetObject(@0, kSPKGhostScheduleOverrideUntilKey);
        SPKGhostArmTimer();
        return;
    }

    if (SPKGhostDateInWindow(now)) {
        id overrideValue = SPKPreferenceObjectForKey(kSPKGhostScheduleOverrideUntilKey);
        NSTimeInterval overrideUntil = [overrideValue respondsToSelector:@selector(doubleValue)]
                                           ? [overrideValue doubleValue] : 0;
        if (!ghostOn && now.timeIntervalSince1970 >= overrideUntil) {
            SPKGhostTurnOn();
            SPKPreferenceSetObject(@YES, SPKGhostModeEnabledKey);
            SPKPreferenceSetObject(@YES, kSPKGhostScheduleActiveKey);
            SPKGhostInstallHooks();
            SPKLog(@"GhostMode", @"Schedule window started; Ghost Mode on");
        }
        // Already on (manual or schedule-owned): nothing to do. A manual
        // Ghost Mode inside the window stays manual, so the window end
        // won't turn it off.
    } else {
        if (scheduleOwned && ghostOn) {
            SPKGhostTurnOff();
            SPKPreferenceSetObject(@NO, SPKGhostModeEnabledKey);
            SPKGhostInstallHooks();
            SPKLog(@"GhostMode", @"Schedule window ended; Ghost Mode off");
        }
        if (scheduleOwned)
            SPKPreferenceSetObject(@NO, kSPKGhostScheduleActiveKey);
        SPKPreferenceSetObject(@0, kSPKGhostScheduleOverrideUntilKey);
    }
    SPKGhostArmTimer();
}

void SPKGhostModeStartMonitoring(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        // Foreground: the timer only runs while the app is active, so a
        // window edge crossed in the background is applied on return.
        [center addObserverForName:UIApplicationDidBecomeActiveNotification
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) {
                            SPKGhostModeEvaluateSchedule();
                        }];
        // Per-account prefs: the schedule (and Ghost Mode state) resolve
        // against the new account after a switch.
        [center addObserverForName:SPKAccountDidChangeNotification
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(__unused NSNotification *note) {
                            SPKGhostModeEvaluateSchedule();
                        }];
    });
    SPKGhostModeEvaluateSchedule();
}

#pragma mark - Manual toggle & exceptions

void SPKGhostModeApplyManualToggle(void) {
    NSDate *now = [NSDate date];
    if (SPKGhostPrefBool(SPKGhostModeEnabledKey)) {
        SPKGhostTurnOn();
        // Manual ownership: the schedule end must not turn this off.
        SPKPreferenceSetObject(@NO, kSPKGhostScheduleActiveKey);
        SPKPreferenceSetObject(@0, kSPKGhostScheduleOverrideUntilKey);
    } else {
        SPKGhostTurnOff();
        SPKPreferenceSetObject(@NO, kSPKGhostScheduleActiveKey);
        // Turning it off by hand inside a schedule window wins until that
        // window ends; the next window turns it on again as scheduled.
        if (SPKGhostPrefBool(SPKGhostModeScheduleEnabledKey) && SPKGhostDateInWindow(now)) {
            SPKPreferenceSetObject(@(SPKGhostWindowEndDate(now).timeIntervalSince1970),
                                   kSPKGhostScheduleOverrideUntilKey);
        } else {
            SPKPreferenceSetObject(@0, kSPKGhostScheduleOverrideUntilKey);
        }
    }
    SPKGhostInstallHooks();
    SPKGhostArmTimer();
}

void SPKGhostModeReapplyExceptions(void) {
    if (!SPKGhostPrefBool(SPKGhostModeEnabledKey))
        return;
    SPKGhostForceSubkeys();
    SPKGhostInstallHooks();
}

#pragma mark - Schedule setters

void SPKGhostModeSetScheduleStartMinutes(NSInteger minutes) {
    SPKPreferenceSetObject(@(MIN(MAX(minutes, 0), 1439)), kSPKGhostScheduleStartKey);
    SPKGhostModeEvaluateSchedule();
}

void SPKGhostModeSetScheduleEndMinutes(NSInteger minutes) {
    SPKPreferenceSetObject(@(MIN(MAX(minutes, 0), 1439)), kSPKGhostScheduleEndKey);
    SPKGhostModeEvaluateSchedule();
}

void SPKGhostModeSetScheduleDaysMask(NSInteger mask) {
    SPKPreferenceSetObject(@(mask & kSPKGhostAllDaysMask), kSPKGhostScheduleDaysKey);
    SPKGhostModeEvaluateSchedule();
}
