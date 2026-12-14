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

/// Show the quick map button (BOOL, default YES).
FOUNDATION_EXPORT NSString *const kUrstaFakeLocationShowMapButtonKey;
/// Display name for a custom / saved / map-picked coordinate (NSString).
FOUNDATION_EXPORT NSString *const kUrstaFakeLocationNameKey;
/// Saved locations (NSArray of @{@"name", @"latitude", @"longitude"}).
FOUNDATION_EXPORT NSString *const kUrstaFakeLocationSavedPresetsKey;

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

/// Human name of the currently configured location (preset city, saved
/// name, or the custom name; falls back to the Custom title).
FOUNDATION_EXPORT NSString *UrstaFakeLocationCurrentName(void);

/// Preset cities for the settings page:
/// @[@{@"identifier", @"title", @"latitude", @"longitude"}, ...]
FOUNDATION_EXPORT NSArray<NSDictionary *> *UrstaFakeLocationPresetCities(void);

/// Activates a preset city by identifier and notifies location managers.
FOUNDATION_EXPORT void UrstaFakeLocationActivatePreset(NSString *identifier);

/// Sets a custom coordinate (map pick / manual entry), stores its display
/// name, switches the preset to custom and notifies location managers.
FOUNDATION_EXPORT void UrstaFakeLocationSetCustomCoordinate(NSString *name,
                                                            CLLocationCoordinate2D coordinate);

/// Saved locations, oldest first. Each entry:
/// @{@"name": NSString, @"latitude": NSNumber, @"longitude": NSNumber}
FOUNDATION_EXPORT NSArray<NSDictionary *> *UrstaFakeLocationSavedPresets(void);
FOUNDATION_EXPORT void UrstaFakeLocationAddSavedPreset(NSString *name,
                                                       CLLocationCoordinate2D coordinate);
FOUNDATION_EXPORT void UrstaFakeLocationRemoveSavedPresetAtIndex(NSUInteger index);
/// Makes a saved location the active coordinate.
FOUNDATION_EXPORT void UrstaFakeLocationActivateSavedPresetAtIndex(NSUInteger index);

/// Installs the CLLocationManager hooks once. Called from the General UI
/// surface installer; the hooks self-gate on the preference.
FOUNDATION_EXPORT void SPKInstallUrstaFakeLocationHooksIfEnabled(void);
