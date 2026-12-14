#import "SPKStrings.h"
#import "UrstaStoriesArchiveViewController.h"

#import "../../Utils.h"
#import "../Gallery/SPKGalleryCoreDataStack.h"
#import "../Gallery/SPKGalleryFile.h"
#import "UrstaStoriesArchiveStore.h"

#pragma mark - Row model

@interface UrstaArchivedStoryRow : NSObject
@property (nonatomic, copy) NSString *mediaID;
@property (nonatomic, strong, nullable) NSDate *date;
/// -1 when the viewer count was never fetched (gallery-only row).
@property (nonatomic, assign) NSInteger totalViewers;
@property (nonatomic, assign) NSUInteger savedViewerCount;
@property (nonatomic, assign) BOOL hasArchiveEntry;
@property (nonatomic, strong, nullable) SPKGalleryFile *galleryFile;
@end

@implementation UrstaArchivedStoryRow
@end

#pragma mark - Archived viewers

@interface UrstaArchivedViewersViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
- (instancetype)initWithRow:(UrstaArchivedStoryRow *)row;
@end

@interface UrstaArchivedViewersViewController ()
@property (nonatomic, strong) UrstaArchivedStoryRow *row;
@property (nonatomic, copy) NSArray<NSDictionary *> *allViewers;
@property (nonatomic, copy) NSArray<NSDictionary *> *shownViewers;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy, nullable) NSString *searchText;
@end

@implementation UrstaArchivedViewersViewController

- (instancetype)initWithRow:(UrstaArchivedStoryRow *)row {
    if ((self = [super init])) {
        _row = row;
        self.title = SPKL(@"URSTA_STORIES_ARCHIVE_VIEWERS_TITLE");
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
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"viewer"];
    [self.view addSubview:self.tableView];

    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.searchResultsUpdater = self;
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchBar.placeholder = SPKL(@"URSTA_STORIES_ARCHIVE_SEARCH_VIEWERS_PLACEHOLDER");
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                      target:self
                                                      action:@selector(refreshTapped)];

    [self reloadViewers];
}

- (void)reloadViewers {
    NSDictionary *entry = [UrstaStoriesArchiveStore archivedStoryForMediaID:self.row.mediaID];
    id viewers = entry[@"viewers"];
    // Viewer saving off means identities are not kept/shown, even if an
    // older archive file still contains some.
    self.allViewers = ([UrstaStoriesArchiveStore savesViewers] &&
                       [viewers isKindOfClass:[NSArray class]])
                          ? viewers
                          : @[];
    [self applySearch];
}

- (void)applySearch {
    NSString *query = self.searchText.lowercaseString;
    if (query.length == 0) {
        self.shownViewers = self.allViewers;
    } else {
        NSMutableArray *out = [NSMutableArray array];
        for (NSDictionary *viewer in self.allViewers) {
            NSString *haystack = [NSString stringWithFormat:@"%@ %@",
                                                            viewer[@"username"] ?: @"",
                                                            viewer[@"fullName"] ?: @""]
                                     .lowercaseString;
            if ([haystack containsString:query])
                [out addObject:viewer];
        }
        self.shownViewers = out;
    }
    [self.tableView reloadData];
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchText = searchController.searchBar.text;
    [self applySearch];
}

- (void)refreshTapped {
    if (![UrstaStoriesArchiveStore isEnabled]) {
        [self showMessage:SPKL(@"URSTA_STORIES_ARCHIVE_DISABLED_MESSAGE")];
        return;
    }
    self.navigationItem.rightBarButtonItem.enabled = NO;
    __weak typeof(self) weakSelf = self;
    [UrstaStoriesArchiveStore refreshViewersForMediaID:self.row.mediaID
        force:YES
        completion:^(BOOL fetched, NSError *error) {
            typeof(self) self = weakSelf;
            if (!self)
                return;
            self.navigationItem.rightBarButtonItem.enabled = YES;
            [self reloadViewers];
            if (!fetched && error)
                [self showMessage:SPKL(@"URSTA_STORIES_ARCHIVE_REFRESH_FAILED_MESSAGE")];
        }];
}

