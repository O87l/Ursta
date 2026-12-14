#import <Foundation/Foundation.h>

// Ursta Feature Lab preference keys.
//
// The lab only exposes Instagram experiment gates that are already referenced
// by name in this codebase (see LiquidGlass.xm): the
// IGLiquidGlassNavigationExperimentHelper getters and the
// IGFloatingTabBarEnabled C symbol. No generic gatekeeper / mobileconfig /
// feature-flag surface is referenced anywhere in src/ or InstagramHeaders.h,
// so no other flag names are listed or invented here. Each toggle forces its
// one gate on independently of the main Liquid Glass preference; all are off
// by default and take effect after a restart (the hooks install at launch).

/// Forces IGLiquidGlassNavigationExperimentHelper isEnabled /
/// overrideIsEnabled:YES (iOS 26+ hook path in LiquidGlass.xm).
FOUNDATION_EXPORT NSString *const kUrstaFeatureLabLiquidGlassNavKey;
/// Forces IGLiquidGlassNavigationExperimentHelper
/// isHomeFeedHeaderEnabled (iOS 26+ hook path in LiquidGlass.xm).
FOUNDATION_EXPORT NSString *const kUrstaFeatureLabLiquidGlassHomeHeaderKey;
/// Forces the IGFloatingTabBarEnabled C symbol on (fishhook in
/// LiquidGlass.xm, any iOS).
FOUNDATION_EXPORT NSString *const kUrstaFeatureLabFloatingTabBarKey;
