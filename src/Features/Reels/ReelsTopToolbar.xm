#import <objc/message.h>
#import <objc/runtime.h>

#import "../../InstagramHeaders.h"
#import "../../Shared/ActionButton/ActionButtonCore.h"
#import "../../Shared/UI/SPKNotificationCenter.h"
#import "../../Shared/i18n/SPKStrings.h"
#import "../../Utils.h"

// RyukGram-style Reels top toolbar: a gold icon row under the Reels header
// (menu, download/share, back/forward history arrows, رجوع) plus a menu
// sheet wired to the existing action-button engine.

FOUNDATION_EXPORT SPKActionButtonContext *SPKReelsToolbarActionContext(UIView *verticalUFIView);

static NSInteger const kSPKReelsToolbarTag = 921343;
static NSString *const kSPKReelsToolbarPref = @"ursta_reels_top_toolbar";

static UIColor *SPKReelsToolbarGold(void) {
    return [UIColor colorWithRed:0.98 green:0.78 blue:0.16 alpha:1.0];
}

// MARK: - Lookup helpers

static UIView *SPKReelsToolbarFindView(UIView *root, Class cls) {
    if (!root || !cls)
        return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    while (queue.count > 0) {
        UIView *candidate = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([candidate isKindOfClass:cls])
            return candidate;
        [queue addObjectsFromArray:candidate.subviews];
    }
    return nil;
}

static UIView *SPKReelsToolbarWindowRoot(UIView *view) {
    return view.window ?: view;
}

static SPKActionButtonContext *SPKReelsToolbarContext(UIView *toolbar) {
    UIView *ufi = SPKReelsToolbarFindView(SPKReelsToolbarWindowRoot(toolbar), SPKReelsVerticalUFIClass());
    if (!ufi)
        return nil;
    SPKActionButtonContext *context = SPKReelsToolbarActionContext(ufi);
    // Present sheets from the topmost controller, not the UFI's owner.
    UIViewController *top = topMostController();
    if (top)
        context.controller = top;
    return context;
}

static void SPKReelsToolbarToast(NSString *title) {
    SPKNotify(@"ursta_reels_toolbar", title, nil, @"info_filled", SPKNotificationToneInfo);
}

static void SPKReelsToolbarRunAction(UIView *toolbar, NSString *identifier) {
    SPKActionButtonContext *context = SPKReelsToolbarContext(toolbar);
    if (!context || !SPKExecuteActionIdentifier(identifier, context, NO))
        SPKReelsToolbarToast(SPKL(@"URSTA_REELS_TOOLBAR_UNAVAILABLE"));
}

// نسخ الرابط: the post permalink from the media shortcode; falls back to the
// direct media link when the code isn't readable.
static void SPKReelsToolbarCopyPostLink(UIView *toolbar) {
    SPKActionButtonContext *context = SPKReelsToolbarContext(toolbar);
    id media = context.mediaResolver ? context.mediaResolver(context) : nil;
    NSString *code = nil;
    for (NSString *key in @[ @"code", @"shortCode", @"shortcode" ]) {
        id value = SPKKVCObject(media, key);
        if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
            code = value;
            break;
        }
    }
    if (code.length > 0) {
        UIPasteboard.generalPasteboard.string =
            [NSString stringWithFormat:@"https://www.instagram.com/reel/%@/", code];
        SPKNotify(@"ursta_reels_toolbar", SPKL(@"URSTA_REELS_TOOLBAR_LINK_COPIED"), nil,
                  @"copy_filled", SPKNotificationToneSuccess);
        return;
    }
    SPKReelsToolbarRunAction(toolbar, kSPKActionCopyDownloadLink);
}

// MARK: - History arrows / back

static void SPKReelsToolbarPage(UIView *toolbar, NSInteger direction) {
    Class pagingClass = NSClassFromString(@"IGUnifiedVideoCollectionView");
    UICollectionView *paging =
        (UICollectionView *)SPKReelsToolbarFindView(SPKReelsToolbarWindowRoot(toolbar), pagingClass);
    if (!paging || paging.bounds.size.height <= 0) {
        SPKReelsToolbarToast(SPKL(@"URSTA_REELS_TOOLBAR_UNAVAILABLE"));
        return;
    }
    CGFloat pageHeight = paging.bounds.size.height;
    CGFloat target = round(paging.contentOffset.y / pageHeight) * pageHeight + direction * pageHeight;
    target = MAX(0, MIN(target, paging.contentSize.height - pageHeight));
    [paging setContentOffset:CGPointMake(paging.contentOffset.x, target) animated:YES];
}

