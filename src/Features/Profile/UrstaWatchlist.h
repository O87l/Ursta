#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Watchlist: accounts whose new posts/stories are checked when Instagram
/// opens (and when the watchlist screen opens), with an in-app pill when
/// something new appeared since the last check.
///
/// Checking reuses the private-API surfaces already in the codebase:
/// `users/<pk>/info/` (media_count, latest reel timestamp when present) and
/// `feed/reels_media/?reel_ids=<pk>` (current story item ids), plus
/// `feed/user/<pk>/?count=1` for the newest post id — that last one is parsed
/// defensively and the check falls back to the media_count delta when it
/// returns nothing usable. The first check of an account only records the
/// baseline; it never reports the account's existing posts/stories as new.
///
/// This is an on-open check, not background monitoring: iOS gives a sideloaded
/// tweak no reliable background execution, so nothing is fetched while
/// Instagram is closed.
@interface UrstaWatchlistStore : NSObject

/// `ursta_watchlist_enabled` (default NO): check on app open.
/// `ursta_watchlist_notify` (default YES): pill when something new is found.
+ (BOOL)isEnabled;
+ (BOOL)notifyEnabled;

/// Entries, in the order added:
/// { username, pk?, fullName?, profilePicUrl?, mediaCount?, latestPostId?,
///   storyIds?, lastCheckedAt?, newPostCount, newStoryCount }
+ (NSArray<NSDictionary *> *)entries;
+ (NSUInteger)entryCount;
+ (BOOL)containsUsername:(NSString *)username;

/// Adds by username (sanitized, deduped case-insensitively). Returns NO for
/// an empty/duplicate username. Resolution to a PK happens on first check.
+ (BOOL)addUsername:(NSString *)username;
+ (void)removeUsername:(NSString *)username;
/// Clears the "new" badges for one account (it was looked at).
+ (void)markSeenUsername:(NSString *)username;

@end

@interface UrstaWatchlistChecker : NSObject

/// Checks every entry. `force` bypasses the on-open throttle (used by the
/// watchlist screen and pull-to-refresh); the app-open path passes NO and is
/// throttled so foregrounding repeatedly does not burst the API. No-op while
/// the watchlist is empty, or (unforced) while the feature is off.
/// Completion runs on the main queue.
+ (void)checkAllForce:(BOOL)force completion:(nullable void (^)(void))completion;

@end

@interface UrstaWatchlistViewController : UIViewController
@end

NS_ASSUME_NONNULL_END
