#import "SPKStrings.h"
#import "../../InstagramHeaders.h"
#import "../../Utils.h"
#import "../../Shared/UI/SPKIGAlertPresenter.h"

#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Picture in Picture for reels and feed videos.
//
// A PiP button is added to the reels vertical UFI (above the action button
// when that is enabled) and to the feed video overlay. Tapping it starts
// AVPictureInPictureController on the video's own AVPlayerLayer, found by
// walking the cell's layer tree — no Instagram private API is involved. If
// no player layer is exposed but an AVPlayer can be probed from the view
// hierarchy (the same selector probing InstantsResolver uses), a temporary
// player layer hosting that player is laid over the video for the PiP
// session and removed when PiP stops. If neither resolves, the user is
// told PiP is unavailable for that video instead of anything being forced.
//
// Requirements honoured here: PiP support check, playback audio session
// (previous category/mode/options restored afterwards), a retained
// controller, and a delegate that restores the interface. Background
// continuation also needs the `audio` UIBackgroundModes entry in the host
// app's Info.plist; the packaging step adds it (see buildapp workflow) —
// without it PiP still starts inline but iOS may pause it in background.

static NSString *const kUrstaPiPEnabledKey = @"ursta_pip_enabled";
static NSInteger const kUrstaPiPReelsButtonTag = 921343;
static NSInteger const kUrstaPiPFeedButtonTag = 921344;

static const void *kUrstaPiPConstraintsInstalledKey = &kUrstaPiPConstraintsInstalledKey;
static const void *kUrstaPiPBottomConstraintKey = &kUrstaPiPBottomConstraintKey;

static BOOL UrstaPiPEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaPiPEnabledKey];
}

#pragma mark - Player discovery

static void UrstaCollectPlayerLayers(CALayer *layer, NSMutableArray<AVPlayerLayer *> *found, NSInteger depth) {
    if (!layer || depth > 12)
        return;
    if ([layer isKindOfClass:[AVPlayerLayer class]]) {
        AVPlayerLayer *playerLayer = (AVPlayerLayer *)layer;
        if (playerLayer.player && playerLayer.player.currentItem && !playerLayer.hidden &&
            playerLayer.bounds.size.width > 40 && playerLayer.bounds.size.height > 40) {
            [found addObject:playerLayer];
        }
    }
    for (CALayer *sublayer in layer.sublayers)
        UrstaCollectPlayerLayers(sublayer, found, depth + 1);
}

static AVPlayerLayer *UrstaFindPlayerLayer(UIView *sourceView) {
    if (!sourceView)
        return nil;
    NSMutableArray<AVPlayerLayer *> *found = [NSMutableArray array];
    UrstaCollectPlayerLayers(sourceView.layer, found, 0);
    // The main video is the largest player layer; preview/thumbnail players
    // are smaller.
    AVPlayerLayer *best = nil;
    CGFloat bestArea = 0;
    for (AVPlayerLayer *candidate in found) {
        CGFloat area = candidate.bounds.size.width * candidate.bounds.size.height;
        if (area > bestArea) {
            bestArea = area;
            best = candidate;
        }
    }
    return best;
}

static AVPlayer *UrstaProbePlayerInView(UIView *view, NSInteger depth) {
    if (!view || depth > 8)
        return nil;
    for (NSString *selectorName in @[ @"player", @"avPlayer", @"currentPlayer", @"videoPlayer" ]) {
        SEL selector = NSSelectorFromString(selectorName);
        if (![view respondsToSelector:selector])
            continue;
        NSMethodSignature *signature = [view methodSignatureForSelector:selector];
        if (!signature.methodReturnType || signature.methodReturnType[0] != '@')
            continue;
        id value = ((id (*)(id, SEL))objc_msgSend)(view, selector);
        if ([value isKindOfClass:[AVPlayer class]] && ((AVPlayer *)value).currentItem)
            return (AVPlayer *)value;
    }
    for (UIView *subview in view.subviews) {
        AVPlayer *player = UrstaProbePlayerInView(subview, depth + 1);
        if (player)
            return player;
    }
    return nil;
}

#pragma mark - PiP manager

@interface UrstaPiPManager : NSObject <AVPictureInPictureControllerDelegate>
+ (instancetype)shared;
- (void)togglePiPFromSourceView:(UIView *)sourceView;
@end

@implementation UrstaPiPManager {
    AVPictureInPictureController *_controller;
    AVPlayerLayer *_hostedLayer;   // temporary layer we created, if any
    UIView *_hostView;             // view hosting _hostedLayer, if any
    AVAudioSessionCategory _previousCategory;
    AVAudioSessionMode _previousMode;
    AVAudioSessionCategoryOptions _previousOptions;
    BOOL _audioSessionChanged;
}

+ (instancetype)shared {
    static UrstaPiPManager *manager;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        manager = [[UrstaPiPManager alloc] init];
    });
    return manager;
}

