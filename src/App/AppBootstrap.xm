#import "../InstagramHeaders.h"
#import "../Tweak.h"
#import "../Utils.h"
#import "SPKCore.h"
#import "SPKFlexLoader.h"
#import "SPKPerfMeter.h"
#import "SPKStabilityGuard.h"
#import "SPKStartupHooks.h"
#import "../Features/Profile/UrstaWatchlist.h"
#import "../Shared/Account/SPKAccountManager.h"
#import "../Shared/Settings/SPKGhostMode.h"
#import "SPKStartupProfiler.h"
#import "../Shared/Navigation/SPKTabConfiguration.h"

static BOOL sSPKAppDidBecomeActive = NO;
static BOOL sSPKStagedHooksFinished = NO;
static BOOL sSPKStabilityCompletionScheduled = NO;
static BOOL sSPKSafeModeAlertScheduled = NO;

// Safe mode suppresses every feature hook, which is indistinguishable from
// Sparkle being broken unless we say so. Explain it once per launch, and keep
// explaining on later launches until the user turns it off — a missed alert
// otherwise leaves them stuck with a silently inert tweak.
static void SPKPresentSafeModeAlertIfNeeded(void) {
    if (sSPKSafeModeAlertScheduled || !SPKStabilityGuardIsSafeStartupMode()) {
        return;
    }
    sSPKSafeModeAlertScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SPKStabilityGuardPresentSafeModeAlertIfNeeded();
    });
}

static void SPKMarkLaunchStableIfReady(void) {
    if (!sSPKAppDidBecomeActive || !sSPKStagedHooksFinished || sSPKStabilityCompletionScheduled) {
        return;
    }
    sSPKStabilityCompletionScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SPKStabilityGuardMarkHooksFinished();
    });
}

static void SPKScheduleHookPhase(NSTimeInterval delay, NSString *name, dispatch_block_t block, BOOL finalPhase) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SPKStartupMark([NSString stringWithFormat:@"%@ hooks begin", name]);
        if (block)
            block();
        SPKStartupMark([NSString stringWithFormat:@"%@ hooks installed", name]);
        if (finalPhase) {
            sSPKStagedHooksFinished = YES;
            SPKMarkLaunchStableIfReady();
        }
    });
}

static BOOL SPKIsMessagesOnlyMode(void) {
    return [SPKSingleVisibleTabIdentifierFromPreferences() isEqualToString:SPKTabIdentifierDirect];
}

static void SPKScheduleStagedFeatureHooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // Per-account prefs resolve against the new account after a switch, so
        // re-run the enabled-feature installers: ones gated on a pref that was
        // off (or whose target class was missing) for the previous account get
        // their chance now. Installers are idempotent, and the master kill
        // switch / safe mode is re-checked inside.
        [[NSNotificationCenter defaultCenter] addObserverForName:SPKAccountDidChangeNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(__unused NSNotification *note) {
                                                          SPKInstallEnabledFeatureHooks();
                                                      }];
        BOOL msgOnly = SPKIsMessagesOnlyMode();
        
        NSTimeInterval generalDelay = 0.25;
        NSTimeInterval feedDelay = msgOnly ? 0.65 : 0.35;
        NSTimeInterval storiesDelay = msgOnly ? 0.75 : 0.45;
        NSTimeInterval reelsDelay = msgOnly ? 0.85 : 0.55;
        NSTimeInterval messagesDelay = msgOnly ? 0.10 : 0.65;
        NSTimeInterval profileDelay = msgOnly ? 0.95 : 0.75;

        SPKScheduleHookPhase(generalDelay, @"general UI", ^{
            SPKCoreInstallSurfaceHooks(SPKSurfaceGeneralUI);
        },
                             NO);
        SPKScheduleHookPhase(feedDelay, @"feed", ^{
            SPKCoreInstallSurfaceHooks(SPKSurfaceFeed);
        },
                             NO);
        SPKScheduleHookPhase(storiesDelay, @"stories", ^{
            SPKCoreInstallSurfaceHooks(SPKSurfaceStories);
        },
                             NO);
        SPKScheduleHookPhase(reelsDelay, @"reels", ^{
            SPKCoreInstallSurfaceHooks(SPKSurfaceReels);
        },
                             NO);
        SPKScheduleHookPhase(messagesDelay, @"messages", ^{
            SPKCoreInstallSurfaceHooks(SPKSurfaceMessages);
        },
                             NO);
        SPKScheduleHookPhase(profileDelay, @"profile", ^{
            SPKCoreInstallSurfaceHooks(SPKSurfaceProfile);
        },
                             YES);
    });
}

%hook IGInstagramAppDelegate
- (_Bool)application:(UIApplication *)application willFinishLaunchingWithOptions:(id)arg2 {
    SPKStartupMark(@"willFinishLaunching begin");
    SPKCoreRegisterBootstrapDefaults();
    SPKStabilityGuardBeginLaunch();
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    [defaults setBool:[SPKUtils spk_isLiquidGlassEffectivelyEnabled]
               forKey:@"instagram.override.project.lucent.navigation"];
    [defaults removeObjectForKey:@"liquid_glass_override_enabled"];
    [defaults removeObjectForKey:@"IGLiquidGlassOverrideEnabled"];
    SPKCoreInstallLaunchCriticalHooks();
    SPKStartupMark(@"launch critical hooks installed");

    return %orig;
}

- (_Bool)application:(UIApplication *)application didFinishLaunchingWithOptions:(id)arg2 {
    SPKStartupMark(@"didFinishLaunching begin");
    BOOL result = %orig;
    SPKStartupMark(@"didFinishLaunching orig returned");
    SPKScheduleStagedFeatureHooks();
    // Ghost Mode schedule: apply the current window state at launch and arm
    // the boundary timer (foreground/account-change re-evaluation is
    // registered inside).
    SPKGhostModeStartMonitoring();
    SPKPerfMeterStartIfEnabled();

    double openDelay = [SPKUtils getBoolPref:@"tools_open_settings_on_launch"] ? 0.0 : 5.0;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(openDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (SPKCoreOnboardingPending() || SPKCoreWhatsNewPending() || [SPKUtils getBoolPref:@"tools_open_settings_on_launch"]) {
            SPKLog(@"Bootstrap", @"Intro sheet pending or launch-open enabled; presenting settings");
            SPKCoreShowSettingsIfNeeded([self window]);
        }
    });
    if ([SPKUtils getBoolPref:@"tools_flex_app_launch"]) {
        SPKFlexShowExplorer(@"launch");
    }

    return result;
}

- (void)applicationDidBecomeActive:(id)arg1 {
    %orig;
    sSPKAppDidBecomeActive = YES;
    // Watchlist: check for new posts/stories on open. Throttled and a no-op
    // while disabled/empty, so foregrounding stays cheap.
    [UrstaWatchlistChecker checkAllForce:NO completion:nil];
    SPKMarkLaunchStableIfReady();
    // The HUD needs a window scene, which is not guaranteed at didFinishLaunching.
    SPKPerfMeterStartIfEnabled();
    SPKPresentSafeModeAlertIfNeeded();

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [SPKUtils evaluateAutomaticCacheClearIfNeeded];
    });

    if ([SPKUtils getBoolPref:@"tools_flex_app_start"]) {
        SPKFlexShowExplorer(@"focus");
    }
}
%end
