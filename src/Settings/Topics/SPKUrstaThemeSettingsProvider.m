#import "SPKStrings.h"
#import "SPKUrstaThemeSettingsProvider.h"

#import <QuartzCore/QuartzCore.h>

#import "../../Features/Interface/UrstaTheme.h"
#import "../../Utils.h"
#import "../SPKFontPickerViewController.h"
#import "../SPKSettingsViewController.h"
#import "../SPKTopicSettingsSupport.h"
#import "SPKDataSettingsProvider.h"
#import "SPKInterfaceSettingsProvider.h"

// Dedicated Ursta Theme page, RyukGram-style layout (clean-room): live
// preview strip of five mini screens, appearance segmented control, color
// circles + custom, preset cards, then Day & Night / Per Screen / Tab Bar /
// Keyboard / Fonts / Reset rows. All actions drive the existing engine
// (presets, custom designer, per-page colors, wallpaper). Off by default;
// picking a preset/circle/wallpaper turns the theme on so it shows at once.

static void SPKUrstaThemeNotify(void) {
    [[NSNotificationCenter defaultCenter] postNotificationName:UrstaThemeDidChangeNotification object:nil];
}

static NSDictionary *SPKUrstaThemeSelectedInfo(void) {
    NSString *selected = UrstaThemeSelectedPresetID();
    for (NSDictionary *info in UrstaThemePresetInfos()) {
        if ([info[@"identifier"] isEqualToString:selected])
            return info;
    }
    return UrstaThemePresetInfos().firstObject;
}

@interface SPKUrstaThemePageViewController : UIViewController
@end

@implementation SPKUrstaThemePageViewController {
    UIScrollView *_scroll;
    UIStackView *_stack;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SPKL(@"URSTA_THEME_HEADER");
    self.view.backgroundColor = [SPKUtils SPKColor_InstagramGroupedBackground];
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_scroll];
    _stack = [[UIStackView alloc] initWithFrame:CGRectZero];
    _stack.axis = UILayoutConstraintAxisVertical;
    _stack.spacing = 18;
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:_stack];
    [NSLayoutConstraint activateConstraints:@[
        [_stack.leadingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.leadingAnchor constant:16],
        [_stack.trailingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [_stack.topAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.topAnchor constant:12],
        [_stack.bottomAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.bottomAnchor constant:-24],
        [_stack.widthAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];
    [self rebuild];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuild];
}

- (UILabel *)headerLabel:(NSString *)text {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    label.textColor = [SPKUtils SPKColor_InstagramSecondaryText];
    return label;
}

- (UIView *)cardWithSubviews:(NSArray<UIView *> *)subviews {
    UIView *card = [UIView new];
    card.backgroundColor = [SPKUtils SPKColor_InstagramSecondaryBackground];
    card.layer.cornerRadius = 20;
    UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:subviews];
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 12;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:14],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-14],
    ]];
    return card;
}

