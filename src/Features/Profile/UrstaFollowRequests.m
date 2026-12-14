#import "SPKStrings.h"
#import "UrstaFollowRequests.h"

#import "../../Shared/Account/SPKAccountManager.h"
#import "../../Utils.h"

static NSString *const kUrstaFollowRequestsTrackKey = @"ursta_follow_requests_track";
static const NSUInteger kUrstaFollowRequestsMaxEntries = 1000;

@implementation UrstaFollowRequestsStore

+ (BOOL)isTrackingEnabled {
    return [SPKUtils getBoolPref:kUrstaFollowRequestsTrackKey];
}

+ (NSString *)logFilePath {
    NSString *accountPK = SPKAccountManager.currentAccountPK ?: SPKAccountManager.preferenceNamespacePK;
    NSMutableString *safe = [NSMutableString string];
    for (NSUInteger i = 0; i < accountPK.length; i++) {
        unichar c = [accountPK characterAtIndex:i];
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))
            [safe appendFormat:@"%C", c];
    }
    if (safe.length == 0)
        [safe appendString:@"unknown"];

    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *directory = [[documents stringByAppendingPathComponent:@"Sparkle"]
        stringByAppendingPathComponent:@"FollowRequests"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return [directory stringByAppendingPathComponent:[safe stringByAppendingPathExtension:@"json"]];
}

/// Newest-first mutable copy.
+ (NSMutableArray<NSDictionary *> *)loadEntries {
    NSData *data = [NSData dataWithContentsOfFile:[self logFilePath]];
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

+ (void)saveEntries:(NSArray *)entries {
    NSData *data = [NSJSONSerialization dataWithJSONObject:entries ?: @[] options:0 error:nil];
    if (data.length == 0)
        return;
    [data writeToFile:[self logFilePath] atomically:YES];
}

+ (void)recordAction:(NSString *)action username:(NSString *)username {
    if (![self isTrackingEnabled] || action.length == 0)
        return;
    @synchronized(self) {
        NSMutableArray *entries = [self loadEntries];
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[@"action"] = action;
        if (username.length > 0)
            entry[@"username"] = username;
        entry[@"at"] = @([NSDate date].timeIntervalSince1970);
        [entries insertObject:entry atIndex:0];
        while (entries.count > kUrstaFollowRequestsMaxEntries)
            [entries removeLastObject];
        [self saveEntries:entries];
    }
    SPKLog(@"Profile", @"[Ursta FollowRequests] Recorded %@ for @%@", action, username ?: @"?");
}

+ (NSArray<NSDictionary *> *)entries {
    @synchronized(self) {
        return [[self loadEntries] copy];
    }
}

+ (NSUInteger)entryCount {
    @synchronized(self) {
        return [self loadEntries].count;
    }
}

+ (void)deleteEntryAtIndex:(NSUInteger)index {
    @synchronized(self) {
        NSMutableArray *entries = [self loadEntries];
        if (index >= entries.count)
            return;
        [entries removeObjectAtIndex:index];
        [self saveEntries:entries];
    }
}

+ (void)clearEntries {
    @synchronized(self) {
        [[NSFileManager defaultManager] removeItemAtPath:[self logFilePath] error:nil];
    }
}

@end

#pragma mark - Manager UI

@interface UrstaFollowRequestsViewController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, copy) NSArray<NSDictionary *> *allEntries;
@property (nonatomic, copy) NSArray<NSDictionary *> *shownEntries;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy, nullable) NSString *searchText;
@end

@implementation UrstaFollowRequestsViewController

- (instancetype)init {
    if ((self = [super init])) {
        self.title = SPKL(@"URSTA_FOLLOW_REQUESTS_TITLE");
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
    self.tableView.rowHeight = 64.0;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"entry"];
    [self.view addSubview:self.tableView];

    // Honest scope note: bulk actions need a pending-list data source this
    // build does not have; the log below is what tracking can offer today.
    UILabel *note = [UILabel new];
    note.numberOfLines = 0;
    note.font = [UIFont systemFontOfSize:13.0];
    note.textColor = [SPKUtils SPKColor_InstagramSecondaryText];
    note.text = SPKL(@"URSTA_FOLLOW_REQUESTS_SCOPE_NOTE");
    CGFloat width = MAX(self.view.bounds.size.width, 320.0);
    CGSize fitted = [note sizeThatFits:CGSizeMake(width - 32.0, CGFLOAT_MAX)];
    note.frame = CGRectMake(16.0, 10.0, width - 32.0, fitted.height);
    // Bounds at viewDidLoad may not be the final size (rotation / resize):
    // let the note track the header width instead of clipping.
    note.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, fitted.height + 20.0)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:note];
    self.tableView.tableHeaderView = header;

    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = SPKL(@"URSTA_FOLLOW_REQUESTS_SEARCH_PLACEHOLDER");
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;

    __weak typeof(self) weakSelf = self;
    UIAction *clear = [UIAction actionWithTitle:SPKL(@"URSTA_FOLLOW_REQUESTS_CLEAR_ALL_ACTION")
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
    self.allEntries = [UrstaFollowRequestsStore entries];
    [self applySearch];
}

