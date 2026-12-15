#import "../../Utils.h"

// Never return nil from the label-button factories and never pass a nil
// flagButton into the flag controller's init: on IG 458/459 the thread VC
// collects its right-bar buttons / feature controllers into non-optional
// (Swift) storage while opening a DM, so a nil here traps on entering any
// chat — the same class as the screenshot-observer / Meta AI summary /
// vanish-manager nil inits fixed in 2.7.2. Build the real button and hide it.
static id SPKHideFlagButtonResult(id result) {
    @try {
        if ([result isKindOfClass:[UIView class]]) {
            ((UIView *)result).hidden = YES;
        } else if ([result isKindOfClass:[UIBarButtonItem class]]) {
            UIView *customView = ((UIBarButtonItem *)result).customView;
            if ([customView isKindOfClass:[UIView class]])
                customView.hidden = YES;
            ((UIBarButtonItem *)result).enabled = NO;
        }
    } @catch (__unused NSException *exception) {
    }
    return result;
}

%group SPKHideFlagButtonHooks

%hook IGDirectThreadLabelButtonComponent

- (id)makeLabelButtonWithTintColor:(id)color {
    id result = %orig;
    if ([SPKUtils getBoolPref:@"msgs_hide_flag_btn"])
        return SPKHideFlagButtonResult(result);
    return result;
}

%end

%hook IGDirectThreadViewRightBarButtonsFeatureController

- (id)labelButtonWithTintColor:(id)color {
    id result = %orig;
    if ([SPKUtils getBoolPref:@"msgs_hide_flag_btn"])
        return SPKHideFlagButtonResult(result);
    return result;
}

%end

%hook IGDirectThreadFlagController

- (id)initWithUserSession:(id)session threadId:(id)threadId threadIsFlagged:(_Bool)flagged flagButton:(id)button presentingViewController:(id)controller {
    // Pass the real button through (never nil — see above) and hide it.
    id result = %orig(session, threadId, flagged, button, controller);
    if ([SPKUtils getBoolPref:@"msgs_hide_flag_btn"])
        SPKHideFlagButtonResult(button);
    return result;
}

- (void)updateThreadIsFlagged:(_Bool)flagged {
    %orig;
    if (![SPKUtils getBoolPref:@"msgs_hide_flag_btn"])
        return;
    @try {
        // Safe ivar read: MSHookIvar on a renamed/absent ivar reinterprets
        // the isa pointer as the button and crashes messaging it.
        id barBtn = [SPKUtils getIvarForObj:self name:"_flagBarButtonItem"];
        SPKHideFlagButtonResult(barBtn);
    } @catch (__unused NSException *exception) {
    }
}

%end

%end

extern "C" void SPKInstallHideFlagButtonHooksIfEnabled(void) {
    if (![SPKUtils getBoolPref:@"msgs_hide_flag_btn"])
        return;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKHideFlagButtonHooks);
    });
}
