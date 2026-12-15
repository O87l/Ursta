#import "../../InstagramHeaders.h"
#import "../../Utils.h"

// Channels dms tab (header)
%group SPKNoSuggestedChatsHooks

%hook IGDirectInboxHeaderSectionController
- (id)viewModel {
    // Single %orig call (it used to run twice) and a type-checked title.
    id model = %orig;
    @try {
        id title = [model respondsToSelector:@selector(title)] ? [model title] : nil;
        if ([title isKindOfClass:[NSString class]] &&
            [(NSString *)title isEqualToString:@"Suggested"] &&
            [SPKUtils getBoolPref:@"msgs_hide_suggested_chats"]) {
            SPKLog(@"General", @"[Sparkle] Hiding suggested chats (header: channels tab)");
            return nil;
        }
    } @catch (__unused NSException *exception) {
    }
    return model;
}
%end

%end

void SPKInstallNoSuggestedChatsHooksIfEnabled(void) {
    if (![SPKUtils getBoolPref:@"msgs_hide_suggested_chats"])
        return;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKNoSuggestedChatsHooks,
                       IGDirectInboxHeaderSectionController = SPKResolveIGClass(@"IGDirectInboxViewControllerSwift.IGDirectInboxHeaderSectionController", @"IGDirectInboxHeaderSectionController"));
    });
}
