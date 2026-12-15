#import "SPKStrings.h"
#import "../../InstagramHeaders.h"
#import "../../Utils.h"

#import <AVFoundation/AVFoundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Reels auto-scroll: advance to the next reel when the current video ends,
// optionally skipping sponsored reels and photo reels as soon as they land.
//
// Everything here is built on surfaces the codebase already relies on:
//  - IGUnifiedVideoCollectionView is the paging collection view holding the
//    reel cells (see ReelsActionButton / DisableScrollingReels).
//  - The current cell is the visible cell closest to the paging centre
//    (same heuristic as ReelsActionButton).
//  - A cell's media comes from its _mediaPassthrough ivar, falling back to
//    an ivar scan for IGMedia (same as ReelsActionButton).
//  - Sponsored state is the same signal the ad filter uses
//    (IGFeedItem isSponsored / isSponsoredApp, IGAdItem), probed
//    defensively on the cell's media, plus an exact-match "Sponsored"
//    label scan as a fallback. If none of those resolve, the reel is
//    treated as organic and simply plays — never guessed at.
//  - Video end is the public AVPlayerItemDidPlayToEndTimeNotification.
//    Instagram loops reels by seeking back to zero when it fires; scrolling
//    in the same moment moves to the next reel instead.
//
// Scrolling is a plain animated content-offset page turn on the paging
// collection view. It never runs while the user is dragging, while the app
// is not active, or when Disable Scrolling Reels is on.

static NSString *const kUrstaReelsAutoScrollKey = @"ursta_reels_auto_scroll";
static NSString *const kUrstaReelsSkipSponsoredKey = @"ursta_reels_skip_sponsored";
static NSString *const kUrstaReelsSkipPhotosKey = @"ursta_reels_skip_photos";

static BOOL UrstaReelsAutoScrollEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaReelsAutoScrollKey];
}
static BOOL UrstaReelsSkipSponsoredEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaReelsSkipSponsoredKey];
}
static BOOL UrstaReelsSkipPhotosEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaReelsSkipPhotosKey];
}
static BOOL UrstaReelsAutoScrollAnyEnabled(void) {
    return UrstaReelsAutoScrollEnabled() || UrstaReelsSkipSponsoredEnabled() || UrstaReelsSkipPhotosEnabled();
}

#pragma mark - Current cell resolution

static __weak UICollectionView *UrstaReelsPagingView = nil;
static NSTimer *UrstaReelsAutoScrollTimer = nil;
static __weak UICollectionViewCell *UrstaReelsTrackedCell = nil;
static NSDate *UrstaReelsTrackedCellSince = nil;
static __weak UICollectionViewCell *UrstaReelsSkipAttemptedCell = nil;
static NSDate *UrstaReelsLastScrollDate = nil;

static UICollectionViewCell *UrstaReelsCurrentCell(UICollectionView *pagingView) {
    if (!pagingView || !pagingView.window || pagingView.hidden || pagingView.alpha <= 0.01)
        return nil;
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
        return nil;
    if (pagingView.isDragging || pagingView.isTracking || pagingView.isDecelerating)
        return nil;

    CGFloat pageHeight = pagingView.bounds.size.height;
    if (pageHeight <= 0)
        return nil;

    // The paging view must actually be on screen (not parked under a pushed
    // screen or a sheet that fully covers it).
    CGRect frameInWindow = [pagingView convertRect:pagingView.bounds toView:nil];
    CGRect windowBounds = pagingView.window.bounds;
    CGRect intersection = CGRectIntersection(frameInWindow, windowBounds);
    if (CGRectIsNull(intersection) || intersection.size.height < pageHeight * 0.5)
        return nil;

    CGFloat centerY = pagingView.contentOffset.y + pageHeight / 2.0;
    UICollectionViewCell *bestCell = nil;
    CGFloat bestDistance = CGFLOAT_MAX;
    for (UICollectionViewCell *cell in pagingView.visibleCells) {
        if (!cell.window || cell.hidden)
            continue;
        CGFloat distance = ABS(CGRectGetMidY(cell.frame) - centerY);
        if (distance < bestDistance) {
            bestDistance = distance;
            bestCell = cell;
        }
    }
    // Only act on a cell that is actually centred, not one sliding past.
    if (bestCell && bestDistance > pageHeight * 0.35)
        return nil;
    return bestCell;
}

