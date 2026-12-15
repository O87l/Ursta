#import "SPKStrings.h"
#import "UrstaMessagesInbox.h"

#import "../../Networking/SPKInstagramAPI.h"
#import "../../Shared/Messages/SPKDirectSeenContext.h"
#import "../../Shared/Messages/SPKPresenceTracking.h"
#import "../../Shared/UI/SPKIGAlertPresenter.h"
#import "../../Shared/UI/SPKUserListViewController.h"
#import "../../Utils.h"
#import "DeletedMessagesLog/SPKDeletedMessagesStorage.h"

NSString *const kUrstaMsgHiddenChatsEnabledKey = @"ursta_msg_hidden_chats_enabled";
NSString *const kUrstaMsgHiddenChatsKey = @"ursta_msg_hidden_chats";
NSString *const kUrstaMsgInboxFilterEnabledKey = @"ursta_msg_inbox_filter_enabled";
NSString *const kUrstaMsgInboxFilterTypeKey = @"ursta_msg_inbox_filter_type";
NSString *const kUrstaMsgInboxFilterKeywordKey = @"ursta_msg_inbox_filter_keyword";

#pragma mark - Hidden chats storage

static NSArray<NSDictionary *> *sUrstaHiddenChatsCache;
static NSSet<NSString *> *sUrstaHiddenChatIdsCache;
static NSString *sUrstaHiddenChatsCachedKey;

static NSString *UrstaMsgTrimmedString(id value) {
    if (![value isKindOfClass:[NSString class]])
        return nil;
    NSString *string = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return string.length > 0 ? string : nil;
}

// Keeps only plist-safe, known fields so a malformed stored value can never
// poison the list (or crash the inbox filter reading it).
static NSArray<NSDictionary *> *UrstaMsgNormalizedHiddenChats(id rawStored) {
    NSArray *stored = [rawStored isKindOfClass:[NSArray class]] ? rawStored : nil;
    NSMutableArray<NSDictionary *> *chats = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    for (id value in stored ?: @[]) {
        NSDictionary *dict = [value isKindOfClass:[NSDictionary class]] ? value : nil;
        NSString *threadId = UrstaMsgTrimmedString(dict[@"threadId"]);
        if (threadId.length == 0 || [seen containsObject:threadId])
            continue;
        [seen addObject:threadId];

        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[@"threadId"] = threadId;
        entry[@"threadName"] = UrstaMsgTrimmedString(dict[@"threadName"]) ?: @"";
        entry[@"isGroup"] = @([dict[@"isGroup"] respondsToSelector:@selector(boolValue)] ? [dict[@"isGroup"] boolValue] : NO);

        NSMutableArray<NSDictionary *> *users = [NSMutableArray array];
        for (id userValue in [dict[@"users"] isKindOfClass:[NSArray class]] ? dict[@"users"] : @[]) {
            NSDictionary *user = [userValue isKindOfClass:[NSDictionary class]] ? userValue : nil;
            if (!user)
                continue;
            NSMutableDictionary *cleanUser = [NSMutableDictionary dictionary];
            for (NSString *key in @[ @"pk", @"username", @"fullName", @"profilePicUrl" ]) {
                NSString *field = UrstaMsgTrimmedString(user[key]);
                if (field.length > 0)
                    cleanUser[key] = field;
            }
            if (cleanUser.count > 0)
                [users addObject:cleanUser.copy];
        }
        entry[@"users"] = users.copy;

        NSString *groupPhotoUrl = UrstaMsgTrimmedString(dict[@"groupPhotoUrl"]);
        if (groupPhotoUrl.length > 0)
            entry[@"groupPhotoUrl"] = groupPhotoUrl;
        if ([dict[@"addedAt"] isKindOfClass:[NSNumber class]])
            entry[@"addedAt"] = dict[@"addedAt"];

        [chats addObject:entry.copy];
    }

    return chats.copy;
}

static void UrstaMsgUpdateHiddenChatsCache(NSArray<NSDictionary *> *chats) {
    sUrstaHiddenChatsCache = [chats copy] ?: @[];
    NSMutableSet<NSString *> *threadIds = [NSMutableSet set];
    for (NSDictionary *entry in sUrstaHiddenChatsCache) {
        NSString *threadId = UrstaMsgTrimmedString(entry[@"threadId"]);
        if (threadId.length > 0)
            [threadIds addObject:threadId];
    }
    sUrstaHiddenChatIdsCache = threadIds.copy;
}

