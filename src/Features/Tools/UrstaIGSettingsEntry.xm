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
    // Current builds: SwiftUI hosting controller for the settings screen.
    // Legacy builds: the plain ObjC settings view controller name.
    return [className containsString:@"IGSettingsHostingController"] ||
           [className containsString:@"IGSettingsViewController"];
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
        config.title = SPKL(@"URSTA_IG_SETTINGS_ENTRY_TITLE");
        config.image = icon;
        config.imagePadding = 6.0;
        config.contentInsets = NSDirectionalEdgeInsetsMake(10.0, 16.0, 10.0, 16.0);
        button.configuration = config;
    } else {
        button.backgroundColor = background;
        button.layer.cornerRadius = 22.0;
        button.tintColor = foreground;
        [button setTitle:SPKL(@"URSTA_IG_SETTINGS_ENTRY_TITLE") forState:UIControlStateNormal];
        [button setTitleColor:foreground forState:UIControlStateNormal];
        [button setImage:icon forState:UIControlStateNormal];
        button.contentEdgeInsets = UIEdgeInsetsMake(10.0, 16.0, 10.0, 16.0);
        button.titleEdgeInsets = UIEdgeInsetsMake(0.0, 6.0, 0.0, 0.0);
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
        [button.heightAnchor constraintGreaterThanOrEqualToConstant:44.0],
        [button.widthAnchor constraintGreaterThanOrEqualToConstant:104.0],
    ]];
    return button;
}

static void UrstaEnsureIGSettingsEntryButton(UIViewController *controller) {
    if (!UrstaIsInstagramSettingsController(controller)) {
        return;
    }

    UIButton *button = objc_getAssociatedObject(controller, kUrstaIGSettingsEntryButtonAssocKey);
    if (![SPKUtils getBoolPref:kUrstaIGSettingsEntryKey]) {
        [button removeFromSuperview];
        objc_setAssociatedObject(controller, kUrstaIGSettingsEntryButtonAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }

    if (!button) {
        button = UrstaMakeIGSettingsEntryButton();
        objc_setAssociatedObject(controller, kUrstaIGSettingsEntryButtonAssocKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (button.superview != controller.view) {
        [button removeFromSuperview];
        [controller.view addSubview:button];
        UILayoutGuide *safeArea = controller.view.safeAreaLayoutGuide;
        [NSLayoutConstraint activateConstraints:@[
            [button.trailingAnchor constraintEqualToAnchor:safeArea.trailingAnchor constant:-16.0],
            [button.bottomAnchor constraintEqualToAnchor:safeArea.bottomAnchor constant:-16.0],
        ]];
        SPKLog(@"General", @"[Ursta] Added Ursta button inside Instagram settings (%@)", NSStringFromClass(controller.class));
    }
    // SwiftUI adds its own subviews around appearance; stay on top.
    [controller.view bringSubviewToFront:button];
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

%end

%end

extern "C" void SPKInstallUrstaIGSettingsEntryHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaIGSettingsEntryHooks);
    });
}