// The paging view registers itself in didMoveToWindow, but if the feature
// was switched on while reels were already on screen that callback has
// already fired. Fall back to finding it in the window hierarchy.
static UICollectionView *UrstaFindPagingViewInView(UIView *view, NSInteger depth) {
    if (!view || depth > 12)
        return nil;
    Class pagingClass = NSClassFromString(@"IGUnifiedVideoCollectionView");
    if (pagingClass && [view isKindOfClass:pagingClass])
        return (UICollectionView *)view;
    for (UIView *subview in view.subviews) {
        UICollectionView *found = UrstaFindPagingViewInView(subview, depth + 1);
        if (found)
            return found;
    }
    return nil;
}

static UICollectionView *UrstaReelsPagingViewOrFind(void) {
    if (UrstaReelsPagingView.window)
        return UrstaReelsPagingView;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]])
            continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            UICollectionView *found = UrstaFindPagingViewInView(window, 0);
            if (found) {
                UrstaReelsPagingView = found;
                return found;
            }
        }
    }
    return UrstaReelsPagingView;
}

static BOOL UrstaReelsScrollToNext(UICollectionView *pagingView) {
    if (!pagingView || [SPKUtils getBoolPref:@"reels_disable_scrolling"])
        return NO;
    if (UrstaReelsLastScrollDate && [UrstaReelsLastScrollDate timeIntervalSinceNow] > -1.2)
        return NO;

    CGFloat pageHeight = pagingView.bounds.size.height;
    if (pageHeight <= 0)
        return NO;

    CGFloat currentPage = round(pagingView.contentOffset.y / pageHeight);
    CGFloat maxOffsetY = MAX(0.0, pagingView.contentSize.height - pageHeight);
    CGFloat targetY = MIN((currentPage + 1.0) * pageHeight, maxOffsetY);
    if (targetY <= pagingView.contentOffset.y + 1.0)
        return NO;

    UrstaReelsLastScrollDate = [NSDate date];
    [pagingView setContentOffset:CGPointMake(pagingView.contentOffset.x, targetY) animated:YES];
    return YES;
}

#pragma mark - Sponsored / photo detection

static id UrstaReelsMediaFromCell(UICollectionViewCell *cell) {
    if (!cell)
        return nil;

    Ivar mediaPTIvar = class_getInstanceVariable([cell class], "_mediaPassthrough");
    if (mediaPTIvar) {
        const char *type = ivar_getTypeEncoding(mediaPTIvar);
        if (type && type[0] == '@') {
            @try {
                id media = object_getIvar(cell, mediaPTIvar);
                if (media)
                    return media;
            } @catch (__unused NSException *exception) {
            }
        }
    }

    Class mediaClass = NSClassFromString(@"IGMedia");
    if (!mediaClass)
        return nil;
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList([cell class], &count);
    id found = nil;
    for (unsigned int i = 0; i < count; i++) {
        const char *type = ivar_getTypeEncoding(ivars[i]);
        if (!type || type[0] != '@')
            continue;
        @try {
            id value = object_getIvar(cell, ivars[i]);
            if (value && [value isKindOfClass:mediaClass]) {
                found = value;
                break;
            }
        } @catch (__unused NSException *exception) {
        }
    }
    if (ivars)
        free(ivars);
    return found;
}

static BOOL UrstaBoolForSelectorIfPresent(id object, NSString *selectorName) {
    if (!object)
        return NO;
    SEL selector = NSSelectorFromString(selectorName);
    if (![object respondsToSelector:selector])
        return NO;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    const char *returnType = signature.methodReturnType;
    if (!returnType || (returnType[0] != 'B' && returnType[0] != 'c'))
        return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
}

