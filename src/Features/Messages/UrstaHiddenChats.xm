#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>

#import "SPKStrings.h"
#import "../../AssetUtils.h"
#import "../../Shared/Messages/SPKDirectSeenContext.h"
#import "../../Utils.h"
#import "UrstaMessagesInbox.h"

// Ursta hidden chats + inbox chat filters.
//
// The inbox list is an IGListKit list whose rows come from
// -[IGDirectInboxListAdapterDataSource objectsForListAdapter:] (the same data
// source SPKFilterDirectInboxObjects in Tweak.x already filters for suggested
// chats / notes tray). Hooking it again here chains cleanly: each hook calls
// the previous implementation and filters its result, and
// UrstaMsgFilterInboxObjects returns the array untouched while both features
// are off, so installing unconditionally is what lets the settings toggles
// take effect live instead of after a restart.

%group UrstaMessagesInboxHooks

%hook IGDirectInboxListAdapterDataSource
- (id)objectsForListAdapter:(id)arg1 {
    id objects = %orig();
    @try {
        return UrstaMsgFilterInboxObjects(objects);
    } @catch (__unused NSException *exception) {
        return objects;
    }
}
%end

// Latest Swift data source (same class Tweak.x hooks for suggested chats).
%hook _TtC34IGDirectInboxListAdapterDataSource34IGDirectInboxListAdapterDataSource
- (id)objectsForListAdapter:(id)arg1 {
    id objects = %orig();
    @try {
        return UrstaMsgFilterInboxObjects(objects);
    } @catch (__unused NSException *exception) {
        return objects;
    }
}
%end

%end

#pragma mark - Inbox long-press: hide / unhide

// Same delegate callback the manual-seen inbox menu hooks
// (MessageSeenButtons.x): both inbox view controllers implement it and which
// one backs the inbox is decided server side, so both are hooked and each
// keeps its own original. Chaining with the seen-rule hook is safe: whichever
// installed last wraps the other's configuration provider.
static id (*sUrstaOrigInboxContextMenuConfiguration)(id, SEL, id);
static id (*sUrstaOrigInboxSwiftContextMenuConfiguration)(id, SEL, id);

