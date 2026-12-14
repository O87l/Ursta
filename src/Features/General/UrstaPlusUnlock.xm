#import <objc/runtime.h>
#import <substrate.h>

#import "../../Utils.h"

// Instagram Plus benefit flags.
//
// The story/message preview unlocks already live in UnlockStoryPreview.x and
// UnlockMessagePreview.x, and the upsell hiding in HideViewerPlusButton.x /
// UrstaGeneralExtras.xm. The master switch ursta_plus_unlock now ORs into all
// of those (see their enabled checks), so one toggle turns the whole Plus
// surface on or off; the individual toggles keep working on their own.
//
// This file covers the remaining client-side gate: IGConsumerSubsService's
// per-benefit flags (isChatFontsBenefitEnabled, isCustomAppIconBenefitEnabled,
// ...). Several Plus surfaces — chat fonts, the custom app icon, silent
// highlight posting — ask the service whether the benefit is enabled before
// showing their UI, and that answer is computed on-device. Forcing it to YES
// while the master switch is on lets those surfaces open; anything the server
// re-checks (viewer search, subscription state) stays locked, which the
// settings help text says plainly.
//
// The selectors are hooked manually with MSHookMessageEx, and only when the
// class actually implements them (instance or class side), so a build where a
// flag moved or vanished simply skips it instead of binding a dead hook whose
// %orig would be NULL. The installer runs unconditionally and the replacement
// self-gates on the pref, so toggling takes effect without a restart for
// these flags (the preview hooks still install once per launch, hence the
// restart note on the settings row).

static NSString *const kUrstaPlusUnlockKey = @"ursta_plus_unlock";
static NSInteger const kUrstaPlusUnlockMaxInstallAttempts = 8;

static inline BOOL UrstaPlusUnlockEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaPlusUnlockKey];
}

typedef struct {
    SEL selector;
    BOOL isClassMethod;
    IMP original;
} UrstaPlusBenefitHook;

static UrstaPlusBenefitHook sUrstaPlusBenefitHooks[16];
static NSUInteger sUrstaPlusBenefitHookCount = 0;
static BOOL sUrstaPlusBenefitHooksInstalled = NO;
static BOOL sUrstaPlusBenefitRetryScheduled = NO;
static NSInteger sUrstaPlusBenefitInstallAttempts = 0;

static BOOL UrstaPlusBenefitReplacement(id self, SEL _cmd) {
    if (UrstaPlusUnlockEnabled()) {
        return YES;
    }
    BOOL isClassMethod = object_isClass(self);
    for (NSUInteger i = 0; i < sUrstaPlusBenefitHookCount; i++) {
        UrstaPlusBenefitHook hook = sUrstaPlusBenefitHooks[i];
        if (hook.selector == _cmd && hook.isClassMethod == isClassMethod && hook.original) {
            return ((BOOL (*)(id, SEL))hook.original)(self, _cmd);
        }
    }
    return NO;
}

static void UrstaInstallPlusBenefitHooks(void);

static void UrstaSchedulePlusBenefitHookRetry(void) {
    // The consumer-subs framework may load lazily; retry a few times
    // during launch, then give up quietly — the preview/upsell hooks
    // still cover the main Plus surfaces.
    if (!sUrstaPlusBenefitRetryScheduled &&
        sUrstaPlusBenefitInstallAttempts < kUrstaPlusUnlockMaxInstallAttempts) {
        sUrstaPlusBenefitRetryScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                           sUrstaPlusBenefitRetryScheduled = NO;
                           UrstaInstallPlusBenefitHooks();
                       });
    }
}

static void UrstaInstallPlusBenefitHooks(void) {
    if (sUrstaPlusBenefitHooksInstalled) {
        return;
    }
    sUrstaPlusBenefitInstallAttempts += 1;

    Class serviceClass = SPKResolveIGClass(@"IGConsumerSubsService.IGConsumerSubsService",
                                           @"IGConsumerSubsService");
    if (!serviceClass) {
        SPKLog(@"General", @"[Ursta] IGConsumerSubsService unavailable attempt=%ld",
               (long)sUrstaPlusBenefitInstallAttempts);
        UrstaSchedulePlusBenefitHookRetry();
        return;
    }

    NSArray<NSString *> *benefitSelectors = @[
        @"isChatFontsBenefitEnabled",
        @"isCustomAppIconBenefitEnabled",
        @"isDirectMessagePeekBenefitEnabled",
        @"isSilentPostToHighlightsBenefitEnabled",
        @"isStoryPeeksBenefitEnabled",
    ];
    for (NSString *name in benefitSelectors) {
        SEL selector = NSSelectorFromString(name);
        BOOL isClassMethod = NO;
        Class hookClass = serviceClass;
        Method method = class_getInstanceMethod(serviceClass, selector);
        if (method) {
            isClassMethod = NO;
        } else if ((method = class_getClassMethod(serviceClass, selector))) {
            isClassMethod = YES;
            hookClass = object_getClass(serviceClass);
        } else {
            SPKLog(@"General", @"[Ursta] Plus benefit flag %@ not implemented, skipping", name);
            continue;
        }
        // Read the current IMP before hooking. Without a callable original
        // the replacement could only answer NO when the pref is off, silently
        // turning a real benefit off; skip the hook entirely in that case.
        IMP existingIMP = method_getImplementation(method);
        if (!existingIMP) {
            SPKLog(@"General", @"[Ursta] Plus benefit flag %@ has no implementation, skipping", name);
            continue;
        }
        if (sUrstaPlusBenefitHookCount >= sizeof(sUrstaPlusBenefitHooks) / sizeof(sUrstaPlusBenefitHooks[0])) {
            break;
        }
        UrstaPlusBenefitHook *entry = &sUrstaPlusBenefitHooks[sUrstaPlusBenefitHookCount];
        entry->selector = selector;
        entry->isClassMethod = isClassMethod;
        entry->original = NULL;
        MSHookMessageEx(hookClass, selector, (IMP)UrstaPlusBenefitReplacement, &entry->original);
        if (!entry->original) {
            // Hook landed but substrate handed back no original; the pre-hook
            // IMP is the same implementation, so call through to it instead
            // of falling through to NO when the pref is off.
            entry->original = existingIMP;
        }
        sUrstaPlusBenefitHookCount += 1;
        SPKLog(@"General", @"[Ursta] Hooked Plus benefit flag %@ (%@)",
               name, isClassMethod ? @"class" : @"instance");
    }
    if (sUrstaPlusBenefitHookCount == 0) {
        // Class resolved but no benefit flag exists yet (partially loaded
        // framework / category not registered): retry like the missing-class
        // case instead of marking installed with zero hooks forever.
        SPKLog(@"General", @"[Ursta] No Plus benefit flags found attempt=%ld",
               (long)sUrstaPlusBenefitInstallAttempts);
        UrstaSchedulePlusBenefitHookRetry();
        return;
    }
    sUrstaPlusBenefitHooksInstalled = YES;
}

extern "C" void SPKInstallUrstaPlusUnlockHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        UrstaInstallPlusBenefitHooks();
    });
}
