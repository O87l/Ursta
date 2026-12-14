#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Ghost Mode: one master switch driving the seven existing ghost subkeys,
/// plus an optional daily schedule and per-feature exceptions.
///
/// Turning Ghost Mode on snapshots the subkeys' prior values (in prefs, same
/// per-account scoping as the subkeys) so turning it off restores the user's
/// choices instead of clobbering them all to NO. This module is the single
/// implementation behind both Ghost Mode rows (Messages and Security &
/// Privacy), the schedule evaluator, and the exception switches.

/// Master switch (effective state, manual or schedule-driven).
FOUNDATION_EXPORT NSString *const SPKGhostModeEnabledKey;
/// Schedule: auto-toggle Ghost Mode inside a daily window on selected days.
FOUNDATION_EXPORT NSString *const SPKGhostModeScheduleEnabledKey;
/// Exception switches. ON means the feature is opted OUT of Ghost Mode: it
/// keeps behaving normally while the rest of Ghost Mode is on.
FOUNDATION_EXPORT NSString *const SPKGhostModeExceptTypingKey;
FOUNDATION_EXPORT NSString *const SPKGhostModeExceptSeenKey;
FOUNDATION_EXPORT NSString *const SPKGhostModeExceptStoryKey;
FOUNDATION_EXPORT NSString *const SPKGhostModeExceptActivityKey;

/// Call after the master switch row has persisted its new value. Snapshots +
/// forces the subkeys (minus exceptions) when turning on, restores the
/// snapshot when turning off. A manual toggle takes ownership from the
/// schedule: turning it on by hand means the schedule end won't turn it off,
/// and turning it off inside a schedule window suppresses the schedule until
/// that window ends.
FOUNDATION_EXPORT void SPKGhostModeApplyManualToggle(void);

/// Re-apply the exception set to the subkeys. No-op while Ghost Mode is off
/// (the exceptions take effect on the next turn-on).
FOUNDATION_EXPORT void SPKGhostModeReapplyExceptions(void);

/// Evaluate the schedule against now: turn Ghost Mode on when entering the
/// window, off when leaving it (only if the schedule turned it on), and
/// (re)arm the boundary timer. Safe to call any time; idempotent.
FOUNDATION_EXPORT void SPKGhostModeEvaluateSchedule(void);

/// Start launch/foreground/account-change evaluation + the boundary timer.
/// Call once at launch; later calls just re-evaluate.
FOUNDATION_EXPORT void SPKGhostModeStartMonitoring(void);

/// Schedule window edges as minutes after midnight (0–1439). Defaults
/// 22:00 → 07:00. An end earlier than the start is an overnight window
/// (the selected day is the day the window starts); start == end is the
/// whole selected day. Setters persist and re-evaluate immediately.
FOUNDATION_EXPORT NSInteger SPKGhostModeScheduleStartMinutes(void);
FOUNDATION_EXPORT NSInteger SPKGhostModeScheduleEndMinutes(void);
FOUNDATION_EXPORT void SPKGhostModeSetScheduleStartMinutes(NSInteger minutes);
FOUNDATION_EXPORT void SPKGhostModeSetScheduleEndMinutes(NSInteger minutes);

/// Selected days as a bitmask, bit (weekday - 1) with NSCalendar weekday
/// numbering (1 = Sunday … 7 = Saturday). Default: every day.
FOUNDATION_EXPORT NSInteger SPKGhostModeScheduleDaysMask(void);
FOUNDATION_EXPORT void SPKGhostModeSetScheduleDaysMask(NSInteger mask);

NS_ASSUME_NONNULL_END
