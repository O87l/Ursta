#import "SPKStrings.h"
#import "UrstaPerChatSettings.h"

#import "../../Shared/Messages/SPKDirectSeenContext.h"
#import "../../Utils.h"
#import "UrstaMessagesInbox.h"

NSString *const kUrstaPerChatSettingsKey = @"ursta_per_chat_settings";

NSString *const kUrstaPerChatInherit = @"inherit";
NSString *const kUrstaPerChatGhostOn = @"on";
NSString *const kUrstaPerChatGhostOff = @"off";
NSString *const kUrstaPerChatTypingHide = @"hide";
NSString *const kUrstaPerChatTypingShow = @"show";
NSString *const kUrstaPerChatSeenManual = @"manual";
NSString *const kUrstaPerChatSeenAuto = @"auto";

NSString *const kUrstaPerChatGhostField = @"ghost";
NSString *const kUrstaPerChatTypingField = @"typing";
NSString *const kUrstaPerChatSeenField = @"seen";

static BOOL UrstaPerChatValueIsOverride(NSString *value) {
    return [value isKindOfClass:[NSString class]] && value.length > 0
           && ![value isEqualToString:kUrstaPerChatInherit];
}

// Seen/typing decisions ask for entries on hot paths, so the parsed
// dictionary is cached and only rebuilt when the effective (per-account)
// key changes or this store writes. A settings import that rewrites the
// preference behind the store's back is picked up on next launch.
static NSDictionary<NSString *, NSDictionary *> *UrstaPerChatCachedEntries;
static NSString *UrstaPerChatCachedKey;

@implementation UrstaPerChatSettingsStore

+ (NSDictionary<NSString *, NSDictionary *> *)allEntries {
    NSString *effectiveKey = SPKEffectivePreferenceKey(kUrstaPerChatSettingsKey);
    @synchronized(self) {
        if (UrstaPerChatCachedEntries != nil
            && [UrstaPerChatCachedKey isEqualToString:effectiveKey])
            return UrstaPerChatCachedEntries;
        id raw = SPKPreferenceObjectForKey(kUrstaPerChatSettingsKey);
        NSMutableDictionary *result = [NSMutableDictionary dictionary];
        if ([raw isKindOfClass:[NSDictionary class]]) {
            for (id key in (NSDictionary *)raw) {
                id entry = ((NSDictionary *)raw)[key];
                if ([key isKindOfClass:[NSString class]] && [(NSString *)key length] > 0
                    && [entry isKindOfClass:[NSDictionary class]])
                    result[key] = entry;
            }
        }
        UrstaPerChatCachedEntries = [result copy];
        UrstaPerChatCachedKey = [effectiveKey copy];
        return UrstaPerChatCachedEntries;
    }
}

+ (void)saveAllEntries:(NSDictionary *)all {
    SPKPreferenceSetObject(all, kUrstaPerChatSettingsKey);
    @synchronized(self) {
        UrstaPerChatCachedEntries = [all copy];
        UrstaPerChatCachedKey = [SPKEffectivePreferenceKey(kUrstaPerChatSettingsKey) copy];
    }
}

+ (NSUInteger)entryCount {
    return [self allEntries].count;
}

+ (NSDictionary *)entryForThreadId:(NSString *)threadId {
    if (![threadId isKindOfClass:[NSString class]] || threadId.length == 0)
        return nil;
    return [self allEntries][threadId];
}

