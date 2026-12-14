#import "SPKStrings.h"
#import "../../Utils.h"
#import "../Profile/UrstaFollowRequests.h"

// Confirm-before-approve/decline for Instagram's pending follow requests,
// plus (when tracking is on) a local log of each action taken here. The
// username is read best-effort from the row's own labels — there is no
// evidenced model/user object on IGPendingRequestView to read instead.

static BOOL SPKFollowRequestUsernameLike(NSString *text) {
    if (text.length == 0 || text.length > 30)
        return NO;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        BOOL ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                  (c >= '0' && c <= '9') || c == '.' || c == '_';
        if (!ok)
            return NO;
    }
    return YES;
}

static void SPKFollowRequestCollectLabels(UIView *view, NSMutableArray<NSString *> *out, NSInteger depth) {
    if (!view || depth > 6)
        return;
    // Skip control subtrees: button title labels ("Confirm", "Delete") are
    // single username-shaped words and would otherwise be candidates.
    if ([view isKindOfClass:[UIControl class]])
        return;
    if ([view isKindOfClass:[UILabel class]]) {
        NSString *text = ((UILabel *)view).text;
        if (text.length > 0)
            [out addObject:text];
    }
    for (UIView *subview in view.subviews)
        SPKFollowRequestCollectLabels(subview, out, depth + 1);
}

static NSString *SPKFollowRequestUsernameFromView(UIView *view) {
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    SPKFollowRequestCollectLabels(view, labels, 0);
    // Prefer an explicit @username label, then the first username-shaped one.
    for (NSString *label in labels) {
        NSString *trimmed = [label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if ([trimmed hasPrefix:@"@"] && SPKFollowRequestUsernameLike([trimmed substringFromIndex:1]))
            return [trimmed substringFromIndex:1];
    }
    for (NSString *label in labels) {
        NSString *trimmed = [label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (SPKFollowRequestUsernameLike(trimmed))
            return trimmed;
    }
    return nil;
}

%group SPKFollowRequestConfirmHooks

%hook IGPendingRequestView
- (void)_onApproveButtonTapped {
    // Resolve the username before %orig: the row may be reused/removed once
    // Instagram processes the action.
    NSString *username = [UrstaFollowRequestsStore isTrackingEnabled]
                             ? SPKFollowRequestUsernameFromView((UIView *)self)
                             : nil;
    if ([SPKUtils getBoolPref:@"msgs_confirm_follow_request"]) {
        SPKLog(@"General", @"[Sparkle] Confirm follow request triggered");

        [SPKUtils
            showConfirmation:^(void) {
                [UrstaFollowRequestsStore recordAction:@"approved" username:username];
                %orig;
            }
                       title:SPKL(@"MESSAGES_FOLLOW_REQUEST_CONFIRM_CONFIRM_ACCEPT_REQUEST_TEXT")
                     message:SPKL(@"MESSAGES_FOLLOW_REQUEST_CONFIRM_ACCEPT_FOLLOW_REQUEST_CONFIRMATION_MESSAGE")];
    } else {
        [UrstaFollowRequestsStore recordAction:@"approved" username:username];
        return %orig;
    }
}
- (void)_onIgnoreButtonTapped {
    NSString *username = [UrstaFollowRequestsStore isTrackingEnabled]
                             ? SPKFollowRequestUsernameFromView((UIView *)self)
                             : nil;
    if ([SPKUtils getBoolPref:@"msgs_confirm_follow_request"]) {
        SPKLog(@"General", @"[Sparkle] Confirm follow request triggered");

        [SPKUtils
            showConfirmation:^(void) {
                [UrstaFollowRequestsStore recordAction:@"declined" username:username];
                %orig;
            }
                       title:SPKL(@"MESSAGES_FOLLOW_REQUEST_CONFIRM_CONFIRM_DECLINE_REQUEST_TEXT")
                     message:SPKL(@"MESSAGES_FOLLOW_REQUEST_CONFIRM_DECLINE_FOLLOW_REQUEST_CONFIRMATION_MESSAGE")];
    } else {
        [UrstaFollowRequestsStore recordAction:@"declined" username:username];
        return %orig;
    }
}
%end

%end

extern "C" void SPKInstallFollowRequestConfirmHooksIfEnabled(void) {
    if (![SPKUtils getBoolPref:@"msgs_confirm_follow_request"] &&
        ![UrstaFollowRequestsStore isTrackingEnabled])
        return;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKFollowRequestConfirmHooks);
    });
}
