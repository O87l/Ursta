#import "SPKStrings.h"
#import <objc/runtime.h>

#import "../../Utils.h"

// Guaranteed Ursta settings entries that depend on no Instagram class:
// shake the device, or long-press with three fingers anywhere. Both hook
// only UIWindow (UIKit), install with the essential access hooks, and
// self-gate on their prefs (default on, toggles in General > Ursta).

static NSString *const kUrstaShakeEntryKey = @"ursta_general_shake_entry";
static NSString *const kUrstaThreeFingerEntryKey = @"ursta_general_three_finger_entry";
static const void *kUrstaThreeFingerGestureAssocKey = &kUrstaThreeFingerGestureAssocKey;

@interface UrstaGuaranteedEntryTarget : NSObject
+ (instancetype)sharedTarget;
- (void)handleThreeFingerLongPress:(UILongPressGestureRecognizer *)sender;
@end

@implementation UrstaGuaranteedEntryTarget
+ (instancetype)sharedTarget {
    static UrstaGuaranteedEntryTarget *target;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        target = [UrstaGuaranteedEntryTarget new];
    });
    return target;
}

- (void)handleThreeFingerLongPress:(UILongPressGestureRecognizer *)sender {
    if (sender.state != UIGestureRecognizerStateBegan)
        return;
    if (![SPKUtils getBoolPref:kUrstaThreeFingerEntryKey])
        return;
    SPKLog(@"General", @"[Ursta] Three-finger long press opened settings");
    [SPKUtils showSettingsVC:sender.view.window];
}
@end

static void UrstaAttachThreeFingerGesture(UIWindow *window) {
    if (!window)
        return;
    for (UIGestureRecognizer *gesture in window.gestureRecognizers) {
        if (objc_getAssociatedObject(gesture, kUrstaThreeFingerGestureAssocKey))
            return;
    }
    UILongPressGestureRecognizer *longPress =
        [[UILongPressGestureRecognizer alloc] initWithTarget:[UrstaGuaranteedEntryTarget sharedTarget]
                                                      action:@selector(handleThreeFingerLongPress:)];
    longPress.numberOfTouchesRequired = 3;
    longPress.minimumPressDuration = 0.5;
    longPress.cancelsTouchesInView = NO;
    [window addGestureRecognizer:longPress];
    objc_setAssociatedObject(longPress, kUrstaThreeFingerGestureAssocKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%group UrstaGuaranteedEntryHooks

%hook UIWindow

- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake &&
        [SPKUtils getBoolPref:kUrstaShakeEntryKey]) {
        SPKLog(@"General", @"[Ursta] Shake opened settings");
        [SPKUtils showSettingsVC:self];
    }
}

- (void)didMoveToWindow {
    %orig;
    UrstaAttachThreeFingerGesture(self);
}

- (void)becomeKeyWindow {
    %orig;
    UrstaAttachThreeFingerGesture(self);
}

%end

%end

extern "C" void SPKInstallUrstaGuaranteedEntryHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaGuaranteedEntryHooks);
        // Windows that already exist at install time never re-fire
        // didMoveToWindow, so attach to them now.
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]])
                continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                UrstaAttachThreeFingerGesture(window);
            }
        }
    });
}