+ (void)setValue:(NSString *)value
        forField:(NSString *)field
        threadId:(NSString *)threadId
        snapshot:(NSDictionary *)snapshot {
    if (![threadId isKindOfClass:[NSString class]] || threadId.length == 0 ||
        ![field isKindOfClass:[NSString class]] || field.length == 0)
        return;
    NSMutableDictionary *all = [[self allEntries] mutableCopy];
    NSMutableDictionary *entry = [all[threadId] mutableCopy] ?: [NSMutableDictionary dictionary];
    // Refresh the render snapshot whenever the caller has a fresher one.
    if ([snapshot isKindOfClass:[NSDictionary class]]) {
        for (NSString *key in @[ @"threadName", @"isGroup", @"users", @"groupPhotoUrl" ]) {
            if (snapshot[key] != nil)
                entry[key] = snapshot[key];
        }
    }
    if (UrstaPerChatValueIsOverride(value))
        entry[field] = value;
    else
        [entry removeObjectForKey:field];

    BOOL hasOverride = UrstaPerChatValueIsOverride(entry[kUrstaPerChatGhostField])
                       || UrstaPerChatValueIsOverride(entry[kUrstaPerChatTypingField])
                       || UrstaPerChatValueIsOverride(entry[kUrstaPerChatSeenField]);
    if (hasOverride)
        all[threadId] = [entry copy];
    else
        [all removeObjectForKey:threadId];
    [self saveAllEntries:[all copy]];
}

+ (void)removeEntryForThreadId:(NSString *)threadId {
    if (![threadId isKindOfClass:[NSString class]] || threadId.length == 0)
        return;
    NSMutableDictionary *all = [[self allEntries] mutableCopy];
    if (all[threadId] == nil)
        return;
    [all removeObjectForKey:threadId];
    [self saveAllEntries:[all copy]];
}

