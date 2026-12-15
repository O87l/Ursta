#import "../../App/SPKStabilityGuard.h"
#import "../../Utils.h"

#import <Foundation/Foundation.h>

// Ursta 2.7.1: Instagram 458.0.0 was a TestFlight beta build and Meta
// force-expired it once 459.0.0 shipped («It's time to update Instagram
// Beta»). Until a decrypted 459 base exists, report the newer version
// from the main bundle so the local expiry/force-update check passes,
// and always hide the sandbox receipt (TestFlight marker) regardless of
// the old preference. Only the main bundle is spoofed; extension and
// framework bundles keep their real values. This cannot defeat a purely
// server-side gate keyed on something other than the reported version.
static NSString *const kUrstaSpoofedShortVersion = @"459.0.0";
static NSString *const kUrstaSpoofedBundleVersion = @"1133000000";

%group SPKHideTestFlightNagReceipt
%hook NSBundle

- (NSURL *)appStoreReceiptURL {
    NSURL *url = %orig;
    if (self == NSBundle.mainBundle && [url.lastPathComponent isEqualToString:@"sandboxReceipt"]) {
        return [[url URLByDeletingLastPathComponent] URLByAppendingPathComponent:@"receipt"];
    }
    return url;
}

- (NSDictionary *)infoDictionary {
    NSDictionary *info = %orig;
    if (self != NSBundle.mainBundle || !info) {
        return info;
    }
    NSMutableDictionary *spoofed = [info mutableCopy];
    spoofed[@"CFBundleShortVersionString"] = kUrstaSpoofedShortVersion;
    spoofed[@"CFBundleVersion"] = kUrstaSpoofedBundleVersion;
    return spoofed;
}

- (NSDictionary *)localizedInfoDictionary {
    NSDictionary *info = %orig;
    if (self != NSBundle.mainBundle || !info) {
        return info;
    }
    NSMutableDictionary *spoofed = [info mutableCopy];
    spoofed[@"CFBundleShortVersionString"] = kUrstaSpoofedShortVersion;
    spoofed[@"CFBundleVersion"] = kUrstaSpoofedBundleVersion;
    return spoofed;
}

- (id)objectForInfoDictionaryKey:(NSString *)key {
    if (self == NSBundle.mainBundle) {
        if ([key isEqualToString:@"CFBundleShortVersionString"]) {
            return kUrstaSpoofedShortVersion;
        }
        if ([key isEqualToString:@"CFBundleVersion"]) {
            return kUrstaSpoofedBundleVersion;
        }
    }
    return %orig;
}

%end
%end

%ctor {
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"tools_disable_all"] || SPKStabilityGuardIsSafeStartupMode())
        return;
    // Always on: without the receipt + version spoof the expired beta
    // base is unusable, so this is no longer preference-gated.
    %init(SPKHideTestFlightNagReceipt);
}
