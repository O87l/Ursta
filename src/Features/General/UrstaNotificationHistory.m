#import "SPKStrings.h"
#import "UrstaNotificationHistory.h"

#import "../../Shared/Account/SPKAccountManager.h"
#import "../../Utils.h"

static NSString *const kUrstaNotificationHistoryEnabledKey = @"ursta_notification_history_enabled";
static const NSUInteger kUrstaNotificationHistoryMaxEntries = 1000;
// The same banner can be re-added more than once in a burst; identical
// title+body inside this window is one event, not several.
static const NSTimeInterval kUrstaNotificationHistoryDedupWindow = 120.0;

static NSString *UrstaNotificationHistoryTrimmed(NSString *value) {
    if (![value isKindOfClass:[NSString class]])
        return nil;
    NSString *trimmed = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return trimmed.length > 0 ? trimmed : nil;
}

@implementation UrstaNotificationHistoryStore

+ (BOOL)isEnabled {
    return [SPKUtils getBoolPref:kUrstaNotificationHistoryEnabledKey];
}

+ (NSString *)logFilePathForAccountPK:(NSString *)accountPK {
    NSString *pk = accountPK.length > 0 ? accountPK
                                         : (SPKAccountManager.currentAccountPK ?: SPKAccountManager.preferenceNamespacePK);
    NSMutableString *safe = [NSMutableString string];
    for (NSUInteger i = 0; i < pk.length; i++) {
        unichar c = [pk characterAtIndex:i];
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))
            [safe appendFormat:@"%C", c];
    }
    if (safe.length == 0)
        [safe appendString:@"unknown"];

    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *directory = [[documents stringByAppendingPathComponent:@"Sparkle"]
        stringByAppendingPathComponent:@"NotificationHistory"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return [directory stringByAppendingPathComponent:[safe stringByAppendingPathExtension:@"json"]];
}

/// Newest-first mutable copy.
+ (NSMutableArray<NSDictionary *> *)loadEntriesForAccountPK:(NSString *)accountPK {
    NSData *data = [NSData dataWithContentsOfFile:[self logFilePathForAccountPK:accountPK]];
    if (data.length == 0)
        return [NSMutableArray array];
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![parsed isKindOfClass:[NSArray class]])
        return [NSMutableArray array];
    NSMutableArray *result = [NSMutableArray array];
    for (id entry in (NSArray *)parsed) {
        if ([entry isKindOfClass:[NSDictionary class]])
            [result addObject:entry];
    }
    return result;
}

+ (void)saveEntries:(NSArray *)entries forAccountPK:(NSString *)accountPK {
    NSData *data = [NSJSONSerialization dataWithJSONObject:entries ?: @[] options:0 error:nil];
    if (data.length == 0)
        return;
    [data writeToFile:[self logFilePathForAccountPK:accountPK] atomically:YES];
}

+ (void)recordNotificationWithTitle:(NSString *)title
                               body:(NSString *)body
                         identifier:(NSString *)identifier
                          accountPK:(NSString *)accountPK {
    if (![self isEnabled])
        return;
    NSString *cleanTitle = UrstaNotificationHistoryTrimmed(title);
    NSString *cleanBody = UrstaNotificationHistoryTrimmed(body);
    if (cleanTitle.length == 0 && cleanBody.length == 0)
        return;
    NSString *cleanIdentifier = UrstaNotificationHistoryTrimmed(identifier);
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;

    @synchronized(self) {
        NSMutableArray *entries = [self loadEntriesForAccountPK:accountPK];
        for (NSDictionary *entry in entries) {
            if (cleanIdentifier.length > 0 && [entry[@"identifier"] isEqualToString:cleanIdentifier])
                return; // this exact push is already logged
            if (now - [entry[@"at"] doubleValue] > kUrstaNotificationHistoryDedupWindow)
                break; // newest-first: everything after this is older still
            NSString *entryTitle = UrstaNotificationHistoryTrimmed(entry[@"title"]) ?: @"";
            NSString *entryBody = UrstaNotificationHistoryTrimmed(entry[@"body"]) ?: @"";
            if ([entryTitle isEqualToString:cleanTitle ?: @""]
                && [entryBody isEqualToString:cleanBody ?: @""])
                return;
        }
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        if (cleanTitle.length > 0)
            entry[@"title"] = cleanTitle;
        if (cleanBody.length > 0)
            entry[@"body"] = cleanBody;
        if (cleanIdentifier.length > 0)
            entry[@"identifier"] = cleanIdentifier;
        entry[@"source"] = @"notification";
        entry[@"at"] = @(now);
        [entries insertObject:entry atIndex:0];
        while (entries.count > kUrstaNotificationHistoryMaxEntries)
            [entries removeLastObject];
        [self saveEntries:entries forAccountPK:accountPK];
    }
}

