#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "../UI/SPKUserListViewController.h"

NS_ASSUME_NONNULL_BEGIN

/// Ursta content filters: hide feed posts and reels whose caption (or author
/// username) contains a blocked word, or whose author is a blocked account.
///
/// Storage mirrors the other list features: the lists live in preferences as
/// arrays of strings, read/written through SPKPreferenceObjectForKey /
/// SPKPreferenceSetObject so per-account settings scoping applies.

FOUNDATION_EXPORT NSString *const kUrstaFilterWordsEnabledKey;
FOUNDATION_EXPORT NSString *const kUrstaFilterWordsKey;
FOUNDATION_EXPORT NSString *const kUrstaFilterAccountsEnabledKey;
FOUNDATION_EXPORT NSString *const kUrstaFilterAccountsKey;

/// Stored lists in display form: words as typed (trimmed), accounts normalized
/// (lowercase, no leading @). Both deduped, never nil.
NSArray<NSString *> *UrstaContentFilterStoredWords(void);
void UrstaContentFilterSetStoredWords(NSArray<NSString *> *words);
NSArray<NSString *> *UrstaContentFilterStoredAccounts(void);
void UrstaContentFilterSetStoredAccounts(NSArray<NSString *> *accounts);

/// Trimmed, @-stripped, lowercased; @"" when nothing usable remains.
NSString *UrstaContentFilterNormalizedAccount(NSString *_Nullable rawAccount);

/// Immutable snapshot of the active filter, taken once per list rebuild so the
/// per-item check does no preference reads. Nil when both filters are off or
/// their lists are empty.
@interface UrstaContentFilterState : NSObject

@property (nonatomic, readonly, copy) NSArray<NSString *> *words;    // lowercased
@property (nonatomic, readonly, copy) NSArray<NSString *> *accounts; // normalized

+ (nullable instancetype)currentState;

/// YES when `item` (an IGMedia / IGFeedItem from a feed or reels list) matches
/// a blocked account, or its caption/username contains a blocked word.
/// Extraction goes through the guarded SPKUsernameFromMediaObject /
/// SPKCaptionFromMediaObject helpers; anything unresolvable simply doesn't
/// match, so an unknown item shape can never crash or hide the wrong post.
- (BOOL)matchesItem:(id)item;

@end

/// Word/account list editor built on SPKUserListViewController (search,
/// swipe-to-delete, empty state), with a text-entry add flow.
@interface UrstaContentFilterListViewController : SPKUserListViewController
- (instancetype)initWithAccounts:(BOOL)accounts;
@end

NS_ASSUME_NONNULL_END