// Stored/imported entries are untrusted JSON: a non-string value (number,
// bool) would crash isEqualToString: with an unrecognized selector on the
// seen/typing hot paths. Only strings count as overrides.
static NSString *UrstaPerChatStringValue(id value) {
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

+ (BOOL)hasSeenOverride {
    for (NSDictionary *entry in [self allEntries].allValues) {
        if ([UrstaPerChatStringValue(entry[kUrstaPerChatSeenField]) isEqualToString:kUrstaPerChatSeenManual]
            || [UrstaPerChatStringValue(entry[kUrstaPerChatGhostField]) isEqualToString:kUrstaPerChatGhostOn])
            return YES;
    }
    return NO;
}

+ (BOOL)typingHiddenForThreadId:(NSString *)threadId {
    NSDictionary *entry = [self entryForThreadId:threadId];
    NSString *typing = UrstaPerChatStringValue(entry[kUrstaPerChatTypingField]);
    if ([typing isEqualToString:kUrstaPerChatTypingHide])
        return YES;
    if ([typing isEqualToString:kUrstaPerChatTypingShow])
        return NO;
    NSString *ghost = UrstaPerChatStringValue(entry[kUrstaPerChatGhostField]);
    if ([ghost isEqualToString:kUrstaPerChatGhostOn])
        return YES;
    if ([ghost isEqualToString:kUrstaPerChatGhostOff])
        return NO;
    return [SPKUtils getBoolPref:@"msgs_disable_typing"];
}

+ (NSNumber *)manualSeenOverrideForThreadId:(NSString *)threadId {
    NSDictionary *entry = [self entryForThreadId:threadId];
    NSString *seen = UrstaPerChatStringValue(entry[kUrstaPerChatSeenField]);
    if ([seen isEqualToString:kUrstaPerChatSeenManual])
        return @YES;
    if ([seen isEqualToString:kUrstaPerChatSeenAuto])
        return @NO;
    NSString *ghost = UrstaPerChatStringValue(entry[kUrstaPerChatGhostField]);
    if ([ghost isEqualToString:kUrstaPerChatGhostOn])
        return @YES;
    if ([ghost isEqualToString:kUrstaPerChatGhostOff])
        return @NO;
    return nil;
}

@end

#pragma mark - Shared rendering

static NSString *UrstaPerChatSummaryForEntry(NSDictionary *entry) {
    if (![entry isKindOfClass:[NSDictionary class]])
        return SPKL(@"URSTA_PER_CHAT_SUMMARY_INHERIT");
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *ghost = UrstaPerChatStringValue(entry[kUrstaPerChatGhostField]);
    if ([ghost isEqualToString:kUrstaPerChatGhostOn])
        [parts addObject:SPKL(@"URSTA_PER_CHAT_GHOST_ON_LABEL")];
    else if ([ghost isEqualToString:kUrstaPerChatGhostOff])
        [parts addObject:SPKL(@"URSTA_PER_CHAT_GHOST_OFF_LABEL")];
    NSString *typing = UrstaPerChatStringValue(entry[kUrstaPerChatTypingField]);
    if ([typing isEqualToString:kUrstaPerChatTypingHide])
        [parts addObject:SPKL(@"URSTA_PER_CHAT_TYPING_HIDE_LABEL")];
    else if ([typing isEqualToString:kUrstaPerChatTypingShow])
        [parts addObject:SPKL(@"URSTA_PER_CHAT_TYPING_SHOW_LABEL")];
    NSString *seen = UrstaPerChatStringValue(entry[kUrstaPerChatSeenField]);
    if ([seen isEqualToString:kUrstaPerChatSeenManual])
        [parts addObject:SPKL(@"URSTA_PER_CHAT_SEEN_MANUAL_LABEL")];
    else if ([seen isEqualToString:kUrstaPerChatSeenAuto])
        [parts addObject:SPKL(@"URSTA_PER_CHAT_SEEN_AUTO_LABEL")];
    return parts.count > 0 ? [parts componentsJoinedByString:@" · "]
                           : SPKL(@"URSTA_PER_CHAT_SUMMARY_INHERIT");
}

static void UrstaPerChatConfigureCell(UITableViewCell *cell, NSDictionary *entry, BOOL overridden) {
    cell.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.textProperties.color = [SPKUtils SPKColor_InstagramPrimaryText];
    content.secondaryTextProperties.color = [SPKUtils SPKColor_InstagramSecondaryText];
    NSString *name = SPKDirectDisplayNameForThreadEntry(entry);
    content.text = name.length > 0 ? name : SPKL(@"URSTA_PER_CHAT_UNKNOWN_CHAT");
    NSString *summary = UrstaPerChatSummaryForEntry(overridden ? entry : nil);
    NSString *participants = SPKDirectParticipantSubtitleForThreadEntry(entry);
    content.secondaryText = participants.length > 0
                                ? [NSString stringWithFormat:@"%@ · %@", summary, participants]
                                : summary;
    id isGroupValue = entry[@"isGroup"];
    content.image = [UIImage systemImageNamed:([isGroupValue respondsToSelector:@selector(boolValue)] && [isGroupValue boolValue]) ? @"person.3" : @"person.crop.circle"];
    content.imageProperties.tintColor = [SPKUtils SPKColor_InstagramSecondaryText];
    cell.contentConfiguration = content;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
}

#pragma mark - List UI

@interface UrstaPerChatSettingsViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
// Sections: 0 = overridden chats, 1 = other known chats (candidates).
@property (nonatomic, copy) NSArray<NSDictionary *> *overridden;
@property (nonatomic, copy) NSArray<NSDictionary *> *candidates;
@end

@implementation UrstaPerChatSettingsViewController

- (instancetype)init {
    if ((self = [super init])) {
        self.title = SPKL(@"URSTA_PER_CHAT_TITLE");
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [SPKUtils SPKColor_InstagramGroupedBackground];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"chat"];
    [self.view addSubview:self.tableView];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reload];
}

