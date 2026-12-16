#import <AVFoundation/AVFoundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

#import "../../AssetUtils.h"
#import "../../InstagramHeaders.h"
#import "../../Shared/ActionButton/ActionButtonCore.h"
#import "../../Shared/ActionButton/SPKActionButtonConfiguration.h"
#import "../../Shared/UI/SPKChrome.h"
#import "../../Shared/UI/SPKNotificationCenter.h"
#import "../../Shared/i18n/SPKStrings.h"
#import "../../Utils.h"
#import "../../App/SPKPerfMeter.h"

// ابو العبد (2026-12-15): ONE Ursta button on the reels rail — a glass
// circle with the cuneiform clipboard mark, directly ABOVE the native
// Like button; tapping it opens ابو العبد's grouped menu (expand /
// cover / play audio / hide similar / reels settings | copy caption /
// media link / media | download & share / to photos / audio) -- only
// added-value items, nothing already on the rail repeated. The gold
// top toolbar and the separate
// PiP rail button are gone; nothing else Ursta-injected sits on reels
// except the repost icon repair in HideRepostButton.xm.

static NSInteger const kSPKReelsActionButtonTag = 921342;
static const void *kSPKReelsActionButtonAssocKey = &kSPKReelsActionButtonAssocKey;
static const void *kSPKReelsActionButtonMenuSignatureKey = &kSPKReelsActionButtonMenuSignatureKey;
static const void *kSPKReelsActionButtonOwnerKey = &kSPKReelsActionButtonOwnerKey;
// Capture-at-configure (RyukGram analysis 2026-12-16): media stashed on the
// cell + its UFI when IG configures them, so tap-time resolution never has
// to walk a hierarchy that may already be mid-reuse («الوسائط غير موجودة»).
static const void *kSPKReelsCapturedMediaKey = &kSPKReelsCapturedMediaKey;
static CGFloat const kSPKReelsActionButtonSize = 44.0;
static CGFloat const kSPKReelsActionButtonGapAboveLike = 16.0;

@interface SPKReelsWeakViewReference : NSObject
@property (nonatomic, weak) UIView *view;
@end

@implementation SPKReelsWeakViewReference
@end

// Defined in HideRepostButton.xm: keeps the native repost icon visible or
// injects our own when IG never created it (count-without-icon defect).
extern "C" void SPKUrstaEnsureReelsRepostRail(UIView *ufi);
// Defined in UrstaPictureInPicture.xm: PiP is a menu item here, not a
// second rail button.
extern "C" BOOL SPKUrstaPiPEnabledForReelsMenu(void);
extern "C" void SPKUrstaTogglePiPFromReelsUFI(UIView *ufi);


// MARK: - View hierarchy helpers

// MARK: - Deterministic resolution from IGUnifiedVideoCollectionView (Layer 2)

/// Walk up from `view` to find the paging collection view that holds all reel cells.
static UICollectionView *SPKReelsFindPagingCollectionView(UIView *view) {
    Class pagingClass = NSClassFromString(@"IGUnifiedVideoCollectionView");
    if (!pagingClass)
        return nil;
    UIView *current = view.superview;
    for (NSInteger depth = 0; current && depth < 30; depth++) {
        if ([current isKindOfClass:pagingClass])
            return (UICollectionView *)current;
        current = current.superview;
    }
    return nil;
}

/// Given the paging collection view, find the currently visible reel cell
/// using contentOffset + cell height. Returns a UICollectionViewCell that is
/// an IGSundialViewerVideoCell, CarouselCell, or PhotoCell.
static UICollectionViewCell *SPKReelsCurrentCellFromPagingView(UICollectionView *pagingView) {
    if (!pagingView)
        return nil;

    CGFloat pageHeight = pagingView.bounds.size.height;
    if (pageHeight <= 0)
        return nil;

    // Center-point heuristic: find the cell whose center is closest to the
    // collection view's visible center.
    CGFloat centerY = pagingView.contentOffset.y + pageHeight / 2.0;

    NSArray<UICollectionViewCell *> *visibleCells = pagingView.visibleCells;
    UICollectionViewCell *bestCell = nil;
    CGFloat bestDistance = CGFLOAT_MAX;

    for (UICollectionViewCell *cell in visibleCells) {
        CGFloat cellCenterY = CGRectGetMidY(cell.frame);
        CGFloat distance = ABS(cellCenterY - centerY);
        if (distance < bestDistance) {
            bestDistance = distance;
            bestCell = cell;
        }
    }

    return bestCell;
}

