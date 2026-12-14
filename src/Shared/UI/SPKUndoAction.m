#import "SPKUndoAction.h"

#import "SPKStrings.h"
#import "../../Utils.h"

#import <objc/runtime.h>

NSString *const kSPKUndoActionEnabledKey = @"ursta_confirm_undo_enabled";
NSString *const kSPKUndoActionDelaySecondsKey = @"ursta_confirm_undo_delay_seconds";

static NSTimeInterval const kSPKUndoActionDefaultDelay = 5.0;
static NSTimeInterval const kSPKUndoActionMinDelay = 2.0;
static NSTimeInterval const kSPKUndoActionMaxDelay = 15.0;

// Depth counter, not a flag: a performed action can synchronously trigger
// another held action's perform block on the same stack.
static NSInteger SPKUndoActionPerformingDepth = 0;

BOOL SPKUndoActionIsEnabled(void) {
    return [SPKUtils getBoolPref:kSPKUndoActionEnabledKey];
}

BOOL SPKUndoActionIsPerforming(void) {
    return SPKUndoActionPerformingDepth > 0;
}

static NSTimeInterval SPKUndoActionDelay(void) {
    NSTimeInterval delay = [SPKUtils getDoublePref:kSPKUndoActionDelaySecondsKey];
    if (delay <= 0)
        delay = kSPKUndoActionDefaultDelay;
    return MIN(kSPKUndoActionMaxDelay, MAX(kSPKUndoActionMinDelay, delay));
}

static void SPKUndoActionPerformNow(void (^perform)(void)) {
    if (!perform)
        return;
    SPKUndoActionPerformingDepth++;
    @try {
        perform();
    } @finally {
        SPKUndoActionPerformingDepth--;
    }
}

#pragma mark - Banner

@interface SPKUndoActionPending : NSObject
@property (nonatomic, copy) NSString *pendingTitle;
@property (nonatomic, copy) void (^perform)(void);
@property (nonatomic, copy) void (^onUndo)(void);
@property (nonatomic, strong) UIView *bannerView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) NSTimeInterval remaining;
@property (nonatomic, assign) BOOL finished;
@end

@implementation SPKUndoActionPending
@end

static NSMutableArray<SPKUndoActionPending *> *SPKUndoActionPendings(void) {
    static NSMutableArray<SPKUndoActionPending *> *pendings;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pendings = [NSMutableArray array];
    });
    return pendings;
}

static UIStackView *SPKUndoActionStackView(UIWindow *window) {
    static __weak UIStackView *stackView;
    if (stackView.superview == window)
        return stackView;

    [stackView removeFromSuperview];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 8.0;
    stack.alignment = UIStackViewAlignmentFill;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [window addSubview:stack];
    // Lifted clear of the tab bar / reels caption + UFI row, like the
    // notification pills' bottom position.
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.leadingAnchor constant:16.0],
        [stack.trailingAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.trailingAnchor constant:-16.0],
        [stack.bottomAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.bottomAnchor constant:-84.0],
    ]];
    stackView = stack;
    return stack;
}

static UIWindow *SPKUndoActionHostWindow(void) {
    UIWindow *keyWindow = UIApplication.sharedApplication.keyWindow;
    if (keyWindow && !keyWindow.hidden)
        return keyWindow;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]])
            continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow && !window.hidden)
                return window;
        }
    }
    return nil;
}

static void SPKUndoActionUpdateLabel(SPKUndoActionPending *pending) {
    NSInteger seconds = MAX(1, (NSInteger)ceil(pending.remaining));
    pending.titleLabel.text = [NSString stringWithFormat:SPKL(@"URSTA_CONFIRM_UNDO_PENDING_FORMAT"),
                                                         pending.pendingTitle,
                                                         (long)seconds];
}

static void SPKUndoActionFinish(SPKUndoActionPending *pending, BOOL undone) {
    if (pending.finished)
        return;
    pending.finished = YES;
    [pending.timer invalidate];
    pending.timer = nil;
    [SPKUndoActionPendings() removeObject:pending];

    UIView *banner = pending.bannerView;
    [UIView animateWithDuration:0.2
                     animations:^{
                         banner.alpha = 0.0;
                     }
                     completion:^(__unused BOOL finished) {
                         [banner removeFromSuperview];
                     }];

    if (undone) {
        SPKLog(@"General", @"[Ursta] Undo timer: action cancelled by user");
        if (pending.onUndo)
            pending.onUndo();
    } else {
        SPKLog(@"General", @"[Ursta] Undo timer: performing held action");
        SPKUndoActionPerformNow(pending.perform);
    }
}

@interface SPKUndoActionBannerTarget : NSObject
@property (nonatomic, strong) SPKUndoActionPending *pending;
- (void)undoTapped;
- (void)timerTicked:(NSTimer *)timer;
@end

@implementation SPKUndoActionBannerTarget

- (void)undoTapped {
    SPKUndoActionFinish(self.pending, YES);
}

- (void)timerTicked:(NSTimer *)timer {
    SPKUndoActionPending *pending = self.pending;
    pending.remaining -= timer.timeInterval;
    if (pending.remaining <= 0) {
        SPKUndoActionFinish(pending, NO);
        return;
    }
    SPKUndoActionUpdateLabel(pending);
}