static id UrstaMsgKVCObject(id target, NSString *key) {
    if (!target || key.length == 0)
        return nil;
    @try {
        return [target valueForKey:key];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static SPKDirectThreadContext *UrstaMsgThreadContextForInboxIndexPath(id inboxViewController, id indexPath) {
    // The Swift view controller stores the adapter under an unprefixed ivar.
    id adapter = UrstaMsgKVCObject(inboxViewController, @"listAdapter");
    if (!adapter)
        adapter = [SPKUtils getIvarForObj:inboxViewController name:"_listAdapter"];
    if (!adapter)
        adapter = [SPKUtils getIvarForObj:inboxViewController name:"listAdapter"];
    if (!adapter || ![indexPath respondsToSelector:@selector(section)])
        return nil;

    SEL sectionControllerSelector = NSSelectorFromString(@"sectionControllerForSection:");
    if (![adapter respondsToSelector:sectionControllerSelector])
        return nil;

    NSInteger section = [(NSIndexPath *)indexPath section];
    id sectionController = ((id (*)(id, SEL, NSInteger))objc_msgSend)(adapter, sectionControllerSelector, section);
    id viewModel = UrstaMsgKVCObject(sectionController, @"viewModel");
    if (!viewModel)
        viewModel = [SPKUtils getIvarForObj:sectionController name:"_viewModel"];
    if (!viewModel)
        viewModel = UrstaMsgKVCObject(sectionController, @"item");
    if (!viewModel)
        viewModel = [SPKUtils getIvarForObj:sectionController name:"_item"];
    if (!viewModel)
        return nil;

    return SPKDirectThreadContextFromInboxViewModel(viewModel);
}

static id UrstaMsgInboxContextMenuConfigurationCommon(id self, id indexPath, id configuration) {
    if (![configuration isKindOfClass:[UIContextMenuConfiguration class]])
        return configuration;
    // Only offer the action while the feature is on; a hidden chat is
    // unhidden from the settings list (it no longer appears here).
    if (![SPKUtils getBoolPref:kUrstaMsgHiddenChatsEnabledKey])
        return configuration;

    SPKDirectThreadContext *context = UrstaMsgThreadContextForInboxIndexPath(self, indexPath);
    if (context.threadId.length == 0)
        return configuration;

    UIContextMenuConfiguration *originalConfiguration = (UIContextMenuConfiguration *)configuration;
    UIContextMenuActionProvider originalProvider = UrstaMsgKVCObject(originalConfiguration, @"actionProvider");
    UIContextMenuContentPreviewProvider originalPreview = UrstaMsgKVCObject(originalConfiguration, @"previewProvider");
    id<NSCopying> originalIdentifier = UrstaMsgKVCObject(originalConfiguration, @"identifier");

    UIContextMenuActionProvider wrappedProvider = ^UIMenu *(NSArray<UIMenuElement *> *suggestedActions) {
        UIMenu *baseMenu = nil;
        @try {
            baseMenu = originalProvider ? originalProvider(suggestedActions) : [UIMenu menuWithChildren:suggestedActions];
        } @catch (NSException *exception) {
            SPKLog(@"Messages", @"[Ursta] Inbox menu original provider failed threadId=%@ exception=%@",
                   context.threadId, exception.name);
            return [UIMenu menuWithChildren:suggestedActions ?: @[]];
        }
        if (![baseMenu isKindOfClass:[UIMenu class]])
            return [UIMenu menuWithChildren:suggestedActions ?: @[]];

        BOOL hidden = UrstaMsgIsChatHidden(context.threadId);
        UIImage *image = [SPKAssetUtils instagramIconNamed:hidden ? @"eye" : @"eye_off"];
        UIAction *toggleAction = [UIAction actionWithTitle:hidden ? SPKL(@"URSTA_MSG_UNHIDE_CHAT_ACTION")
                                                                  : SPKL(@"URSTA_MSG_HIDE_CHAT_ACTION")
                                                     image:image
                                                identifier:nil
                                                   handler:^(__unused UIAction *action) {
                                                       if (UrstaMsgIsChatHidden(context.threadId)) {
                                                           UrstaMsgRemoveHiddenChat(context.threadId);
                                                       } else {
                                                           NSDictionary *entry = SPKDirectThreadEntryFromContext(context);
                                                           if (entry)
                                                               UrstaMsgAddHiddenChatEntry(entry);
                                                       }
                                                   }];
        NSMutableArray *children = [baseMenu.children mutableCopy] ?: [NSMutableArray array];
        [children addObject:toggleAction];
        return [baseMenu menuByReplacingChildren:children];
    };

    return [UIContextMenuConfiguration configurationWithIdentifier:originalIdentifier
                                                   previewProvider:originalPreview
                                                    actionProvider:wrappedProvider];
}

static id UrstaMsgInboxContextMenuConfiguration(id self, SEL _cmd, id indexPath) {
    id configuration = sUrstaOrigInboxContextMenuConfiguration
                           ? sUrstaOrigInboxContextMenuConfiguration(self, _cmd, indexPath) : nil;
    @try {
        return UrstaMsgInboxContextMenuConfigurationCommon(self, indexPath, configuration);
    } @catch (__unused NSException *exception) {
        return configuration;
    }
}

static id UrstaMsgInboxSwiftContextMenuConfiguration(id self, SEL _cmd, id indexPath) {
    id configuration = sUrstaOrigInboxSwiftContextMenuConfiguration
                           ? sUrstaOrigInboxSwiftContextMenuConfiguration(self, _cmd, indexPath) : nil;
    @try {
        return UrstaMsgInboxContextMenuConfigurationCommon(self, indexPath, configuration);
    } @catch (__unused NSException *exception) {
        return configuration;
    }
}

static BOOL UrstaMsgHookInboxContextMenuOnClass(NSString *className, SEL selector, IMP replacement, IMP *orig) {
    Class inboxClass = NSClassFromString(className);
    if (!inboxClass || !class_getInstanceMethod(inboxClass, selector))
        return NO;
    MSHookMessageEx(inboxClass, selector, replacement, orig);
    SPKLog(@"Messages", @"[Ursta] Installed inbox hidden-chat context menu hook class=%@", className);
    return YES;
}

static void UrstaMsgInstallInboxContextMenuHook(void) {
    SEL selector = NSSelectorFromString(@"networkingCoordinator_contextMenuConfigurationForThreadCellAtIndexPath:");

    BOOL installed = UrstaMsgHookInboxContextMenuOnClass(@"IGDirectInboxViewController",
                                                         selector,
                                                         (IMP)UrstaMsgInboxContextMenuConfiguration,
                                                         (IMP *)&sUrstaOrigInboxContextMenuConfiguration);

    // Demangled: IGDirectInboxSwiftViewController.IGDirectInboxSwiftViewController
    installed |= UrstaMsgHookInboxContextMenuOnClass(@"IGDirectInboxSwiftViewController.IGDirectInboxSwiftViewController",
                                                     selector,
                                                     (IMP)UrstaMsgInboxSwiftContextMenuConfiguration,
                                                     (IMP *)&sUrstaOrigInboxSwiftContextMenuConfiguration);

    if (!installed)
        SPKLog(@"Messages", @"[Ursta] Inbox hidden-chat context menu hook not installed: selector not found");
}

extern "C" void SPKInstallUrstaMessagesInboxHooksIfNeeded(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        %init(UrstaMessagesInboxHooks);
        UrstaMsgInstallInboxContextMenuHook();
    });
}