- (void)showUnavailable {
    [SPKIGAlertPresenter presentAlertFromViewController:nil
                                                  title:SPKL(@"URSTA_PIP_TITLE")
                                                message:SPKL(@"URSTA_PIP_UNAVAILABLE")
                                                actions:@[ [SPKIGAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_OK")
                                                                                       style:SPKIGAlertActionStyleCancel
                                                                                     handler:nil] ]];
}

- (void)cleanup {
    [_hostView removeFromSuperview];
    _hostView = nil;
    _hostedLayer.player = nil;
    _hostedLayer = nil;
    _controller.delegate = nil;
    _controller = nil;

    if (_audioSessionChanged) {
        _audioSessionChanged = NO;
        AVAudioSession *session = [AVAudioSession sharedInstance];
        [session setCategory:_previousCategory mode:_previousMode options:_previousOptions error:nil];
    }
}

- (void)startController {
    if (!_controller)
        return;
    if (_controller.isPictureInPicturePossible) {
        [_controller startPictureInPicture];
        return;
    }
    // isPictureInPicturePossible often flips true a beat after creation
    // once the layer is ready; give it one short retry before giving up.
    __weak UrstaPiPManager *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(),
                   ^{
                       UrstaPiPManager *strongSelf = weakSelf;
                       if (!strongSelf || !strongSelf->_controller)
                           return;
                       if (strongSelf->_controller.isPictureInPicturePossible) {
                           [strongSelf->_controller startPictureInPicture];
                       } else {
                           SPKLog(@"General", @"[Ursta] PiP not possible for this video");
                           [strongSelf cleanup];
                           [strongSelf showUnavailable];
                       }
                   });
}

- (void)togglePiPFromSourceView:(UIView *)sourceView {
    if (_controller.isPictureInPictureActive) {
        [_controller stopPictureInPicture];
        return;
    }
    if (_controller) {
        [self cleanup];
    }

    if (![AVPictureInPictureController isPictureInPictureSupported] || !sourceView) {
        [self showUnavailable];
        return;
    }

    AVPlayerLayer *playerLayer = UrstaFindPlayerLayer(sourceView);
    if (!playerLayer) {
        AVPlayer *player = UrstaProbePlayerInView(sourceView, 0);
        if (player) {
            // Host the probed player in our own layer over the video for
            // the PiP session; removed again when PiP stops.
            _hostView = [[UIView alloc] initWithFrame:sourceView.bounds];
            _hostView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            _hostView.backgroundColor = UIColor.clearColor;
            _hostView.userInteractionEnabled = NO;
            _hostedLayer = [AVPlayerLayer playerLayerWithPlayer:player];
            _hostedLayer.frame = _hostView.bounds;
            _hostedLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
            [_hostView.layer addSublayer:_hostedLayer];
            [sourceView addSubview:_hostView];
            playerLayer = _hostedLayer;
        }
    }

    if (!playerLayer) {
        SPKLog(@"General", @"[Ursta] PiP: no player layer or player found under %@",
               NSStringFromClass([sourceView class]));
        [self cleanup];
        [self showUnavailable];
        return;
    }

    AVAudioSession *session = [AVAudioSession sharedInstance];
    if (![session.category isEqualToString:AVAudioSessionCategoryPlayback]) {
        _previousCategory = session.category;
        _previousMode = session.mode;
        _previousOptions = session.categoryOptions;
        NSError *error = nil;
        if ([session setCategory:AVAudioSessionCategoryPlayback
                            mode:AVAudioSessionModeMoviePlayback
                         options:0
                           error:&error]) {
            _audioSessionChanged = YES;
            [session setActive:YES error:nil];
        } else {
            SPKLog(@"General", @"[Ursta] PiP audio session failed: %@", error);
        }
    }

    _controller = [[AVPictureInPictureController alloc] initWithPlayerLayer:playerLayer];
    if (!_controller) {
        [self cleanup];
        [self showUnavailable];
        return;
    }
    _controller.delegate = self;
    _controller.canStartPictureInPictureAutomaticallyFromInline = NO;
    [self startController];
}

#pragma mark AVPictureInPictureControllerDelegate

- (void)pictureInPictureControllerDidStartPictureInPicture:(AVPictureInPictureController *)controller {
    SPKLog(@"General", @"[Ursta] PiP started");
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller
    failedToStartPictureInPictureWithError:(NSError *)error {
    SPKLog(@"General", @"[Ursta] PiP failed to start: %@", error);
    [self cleanup];
    [self showUnavailable];
}

- (void)pictureInPictureController:(AVPictureInPictureController *)controller
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))completionHandler {
    // The source cell is still in the hierarchy; nothing to rebuild.
    if (completionHandler)
        completionHandler(YES);
}

- (void)pictureInPictureControllerDidStopPictureInPicture:(AVPictureInPictureController *)controller {
    SPKLog(@"General", @"[Ursta] PiP stopped");
    [self cleanup];
}

@end

#pragma mark - Buttons

@interface UrstaPiPButtonTarget : NSObject
@property (nonatomic, weak) UIView *sourceView;
- (void)tapped;
@end

