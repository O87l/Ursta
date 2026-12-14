#import "SPKStrings.h"
#import "UrstaWatchlist.h"

#import "../../Networking/SPKInstagramAPI.h"
#import "../../Shared/Account/SPKAccountManager.h"
#import "../../Shared/UI/SPKNotificationCenter.h"
#import "../../Utils.h"

static NSString *const kUrstaWatchlistEnabledKey = @"ursta_watchlist_enabled";
static NSString *const kUrstaWatchlistNotifyKey = @"ursta_watchlist_notify";
// App-open checks are throttled: foregrounding Instagram ten times in a
// minute is one check, not ten bursts against the private API.
static const NSTimeInterval kUrstaWatchlistCheckThrottle = 15.0 * 60.0;

@interface UrstaWatchlistStore ()
+ (void)updateEntryForUsername:(NSString *)username
                       mutator:(void (^)(NSMutableDictionary *entry))mutator;
@end

static NSString *UrstaWatchlistString(id value) {
    if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0)
        return value;
    if ([value respondsToSelector:@selector(stringValue)]) {
        NSString *string = [value stringValue];
        return string.length > 0 ? string : nil;
    }
    return nil;
}

static NSString *UrstaWatchlistMediaPK(id value) {
    NSString *pk = UrstaWatchlistString(value);
    NSRange underscore = [pk rangeOfString:@"_"];
    if (underscore.location != NSNotFound)
        pk = [pk substringToIndex:underscore.location];
    return pk.length > 0 ? pk : nil;
}

@implementation UrstaWatchlistStore

+ (BOOL)isEnabled {
    return [SPKUtils getBoolPref:kUrstaWatchlistEnabledKey];
}

+ (BOOL)notifyEnabled {
    return [SPKUtils getBoolPref:kUrstaWatchlistNotifyKey];
}

+ (NSString *)storeFilePath {
    NSString *pk = SPKAccountManager.currentAccountPK ?: SPKAccountManager.preferenceNamespacePK;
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
        stringByAppendingPathComponent:@"Watchlist"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return [directory stringByAppendingPathComponent:[safe stringByAppendingPathExtension:@"json"]];
}

+ (NSMutableArray<NSDictionary *> *)loadEntries {
    NSData *data = [NSData dataWithContentsOfFile:[self storeFilePath]];
    if (data.length == 0)
        return [NSMutableArray array];
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![parsed isKindOfClass:[NSArray class]])
        return [NSMutableArray array];
    NSMutableArray *result = [NSMutableArray array];
    for (id entry in (NSArray *)parsed) {
        if ([entry isKindOfClass:[NSDictionary class]]
            && [entry[@"username"] isKindOfClass:[NSString class]]
            && [entry[@"username"] length] > 0)
            [result addObject:entry];
    }
    return result;
}

