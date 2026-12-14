#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Local log of follow-request actions taken in Instagram's own pending
/// requests UI, plus the manager screen that browses it.
///
/// Why only a log: this codebase has no data source for the pending-request
/// list. The only evidenced hook surface is IGPendingRequestView's
/// approve/ignore taps (see FollowRequestConfirm.xm); there is no model,
/// user object, or friendships endpoint for pending requests anywhere in
/// the headers/code, so a real list + bulk confirm/decline cannot be built
/// without inventing private selectors/endpoints. What we can do safely is
/// record each approve/decline the user performs (best-effort username read
/// from the row's own labels) so the history — including who was declined —
/// is reviewable afterwards.
@interface UrstaFollowRequestsStore : NSObject

/// `ursta_follow_requests_track` (default NO).
+ (BOOL)isTrackingEnabled;

/// Appends one action (@"approved" / @"declined"). Username may be nil when
/// it could not be read from the row. No-op while tracking is off.
+ (void)recordAction:(NSString *)action username:(nullable NSString *)username;

/// Newest-first entries: { action, username?, at }.
+ (NSArray<NSDictionary *> *)entries;
+ (NSUInteger)entryCount;
+ (void)deleteEntryAtIndex:(NSUInteger)index;
+ (void)clearEntries;

@end

@interface UrstaFollowRequestsViewController : UIViewController
@end

NS_ASSUME_NONNULL_END