- (void)showMessage:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_OK")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.shownViewers.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"viewer" forIndexPath:indexPath];
    cell.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.textProperties.color = [SPKUtils SPKColor_InstagramPrimaryText];
    content.secondaryTextProperties.color = [SPKUtils SPKColor_InstagramSecondaryText];

    if (self.shownViewers.count == 0) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        content.text = SPKL(@"URSTA_STORIES_ARCHIVE_NO_VIEWERS_TITLE");
        content.secondaryText = [UrstaStoriesArchiveStore savesViewers]
                                    ? SPKL(@"URSTA_STORIES_ARCHIVE_NO_VIEWERS_SUBTITLE")
                                    : SPKL(@"URSTA_STORIES_ARCHIVE_VIEWERS_NOT_SAVED_SUBTITLE");
        cell.contentConfiguration = content;
        return cell;
    }

    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    NSDictionary *viewer = self.shownViewers[indexPath.row];
    NSString *username = [viewer[@"username"] isKindOfClass:[NSString class]] ? viewer[@"username"] : nil;
    NSString *fullName = [viewer[@"fullName"] isKindOfClass:[NSString class]] ? viewer[@"fullName"] : nil;
    content.text = username.length ? [@"@" stringByAppendingString:username]
                                   : SPKL(@"URSTA_STORIES_ARCHIVE_UNKNOWN_VIEWER");
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (fullName.length)
        [parts addObject:fullName];
    if ([viewer[@"liked"] boolValue])
        [parts addObject:SPKL(@"URSTA_STORIES_ARCHIVE_LIKED_LABEL")];
    NSTimeInterval firstSeen = [viewer[@"firstSeenAt"] doubleValue];
    if (firstSeen > 0) {
        NSString *when = [SPKUtils spk_formattedDateTime:[NSDate dateWithTimeIntervalSince1970:firstSeen]
                                           includingYear:NO];
        if (when.length)
            [parts addObject:[NSString stringWithFormat:SPKL(@"URSTA_STORIES_ARCHIVE_FIRST_SEEN_FORMAT"), when]];
    }
    content.secondaryText = [parts componentsJoinedByString:@" · "];
    cell.contentConfiguration = content;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.shownViewers.count)
        return;
    NSDictionary *viewer = self.shownViewers[indexPath.row];
    NSString *pk = [viewer[@"pk"] isKindOfClass:[NSString class]] ? viewer[@"pk"] : nil;
    NSString *username = [viewer[@"username"] isKindOfClass:[NSString class]] ? viewer[@"username"] : nil;
    if (pk.length || username.length)
        [SPKUtils openInstagramProfileForUser:nil pk:pk username:username fromViewController:self];
}

@end

#pragma mark - Archive list

@interface UrstaStoriesArchiveViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSArray<UrstaArchivedStoryRow *> *rows;
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation UrstaStoriesArchiveViewController

- (instancetype)init {
    if ((self = [super init])) {
        self.title = SPKL(@"URSTA_STORIES_ARCHIVE_TITLE");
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
    self.tableView.rowHeight = 76.0;
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"story"];
    [self.view addSubview:self.tableView];

    __weak typeof(self) weakSelf = self;
    UIAction *clear = [UIAction actionWithTitle:SPKL(@"URSTA_STORIES_ARCHIVE_CLEAR_ALL_ACTION")
                                          image:[UIImage systemImageNamed:@"trash"]
                                     identifier:nil
                                        handler:^(__unused UIAction *action) {
                                            [weakSelf confirmClearArchive];
                                        }];
    clear.attributes = UIMenuElementAttributesDestructive;
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
                                         menu:[UIMenu menuWithChildren:@[ clear ]]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadRows];
}

