#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Notification history: a local, per-account log of Instagram notifications
/// and activity-feed items, reviewable after Instagram has cleared them.
///
/// Capture surfaces (both existing hooks, no new swizzles):
///  - `-[UNUserNotificationCenter addNotificationRequest:...]`, already hooked
///    from %ctor by FixDuplicateNotifications. That is where Instagram re-adds
///    a push as a local notification, so title/body are exactly what the
///    banner showed. A push that never reaches that re-add (e.g. the app was
///    killed and the banner was only shown by the system) is not logged —
///    there is no in-process surface for it.
///  - `-[IGActivityFeedViewController objectsForListAdapter:]`, already hooked
///    by NoSuggestedUsers. Readable text is pulled defensively (KVC, known
///    keys only) from the row view models Instagram itself built, so opening
///    the activity tab snapshots what it showed. Rows whose text cannot be
///    read that way are skipped rather than guessed at.
@interface UrstaNotificationHistoryStore : NSObject

/// `ursta_notification_history_enabled` (default NO).
+ (BOOL)isEnabled;

/// Records one notification banner. `identifier` is a stable dedup key when
/// the caller has one (the push "gid"); nil falls back to title+body within
/// a short window. `accountPK` buckets the entry (the push recipient "u");
/// nil uses the active account. No-op while the feature is off.
+ (void)recordNotificationWithTitle:(nullable NSString *)title
                               body:(nullable NSString *)body
                         identifier:(nullable NSString *)identifier
                          accountPK:(nullable NSString *)accountPK;

/// Records activity-feed row texts (source = @"activity"), deduped against
/// everything already logged. No-op while the feature is off.
+ (void)recordActivityTexts:(NSArray<NSString *> *)texts;

/// Newest-first entries for the active account:
/// { title?, body?, source, identifier?, at }.
+ (NSArray<NSDictionary *> *)entries;
+ (NSUInteger)entryCount;
+ (void)deleteEntryAtIndex:(NSUInteger)index;
+ (void)clearEntries;

@end

@interface UrstaNotificationHistoryViewController : UIViewController
@end

NS_ASSUME_NONNULL_END