+ (void)recordActivityTexts:(NSArray<NSString *> *)texts {
    if (![self isEnabled] || texts.count == 0)
        return;
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    @synchronized(self) {
        NSMutableArray *entries = [self loadEntriesForAccountPK:nil];
        // Activity rows have no stable id we can read, so the text itself is
        // the identity: a row already logged (from either source) is not
        // logged again just because the tab was reopened.
        NSMutableSet<NSString *> *known = [NSMutableSet set];
        for (NSDictionary *entry in entries) {
            NSString *title = UrstaNotificationHistoryTrimmed(entry[@"title"]);
            NSString *body = UrstaNotificationHistoryTrimmed(entry[@"body"]);
            if (title.length > 0)
                [known addObject:title.lowercaseString];
            if (body.length > 0)
                [known addObject:body.lowercaseString];
        }
        BOOL changed = NO;
        // Oldest first within the batch so newest ends up on top.
        for (NSString *raw in texts.reverseObjectEnumerator) {
            NSString *text = UrstaNotificationHistoryTrimmed(raw);
            if (text.length < 3 || [known containsObject:text.lowercaseString])
                continue;
            [known addObject:text.lowercaseString];
            [entries insertObject:@{ @"body" : text, @"source" : @"activity", @"at" : @(now) } atIndex:0];
            changed = YES;
        }
        if (!changed)
            return;
        while (entries.count > kUrstaNotificationHistoryMaxEntries)
            [entries removeLastObject];
        [self saveEntries:entries forAccountPK:nil];
    }
}

+ (NSArray<NSDictionary *> *)entries {
    @synchronized(self) {
        return [[self loadEntriesForAccountPK:nil] copy];
    }
}

+ (NSUInteger)entryCount {
    @synchronized(self) {
        return [self loadEntriesForAccountPK:nil].count;
    }
}

+ (void)deleteEntryAtIndex:(NSUInteger)index {
    @synchronized(self) {
        NSMutableArray *entries = [self loadEntriesForAccountPK:nil];
        if (index >= entries.count)
            return;
        [entries removeObjectAtIndex:index];
        [self saveEntries:entries forAccountPK:nil];
    }
}

+ (void)clearEntries {
    @synchronized(self) {
        [[NSFileManager defaultManager] removeItemAtPath:[self logFilePathForAccountPK:nil] error:nil];
    }
}

@end

#pragma mark - Manager UI

@interface UrstaNotificationHistoryViewController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, copy) NSArray<NSDictionary *> *allEntries;
@property (nonatomic, copy) NSArray<NSDictionary *> *shownEntries;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy, nullable) NSString *searchText;
@end

@implementation UrstaNotificationHistoryViewController

- (instancetype)init {
    if ((self = [super init])) {
        self.title = SPKL(@"URSTA_NOTIF_HISTORY_TITLE");
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [SPKUtils SPKColor_InstagramBackground];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    self.tableView.separatorColor = [SPKUtils SPKColor_InstagramSeparator];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64.0;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"entry"];
    [self.view addSubview:self.tableView];

    UILabel *note = [UILabel new];
    note.numberOfLines = 0;
    note.font = [UIFont systemFontOfSize:13.0];
    note.textColor = [SPKUtils SPKColor_InstagramSecondaryText];
    note.text = SPKL(@"URSTA_NOTIF_HISTORY_SCOPE_NOTE");
    CGFloat width = MAX(self.view.bounds.size.width, 320.0);
    CGSize fitted = [note sizeThatFits:CGSizeMake(width - 32.0, CGFLOAT_MAX)];
    note.frame = CGRectMake(16.0, 10.0, width - 32.0, fitted.height);
    note.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, fitted.height + 20.0)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:note];
    self.tableView.tableHeaderView = header;

    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = SPKL(@"URSTA_NOTIF_HISTORY_SEARCH_PLACEHOLDER");
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;

    __weak typeof(self) weakSelf = self;
    UIAction *clear = [UIAction actionWithTitle:SPKL(@"URSTA_NOTIF_HISTORY_CLEAR_ALL_ACTION")
                                          image:[UIImage systemImageNamed:@"trash"]
                                     identifier:nil
                                        handler:^(__unused UIAction *action) {
                                            [weakSelf confirmClear];
                                        }];
    clear.attributes = UIMenuElementAttributesDestructive;
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                         menu:[UIMenu menuWithChildren:@[ clear ]]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.allEntries = [UrstaNotificationHistoryStore entries];
    [self applySearch];
}

