#import <CoreLocation/CoreLocation.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// Ursta fake location.
//
// Overrides the location Instagram reads through the public CoreLocation API:
// `-[CLLocationManager location]` returns the configured coordinate and the
// manager's delegate receives that same coordinate instead of real updates
// while the feature is on. No Instagram classes or private selectors are
// involved. Off by default; every hook self-gates on the preference, so
// toggling takes effect without a restart.

/// Master switch (BOOL, default NO).
FOUNDATION_EXPORT NSString *const kUrstaFakeLocationEnabledKey;
/// Selected preset identifier (NSString, default @"baghdad"):
/// baghdad / dubai / london / new_york / custom.
FOUNDATION_EXPORT NSString *const kUrstaFakeLocationPresetKey;
/// Custom latitude as typed by the user (NSString, default @"33.3152").
/// Only read when the preset is @"custom".
FOUNDATION_EXPORT NSString *const kUrstaFakeLocationLatitudeKey;
/// Custom longitude as typed by the user (NSString, default @"44.3661").
/// Only read when the preset is @"custom".
FOUNDATION_EXPORT NSString *const kUrstaFakeLocationLongitudeKey;

/// Posted by the settings UI after the master switch changes, so managers
/// that already asked for updates are re-driven with the new state (fake
/// delivery when turning on, real updates when turning off).
FOUNDATION_EXPORT NSNotificationName const UrstaFakeLocationDidChangeNotification;

/// Preset picker menu for the settings UI. Commands carry the same
/// defaultsKey/value property-list shape the other topic menus use, so the
/// settings view controller's menuChanged: persists the choice.
FOUNDATION_EXPORT UIMenu *UrstaFakeLocationPresetMenu(void);

/// YES when the master switch is on.
FOUNDATION_EXPORT BOOL UrstaFakeLocationEnabled(void);

/// The coordinate currently configured (preset, or validated custom values;
/// an invalid custom pair falls back to the Baghdad preset).
FOUNDATION_EXPORT CLLocationCoordinate2D UrstaFakeLocationCoordinate(void);

/// Installs the CLLocationManager hooks once. Called from the General UI
/// surface installer; the hooks self-gate on the preference.
FOUNDATION_EXPORT void SPKInstallUrstaFakeLocationHooksIfEnabled(void);