NSArray<NSDictionary *> *UrstaMsgHiddenChatList(void) {
    NSString *effectiveKey = SPKEffectivePreferenceKey(kUrstaMsgHiddenChatsKey);
    // Rebuild when the account changes (effective key differs), mirroring the
    // manual-seen list cache.
    if (!sUrstaHiddenChatsCache || ![effectiveKey isEqualToString:sUrstaHiddenChatsCachedKey]) {
        sUrstaHiddenChatsCachedKey = effectiveKey;
        UrstaMsgUpdateHiddenChatsCache(UrstaMsgNormalizedHiddenChats(SPKPreferenceObjectForKey(kUrstaMsgHiddenChatsKey)));
    }
    return sUrstaHiddenChatsCache;
}

static void UrstaMsgSetHiddenChatList(NSArray<NSDictionary *> *chats) {
    NSArray<NSDictionary *> *normalized = UrstaMsgNormalizedHiddenChats(chats);
    SPKPreferenceSetObject(normalized, kUrstaMsgHiddenChatsKey);
    sUrstaHiddenChatsCachedKey = SPKEffectivePreferenceKey(kUrstaMsgHiddenChatsKey);
    UrstaMsgUpdateHiddenChatsCache(normalized);
}

NSUInteger UrstaMsgHiddenChatCount(void) {
    return UrstaMsgHiddenChatList().count;
}

BOOL UrstaMsgIsChatHidden(NSString *threadId) {
    NSString *normalized = UrstaMsgTrimmedString(threadId);
    if (normalized.length == 0)
        return NO;
    (void)UrstaMsgHiddenChatList();
    return [sUrstaHiddenChatIdsCache containsObject:normalized];
}

void UrstaMsgAddHiddenChatEntry(NSDictionary *entry) {
    if (![entry isKindOfClass:[NSDictionary class]])
        return;
    NSString *threadId = UrstaMsgTrimmedString(entry[@"threadId"]);
    if (threadId.length == 0)
        return;

    NSMutableArray<NSDictionary *> *chats = [UrstaMsgHiddenChatList() mutableCopy];
    NSMutableDictionary *merged = [entry mutableCopy];
    merged[@"threadId"] = threadId;
    if (![merged[@"addedAt"] isKindOfClass:[NSNumber class]])
        merged[@"addedAt"] = @([[NSDate date] timeIntervalSince1970]);

    NSInteger existingIndex = -1;
    for (NSInteger idx = 0; idx < (NSInteger)chats.count; idx++) {
        if ([chats[idx][@"threadId"] isEqualToString:threadId]) {
            existingIndex = idx;
            break;
        }
    }
    if (existingIndex >= 0) {
        if ([chats[existingIndex][@"addedAt"] isKindOfClass:[NSNumber class]])
            merged[@"addedAt"] = chats[existingIndex][@"addedAt"];
        chats[existingIndex] = merged.copy;
    } else {
        [chats addObject:merged.copy];
    }
    UrstaMsgSetHiddenChatList(chats);
    SPKLog(@"Messages", @"[Ursta] Hidden chat %@ threadId=%@ count=%lu",
           existingIndex >= 0 ? @"updated" : @"added", threadId, (unsigned long)chats.count);
}

void UrstaMsgRemoveHiddenChat(NSString *threadId) {
    NSString *normalized = UrstaMsgTrimmedString(threadId);
    if (normalized.length == 0)
        return;
    NSMutableArray<NSDictionary *> *chats = [UrstaMsgHiddenChatList() mutableCopy];
    [chats filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *entry, NSDictionary *bindings) {
               (void)bindings;
               return ![entry[@"threadId"] isEqualToString:normalized];
           }]];
    UrstaMsgSetHiddenChatList(chats);
    SPKLog(@"Messages", @"[Ursta] Hidden chat removed threadId=%@ count=%lu",
           normalized, (unsigned long)chats.count);
}

#pragma mark - Inbox filtering