- (void)applySearch {
    NSString *query = self.searchText.lowercaseString;
    if (query.length == 0) {
        self.shownEntries = self.allEntries;
    } else {
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *entry in self.allEntries) {
            NSString *haystack = [NSString stringWithFormat:@"%@ %@",
                                                            [entry[@"title"] isKindOfClass:[NSString class]] ? entry[@"title"] : @"",
                                                            [entry[@"body"] isKindOfClass:[NSString class]] ? entry[@"body"] : @""];
            if ([haystack.lowercaseString containsString:query])
                [out addObject:entry];
        }
        self.shownEntries = out;
    }
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchText = searchController.searchBar.text;
    [self applySearch];
}

- (void)confirmClear {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:SPKL(@"URSTA_NOTIF_HISTORY_CLEAR_ALL_TITLE")
                                            message:SPKL(@"URSTA_NOTIF_HISTORY_CLEAR_ALL_MESSAGE")
                                     preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_CANCEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_NOTIF_HISTORY_CLEAR_ALL_ACTION")
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
                                                [UrstaNotificationHistoryStore clearEntries];
                                                weakSelf.allEntries = @[];
                                                [weakSelf applySearch];
                                            }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.shownEntries.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"entry" forIndexPath:indexPath];
    cell.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.textProperties.color = [SPKUtils SPKColor_InstagramPrimaryText];
    content.textProperties.numberOfLines = 0;
    content.secondaryTextProperties.color = [SPKUtils SPKColor_InstagramSecondaryText];
    content.secondaryTextProperties.numberOfLines = 0;

    if (self.shownEntries.count == 0) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        content.text = SPKL(@"URSTA_NOTIF_HISTORY_EMPTY_TITLE");
        content.secondaryText = [UrstaNotificationHistoryStore isEnabled]
                                    ? SPKL(@"URSTA_NOTIF_HISTORY_EMPTY_SUBTITLE")
                                    : SPKL(@"URSTA_NOTIF_HISTORY_OFF_SUBTITLE");
        cell.contentConfiguration = content;
        return cell;
    }

    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    NSDictionary *entry = self.shownEntries[indexPath.row];
    NSString *title = UrstaNotificationHistoryTrimmed(entry[@"title"]);
    NSString *body = UrstaNotificationHistoryTrimmed(entry[@"body"]);
    BOOL isActivity = [entry[@"source"] isEqualToString:@"activity"];
    content.text = title.length > 0 ? title : (body ?: SPKL(@"URSTA_NOTIF_HISTORY_EMPTY_TITLE"));

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (title.length > 0 && body.length > 0)
        [parts addObject:body];
    [parts addObject:isActivity ? SPKL(@"URSTA_NOTIF_HISTORY_SOURCE_ACTIVITY")
                                : SPKL(@"URSTA_NOTIF_HISTORY_SOURCE_NOTIFICATION")];
    NSTimeInterval at = [entry[@"at"] doubleValue];
    if (at > 0) {
        NSString *when = [SPKUtils spk_formattedDateTime:[NSDate dateWithTimeIntervalSince1970:at]
                                           includingYear:NO];
        if (when.length)
            [parts addObject:when];
    }
    content.secondaryText = [parts componentsJoinedByString:@" · "];
    content.image = [UIImage systemImageNamed:isActivity ? @"heart.text.square" : @"bell"];
    content.imageProperties.tintColor = [SPKUtils SPKColor_InstagramSecondaryText];
    cell.contentConfiguration = content;
    return cell;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.shownEntries.count || self.searchText.length > 0)
        return nil;
    __weak typeof(self) weakSelf = self;
    UIContextualAction *delete =
        [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                title:SPKL(@"URSTA_NOTIF_HISTORY_DELETE_ACTION")
                                              handler:^(__unused UIContextualAction *action,
                                                        __unused UIView *sourceView,
                                                        void (^completion)(BOOL)) {
                                                  [UrstaNotificationHistoryStore deleteEntryAtIndex:(NSUInteger)indexPath.row];
                                                  weakSelf.allEntries = [UrstaNotificationHistoryStore entries];
                                                  [weakSelf applySearch];
                                                  completion(YES);
                                              }];
    return [UISwipeActionsConfiguration configurationWithActions:@[ delete ]];
}

@end
