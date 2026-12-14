#import "SPKStrings.h"
#import "SPKUrstaFakeLocationSettingsProvider.h"

#import <MapKit/MapKit.h>

#import "../../Features/General/UrstaFakeLocation.h"
#import "../../Utils.h"
#import "../SPKTopicSettingsSupport.h"

// Dedicated Fake Location page, RyukGram-style layout (clean-room): enable +
// map-button toggles with subtitles, current-location card, map picker
// (tap to set), saved locations (add / tap to activate / swipe to delete),
// preset cities, and manual coordinates. All state goes through the
// UrstaFakeLocation API; the hooks self-gate on the master switch.

#pragma mark - Map picker

@interface SPKUrstaFakeLocationMapPickerViewController : UIViewController <MKMapViewDelegate>
@property (nonatomic, copy) void (^onPick)(CLLocationCoordinate2D coordinate, NSString *name);
@end

@implementation SPKUrstaFakeLocationMapPickerViewController {
    MKMapView *_mapView;
    MKPointAnnotation *_pin;
    UILabel *_coordinateLabel;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SPKL(@"URSTA_FAKE_LOCATION_PICK_ON_MAP_TITLE");
    self.view.backgroundColor = [SPKUtils SPKColor_InstagramGroupedBackground];

    _mapView = [[MKMapView alloc] initWithFrame:self.view.bounds];
    _mapView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _mapView.delegate = self;
    _mapView.showsUserLocation = NO;
    [self.view addSubview:_mapView];

    CLLocationCoordinate2D current = UrstaFakeLocationCoordinate();
    [_mapView setRegion:MKCoordinateRegionMakeWithDistance(current, 60000, 60000) animated:NO];
    [self placePinAtCoordinate:current];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                          action:@selector(handleTap:)];
    [_mapView addGestureRecognizer:tap];

    UIView *bar = [UIView new];
    bar.backgroundColor = [SPKUtils SPKColor_InstagramSecondaryBackground];
    bar.layer.cornerRadius = 20;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:bar];

    _coordinateLabel = [UILabel new];
    _coordinateLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
    _coordinateLabel.textColor = [SPKUtils SPKColor_InstagramPrimaryText];
    _coordinateLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:_coordinateLabel];

    UIButton *confirm = [UIButton buttonWithType:UIButtonTypeSystem];
    [confirm setTitle:SPKL(@"URSTA_FAKE_LOCATION_USE_THIS_LOCATION") forState:UIControlStateNormal];
    confirm.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [confirm addTarget:self action:@selector(confirmPick) forControlEvents:UIControlEventTouchUpInside];
    confirm.translatesAutoresizingMaskIntoConstraints = NO;
    [bar addSubview:confirm];

    [NSLayoutConstraint activateConstraints:@[
        [bar.leadingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor constant:16],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-16],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-16],
        [_coordinateLabel.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:16],
        [_coordinateLabel.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor],
        [confirm.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-16],
        [confirm.topAnchor constraintEqualToAnchor:bar.topAnchor constant:8],
        [confirm.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor constant:-8],
        [confirm.leadingAnchor constraintGreaterThanOrEqualToAnchor:_coordinateLabel.trailingAnchor constant:12],
    ]];
    [self updateCoordinateLabel];
}

- (void)placePinAtCoordinate:(CLLocationCoordinate2D)coordinate {
    if (!_pin) {
        _pin = [MKPointAnnotation new];
        [_mapView addAnnotation:_pin];
    }
    _pin.coordinate = coordinate;
    _pin.title = UrstaFakeLocationCurrentName();
}

- (void)updateCoordinateLabel {
    _coordinateLabel.text = [NSString stringWithFormat:@"%.5f, %.5f",
                                                       _pin.coordinate.latitude,
                                                       _pin.coordinate.longitude];
}

- (void)handleTap:(UITapGestureRecognizer *)gesture {
    CGPoint point = [gesture locationInView:_mapView];
    CLLocationCoordinate2D coordinate = [_mapView convertPoint:point toCoordinateFromView:_mapView];
    if (!CLLocationCoordinate2DIsValid(coordinate)) {
        return;
    }
    [self placePinAtCoordinate:coordinate];
    [self updateCoordinateLabel];
}

