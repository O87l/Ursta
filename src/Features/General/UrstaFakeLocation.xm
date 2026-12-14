#import "UrstaFakeLocation.h"

#import <math.h>
#import <objc/runtime.h>

#import "SPKStrings.h"
#import "../../Utils.h"

// See UrstaFakeLocation.h. Clean-room implementation on the public
// CoreLocation API only: while enabled, real updates are never started for a
// manager that asks through startUpdatingLocation / requestLocation, so the
// delegate cannot receive the device's real coordinate from those managers,
// and -location answers with the configured coordinate. Managers that never
// ask for updates are untouched, and authorization prompts/flows are left
// exactly as Instagram drives them.

NSString *const kUrstaFakeLocationEnabledKey = @"ursta_fake_location_enabled";
NSString *const kUrstaFakeLocationPresetKey = @"ursta_fake_location_preset";
NSString *const kUrstaFakeLocationLatitudeKey = @"ursta_fake_location_latitude";
NSString *const kUrstaFakeLocationLongitudeKey = @"ursta_fake_location_longitude";
NSNotificationName const UrstaFakeLocationDidChangeNotification = @"UrstaFakeLocationDidChangeNotification";

#pragma mark - Presets

typedef struct {
    const char *identifier;
    const char *titleKey;
    double latitude;
    double longitude;
} UrstaFakeLocationPreset;

// City-centre coordinates; "custom" is appended by the menu builder and has
// no fixed coordinate.
static const UrstaFakeLocationPreset kUrstaFakeLocationPresets[] = {
    {"baghdad", "URSTA_FAKE_LOCATION_PRESET_BAGHDAD", 33.3152, 44.3661},
    {"dubai", "URSTA_FAKE_LOCATION_PRESET_DUBAI", 25.2048, 55.2708},
    {"london", "URSTA_FAKE_LOCATION_PRESET_LONDON", 51.5074, -0.1278},
    {"new_york", "URSTA_FAKE_LOCATION_PRESET_NEW_YORK", 40.7128, -74.0060},
};
static const NSUInteger kUrstaFakeLocationPresetCount =
    sizeof(kUrstaFakeLocationPresets) / sizeof(kUrstaFakeLocationPresets[0]);

static const UrstaFakeLocationPreset *UrstaFakeLocationPresetForIdentifier(NSString *identifier) {
    for (NSUInteger i = 0; i < kUrstaFakeLocationPresetCount; i++) {
        if ([identifier isEqualToString:@(kUrstaFakeLocationPresets[i].identifier)]) {
            return &kUrstaFakeLocationPresets[i];
        }
    }
    return NULL;
}

extern "C" UIMenu *UrstaFakeLocationPresetMenu(void) {
    NSMutableArray<UIMenuElement *> *children = [NSMutableArray arrayWithCapacity:kUrstaFakeLocationPresetCount + 1];
    // Same property-list contract as SPKMenuCommand in
    // SPKTopicSettingsSupport: menuChanged: persists value under defaultsKey
    // (per-account effective key) and the menu rebuild marks the saved value
    // with a checkmark + button title.
    for (NSUInteger i = 0; i < kUrstaFakeLocationPresetCount; i++) {
        const UrstaFakeLocationPreset *preset = &kUrstaFakeLocationPresets[i];
        [children addObject:[UICommand commandWithTitle:SPKL(@(preset->titleKey))
                                                  image:nil
                                                 action:@selector(menuChanged:)
                                           propertyList:@{
                                               @"defaultsKey" : kUrstaFakeLocationPresetKey,
                                               @"value" : @(preset->identifier),
                                           }]];
    }
    [children addObject:[UICommand commandWithTitle:SPKL(@"URSTA_FAKE_LOCATION_PRESET_CUSTOM")
                                              image:nil
                                             action:@selector(menuChanged:)
                                       propertyList:@{
                                           @"defaultsKey" : kUrstaFakeLocationPresetKey,
                                           @"value" : @"custom",
                                       }]];
    return [UIMenu menuWithChildren:children];
}

#pragma mark - Coordinate resolution

extern "C" BOOL UrstaFakeLocationEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaFakeLocationEnabledKey];
}

