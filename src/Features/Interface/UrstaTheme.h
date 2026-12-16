#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// Ursta accent themes.
//
// A small, defensive theme engine: a preset pair of accent colors applied only
// to well-known UIKit surfaces (window tint, UITabBar/UINavigationBar/UIToolbar
// tint, tab-bar unselected-item tint) plus the tab-bar buttons Instagram
// already exposes to this tweak (IGTabBarButton, declared in
// InstagramHeaders.h). No Instagram classes are swizzled and no private
// selectors are guessed: the engine walks the live window hierarchy, records
// every tint it replaces, and restores the exact originals when the theme is
// turned off. Scoped UIKit lifecycle/background hooks schedule a coalesced
// re-apply when navigation creates new surfaces; UIKit semantic color factories
// and system presentation surfaces are left untouched. Appearance and keyboard
// overrides are restored when the theme is disabled. Off by default.

/// Master switch (BOOL, default NO).
FOUNDATION_EXPORT NSString *const kUrstaThemeEnabledKey;
/// Selected preset identifier (NSString, default @"sunset").
FOUNDATION_EXPORT NSString *const kUrstaThemePresetKey;
/// Full purple gradient background on main surfaces (BOOL, default NO).
/// Only takes effect while the master theme switch is on.
FOUNDATION_EXPORT NSString *const kUrstaThemeGradientKey;
/// Chat theme: purple gradient + accent tint inside DM threads
/// (BOOL, default NO). Only while the master theme switch is on.
FOUNDATION_EXPORT NSString *const kUrstaThemeChatKey;

/// Posted by the settings UI after either preference above changes, so the
/// theme re-applies (or fully reverts) without a restart.
FOUNDATION_EXPORT NSString *const kUrstaThemeBackgroundDimKey;
FOUNDATION_EXPORT NSNotificationName const UrstaThemeDidChangeNotification;
BOOL UrstaThemeHasBackgroundImage(void);
void UrstaThemePickBackgroundImage(void);
void UrstaThemeRemoveBackgroundImage(void);
/// 44x30 preview thumbnail of the picked wallpaper, or nil if none.
UIImage *_Nullable UrstaThemeBackgroundImageThumbnail(void);
/// Custom designer: UIColorPicker writing #RRGGBB to prefKey
/// (ursta_theme_custom_top/mid/bottom or ursta_theme_surface_<name>).
void UrstaThemePickColorForKey(NSString *prefKey, BOOL selectsCustomPreset);
BOOL UrstaThemeHasColorForKey(NSString *prefKey);
void UrstaThemeResetCustomColors(void);

/// Preset picker menu for the settings UI. Commands carry the same
/// defaultsKey/value property-list shape the other topic menus use, so the
/// settings view controller's menuChanged: persists the choice.
UIMenu *UrstaThemePresetMenu(void);

/// Dedicated theme page: preset infos (identifier/title/swatch image),
/// the selected preset id, and selection (enables theme + background so
/// the choice shows immediately).
NSArray<NSDictionary *> *UrstaThemePresetInfos(void);
NSString *UrstaThemeSelectedPresetID(void);
void UrstaThemeSelectPreset(NSString *identifier);

/// Re-reads the preferences and applies or reverts the theme on every window.
/// Safe to call repeatedly and from any thread (work hops to the main queue).
void UrstaThemeApply(void);

/// Registers the change/activation observers once and applies the current
/// preference. Called from the General UI surface installer.
FOUNDATION_EXPORT void SPKInstallUrstaThemeHooksIfEnabled(void);