// One mini phone in the preview strip: selected gradient (or wallpaper),
// skeleton bars and a tab pill, labelled under it.
- (UIView *)previewMiniScreen:(NSString *)label {
    NSDictionary *info = SPKUrstaThemeSelectedInfo();
    UIView *phone = [UIView new];
    phone.layer.cornerRadius = 14;
    phone.clipsToBounds = YES;
    [phone.widthAnchor constraintEqualToConstant:62].active = YES;
    [phone.heightAnchor constraintEqualToConstant:112].active = YES;
    UIImage *wallpaper = UrstaThemeBackgroundImageThumbnail();
    if (wallpaper) {
        UIImageView *image = [[UIImageView alloc] initWithImage:wallpaper];
        image.contentMode = UIViewContentModeScaleAspectFill;
        image.frame = CGRectMake(0, 0, 62, 112);
        [phone addSubview:image];
    } else {
        CAGradientLayer *gradient = [CAGradientLayer layer];
        gradient.frame = CGRectMake(0, 0, 62, 112);
        gradient.colors = @[ (id)[info[@"top"] CGColor], (id)[info[@"mid"] CGColor], (id)[info[@"bottom"] CGColor] ];
        [phone.layer addSublayer:gradient];
    }
    for (NSInteger i = 0; i < 3; i++) {
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(8, 16 + i * 22, 46 - i * 10, 7)];
        bar.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:0.75];
        bar.layer.cornerRadius = 3.5;
        [phone addSubview:bar];
    }
    UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(8, 92, 46, 12)];
    pill.backgroundColor = [UIColor.whiteColor colorWithAlphaComponent:0.35];
    pill.layer.cornerRadius = 6;
    [phone addSubview:pill];

    UILabel *caption = [UILabel new];
    caption.text = label;
    caption.font = [UIFont systemFontOfSize:11];
    caption.textColor = [SPKUtils SPKColor_InstagramSecondaryText];
    caption.textAlignment = NSTextAlignmentCenter;
    UIStackView *column = [[UIStackView alloc] initWithArrangedSubviews:@[ phone, caption ]];
    column.axis = UILayoutConstraintAxisVertical;
    column.spacing = 6;
    column.alignment = UIStackViewAlignmentCenter;
    return column;
}