+ (void)saveEntries:(NSArray *)entries {
    NSData *data = [NSJSONSerialization dataWithJSONObject:entries ?: @[] options:0 error:nil];
    if (data.length == 0)
        return;
    [data writeToFile:[self storeFilePath] atomically:YES];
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

+ (BOOL)containsUsername:(NSString *)username {
    NSString *clean = [SPKUtils sanitizedInstagramUsername:username];
    if (clean.length == 0)
        return NO;
    for (NSDictionary *entry in [self entries]) {
        if ([entry[@"username"] caseInsensitiveCompare:clean] == NSOrderedSame)
            return YES;
    }
    return NO;
}

+ (BOOL)addUsername:(NSString *)username {
    NSString *clean = [SPKUtils sanitizedInstagramUsername:username];
    if (clean.length == 0 || [self containsUsername:clean])
        return NO;
    @synchronized(self) {
        NSMutableArray *entries = [self loadEntries];
        [entries addObject:@{
            @"username" : clean,
            @"newPostCount" : @0,
            @"newStoryCount" : @0,
            @"addedAt" : @([NSDate date].timeIntervalSince1970)
        }];
        [self saveEntries:entries];
    }
    return YES;
}

+ (void)removeUsername:(NSString *)username {
    @synchronized(self) {
        NSMutableArray *entries = [self loadEntries];
        NSIndexSet *matches = [entries indexesOfObjectsPassingTest:^BOOL(NSDictionary *entry, NSUInteger idx, BOOL *stop) {
            return [entry[@"username"] caseInsensitiveCompare:username ?: @""] == NSOrderedSame;
        }];
        if (matches.count == 0)
            return;
        [entries removeObjectsAtIndexes:matches];
        [self saveEntries:entries];
    }
}

+ (void)markSeenUsername:(NSString *)username {
    [self updateEntryForUsername:username
                         mutator:^void(NSMutableDictionary *entry) {
                             entry[@"newPostCount"] = @0;
                             entry[@"newStoryCount"] = @0;
                         }];
}

/// Read-modify-write one entry under the store lock; no-op when it is gone
/// (removed while a check was in flight).
+ (void)updateEntryForUsername:(NSString *)username
                       mutator:(void (^)(NSMutableDictionary *entry))mutator {
    @synchronized(self) {
        NSMutableArray *entries = [self loadEntries];
        for (NSUInteger i = 0; i < entries.count; i++) {
            if ([entries[i][@"username"] caseInsensitiveCompare:username ?: @""] != NSOrderedSame)
                continue;
            NSMutableDictionary *entry = [entries[i] mutableCopy];
            mutator(entry);
            entries[i] = [entry copy];
            [self saveEntries:entries];
            return;
        }
    }
}

@end

#pragma mark - Checker

@implementation UrstaWatchlistChecker

+ (void)checkAllForce:(BOOL)force completion:(void (^)(void))completion {
    NSArray<NSDictionary *> *entries = [UrstaWatchlistStore entries];
    if (entries.count == 0 || (!force && ![UrstaWatchlistStore isEnabled])) {
        if (completion)
            completion();
        return;
    }
    static BOOL checking = NO;
    static NSTimeInterval lastCheckAt = 0;
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    if (checking || (!force && now - lastCheckAt < kUrstaWatchlistCheckThrottle)) {
        if (completion)
            completion();
        return;
    }
    checking = YES;
    lastCheckAt = now;

    dispatch_group_t group = dispatch_group_create();
    for (NSDictionary *entry in entries) {
        dispatch_group_enter(group);
        [self checkEntry:entry
              completion:^{
                  dispatch_group_leave(group);
              }];
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        checking = NO;
        if (completion)
            completion();
    });
}

+ (void)checkEntry:(NSDictionary *)entry completion:(void (^)(void))completion {
    NSString *username = entry[@"username"];
    NSString *pk = UrstaWatchlistString(entry[@"pk"]);
    if (pk.length > 0) {
        [self checkEntry:entry pk:pk completion:completion];
        return;
    }
    [SPKInstagramAPI resolveUserForUsername:username
                                 completion:^(NSDictionary *user, NSError *error) {
                                     NSString *resolvedPK = UrstaWatchlistMediaPK(user[@"pk"] ?: user[@"id"]);
                                     if (resolvedPK.length == 0) {
                                         SPKLog(@"Profile", @"[Ursta Watchlist] Could not resolve @%@: %@", username, error);
                                         if (completion)
                                             completion();
                                         return;
                                     }
                                     [UrstaWatchlistStore updateEntryForUsername:username
                                                                          mutator:^void(NSMutableDictionary *stored) {
                                                                              stored[@"pk"] = resolvedPK;
                                                                              NSString *fullName = UrstaWatchlistString(user[@"full_name"] ?: user[@"fullName"]);
                                                                              if (fullName.length > 0)
                                                                                  stored[@"fullName"] = fullName;
                                                                              NSString *pic = UrstaWatchlistString(user[@"profile_pic_url"]);
                                                                              if (pic.length > 0)
                                                                                  stored[@"profilePicUrl"] = pic;
                                                                          }];
                                     [self checkEntry:entry pk:resolvedPK completion:completion];
                                 }];
}

