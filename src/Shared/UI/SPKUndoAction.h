#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Preference keys for the confirm-actions undo timer. When enabled, a
/// like / follow / unfollow / repost tap is not sent immediately (and does
/// not raise the confirmation dialog either): it is held for a few seconds
/// behind an "Undo" banner and only performed when the timer runs out.
FOUNDATION_EXPORT NSString *const kSPKUndoActionEnabledKey;
FOUNDATION_EXPORT NSString *const kSPKUndoActionDelaySecondsKey;

/// YES when the undo timer is switched on.
BOOL SPKUndoActionIsEnabled(void);

/// YES while a held action is finally being performed. Every gate that can
/// hold an action must let the call through untouched while this is set, or
/// the performed action would be held again by the next hooked layer it
/// travels through (tap handler -> controller -> network call).
BOOL SPKUndoActionIsPerforming(void);

/// Holds `perform` behind the undo banner when the timer is enabled.
/// Returns YES when the action was taken over (held, or performed at once
/// because no window could host the banner); the caller must not run the
/// action itself in that case. Returns NO when the timer is off or a held
/// action is being performed, meaning the caller proceeds as usual
/// (confirmation dialog if that pref is on, otherwise the action itself).
/// `onUndo` runs if the user taps Undo, for callers that must restore UI
/// state they already changed (sheet selection, pending feedback, ...).
BOOL SPKUndoActionGate(NSString *pendingTitle,
                       void (^perform)(void),
                       void (^_Nullable onUndo)(void));

NS_ASSUME_NONNULL_END
