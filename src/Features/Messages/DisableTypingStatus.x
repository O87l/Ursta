#import "../../Shared/Messages/SPKDirectSeenContext.h"
#import "../../Utils.h"
#import "UrstaPerChatSettings.h"

// Thread identity for an outgoing typing update. `key` is Instagram's thread
// key object and `metadata` its thread metadata; either may carry the id
// directly, and the active-thread context is the last resort (typing is sent
// from the open chat). Returns nil when nothing resolves, in which case the
// global switch decides — the pre-per-chat behaviour.
static NSString *SPKTypingThreadId(id key, id metadata) {
    for (id candidate in @[ key ?: [NSNull null], metadata ?: [NSNull null] ]) {
        if (candidate == [NSNull null])
            continue;
        if ([candidate isKindOfClass:[NSString class]] && [(NSString *)candidate length] > 0)
            return candidate;
        for (NSString *selectorName in @[ @"threadId", @"threadID", @"thread_id", @"identifier", @"id" ]) {
            SEL selector = NSSelectorFromString(selectorName);
            if (![candidate respondsToSelector:selector])
                continue;
            @try {
                id value = [candidate valueForKey:selectorName];
                if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0)
                    return value;
                if ([value respondsToSelector:@selector(stringValue)]) {
                    NSString *string = [value stringValue];
                    if (string.length > 0)
                        return string;
                }
            } @catch (__unused NSException *exception) {
            }
        }
        // Last resort per candidate: the shared resolver (which itself falls
        // back to the active thread, where typing normally originates).
        SPKDirectThreadContext *context = SPKDirectThreadContextFromSource(candidate);
        if (context.threadId.length > 0)
            return context.threadId;
    }
    return SPKDirectActiveThreadContext().threadId;
}

%group SPKDisableTypingStatusHooks

%hook IGDirectTypingStatusService
- (void)updateOutgoingStatusIsActive:(_Bool)active threadKey:(id)key threadMetadata:(id)metadata typingStatusType:(long long)type {
    // Per-chat override first, global `msgs_disable_typing` otherwise; the
    // store owns that precedence.
    if ([UrstaPerChatSettingsStore typingHiddenForThreadId:SPKTypingThreadId(key, metadata)])
        return;

    return %orig(active, key, metadata, type);
}
%end

%end

void SPKInstallDisableTypingStatusHooksIfEnabled(void) {
    // Installed unconditionally and gated per call (like the presence hooks):
    // a per-chat override added after launch must take effect without a
    // restart, and with no override and the global switch off this is one
    // preference read per typing update.
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKDisableTypingStatusHooks);
    });
}
