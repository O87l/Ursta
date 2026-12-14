#import "SPKStrings.h"
#import <objc/runtime.h>

#import "../../Utils.h"

// Ursta entry point inside Instagram's own settings.
//
// Instagram's settings screen is a SwiftUI list hosted by
// IGSettingsHostingController (Settings2Views.IGSettingsHostingController with
// an IGSettingScreenView root on current builds). A SwiftUI list cannot take an
// injected row from outside: its cells are diffed/reused by the framework and
// any foreign subview added to the scroll content fights layout. So instead of
// a fake row, this pins a real Ursta button (a capsule pill) to the bottom
// corner of the settings screen itself, above the safe area. It scrolls with
// nothing, covers no row permanently (the list scrolls under it), and tapping
// it opens Ursta settings through the same SPKUtils entry every other
// shortcut uses (passcode gate included).
//
// Detection is by hosting-controller class name, checked in
// viewWillAppear:/viewDidAppear: only — appearances are rare, so this stays
// off every hot path. The hook installs with the essential access hooks (like
// the tab long-press shortcut) so the entry survives the master kill switch,
// and it self-gates on ursta_general_ig_settings_entry (default on, toggle in
// General > Ursta General) so turning it off removes the button live.

static NSString *const kUrstaIGSettingsEntryKey = @"ursta_general_ig_settings_entry";
static const void *kUrstaIGSettingsEntryButtonAssocKey = &kUrstaIGSettingsEntryButtonAssocKey;

@interface UrstaIGSettingsEntryTarget : NSObject
+ (instancetype)sharedTarget;
- (void)openUrstaSettings:(UIButton *)sender;
@end

@implementation UrstaIGSettingsEntryTarget
+ (instancetype)sharedTarget {
    static UrstaIGSettingsEntryTarget *target;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        target = [UrstaIGSettingsEntryTarget new];
    });
    return target;
}

- (void)openUrstaSettings:(UIButton *)sender {
    SPKLog(@"General", @"[Ursta] Settings entry button tapped inside Instagram settings");
    [SPKUtils showSettingsVC:sender.window];
}
@end

static BOOL UrstaIsInstagramSettingsController(UIViewController *controller) {
    NSString *className = NSStringFromClass(controller.class);
    if ([className containsString:@"IGSettingsHostingController"] ||
        [className containsString:@"IGSettingsViewController"] ||
        [className containsString:@"IGSettingScreen"]) {
        return YES;
    }
    // Broader fallback: a settings-named controller whose title also says
    // settings (covers renamed hosting controllers on new IG builds).
    BOOL settingsClass = [className localizedCaseInsensitiveContainsString:@"settings"];
    NSString *title = controller.title ?: controller.navigationItem.title;
    BOOL settingsTitle = title && [title localizedCaseInsensitiveContainsString:@"settings"];
    return settingsClass && settingsTitle;
}

static UIButton *UrstaMakeIGSettingsEntryButton(void);
static __weak UIViewController *UrstaSettingsEntryOwner;
static UIButton *UrstaSettingsEntryButton;

static UIWindow *UrstaSettingsEntryKeyWindow(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive ||
            ![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) {
                return window;
            }
        }
    }
    return UIApplication.sharedApplication.keyWindow;
}

static void UrstaRemoveIGSettingsEntryButton(void) {
    [UrstaSettingsEntryButton removeFromSuperview];
    UrstaSettingsEntryButton = nil;
    UrstaSettingsEntryOwner = nil;
}