// Strict parse: the whole trimmed string must be one number. A comma decimal
// separator is accepted because the settings field is free text.
static BOOL UrstaFakeLocationParseCoordinate(NSString *text, double min, double max, double *outValue) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) {
        return NO;
    }
    NSString *normalized = [trimmed stringByReplacingOccurrencesOfString:@"," withString:@"."];
    NSScanner *scanner = [NSScanner scannerWithString:normalized];
    scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    double value = 0;
    // isfinite: scanDouble accepts "nan"/"inf" spellings, and NaN would slip
    // past the range comparisons (every NaN comparison is false) into a
    // CLLocation with a NaN coordinate.
    if (![scanner scanDouble:&value] || !scanner.isAtEnd || !isfinite(value) || value < min || value > max) {
        return NO;
    }
    if (outValue) {
        *outValue = value;
    }
    return YES;
}

extern "C" CLLocationCoordinate2D UrstaFakeLocationCoordinate(void) {
    NSString *presetIdentifier = [SPKUtils getStringPref:kUrstaFakeLocationPresetKey];
    if ([presetIdentifier isEqualToString:@"custom"]) {
        double latitude = 0;
        double longitude = 0;
        BOOL latitudeOK = UrstaFakeLocationParseCoordinate([SPKUtils getStringPref:kUrstaFakeLocationLatitudeKey],
                                                           -90.0, 90.0, &latitude);
        BOOL longitudeOK = UrstaFakeLocationParseCoordinate([SPKUtils getStringPref:kUrstaFakeLocationLongitudeKey],
                                                            -180.0, 180.0, &longitude);
        if (latitudeOK && longitudeOK) {
            return CLLocationCoordinate2DMake(latitude, longitude);
        }
        // Invalid custom input falls back to Baghdad rather than silently
        // exposing the real location (documented in the settings help text).
        SPKLog(@"General", @"[Ursta] Fake location custom coordinate invalid, falling back to Baghdad");
    }
    const UrstaFakeLocationPreset *preset = UrstaFakeLocationPresetForIdentifier(presetIdentifier);
    if (!preset) {
        preset = &kUrstaFakeLocationPresets[0];
    }
    return CLLocationCoordinate2DMake(preset->latitude, preset->longitude);
}

// Fresh location each time so the timestamp is always current; a stale
// timestamp makes some consumers discard the fix.
static CLLocation *UrstaFakeLocationCurrentLocation(void) {
    return [[CLLocation alloc] initWithCoordinate:UrstaFakeLocationCoordinate()
                                         altitude:0
                               horizontalAccuracy:5.0
                                 verticalAccuracy:5.0
                                        timestamp:[NSDate date]];
}

#pragma mark - Manager tracking / delegate delivery

// Managers that asked for continuous updates, so a settings toggle can
// re-drive exactly those (and not managers Instagram already stopped).
// Weak: discarded managers drop out on their own.
static NSHashTable<CLLocationManager *> *UrstaFakeLocationActiveManagers(void) {
    static NSHashTable<CLLocationManager *> *managers;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        managers = [NSHashTable weakObjectsHashTable];
    });
    return managers;
}

static const void *kUrstaFakeLocationLastDeliveryKey = &kUrstaFakeLocationLastDeliveryKey;

// NSHashTable is not thread-safe and CLLocationManager start/stop can be
// called off the main thread, so every access to the active set is locked.
static void UrstaFakeLocationTrackManager(CLLocationManager *manager, BOOL active) {
    NSHashTable<CLLocationManager *> *managers = UrstaFakeLocationActiveManagers();
    @synchronized(managers) {
        if (active) {
            [managers addObject:manager];
        } else {
            [managers removeObject:manager];
        }
    }
}

