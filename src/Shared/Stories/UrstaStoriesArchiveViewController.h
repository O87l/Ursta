#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Browses the Stories archive: archived own stories (with saved viewer
/// lists) merged with own-story media already saved in the Sparkle Gallery.
/// Tapping a story opens its archived viewers, with a refresh that re-fetches
/// the live viewer list while Instagram still serves it.
@interface UrstaStoriesArchiveViewController : UIViewController
@end

NS_ASSUME_NONNULL_END