static BOOL UrstaObjectLooksSponsored(id object) {
    if (!object)
        return NO;
    NSString *className = NSStringFromClass([object class]);
    if ([className containsString:@"IGAdItem"])
        return YES;
    return UrstaBoolForSelectorIfPresent(object, @"isSponsored") ||
           UrstaBoolForSelectorIfPresent(object, @"isSponsoredApp");
}

static BOOL UrstaCellHasSponsoredLabel(UIView *view, NSInteger depth) {
    if (!view || depth > 8)
        return NO;

    // Exact short-label match only: a caption mentioning "Sponsored" must
    // never skip an organic reel.
    static NSSet<NSString *> *sponsoredLabels;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sponsoredLabels = [NSSet setWithArray:@[ @"Sponsored", @"مُموَّل", @"ممول", @"إعلان" ]];
    });

    NSString *text = nil;
    if ([view isKindOfClass:[UILabel class]])
        text = ((UILabel *)view).text;
    if (text.length > 0 && text.length <= 20 &&
        [sponsoredLabels containsObject:[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]]) {
        return YES;
    }

    for (UIView *subview in view.subviews) {
        if (UrstaCellHasSponsoredLabel(subview, depth + 1))
            return YES;
    }
    return NO;
}

static BOOL UrstaReelsCellIsSponsored(UICollectionViewCell *cell) {
    if (UrstaObjectLooksSponsored(UrstaReelsMediaFromCell(cell)))
        return YES;

    // The feed item wrapping the media may live in another cell ivar.
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList([cell class], &count);
    BOOL sponsored = NO;
    for (unsigned int i = 0; i < count && !sponsored; i++) {
        const char *type = ivar_getTypeEncoding(ivars[i]);
        if (!type || type[0] != '@')
            continue;
        @try {
            id value = object_getIvar(cell, ivars[i]);
            NSString *className = value ? NSStringFromClass([value class]) : nil;
            if ([className containsString:@"IGFeedItem"] || [className containsString:@"IGAdItem"])
                sponsored = UrstaObjectLooksSponsored(value);
        } @catch (__unused NSException *exception) {
        }
    }
    if (ivars)
        free(ivars);
    if (sponsored)
        return YES;

    return UrstaCellHasSponsoredLabel(cell, 0);
}

static BOOL UrstaReelsCellIsPhoto(UICollectionViewCell *cell) {
    Class photoCellClass = NSClassFromString(@"IGSundialViewerPhotoCell");
    return photoCellClass && [cell isKindOfClass:photoCellClass];
}

static BOOL UrstaReelsCellIsVideo(UICollectionViewCell *cell) {
    Class videoCellClass = NSClassFromString(@"IGSundialViewerVideoCell");
    return videoCellClass && [cell isKindOfClass:videoCellClass];
}

#pragma mark - Skip polling

static void UrstaReelsAutoScrollTick(void) {
    if (!UrstaReelsAutoScrollAnyEnabled()) {
        [UrstaReelsAutoScrollTimer invalidate];
        UrstaReelsAutoScrollTimer = nil;
        return;
    }
    if (!UrstaReelsSkipSponsoredEnabled() && !UrstaReelsSkipPhotosEnabled())
        return;

    UICollectionView *pagingView = UrstaReelsPagingViewOrFind();
    UICollectionViewCell *cell = UrstaReelsCurrentCell(pagingView);
    if (!cell) {
        UrstaReelsTrackedCell = nil;
        UrstaReelsTrackedCellSince = nil;
        return;
    }

    if (cell != UrstaReelsTrackedCell) {
        UrstaReelsTrackedCell = cell;
        UrstaReelsTrackedCellSince = [NSDate date];
        return;
    }

    // Let the reel settle briefly so a fast manual flick past a sponsored /
    // photo reel is not fought, and a sponsored label has time to render.
    if ([UrstaReelsTrackedCellSince timeIntervalSinceNow] > -0.9)
        return;
    if (cell == UrstaReelsSkipAttemptedCell)
        return;

    BOOL shouldSkip = (UrstaReelsSkipPhotosEnabled() && UrstaReelsCellIsPhoto(cell)) ||
                      (UrstaReelsSkipSponsoredEnabled() && UrstaReelsCellIsSponsored(cell));
    if (!shouldSkip)
        return;

    UrstaReelsSkipAttemptedCell = cell;
    if (UrstaReelsScrollToNext(pagingView))
        SPKLog(@"General", @"[Ursta] Auto-scroll: skipped %@ reel",
               UrstaReelsCellIsPhoto(cell) ? @"photo" : @"sponsored");
}