@implementation UrstaPiPButtonTarget
- (void)tapped {
    [[UrstaPiPManager shared] togglePiPFromSourceView:self.sourceView];
}
@end

static UIButton *UrstaPiPMakeButton(UIView *host, NSInteger tag, UIView *sourceView) {
    UIButton *button = (UIButton *)[host viewWithTag:tag];
    if (!UrstaPiPEnabled()) {
        [button removeFromSuperview];
        return nil;
    }
    if (button) {
        UrstaPiPButtonTarget *target = objc_getAssociatedObject(button, @selector(tapped));
        target.sourceView = sourceView;
        [host bringSubviewToFront:button];
        return button;
    }

    button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tag = tag;
    button.accessibilityLabel = SPKL(@"URSTA_PIP_TITLE");
    button.tintColor = UIColor.whiteColor;
    button.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.35];
    button.layer.cornerRadius = 22.0;
    button.layer.masksToBounds = YES;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20.0
                                                                                          weight:UIImageSymbolWeightSemibold];
    [button setImage:[UIImage systemImageNamed:@"pip" withConfiguration:config] forState:UIControlStateNormal];

    UrstaPiPButtonTarget *target = [[UrstaPiPButtonTarget alloc] init];
    target.sourceView = sourceView;
    objc_setAssociatedObject(button, @selector(tapped), target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [button addTarget:target action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview:button];
    return button;
}

static UIView *UrstaEnclosingReelCell(UIView *view) {
    Class videoCellClass = NSClassFromString(@"IGSundialViewerVideoCell");
    Class carouselCellClass = NSClassFromString(@"IGSundialViewerCarouselCell");
    UIView *current = view;
    for (NSInteger depth = 0; current && depth < 25; depth++) {
        if ((videoCellClass && [current isKindOfClass:videoCellClass]) ||
            (carouselCellClass && [current isKindOfClass:carouselCellClass]))
            return current;
        current = current.superview;
    }
    return view.superview ?: view;
}

%group UrstaPiPHooks

%hook IGSundialViewerVerticalUFI
- (void)layoutSubviews {
    %orig;
    UIView *ufi = (UIView *)self;
    UIButton *button = UrstaPiPMakeButton(ufi, kUrstaPiPReelsButtonTag, UrstaEnclosingReelCell(ufi));
    if (!button)
        return;
    // Sit above the UFI column, clearing the Ursta action button when that
    // occupies the first slot above the UFI.
    CGFloat bottomOffset = [SPKUtils getBoolPref:@"reels_action_btn"] ? -54.0 : -5.0;
    NSLayoutConstraint *bottomConstraint = objc_getAssociatedObject(button, kUrstaPiPBottomConstraintKey);
    if (bottomConstraint) {
        bottomConstraint.constant = bottomOffset;
        return;
    }
    bottomConstraint = [button.bottomAnchor constraintEqualToAnchor:ufi.topAnchor constant:bottomOffset];
    objc_setAssociatedObject(button, kUrstaPiPBottomConstraintKey, bottomConstraint, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ufi.clipsToBounds = NO;
    ufi.layer.masksToBounds = NO;
    [NSLayoutConstraint activateConstraints:@[
        bottomConstraint,
        [button.centerXAnchor constraintEqualToAnchor:ufi.centerXAnchor],
        [button.widthAnchor constraintEqualToConstant:44.0],
        [button.heightAnchor constraintEqualToConstant:44.0],
    ]];
}
%end

%hook IGVideoPlayerOverlayContainerView
- (void)layoutSubviews {
    %orig;
    UIView *overlay = (UIView *)self;
    // The player layer is usually a sibling of the overlay, so search from
    // the parent that contains both.
    UIView *sourceView = overlay.superview ?: overlay;
    UIButton *button = UrstaPiPMakeButton(overlay, kUrstaPiPFeedButtonTag, sourceView);
    if (!button)
        return;
    if (objc_getAssociatedObject(button, kUrstaPiPConstraintsInstalledKey))
        return;
    objc_setAssociatedObject(button, kUrstaPiPConstraintsInstalledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    [NSLayoutConstraint activateConstraints:@[
        [button.topAnchor constraintEqualToAnchor:overlay.topAnchor constant:12.0],
        [button.trailingAnchor constraintEqualToAnchor:overlay.trailingAnchor constant:-12.0],
        [button.widthAnchor constraintEqualToConstant:44.0],
        [button.heightAnchor constraintEqualToConstant:44.0],
    ]];
}
%end

%end

extern "C" void SPKInstallUrstaPiPHooksIfEnabled(void) {
    if (!UrstaPiPEnabled())
        return;

    Class ufiClass = SPKReelsVerticalUFIClass();
    if (!ufiClass)
        return;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaPiPHooks,
              IGSundialViewerVerticalUFI = ufiClass,
              IGVideoPlayerOverlayContainerView = SPKResolveIGClass(@"IGModernFeedVideoOverlays.IGVideoPlayerOverlayContainerView",
                                                                     @"IGVideoPlayerOverlayContainerView"));
        SPKLog(@"General", @"[Ursta] PiP installed");
    });
}