- (UIButton *)rowButton:(NSString *)title icon:(NSString *)symbol action:(SEL)action {
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.title = title;
    config.image = [UIImage systemImageNamed:symbol];
    config.imagePadding = 12;
    config.baseForegroundColor = [SPKUtils SPKColor_InstagramPrimaryText];
    config.contentInsets = NSDirectionalEdgeInsetsMake(10, 4, 10, 4);
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)rebuild {
    for (UIView *view in _stack.arrangedSubviews.copy) {
        [_stack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    NSDictionary *selected = SPKUrstaThemeSelectedInfo();

    // Live preview strip.
    UIStackView *strip = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self previewMiniScreen:SPKL(@"URSTA_THEME_PREVIEW_HOME")],
        [self previewMiniScreen:SPKL(@"URSTA_THEME_PREVIEW_EXPLORE")],
        [self previewMiniScreen:SPKL(@"URSTA_THEME_PREVIEW_MESSAGES")],
        [self previewMiniScreen:SPKL(@"URSTA_THEME_PREVIEW_ACTIVITY")],
        [self previewMiniScreen:SPKL(@"URSTA_THEME_PREVIEW_PROFILE")],
    ]];
    strip.axis = UILayoutConstraintAxisHorizontal;
    strip.distribution = UIStackViewDistributionEqualSpacing;
    [_stack addArrangedSubview:[self cardWithSubviews:@[ strip ]]];

    // Appearance segmented + master switch.
    UISegmentedControl *appearance = [[UISegmentedControl alloc] initWithItems:@[
        SPKL(@"URSTA_THEME_APPEARANCE_SYSTEM"), SPKL(@"URSTA_THEME_APPEARANCE_LIGHT"), SPKL(@"URSTA_THEME_APPEARANCE_DARK") ]];
    NSString *appearancePref = [SPKUtils getStringPref:@"ursta_theme_appearance"];
    appearance.selectedSegmentIndex = [appearancePref isEqualToString:@"light"] ? 1 : ([appearancePref isEqualToString:@"dark"] ? 2 : 0);
    [appearance addTarget:self action:@selector(appearanceChanged:) forControlEvents:UIControlEventValueChanged];
    UISwitch *master = [UISwitch new];
    master.on = [SPKUtils getBoolPref:kUrstaThemeEnabledKey];
    [master addTarget:self action:@selector(masterChanged:) forControlEvents:UIControlEventValueChanged];
    UILabel *masterLabel = [UILabel new];
    masterLabel.text = SPKL(@"URSTA_THEME_TITLE");
    masterLabel.textColor = [SPKUtils SPKColor_InstagramPrimaryText];
    UIStackView *masterRow = [[UIStackView alloc] initWithArrangedSubviews:@[ masterLabel, master ]];
    masterRow.axis = UILayoutConstraintAxisHorizontal;
    masterRow.distribution = UIStackViewDistributionEqualSpacing;
    [_stack addArrangedSubview:[self headerLabel:SPKL(@"URSTA_THEME_PAGE_APPEARANCE")]];
    [_stack addArrangedSubview:[self cardWithSubviews:@[ appearance, masterRow ]]];

    // Color circles + custom.
    NSMutableArray<UIView *> *circleRows = [NSMutableArray array];
    NSMutableArray<UIButton *> *circles = [NSMutableArray array];
    for (NSDictionary *info in UrstaThemePresetInfos()) {
        if ([info[@"identifier"] isEqualToString:@"custom"])
            continue;
        UIButton *circle = [UIButton buttonWithType:UIButtonTypeCustom];
        circle.backgroundColor = info[@"primary"];
        circle.layer.cornerRadius = 21;
        [circle.widthAnchor constraintEqualToConstant:42].active = YES;
        [circle.heightAnchor constraintEqualToConstant:42].active = YES;
        if ([info[@"identifier"] isEqualToString:selected[@"identifier"]]) {
            circle.layer.borderWidth = 3;
            circle.layer.borderColor = UIColor.whiteColor.CGColor;
            [circle setImage:[UIImage systemImageNamed:@"checkmark"] forState:UIControlStateNormal];
            circle.tintColor = UIColor.whiteColor;
        }
        circle.accessibilityIdentifier = info[@"identifier"];
        [circle addTarget:self action:@selector(circleTapped:) forControlEvents:UIControlEventTouchUpInside];
        [circles addObject:circle];
    }
    UIButton *custom = [UIButton buttonWithType:UIButtonTypeCustom];
    custom.backgroundColor = [SPKUtils SPKColor_InstagramTertiaryBackground];
    custom.layer.cornerRadius = 21;
    [custom.widthAnchor constraintEqualToConstant:42].active = YES;
    [custom.heightAnchor constraintEqualToConstant:42].active = YES;
    [custom setImage:[UIImage systemImageNamed:@"plus"] forState:UIControlStateNormal];
    custom.tintColor = [SPKUtils SPKColor_InstagramPrimaryText];
    [custom addTarget:self action:@selector(customTapped) forControlEvents:UIControlEventTouchUpInside];
    [circles addObject:custom];
    for (NSUInteger i = 0; i < circles.count; i += 6) {
        NSUInteger count = MIN((NSUInteger)6, circles.count - i);
        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:[circles subarrayWithRange:NSMakeRange(i, count)]];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.distribution = UIStackViewDistributionEqualSpacing;
        [circleRows addObject:row];
    }
    [_stack addArrangedSubview:[self cardWithSubviews:circleRows]];

    // Preset cards, horizontal.
    UIScrollView *cardsScroll = [UIScrollView new];
    cardsScroll.showsHorizontalScrollIndicator = NO;
    [cardsScroll.heightAnchor constraintEqualToConstant:118].active = YES;
    UIStackView *cards = [[UIStackView alloc] initWithFrame:CGRectZero];
    cards.axis = UILayoutConstraintAxisHorizontal;
    cards.spacing = 12;
    cards.translatesAutoresizingMaskIntoConstraints = NO;
    [cardsScroll addSubview:cards];
    [NSLayoutConstraint activateConstraints:@[
        [cards.leadingAnchor constraintEqualToAnchor:cardsScroll.contentLayoutGuide.leadingAnchor],
        [cards.trailingAnchor constraintEqualToAnchor:cardsScroll.contentLayoutGuide.trailingAnchor],
        [cards.topAnchor constraintEqualToAnchor:cardsScroll.contentLayoutGuide.topAnchor],
        [cards.bottomAnchor constraintEqualToAnchor:cardsScroll.contentLayoutGuide.bottomAnchor],
        [cards.heightAnchor constraintEqualToAnchor:cardsScroll.frameLayoutGuide.heightAnchor],
    ]];
    UIButton *saveCard = [self presetCardTitle:SPKL(@"URSTA_THEME_SAVE_CURRENT") info:selected identifier:@"__save"];
    [cards addArrangedSubview:saveCard];
    for (NSDictionary *info in UrstaThemePresetInfos()) {
        if ([info[@"identifier"] isEqualToString:@"custom"])
            continue; // custom is the + circle / designer rows, not a duplicate card
        [cards addArrangedSubview:[self presetCardTitle:info[@"title"] info:info identifier:info[@"identifier"]]];
    }
    [_stack addArrangedSubview:[self headerLabel:SPKL(@"URSTA_THEME_PRESETS_CARDS")]];
    [_stack addArrangedSubview:cardsScroll];

    // Rows.
    [_stack addArrangedSubview:[self cardWithSubviews:@[
        [self rowButton:SPKL(@"URSTA_THEME_DAYNIGHT") icon:@"sun.max" action:@selector(openDayNight)],
        [self rowButton:SPKL(@"URSTA_THEME_PER_SCREEN") icon:@"rectangle.3.group" action:@selector(openPerScreen)],
        [self rowButton:SPKL(@"URSTA_THEME_TABBAR") icon:@"dock.rectangle" action:@selector(openTabBar)],
        [self rowButton:SPKL(@"URSTA_THEME_KEYBOARD") icon:@"keyboard" action:@selector(openKeyboard)],
        [self rowButton:SPKL(@"URSTA_THEME_FONTS") icon:@"textformat" action:@selector(openFonts)],
        [self rowButton:SPKL(@"URSTA_THEME_BG_IMAGE_TITLE") icon:@"photo" action:@selector(openWallpaper)],
    ]]];
    UIButton *reset = [self rowButton:SPKL(@"URSTA_THEME_RESET") icon:@"arrow.counterclockwise" action:@selector(resetTapped)];
    [reset setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
    [_stack addArrangedSubview:[self cardWithSubviews:@[ reset ]]];
}

