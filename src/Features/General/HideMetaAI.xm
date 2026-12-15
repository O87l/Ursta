#import "../../InstagramHeaders.h"
#import <objc/runtime.h>
#import "../../Utils.h"
#import "../../App/SPKPerfMeter.h"

static inline BOOL SPKHideMetaAIDirect(void) {
    return [SPKUtils getBoolPref:@"general_hide_meta_ai_msgs"];
}

static inline BOOL SPKHideMetaAIExplore(void) {
    return [SPKUtils getBoolPref:@"general_hide_meta_ai_explore"];
}

static inline BOOL SPKHideMetaAIComments(void) {
    return [SPKUtils getBoolPref:@"general_hide_meta_ai_comments"];
}

static inline BOOL SPKHideMetaAICreation(void) {
    return [SPKUtils getBoolPref:@"general_hide_meta_ai_creation"];
}

// KVC on IG private config objects throws NSUnknownKeyException when a key
// is renamed/removed in a new IG build -- that crash fires exactly when the
// surface (e.g. comments) opens. Never let it escape.
static void SPKSafeSetValue(id obj, id value, NSString *key) {
    if (!obj || !key) return;
    @try { [obj setValue:value forKey:key]; } @catch (__unused NSException *e) {}
}
static id SPKSafeValue(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try { return [obj valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}

// MSHookIvar on a renamed/absent ivar reinterprets offset 0 (the isa
// pointer) as the value — messaging that crashes, and @try cannot catch it.
// Read object ivars through the type-checked helper and scalar ivars only
// when the type encoding matches the width being read.
static id SPKSafeObjectIvar(id obj, const char *name) {
    return [SPKUtils getIvarForObj:obj name:name];
}
static long long SPKSafeIntegerIvar(id obj, const char *name, long long fallback) {
    if (!obj || !name || object_isClass(obj))
        return fallback;
    Ivar ivar = class_getInstanceVariable(object_getClass(obj), name);
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (!type)
        return fallback;
    const char *base = (const char *)(__bridge void *)obj + ivar_getOffset(ivar);
    switch (type[0]) {
    case 'q': case 'l': return *(const long long *)base;
    case 'Q': case 'L': return (long long)*(const unsigned long long *)base;
    case 'i': return *(const int *)base;
    case 'I': return *(const unsigned int *)base;
    case 's': return *(const short *)base;
    case 'S': return *(const unsigned short *)base;
    case 'c': case 'B': return *(const signed char *)base;
    case 'C': return *(const unsigned char *)base;
    default: return fallback;
    }
}

static inline BOOL SPKHideMetaAIGlobal(void) {
    return [SPKUtils getBoolPref:@"general_hide_meta_ai_global"];
}

%group SPKHideMetaAIHooks

// Direct

// Meta AI button functionality on direct search bar
%hook IGDirectInboxViewController
- (void)searchBarMetaAIButtonTappedOnSearchBar:(id)arg1 {
    if (SPKHideMetaAIDirect()) {
        SPKLog(@"General", @"[Sparkle] Hiding meta ai: direct search bar functionality");

        return;
    }

    return %orig;
}
%end

// AI agents in direct new message view
%hook IGDirectRecipientGenAIBotsResult
- (id)initWithGenAIBots:(id)arg1 lastFetchedTimestamp:(id)arg2 {
    if (SPKHideMetaAIDirect()) {
        SPKLog(@"General", @"[Sparkle] Hiding meta ai: direct recipient ai agents");
        // Empty result, never a nil init (callers may collect it).
        if ([arg1 isKindOfClass:[NSArray class]])
            return %orig(@[], arg2);
    }

    return %orig;
}
%end

// Meta AI in message composer
%hook IGDirectCommandSystemListViewController
- (id)objectsForListAdapter:(id)arg1 {
    id originalObjs = %orig();
    if (![originalObjs isKindOfClass:[NSArray class]] || !SPKHideMetaAIDirect())
        return originalObjs;
    @try {
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (id obj in originalObjs) {
        BOOL shouldHide = NO;

        if (SPKHideMetaAIDirect()) {

            if ([obj isKindOfClass:%c(IGDirectCommandSystemViewModel)]) {
                IGDirectCommandSystemViewModel *typedObj = (IGDirectCommandSystemViewModel *)obj;
                IGDirectCommandSystemRow *cmdSystemRow = (IGDirectCommandSystemRow *)[typedObj row];

                IGDirectCommandSystemResult *_commandResult_command = SPKSafeObjectIvar(cmdSystemRow, "_commandResult_command");

                if (_commandResult_command != nil) {

                    // Meta AI
                    if ([[_commandResult_command title] isEqualToString:@"Meta AI"]) {
                        SPKLog(@"General", @"[Sparkle] Hiding meta ai: direct message composer suggestion");

                        shouldHide = YES;
                    }

                    // Meta AI (Imagine)
                    else if ([[_commandResult_command commandString] hasPrefix:@"/imagine"]) {
                        SPKLog(@"General", @"[Sparkle] Hiding meta ai: direct message composer /imagine suggestion");

                        shouldHide = YES;
                    }
                }
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return [filteredObjs copy];
    } @catch (__unused NSException *exception) {
        return originalObjs;
    }
}
%end

// Suggested AI chats in direct inbox header
%hook IGDirectInboxNavigationHeaderView
- (id)initWithFrame:(CGRect)arg1
                title:(id)arg2
            titleView:(id)arg3
    directInboxConfig:(IGDirectInboxConfig *)config
          userSession:(id)arg5
      loggingDelegate:(id)arg6 {
    if (SPKHideMetaAIDirect()) {
        SPKLog(@"General", @"[Sparkle] Hiding meta ai: suggested ai chats in direct inbox header");

        // @NO, never setValue:0 — 0 is a nil pointer, and KVC nil into a
        // scalar property throws. And never [config copy]: a config that
        // does not copy cleanly on a new IG build hands the initializer a
        // nil/wrong-typed config on a surface that opens constantly.
        SPKSafeSetValue(config, @NO, @"shouldShowAIChatsEntrypointButton");
    }

    return %orig(arg1, arg2, arg3, config, arg5, arg6);
}
%end

// Meta AI "imagine" in media picker
%hook IGDirectMediaPickerViewController
- (id)initWithUserSession:(id)arg1
                    config:(IGDirectMediaPickerConfig *)config
              capabilities:(id)arg3
            threadMetadata:(id)arg4
             messageSender:(id)arg5
     threadAnalyticsLogger:(id)arg6
      multimodalPerfLogger:(id)arg7
      localSendSpeedLogger:(id)arg8
    sendAttributionFactory:(id)arg9 {
    if (SPKHideMetaAIDirect()) {
        SPKLog(@"General", @"[Sparkle] Hiding meta ai: imagine tile in media picker");

        SPKSafeSetValue(SPKSafeValue(config, @"galleryConfig"), @NO, @"isImagineEntryPointEnabled");
    }

    return %orig(arg1, config, arg3, arg4, arg5, arg6, arg7, arg8, arg9);
}
%end

// Write with meta ai in message composer
%hook IGDirectComposer
- (id)initWithLayoutSpecProvider:(id)arg1
                     userSession:(id)arg2
                 userLauncherSet:(id)arg3
                          config:(IGDirectComposerConfig *)config
                           style:(id)arg5
                            text:(id)arg6 {
    return %orig(arg1, arg2, arg3, [self patchConfig:config], arg5, arg6);
}

- (id)initWithLayoutSpecProvider:(id)arg1
                     userSession:(id)arg2
                 userLauncherSet:(id)arg3
                          config:(IGDirectComposerConfig *)config
                           style:(id)arg5
                            text:(id)arg6
           shouldUpdateModeLater:(BOOL)arg7 {
    return %orig(arg1, arg2, arg3, [self patchConfig:config], arg5, arg6, arg7);
}

- (id)_initializeWithLayoutSpecProvider:(id)arg1
                            userSession:(id)arg2
                        userLauncherSet:(id)arg3
                                 config:(IGDirectComposerConfig *)config
                                  style:(id)arg5
                                   text:(id)arg6
                  shouldUpdateModeLater:(BOOL)arg7 {
    return %orig(arg1, arg2, arg3, [self patchConfig:config], arg5, arg6, arg7);
}

- (void)setConfig:(IGDirectComposerConfig *)config {
    %orig([self patchConfig:config]);

    return;
}

%new - (IGDirectComposerConfig *)patchConfig:(IGDirectComposerConfig *)config {
// The composer is built on EVERY DM open. Hand the original config object
// back untouched when the feature is off, and never [config copy] when it
// is on: if the config class stops copying cleanly (or copy returns nil /
// a different type) the composer initializer receives a bad config and
// entering any chat traps. Mutating the one bool in place is what the old
// code already did before copying. @NO, never setValue:0 (nil into a
// scalar KVC property throws).
if (config && SPKHideMetaAIDirect()) {
    SPKLog(@"General", @"[Sparkle] Hiding meta ai: reconfiguring direct composer");
    SPKSafeSetValue(config, @NO, @"writeWithAIEnabled");
}
return config;
}
%end

// Demangled name: IGAIRewrite.IGAIRewriteStoryRepliesPresenter
%hook _TtC11IGAIRewrite32IGAIRewriteStoryRepliesPresenter
- (BOOL)shouldShowAIRewriteButton:(id)arg1 input:(id)arg2 {
    if (SPKHideMetaAIDirect()) {
        SPKLog(@"General", @"[Sparkle] Hiding meta ai: disable ai rewrite story reply presenter");

        return NO;
    }

    return %orig(arg1, arg2);
}

%end

// Direct sticker tray picker view
%hook IGStickerTrayListAdapterDataSource
- (id)objectsForListAdapter:(id)arg1 {
    id originalObjs = %orig();
    if (![originalObjs isKindOfClass:[NSArray class]] || !SPKHideMetaAIDirect())
        return originalObjs;
    @try {
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (id obj in originalObjs) {
        BOOL shouldHide = NO;

        if (SPKHideMetaAIDirect()) {

            if ([obj isKindOfClass:%c(IGDirectUnifiedComposerAIStickerModel)]) {
                SPKLog(@"General", @"[Sparkle] Hiding meta ai: AI stickers option in sticker view");

                shouldHide = YES;
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return [filteredObjs copy];
    } @catch (__unused NSException *exception) {
        return originalObjs;
    }
}
%end

// Long press menu on messages
// Demangled name: IGDirectMessageMenuConfiguration.IGDirectMessageMenuConfiguration
%hook _TtC32IGDirectMessageMenuConfiguration32IGDirectMessageMenuConfiguration
+ (id)menuConfigurationWithEligibleOptions:(id)options
                          messageViewModel:(id)arg2
                               contentType:(id)arg3
                                 isSticker:(_Bool)arg4
                            isMusicSticker:(_Bool)arg5
                          directNuxManager:(id)arg6
                       sessionUserDefaults:(id)arg7
                               launcherSet:(id)arg8
                               userSession:(id)arg9
                                tapHandler:(id)arg10 {
    // 31: Restyle
    // 41: Make AI image
    id newOptions = options;
    if (SPKHideMetaAIDirect() && [options isKindOfClass:[NSArray class]]) {
        @try {
            NSPredicate *predicate = [NSPredicate predicateWithFormat:@"NOT (SELF IN %@)", @[ @(31), @(41) ]];
            newOptions = [options filteredArrayUsingPredicate:predicate];
        } @catch (__unused NSException *exception) {
            newOptions = options;
        }
    }

    return %orig(newOptions, arg2, arg3, arg4, arg5, arg6, arg7, arg8, arg9, arg10);
}
%end

// Expanded in-chat photo UI
// Demangled name: IGDirectAggregatedMediaViewerComponentsSwift.IGDirectAggregatedMediaViewerViewControllerTitleViewModelObject
%hook _TtC44IGDirectAggregatedMediaViewerComponentsSwift63IGDirectAggregatedMediaViewerViewControllerTitleViewModelObject
- (id)initWithAuthorProfileImage:(id)arg1
                  authorUsername:(id)arg2
                      canForward:(_Bool)arg3
                         canSave:(_Bool)arg4
                   canAddToStory:(_Bool)arg5
                canShowAIRestyle:(_Bool)arg6
                       canUnsend:(_Bool)arg7
                       canReport:(_Bool)arg8
                   displayConfig:(id)arg9
                       isPending:(_Bool)arg10
             isMoreMenuListStyle:(_Bool)arg11
             senderIsCurrentUser:(_Bool)arg12
             shouldHideInfoViews:(_Bool)arg13
                        subtitle:(id)arg14
                      entryPoint:(long long)arg15
                    canTapAuthor:(_Bool)arg16 {
    BOOL showAiRestyle = SPKHideMetaAIDirect() ? false : arg6;

    return %orig(arg1, arg2, arg3, arg4, arg5, showAiRestyle, arg7, arg8, arg9, arg10, arg11, arg12, arg13, arg14, arg15, arg16);
}
%end

// AI generated DM channel themes
%hook IGDirectThreadThemePickerViewController
- (id)objectsForListAdapter:(id)arg1 {
    id originalObjs = %orig();
    if (![originalObjs isKindOfClass:[NSArray class]] || !SPKHideMetaAIDirect())
        return originalObjs;
    @try {
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (id obj in originalObjs) {
        BOOL shouldHide = NO;

        if (SPKHideMetaAIDirect()) {

            if (
                [obj isKindOfClass:%c(IGDirectThreadThemePickerOption)] && [SPKSafeValue(obj, @"themeId") isEqual:@"direct_ai_theme_creation"]) {
                SPKLog(@"General", @"[Sparkle] Hiding meta ai: AI generated DM channel themes");

                shouldHide = YES;
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return [filteredObjs copy];
    } @catch (__unused NSException *exception) {
        return originalObjs;
    }
}
%end

// "Click to summarize" pill under DM navigation bar
%hook IGDirectThreadViewMetaAISummaryFeatureController
- (id)initWithUserSession:(id)arg1 mutableStateProvider:(id)arg2 threadViewControllerFeatureDelegate:(id)arg3 presentingViewController:(id)arg4 {
    // Never nil: the thread VC collects feature controllers into an array /
    // non-optional storage on every DM open, so a nil init crashes entering
    // any chat (same class as the comments carousel nil-init). The summary
    // pill may show; that beats crashing the thread.
    return %orig(arg1, arg2, arg3, arg4);
}
%end

/////////////////////////////////////////////////////////////////////////////

// Explore

// Meta AI explore search summary
%hook IGDiscoveryListKitGQLDataSource
- (id)objectsForListAdapter:(id)arg1 {
    id originalObjs = %orig();
    if (![originalObjs isKindOfClass:[NSArray class]] || !SPKHideMetaAIExplore())
        return originalObjs;
    @try {
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (id obj in originalObjs) {
        BOOL shouldHide = NO;

        // Meta AI summary
        if ([obj isKindOfClass:%c(IGSearchMetaAIHCMModel)]) {

            if (SPKHideMetaAIExplore()) {
                SPKLog(@"General", @"[Sparkle] Hiding explore meta ai search summary");

                shouldHide = YES;
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return [filteredObjs copy];
    } @catch (__unused NSException *exception) {
        return originalObjs;
    }
}
%end

// Meta AI search bar ring button
%hook IGSearchBarDonutButton
- (void)didMoveToWindow {
    %orig;
    SPK_PERF_SCOPE(@"HideMetaAI.didMoveToWindow");

    if (SPKHideMetaAIExplore()) {
        // Hide only: removing a view inside didMoveToWindow corrupts the
        // superview's constraint graph on some builds.
        ((UIView *)self).hidden = YES;
    }
}
%end

/////////////////////////////////////////////////////////////////////////////

// Reels/Sundial

// Suggested AI searches in comment section
%hook IGCommentConfig
- (id)initWithUserSession:(id)session
       commentThreadConfiguration:(IGCommentThreadConfiguration *)threadConfig
    sponsoredSupportConfiguration:(id)supportConfig
              CTAPresenterContext:(id)context
                        replyText:(id)text
                  loggingDelegate:(id)loggingDelegate
         presentingViewController:(id)vc
       childCommentThreadDelegate:(id)threadDelegate {
    if (SPKHideMetaAIComments()) {
        SPKSafeSetValue(threadConfig, @(YES), @"disableMetaAICarousel");
    }
    return %orig(session, threadConfig, supportConfig, context, text, loggingDelegate, vc, threadDelegate);
}
%end

// Suggested AI searches in comment section (workaround if setting comment thread config fails)
%hook IGCommentThreadAICarousel
- (id)initWithLauncherSet:(id)arg1 hasSearchPrefix:(BOOL)arg2 {
    id result = %orig;
    // Returning nil from init can crash callers that insert the result
    // into a collection; hide instead.
    if (SPKHideMetaAIComments() && [result isKindOfClass:[UIView class]]) {
        ((UIView *)result).hidden = YES;
    }
    return result;
}
%end

%hook _TtC34IGCommentThreadAICarouselPillSwift30IGCommentThreadAICarouselSwift
- (id)initWithLauncherSet:(id)arg1 hasSearchPrefix:(BOOL)arg2 {
    id result = %orig;
    if (SPKHideMetaAIComments() && [result isKindOfClass:[UIView class]]) {
        ((UIView *)result).hidden = YES;
    }
    return result;
}
%end

/////////////////////////////////////////////////////////////////////////////

// Story

// AI images "add to story" suggestion
// Demangled name: IGGalleryDestinationToolbar.IGGalleryDestinationToolbarView
%hook _TtC27IGGalleryDestinationToolbar31IGGalleryDestinationToolbarView
- (void)setTools:(id)tools {
    id newTools = tools;

    if (SPKHideMetaAICreation() && [tools isKindOfClass:[NSArray class]]) {
        SPKLog(@"General", @"[Sparkle] Hiding meta ai: ai images add to story suggestion");
        @try {
            NSPredicate *predicate = [NSPredicate predicateWithFormat:@"NOT (SELF IN %@)", @[ @(9), @(10), @(11) ]];
            newTools = [tools filteredArrayUsingPredicate:predicate];
        } @catch (__unused NSException *exception) {
            newTools = tools;
        }
    }

    %orig(newTools);

    return;
}
%end

// AI generated fonts in text entry
%hook IGCreationTextToolView
- (id)initWithMenuConfiguration:(unsigned long long)configuration userSession:(id)session creationEntryPoint:(long long)point isAIFontsEnabled:(_Bool)enabled genAINuxManager:(id)manager showFontBadge:(_Bool)badge {
    return %orig(configuration, session, point, SPKHideMetaAICreation() ? false : enabled, manager, badge);
}
%end

// Text rewrite in text entry
%hook IGStoryTextMentionLocationPickerView
- (id)initWithIsTextRewriteEnabled:(_Bool)arg1
             isImageRewriteEnabled:(_Bool)arg2
      isStackedToolSelectorEnabled:(_Bool)arg3
          isMentionLocationVisible:(_Bool)arg4
           isEnabledForFeedCaption:(_Bool)arg5
                  isFeedEntryPoint:(_Bool)arg6 {
    _Bool isTextRewriteEnabled = SPKHideMetaAICreation() ? false : arg1;
    _Bool isImageRewriteEnabled = SPKHideMetaAICreation() ? false : arg2;

    return %orig(isTextRewriteEnabled, isImageRewriteEnabled, arg3, arg4, arg5, arg6);
}
%end

// "Imagine background" in story editor vertical action bar
%hook _TtC17IGCreationOSSwift19IGCreationHeaderBar
- (void)setButtons:(id)buttons maxItems:(NSInteger)max {
    id filteredObjs = buttons;

    if (SPKHideMetaAICreation() && [buttons isKindOfClass:[NSArray class]]) {
        @try {
            filteredObjs = [buttons filteredArrayUsingPredicate:
                                         [NSPredicate predicateWithBlock:^BOOL(id obj, NSDictionary *bindings) {
                                             if (![obj isKindOfClass:%c(IGCreationActionBarLabeledButton)])
                                                 return YES;
                                             id button = ((IGCreationActionBarLabeledButton *)obj).button;
                                             return !([button isKindOfClass:[UIView class]] &&
                                                      [((UIView *)button).accessibilityIdentifier isEqualToString:@"contextual-background"]);
                                         }]];
        } @catch (__unused NSException *exception) {
            filteredObjs = buttons;
        }
    }

    %orig(filteredObjs, max);
}
%end

/////////////////////////////////////////////////////////////////////////////

// Other

// Meta AI-branded search bars
%hook IGSearchBar
- (id)initWithConfig:(IGSearchBarConfig *)config {
    return %orig([self sanitizePlaceholderForConfig:config]);
}

- (id)initWithConfig:(IGSearchBarConfig *)config userSession:(id)arg2 {
    return %orig([self sanitizePlaceholderForConfig:config], arg2);
}

- (void)setConfig:(IGSearchBarConfig *)config {
    %orig([self sanitizePlaceholderForConfig:config]);

    return;
}

%new - (IGSearchBarConfig *)sanitizePlaceholderForConfig:(IGSearchBarConfig *)config {
// Never [config copy] (see patchConfig) and never unguarded KVC: the
// placeholder read used to sit outside any @try, so a renamed key crashed
// every surface that builds a search bar.
if (config && SPKHideMetaAIGlobal()) {
    id placeholder = SPKSafeValue(config, @"placeholder");
    if ([placeholder isKindOfClass:[NSString class]] &&
        [(NSString *)placeholder containsString:@"Meta AI"]) {
        SPKLog(@"General", @"[Sparkle] Hiding meta ai: reconfiguring search bar");
        SPKSafeSetValue(config, @"Search", @"placeholder");
        SPKSafeSetValue(config, @NO, @"shouldAnimatePlaceholder");
        SPKSafeSetValue(config, @0, @"leftIconStyle");
        SPKSafeSetValue(config, @0, @"rightButtonStyle");
    }
}
return config;
}
%end

@interface IGDirectMessageCellShortcutView : UIView
@end

@interface IGDirectMessageCellShortcutManager : NSObject
@end

// The "Restyle / Create with Meta AI" shortcut on a DM message-cell action row.
// Identify it by the icon button's accessibility metadata — the same signal the
// old per-view hook used, but read off the model object so it works even if the
// button was already pulled from the view hierarchy elsewhere.
// Signals for the Restyle button are language-independent and shared via SPKUtils:
// its tap target-action (_didTapRestyleShortcut) and its gen-AI glyph asset name.
// The target-action is primary — a code symbol wired at button creation, so it's
// present when our hooks run (unlike currentImage, which loads later).

static BOOL SPKShortcutViewIsMetaAI(UIView *shortcutView) {
    if (![shortcutView isKindOfClass:UIView.class])
        return NO;
    @try {
        UIButton *iconButton = SPKSafeObjectIvar(shortcutView, "_iconButton");
        if (iconButton == nil)
            return NO;

        // Primary: the Restyle tap action (language-independent, always wired).
        if ([SPKUtils control:iconButton hasTapActionContaining:@"Restyle"])
            return YES;

        // 437 backstop: the shortcut view's type enum (6 == Restyle / Create-with-AI).
        long long shortcutType = SPKSafeIntegerIvar(shortcutView, "_shortcutType", -1);
        if (shortcutType == 6)
            return YES;

        // The gen-AI paintbrush glyph asset name.
        NSString *iconName = [SPKUtils igImageNameForImage:iconButton.currentImage];
        if ([iconName containsString:@"gen_ai"])
            return YES;

        // Automation identifier — also not localized.
        NSString *identifier = [iconButton accessibilityIdentifier] ?: @"";
        if ([identifier containsString:@"restyle"] || [identifier containsString:@"meta_ai"])
            return YES;

        // Last-resort English label match (localized: only helps on English).
        NSString *label = [iconButton accessibilityLabel] ?: @"";
        return ([label caseInsensitiveCompare:@"Restyle"] == NSOrderedSame ||
                [label caseInsensitiveCompare:@"Create with Meta AI"] == NSOrderedSame);
    }
    @catch (NSException *exception) {
        return NO;
    }
}

// Prune the AI shortcut at the manager level, right after it builds the view
// row, so the layout pass sees one fewer item and reserves no slot for it — the
// remaining shortcuts fill the space as if the AI button never existed. (The old
// approach removed the view from its superview after layout, leaving its gap.)
%hook IGDirectMessageCellShortcutManager
- (void)configureWithEligibleViewModels:(id)models
          needsUserInterfaceStyleUpdate:(BOOL)update
                      reactionPillColor:(id)pillColor
                        normalTintColor:(id)tintColor {
    %orig;

    if (!(SPKHideMetaAIDirect() || SPKHideMetaAIGlobal()))
        return;

    @try {
        id order = SPKSafeObjectIvar(self, "_shortcutViewsInDisplayOrder");
        id byType = SPKSafeObjectIvar(self, "_viewsByType");
        if (![order isKindOfClass:NSArray.class])
            return;
        // Only mutate collections that are actually mutable; on a build
        // where these became immutable/Swift-bridged, removeObject would
        // throw inside the cell's configure path. Hiding still applies.
        BOOL orderMutable = [order isKindOfClass:NSMutableArray.class];
        BOOL byTypeMutable = [byType isKindOfClass:NSMutableDictionary.class];

        for (UIView *shortcutView in [order copy]) {
            if (!SPKShortcutViewIsMetaAI(shortcutView))
                continue;

            SPKLog(@"General", @"[Sparkle] Removing Meta AI shortcut from DM cell action row");
            if (orderMutable)
                [order removeObjectIdenticalTo:shortcutView];
            if (byTypeMutable) {
                for (id key in [byType allKeys]) {
                    if (byType[key] == shortcutView)
                        [byType removeObjectForKey:key];
                }
            }
            if ([shortcutView isKindOfClass:[UIView class]])
                ((UIView *)shortcutView).hidden = YES;
            if (orderMutable)
                [shortcutView removeFromSuperview];
        }
    }
    @catch (NSException *exception) {
        SPKLog(@"General", @"[Sparkle] WARNING: Meta AI shortcut prune failed: %@", exception.reason);
    }
}
%end

// Older IG (e.g. 410.1.0) has no IGDirectMessageCellShortcutManager. Cache its
// presence once so the button-level fallback below only engages on builds that
// lack the manager path.
static BOOL SPKHasShortcutManager(void) {
    static BOOL has;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        has = (NSClassFromString(@"IGDirectMessageCellShortcutManager") != nil);
    });
    return has;
}

// Themed in-app buttons
%hook UIButton
- (void)didMoveToWindow {
    %orig;
    SPK_PERF_SCOPE(@"HideMetaAI.didMoveToWindow2");

    if (SPKHideMetaAIDirect() || SPKHideMetaAICreation() || SPKHideMetaAIGlobal()) {
        NSString *accessibilityID = self.accessibilityIdentifier;
        BOOL matchByID = ([accessibilityID containsString:@"meta_ai"] ||
                          [accessibilityID containsString:@"restyle"] ||
                          [accessibilityID containsString:@"magic_mod"] ||
                          [accessibilityID containsString:@"ai_restyle"] ||
                          [accessibilityID containsString:@"imagine"]);

        // On builds without the shortcut manager, the DM "Restyle / Create with
        // Meta AI" affordance is a bare IGTapButton. Identify it primarily by its
        // tap target-action (_didTapRestyleShortcut) — a code symbol, so it's
        // language-independent and already wired here (the icon loads later, which
        // is why the currentImage check missed). Fall back to the gen-AI glyph name.
        // Where the manager DOES exist it prunes the shortcut row instead.
        //
        // Scope strictly to IGTapButton: matching every UIButton reaches UIKit's
        // private nav/toolbar buttons (_UIButtonBarButton, _UIModernBarButton), and
        // removeFromSuperview on those corrupts the button bar's constraint graph
        // ("no common ancestor" Auto Layout crash).
        BOOL matchesRestyle = NO;
        if (!matchByID && !SPKHasShortcutManager() && [self isKindOfClass:%c(IGTapButton)]) {
            matchesRestyle = [SPKUtils control:self hasTapActionContaining:@"Restyle"] ||
                             [[SPKUtils igImageNameForImage:self.currentImage] containsString:@"gen_ai"];
        }

        if (matchByID) {
            // Hide only, never removeFromSuperview: this hook fires for
            // EVERY UIButton (including UIKit's private nav/toolbar bar
            // buttons) while a thread's nav bar and composer are being
            // built, and removing a bar button corrupts the button bar's
            // constraint graph ("no common ancestor" crash) — the exact
            // failure the IGTapButton scoping below was added for, which
            // this matchByID path bypassed.
            SPKLog(@"General", @"[Sparkle] Hiding UIButton (id: %@)", accessibilityID);
            self.hidden = YES;
        } else if (matchesRestyle) {
            // On 410 the IGTapButton sits inside a circular background wrapper view
            // ([button] -> [circle] -> [container]). Removing only the button leaves
            // the empty circle, so lift up to the wrapper — but never remove a view
            // that also hosts another control (the shared container with the forward
            // button), which would take the forward button down with it.
            UIView *viewToRemove = self;
            UIView *wrapper = self.superview;
            if ([wrapper isKindOfClass:UIView.class]) {
                NSUInteger controlSiblings = 0;
                for (UIView *sub in wrapper.subviews) {
                    if ([sub isKindOfClass:UIControl.class])
                        controlSiblings++;
                }
                if (controlSiblings <= 1)
                    viewToRemove = wrapper; // wrapper hosts only this button
            }
            SPKLog(@"General", @"[Sparkle] Hiding DM Restyle button (410), hiding %@", [viewToRemove class]);
            self.hidden = YES;
            viewToRemove.hidden = YES;
        }
    }
}

- (void)setAccessibilityIdentifier:(NSString *)accessibilityIdentifier {
    %orig;

    if (SPKHideMetaAIDirect() || SPKHideMetaAICreation() || SPKHideMetaAIGlobal()) {
        if ([accessibilityIdentifier containsString:@"meta_ai"] ||
            [accessibilityIdentifier containsString:@"restyle"] ||
            [accessibilityIdentifier containsString:@"magic_mod"] ||
            [accessibilityIdentifier containsString:@"ai_restyle"] ||
            [accessibilityIdentifier containsString:@"imagine"]) {

            SPKLog(@"General", @"[Sparkle] Hiding UIButton via setAccessibilityIdentifier: %@", accessibilityIdentifier);
            self.hidden = YES;
        }
    }
}
%end

// Home feed meta ai button
%hook IGFloatingActionButton.IGFloatingActionButton
- (void)didMoveToSuperview {
    %orig;
    if (SPKHideMetaAIGlobal()) {
        ((UIView *)self).hidden = YES;
        SPKLog(@"General", @"[Sparkle] Hiding meta ai: home feed meta ai button");
    }
}
%end

// Share menu recipients
%hook IGDirectRecipientListViewController
- (id)objectsForListAdapter:(id)arg1 {
    id originalObjs = %orig();
    if (![originalObjs isKindOfClass:[NSArray class]] || !SPKHideMetaAIDirect())
        return originalObjs;
    @try {
    NSMutableArray *filteredObjs = [NSMutableArray arrayWithCapacity:[originalObjs count]];

    for (id obj in originalObjs) {
        BOOL shouldHide = NO;

        if (SPKHideMetaAIDirect()) {
            if ([obj isKindOfClass:%c(IGDirectRecipientCellViewModel)]) {

                // Meta AI (catch-all)
                if ([[[obj recipient] threadName] isEqualToString:@"Meta AI"]) {
                    SPKLog(@"General", @"[Sparkle] Hiding meta ai suggested as recipient (share menu)");

                    shouldHide = YES;
                }
            }
        }

        // Populate new objs array
        if (!shouldHide) {
            [filteredObjs addObject:obj];
        }
    }

    return [filteredObjs copy];
    } @catch (__unused NSException *exception) {
        return originalObjs;
    }
}
%end

%end

extern "C" void SPKInstallHideMetaAIHooksIfEnabled(void) {
    if (!SPKHideMetaAIDirect() &&
        !SPKHideMetaAIExplore() &&
        !SPKHideMetaAIComments() &&
        !SPKHideMetaAICreation() &&
        !SPKHideMetaAIGlobal()) {
        return;
    }

    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(SPKHideMetaAIHooks,
                       IGCreationTextToolView = SPKResolveIGClass(@"IGStoryPostCaptureTextControls.IGCreationTextToolView", @"IGCreationTextToolView"),
                       IGDirectInboxNavigationHeaderView = SPKResolveIGClass(@"IGDirectInboxNavigationHeaderView.IGDirectInboxNavigationHeaderView", @"IGDirectInboxNavigationHeaderView"),
                       IGDirectThreadViewMetaAISummaryFeatureController = SPKResolveIGClass(@"IGDirectThreadViewMetaAISummaryFeatureController.IGDirectThreadViewMetaAISummaryFeatureController", @"IGDirectThreadViewMetaAISummaryFeatureController"));
    });
}
