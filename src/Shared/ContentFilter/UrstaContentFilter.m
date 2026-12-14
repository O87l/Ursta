#import "SPKStrings.h"
#import "UrstaContentFilter.h"

#import "../../Utils.h"
#import "../ActionButton/ActionButtonLookupUtils.h"
#import "../UI/SPKIGAlertPresenter.h"

NSString *const kUrstaFilterWordsEnabledKey = @"ursta_filter_words_enabled";
NSString *const kUrstaFilterWordsKey = @"ursta_filter_words";
NSString *const kUrstaFilterAccountsEnabledKey = @"ursta_filter_accounts_enabled";
NSString *const kUrstaFilterAccountsKey = @"ursta_filter_accounts";

#pragma mark - Normalization

static NSString *UrstaContentFilterTrimmedWord(id value) {
    if (![value isKindOfClass:[NSString class]])
        return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

NSString *UrstaContentFilterNormalizedAccount(NSString *rawAccount) {
    NSString *clean = UrstaContentFilterTrimmedWord(rawAccount).lowercaseString;
    while ([clean hasPrefix:@"@"])
        clean = [clean substringFromIndex:1];
    clean = [clean stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length == 0 || clean.length > 30)
        return @"";
    if ([clean rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound)
        return @"";
    return clean;
}

#pragma mark - Storage

static NSArray<NSString *> *UrstaContentFilterSanitizedList(id rawStored, BOOL accounts) {
    if (![rawStored isKindOfClass:[NSArray class]])
        return @[];

    NSMutableArray<NSString *> *entries = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (id value in (NSArray *)rawStored) {
        NSString *entry = accounts ? UrstaContentFilterNormalizedAccount(value)
                                   : UrstaContentFilterTrimmedWord(value);
        if (entry.length == 0)
            continue;
        NSString *dedupeKey = entry.lowercaseString;
        if ([seen containsObject:dedupeKey])
            continue;
        [seen addObject:dedupeKey];
        [entries addObject:entry];
    }
    return entries.copy;
}

NSArray<NSString *> *UrstaContentFilterStoredWords(void) {
    return UrstaContentFilterSanitizedList(SPKPreferenceObjectForKey(kUrstaFilterWordsKey), NO);
}

void UrstaContentFilterSetStoredWords(NSArray<NSString *> *words) {
    SPKPreferenceSetObject(UrstaContentFilterSanitizedList(words, NO), kUrstaFilterWordsKey);
}

NSArray<NSString *> *UrstaContentFilterStoredAccounts(void) {
    return UrstaContentFilterSanitizedList(SPKPreferenceObjectForKey(kUrstaFilterAccountsKey), YES);
}

void UrstaContentFilterSetStoredAccounts(NSArray<NSString *> *accounts) {
    SPKPreferenceSetObject(UrstaContentFilterSanitizedList(accounts, YES), kUrstaFilterAccountsKey);
}

#pragma mark - Matching

@interface UrstaContentFilterState ()
@property (nonatomic, copy) NSArray<NSString *> *words;
@property (nonatomic, copy) NSArray<NSString *> *accounts;
@end

@implementation UrstaContentFilterState

+ (instancetype)currentState {
    NSArray<NSString *> *words = @[];
    NSArray<NSString *> *accounts = @[];
    if ([SPKUtils getBoolPref:kUrstaFilterWordsEnabledKey]) {
        NSMutableArray<NSString *> *lowercased = [NSMutableArray array];
        for (NSString *word in UrstaContentFilterStoredWords())
            [lowercased addObject:word.lowercaseString];
        words = lowercased.copy;
    }
    if ([SPKUtils getBoolPref:kUrstaFilterAccountsEnabledKey])
        accounts = UrstaContentFilterStoredAccounts();

    if (words.count == 0 && accounts.count == 0)
        return nil;

    UrstaContentFilterState *state = [UrstaContentFilterState new];
    state.words = words;
    state.accounts = accounts;
    return state;
}

- (BOOL)matchesItem:(id)item {
    if (!item)
        return NO;

    @try {
        NSString *username = nil;
        if (self.accounts.count > 0 || self.words.count > 0)
            username = UrstaContentFilterNormalizedAccount(SPKUsernameFromMediaObject(item));

        if (username.length > 0 && [self.accounts containsObject:username])
            return YES;

        if (self.words.count == 0)
            return NO;

        NSString *caption = SPKCaptionFromMediaObject(item);
        for (NSString *word in self.words) {
            if (caption.length > 0 &&
                [caption rangeOfString:word
                               options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch]
                        .location != NSNotFound) {
                return YES;
            }
            if (username.length > 0 && [username containsString:word])
                return YES;
        }
    } @catch (__unused NSException *exception) {
        return NO;
    }

    return NO;
}

@end

#pragma mark - List editor

@interface UrstaContentFilterListViewController ()
@property (nonatomic, assign) BOOL accounts;
@end

@implementation UrstaContentFilterListViewController

- (instancetype)initWithAccounts:(BOOL)accounts {
    if ((self = [super init])) {
        _accounts = accounts;
        self.title = accounts ? SPKL(@"URSTA_FILTER_ACCOUNTS_LIST_TITLE")
                              : SPKL(@"URSTA_FILTER_WORDS_LIST_TITLE");
        self.showsAddButton = YES;
        self.enablesSort = NO;
        self.infoText = accounts ? SPKL(@"URSTA_FILTER_ACCOUNTS_LIST_HELP")
                                 : SPKL(@"URSTA_FILTER_WORDS_LIST_HELP");
        self.emptyTitle = accounts ? SPKL(@"URSTA_FILTER_ACCOUNTS_EMPTY_TITLE")
                                   : SPKL(@"URSTA_FILTER_WORDS_EMPTY_TITLE");
        self.emptySubtitle = accounts ? SPKL(@"URSTA_FILTER_ACCOUNTS_EMPTY_SUBTITLE")
                                      : SPKL(@"URSTA_FILTER_WORDS_EMPTY_SUBTITLE");
    }
    return self;
}

- (NSArray<NSString *> *)entries {
    return self.accounts ? UrstaContentFilterStoredAccounts() : UrstaContentFilterStoredWords();
}

- (void)setEntries:(NSArray<NSString *> *)entries {
    if (self.accounts)
        UrstaContentFilterSetStoredAccounts(entries);
    else
        UrstaContentFilterSetStoredWords(entries);
}

- (NSArray<SPKUserListItem *> *)buildItems {
    NSMutableArray<SPKUserListItem *> *items = [NSMutableArray array];
    for (NSString *entry in [self entries]) {
        SPKUserListItem *item = [SPKUserListItem new];
        item.title = self.accounts ? [@"@" stringByAppendingString:entry] : entry;
        item.representedObject = entry;
        [items addObject:item];
    }
    return items.copy;
}

- (void)didSelectItem:(SPKUserListItem *)item {
    // Accounts open their profile (the superclass default); words have nowhere
    // to go, so tapping one does nothing.
    if (self.accounts)
        [super didSelectItem:item];
}

- (void)didDeleteItem:(SPKUserListItem *)item {
    NSString *entry = [item.representedObject isKindOfClass:[NSString class]] ? item.representedObject : nil;
    if (entry.length == 0)
        return;

    NSMutableArray<NSString *> *entries = [[self entries] mutableCopy];
    [entries removeObject:entry];
    [self setEntries:entries.copy];
    [self reloadItems];
}

- (void)didTapAdd {
    __weak typeof(self) weakSelf = self;
    [SPKIGAlertPresenter presentTextInputAlertFromViewController:self
                                                           title:self.accounts ? SPKL(@"URSTA_FILTER_ADD_ACCOUNT_TITLE")
                                                                               : SPKL(@"URSTA_FILTER_ADD_WORD_TITLE")
                                                         message:self.accounts ? SPKL(@"URSTA_FILTER_ADD_ACCOUNT_MESSAGE")
                                                                               : SPKL(@"URSTA_FILTER_ADD_WORD_MESSAGE")
                                                     placeholder:self.accounts ? SPKL(@"URSTA_FILTER_ADD_ACCOUNT_PLACEHOLDER")
                                                                               : SPKL(@"URSTA_FILTER_ADD_WORD_PLACEHOLDER")
                                                     initialText:nil
                                                 autocapitalized:!self.accounts
                                                    confirmTitle:SPKL(@"ALERT_ACTION_ADD")
                                                     cancelTitle:SPKL(@"VC_BTN_CANCEL")
                                                    confirmStyle:SPKIGAlertActionStyleDefault
                                                    confirmBlock:^(NSString *text) {
                                                        [weakSelf addEntry:text];
                                                    }
                                                     cancelBlock:nil];
}

- (void)addEntry:(NSString *)rawEntry {
    NSString *entry = self.accounts ? UrstaContentFilterNormalizedAccount(rawEntry)
                                    : UrstaContentFilterTrimmedWord(rawEntry);
    if (entry.length == 0)
        return;

    NSMutableArray<NSString *> *entries = [[self entries] mutableCopy];
    for (NSString *existing in entries) {
        if ([existing.lowercaseString isEqualToString:entry.lowercaseString])
            return;
    }
    [entries addObject:entry];
    [self setEntries:entries.copy];
    [self reloadItems];
}

@end