static BOOL UrstaMsgContextMatchesKeyword(SPKDirectThreadContext *context, NSString *keyword) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (context.threadName.length > 0)
        [parts addObject:context.threadName];
    for (NSDictionary *user in context.users ?: @[]) {
        if (![user isKindOfClass:[NSDictionary class]])
            continue;
        for (NSString *key in @[ @"username", @"fullName" ]) {
            NSString *field = UrstaMsgTrimmedString(user[key]);
            if (field.length > 0)
                [parts addObject:field];
        }
    }
    NSString *haystack = [parts componentsJoinedByString:@" "];
    if (haystack.length == 0)
        return NO;
    return [haystack rangeOfString:keyword
                           options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch]
               .location != NSNotFound;
}

NSArray *UrstaMsgFilterInboxObjects(NSArray *objects) {
    if (![objects isKindOfClass:[NSArray class]] || objects.count == 0)
        return objects;

    BOOL hiddenActive = [SPKUtils getBoolPref:kUrstaMsgHiddenChatsEnabledKey] && UrstaMsgHiddenChatCount() > 0;

    NSString *filterType = [SPKUtils getStringPref:kUrstaMsgInboxFilterTypeKey];
    BOOL groupsOnly = [filterType isEqualToString:@"groups"];
    BOOL directOnly = [filterType isEqualToString:@"direct"];
    NSString *keyword = UrstaMsgTrimmedString([SPKUtils getStringPref:kUrstaMsgInboxFilterKeywordKey]);
    BOOL filterActive = [SPKUtils getBoolPref:kUrstaMsgInboxFilterEnabledKey] &&
                        (groupsOnly || directOnly || keyword.length > 0);

    if (!hiddenActive && !filterActive)
        return objects;

    NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:objects.count];
    for (id object in objects) {
        SPKDirectThreadContext *context = nil;
        @try {
            context = SPKDirectThreadContextFromInboxViewModel(object);
        } @catch (__unused NSException *exception) {
            context = nil;
        }
        // Rows we cannot identify as a thread (headers, notes tray, upsells)
        // always stay: dropping unknown rows is how inbox layouts break.
        if (context.threadId.length == 0) {
            [filtered addObject:object];
            continue;
        }
        if (hiddenActive && UrstaMsgIsChatHidden(context.threadId))
            continue;
        if (filterActive) {
            if (groupsOnly && !context.isGroup)
                continue;
            if (directOnly && context.isGroup)
                continue;
            if (keyword.length > 0 && !UrstaMsgContextMatchesKeyword(context, keyword))
                continue;
        }
        [filtered addObject:object];
    }

    // Nothing dropped: hand back the original array so IGListKit sees the
    // exact same objects it produced.
    return filtered.count == objects.count ? objects : filtered.copy;
}

#pragma mark - Filter type menu

static UICommand *UrstaMsgFilterTypeCommand(NSString *title, NSString *value) {
    return [UICommand commandWithTitle:title
                                 image:nil
                                action:@selector(menuChanged:)
                          propertyList:@{
                              @"defaultsKey" : kUrstaMsgInboxFilterTypeKey,
                              @"value" : value,
                          }];
}

UIMenu *UrstaMsgInboxFilterTypeMenu(void) {
    return [UIMenu menuWithChildren:@[
        UrstaMsgFilterTypeCommand(SPKL(@"URSTA_MSG_FILTER_TYPE_ALL"), @"all"),
        UrstaMsgFilterTypeCommand(SPKL(@"URSTA_MSG_FILTER_TYPE_GROUPS"), @"groups"),
        UrstaMsgFilterTypeCommand(SPKL(@"URSTA_MSG_FILTER_TYPE_DIRECT"), @"direct"),
    ]];
}

#pragma mark - Activity log export

static NSString *UrstaMsgExportDateString(NSDate *date, NSDateFormatter *formatter) {
    return date ? [formatter stringFromDate:date] : @"-";
}

