#import <Foundation/Foundation.h>

// * Tweak version *
// Ursta release version — bump on every release (About page + update checks).
#define URSTA_VERSION @"2.7.5"
extern NSString *SPKVersionString;

// Variables that work across features
extern __weak id SPKPendingDirectVisualMessageToMarkSeen;
extern NSString *SPKForcedStorySeenMediaPK;
extern BOOL SPKForceMarkStoryAsSeen;
extern BOOL SPKForceStoryAutoAdvance;

NSString *SPKStoryMediaIdentifier(id media);