+ (void)checkEntry:(NSDictionary *)entry pk:(NSString *)pk completion:(void (^)(void))completion {
    NSString *username = entry[@"username"];
    BOOL hasBaseline = entry[@"lastCheckedAt"] != nil;
    dispatch_group_t group = dispatch_group_create();
    __block NSNumber *mediaCount = nil;
    __block NSString *latestPostId = nil;
    __block NSArray<NSString *> *storyIds = nil;

    // Posts (count): users/<pk>/info/ is the evidenced surface.
    dispatch_group_enter(group);
    [SPKInstagramAPI sendRequestWithMethod:@"GET"
                                      path:[NSString stringWithFormat:@"users/%@/info/", pk]
                                      body:nil
                                completion:^(NSDictionary *response, NSError *error) {
                                    NSDictionary *user = [response[@"user"] isKindOfClass:[NSDictionary class]]
                                                             ? response[@"user"]
                                                             : nil;
                                    if ([user[@"media_count"] respondsToSelector:@selector(integerValue)])
                                        mediaCount = @([user[@"media_count"] integerValue]);
                                    dispatch_group_leave(group);
                                }];

    // Posts (newest id): parsed defensively; a failure just leaves the
    // media_count delta as the signal.
    dispatch_group_enter(group);
    [SPKInstagramAPI sendRequestWithMethod:@"GET"
                                      path:[NSString stringWithFormat:@"feed/user/%@/?count=1", pk]
                                      body:nil
                                completion:^(NSDictionary *response, NSError *error) {
                                    id items = response[@"items"];
                                    if ([items isKindOfClass:[NSArray class]] && [items count] > 0
                                        && [items[0] isKindOfClass:[NSDictionary class]]) {
                                        latestPostId = UrstaWatchlistMediaPK(items[0][@"pk"] ?: items[0][@"id"]);
                                    }
                                    dispatch_group_leave(group);
                                }];

    // Stories: feed/reels_media/, same shape the profile download-all uses.
    dispatch_group_enter(group);
    [SPKInstagramAPI sendRequestWithMethod:@"GET"
                                      path:[NSString stringWithFormat:@"feed/reels_media/?reel_ids=%@", pk]
                                      body:nil
                                completion:^(NSDictionary *response, NSError *error) {
                                    NSArray *items = nil;
                                    id reels = response[@"reels"];
                                    if ([reels isKindOfClass:[NSDictionary class]]) {
                                        id reel = ((NSDictionary *)reels)[pk] ?: ((NSDictionary *)reels).allValues.firstObject;
                                        if ([reel isKindOfClass:[NSDictionary class]])
                                            items = ((NSDictionary *)reel)[@"items"];
                                    }
                                    if (![items isKindOfClass:[NSArray class]]
                                        && [response[@"reel"] isKindOfClass:[NSDictionary class]])
                                        items = ((NSDictionary *)response[@"reel"])[@"items"];
                                    if (![items isKindOfClass:[NSArray class]])
                                        items = response[@"items"];
                                    if ([items isKindOfClass:[NSArray class]]) {
                                        NSMutableArray<NSString *> *ids = [NSMutableArray array];
                                        for (id item in items) {
                                            if (![item isKindOfClass:[NSDictionary class]])
                                                continue;
                                            NSString *itemId = UrstaWatchlistMediaPK(item[@"pk"] ?: item[@"id"]);
                                            if (itemId.length > 0 && ![ids containsObject:itemId])
                                                [ids addObject:itemId];
                                        }
                                        storyIds = [ids copy];
                                    }
                                    dispatch_group_leave(group);
                                }];

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        // Everything failed (offline, private, rate-limited): keep the old
        // baseline so the next successful check still compares correctly.
        if (mediaCount == nil && latestPostId == nil && storyIds == nil) {
            if (completion)
                completion();
            return;
        }

        __block NSInteger newPosts = 0;
        __block NSInteger newStories = 0;
        [UrstaWatchlistStore updateEntryForUsername:username
                                            mutator:^void(NSMutableDictionary *stored) {
                                                if (hasBaseline) {
                                                    NSInteger previousCount = [stored[@"mediaCount"] integerValue];
                                                    if (mediaCount != nil && stored[@"mediaCount"] != nil
                                                        && mediaCount.integerValue > previousCount)
                                                        newPosts = mediaCount.integerValue - previousCount;
                                                    NSString *previousPostId = UrstaWatchlistString(stored[@"latestPostId"]);
                                                    if (newPosts == 0 && latestPostId.length > 0
                                                        && previousPostId.length > 0
                                                        && ![latestPostId isEqualToString:previousPostId])
                                                        newPosts = 1;
                                                    if (storyIds != nil) {
                                                        NSArray *previousIds = [stored[@"storyIds"] isKindOfClass:[NSArray class]]
                                                                                   ? stored[@"storyIds"]
                                                                                   : @[];
                                                        NSSet *previous = [NSSet setWithArray:previousIds];
                                                        for (NSString *storyId in storyIds) {
                                                            if (![previous containsObject:storyId])
                                                                newStories++;
                                                        }
                                                    }
                                                }
                                                if (mediaCount != nil)
                                                    stored[@"mediaCount"] = mediaCount;
                                                if (latestPostId.length > 0)
                                                    stored[@"latestPostId"] = latestPostId;
                                                if (storyIds != nil)
                                                    stored[@"storyIds"] = storyIds;
                                                stored[@"lastCheckedAt"] = @([NSDate date].timeIntervalSince1970);
                                                stored[@"newPostCount"] = @([stored[@"newPostCount"] integerValue] + newPosts);
                                                stored[@"newStoryCount"] = @([stored[@"newStoryCount"] integerValue] + newStories);
                                            }];

        if ((newPosts > 0 || newStories > 0) && [UrstaWatchlistStore notifyEnabled]) {
            NSMutableArray<NSString *> *parts = [NSMutableArray array];
            if (newPosts > 0)
                [parts addObject:[NSString stringWithFormat:SPKL(@"URSTA_WATCHLIST_NEW_POSTS_FORMAT"),
                                                             (long)newPosts]];
            if (newStories > 0)
                [parts addObject:[NSString stringWithFormat:SPKL(@"URSTA_WATCHLIST_NEW_STORIES_FORMAT"),
                                                             (long)newStories]];
            SPKNotify(kSPKNotificationWatchlistUpdate,
                      [NSString stringWithFormat:@"@%@", username],
                      [parts componentsJoinedByString:@" · "],
                      @"eye",
                      SPKNotificationToneInfo);
        }
        if (completion)
            completion();
    });
}