void UrstaMsgExportActivityLog(void) {
    NSString *ownerPK = [SPKUtils currentUserPK];
    if (ownerPK.length == 0)
        ownerPK = [SPKDeletedMessagesStorage allOwnerPKs].firstObject;

    NSArray<SPKDeletedMessage *> *messages = ownerPK.length > 0
                                                 ? [SPKDeletedMessagesStorage allMessagesForOwnerPK:ownerPK]
                                                 : @[];

    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateStyle = NSDateFormatterMediumStyle;
    formatter.timeStyle = NSDateFormatterShortStyle;

    NSMutableString *text = [NSMutableString string];
    [text appendFormat:@"%@\n", SPKL(@"URSTA_MSG_EXPORT_TITLE")];
    [text appendFormat:@"%@: %@\n", SPKL(@"URSTA_MSG_EXPORT_EXPORTED_AT"),
     UrstaMsgExportDateString([NSDate date], formatter)];
    [text appendFormat:@"%@: %lu\n\n", SPKL(@"URSTA_MSG_EXPORT_DELETED_COUNT"),
     (unsigned long)messages.count];

    if (messages.count == 0) {
        [text appendFormat:@"%@\n", SPKL(@"URSTA_MSG_EXPORT_EMPTY")];
    }
    for (SPKDeletedMessage *message in messages) {
        NSString *sender = message.senderUsername.length > 0
                               ? [@"@" stringByAppendingString:message.senderUsername]
                               : (message.senderFullName.length > 0 ? message.senderFullName : message.senderPk ?: @"-");
        [text appendFormat:@"[%@] %@ — %@\n",
         UrstaMsgExportDateString(message.deletedAt, formatter),
         sender,
         SPKDeletedMessageKindLocalizedName(message.kind)];
        if (message.threadTitle.length > 0)
            [text appendFormat:@"  %@: %@\n", SPKL(@"URSTA_MSG_EXPORT_CHAT"), message.threadTitle];
        [text appendFormat:@"  %@: %@\n", SPKL(@"URSTA_MSG_EXPORT_SENT_AT"),
         UrstaMsgExportDateString(message.sentAt, formatter)];
        NSString *body = SPKDeletedMessageDisplayBody(message);
        if (body.length == 0)
            body = message.text.length > 0 ? message.text : message.previewText;
        if (body.length > 0)
            [text appendFormat:@"  %@\n", body];
        [text appendString:@"\n"];
    }

    NSString *diagnostics = SPKPresenceDiagnosticsText();
    if (diagnostics.length > 0) {
        [text appendFormat:@"\n%@\n%@\n", SPKL(@"URSTA_MSG_EXPORT_PRESENCE_HEADER"), diagnostics];
    }

    NSDateFormatter *fileFormatter = [NSDateFormatter new];
    fileFormatter.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *fileName = [NSString stringWithFormat:@"ursta-activity-log-%@.txt",
                                                    [fileFormatter stringFromDate:[NSDate date]]];
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:fileName];

    NSError *error = nil;
    if (![text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
        SPKLog(@"Messages", @"[Ursta] Activity log export failed: %@", error);
        return;
    }
    SPKLog(@"Messages", @"[Ursta] Activity log exported messages=%lu path=%@",
           (unsigned long)messages.count, path);
    [SPKUtils showShareVC:[NSURL fileURLWithPath:path]];
}

#pragma mark - Hidden chats list screen

@interface UrstaMsgHiddenChatsListViewController : SPKUserListViewController
@end

@implementation UrstaMsgHiddenChatsListViewController

- (instancetype)init {
    if ((self = [super init])) {
        self.title = SPKL(@"URSTA_MSG_HIDDEN_CHATS_TITLE");
        self.showsAddButton = YES;
        self.infoText = SPKL(@"URSTA_MSG_HIDDEN_CHATS_INFO");
        self.emptyTitle = SPKL(@"URSTA_MSG_HIDDEN_CHATS_EMPTY_TITLE");
        self.emptySubtitle = SPKL(@"URSTA_MSG_HIDDEN_CHATS_EMPTY_SUBTITLE");
    }
    return self;
}