- (UIButton *)presetCardTitle:(NSString *)title info:(NSDictionary *)info identifier:(NSString *)identifier {
    UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
    card.layer.cornerRadius = 18;
    card.clipsToBounds = YES;
    [card.widthAnchor constraintEqualToConstant:104].active = YES;
    [card.heightAnchor constraintEqualToConstant:118].active = YES;
    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.frame = CGRectMake(0, 0, 104, 118);
    gradient.colors = @[ (id)[info[@"top"] CGColor], (id)[info[@"mid"] CGColor], (id)[info[@"bottom"] CGColor] ];
    [card.layer addSublayer:gradient];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(10, 86, 84, 24)];
    label.text = title;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    label.textColor = UIColor.whiteColor;
    label.adjustsFontSizeToFitWidth = YES;
    [card addSubview:label];
    if ([identifier isEqualToString:UrstaThemeSelectedPresetID()]) {
        card.layer.borderWidth = 3;
        card.layer.borderColor = UIColor.whiteColor.CGColor;
    }
    card.accessibilityIdentifier = identifier;
    [card addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
    return card;
}

- (void)appearanceChanged:(UISegmentedControl *)sender {
    NSString *value = @[ @"system", @"light", @"dark" ][sender.selectedSegmentIndex];
    SPKPreferenceSetObject(value, @"ursta_theme_appearance");
    SPKUrstaThemeNotify();
}

- (void)masterChanged:(UISwitch *)sender {
    SPKPreferenceSetObject(@(sender.on), kUrstaThemeEnabledKey);
    if (sender.on)
        SPKPreferenceSetObject(@YES, kUrstaThemeGradientKey);
    SPKUrstaThemeNotify();
}

- (void)circleTapped:(UIButton *)sender {
    UrstaThemeSelectPreset(sender.accessibilityIdentifier);
    [self rebuild];
}