@end

#pragma mark - Manager UI

@interface UrstaWatchlistViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<NSDictionary *> *entries;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@end

@implementation UrstaWatchlistViewController

- (instancetype)init {
    if ((self = [super init])) {
        self.title = SPKL(@"URSTA_WATCHLIST_TITLE");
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

    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self
                            action:@selector(refresh)
                  forControlEvents:UIControlEventValueChanged];
    self.tableView.refreshControl = self.refreshControl;

    UILabel *note = [UILabel new];
    note.numberOfLines = 0;
    note.font = [UIFont systemFontOfSize:13.0];
    note.textColor = [SPKUtils SPKColor_InstagramSecondaryText];
    note.text = SPKL(@"URSTA_WATCHLIST_SCOPE_NOTE");
    CGFloat width = MAX(self.view.bounds.size.width, 320.0);
    CGSize fitted = [note sizeThatFits:CGSizeMake(width - 32.0, CGFLOAT_MAX)];
    note.frame = CGRectMake(16.0, 10.0, width - 32.0, fitted.height);
    note.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, fitted.height + 20.0)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:note];
    self.tableView.tableHeaderView = header;

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                      target:self
                                                      action:@selector(addAccount)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.entries = [UrstaWatchlistStore entries];
    [self.tableView reloadData];
    // Opening the watchlist is an explicit check, throttle or not.
    [self refresh];
}

- (void)refresh {
    __weak typeof(self) weakSelf = self;
    [UrstaWatchlistChecker checkAllForce:YES
                              completion:^{
                                  [weakSelf.refreshControl endRefreshing];
                                  weakSelf.entries = [UrstaWatchlistStore entries];
                                  [weakSelf.tableView reloadData];
                              }];
}