- (NSArray<SPKUserListItem *> *)buildItems {
    NSArray<NSDictionary *> *chats = [UrstaMsgHiddenChatList() sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSNumber *aAdded = [a[@"addedAt"] isKindOfClass:[NSNumber class]] ? a[@"addedAt"] : @0;
        NSNumber *bAdded = [b[@"addedAt"] isKindOfClass:[NSNumber class]] ? b[@"addedAt"] : @0;
        return [bAdded compare:aAdded];
    }];

    NSString *currentPK = [SPKUtils currentUserPK];
    NSMutableArray<SPKUserListItem *> *items = [NSMutableArray array];
    for (NSDictionary *entry in chats) {
        SPKUserListItem *item = [SPKUserListItem new];
        item.representedObject = entry;
        NSString *displayName = SPKDirectDisplayNameForThreadEntry(entry) ?: SPKL(@"URSTA_MSG_UNKNOWN_CHAT");

        if ([entry[@"isGroup"] boolValue]) {
            item.isGroup = YES;
            item.title = displayName;
            item.subtitle = SPKDirectParticipantSubtitleForThreadEntry(entry);
            NSString *threadId = UrstaMsgTrimmedString(entry[@"threadId"]);
            if (threadId.length > 0)
                item.pk = [@"grp_" stringByAppendingString:threadId];
            item.avatarURLString = UrstaMsgTrimmedString(entry[@"groupPhotoUrl"]);
        } else {
            NSArray *users = [entry[@"users"] isKindOfClass:[NSArray class]] ? entry[@"users"] : @[];
            NSDictionary *partner = nil;
            for (NSDictionary *user in users) {
                if (![user isKindOfClass:[NSDictionary class]])
                    continue;
                if (currentPK.length > 0 && [user[@"pk"] isEqualToString:currentPK])
                    continue;
                partner = user;
                break;
            }
            if (!partner)
                partner = users.firstObject;

            NSString *username = UrstaMsgTrimmedString(partner[@"username"]);
            NSString *fullName = UrstaMsgTrimmedString(partner[@"fullName"]);
            item.title = username.length > 0 ? [@"@" stringByAppendingString:username] : displayName;
            item.subtitle = username.length > 0 ? fullName : nil;
            item.pk = UrstaMsgTrimmedString(partner[@"pk"]);
            item.avatarURLString = UrstaMsgTrimmedString(partner[@"profilePicUrl"]);
        }
        [items addObject:item];
    }
    return items;
}

- (void)didSelectItem:(SPKUserListItem *)item {
    SPKDirectOpenProfileForThreadEntry(item.representedObject);
}

- (void)didDeleteItem:(SPKUserListItem *)item {
    NSDictionary *entry = item.representedObject;
    NSString *threadId = UrstaMsgTrimmedString(entry[@"threadId"]);
    if (threadId.length == 0)
        return;
    UrstaMsgRemoveHiddenChat(threadId);
    [self reloadItems];
}

- (void)presentError:(NSString *)message {
    [SPKIGAlertPresenter presentAlertFromViewController:self
                                                  title:SPKL(@"URSTA_MSG_ADD_CHAT_FAILED_TITLE")
                                                message:message
                                                actions:@[ [SPKIGAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_OK")
                                                                                       style:SPKIGAlertActionStyleCancel
                                                                                     handler:nil] ]];
}

- (void)didTapAdd {
    __weak typeof(self) weakSelf = self;
    [SPKIGAlertPresenter presentTextInputAlertFromViewController:self
                                                           title:SPKL(@"URSTA_MSG_ADD_CHAT_TITLE")
                                                         message:SPKL(@"URSTA_MSG_ADD_CHAT_MESSAGE")
                                                     placeholder:SPKL(@"URSTA_MSG_ADD_CHAT_PLACEHOLDER")
                                                     initialText:nil
                                                 autocapitalized:NO
                                                    confirmTitle:SPKL(@"URSTA_MSG_ADD_CHAT_CONFIRM")
                                                     cancelTitle:SPKL(@"VC_BTN_CANCEL")
                                                    confirmStyle:SPKIGAlertActionStyleDefault
                                                    confirmBlock:^(NSString *text) {
                                                        [weakSelf lookupUsername:text];
                                                    }
                                                     cancelBlock:nil];
}

- (void)lookupUsername:(NSString *)rawUsername {
    NSString *username = [SPKUtils sanitizedInstagramUsername:rawUsername];
    if (username.length == 0)
        return;

    __weak typeof(self) weakSelf = self;
    [SPKInstagramAPI resolveUserForUsername:username
                                  completion:^(NSDictionary *user, NSError *error) {
                                      __strong typeof(weakSelf) strongSelf = weakSelf;
                                      if (!strongSelf)
                                          return;
                                      if (![user isKindOfClass:[NSDictionary class]] || error) {
                                          [strongSelf presentError:[NSString stringWithFormat:SPKL(@"URSTA_MSG_ADD_CHAT_NOT_FOUND_FORMAT"), username]];
                                          return;
                                      }
                                      NSString *pk = UrstaMsgTrimmedString(user[@"pk"]) ?: UrstaMsgTrimmedString(user[@"id"]);
                                      if (pk.length == 0) {
                                          [strongSelf presentError:SPKL(@"URSTA_MSG_ADD_CHAT_FAILED_MESSAGE")];
                                          return;
                                      }
                                      NSString *resolvedUsername = UrstaMsgTrimmedString(user[@"username"]) ?: username;
                                      NSString *fullName = UrstaMsgTrimmedString(user[@"full_name"]) ?: UrstaMsgTrimmedString(user[@"fullName"]) ?: @"";
                                      NSString *profilePicUrl = UrstaMsgTrimmedString(user[@"profile_pic_url"]) ?: UrstaMsgTrimmedString(user[@"profile_pic_url_hd"]);
                                      [strongSelf resolveThreadForPK:pk
                                                            username:resolvedUsername
                                                            fullName:fullName
                                                       profilePicUrl:profilePicUrl];
                                  }];
}

