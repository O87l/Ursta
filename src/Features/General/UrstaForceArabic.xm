#import "../../Utils.h"

// Force Arabic language.
//
// Instagram's UI language is normally decided by the app/server from the
// account and device language, so on an English device the whole interface
// stays English even though Instagram ships a full Arabic localization.
// While ursta_general_force_arabic is on (default), the two Foundation
// answers Instagram reads that decision from are steered to Arabic:
//
//   +[NSLocale preferredLanguages]  -> "ar" first, originals after it
//   -[NSBundle preferredLocalizations] -> "ar" first, but only for bundles
//      that actually ship an Arabic localization (main bundle included);
//      other bundles keep their original answer untouched.
//
// The hooks install at launch-critical time (Instagram resolves its
// language early) and self-gate on the pref, so turning the toggle off
// restores the original answers; a restart is still required for the
// already-built interface to re-resolve, hence requiresRestart on the row.
// Server-side content language (captions, recommendations) is unaffected.

static NSString *const kUrstaForceArabicKey = @"ursta_general_force_arabic";
// Instagram's own language override defaults (ig_force_language is the key
// Instagram/RyukGram use to force the UI language; AppleLanguages is the
// system per-app language list Foundation resolves localizations from).
// The NSLocale/NSBundle hooks alone were not enough on device — Instagram
// reads these defaults directly when it resolves its language at launch.
static NSString *const kUrstaAppleLanguagesKey = @"AppleLanguages";
static NSString *const kUrstaIGForceLanguageKey = @"ig_force_language";

static inline BOOL UrstaForceArabicEnabled(void) {
    return [SPKUtils getBoolPref:kUrstaForceArabicKey];
}

static NSArray<NSString *> *UrstaArabicFirst(NSArray<NSString *> *languages) {
    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithObject:@"ar"];
    for (NSString *language in languages ?: @[]) {
        if (![language isKindOfClass:[NSString class]])
            continue;
        NSString *lower = language.lowercaseString;
        if ([lower isEqualToString:@"ar"] || [lower hasPrefix:@"ar-"] || [lower hasPrefix:@"ar_"])
            continue;
        [result addObject:language];
    }
    return [result copy];
}

%group UrstaForceArabicHooks

%hook NSLocale

+ (NSArray<NSString *> *)preferredLanguages {
    NSArray<NSString *> *original = %orig;
    if (!UrstaForceArabicEnabled())
        return original;
    return UrstaArabicFirst(original);
}

%end

%hook NSBundle

- (NSArray<NSString *> *)preferredLocalizations {
    NSArray<NSString *> *original = %orig;
    if (!UrstaForceArabicEnabled())
        return original;
    // Only steer bundles that ship Arabic; forcing "ar" on a bundle
    // without it would make resource lookup fall back unpredictably.
    BOOL shipsArabic = NO;
    for (NSString *localization in self.localizations ?: @[]) {
        NSString *lower = localization.lowercaseString;
        if ([lower isEqualToString:@"ar"] || [lower hasPrefix:@"ar-"] || [lower hasPrefix:@"ar_"]) {
            shipsArabic = YES;
            break;
        }
    }
    if (!shipsArabic)
        return original;
    return UrstaArabicFirst(original);
}

%end

%end

static void UrstaApplyForceArabicDefaults(void) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (UrstaForceArabicEnabled()) {
        [defaults setObject:@[ @"ar", @"en" ] forKey:kUrstaAppleLanguagesKey];
        [defaults setObject:@"ar" forKey:kUrstaIGForceLanguageKey];
    } else {
        [defaults removeObjectForKey:kUrstaAppleLanguagesKey];
        [defaults removeObjectForKey:kUrstaIGForceLanguageKey];
    }
    [defaults synchronize];
}

extern "C" void SPKInstallUrstaForceArabicHooksIfEnabled(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // Write the language defaults before anything else in this
        // installer: it runs in the launch-critical phase, the earliest
        // point available, before Instagram resolves its UI language.
        UrstaApplyForceArabicDefaults();
        %init(UrstaForceArabicHooks);
    });
}