- (void)confirmPick {
    CLLocationCoordinate2D coordinate = _pin.coordinate;
    void (^onPick)(CLLocationCoordinate2D, NSString *) = self.onPick;
    CLLocation *location = [[CLLocation alloc] initWithLatitude:coordinate.latitude
                                                      longitude:coordinate.longitude];
    // Reverse-geocode for a friendly name; fall back to the Custom title so
    // the pick still applies offline.
    [[[CLGeocoder alloc] init] reverseGeocodeLocation:location
                                     completionHandler:^(NSArray<CLPlacemark *> *placemarks,
                                                         NSError *error) {
                                         NSString *name = placemarks.firstObject.locality
                                             ?: placemarks.firstObject.country
                                             ?: SPKL(@"URSTA_FAKE_LOCATION_PRESET_CUSTOM");
                                         dispatch_async(dispatch_get_main_queue(), ^{
                                             if (onPick) {
                                                 onPick(coordinate, name);
                                             }
                                         });
                                     }];
    [self.navigationController popViewControllerAnimated:YES];
}

@end

#pragma mark - Fake location page

typedef NS_ENUM(NSInteger, SPKUrstaFakeLocationSection) {
    SPKUrstaFakeLocationSectionToggles,
    SPKUrstaFakeLocationSectionCurrent,
    SPKUrstaFakeLocationSectionSaved,
    SPKUrstaFakeLocationSectionCities,
    SPKUrstaFakeLocationSectionManual,
    SPKUrstaFakeLocationSectionCount,
};

@interface SPKUrstaFakeLocationPageViewController : UITableViewController
@end

@implementation SPKUrstaFakeLocationPageViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SPKL(@"URSTA_FAKE_LOCATION_TITLE");
    self.view.backgroundColor = [SPKUtils SPKColor_InstagramGroupedBackground];
    self.tableView.backgroundColor = [SPKUtils SPKColor_InstagramGroupedBackground];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

#pragma mark Helpers

- (UITableViewCell *)cellWithTitle:(NSString *)title subtitle:(NSString *)subtitle {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
                                                   reuseIdentifier:nil];
    cell.backgroundColor = [SPKUtils SPKColor_InstagramSecondaryBackground];
    cell.textLabel.text = title;
    cell.textLabel.textColor = [SPKUtils SPKColor_InstagramPrimaryText];
    cell.detailTextLabel.text = subtitle;
    cell.detailTextLabel.textColor = [SPKUtils SPKColor_InstagramSecondaryText];
    cell.detailTextLabel.numberOfLines = 0;
    return cell;
}

- (UITableViewCell *)switchCellWithTitle:(NSString *)title
                                subtitle:(NSString *)subtitle
                                     key:(NSString *)key
                                  action:(SEL)action {
    UITableViewCell *cell = [self cellWithTitle:title subtitle:subtitle];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UISwitch *toggle = [UISwitch new];
    toggle.on = [SPKUtils getBoolPref:key];
    [toggle addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = toggle;
    return cell;
}

- (void)notifyChange {
    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaFakeLocationDidChangeNotification
                                                        object:nil];
    [self.tableView reloadData];
}

- (void)enabledSwitchChanged:(UISwitch *)sender {
    SPKPreferenceSetObject(@(sender.isOn), kUrstaFakeLocationEnabledKey);
    [self notifyChange];
}

- (void)mapButtonSwitchChanged:(UISwitch *)sender {
    SPKPreferenceSetObject(@(sender.isOn), kUrstaFakeLocationShowMapButtonKey);
    [self notifyChange];
}

- (NSString *)coordinateText:(CLLocationCoordinate2D)coordinate {
    return [NSString stringWithFormat:@"%.5f, %.5f", coordinate.latitude, coordinate.longitude];
}

- (BOOL)isActiveCoordinate:(CLLocationCoordinate2D)coordinate {
    CLLocationCoordinate2D current = UrstaFakeLocationCoordinate();
    return fabs(current.latitude - coordinate.latitude) < 0.00001 &&
           fabs(current.longitude - coordinate.longitude) < 0.00001;
}