- (void)reload {
    NSDictionary<NSString *, NSDictionary *> *all = [UrstaPerChatSettingsStore allEntries];
    NSMutableDictionary<NSString *, NSDictionary *> *known = [NSMutableDictionary dictionary];

    // Candidate chats come from lists the user already curated, plus the
    // chat that is open right now — there is no safe inbox-wide thread
    // enumeration to offer every chat here.
    NSMutableArray<NSDictionary *> *sources = [NSMutableArray array];
    [sources addObjectsFromArray:SPKDirectManualSeenThreadList(YES)];
    [sources addObjectsFromArray:SPKDirectManualSeenThreadList(NO)];
    [sources addObjectsFromArray:UrstaMsgHiddenChatList()];
    NSDictionary *active = SPKDirectThreadEntryFromContext(SPKDirectActiveThreadContext());
    if (active != nil)
        [sources addObject:active];
    for (NSDictionary *entry in sources) {
        NSString *threadId = [entry[@"threadId"] isKindOfClass:[NSString class]] ? entry[@"threadId"] : nil;
        if (threadId.length > 0 && known[threadId] == nil)
            known[threadId] = entry;
    }

    NSMutableArray<NSDictionary *> *overridden = [NSMutableArray array];
    for (NSString *threadId in all) {
        NSMutableDictionary *entry = [all[threadId] mutableCopy];
        entry[@"threadId"] = threadId;
        // Prefer the freshest snapshot for rendering.
        for (NSString *key in @[ @"threadName", @"isGroup", @"users", @"groupPhotoUrl" ]) {
            if (known[threadId][key] != nil)
                entry[key] = known[threadId][key];
        }
        [overridden addObject:entry];
        [known removeObjectForKey:threadId];
    }
    NSComparator byName = ^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSString *nameA = SPKDirectDisplayNameForThreadEntry(a) ?: @"";
        NSString *nameB = SPKDirectDisplayNameForThreadEntry(b) ?: @"";
        return [nameA localizedCaseInsensitiveCompare:nameB];
    };
    self.overridden = [overridden sortedArrayUsingComparator:byName];
    self.candidates = [known.allValues sortedArrayUsingComparator:byName];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? SPKL(@"URSTA_PER_CHAT_OVERRIDDEN_HEADER")
                        : SPKL(@"URSTA_PER_CHAT_KNOWN_CHATS_HEADER");
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 1 ? SPKL(@"URSTA_PER_CHAT_KNOWN_CHATS_FOOTER") : nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    NSUInteger count = section == 0 ? self.overridden.count : self.candidates.count;
    return MAX((NSInteger)count, 1);
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"chat" forIndexPath:indexPath];
    NSArray<NSDictionary *> *rows = indexPath.section == 0 ? self.overridden : self.candidates;
    if (rows.count == 0) {
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
        content.textProperties.color = [SPKUtils SPKColor_InstagramPrimaryText];
        content.secondaryTextProperties.color = [SPKUtils SPKColor_InstagramSecondaryText];
        content.text = indexPath.section == 0 ? SPKL(@"URSTA_PER_CHAT_EMPTY_TITLE")
                                              : SPKL(@"URSTA_PER_CHAT_NO_KNOWN_CHATS_TITLE");
        content.secondaryText = indexPath.section == 0 ? SPKL(@"URSTA_PER_CHAT_EMPTY_SUBTITLE")
                                                       : SPKL(@"URSTA_PER_CHAT_NO_KNOWN_CHATS_SUBTITLE");
        cell.contentConfiguration = content;
        return cell;
    }
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    UrstaPerChatConfigureCell(cell, rows[indexPath.row], indexPath.section == 0);
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray<NSDictionary *> *rows = indexPath.section == 0 ? self.overridden : self.candidates;
    if (indexPath.row >= (NSInteger)rows.count)
        return;
    UrstaPerChatDetailViewController *detail =
        [[UrstaPerChatDetailViewController alloc] initWithThreadEntry:rows[indexPath.row]];
    [self.navigationController pushViewController:detail animated:YES];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || indexPath.row >= (NSInteger)self.overridden.count)
        return nil;
    NSString *threadId = self.overridden[indexPath.row][@"threadId"];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *reset =
        [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                title:SPKL(@"URSTA_PER_CHAT_RESET_ACTION")
                                              handler:^(__unused UIContextualAction *action,
                                                        __unused UIView *sourceView,
                                                        void (^completion)(BOOL)) {
                                                  [UrstaPerChatSettingsStore removeEntryForThreadId:threadId];
                                                  [weakSelf reload];
                                                  completion(YES);
                                              }];
    return [UISwipeActionsConfiguration configurationWithActions:@[ reset ]];
}

@end

#pragma mark - Detail UI

@interface UrstaPerChatDetailViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) NSDictionary *threadEntry;
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation UrstaPerChatDetailViewController

- (instancetype)initWithThreadEntry:(NSDictionary *)entry {
    if ((self = [super init])) {
        _threadEntry = [entry copy];
        NSString *name = SPKDirectDisplayNameForThreadEntry(entry);
        self.title = name.length > 0 ? name : SPKL(@"URSTA_PER_CHAT_TITLE");
    }
    return self;
}