static void SPKReelsToolbarGoBack(UIView *toolbar) {
    UIViewController *top = topMostController();
    if (top.navigationController && top.navigationController.viewControllers.count > 1) {
        [top.navigationController popViewControllerAnimated:YES];
    } else if (top.presentingViewController) {
        [top dismissViewControllerAnimated:YES completion:nil];
    } else {
        // Reels tab root: nothing to pop — honest feedback instead of a dead tap.
        SPKReelsToolbarToast(SPKL(@"URSTA_REELS_TOOLBAR_AT_START"));
    }
}

// MARK: - Menu sheet

static void SPKReelsToolbarShowMenu(UIView *toolbar) {
    UIViewController *top = topMostController();
    if (!top)
        return;
    __weak UIView *weakToolbar = toolbar;
    UIAlertController *sheet =
        [UIAlertController alertControllerWithTitle:nil message:nil
                                     preferredStyle:UIAlertControllerStyleActionSheet];

    void (^add)(NSString *, NSString *, void (^)(void)) =
        ^(NSString *titleKey, NSString *symbol, void (^handler)(void)) {
            UIAlertAction *action = [UIAlertAction actionWithTitle:SPKL(titleKey)
                                                             style:UIAlertActionStyleDefault
                                                           handler:^(__unused UIAlertAction *a) {
                                                               if (handler)
                                                                   handler();
                                                           }];
            UIImage *icon = [UIImage systemImageNamed:symbol];
            if (icon)
                [action setValue:icon forKey:@"image"];
            [sheet addAction:action];
        };
    void (^run)(NSString *) = ^(NSString *identifier) {
        SPKReelsToolbarRunAction(weakToolbar, identifier);
    };

    add(@"URSTA_REELS_TOOLBAR_EXPAND", @"arrow.up.left.and.arrow.down.right", ^{ run(kSPKActionExpand); });
    add(@"URSTA_REELS_TOOLBAR_COVER", @"photo", ^{ run(kSPKActionViewThumbnail); });
    add(@"URSTA_REELS_TOOLBAR_AUDIO", @"music.note", ^{ run(kSPKActionPlayAudio); });
    add(@"URSTA_REELS_TOOLBAR_REPOST", @"arrow.2.squarepath", ^{ run(kSPKActionRepost); });
    // No safe "hide similar" hook exists yet — say so instead of faking it.
    add(@"URSTA_REELS_TOOLBAR_HIDE_SIMILAR", @"eye.slash", ^{
        SPKReelsToolbarToast(SPKL(@"URSTA_REELS_TOOLBAR_HIDE_SIMILAR_UNAVAILABLE"));
    });
    add(@"URSTA_REELS_TOOLBAR_SETTINGS", @"gearshape", ^{ run(kSPKActionOpenTopicSettings); });
    add(@"URSTA_REELS_TOOLBAR_COPY_LINK", @"link", ^{ SPKReelsToolbarCopyPostLink(weakToolbar); });
    add(@"URSTA_REELS_TOOLBAR_COPY_CAPTION", @"text.quote", ^{ run(kSPKActionCopyCaption); });
    add(@"URSTA_REELS_TOOLBAR_COPY_MEDIA_LINK", @"link.circle", ^{ run(kSPKActionCopyDownloadLink); });
    add(@"URSTA_REELS_TOOLBAR_COPY_MEDIA", @"doc.on.doc", ^{ run(kSPKActionCopyMedia); });
    add(@"URSTA_REELS_TOOLBAR_DOWNLOAD_SHARE", @"square.and.arrow.up", ^{ run(kSPKActionDownloadShare); });
    [sheet addAction:[UIAlertAction actionWithTitle:SPKL(@"ALERT_ACTION_CANCEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    sheet.popoverPresentationController.sourceView = toolbar;
    sheet.popoverPresentationController.sourceRect = toolbar.bounds;
    [top presentViewController:sheet animated:YES completion:nil];
}

// MARK: - Toolbar view

@interface SPKReelsTopToolbar : UIView
@end

@implementation SPKReelsTopToolbar

- (UIButton *)buttonWithSymbol:(NSString *)symbol title:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tintColor = SPKReelsToolbarGold();
    if (symbol) {
        UIImageSymbolConfiguration *config =
            [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightRegular];
        [button setImage:[UIImage systemImageNamed:symbol withConfiguration:config]
                forState:UIControlStateNormal];
    }
    if (title) {
        [button setTitle:title forState:UIControlStateNormal];
        [button setTitleColor:SPKReelsToolbarGold() forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    }
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.widthAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    [button.heightAnchor constraintEqualToConstant:44].active = YES;
    return button;
}

- (instancetype)init {
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    self.tag = kSPKReelsToolbarTag;
    self.backgroundColor = UIColor.clearColor;

    UIButton *menu = [self buttonWithSymbol:@"ellipsis.circle" title:nil action:@selector(menuTapped)];
    UIButton *share = [self buttonWithSymbol:@"square.and.arrow.up" title:nil action:@selector(shareTapped)];
    UIButton *prev = [self buttonWithSymbol:@"arrow.uturn.backward.circle" title:nil action:@selector(prevTapped)];
    UIButton *next = [self buttonWithSymbol:@"arrow.uturn.forward.circle" title:nil action:@selector(nextTapped)];
    UIButton *back = [self buttonWithSymbol:@"chevron.forward" title:SPKL(@"URSTA_REELS_TOOLBAR_BACK")
                                     action:@selector(backTapped)];
    // رجوع label sits before its chevron, matching the reference layout.
    back.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;

    UIStackView *leading = [[UIStackView alloc] initWithArrangedSubviews:@[ menu, share, prev, next ]];
    leading.axis = UILayoutConstraintAxisHorizontal;
    leading.spacing = 6;
    leading.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:leading];
    [self addSubview:back];
    [NSLayoutConstraint activateConstraints:@[
        [leading.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:10],
        [leading.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [back.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-10],
        [back.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];
    return self;
}

- (void)menuTapped { SPKReelsToolbarShowMenu(self); }
- (void)shareTapped { SPKReelsToolbarRunAction(self, kSPKActionDownloadShare); }
- (void)prevTapped { SPKReelsToolbarPage(self, -1); }
- (void)nextTapped { SPKReelsToolbarPage(self, 1); }
- (void)backTapped { SPKReelsToolbarGoBack(self); }

@end

// MARK: - Installer

static void SPKInstallReelsTopToolbar(UIView *bar) {
    if (!bar.superview)
        return;
    UIView *existing = [bar.superview viewWithTag:kSPKReelsToolbarTag];
    if (![SPKUtils getBoolPref:kSPKReelsToolbarPref] ||
        [SPKUtils getBoolPref:@"reels_hide_header"]) {
        [existing removeFromSuperview];
        return;
    }
    if (existing)
        return;
    SPKReelsTopToolbar *toolbar = [[SPKReelsTopToolbar alloc] init];
    toolbar.translatesAutoresizingMaskIntoConstraints = NO;
    [bar.superview addSubview:toolbar];
    [NSLayoutConstraint activateConstraints:@[
        [toolbar.topAnchor constraintEqualToAnchor:bar.bottomAnchor constant:2],
        [toolbar.leadingAnchor constraintEqualToAnchor:bar.superview.leadingAnchor],
        [toolbar.trailingAnchor constraintEqualToAnchor:bar.superview.trailingAnchor],
        [toolbar.heightAnchor constraintEqualToConstant:46],
    ]];
    bar.superview.clipsToBounds = NO;
    [bar.superview bringSubviewToFront:toolbar];
}

%group SPKReelsTopToolbarHooks

%hook _TtC33IGSundialViewerNavigationBarSwift28IGSundialViewerNavigationBar
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window)
        SPKInstallReelsTopToolbar((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    SPKInstallReelsTopToolbar((UIView *)self);
}
%end

%hook IGSundialViewerNavigationBarOld
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window)
        SPKInstallReelsTopToolbar((UIView *)self);
}
- (void)layoutSubviews {
    %orig;
    SPKInstallReelsTopToolbar((UIView *)self);
}
%end

%end

extern "C" void SPKInstallReelsTopToolbarHooksIfEnabled(void) {
    if (![SPKUtils getBoolPref:kSPKReelsToolbarPref])
        return;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKReelsTopToolbarHooks);
    });
}