- (void)cardTapped:(UIButton *)sender {
    if ([sender.accessibilityIdentifier isEqualToString:@"__save"]) {
        // Save the current selection as the day preset snapshot.
        SPKPreferenceSetObject(UrstaThemeSelectedPresetID(), @"ursta_theme_day_preset");
        return;
    }
    UrstaThemeSelectPreset(sender.accessibilityIdentifier);
    [self rebuild];
}

- (void)customTapped {
    UrstaThemePickColorForKey(@"ursta_theme_custom_top", YES);
}

- (void)pushSections:(NSArray *)sections title:(NSString *)title {
    SPKSettingsViewController *page = [[SPKSettingsViewController alloc] initWithTitle:title sections:sections reduceMargin:YES];
    [self.navigationController pushViewController:page animated:YES];
}

- (SPKSetting *)switchRow:(NSString *)titleKey key:(NSString *)key {
    SPKSetting *row = [SPKSetting switchCellWithTitle:SPKL(titleKey) defaultsKey:key];
    row.action = ^{ SPKUrstaThemeNotify(); };
    return row;
}

- (SPKSetting *)presetMenuRow:(NSString *)titleKey key:(NSString *)key {
    NSMutableArray<UIMenuElement *> *children = [NSMutableArray array];
    for (NSDictionary *info in UrstaThemePresetInfos()) {
        NSString *identifier = info[@"identifier"];
        [children addObject:[UIAction actionWithTitle:info[@"title"]
                                                image:nil
                                           identifier:nil
                                              handler:^(__kindof UIAction *action) {
                                                  SPKPreferenceSetObject(identifier, key);
                                                  SPKUrstaThemeNotify();
                                              }]];
    }
    return [SPKSetting menuCellWithTitle:SPKL(titleKey) subtitle:@"" menu:[UIMenu menuWithTitle:@"" children:children]];
}

- (NSArray *)sectionsForDayNight {
    return @[ SPKTopicSection(SPKL(@"URSTA_THEME_DAYNIGHT"), @[
        [self switchRow:@"URSTA_THEME_DAYNIGHT_AUTO" key:@"ursta_theme_daynight_auto"],
        [self presetMenuRow:@"URSTA_THEME_DAY_PRESET" key:@"ursta_theme_day_preset"],
        [self presetMenuRow:@"URSTA_THEME_NIGHT_PRESET" key:@"ursta_theme_night_preset"],
    ], nil) ];
}

- (void)openDayNight {
    [self pushSections:[self sectionsForDayNight] title:SPKL(@"URSTA_THEME_DAYNIGHT")];
}

- (NSArray *)sectionsForPerScreen {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSArray *surface in @[
             @[ @"URSTA_THEME_SURFACE_ACTIVITY", @"ursta_theme_surface_activity" ],
             @[ @"URSTA_THEME_SURFACE_COMMENTS", @"ursta_theme_surface_comments" ],
             @[ @"URSTA_THEME_SURFACE_FEED", @"ursta_theme_surface_feed" ],
             @[ @"URSTA_THEME_SURFACE_PROFILE", @"ursta_theme_surface_profile" ],
             @[ @"URSTA_THEME_SURFACE_EXPLORE", @"ursta_theme_surface_explore" ],
             @[ @"URSTA_THEME_SURFACE_REELS", @"ursta_theme_surface_reels" ],
             @[ @"URSTA_THEME_SURFACE_MESSAGES", @"ursta_theme_surface_messages" ],
         ]) {
        NSString *key = surface[1];
        SPKSetting *row = [SPKSetting buttonCellWithTitle:SPKL(surface[0]) subtitle:@""
                                                     icon:SPKSettingsSystemIcon(@"paintbrush.pointed", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                   action:^{ UrstaThemePickColorForKey(key, NO); }];
        row.accessoryTextProvider = ^NSString * { return UrstaThemeHasColorForKey(key) ? @"✓" : @""; };
        [rows addObject:row];
    }
    return @[ SPKTopicSection(SPKL(@"URSTA_THEME_PER_SCREEN"), rows, nil) ];
}