static void UrstaReelsEnsureAutoScrollTimer(void) {
    if (UrstaReelsAutoScrollTimer || !UrstaReelsAutoScrollAnyEnabled())
        return;
    UrstaReelsAutoScrollTimer = [NSTimer scheduledTimerWithTimeInterval:0.6
                                                                  repeats:YES
                                                                    block:^(__unused NSTimer *timer) {
                                                                        UrstaReelsAutoScrollTick();
                                                                    }];
}

#pragma mark - Video-end advance

static BOOL UrstaCellPlayerLayerMatchesItem(UIView *view, AVPlayerItem *item, BOOL *foundAnyLayer, NSInteger depth) {
    if (!view || depth > 10)
        return NO;
    for (CALayer *layer in view.layer.sublayers) {
        if ([layer isKindOfClass:[AVPlayerLayer class]]) {
            *foundAnyLayer = YES;
            if (((AVPlayerLayer *)layer).player.currentItem == item)
                return YES;
        }
    }
    for (UIView *subview in view.subviews) {
        if (UrstaCellPlayerLayerMatchesItem(subview, item, foundAnyLayer, depth + 1))
            return YES;
    }
    return NO;
}

static void UrstaReelsVideoDidEnd(NSNotification *notification) {
    if (!UrstaReelsAutoScrollEnabled())
        return;

    UICollectionView *pagingView = UrstaReelsPagingViewOrFind();
    UICollectionViewCell *cell = UrstaReelsCurrentCell(pagingView);
    if (!cell || !UrstaReelsCellIsVideo(cell))
        return;

    // If the cell exposes a player layer, the ended item must be this
    // reel's — a feed/story/DM video ending elsewhere must not page reels.
    // With no layer to check (custom renderer), the centred video cell is
    // the best available signal.
    AVPlayerItem *endedItem = [notification.object isKindOfClass:[AVPlayerItem class]] ? notification.object : nil;
    if (endedItem) {
        BOOL foundAnyLayer = NO;
        BOOL matches = UrstaCellPlayerLayerMatchesItem(cell, endedItem, &foundAnyLayer, 0);
        if (foundAnyLayer && !matches)
            return;
    }

    if (UrstaReelsScrollToNext(pagingView))
        SPKLog(@"General", @"[Ursta] Auto-scroll: advanced after video end");
}

#pragma mark - Hooks

%group UrstaReelsAutoScrollHooks

%hook IGUnifiedVideoCollectionView
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window) {
        UrstaReelsPagingView = (UICollectionView *)self;
        UrstaReelsEnsureAutoScrollTimer();
    }
}
%end

%end

extern "C" void SPKInstallUrstaReelsAutoScrollHooksIfEnabled(void) {
    if (!UrstaReelsAutoScrollAnyEnabled())
        return;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaReelsAutoScrollHooks);
        [[NSNotificationCenter defaultCenter] addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *notification) {
                                                          UrstaReelsVideoDidEnd(notification);
                                                      }];
        SPKLog(@"General", @"[Ursta] Reels auto-scroll installed");
    });

    UrstaReelsEnsureAutoScrollTimer();
}
