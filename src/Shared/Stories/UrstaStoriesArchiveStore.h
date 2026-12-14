#import <Foundation/Foundation.h>

@class SPKStoryViewerModel;

NS_ASSUME_NONNULL_BEGIN

/// Persistent, on-device archive of the user's OWN stories and (optionally)
/// their viewer lists.
///
/// Data source: the existing SPKStoryViewersFetcher (Instagram's
/// `list_reel_media_viewer` endpoint, already used by Search Viewer List).
/// Every successful fetch is recorded here while the feature is enabled, and
/// opening Instagram's own viewer list for your story triggers a throttled
/// refresh (see SearchStoryViewers.x). Nothing is fetched in the background
/// and nothing leaves the device.
///
/// Storage: one JSON file per Instagram account under
/// Documents/Sparkle/StoriesArchive/<accountPK>.json. Each story entry is a
/// dictionary:
///   mediaID, firstArchivedAt, lastFetchedAt, totalViewers,
///   viewers: [ { pk, username, fullName, profilePicURL, isVerified,
///                following, followedBy, friendshipKnown, liked,
///                firstSeenAt, lastSeenAt } ]
/// Viewer entries are unioned across fetches (firstSeenAt is preserved), so
/// a viewer who later disappears from Instagram's list stays in the archive.
@interface UrstaStoriesArchiveStore : NSObject

/// `ursta_stories_archive_enabled` (default NO).
+ (BOOL)isEnabled;
/// `ursta_stories_archive_save_viewers` (default YES). When NO, only the
/// story entry + viewer count are kept, never viewer identities.
+ (BOOL)savesViewers;

/// Records a successful viewer fetch. No-op when disabled or mediaID empty.
+ (void)recordViewers:(NSArray<SPKStoryViewerModel *> *)viewers
           totalCount:(NSInteger)totalCount
           forMediaID:(NSString *)mediaID;

/// Fetches the live viewer list (recording it via the fetcher) unless a
/// fetch for this story is already in flight or, when `force` is NO, the
/// last fetch is under two minutes old. Completion (main queue) reports
/// whether a fetch actually ran and succeeded; a skipped refresh completes
/// with (NO, nil).
+ (void)refreshViewersForMediaID:(NSString *)mediaID
                           force:(BOOL)force
                      completion:(nullable void (^)(BOOL fetched, NSError *_Nullable error))completion;

/// All archived story entries for the current account, newest first
/// (by firstArchivedAt).
+ (NSArray<NSDictionary *> *)archivedStories;
/// One entry by media id, or nil.
+ (nullable NSDictionary *)archivedStoryForMediaID:(NSString *)mediaID;
+ (NSUInteger)archivedStoryCount;
/// Drops every saved viewer identity, keeping story entries and counts.
/// Called when the user turns Save Viewers off.
+ (void)purgeSavedViewers;
+ (void)deleteArchivedStoryForMediaID:(NSString *)mediaID;
+ (void)clearArchive;

@end

NS_ASSUME_NONNULL_END