/// Archived entries merged with own-story media already in the Gallery
/// (source = Stories, attributed to the current account), keyed by media pk.
- (void)reloadRows {
    NSMutableDictionary<NSString *, UrstaArchivedStoryRow *> *byMediaID = [NSMutableDictionary dictionary];

    for (NSDictionary *entry in [UrstaStoriesArchiveStore archivedStories]) {
        NSString *mediaID = [entry[@"mediaID"] isKindOfClass:[NSString class]] ? entry[@"mediaID"] : nil;
        if (mediaID.length == 0)
            continue;
        UrstaArchivedStoryRow *row = [UrstaArchivedStoryRow new];
        row.mediaID = mediaID;
        row.hasArchiveEntry = YES;
        row.totalViewers = [entry[@"totalViewers"] integerValue];
        id viewers = entry[@"viewers"];
        row.savedViewerCount = [viewers isKindOfClass:[NSArray class]] ? ((NSArray *)viewers).count : 0;
        NSTimeInterval first = [entry[@"firstArchivedAt"] doubleValue];
        row.date = first > 0 ? [NSDate dateWithTimeIntervalSince1970:first] : nil;
        byMediaID[mediaID] = row;
    }

    NSString *currentPK = [SPKUtils currentUserPK];
    NSString *currentUsername = [SPKUtils currentUserIdentity][@"username"];
    if (currentPK.length || currentUsername.length) {
        NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:@"SPKGalleryFile"];
        // Scope the fetch to the current account in the predicate instead
        // of loading every account's story files and filtering in memory.
        NSMutableArray<NSPredicate *> *ownPredicates = [NSMutableArray array];
        if (currentPK.length)
            [ownPredicates addObject:[NSPredicate predicateWithFormat:@"sourceUserPK == %@", currentPK]];
        if (currentUsername.length)
            // LIKE[c] is the case-insensitive form Core Data's SQLite store
            // supports; "_" in a username acts as a wildcard, so this may
            // fetch a few extra rows — the exact own-check below filters.
            [ownPredicates addObject:[NSPredicate predicateWithFormat:@"sourceUsername LIKE[c] %@", currentUsername]];
        request.predicate = [NSCompoundPredicate andPredicateWithSubpredicates:@[
            [NSPredicate predicateWithFormat:@"source == %d", (int)SPKGallerySourceStories],
            [NSCompoundPredicate orPredicateWithSubpredicates:ownPredicates],
        ]];
        request.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"dateAdded" ascending:NO] ];
        NSArray<SPKGalleryFile *> *files =
            [[SPKGalleryCoreDataStack shared].viewContext executeFetchRequest:request error:nil] ?: @[];
        for (SPKGalleryFile *file in files) {
            BOOL own = (currentPK.length && [file.sourceUserPK isEqualToString:currentPK]) ||
                       (currentUsername.length && [file.sourceUsername caseInsensitiveCompare:currentUsername] == NSOrderedSame);
            if (!own)
                continue;
            NSString *mediaID = [file.sourceMediaPK componentsSeparatedByString:@"_"].firstObject;
            if (mediaID.length == 0)
                continue;
            UrstaArchivedStoryRow *row = byMediaID[mediaID];
            if (!row) {
                row = [UrstaArchivedStoryRow new];
                row.mediaID = mediaID;
                row.totalViewers = -1;
                byMediaID[mediaID] = row;
            }
            if (!row.galleryFile) {
                row.galleryFile = file;
                // The gallery save date is the closest thing to the story's
                // own date we have; prefer it over the first-archive fetch
                // date. Files arrive newest-first, so only the first file
                // for a story sets the date — later (older) duplicates must
                // not overwrite it.
                if (file.dateAdded)
                    row.date = file.dateAdded;
            }
        }
    }

    self.rows = [byMediaID.allValues sortedArrayUsingComparator:^NSComparisonResult(UrstaArchivedStoryRow *a, UrstaArchivedStoryRow *b) {
        return [b.date ?: [NSDate distantPast] compare:a.date ?: [NSDate distantPast]];
    }];
    [self.tableView reloadData];
}