- (void)addAccount {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:SPKL(@"URSTA_WATCHLIST_ADD_TITLE")
                                            message:SPKL(@"URSTA_WATCHLIST_ADD_MESSAGE")
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = SPKL(@"URSTA_WATCHLIST_ADD_PLACEHOLDER");
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.keyboardType = UIKeyboardTypeASCIICapable;
    }];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_CANCEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_WATCHLIST_ADD_ACTION")
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *action) {
                                                NSString *username = alert.textFields.firstObject.text;
                                                if ([UrstaWatchlistStore addUsername:username]) {
                                                    weakSelf.entries = [UrstaWatchlistStore entries];
                                                    [weakSelf.tableView reloadData];
                                                    [weakSelf refresh];
                                                }
                                            }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.entries.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"entry" forIndexPath:indexPath];
    cell.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.textProperties.color = [SPKUtils SPKColor_InstagramPrimaryText];
    content.secondaryTextProperties.color = [SPKUtils SPKColor_InstagramSecondaryText];

    if (self.entries.count == 0) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessoryType = UITableViewCellAccessoryNone;
        content.text = SPKL(@"URSTA_WATCHLIST_EMPTY_TITLE");
        content.secondaryText = SPKL(@"URSTA_WATCHLIST_EMPTY_SUBTITLE");
        cell.contentConfiguration = content;
        return cell;
    }

    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    NSDictionary *entry = self.entries[indexPath.row];
    NSString *username = entry[@"username"];
    NSString *fullName = UrstaWatchlistString(entry[@"fullName"]);
    content.text = fullName.length > 0 ? fullName : [@"@" stringByAppendingString:username];

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (fullName.length > 0)
        [parts addObject:[@"@" stringByAppendingString:username]];
    NSInteger newPosts = [entry[@"newPostCount"] integerValue];
    NSInteger newStories = [entry[@"newStoryCount"] integerValue];
    if (newPosts > 0)
        [parts addObject:[NSString stringWithFormat:SPKL(@"URSTA_WATCHLIST_NEW_POSTS_FORMAT"), (long)newPosts]];
    if (newStories > 0)
        [parts addObject:[NSString stringWithFormat:SPKL(@"URSTA_WATCHLIST_NEW_STORIES_FORMAT"), (long)newStories]];
    if (newPosts == 0 && newStories == 0) {
        NSTimeInterval checkedAt = [entry[@"lastCheckedAt"] doubleValue];
        if (checkedAt > 0) {
            NSString *when = [SPKUtils spk_formattedDateTime:[NSDate dateWithTimeIntervalSince1970:checkedAt]
                                               includingYear:NO];
            [parts addObject:[NSString stringWithFormat:SPKL(@"URSTA_WATCHLIST_LAST_CHECKED_FORMAT"),
                                                         when ?: @""]];
        } else {
            [parts addObject:SPKL(@"URSTA_WATCHLIST_NOT_CHECKED_YET")];
        }
    }
    content.secondaryText = [parts componentsJoinedByString:@" · "];
    BOOL hasNew = newPosts > 0 || newStories > 0;
    content.image = [UIImage systemImageNamed:hasNew ? @"eye.fill" : @"eye"];
    content.imageProperties.tintColor = hasNew ? [SPKUtils SPKColor_InstagramBlue]
                                               : [SPKUtils SPKColor_InstagramSecondaryText];
    cell.contentConfiguration = content;
    cell.accessoryType = hasNew ? UITableViewCellAccessoryDetailButton : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.entries.count)
        return;
    NSString *username = self.entries[indexPath.row][@"username"];
    [UrstaWatchlistStore markSeenUsername:username];
    self.entries = [UrstaWatchlistStore entries];
    [self.tableView reloadData];
    [SPKUtils openInstagramProfileForUsername:username fromViewController:self];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.entries.count)
        return nil;
    NSString *username = self.entries[indexPath.row][@"username"];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *remove =
        [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                title:SPKL(@"URSTA_WATCHLIST_REMOVE_ACTION")
                                              handler:^(__unused UIContextualAction *action,
                                                        __unused UIView *sourceView,
                                                        void (^completion)(BOOL)) {
                                                  [UrstaWatchlistStore removeUsername:username];
                                                  weakSelf.entries = [UrstaWatchlistStore entries];
                                                  [weakSelf.tableView reloadData];
                                                  completion(YES);
                                              }];
    return [UISwipeActionsConfiguration configurationWithActions:@[ remove ]];
}

@end
