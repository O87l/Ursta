#import "UrstaStoriesArchiveStore.h"

#import "../../Utils.h"
#import "../Account/SPKAccountManager.h"
#import "SPKStoryViewersFetcher.h"

// Keep the archive bounded: a story a day for well over a year.
static const NSUInteger kUrstaStoriesArchiveMaxStories = 500;
static const NSTimeInterval kUrstaStoriesArchiveRefreshThrottle = 120.0;

static NSString *const kUrstaStoriesArchiveEnabledKey = @"ursta_stories_archive_enabled";
static NSString *const kUrstaStoriesArchiveSaveViewersKey = @"ursta_stories_archive_save_viewers";

@implementation UrstaStoriesArchiveStore

+ (BOOL)isEnabled {
    return [SPKUtils getBoolPref:kUrstaStoriesArchiveEnabledKey];
}

+ (BOOL)savesViewers {
    return [SPKUtils getBoolPref:kUrstaStoriesArchiveSaveViewersKey];
}

#pragma mark - Storage

+ (NSString *)archiveFilePath {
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
        stringByAppendingPathComponent:@"StoriesArchive"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];
    return [directory stringByAppendingPathComponent:[safe stringByAppendingPathExtension:@"json"]];
}

/// mediaID -> mutable entry dictionary. Always returns a mutable copy the
/// caller may edit and hand back to +saveStories:.
+ (NSMutableDictionary<NSString *, NSMutableDictionary *> *)loadStories {
    NSData *data = [NSData dataWithContentsOfFile:[self archiveFilePath]];
    if (data.length == 0)
        return [NSMutableDictionary dictionary];
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![parsed isKindOfClass:[NSDictionary class]])
        return [NSMutableDictionary dictionary];
    id stories = ((NSDictionary *)parsed)[@"stories"];
    if (![stories isKindOfClass:[NSDictionary class]])
        return [NSMutableDictionary dictionary];

    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *mediaID in (NSDictionary *)stories) {
        id entry = ((NSDictionary *)stories)[mediaID];
        if ([mediaID isKindOfClass:[NSString class]] && [entry isKindOfClass:[NSDictionary class]])
            result[mediaID] = [entry mutableCopy];
    }
    return result;
}

+ (void)saveStories:(NSDictionary *)stories {
    NSDictionary *root = @{@"version" : @1, @"stories" : stories ?: @{}};
    NSData *data = [NSJSONSerialization dataWithJSONObject:root options:0 error:nil];
    if (data.length == 0)
        return;
    [data writeToFile:[self archiveFilePath] atomically:YES];
}

#pragma mark - Recording

+ (void)recordViewers:(NSArray<SPKStoryViewerModel *> *)viewers
           totalCount:(NSInteger)totalCount
           forMediaID:(NSString *)mediaID {
    if (![self isEnabled] || mediaID.length == 0)
        return;
    // Fetcher ids are already bare pks; strip any `_userid` suffix defensively
    // so gallery media pks and fetcher ids merge onto one entry.
    mediaID = [mediaID componentsSeparatedByString:@"_"].firstObject ?: mediaID;
    if (mediaID.length == 0)
        return;

    @synchronized(self) {
        NSMutableDictionary *stories = [self loadStories];
        NSMutableDictionary *entry = stories[mediaID] ?: [NSMutableDictionary dictionary];
        NSTimeInterval now = [NSDate date].timeIntervalSince1970;
        if (!entry[@"firstArchivedAt"])
            entry[@"firstArchivedAt"] = @(now);
        entry[@"mediaID"] = mediaID;
        entry[@"lastFetchedAt"] = @(now);

        NSMutableArray<NSMutableDictionary *> *merged = [NSMutableArray array];
        if ([self savesViewers]) {
            NSMutableDictionary<NSString *, NSMutableDictionary *> *byPK = [NSMutableDictionary dictionary];
            id existing = entry[@"viewers"];
            if ([existing isKindOfClass:[NSArray class]]) {
                for (id viewer in (NSArray *)existing) {
                    if (![viewer isKindOfClass:[NSDictionary class]])
                        continue;
                    NSMutableDictionary *copy = [viewer mutableCopy];
                    NSString *pk = [copy[@"pk"] isKindOfClass:[NSString class]] ? copy[@"pk"] : nil;
                    if (pk.length > 0)
                        byPK[pk] = copy;
                    [merged addObject:copy];
                }
            }
            for (SPKStoryViewerModel *model in viewers) {
                if (model.pk.length == 0)
                    continue;
                NSMutableDictionary *viewer = byPK[model.pk];
                if (!viewer) {
                    viewer = [NSMutableDictionary dictionary];
                    viewer[@"pk"] = model.pk;
                    viewer[@"firstSeenAt"] = @(now);
                    byPK[model.pk] = viewer;
                    [merged addObject:viewer];
                }
                if (model.username.length > 0)
                    viewer[@"username"] = model.username;
                if (model.fullName.length > 0)
                    viewer[@"fullName"] = model.fullName;
                if (model.profilePicURL.length > 0)
                    viewer[@"profilePicURL"] = model.profilePicURL;
                viewer[@"isVerified"] = @(model.isVerified);
                viewer[@"liked"] = @(model.liked || [viewer[@"liked"] boolValue]);
                if (model.friendshipKnown) {
                    viewer[@"following"] = @(model.following);
                    viewer[@"followedBy"] = @(model.followedBy);
                    viewer[@"friendshipKnown"] = @YES;
                }
                viewer[@"lastSeenAt"] = @(now);
            }
        }
        entry[@"viewers"] = merged;

        NSInteger previousTotal = [entry[@"totalViewers"] integerValue];
        entry[@"totalViewers"] = @(MAX(MAX(previousTotal, totalCount), (NSInteger)merged.count));
        stories[mediaID] = entry;

        // Prune oldest-fetched stories past the cap.
        if (stories.count > kUrstaStoriesArchiveMaxStories) {
            NSArray<NSString *> *oldestFirst = [stories.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                NSTimeInterval ta = [stories[a][@"lastFetchedAt"] doubleValue];
                NSTimeInterval tb = [stories[b][@"lastFetchedAt"] doubleValue];
                return ta < tb ? NSOrderedAscending : (ta > tb ? NSOrderedDescending : NSOrderedSame);
            }];
            NSUInteger excess = stories.count - kUrstaStoriesArchiveMaxStories;
            for (NSUInteger i = 0; i < excess && i < oldestFirst.count; i++)
                [stories removeObjectForKey:oldestFirst[i]];
        }

        [self saveStories:stories];
    }
    SPKLog(@"Stories", @"[Ursta Archive] Recorded story %@ (%lu viewers, total %ld)",
           mediaID, (unsigned long)viewers.count, (long)totalCount);
}

