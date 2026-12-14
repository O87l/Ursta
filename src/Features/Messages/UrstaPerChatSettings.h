#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Per-chat settings: ghost / typing / seen overrides stored per thread id,
/// layered over the global switches.
///
/// Precedence, most specific first: the explicit per-chat typing/seen value,
/// then per-chat Ghost (typing hidden + seen manual, or both forced back to
/// normal), then the global switches and the existing manual-seen
/// include/exclude lists. "Inherit" at every level means the chat behaves
/// exactly as it did before this feature existed.
///
/// Storage is one preference dictionary (`ursta_per_chat_settings`,
/// threadId -> entry) written through the namespaced SPKPreference accessors,
/// so per-account mode scopes it like the manual-seen lists. An entry also
/// keeps the thread name/roster snapshot it was created from so the list
/// screen can render without a live thread object.
///
/// Enforcement reuses the existing funnels, no new swizzles:
///  - typing: `IGDirectTypingStatusService updateOutgoingStatus...`
///    (DisableTypingStatus.x), which now resolves the thread id from the
///    thread key/metadata it already receives;
///  - seen: `SPKDirectManualSeenAppliesToSource` (SPKDirectSeenContext.m),
///    the single decision every seen surface already asks.
FOUNDATION_EXPORT NSString *const kUrstaPerChatSettingsKey;

/// Override values stored in an entry.
FOUNDATION_EXPORT NSString *const kUrstaPerChatInherit;    // @"inherit"
FOUNDATION_EXPORT NSString *const kUrstaPerChatGhostOn;    // @"on"   (ghost only)
FOUNDATION_EXPORT NSString *const kUrstaPerChatGhostOff;   // @"off"  (ghost only)
FOUNDATION_EXPORT NSString *const kUrstaPerChatTypingHide; // @"hide" (typing only)
FOUNDATION_EXPORT NSString *const kUrstaPerChatTypingShow; // @"show" (typing only)
FOUNDATION_EXPORT NSString *const kUrstaPerChatSeenManual; // @"manual" (seen only)
FOUNDATION_EXPORT NSString *const kUrstaPerChatSeenAuto;   // @"auto"   (seen only)

/// Entry keys: @"ghost" / @"typing" / @"seen" (values above), plus the
/// thread snapshot @"threadName" / @"isGroup" / @"users" / @"groupPhotoUrl".
FOUNDATION_EXPORT NSString *const kUrstaPerChatGhostField;
FOUNDATION_EXPORT NSString *const kUrstaPerChatTypingField;
FOUNDATION_EXPORT NSString *const kUrstaPerChatSeenField;

@interface UrstaPerChatSettingsStore : NSObject

/// All entries, threadId -> entry. Empty when nothing is overridden.
+ (NSDictionary<NSString *, NSDictionary *> *)allEntries;
+ (NSUInteger)entryCount;
+ (nullable NSDictionary *)entryForThreadId:(nullable NSString *)threadId;

/// Sets one field (ghost/typing/seen) for a thread, creating the entry from
/// `snapshot` (threadId/threadName/isGroup/users/groupPhotoUrl, as built by
/// SPKDirectThreadEntryFromContext) when needed. Setting the last field back
/// to inherit removes the entry entirely.
+ (void)setValue:(NSString *)value
        forField:(NSString *)field
        threadId:(NSString *)threadId
        snapshot:(nullable NSDictionary *)snapshot;

+ (void)removeEntryForThreadId:(NSString *)threadId;

/// YES when any entry forces manual seen (directly or via Ghost). The
/// seen-button hooks install on this so a per-chat-only setup works with the
/// global manual-seen switch off.
+ (BOOL)hasSeenOverride;

/// Effective typing decision for a thread: YES hides the typing indicator.
/// Falls back to the global `msgs_disable_typing` switch when the thread has
/// no override (or cannot be identified).
+ (BOOL)typingHiddenForThreadId:(nullable NSString *)threadId;

/// Effective seen decision for a thread: @YES manual, @NO automatic, nil
/// inherit (caller keeps its existing global/list logic).
+ (nullable NSNumber *)manualSeenOverrideForThreadId:(nullable NSString *)threadId;

@end

/// List screen: overridden chats, chats known from the existing thread lists
/// (manual-seen include/exclude, hidden chats), and the currently open chat
/// when there is one. Tapping a chat opens its override editor.
@interface UrstaPerChatSettingsViewController : UIViewController
@end

/// Editor for one thread entry (snapshot shape as above).
@interface UrstaPerChatDetailViewController : UIViewController
- (instancetype)initWithThreadEntry:(NSDictionary *)entry;
@end

NS_ASSUME_NONNULL_END