static void UrstaEnsureIGSettingsEntryButton(UIViewController *controller) {
    if (!UrstaIsInstagramSettingsController(controller)) {
        return;
    }
    if (![SPKUtils getBoolPref:kUrstaIGSettingsEntryKey]) {
        UrstaRemoveIGSettingsEntryButton();
        return;
    }
    UIWindow *window = controller.view.window ?: UrstaSettingsEntryKeyWindow();
    if (!window) {
        return;
    }
    UrstaSettingsEntryOwner = controller;
    if (!UrstaSettingsEntryButton) {
        UrstaSettingsEntryButton = UrstaMakeIGSettingsEntryButton();
    }
    UIButton *button = UrstaSettingsEntryButton;
    // Attach to the key window, not the SwiftUI hosting view: SwiftUI
    // rebuilds its hierarchy on appear and can bury/remove foreign subviews,
    // which is why the gear never showed on device. The window layer stays
    // above the settings list; we remove it when settings disappears.
    if (button.superview != window) {
        [button removeFromSuperview];
        [window addSubview:button];
        UILayoutGuide *safeArea = window.safeAreaLayoutGuide;
        [NSLayoutConstraint activateConstraints:@[
            [button.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor constant:-16.0],
            [button.topAnchor constraintEqualToAnchor:safeArea.topAnchor constant:56.0],
        ]];
        SPKLog(@"General", @"[Ursta] Added Ursta gear to window over Instagram settings (%@)", NSStringFromClass(controller.class));
    }
    [window bringSubviewToFront:button];
    // SwiftUI may add overlay subviews right after appearance; re-assert.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (UrstaSettingsEntryOwner == controller && button.superview) {
            [button.superview bringSubviewToFront:button];
        }
    });
}

static UIButton *UrstaMakeIGSettingsEntryButton(void) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.accessibilityIdentifier = @"ursta-settings-entry";
    button.accessibilityLabel = SPKL(@"URSTA_IG_SETTINGS_ENTRY_TITLE");

    UIColor *background = [SPKUtils SPKColor_InstagramPrimaryText];
    UIColor *foreground = [SPKUtils SPKColor_InstagramBackground];
    UIImage *icon = [UIImage systemImageNamed:@"gearshape.fill"];

    if (@available(iOS 15.0, *)) {
        UIButtonConfiguration *config = [UIButtonConfiguration filledButtonConfiguration];
        config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        config.baseBackgroundColor = background;
        config.baseForegroundColor = foreground;
        config.image = icon;
        config.imagePadding = 0.0;
        config.contentInsets = NSDirectionalEdgeInsetsMake(10.0, 10.0, 10.0, 10.0);
        button.configuration = config;
    } else {
        button.backgroundColor = background;
        button.layer.cornerRadius = 22.0;
        button.tintColor = foreground;
        [button setTitleColor:foreground forState:UIControlStateNormal];
        [button setImage:icon forState:UIControlStateNormal];
        button.contentEdgeInsets = UIEdgeInsetsMake(10.0, 10.0, 10.0, 10.0);
        
    }
    button.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
    button.layer.shadowColor = UIColor.blackColor.CGColor;
    button.layer.shadowOpacity = 0.18;
    button.layer.shadowRadius = 8.0;
    button.layer.shadowOffset = CGSizeMake(0.0, 2.0);
    [button addTarget:[UrstaIGSettingsEntryTarget sharedTarget]
               action:@selector(openUrstaSettings:)
     forControlEvents:UIControlEventTouchUpInside];
    // Self constraints once, here: they survive removal from the settings
    // view, so re-adding them on every re-attach would stack duplicates.
    [NSLayoutConstraint activateConstraints:@[
        [button.heightAnchor constraintEqualToConstant:44.0],
        [button.widthAnchor constraintEqualToConstant:44.0],
    ]];
    return button;
}

%group UrstaIGSettingsEntryHooks

%hook UIViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UrstaEnsureIGSettingsEntryButton(self);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    UrstaEnsureIGSettingsEntryButton(self);
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    if (UrstaSettingsEntryOwner == self) {
        UrstaRemoveIGSettingsEntryButton();
    }
}

%end

%end

extern "C" void SPKInstallUrstaIGSettingsEntryHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaIGSettingsEntryHooks);
    });
}