#pragma mark - Refresh

+ (NSMutableDictionary<NSString *, SPKStoryViewersFetcher *> *)inFlightFetchers {
    static NSMutableDictionary *fetchers = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        fetchers = [NSMutableDictionary dictionary];
    });
    return fetchers;
}

+ (void)refreshViewersForMediaID:(NSString *)mediaID
                           force:(BOOL)force
                      completion:(void (^)(BOOL, NSError *_Nullable))completion {
    mediaID = [mediaID componentsSeparatedByString:@"_"].firstObject ?: mediaID;
    if (![self isEnabled] || mediaID.length == 0) {
        if (completion)
            completion(NO, nil);
        return;
    }
    @synchronized(self) {
        if ([self inFlightFetchers][mediaID]) {
            if (completion)
                completion(NO, nil);
            return;
        }
        if (!force) {
            NSDictionary *entry = [self archivedStoryForMediaID:mediaID];
            NSTimeInterval last = [entry[@"lastFetchedAt"] doubleValue];
            if (last > 0 && [NSDate date].timeIntervalSince1970 - last < kUrstaStoriesArchiveRefreshThrottle) {
                if (completion)
                    completion(NO, nil);
                return;
            }
        }
    }

    SPKStoryViewersFetcher *fetcher =
        [SPKStoryViewersFetcher fetchAllViewersForMediaID:mediaID
            progress:nil
            completion:^(__unused NSArray<SPKStoryViewerModel *> *viewers, __unused NSInteger totalCount, NSError *error) {
                // Recording happens in the fetcher's deliver path.
                @synchronized([UrstaStoriesArchiveStore class]) {
                    [[UrstaStoriesArchiveStore inFlightFetchers] removeObjectForKey:mediaID];
                }
                if (completion)
                    completion(error == nil, error);
            }];
    @synchronized(self) {
        [self inFlightFetchers][mediaID] = fetcher;
    }
}

#pragma mark - Reading / deleting

+ (NSArray<NSDictionary *> *)archivedStories {
    @synchronized(self) {
        NSDictionary *stories = [self loadStories];
        return [stories.allValues sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            NSTimeInterval ta = [a[@"firstArchivedAt"] doubleValue];
            NSTimeInterval tb = [b[@"firstArchivedAt"] doubleValue];
            return ta > tb ? NSOrderedAscending : (ta < tb ? NSOrderedDescending : NSOrderedSame);
        }];
    }
}

+ (NSDictionary *)archivedStoryForMediaID:(NSString *)mediaID {
    mediaID = [mediaID componentsSeparatedByString:@"_"].firstObject ?: mediaID;
    if (mediaID.length == 0)
        return nil;
    @synchronized(self) {
        return [self loadStories][mediaID];
    }
}

+ (NSUInteger)archivedStoryCount {
    @synchronized(self) {
        return [self loadStories].count;
    }
}

+ (void)deleteArchivedStoryForMediaID:(NSString *)mediaID {
    mediaID = [mediaID componentsSeparatedByString:@"_"].firstObject ?: mediaID;
    if (mediaID.length == 0)
        return;
    @synchronized(self) {
        NSMutableDictionary *stories = [self loadStories];
        [stories removeObjectForKey:mediaID];
        [self saveStories:stories];
    }
}

+ (void)clearArchive {
    @synchronized(self) {
        [[NSFileManager defaultManager] removeItemAtPath:[self archiveFilePath] error:nil];
    }
}

@end