// One section per field; rows are the field's values, checkmark = current.
- (NSArray<NSDictionary *> *)fieldSections {
    return @[
        @{
            @"field" : kUrstaPerChatGhostField,
            @"header" : SPKL(@"URSTA_PER_CHAT_GHOST_HEADER"),
            @"footer" : SPKL(@"URSTA_PER_CHAT_GHOST_FOOTER"),
            @"values" : @[ kUrstaPerChatInherit, kUrstaPerChatGhostOn, kUrstaPerChatGhostOff ],
            @"labels" : @[
                SPKL(@"URSTA_PER_CHAT_INHERIT_LABEL"),
                SPKL(@"URSTA_PER_CHAT_GHOST_ON_LABEL"),
                SPKL(@"URSTA_PER_CHAT_GHOST_OFF_LABEL")
            ]
        },
        @{
            @"field" : kUrstaPerChatTypingField,
            @"header" : SPKL(@"URSTA_PER_CHAT_TYPING_HEADER"),
            @"footer" : SPKL(@"URSTA_PER_CHAT_TYPING_FOOTER"),
            @"values" : @[ kUrstaPerChatInherit, kUrstaPerChatTypingHide, kUrstaPerChatTypingShow ],
            @"labels" : @[
                SPKL(@"URSTA_PER_CHAT_INHERIT_LABEL"),
                SPKL(@"URSTA_PER_CHAT_TYPING_HIDE_LABEL"),
                SPKL(@"URSTA_PER_CHAT_TYPING_SHOW_LABEL")
            ]
        },
        @{
            @"field" : kUrstaPerChatSeenField,
            @"header" : SPKL(@"URSTA_PER_CHAT_SEEN_HEADER"),
            @"footer" : SPKL(@"URSTA_PER_CHAT_SEEN_FOOTER"),
            @"values" : @[ kUrstaPerChatInherit, kUrstaPerChatSeenManual, kUrstaPerChatSeenAuto ],
            @"labels" : @[
                SPKL(@"URSTA_PER_CHAT_INHERIT_LABEL"),
                SPKL(@"URSTA_PER_CHAT_SEEN_MANUAL_LABEL"),
                SPKL(@"URSTA_PER_CHAT_SEEN_AUTO_LABEL")
            ]
        }
    ];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [SPKUtils SPKColor_InstagramGroupedBackground];
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.backgroundColor = [SPKUtils SPKColor_InstagramGroupedBackground];
    [self.tableView registerClass:[UITableViewCell class] forCellReuseIdentifier:@"value"];
    [self.view addSubview:self.tableView];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)[self fieldSections].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return [self fieldSections][section][@"header"];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return [self fieldSections][section][@"footer"];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[[self fieldSections][section][@"values"] count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"value" forIndexPath:indexPath];
    cell.backgroundColor = [SPKUtils SPKColor_InstagramBackground];
    NSDictionary *section = [self fieldSections][indexPath.section];
    NSString *value = section[@"values"][indexPath.row];
    NSString *threadId = self.threadEntry[@"threadId"];
    id storedCurrent = [UrstaPerChatSettingsStore entryForThreadId:threadId][section[@"field"]];
    NSString *current = [storedCurrent isKindOfClass:[NSString class]] ? storedCurrent : kUrstaPerChatInherit;
    UIListContentConfiguration *content = [UIListContentConfiguration cellConfiguration];
    content.text = section[@"labels"][indexPath.row];
    content.textProperties.color = [SPKUtils SPKColor_InstagramPrimaryText];
    cell.contentConfiguration = content;
    cell.accessoryType = [current isEqualToString:value] ? UITableViewCellAccessoryCheckmark
                                                         : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *section = [self fieldSections][indexPath.section];
    [UrstaPerChatSettingsStore setValue:section[@"values"][indexPath.row]
                               forField:section[@"field"]
                               threadId:self.threadEntry[@"threadId"]
                               snapshot:self.threadEntry];
    [self.tableView reloadData];
}

@end
