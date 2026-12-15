#import "../../Utils.h"
#import "SPKStrings.h"

static inline BOOL SPKBlockDisappearingSwipeUpEnabled(void) {
    return [SPKUtils getBoolPref:@"msgs_disable_vanish_swipe_up"];
}

static inline BOOL SPKHideVanishScreenshotEnabled(void) {
    return [SPKUtils getBoolPref:@"msgs_hide_vanish_screenshot"];
}

%group SPKShhConfirmHooks

%hook IGDirectBottomSwipeableScrollManager
- (id)initWithKeyboardVisibleSwipeThreshold:(double)arg1
               keyboardHiddenSwipeThreshold:(double)arg2
                           keyboardObserver:(id)arg3
                       enableHapticFeedback:(BOOL)arg4
                                launcherSet:(id)arg5 {
    // Never nil from init: the thread VC stores this manager on DM open;
    // a nil init traps there. The swipe is blocked in the threshold
    // handler below instead.
    return %orig;
}

- (id)initWithKeyboardVisibleSwipeThreshold:(double)arg1
               keyboardHiddenSwipeThreshold:(double)arg2
                           keyboardObserver:(id)arg3
                       enableHapticFeedback:(BOOL)arg4 {
    return %orig;
}
%end

%hook IGDirectThreadViewBottomSwipeFeatureController
- (void)swipeableScrollManagerDidEndDraggingAboveSwipeThreshold:(id)arg1 {
    if (SPKBlockDisappearingSwipeUpEnabled()) {
        SPKLog(@"General", @"[Sparkle] Blocking disappearing swipe-up threshold action");
        return;
    }

    if ([SPKUtils getBoolPref:@"msgs_confirm_vanish_mode"]) {
        SPKLog(@"General", @"[Sparkle] Confirm shh mode triggered");

        [SPKUtils
            showConfirmation:^(void) {
                %orig;
            }
                       title:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VANISH_MODE_TITLE")
                     message:SPKL(@"MESSAGES_VANISH_MODE_CONFIRM_CHANGE_DISAPPEARING_MESSAGES_CHAT_CONFIRMATION_MESSAGE")];
    } else {
        return %orig;
    }
}
%end

%hook IGDirectThreadViewController
- (void)swipeableScrollManagerDidEndDraggingAboveSwipeThreshold:(id)arg1 {
    if (SPKBlockDisappearingSwipeUpEnabled()) {
        SPKLog(@"General", @"[Sparkle] Blocking disappearing swipe-up threshold action");
        return;
    }

    if ([SPKUtils getBoolPref:@"msgs_confirm_vanish_mode"]) {
        SPKLog(@"General", @"[Sparkle] Confirm shh mode triggered");

        [SPKUtils
            showConfirmation:^(void) {
                %orig;
            }
                       title:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VANISH_MODE_TITLE")
                     message:SPKL(@"MESSAGES_VANISH_MODE_CONFIRM_CHANGE_DISAPPEARING_MESSAGES_CHAT_CONFIRMATION_MESSAGE")];
    } else {
        return %orig;
    }
}

- (id)bottomSwipeHandler {
    // Never nil: callers may store/force-unwrap the handler while setting
    // up the thread. Blocking happens in the threshold handler.
    return %orig;
}

- (void)shhModeTransitionButtonDidTap:(id)arg1 {
    if ([SPKUtils getBoolPref:@"msgs_confirm_vanish_mode"]) {
        SPKLog(@"General", @"[Sparkle] Confirm shh mode triggered");

        [SPKUtils
            showConfirmation:^(void) {
                %orig;
            }
                       title:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VANISH_MODE_TITLE")
                     message:SPKL(@"MESSAGES_VANISH_MODE_CONFIRM_CHANGE_DISAPPEARING_MESSAGES_CHAT_CONFIRMATION_MESSAGE")];
    } else {
        return %orig;
    }
}

- (void)messageListViewControllerDidToggleShhMode:(id)arg1 {
    if ([SPKUtils getBoolPref:@"msgs_confirm_vanish_mode"]) {
        SPKLog(@"General", @"[Sparkle] Confirm shh mode triggered");

        [SPKUtils
            showConfirmation:^(void) {
                %orig;
            }
                       title:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VANISH_MODE_TITLE")
                     message:SPKL(@"MESSAGES_VANISH_MODE_CONFIRM_CHANGE_DISAPPEARING_MESSAGES_CHAT_CONFIRMATION_MESSAGE")];
    } else {
        return %orig;
    }
}

- (void)messageListViewControllerDidTakeScreenshot:(id)arg1 isRecording:(BOOL)arg2 productType:(NSInteger)arg3 {
    if (SPKHideVanishScreenshotEnabled()) {
        SPKLog(@"General", @"[Sparkle] Suppressing vanish screenshot callback (thread controller)");
        return;
    }

    %orig;
}
%end

%hook IGDirectThreadViewMessageListFeatureController
- (void)messageListViewControllerDidToggleShhMode:(id)arg1 {
    if ([SPKUtils getBoolPref:@"msgs_confirm_vanish_mode"]) {
        SPKLog(@"General", @"[Sparkle] Confirm shh mode triggered");

        [SPKUtils
            showConfirmation:^(void) {
                %orig;
            }
                       title:SPKL(@"MESSAGES_CONFIRMATION_CONFIRM_VANISH_MODE_TITLE")
                     message:SPKL(@"MESSAGES_VANISH_MODE_CONFIRM_CHANGE_DISAPPEARING_MESSAGES_CHAT_CONFIRMATION_MESSAGE")];
    } else {
        return %orig;
    }
}

- (void)messageListViewControllerDidTakeScreenshot:(id)arg1 isRecording:(BOOL)arg2 productType:(NSInteger)arg3 {
    if (SPKHideVanishScreenshotEnabled()) {
        SPKLog(@"General", @"[Sparkle] Suppressing vanish screenshot callback (thread controller)");
        return;
    }

    %orig;
}
%end

%hook IGDirectMessageListViewController
- (void)screenshotObserverDidSeeScreenshotTaken:(id)arg1 {
    if (SPKHideVanishScreenshotEnabled()) {
        SPKLog(@"General", @"[Sparkle] Suppressing vanish screenshot callback (screenshot taken)");
        return;
    }

    %orig;
}

- (void)screenshotObserverDidSeeActiveScreenCapture:(id)arg1 event:(NSInteger)arg2 {
    if (SPKHideVanishScreenshotEnabled()) {
        SPKLog(@"General", @"[Sparkle] Suppressing vanish screenshot callback (active capture)");
        return;
    }

    %orig;
}
%end

%end

void SPKInstallShhConfirmHooksIfNeeded(void) {
    if (![SPKUtils getBoolPref:@"msgs_disable_vanish_swipe_up"] &&
        ![SPKUtils getBoolPref:@"msgs_hide_vanish_screenshot"] &&
        ![SPKUtils getBoolPref:@"msgs_confirm_vanish_mode"]) {
        return;
    }

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKShhConfirmHooks);
    });
}