- (void)confirmClearArchive {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:SPKL(@"URSTA_STORIES_ARCHIVE_CLEAR_ALL_TITLE")
                                            message:SPKL(@"URSTA_STORIES_ARCHIVE_CLEAR_ALL_MESSAGE")
                                     preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_CANCEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_STORIES_ARCHIVE_CLEAR_ALL_ACTION")
                                              style:UIAlertActionStyleDestructive
                                            handler:^(__unused UIAlertAction *action) {
                                                [UrstaStoriesArchiveStore clearArchive];
                                                [weakSelf reloadRows];
                                            }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return MAX((NSInteger)self.rows.count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"story" forIndexPath:indexPath];
    cell.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    cell.accessoryType = UITableViewCellAccessoryNone;
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.textProperties.color = [SPKUtils SPKColor_InstagramPrimaryText];
    content.secondaryTextProperties.color = [SPKUtils SPKColor_InstagramSecondaryText];
    content.imageProperties.maximumSize = CGSizeMake(45.0, 60.0);
    content.imageProperties.cornerRadius = 6.0;

    if (self.rows.count == 0) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        content.text = SPKL(@"URSTA_STORIES_ARCHIVE_EMPTY_TITLE");
        content.secondaryText = [UrstaStoriesArchiveStore isEnabled]
                                    ? SPKL(@"URSTA_STORIES_ARCHIVE_EMPTY_SUBTITLE")
                                    : SPKL(@"URSTA_STORIES_ARCHIVE_DISABLED_SUBTITLE");
        cell.contentConfiguration = content;
        return cell;
    }

    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    UrstaArchivedStoryRow *row = self.rows[indexPath.row];
    content.text = row.date ? ([SPKUtils spk_formattedDateTime:row.date includingYear:NO] ?: row.mediaID)
                            : row.mediaID;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (row.totalViewers >= 0)
        [parts addObject:[NSString stringWithFormat:SPKL(@"URSTA_STORIES_ARCHIVE_VIEWERS_COUNT_FORMAT"),
                                                    (long)row.totalViewers]];
    else
        [parts addObject:SPKL(@"URSTA_STORIES_ARCHIVE_VIEWERS_UNKNOWN_LABEL")];
    if (row.hasArchiveEntry && [UrstaStoriesArchiveStore savesViewers])
        [parts addObject:[NSString stringWithFormat:SPKL(@"URSTA_STORIES_ARCHIVE_SAVED_VIEWERS_FORMAT"),
                                                    (unsigned long)row.savedViewerCount]];
    if (row.galleryFile)
        [parts addObject:SPKL(@"URSTA_STORIES_ARCHIVE_IN_GALLERY_LABEL")];
    content.secondaryText = [parts componentsJoinedByString:@" · "];
    content.image = [UIImage systemImageNamed:@"photo"];
    cell.contentConfiguration = content;

    if (row.galleryFile) {
        NSString *mediaID = row.mediaID;
        __weak UITableViewCell *weakCell = cell;
        __weak typeof(self) weakSelf = self;
        [SPKGalleryFile loadThumbnailAsyncForFile:row.galleryFile
                                       completion:^(UIImage *thumbnail) {
                                           UITableViewCell *strongCell = weakCell;
                                           typeof(self) strongSelf = weakSelf;
                                           if (!thumbnail || !strongCell || !strongSelf)
                                               return;
                                           // Guard against cell reuse for another row.
                                           NSIndexPath *current = [tableView indexPathForCell:strongCell];
                                           if (!current || current.row >= (NSInteger)strongSelf.rows.count ||
                                               ![strongSelf.rows[current.row].mediaID isEqualToString:mediaID])
                                               return;
                                           UIListContentConfiguration *updated =
                                               (UIListContentConfiguration *)strongCell.contentConfiguration;
                                           updated.image = thumbnail;
                                           strongCell.contentConfiguration = updated;
                                       }];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.rows.count)
        return;
    UrstaArchivedViewersViewController *vc =
        [[UrstaArchivedViewersViewController alloc] initWithRow:self.rows[indexPath.row]];
    [self.navigationController pushViewController:vc animated:YES];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.rows.count || !self.rows[indexPath.row].hasArchiveEntry)
        return nil;
    // Capture the media id now: rows can change before the handler runs,
    // and indexing them then could delete the wrong story or crash.
    NSString *mediaID = self.rows[indexPath.row].mediaID;
    __weak typeof(self) weakSelf = self;
    UIContextualAction *delete =
        [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                title:SPKL(@"URSTA_STORIES_ARCHIVE_DELETE_ACTION")
                                              handler:^(__unused UIContextualAction *action,
                                                        __unused UIView *sourceView,
                                                        void (^completion)(BOOL)) {
                                                  [UrstaStoriesArchiveStore
                                                      deleteArchivedStoryForMediaID:mediaID];
                                                  [weakSelf reloadRows];
                                                  completion(YES);
                                              }];
    return [UISwipeActionsConfiguration configurationWithActions:@[ delete ]];
}

@end