- (void)applySearch {
    NSString *query = self.searchText.lowercaseString;
    if (query.length == 0) {
        self.shownEntries = self.allEntries;
    } else {
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *entry in self.allEntries) {
            NSString *username = [entry[@"username"] isKindOfClass:[NSString class]] ? entry[@"username"] : @"";
            if ([username.lowercaseString containsString:query])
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
        [UIAlertController alertControllerWithTitle:SPKL(@"URSTA_FOLLOW_REQUESTS_CLEAR_ALL_TITLE")
                                            message:SPKL(@"URSTA_FOLLOW_REQUESTS_CLEAR_ALL_MESSAGE")
                                     preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_CANCEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_FOLLOW_REQUESTS_CLEAR_ALL_ACTION")
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
                                                [UrstaFollowRequestsStore clearEntries];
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
    content.secondaryTextProperties.color = [SPKUtils SPKColor_InstagramSecondaryText];

    if (self.shownEntries.count == 0) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        content.text = SPKL(@"URSTA_FOLLOW_REQUESTS_EMPTY_TITLE");
        content.secondaryText = [UrstaFollowRequestsStore isTrackingEnabled]
                                    ? SPKL(@"URSTA_FOLLOW_REQUESTS_EMPTY_SUBTITLE")
                                    : SPKL(@"URSTA_FOLLOW_REQUESTS_TRACKING_OFF_SUBTITLE");
        cell.contentConfiguration = content;
        return cell;
    }

    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    NSDictionary *entry = self.shownEntries[indexPath.row];
    BOOL approved = [entry[@"action"] isEqualToString:@"approved"];
    NSString *username = [entry[@"username"] isKindOfClass:[NSString class]] ? entry[@"username"] : nil;
    content.text = username.length ? [@"@" stringByAppendingString:username]
                                   : SPKL(@"URSTA_FOLLOW_REQUESTS_UNKNOWN_USER");
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    [parts addObject:approved ? SPKL(@"URSTA_FOLLOW_REQUESTS_APPROVED_LABEL")
                              : SPKL(@"URSTA_FOLLOW_REQUESTS_DECLINED_LABEL")];
    NSTimeInterval at = [entry[@"at"] doubleValue];
    if (at > 0) {
        NSString *when = [SPKUtils spk_formattedDateTime:[NSDate dateWithTimeIntervalSince1970:at]
                                           includingYear:NO];
        if (when.length)
            [parts addObject:when];
    }
    content.secondaryText = [parts componentsJoinedByString:@" · "];
    content.image = [UIImage systemImageNamed:approved ? @"checkmark.circle.fill" : @"xmark.circle.fill"];
    content.imageProperties.tintColor = approved ? UIColor.systemGreenColor : UIColor.systemRedColor;
    cell.contentConfiguration = content;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.shownEntries.count)
        return;
    NSString *username = self.shownEntries[indexPath.row][@"username"];
    if ([username isKindOfClass:[NSString class]] && username.length > 0)
        [SPKUtils openInstagramProfileForUsername:username fromViewController:self];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.shownEntries.count || self.searchText.length > 0)
        return nil;
    __weak typeof(self) weakSelf = self;
    UIContextualAction *delete =
        [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                title:SPKL(@"URSTA_FOLLOW_REQUESTS_DELETE_ACTION")
                                              handler:^(__unused UIContextualAction *action,
                                                        __unused UIView *sourceView,
                                                        void (^completion)(BOOL)) {
                                                  [UrstaFollowRequestsStore deleteEntryAtIndex:(NSUInteger)indexPath.row];
                                                  weakSelf.allEntries = [UrstaFollowRequestsStore entries];
                                                  [weakSelf applySearch];
                                                  completion(YES);
                                              }];
    return [UISwipeActionsConfiguration configurationWithActions:@[ delete ]];
}

@end