/// Read the media from a reel cell. IG 458 binary check (2026-12-15):
/// `_mediaPassthrough` does NOT exist there -- the ivar is `_media` /
/// `sundialMedia` (type IGMedia), and it may live on a superclass, which
/// class_copyIvarList on the cell class alone never sees. That is why
/// every menu action toasted «الوسائط غير موجودة»: media resolved nil.
/// Paths, in order: known ivar names up the class hierarchy, any
/// IGMedia-typed ivar up the hierarchy, media selectors, a shallow
/// view-model graph walk, and finally the playing AVPlayerLayer's asset
/// URL (the action engine accepts a bare NSURL as media).
static id SPKReelsIvarValue(id object, Ivar ivar) {
    const char *type = ivar_getTypeEncoding(ivar);
    if (!type || type[0] != '@')
        return nil;
    @try {
        return object_getIvar(object, ivar);
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static BOOL SPKReelsIsMediaObject(id value) {
    if (!value)
        return NO;
    Class mediaClass = NSClassFromString(@"IGMedia");
    if (mediaClass && [value isKindOfClass:mediaClass])
        return YES;
    // IGMedia subclasses / fragment models: class name carries Media and
    // the object answers a media-ish selector.
    NSString *name = NSStringFromClass([value class]);
    return [name containsString:@"Media"] &&
           ([value respondsToSelector:NSSelectorFromString(@"video")] ||
            [value respondsToSelector:NSSelectorFromString(@"photo")] ||
            [value respondsToSelector:NSSelectorFromString(@"pk")]);
}

static id SPKReelsMediaFromObjectGraph(id root, NSInteger depth) {
    if (!root || depth < 0)
        return nil;
    if (SPKReelsIsMediaObject(root))
        return root;
    for (NSString *name in @[ @"media", @"sundialMedia", @"feedItem",
                              @"viewModel", @"model", @"item" ]) {
        id value = SPKObjectForSelector(root, name) ?: SPKKVCObject(root, name);
        if (SPKReelsIsMediaObject(value))
            return value;
        if (value && depth > 0 && ![value isKindOfClass:[UIView class]]) {
            id nested = SPKReelsMediaFromObjectGraph(value, depth - 1);
            if (nested)
                return nested;
        }
    }
    return nil;
}

static NSURL *SPKReelsPlayerURLFromLayer(CALayer *layer, NSInteger depth) {
    if (!layer || depth < 0)
        return nil;
    if ([layer isKindOfClass:[AVPlayerLayer class]]) {
        AVPlayerItem *item = ((AVPlayerLayer *)layer).player.currentItem;
        AVAsset *asset = item.asset;
        if ([asset isKindOfClass:[AVURLAsset class]])
            return ((AVURLAsset *)asset).URL;
    }
    for (CALayer *sub in layer.sublayers) {
        NSURL *url = SPKReelsPlayerURLFromLayer(sub, depth - 1);
        if (url)
            return url;
    }
    return nil;
}

static id SPKReelsMediaFromCell(UICollectionViewCell *cell) {
    if (!cell)
        return nil;

    // Known ivar names, walking the class hierarchy (superclass ivars
    // included -- the old own-class-only scan missed them).
    NSArray<NSString *> *names = @[ @"_media", @"_sundialMedia", @"media",
                                    @"sundialMedia", @"_mediaPassthrough",
                                    @"_feedItem", @"_viewModel", @"_model" ];
    for (Class cls = [cell class]; cls && cls != [UICollectionViewCell class];
         cls = class_getSuperclass(cls)) {
        for (NSString *name in names) {
            Ivar ivar = class_getInstanceVariable(cls, name.UTF8String);
            if (!ivar)
                continue;
            id value = SPKReelsIvarValue(cell, ivar);
            if (SPKReelsIsMediaObject(value))
                return value;
            id nested = SPKReelsMediaFromObjectGraph(value, 2);
            if (nested)
                return nested;
        }
    }

    // Any IGMedia-typed ivar anywhere in the hierarchy.
    for (Class cls = [cell class]; cls && cls != [UICollectionViewCell class];
         cls = class_getSuperclass(cls)) {
        unsigned int count = 0;
        Ivar *ivars = class_copyIvarList(cls, &count);
        id found = nil;
        for (unsigned int i = 0; i < count && !found; i++) {
            const char *type = ivar_getTypeEncoding(ivars[i]);
            if (!type || !strstr(type, "IGMedia"))
                continue;
            id value = SPKReelsIvarValue(cell, ivars[i]);
            if (SPKReelsIsMediaObject(value))
                found = value;
        }
        if (ivars)
            free(ivars);
        if (found)
            return found;
    }

    // Selectors on the cell itself, then its content view subtree roots.
    id media = SPKReelsMediaFromObjectGraph(cell, 2);
    if (media)
        return media;
    for (UIView *sub in cell.contentView.subviews) {
        media = SPKReelsMediaFromObjectGraph(sub, 1);
        if (media)
            return media;
    }

    // Last resort: the playing video's own URL.
    return SPKReelsPlayerURLFromLayer(cell.layer, 12);
}

// MARK: - Carousel helpers

static NSArray *SPKReelsCarouselChildren(id parentMedia) {
    return SPKActionButtonCarouselChildren(parentMedia);
}

/// Read the carousel's current page index from a **specific** carousel cell.
/// Only reads ivars from the cell we deterministically found — never from a BFS result.
static NSInteger SPKReelsCarouselCurrentIndex(UICollectionViewCell *carouselCell, id parentMedia) {
    if (!carouselCell || !parentMedia)
        return -1;

    NSArray *children = SPKReelsCarouselChildren(parentMedia);
    if (children.count == 0)
        return -1;
    if (children.count == 1)
        return 0;

    NSInteger currentIdx = 0;
    Ivar idxIvar = class_getInstanceVariable([carouselCell class], "_currentIndex");
    if (idxIvar) {
        ptrdiff_t offset = ivar_getOffset(idxIvar);
        currentIdx = *(NSInteger *)((char *)(__bridge void *)carouselCell + offset);
    }

    if (!idxIvar || currentIdx == 0) {
        Ivar fracIvar = class_getInstanceVariable([carouselCell class], "_currentFractionalIndex");
        if (fracIvar) {
            ptrdiff_t offset = ivar_getOffset(fracIvar);
            double fractionalIndex = *(double *)((char *)(__bridge void *)carouselCell + offset);
            NSInteger roundedIdx = (NSInteger)round(fractionalIndex);
            if (roundedIdx > 0)
                currentIdx = roundedIdx;
        }
    }

    Ivar collectionViewIvar = class_getInstanceVariable([carouselCell class], "_collectionView");
    if (collectionViewIvar) {
        UICollectionView *cv = object_getIvar(carouselCell, collectionViewIvar);
        if (cv) {
            CGFloat pageWidth = cv.bounds.size.width;
            if (pageWidth > 0) {
                NSInteger cvIdx = (NSInteger)round(cv.contentOffset.x / pageWidth);
                if (cvIdx > currentIdx)
                    currentIdx = cvIdx;
            }
        }
    }

    if (currentIdx < 0)
        return 0;
    if ((NSUInteger)currentIdx >= children.count)
        return (NSInteger)children.count - 1;

    return currentIdx;
}

// MARK: - Media resolution (deterministic, with BFS fallback)

/// Walk UP the superview chain to find the cell that actually CONTAINS this UFI/button.
/// This is the cell the button belongs to — independent of which cell is currently
/// centered, so it doesn't drift with scroll timing.
static UICollectionViewCell *SPKReelsOwnEnclosingCell(UIView *view) {
    Class carouselClass = NSClassFromString(@"IGSundialViewerCarouselCell");
    Class videoCellClass = NSClassFromString(@"IGSundialViewerVideoCell");
    Class photoCellClass = NSClassFromString(@"IGSundialViewerPhotoCell");
    UIView *current = view;
    UICollectionViewCell *genericCell = nil;
    for (NSInteger depth = 0; current && depth < 25; depth++) {
        if ((carouselClass && [current isKindOfClass:carouselClass]) ||
            (videoCellClass && [current isKindOfClass:videoCellClass]) ||
            (photoCellClass && [current isKindOfClass:photoCellClass])) {
            return (UICollectionViewCell *)current;
        }
        // IG 458 may wrap the rail in a generic/hosting cell whose class
        // is none of the three known names; remember the nearest cell of
        // any kind so media resolution still has a cell to read.
        if (!genericCell && [current isKindOfClass:[UICollectionViewCell class]])
            genericCell = (UICollectionViewCell *)current;
        current = current.superview;
    }
    return genericCell;
}


static void SPKReelsCaptureMediaForCell(UICollectionViewCell *cell) {
    if (!cell)
        return;
    id media = SPKReelsMediaFromCell(cell);
    if (!media)
        return;
    objc_setAssociatedObject(cell, kSPKReelsCapturedMediaKey, media,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Stash on the rail too: the button's context view is the UFI.
    Class ufiClass = SPKReelsVerticalUFIClass();
    if (!ufiClass)
        return;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:cell];
    NSUInteger visited = 0;
    while (queue.count > 0 && visited < 600) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited++;
        if ([candidate isKindOfClass:ufiClass]) {
            objc_setAssociatedObject(candidate, kSPKReelsCapturedMediaKey, media,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }
        [queue addObjectsFromArray:candidate.subviews];
    }
}

static void SPKReelsClearCapturedMedia(id object) {
    if (object)
        objc_setAssociatedObject(object, kSPKReelsCapturedMediaKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/// Primary resolution: the UFI's OWN enclosing cell (per-button correct, timing-independent).
/// Fallback: globally-centered cell via the paging collection view, then the delegate chain.
static id SPKReelsMediaProvider(UIView *sourceView) {
    // Prefer the live cell that owns this rail. A UFI can be reused before
    // its next configure callback, so its captured association is only a
    // fallback when the rail is detached from its original cell.
    UICollectionViewCell *capturedCell = SPKReelsOwnEnclosingCell(sourceView);
    if (capturedCell) {
        id media = SPKReelsMediaFromCell(capturedCell);
        if (media) {
            objc_setAssociatedObject(capturedCell, kSPKReelsCapturedMediaKey, media,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return media; // carousel parent returned as-is; currentIndexResolver picks the child
        }
        id captured = objc_getAssociatedObject(capturedCell, kSPKReelsCapturedMediaKey);
        if (captured)
            return captured;
    }
    id captured = objc_getAssociatedObject(sourceView, kSPKReelsCapturedMediaKey);
    if (captured)
        return captured;

    // --- FALLBACK: globally-centered cell via IGUnifiedVideoCollectionView ---
    UICollectionView *pagingView = SPKReelsFindPagingCollectionView(sourceView);
    if (!pagingView && sourceView.window) {
        // The rail can be an overlay sibling of the paging view, not a
        // descendant: search the window (bounded BFS) for it.
        Class pagingClass = NSClassFromString(@"IGUnifiedVideoCollectionView");
        if (pagingClass) {
            NSMutableArray<UIView *> *queue =
                [NSMutableArray arrayWithObject:sourceView.window];
            NSUInteger visited = 0;
            while (queue.count > 0 && visited < 4000 && !pagingView) {
                UIView *candidate = queue.firstObject;
                [queue removeObjectAtIndex:0];
                visited++;
                if ([candidate isKindOfClass:pagingClass]) {
                    pagingView = (UICollectionView *)candidate;
                    break;
                }
                [queue addObjectsFromArray:candidate.subviews];
            }
        }
    }
    if (pagingView) {
        UICollectionViewCell *currentCell = SPKReelsCurrentCellFromPagingView(pagingView);
        if (currentCell) {
            id media = SPKReelsMediaFromCell(currentCell);
            if (media) {
                return media;
            }
        }
    }

    // Last resort: delegate chain
    id delegate = SPKObjectForSelector(sourceView, @"delegate");
    id media = SPKObjectForSelector(delegate, @"media");
    if (!media)
        media = SPKKVCObject(delegate, @"media");
    return media;
}

static id SPKReelsBulkMediaProvider(UIView *sourceView) {
    UICollectionViewCell *ownCell = SPKReelsOwnEnclosingCell(sourceView);
    if (ownCell) {
        id media = SPKReelsMediaFromCell(ownCell);
        Class carouselClass = NSClassFromString(@"IGSundialViewerCarouselCell");
        if (media && carouselClass && [ownCell isKindOfClass:carouselClass]) {
            NSArray *children = SPKReelsCarouselChildren(media);
            if (children.count > 1)
                return media;
        }
    }
    return SPKReelsMediaProvider(sourceView);
}

// MARK: - Current index resolution

static NSInteger SPKReelsCurrentIndexFromVerticalUFI(UIView *verticalUFIView) {
    if (!verticalUFIView)
        return -1;

    for (NSString *selectorName in @[ @"pageIndicator", @"pagingControl" ]) {
        id indicator = SPKObjectForSelector(verticalUFIView, selectorName);
        if ([indicator isKindOfClass:[UIPageControl class]])
            return (NSInteger)((UIPageControl *)indicator).currentPage;
        NSNumber *currentPageNumber = [SPKUtils numericValueForObj:indicator selectorName:@"currentPage"];
        if (currentPageNumber)
            return currentPageNumber.integerValue;
    }

    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:verticalUFIView];
    while (queue.count > 0) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([candidate isKindOfClass:[UIPageControl class]])
            return (NSInteger)((UIPageControl *)candidate).currentPage;
        for (UIView *subview in candidate.subviews)
            [queue addObject:subview];
    }

    return -1;
}

static NSInteger SPKReelsCurrentIndexForContext(UIView *sourceView) {
    // PRIMARY: this UFI's own enclosing carousel cell.
    UICollectionViewCell *ownCell = SPKReelsOwnEnclosingCell(sourceView);
    if (ownCell) {
        id parentMedia = SPKReelsMediaFromCell(ownCell);
        Class carouselClass = NSClassFromString(@"IGSundialViewerCarouselCell");
        if (carouselClass && [ownCell isKindOfClass:carouselClass] && parentMedia) {
            NSInteger carouselIndex = SPKReelsCarouselCurrentIndex(ownCell, parentMedia);
            if (carouselIndex >= 0)
                return carouselIndex;
        }
    }

    // Fallback: UFI page indicator
    NSInteger ufiIndex = SPKReelsCurrentIndexFromVerticalUFI(sourceView);
    return ufiIndex >= 0 ? ufiIndex : 0;
}

// MARK: - Caption & repost

static NSString *SPKReelsCaptionForContext(SPKActionButtonContext *context, id media, NSArray *entries, NSInteger currentIndex) {
    NSString *caption = SPKCaptionFromMediaObject(media);
    if (caption.length > 0)
        return caption;
    NSInteger idx = MAX(0, MIN((NSInteger)entries.count - 1, currentIndex));
    if (entries.count > 0) {
        id entryMedia = [entries[idx] valueForKey:@"mediaObject"];
        caption = SPKCaptionFromMediaObject(entryMedia);
    }
    return caption;
}

static BOOL SPKReelsTriggerRepost(SPKActionButtonContext *context) {
    if (!context.view)
        return NO;

    // IG 436+ renamed these to drop the leading underscore (`didTapRepostButton`);
    // older versions used `_didTapRepostButton` / `_didTapRepostButton:`. Try every
    // known variant so the action button's repost works across versions.
    NSArray<NSString *> *noArgSelectors = @[ @"didTapRepostButton", @"_didTapRepostButton" ];
    for (NSString *selectorName in noArgSelectors) {
        SEL selector = NSSelectorFromString(selectorName);
        if ([context.view respondsToSelector:selector]) {
            ((void (*)(id, SEL))objc_msgSend)(context.view, selector);
            return YES;
        }
    }

    NSArray<NSString *> *oneArgSelectors = @[ @"didTapRepostButton:", @"_didTapRepostButton:" ];
    for (NSString *selectorName in oneArgSelectors) {
        SEL selector = NSSelectorFromString(selectorName);
        if ([context.view respondsToSelector:selector]) {
            ((void (*)(id, SEL, id))objc_msgSend)(context.view, selector, nil);
            return YES;
        }
    }

    return NO;
}

// MARK: - Action context

static SPKActionButtonContext *SPKReelsActionContext(UIView *verticalUFIView) {
    SPKActionButtonContext *context = [[SPKActionButtonContext alloc] init];
    context.source = SPKActionButtonSourceReels;
    context.view = verticalUFIView;
    context.settingsTitle = SPKActionButtonTopicTitleForSource(SPKActionButtonSourceReels);
    context.supportedActions = SPKActionButtonSupportedActionsForSource(SPKActionButtonSourceReels);
    context.mediaResolver = ^id(SPKActionButtonContext *resolvedContext) {
        return SPKReelsMediaProvider(resolvedContext.view);
    };
    context.bulkMediaResolver = ^id(SPKActionButtonContext *resolvedContext) {
        return SPKReelsBulkMediaProvider(resolvedContext.view);
    };
    context.currentIndexResolver = ^NSInteger(SPKActionButtonContext *resolvedContext) {
        return SPKReelsCurrentIndexForContext(resolvedContext.view);
    };
    context.captionResolver = ^NSString *(SPKActionButtonContext *resolvedContext, id media, NSArray *entries, NSInteger currentIndex) {
        return SPKReelsCaptionForContext(resolvedContext, media, entries, currentIndex);
    };
    context.repostHandler = ^BOOL(SPKActionButtonContext *resolvedContext) {
        return SPKReelsTriggerRepost(resolvedContext);
    };
    return context;
}

// MARK: - Like-button anchor

static UIView *SPKReelsUnwrapLazy(id candidate) {
    if ([candidate isKindOfClass:[UIView class]])
        return (UIView *)candidate;
    if (candidate && [candidate respondsToSelector:@selector(viewIfLoaded)]) {
        id inner = ((id (*)(id, SEL))objc_msgSend)(candidate, @selector(viewIfLoaded));
        if ([inner isKindOfClass:[UIView class]])
            return (UIView *)inner;
    }
    return nil;
}

static BOOL SPKReelsIsDescendant(UIView *view, UIView *ancestor) {
    for (UIView *current = view; current; current = current.superview) {
        if (current == ancestor)
            return YES;
    }
    return NO;
}

// The native Like button, in UFI coordinates. ufiLikeButton is the known
// IG 436+ accessor (InstagramHeaders.h); the rest are defensive names.
static BOOL SPKReelsLikeButtonFrame(UIView *ufi, CGRect *outFrame) {
    NSMutableArray<id> *candidates = [NSMutableArray array];
    for (NSString *name in @[ @"ufiLikeButton", @"likeButton" ]) {
        id candidate = SPKObjectForSelector(ufi, name);
        if (candidate)
            [candidates addObject:candidate];
    }
    for (NSString *name in @[ @"_ufiLikeButton", @"ufiLikeButton", @"_likeButton",
                              @"likeButton", @"_lazyLikeButton", @"lazyLikeButton" ]) {
        id candidate = [SPKUtils getIvarForObj:ufi name:name.UTF8String];
        if (candidate)
            [candidates addObject:candidate];
    }
    for (id candidate in candidates) {
        UIView *view = SPKReelsUnwrapLazy(candidate);
        if (!view || view.hidden || !SPKReelsIsDescendant(view, ufi))
            continue;
        CGRect frame = [view convertRect:view.bounds toView:ufi];
        if (CGRectGetHeight(frame) >= 20.0 && CGRectGetWidth(frame) >= 20.0) {
            *outFrame = frame;
            return YES;
        }
    }
    return NO;
}

// Fallback anchor: the topmost native icon button on the rail (Like is
// first in native order). Ursta tags and text-only count buttons are
// excluded.
static BOOL SPKReelsTopmostNativeIconFrame(UIView *ufi, CGRect *outFrame) {
    CGRect best = CGRectZero;
    BOOL found = NO;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithArray:ufi.subviews];
    while (stack.count > 0) {
        UIView *sub = stack.lastObject;
        [stack removeLastObject];
        if ((sub.tag >= 921341 && sub.tag <= 921345) || sub.hidden || sub.alpha < 0.05)
            continue;
        if ([sub isKindOfClass:[UIButton class]]) {
            UIButton *button = (UIButton *)sub;
            if ([button imageForState:UIControlStateNormal] || button.currentImage ||
                button.imageView.image) {
                CGRect frame = [sub convertRect:sub.bounds toView:ufi];
                if (CGRectGetHeight(frame) >= 20.0 && CGRectGetWidth(frame) >= 20.0 &&
                    (!found || CGRectGetMinY(frame) < CGRectGetMinY(best))) {
                    best = frame;
                    found = YES;
                }
                continue;
            }
        }
        [stack addObjectsFromArray:sub.subviews];
    }
    if (found)
        *outFrame = best;
    return found;
}

// MARK: - Menu

// ابو العبد's menu spec (2026-12-15, RyukGram reference «مفروض هيجي
// تطلع»): glass blurred system menu, grouped in his exact order, and
// ONLY added-value items -- nothing already on the reels rail/interface
// is repeated («وأشياء إذا موجوده بواجهة ريلز ليش تكررها»): no repost
// (on the rail), no like/comment/share/save duplicates, no copy-post-
// link. Groups:
//   توسيع / عرض الغلاف / تشغيل الصوت / إخفاء ما يشبه هذا (submenu) /
//   إعدادات ريلز | نسخ الوصف / نسخ رابط الوسائط / نسخ الوسائط |
//   تنزيل ومشاركة / تنزيل إلى الصور / تنزيل الصوت
// Built directly instead of via SPKConfigureActionButton: the
// configurable-sections engine could hide the button outright
// (visibleActions == 0, the IG 458 defect) and its default-tap action
// meant a tap did not always open the menu. Titles are his exact
// wording (URSTA_REELS_TOOLBAR_* strings, en+ar); execution goes
// through the existing action engine.
static void SPKReelsApplyMenu(UIButton *button, UIView *ufi) {
    __weak UIView *weakUFI = ufi;

    UIAction * (^action)(NSString *, NSString *) =
        ^UIAction *(NSString *titleKey, NSString *identifier) {
            return [UIAction actionWithTitle:SPKL(titleKey)
                                       image:SPKActionButtonMenuIconForIdentifier(identifier, 22.0)
                                  identifier:nil
                                     handler:^(__unused UIAction *menuAction) {
                                         UIView *strongUFI = weakUFI;
                                         if (strongUFI)
                                             SPKExecuteActionIdentifier(
                                                 identifier, SPKReelsActionContext(strongUFI), NO);
                                     }];
        };

    // إخفاء ما يشبه هذا: submenu (arrow, as in his screenshot). No safe
    // hook into IG's recommendation feedback yet, so the submenu holds
    // one honest item that toasts unavailable instead of pretending.
    UIAction *hideSimilarUnavailable =
        [UIAction actionWithTitle:SPKL(@"URSTA_REELS_TOOLBAR_HIDE_SIMILAR_UNAVAILABLE")
                            image:[UIImage systemImageNamed:@"eye.slash"]
                       identifier:nil
                          handler:^(__unused UIAction *menuAction) {
                              SPKNotify(@"ursta_reels_hide_similar",
                                        SPKL(@"URSTA_REELS_TOOLBAR_HIDE_SIMILAR_UNAVAILABLE"),
                                        nil, @"eye.slash", SPKNotificationToneInfo);
                          }];
    UIMenu *hideSimilar =
        [UIMenu menuWithTitle:SPKL(@"URSTA_REELS_TOOLBAR_HIDE_SIMILAR")
                        image:[UIImage systemImageNamed:@"eye.slash"]
                   identifier:nil
                      options:0
                     children:@[ hideSimilarUnavailable ]];

    UIMenu *group1 = [UIMenu menuWithTitle:@""
                                     image:nil
                                identifier:nil
                                   options:UIMenuOptionsDisplayInline
                                  children:@[
                                      action(@"URSTA_REELS_TOOLBAR_EXPAND", kSPKActionExpand),
                                      action(@"URSTA_REELS_TOOLBAR_COVER", kSPKActionViewThumbnail),
                                      action(@"URSTA_REELS_TOOLBAR_AUDIO", kSPKActionPlayAudio),
                                      hideSimilar,
                                      action(@"URSTA_REELS_TOOLBAR_SETTINGS",
                                             kSPKActionOpenTopicSettings),
                                  ]];
    UIMenu *group2 = [UIMenu menuWithTitle:@""
                                     image:nil
                                identifier:nil
                                   options:UIMenuOptionsDisplayInline
                                  children:@[
                                      action(@"URSTA_REELS_TOOLBAR_COPY_CAPTION",
                                             kSPKActionCopyCaption),
                                      action(@"URSTA_REELS_TOOLBAR_COPY_MEDIA_LINK",
                                             kSPKActionCopyDownloadLink),
                                      action(@"URSTA_REELS_TOOLBAR_COPY_MEDIA",
                                             kSPKActionCopyMedia),
                                  ]];
    UIMenu *group3 = [UIMenu menuWithTitle:@""
                                     image:nil
                                identifier:nil
                                   options:UIMenuOptionsDisplayInline
                                  children:@[
                                      action(@"URSTA_REELS_TOOLBAR_DOWNLOAD_SHARE",
                                             kSPKActionDownloadShare),
                                      action(@"URSTA_REELS_TOOLBAR_DOWNLOAD_PHOTOS",
                                             kSPKActionDownloadGallery),
                                      action(@"URSTA_REELS_TOOLBAR_DOWNLOAD_AUDIO",
                                             kSPKActionDownloadAudio),
                                  ]];

    button.menu = [UIMenu menuWithTitle:@"" children:@[ group1, group2, group3 ]];
    button.showsMenuAsPrimaryAction = YES;
}

// Fallback (2.7.7, «زر تخصيصات ما يشتغل داخل وجهة ريلز»): if the
// primary-action UIMenu does not present on tap (menu interaction
// swallowed by the reels cell's own gestures / presentation failing
// silently), a tap gesture on the button presents the same grouped
// items as an action sheet. The gesture does not cancel touches, so
// the native menu still wins when it works; the sheet only appears
// when no context menu is on screen shortly after the tap.
static BOOL SPKReelsContextMenuOnScreen(void) {
    UIViewController *presenter = topMostController();
    for (UIViewController *vc = presenter; vc; vc = vc.presentedViewController) {
        if ([NSStringFromClass([vc class]) containsString:@"ContextMenu"])
            return YES;
    }
    return NO;
}

static void SPKReelsPresentFallbackSheet(UIButton *button, UIView *ufi) {
    if (!ufi || SPKReelsContextMenuOnScreen())
        return;
    UIViewController *presenter = topMostController();
    if (!presenter || presenter.presentedViewController ||
        presenter.isBeingPresented || !presenter.view.window)
        return;
    __weak UIView *weakUFI = ufi;
    UIAlertController *sheet =
        [UIAlertController alertControllerWithTitle:nil
                                            message:nil
                                     preferredStyle:UIAlertControllerStyleActionSheet];
    void (^add)(NSString *, NSString *) = ^(NSString *titleKey, NSString *identifier) {
        [sheet addAction:[UIAlertAction actionWithTitle:SPKL(titleKey)
                                                  style:UIAlertActionStyleDefault
                                                handler:^(__unused UIAlertAction *a) {
                                                    UIView *strongUFI = weakUFI;
                                                    if (strongUFI)
                                                        SPKExecuteActionIdentifier(
                                                            identifier,
                                                            SPKReelsActionContext(strongUFI), NO);
                                                }]];
    };
    add(@"URSTA_REELS_TOOLBAR_EXPAND", kSPKActionExpand);
    add(@"URSTA_REELS_TOOLBAR_COVER", kSPKActionViewThumbnail);
    add(@"URSTA_REELS_TOOLBAR_AUDIO", kSPKActionPlayAudio);
    [sheet addAction:[UIAlertAction actionWithTitle:SPKL(@"URSTA_REELS_TOOLBAR_HIDE_SIMILAR")
                                              style:UIAlertActionStyleDefault
                                            handler:^(__unused UIAlertAction *a) {
                                                SPKNotify(@"ursta_reels_hide_similar",
                                                          SPKL(@"URSTA_REELS_TOOLBAR_HIDE_SIMILAR_UNAVAILABLE"),
                                                          nil, @"eye.slash",
                                                          SPKNotificationToneInfo);
                                            }]];
    add(@"URSTA_REELS_TOOLBAR_SETTINGS", kSPKActionOpenTopicSettings);
    add(@"URSTA_REELS_TOOLBAR_COPY_CAPTION", kSPKActionCopyCaption);
    add(@"URSTA_REELS_TOOLBAR_COPY_MEDIA_LINK", kSPKActionCopyDownloadLink);
    add(@"URSTA_REELS_TOOLBAR_COPY_MEDIA", kSPKActionCopyMedia);
    add(@"URSTA_REELS_TOOLBAR_DOWNLOAD_SHARE", kSPKActionDownloadShare);
    add(@"URSTA_REELS_TOOLBAR_DOWNLOAD_PHOTOS", kSPKActionDownloadGallery);
    add(@"URSTA_REELS_TOOLBAR_DOWNLOAD_AUDIO", kSPKActionDownloadAudio);
    [sheet addAction:[UIAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_CANCEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    sheet.popoverPresentationController.sourceView = button;
    sheet.popoverPresentationController.sourceRect = button.bounds;
    [presenter presentViewController:sheet animated:YES completion:nil];
}

@interface SPKReelsButtonTapFallback : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIButton *button;
@property (nonatomic, weak) UIView *ufi;
@property (nonatomic) NSUInteger tapGeneration;
@end

@implementation SPKReelsButtonTapFallback
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
- (void)handleTap:(UITapGestureRecognizer *)recognizer {
    UIButton *button = self.button;
    UIView *ufi = self.ufi;
    if (!button || !ufi)
        return;
    NSUInteger generation = ++self.tapGeneration;
    // Give the primary-action menu first chance to present.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       if (self.tapGeneration == generation && button.window && ufi.window)
                           SPKReelsPresentFallbackSheet(button, ufi);
                   });
}

- (void)menuWillDisplay {
    self.tapGeneration++;
}
@end

static const void *kSPKReelsTapFallbackKey = &kSPKReelsTapFallbackKey;

static void SPKReelsEnsureTapFallback(UIButton *button, UIView *ufi) {
    SPKReelsButtonTapFallback *fallback =
        objc_getAssociatedObject(button, kSPKReelsTapFallbackKey);
    if (!fallback) {
        fallback = [SPKReelsButtonTapFallback new];
        fallback.button = button;
        UITapGestureRecognizer *tap =
            [[UITapGestureRecognizer alloc] initWithTarget:fallback
                                                    action:@selector(handleTap:)];
        tap.cancelsTouchesInView = NO;
        tap.delegate = fallback;
        [button addGestureRecognizer:tap];
        objc_setAssociatedObject(button, kSPKReelsTapFallbackKey, fallback,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    __weak SPKReelsButtonTapFallback *weakFallback = fallback;
    if ([button isKindOfClass:[SPKChromeButton class]]) {
        ((SPKChromeButton *)button).menuWillDisplayHandler = ^{
            [weakFallback menuWillDisplay];
        };
    }
    // Always point at the CURRENT owning UFI and invalidate any delayed
    // fallback from the previous reel.
    if (fallback.ufi != ufi)
        fallback.tapGeneration++;
    fallback.ufi = ufi;
}

// MARK: - Installer

static UIButton *SPKReelsExistingActionButton(UIView *ufi) {
    UIButton *button = objc_getAssociatedObject(ufi, kSPKReelsActionButtonAssocKey);
    if ([button isKindOfClass:[UIButton class]])
        return button;
    // Same-process leftover from an older build, found by tag in the rail.
    UIView *tagged = [ufi viewWithTag:kSPKReelsActionButtonTag];
    return [tagged isKindOfClass:[UIButton class]] ? (UIButton *)tagged : nil;
}

static void SPKRemoveReelsActionButton(UIView *ufi) {
    UIButton *button = SPKReelsExistingActionButton(ufi);
    // Cell reuse can hand the button to the next reel's UFI before the
    // old UFI's window-loss fires; only the owning UFI may remove it.
    SPKReelsWeakViewReference *ownerReference =
        objc_getAssociatedObject(button, kSPKReelsActionButtonOwnerKey);
    UIView *owner = [ownerReference isKindOfClass:[SPKReelsWeakViewReference class]]
        ? ownerReference.view : nil;
    if (!owner || owner == ufi)
        [button removeFromSuperview];
    objc_setAssociatedObject(ufi, kSPKReelsActionButtonAssocKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SPKInstallReelsActionButton(UIView *ufi) {
    if (!ufi)
        return;
    if (![SPKUtils getBoolPref:@"reels_action_btn"]) {
        SPKRemoveReelsActionButton(ufi);
        return;
    }

    // Target frame in UFI coordinates: directly above Like (falling back
    // to above the topmost native icon, then above the rail's top edge).
    CGRect anchorFrame = CGRectZero;
    BOOL hasAnchor = SPKReelsLikeButtonFrame(ufi, &anchorFrame) ||
                     SPKReelsTopmostNativeIconFrame(ufi, &anchorFrame);
    if (!hasAnchor && CGRectGetWidth(ufi.bounds) <= 0)
        return; // rail not laid out yet; next layout pass retries
    CGFloat centerX = hasAnchor ? CGRectGetMidX(anchorFrame) : CGRectGetMidX(ufi.bounds);
    CGFloat bottomY = hasAnchor ? CGRectGetMinY(anchorFrame) - kSPKReelsActionButtonGapAboveLike
                                : -kSPKReelsActionButtonGapAboveLike;
    CGRect frame = CGRectMake(centerX - kSPKReelsActionButtonSize / 2.0,
                              bottomY - kSPKReelsActionButtonSize,
                              kSPKReelsActionButtonSize, kSPKReelsActionButtonSize);

    // Host in the nearest ancestor whose bounds fully contain the frame.
    // A subview poking above its parent's bounds renders (unclipped) but
    // does NOT receive touches — the old above-the-UFI placement could
    // be visible yet dead. Frame-based throughout, so a stack-view rail
    // cannot collapse or relocate the button; re-anchored to Like's
    // frame on every layout pass.
    UIView *host = ufi;
    for (NSInteger depth = 0; depth < 12; depth++) {
        // Host must contain the frame AND every ancestor above it must
        // contain the button centre, otherwise hit testing stops at
        // that ancestor and the visible button is dead to taps (the
        // 2.7.5 «ما يشتغل» defect: climbing stopped at the collection
        // view / first containing ancestor without checking above it).
        BOOL contained = CGRectContainsRect(host.bounds, frame);
        if (contained) {
            CGPoint centerInHost = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
            for (UIView *ancestor = host.superview; ancestor;
                 ancestor = ancestor.superview) {
                CGPoint centerInAncestor = [host convertPoint:centerInHost
                                                       toView:ancestor];
                if (!CGRectContainsPoint(ancestor.bounds, centerInAncestor)) {
                    contained = NO;
                    break;
                }
                if ([ancestor isKindOfClass:[UIWindow class]])
                    break;
            }
        }
        if (contained)
            break;
        UIView *parent = host.superview;
        if (!parent || [parent isKindOfClass:[UIWindow class]])
            break;
        frame = [host convertRect:frame toView:parent];
        host = parent;
    }

    UIButton *button = SPKReelsExistingActionButton(ufi);
    if (!button) {
        button = SPKActionButtonWithTag(host, kSPKReelsActionButtonTag);
        objc_setAssociatedObject(ufi, kSPKReelsActionButtonAssocKey, button,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SPKReelsWeakViewReference *ownerReference =
        objc_getAssociatedObject(button, kSPKReelsActionButtonOwnerKey);
    if (![ownerReference isKindOfClass:[SPKReelsWeakViewReference class]]) {
        ownerReference = [SPKReelsWeakViewReference new];
        objc_setAssociatedObject(button, kSPKReelsActionButtonOwnerKey, ownerReference,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    ownerReference.view = ufi;
    if (button.superview != host) {
        [button removeFromSuperview];
        [host addSubview:button];
    }
    button.translatesAutoresizingMaskIntoConstraints = YES;
    if (!CGRectEqualToRect(button.frame, frame))
        button.frame = frame;
    button.hidden = NO;
    button.alpha = 1.0;
    button.enabled = YES;
    button.userInteractionEnabled = YES;
    SPKActionButtonContext *buttonContext = SPKActionButtonContextFromButton(button);
    if (buttonContext.source != SPKActionButtonSourceReels || buttonContext.view != ufi)
        SPKSetActionButtonContext(button, SPKReelsActionContext(ufi));
    SPKReelsEnsureTapFallback(button, ufi);
    button.layer.zPosition = 1000.0;
    if (host.subviews.lastObject != button)
        [host bringSubviewToFront:button];

    // Menu rebuilt only when the reel (or PiP pref) changes; layout
    // passes during scroll stay a frame compare.
    id media = SPKReelsMediaProvider(ufi);
    // UFI pointer included: on cell reuse the same media can return
    // with a new UFI, and the menu handlers capture the UFI weakly --
    // a signature without it kept a menu whose actions were dead.
    NSString *signature = [NSString stringWithFormat:@"%p:%p:%ld:%d", ufi, media,
                                                     (long)SPKReelsCurrentIndexForContext(ufi),
                                                     SPKUrstaPiPEnabledForReelsMenu() ? 1 : 0];
    if (!button.menu || !button.showsMenuAsPrimaryAction ||
        ![signature isEqualToString:objc_getAssociatedObject(button,
                                                             kSPKReelsActionButtonMenuSignatureKey)]) {
        SPKReelsApplyMenu(button, ufi);
        objc_setAssociatedObject(button, kSPKReelsActionButtonMenuSignatureKey, signature,
                                 OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    SPKApplyGlassButtonStyleWithIcon(button, [SPKAssetUtils reelsOptionsIcon]);
    button.backgroundColor = UIColor.clearColor;
    button.layer.borderWidth = 0.0;
    button.layer.shadowOpacity = 0.0;
    if ([button isKindOfClass:[SPKChromeButton class]]) {
        SPKChromeButton *chromeButton = (SPKChromeButton *)button;
        chromeButton.bubbleColor = UIColor.clearColor;
        chromeButton.bubbleEffect = nil;
        chromeButton.iconView.layer.shadowOpacity = 0.0;
    }
}

%group SPKReelsActionButtonHooks

%hook IGSundialViewerVerticalUFI
// Verified in IG 458 binary strings (2026-12-16). IG calls this when it
// (re)configures the rail for a reel: capture that reel's media now,
// while the enclosing cell still holds it.
- (void)updateUFIWithButtonsConfig:(id)config
          interactionCountProvider:(id)provider {
    %orig;
    UIView *ufi = (UIView *)self;
    UICollectionViewCell *cell = SPKReelsOwnEnclosingCell(ufi);
    if (cell) {
        SPKReelsCaptureMediaForCell(cell);
    } else {
        id media = SPKReelsMediaFromObjectGraph(ufi, 2);
        if (media)
            objc_setAssociatedObject(ufi, kSPKReelsCapturedMediaKey, media,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
- (void)layoutSubviews {
    %orig;
    SPK_PERF_SCOPE(@"ReelsActionButton.layoutSubviews");
    UIView *ufi = (UIView *)self;
    SPKInstallReelsActionButton(ufi);
    // Repost repair rides this layout hook too: if HideRepostButton's
    // own group failed to bind, the icon still gets ensured per layout.
    SPKUrstaEnsureReelsRepostRail(ufi);
}
- (void)didMoveToWindow {
    %orig;
    UIView *ufi = (UIView *)self;
    if (ufi.window) {
        SPKInstallReelsActionButton(ufi);
        SPKUrstaEnsureReelsRepostRail(ufi);
    } else {
        // The button may be hosted in an ancestor (above-Like frame
        // outside the rail's bounds); don't leave it behind on reuse.
        SPKRemoveReelsActionButton(ufi);
    }
}
%end

%end


// Cell capture: layout/window-entry is the configure-adjacent moment the
// media ivar is populated; prepareForReuse clears the stash so a reused
// cell can never serve the previous reel. Class names verified in the
// IG 458 binary (2026-12-16); each group binds only if its class exists.
%group SPKReelsVideoCellCaptureHooks
%hook IGSundialViewerVideoCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (!objc_getAssociatedObject(cell, kSPKReelsCapturedMediaKey))
        SPKReelsCaptureMediaForCell(cell);
}
- (void)prepareForReuse {
    %orig;
    SPKReelsClearCapturedMedia(self);
}
%end
%end

%group SPKReelsPhotoCellCaptureHooks
%hook IGSundialViewerPhotoCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (!objc_getAssociatedObject(cell, kSPKReelsCapturedMediaKey))
        SPKReelsCaptureMediaForCell(cell);
}
- (void)prepareForReuse {
    %orig;
    SPKReelsClearCapturedMedia(self);
}
%end
%end

%group SPKReelsCarouselCellCaptureHooks
%hook IGSundialViewerCarouselCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (!objc_getAssociatedObject(cell, kSPKReelsCapturedMediaKey))
        SPKReelsCaptureMediaForCell(cell);
}
- (void)prepareForReuse {
    %orig;
    SPKReelsClearCapturedMedia(self);
}
%end
%end

// Belt-and-braces rail scan: if the UFI class was not registered when the
// surface hooks installed (so the group above never bound), a plain
// UIView didMoveToWindow check still catches every rail that reaches a
// window and installs both buttons directly. Cheap: one cached class
// compare per view that enters a window; the class lookup retries only
// until it first resolves.
%group SPKReelsRailFallbackHooks

%hook UIView
- (void)didMoveToWindow {
    %orig;
    static Class ufiClass;
    if (!ufiClass)
        ufiClass = SPKReelsVerticalUFIClass();
    if (!ufiClass || ![self isKindOfClass:ufiClass])
        return;
    UIView *ufi = (UIView *)self;
    if (!ufi.window) {
        SPKRemoveReelsActionButton(ufi);
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!ufi.window)
            return;
        SPKInstallReelsActionButton(ufi);
        SPKUrstaEnsureReelsRepostRail(ufi);
    });
}
%end

%end

extern "C" void SPKInstallReelsActionButtonHooksIfEnabled(void) {
    // Always install (the installer itself gates on reels_action_btn and
    // removes the button while off): gating hook installation on the pref
    // meant a pref that read NO at surface-install time — or was toggled
    // on later — left the rail without a download button until relaunch.
    static dispatch_once_t fallbackOnceToken;
    dispatch_once(&fallbackOnceToken, ^{
        %init(SPKReelsRailFallbackHooks);
    });

    // IG 436+ renamed the Reels UFI class to a Swift-mangled symbol; resolve it at
    // runtime and bind the hook group to it. Bail (without burning the once token)
    // if the class isn't registered yet so a later pass can retry.
    Class ufiClass = SPKReelsVerticalUFIClass();
    if (!ufiClass)
        return;

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKReelsActionButtonHooks, IGSundialViewerVerticalUFI = ufiClass);
        Class videoCell = NSClassFromString(@"IGSundialViewerVideoCell");
        if (videoCell)
            %init(SPKReelsVideoCellCaptureHooks,
                  IGSundialViewerVideoCell = videoCell);
        Class photoCell = NSClassFromString(@"IGSundialViewerPhotoCell");
        if (photoCell)
            %init(SPKReelsPhotoCellCaptureHooks,
                  IGSundialViewerPhotoCell = photoCell);
        Class carouselCell = NSClassFromString(@"IGSundialViewerCarouselCell");
        if (carouselCell)
            %init(SPKReelsCarouselCellCaptureHooks,
                  IGSundialViewerCarouselCell = carouselCell);
    });
}