// Deliver the fake fix to the manager's delegate, throttled per manager so a
// delegate that calls startUpdatingLocation from inside its own callback
// cannot spin a delivery loop. `force` bypasses the throttle for one-shot
// requestLocation calls, whose caller waits for exactly one callback and
// would otherwise hang when a delivery happened moments earlier.
static void UrstaFakeLocationDeliverToDelegate(CLLocationManager *manager, BOOL force) {
    if (!manager || !UrstaFakeLocationEnabled()) {
        return;
    }
    NSDate *lastDelivery = objc_getAssociatedObject(manager, kUrstaFakeLocationLastDeliveryKey);
    if (!force && lastDelivery && [lastDelivery timeIntervalSinceNow] > -2.0) {
        return;
    }
    objc_setAssociatedObject(manager, kUrstaFakeLocationLastDeliveryKey, [NSDate date],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    __weak CLLocationManager *weakManager = manager;
    dispatch_async(dispatch_get_main_queue(), ^{
        CLLocationManager *strongManager = weakManager;
        if (!strongManager || !UrstaFakeLocationEnabled()) {
            return;
        }
        id<CLLocationManagerDelegate> delegate = strongManager.delegate;
        CLLocation *location = UrstaFakeLocationCurrentLocation();
        @try {
            if ([delegate respondsToSelector:@selector(locationManager:didUpdateLocations:)]) {
                [delegate locationManager:strongManager didUpdateLocations:@[ location ]];
            } else if ([delegate respondsToSelector:@selector(locationManager:didUpdateToLocation:fromLocation:)]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
                [delegate locationManager:strongManager didUpdateToLocation:location fromLocation:location];
#pragma clang diagnostic pop
            }
        } @catch (__unused NSException *exception) {
            // A delegate that throws on an unexpected callback must not take
            // Instagram down with it.
        }
    });
}

static void UrstaFakeLocationPreferenceDidChange(void) {
    // Re-drive every manager that wants updates through the hook: turning on
    // (or changing preset/coordinates) delivers the fake fix, turning off
    // starts real updates again. The delivery throttle is cleared first so
    // a preset change right after a delivery is not swallowed by it.
    NSHashTable<CLLocationManager *> *active = UrstaFakeLocationActiveManagers();
    NSArray<CLLocationManager *> *managers = nil;
    @synchronized(active) {
        managers = active.allObjects;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        for (CLLocationManager *manager in managers) {
            objc_setAssociatedObject(manager, kUrstaFakeLocationLastDeliveryKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [manager startUpdatingLocation];
        }
    });
}

// Associated flag set on a manager while the start hook stops its real
// updates internally, so the stop hook does not drop it from the active
// set (it still wants updates; they are just being served the fake fix).
static const void *kUrstaFakeLocationInternalStopKey = &kUrstaFakeLocationInternalStopKey;

%group UrstaFakeLocationHooks

%hook CLLocationManager

- (CLLocation *)location {
    if (UrstaFakeLocationEnabled()) {
        return UrstaFakeLocationCurrentLocation();
    }
    return %orig;
}

- (void)startUpdatingLocation {
    UrstaFakeLocationTrackManager(self, YES);
    if (UrstaFakeLocationEnabled()) {
        // Real updates are not started, and any already running (started
        // before the feature was turned on) are stopped, so the delegate
        // only ever receives the fake fix from this manager. Significant-
        // change and visit monitoring deliver real locations through the
        // same delegate, so they are stopped too.
        objc_setAssociatedObject(self, kUrstaFakeLocationInternalStopKey, @YES,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self stopUpdatingLocation];
        [self stopMonitoringSignificantLocationChanges];
        [self stopMonitoringVisits];
        objc_setAssociatedObject(self, kUrstaFakeLocationInternalStopKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UrstaFakeLocationDeliverToDelegate(self, NO);
        return;
    }
    %orig;
}

- (void)stopUpdatingLocation {
    if (!objc_getAssociatedObject(self, kUrstaFakeLocationInternalStopKey)) {
        UrstaFakeLocationTrackManager(self, NO);
    }
    %orig;
}

- (void)requestLocation {
    if (UrstaFakeLocationEnabled()) {
        // One-shot API: answer with the fake fix only, never both, and
        // always answer (force) so the caller is not left waiting.
        UrstaFakeLocationDeliverToDelegate(self, YES);
        return;
    }
    %orig;
}

- (void)startMonitoringSignificantLocationChanges {
    UrstaFakeLocationTrackManager(self, YES);
    if (UrstaFakeLocationEnabled()) {
        UrstaFakeLocationDeliverToDelegate(self, NO);
        return;
    }
    %orig;
}

- (void)stopMonitoringSignificantLocationChanges {
    %orig;
}

- (void)startMonitoringVisits {
    UrstaFakeLocationTrackManager(self, YES);
    if (UrstaFakeLocationEnabled()) {
        UrstaFakeLocationDeliverToDelegate(self, NO);
        return;
    }
    %orig;
}

- (void)stopMonitoringVisits {
    %orig;
}

%end

%end

extern "C" void SPKInstallUrstaFakeLocationHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaFakeLocationHooks);
        [[NSNotificationCenter defaultCenter] addObserverForName:UrstaFakeLocationDidChangeNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(__unused NSNotification *note) {
                                                          UrstaFakeLocationPreferenceDidChange();
                                                      }];
    });
}