- (void)openPerScreen {
    NSMutableArray *sections = [[self sectionsForPerScreen] mutableCopy];
    SPKSetting *tabs = [SPKSetting navigationCellWithTitle:SPKL(@"URSTA_THEME_TABS_ROW") subtitle:@""
                                                      icon:SPKSettingsSystemIcon(@"dock.rectangle", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                               navSections:[SPKInterfaceSettingsProvider rootSetting].navSections];
    SPKSetting *profiles = [SPKSetting navigationCellWithTitle:SPKL(@"URSTA_THEME_PROFILES_ROW") subtitle:@""
                                                          icon:SPKSettingsSystemIcon(@"person.crop.rectangle.stack", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                   navSections:[SPKDataSettingsProvider rootSetting].navSections];
    [sections addObject:SPKTopicSection(@"", @[ tabs, profiles ], nil)];
    [self pushSections:sections title:SPKL(@"URSTA_THEME_PER_SCREEN")];
}

- (NSArray *)sectionsForTabBar {
    return @[ SPKTopicSection(SPKL(@"URSTA_THEME_TABBAR"), @[
        [self switchRow:@"URSTA_THEME_GRADIENT_TITLE" key:kUrstaThemeGradientKey],
        [self switchRow:@"URSTA_THEME_CHAT_TITLE" key:kUrstaThemeChatKey],
    ], nil) ];
}

- (void)openTabBar {
    [self pushSections:[self sectionsForTabBar] title:SPKL(@"URSTA_THEME_TABBAR")];
}

- (NSArray *)sectionsForKeyboard {
    NSMutableArray<UIMenuElement *> *children = [NSMutableArray array];
    for (NSArray *option in @[
             @[ @"URSTA_THEME_APPEARANCE_SYSTEM", @"system" ],
             @[ @"URSTA_THEME_APPEARANCE_LIGHT", @"light" ],
             @[ @"URSTA_THEME_APPEARANCE_DARK", @"dark" ],
         ]) {
        NSString *value = option[1];
        [children addObject:[UIAction actionWithTitle:SPKL(option[0]) image:nil identifier:nil
                                              handler:^(__kindof UIAction *action) {
                                                  SPKPreferenceSetObject(value, @"ursta_theme_keyboard");
                                                  SPKUrstaThemeNotify();
                                              }]];
    }
    SPKSetting *row = [SPKSetting menuCellWithTitle:SPKL(@"URSTA_THEME_KEYBOARD") subtitle:@""
                                               menu:[UIMenu menuWithTitle:@"" children:children]];
    return @[ SPKTopicSection(SPKL(@"URSTA_THEME_KEYBOARD"), @[ row ], nil) ];
}

- (void)openKeyboard {
    [self pushSections:[self sectionsForKeyboard] title:SPKL(@"URSTA_THEME_KEYBOARD")];
}

- (void)openFonts {
    [self.navigationController pushViewController:[[SPKFontPickerViewController alloc] init] animated:YES];
}

- (NSArray *)sectionsForWallpaper {
    SPKSetting *wallpaper = [SPKSetting buttonCellWithTitle:SPKL(@"URSTA_THEME_BG_IMAGE_TITLE")
                                                   subtitle:UrstaThemeHasBackgroundImage() ? SPKL(@"URSTA_THEME_BG_IMAGE_SET") : @""
                                                       icon:SPKSettingsSystemIcon(@"photo", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                     action:^{ UrstaThemePickBackgroundImage(); }];
    wallpaper.iconProvider = ^UIImage * {
        return UrstaThemeBackgroundImageThumbnail()
            ?: SPKSettingsSystemIcon(@"photo", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular);
    };
    SPKSetting *dim = [SPKSetting stepperCellWithTitle:SPKL(@"URSTA_THEME_BG_DIM_TITLE") subtitle:@""
                                                  icon:SPKSettingsSystemIcon(@"circle.lefthalf.filled", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                           defaultsKey:kUrstaThemeBackgroundDimKey min:0 max:90 step:5 label:@"%" singularLabel:@"%"];
    dim.action = ^{ SPKUrstaThemeNotify(); };
    SPKSetting *remove = [SPKSetting buttonCellWithTitle:SPKL(@"URSTA_THEME_BG_REMOVE_TITLE") subtitle:@""
                                                    icon:SPKSettingsSystemIcon(@"trash", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                  action:^{ UrstaThemeRemoveBackgroundImage(); }];
    NSMutableArray *customRows = [NSMutableArray array];
    for (NSArray *stop in @[
             @[ @"URSTA_THEME_CUSTOM_TOP", @"ursta_theme_custom_top" ],
             @[ @"URSTA_THEME_CUSTOM_MID", @"ursta_theme_custom_mid" ],
             @[ @"URSTA_THEME_CUSTOM_BOTTOM", @"ursta_theme_custom_bottom" ],
         ]) {
        NSString *key = stop[1];
        [customRows addObject:[SPKSetting buttonCellWithTitle:SPKL(stop[0]) subtitle:@""
                                                         icon:SPKSettingsSystemIcon(@"eyedropper", SPKSettingsCellIconPointSize, UIImageSymbolWeightRegular)
                                                       action:^{ UrstaThemePickColorForKey(key, YES); }]];
    }
    return @[
        SPKTopicSection(SPKL(@"URSTA_THEME_BG_HEADER"), @[ wallpaper, dim, remove ], nil),
        SPKTopicSection(SPKL(@"URSTA_THEME_CUSTOM_HEADER"), customRows, nil),
    ];
}

- (void)openWallpaper {
    [self pushSections:[self sectionsForWallpaper] title:SPKL(@"URSTA_THEME_BG_IMAGE_TITLE")];
}

// Use the same actions as the visible pages. Exclude cross-links to other
// settings trees so global search never recurses through their aliases.
- (NSArray *)themeSearchSections {
    NSMutableArray *sections = [NSMutableArray array];
    [sections addObjectsFromArray:[self sectionsForDayNight]];
    [sections addObjectsFromArray:[self sectionsForPerScreen]];
    [sections addObjectsFromArray:[self sectionsForTabBar]];
    [sections addObjectsFromArray:[self sectionsForKeyboard]];
    [sections addObjectsFromArray:[self sectionsForWallpaper]];
    return sections;
}

- (void)resetTapped {
    UrstaThemeResetCustomColors();
    UrstaThemeRemoveBackgroundImage();
    SPKPreferenceSetObject(@NO, kUrstaThemeEnabledKey);
    SPKPreferenceSetObject(@NO, kUrstaThemeGradientKey);
    SPKPreferenceSetObject(@NO, kUrstaThemeChatKey);
    SPKPreferenceSetObject(@"system", @"ursta_theme_appearance");
    SPKPreferenceSetObject(@"system", @"ursta_theme_keyboard");
    SPKPreferenceSetObject(@NO, @"ursta_theme_daynight_auto");
    SPKUrstaThemeNotify();
    [self rebuild];
}

@end

@implementation SPKUrstaThemeSettingsProvider

+ (SPKSetting *)rootSetting {
    SPKUrstaThemePageViewController *page = [SPKUrstaThemePageViewController new];
    SPKSetting *root = [SPKSetting navigationCellWithTitle:SPKL(@"URSTA_THEME_HEADER")
                                                  subtitle:@""
                                                      icon:SPKSettingsSystemIcon(@"paintpalette.fill", 24.0, UIImageSymbolWeightRegular)
                                            viewController:page];
    root.searchSectionsProvider = ^NSArray *{ return [page themeSearchSections]; };
    root.searchKeywords = @"theme themes gradient wallpaper background colors ثيم سمة خلفية ألوان";
    return root;
}

@end
