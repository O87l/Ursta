#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Ursta Messages inbox tools: hidden chats, inbox chat filters and an
// activity-log export built on the existing deleted-messages log.
//
// Preference keys (all Ursta-owned, `ursta_` prefixed; stored through the
// namespaced SPKPreference accessors so per-account mode scopes them like
// every other Messages list):
FOUNDATION_EXPORT NSString *const kUrstaMsgHiddenChatsEnabledKey; // BOOL
FOUNDATION_EXPORT NSString *const kUrstaMsgHiddenChatsKey;        // NSArray<NSDictionary *>
FOUNDATION_EXPORT NSString *const kUrstaMsgInboxFilterEnabledKey; // BOOL
FOUNDATION_EXPORT NSString *const kUrstaMsgInboxFilterTypeKey;    // @"all" / @"groups" / @"direct"
FOUNDATION_EXPORT NSString *const kUrstaMsgInboxFilterKeywordKey; // NSString

#ifdef __cplusplus
extern "C" {
#endif

/// Hidden-chat entries, same dictionary shape the manual-seen lists use
/// (threadId / threadName / isGroup / users / groupPhotoUrl / addedAt) so the
/// shared thread-list rendering helpers apply unchanged.
NSArray<NSDictionary *> *UrstaMsgHiddenChatList(void);
NSUInteger UrstaMsgHiddenChatCount(void);
BOOL UrstaMsgIsChatHidden(NSString *_Nullable threadId);
void UrstaMsgAddHiddenChatEntry(NSDictionary *entry);
void UrstaMsgRemoveHiddenChat(NSString *threadId);

/// Filters one inbox `objectsForListAdapter:` result: drops hidden chats and
/// chats failing the type/keyword filter. Returns the original array object
/// untouched when neither feature is active (the common case), and keeps any
/// row whose thread identity cannot be resolved (headers, notes tray, ...).
NSArray *UrstaMsgFilterInboxObjects(NSArray *_Nullable objects);

/// Settings list screen for the hidden chats (add by username, swipe to
/// unhide).
UIViewController *UrstaMsgHiddenChatsViewController(void);

/// All / Groups only / Direct only menu for the filter-type settings row.
/// Commands write through the settings screen's `menuChanged:` like every
/// other topic menu.
UIMenu *UrstaMsgInboxFilterTypeMenu(void);

/// Writes the activity log (deleted-messages log for the current account,
/// plus the presence diagnostics snapshot) to a text file and presents the
/// share sheet for it.
void UrstaMsgExportActivityLog(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