#pragma mark Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return SPKUrstaFakeLocationSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch ((SPKUrstaFakeLocationSection)section) {
    case SPKUrstaFakeLocationSectionToggles:
        return 2;
    case SPKUrstaFakeLocationSectionCurrent:
        return 2;
    case SPKUrstaFakeLocationSectionSaved:
        return (NSInteger)UrstaFakeLocationSavedPresets().count + 1;
    case SPKUrstaFakeLocationSectionCities:
        return (NSInteger)UrstaFakeLocationPresetCities().count;
    case SPKUrstaFakeLocationSectionManual:
        return 2;
    default:
        return 0;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch ((SPKUrstaFakeLocationSection)section) {
    case SPKUrstaFakeLocationSectionCurrent:
        return SPKL(@"URSTA_FAKE_LOCATION_CURRENT_HEADER");
    case SPKUrstaFakeLocationSectionSaved:
        return SPKL(@"URSTA_FAKE_LOCATION_SAVED_HEADER");
    case SPKUrstaFakeLocationSectionCities:
        return SPKL(@"URSTA_FAKE_LOCATION_CITIES_HEADER");
    case SPKUrstaFakeLocationSectionManual:
        return SPKL(@"URSTA_FAKE_LOCATION_MANUAL_HEADER");
    default:
        return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch ((SPKUrstaFakeLocationSection)section) {
    case SPKUrstaFakeLocationSectionToggles:
        return SPKL(@"URSTA_FAKE_LOCATION_ENABLED_HELP");
    case SPKUrstaFakeLocationSectionSaved:
        return SPKL(@"URSTA_FAKE_LOCATION_SAVED_FOOTER");
    default:
        return nil;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    switch ((SPKUrstaFakeLocationSection)indexPath.section) {
    case SPKUrstaFakeLocationSectionToggles: {
        if (indexPath.row == 0) {
            return [self switchCellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_ENABLED_TITLE")
                                    subtitle:SPKL(@"URSTA_FAKE_LOCATION_ENABLED_SUBTITLE")
                                         key:kUrstaFakeLocationEnabledKey
                                      action:@selector(enabledSwitchChanged:)];
        }
        return [self switchCellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_MAP_BUTTON_TITLE")
                                subtitle:SPKL(@"URSTA_FAKE_LOCATION_MAP_BUTTON_SUBTITLE")
                                     key:kUrstaFakeLocationShowMapButtonKey
                                  action:@selector(mapButtonSwitchChanged:)];
    }
    case SPKUrstaFakeLocationSectionCurrent: {
        if (indexPath.row == 0) {
            UITableViewCell *cell = [self cellWithTitle:UrstaFakeLocationCurrentName()
                                               subtitle:[self coordinateText:UrstaFakeLocationCoordinate()]];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        UITableViewCell *cell = [self cellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_PICK_ON_MAP_TITLE")
                                           subtitle:nil];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    case SPKUrstaFakeLocationSectionSaved: {
        NSArray<NSDictionary *> *saved = UrstaFakeLocationSavedPresets();
        if (indexPath.row == (NSInteger)saved.count) {
            UITableViewCell *cell = [self cellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_ADD_SAVED_TITLE")
                                               subtitle:nil];
            cell.textLabel.textColor = [SPKUtils SPKColor_InstagramBlue];
            cell.imageView.image = [UIImage systemImageNamed:@"plus.circle.fill"];
            cell.imageView.tintColor = [SPKUtils SPKColor_InstagramBlue];
            return cell;
        }
        NSDictionary *entry = saved[(NSUInteger)indexPath.row];
        CLLocationCoordinate2D coordinate = CLLocationCoordinate2DMake([entry[@"latitude"] doubleValue],
                                                                       [entry[@"longitude"] doubleValue]);
        UITableViewCell *cell = [self cellWithTitle:entry[@"name"]
                                           subtitle:[self coordinateText:coordinate]];
        if ([self isActiveCoordinate:coordinate]) {
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
        }
        return cell;
    }
    case SPKUrstaFakeLocationSectionCities: {
        NSDictionary *city = UrstaFakeLocationPresetCities()[(NSUInteger)indexPath.row];
        CLLocationCoordinate2D coordinate = CLLocationCoordinate2DMake([city[@"latitude"] doubleValue],
                                                                       [city[@"longitude"] doubleValue]);
        UITableViewCell *cell = [self cellWithTitle:city[@"title"]
                                           subtitle:[self coordinateText:coordinate]];
        NSString *activePreset = [SPKUtils getStringPref:kUrstaFakeLocationPresetKey];
        if ([activePreset isEqualToString:city[@"identifier"]]) {
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
        }
        return cell;
    }
    case SPKUrstaFakeLocationSectionManual: {
        CLLocationCoordinate2D current = UrstaFakeLocationCoordinate();
        BOOL isLatitude = indexPath.row == 0;
        UITableViewCell *cell = [self cellWithTitle:SPKL(isLatitude ? @"URSTA_FAKE_LOCATION_LATITUDE_TITLE"
                                                                    : @"URSTA_FAKE_LOCATION_LONGITUDE_TITLE")
                                           subtitle:[NSString stringWithFormat:@"%.6f",
                                                                               isLatitude ? current.latitude
                                                                                          : current.longitude]];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    default:
        return [UITableViewCell new];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    switch ((SPKUrstaFakeLocationSection)indexPath.section) {
    case SPKUrstaFakeLocationSectionCurrent: {
        if (indexPath.row != 1) {
            return;
        }
        SPKUrstaFakeLocationMapPickerViewController *picker =
            [SPKUrstaFakeLocationMapPickerViewController new];
        __weak __typeof(self) weakSelf = self;
        picker.onPick = ^(CLLocationCoordinate2D coordinate, NSString *name) {
            UrstaFakeLocationSetCustomCoordinate(name, coordinate);
            [weakSelf.tableView reloadData];
        };
        [self.navigationController pushViewController:picker animated:YES];
        return;
    }
    case SPKUrstaFakeLocationSectionSaved: {
        NSArray<NSDictionary *> *saved = UrstaFakeLocationSavedPresets();
        if (indexPath.row == (NSInteger)saved.count) {
            [self promptAddSavedPreset];
        } else {
            UrstaFakeLocationActivateSavedPresetAtIndex((NSUInteger)indexPath.row);
            [self.tableView reloadData];
        }
        return;
    }
    case SPKUrstaFakeLocationSectionCities: {
        NSDictionary *city = UrstaFakeLocationPresetCities()[(NSUInteger)indexPath.row];
        UrstaFakeLocationActivatePreset(city[@"identifier"]);
        [self.tableView reloadData];
        return;
    }
    case SPKUrstaFakeLocationSectionManual: {
        [self promptEditCoordinateIsLatitude:indexPath.row == 0];
        return;
    }
    default:
        return;
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == SPKUrstaFakeLocationSectionSaved &&
           indexPath.row < (NSInteger)UrstaFakeLocationSavedPresets().count;
}

- (void)tableView:(UITableView *)tableView
    commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
     forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) {
        return;
    }
    UrstaFakeLocationRemoveSavedPresetAtIndex((NSUInteger)indexPath.row);
    [tableView reloadData];
}

#pragma mark Prompts

- (void)promptAddSavedPreset {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:SPKL(@"URSTA_FAKE_LOCATION_ADD_SAVED_TITLE")
                                            message:SPKL(@"URSTA_FAKE_LOCATION_ADD_SAVED_MESSAGE")
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = UrstaFakeLocationCurrentName();
        textField.placeholder = SPKL(@"URSTA_FAKE_LOCATION_NAME_PLACEHOLDER");
    }];
    __weak __typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_FAKE_LOCATION_SAVE")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
                                                NSString *name = alert.textFields.firstObject.text;
                                                UrstaFakeLocationAddSavedPreset(
                                                    name, UrstaFakeLocationCoordinate());
                                                [weakSelf.tableView reloadData];
                                            }]];
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_FAKE_LOCATION_CANCEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)promptEditCoordinateIsLatitude:(BOOL)isLatitude {
    CLLocationCoordinate2D current = UrstaFakeLocationCoordinate();
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:SPKL(isLatitude ? @"URSTA_FAKE_LOCATION_LATITUDE_TITLE"
                                                                    : @"URSTA_FAKE_LOCATION_LONGITUDE_TITLE")
                                            message:SPKL(isLatitude ? @"URSTA_FAKE_LOCATION_LATITUDE_HELP"
                                                                    : @"URSTA_FAKE_LOCATION_LONGITUDE_HELP")
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = [NSString stringWithFormat:@"%.6f",
                                                    isLatitude ? current.latitude : current.longitude];
        textField.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    }];
    __weak __typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_FAKE_LOCATION_SAVE")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
                                                double value = [alert.textFields.firstObject.text
                                                    stringByReplacingOccurrencesOfString:@","
                                                                              withString:@"."]
                                                                   .doubleValue;
                                                CLLocationCoordinate2D coordinate = current;
                                                if (isLatitude) {
                                                    coordinate.latitude = value;
                                                } else {
                                                    coordinate.longitude = value;
                                                }
                                                UrstaFakeLocationSetCustomCoordinate(
                                                    UrstaFakeLocationCurrentName(), coordinate);
                                                [weakSelf.tableView reloadData];
                                            }]];
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_FAKE_LOCATION_CANCEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

@implementation SPKUrstaFakeLocationSettingsProvider

+ (SPKSetting *)rootSetting {
    SPKSetting *root = [SPKSetting navigationCellWithTitle:SPKL(@"URSTA_FAKE_LOCATION_TITLE")
                                                  subtitle:nil
                                                      icon:SPKSettingsIcon(@"map")
                                            viewController:[SPKUrstaFakeLocationPageViewController new]];
    root.searchKeywords = @"fake location gps spoof coordinates map baghdad dubai موقع وهمي خريطة إحداثيات";
    return root;
}

@end