- (void)resolveThreadForPK:(NSString *)pk
                  username:(NSString *)username
                  fullName:(NSString *)fullName
             profilePicUrl:(NSString *)profilePicUrl {
    NSString *encodedRecipients = [[NSString stringWithFormat:@"[%@]", pk]
        stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    __weak typeof(self) weakSelf = self;
    [SPKInstagramAPI sendRequestWithMethod:@"GET"
                                      path:[NSString stringWithFormat:@"direct_v2/threads/get_by_participants/?recipient_users=%@", encodedRecipients]
                                      body:nil
                                completion:^(NSDictionary *threadResponse, NSError *threadError) {
                                    __strong typeof(weakSelf) innerSelf = weakSelf;
                                    if (!innerSelf)
                                        return;
                                    NSDictionary *thread = [threadResponse[@"thread"] isKindOfClass:[NSDictionary class]]
                                                               ? threadResponse[@"thread"]
                                                               : nil;
                                    NSString *threadId = UrstaMsgTrimmedString(thread[@"thread_id"]) ?: UrstaMsgTrimmedString(thread[@"threadId"]);
                                    if (threadId.length == 0 || threadError) {
                                        [innerSelf presentError:[NSString stringWithFormat:SPKL(@"URSTA_MSG_ADD_CHAT_NO_THREAD_FORMAT"), username]];
                                        return;
                                    }
                                    NSString *threadName = UrstaMsgTrimmedString(thread[@"thread_title"]) ?: UrstaMsgTrimmedString(thread[@"threadName"]) ?: username;
                                    NSString *message = fullName.length > 0
                                                            ? [NSString stringWithFormat:@"@%@ (%@)", username, fullName]
                                                            : [@"@" stringByAppendingString:username];
                                    [SPKIGAlertPresenter presentAlertFromViewController:innerSelf
                                                                                  title:SPKL(@"URSTA_MSG_ADD_CHAT_CONFIRM_TITLE")
                                                                                message:message
                                                                                actions:@[
                                                                                    [SPKIGAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_CANCEL")
                                                                                                                style:SPKIGAlertActionStyleCancel
                                                                                                              handler:nil],
                                                                                    [SPKIGAlertAction actionWithTitle:SPKL(@"URSTA_MSG_HIDE_CHAT_ACTION")
                                                                                                                style:SPKIGAlertActionStyleDefault
                                                                                                              handler:^{
                                                                                                                  NSMutableDictionary *userEntry = [@{
                                                                                                                      @"pk" : pk,
                                                                                                                      @"username" : username,
                                                                                                                      @"fullName" : fullName,
                                                                                                                  } mutableCopy];
                                                                                                                  if (profilePicUrl.length > 0)
                                                                                                                      userEntry[@"profilePicUrl"] = profilePicUrl;
                                                                                                                  UrstaMsgAddHiddenChatEntry(@{
                                                                                                                      @"threadId" : threadId,
                                                                                                                      @"threadName" : threadName,
                                                                                                                      @"isGroup" : @(NO),
                                                                                                                      @"users" : @[ userEntry.copy ],
                                                                                                                  });
                                                                                                                  // Adding a chat implies wanting it hidden.
                                                                                                                  SPKPreferenceSetObject(@YES, kUrstaMsgHiddenChatsEnabledKey);
                                                                                                                  [innerSelf reloadItems];
                                                                                                              }],
                                                                                ]];
                                }];
}

@end

UIViewController *UrstaMsgHiddenChatsViewController(void) {
    return [[UrstaMsgHiddenChatsListViewController alloc] init];
}