@end

static void SPKUndoActionSchedule(NSString *pendingTitle, void (^perform)(void), void (^onUndo)(void)) {
    UIWindow *window = SPKUndoActionHostWindow();
    if (!window) {
        // Nowhere to show Undo: never swallow the user's action.
        SPKUndoActionPerformNow(perform);
        return;
    }

    SPKUndoActionPending *pending = [[SPKUndoActionPending alloc] init];
    pending.pendingTitle = pendingTitle.length > 0 ? pendingTitle : SPKL(@"URSTA_CONFIRM_UNDO_PENDING_GENERIC");
    pending.perform = perform;
    pending.onUndo = onUndo;
    pending.remaining = SPKUndoActionDelay();

    UIView *banner = [[UIView alloc] init];
    banner.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.92];
    banner.layer.cornerRadius = 14.0;
    banner.layer.masksToBounds = YES;
    banner.accessibilityIdentifier = @"ursta-undo-banner";

    UILabel *label = [[UILabel alloc] init];
    label.textColor = UIColor.whiteColor;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    label.numberOfLines = 2;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    pending.titleLabel = label;
    SPKUndoActionUpdateLabel(pending);

    SPKUndoActionBannerTarget *target = [[SPKUndoActionBannerTarget alloc] init];
    target.pending = pending;
    // The timer and the button both retain the target; the target retains
    // the pending action, which the pendings array also holds until it
    // finishes. No cycle back to the banner.
    objc_setAssociatedObject(banner, @selector(undoTapped), target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UIButton *undoButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [undoButton setTitle:SPKL(@"URSTA_CONFIRM_UNDO_BUTTON") forState:UIControlStateNormal];
    [undoButton setTitleColor:[SPKUtils SPKColor_InstagramBlue] forState:UIControlStateNormal];
    undoButton.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    undoButton.accessibilityLabel = SPKL(@"URSTA_CONFIRM_UNDO_BUTTON");
    undoButton.translatesAutoresizingMaskIntoConstraints = NO;
    [undoButton addTarget:target action:@selector(undoTapped) forControlEvents:UIControlEventTouchUpInside];
    [undoButton setContentHuggingPriority:UILayoutPriorityRequired forHorizontalAxis:UILayoutConstraintAxisHorizontal];
    [undoButton setContentCompressionResistancePriority:UILayoutPriorityRequired forHorizontalAxis:UILayoutConstraintAxisHorizontal];

    UIProgressView *progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    progress.progressTintColor = [SPKUtils SPKColor_InstagramBlue];
    progress.trackTintColor = [UIColor colorWithWhite:1.0 alpha:0.18];
    progress.progress = 1.0;
    progress.translatesAutoresizingMaskIntoConstraints = NO;

    [banner addSubview:label];
    [banner addSubview:undoButton];
    [banner addSubview:progress];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:banner.leadingAnchor constant:16.0],
        [label.topAnchor constraintEqualToAnchor:banner.topAnchor constant:12.0],
        [label.bottomAnchor constraintEqualToAnchor:progress.topAnchor constant:-10.0],
        [undoButton.leadingAnchor constraintEqualToAnchor:label.trailingAnchor constant:12.0],
        [undoButton.trailingAnchor constraintEqualToAnchor:banner.trailingAnchor constant:-16.0],
        [undoButton.centerYAnchor constraintEqualToAnchor:label.centerYAnchor],
        [undoButton.heightAnchor constraintGreaterThanOrEqualToConstant:44.0],
        [progress.leadingAnchor constraintEqualToAnchor:banner.leadingAnchor],
        [progress.trailingAnchor constraintEqualToAnchor:banner.trailingAnchor],
        [progress.bottomAnchor constraintEqualToAnchor:banner.bottomAnchor],
        [progress.heightAnchor constraintEqualToConstant:3.0],
    ]];

    pending.bannerView = banner;
    [SPKUndoActionPendings() addObject:pending];
    UIStackView *stack = SPKUndoActionStackView(window);
    [stack addArrangedSubview:banner];
    [window bringSubviewToFront:stack];

    banner.alpha = 0.0;
    [UIView animateWithDuration:0.2
                     animations:^{
                         banner.alpha = 1.0;
                     }];
    [UIView animateWithDuration:pending.remaining
                          delay:0.0
                        options:UIViewAnimationOptionCurveLinear
                     animations:^{
                         [progress setProgress:0.0 animated:YES];
                     }
                     completion:nil];

    pending.timer = [NSTimer scheduledTimerWithTimeInterval:0.25
                                                       target:target
                                                     selector:@selector(timerTicked:)
                                                     userInfo:nil
                                                      repeats:YES];
}

BOOL SPKUndoActionGate(NSString *pendingTitle, void (^perform)(void), void (^onUndo)(void)) {
    if (!perform || SPKUndoActionIsPerforming() || !SPKUndoActionIsEnabled())
        return NO;

    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SPKUndoActionSchedule(pendingTitle, perform, onUndo);
        });
        return YES;
    }

    SPKUndoActionSchedule(pendingTitle, perform, onUndo);
    return YES;
}
