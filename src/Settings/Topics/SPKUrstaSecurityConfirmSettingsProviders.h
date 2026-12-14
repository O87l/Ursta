#import <Foundation/Foundation.h>
@class SPKSetting;
@interface SPKUrstaSecurityPrivacySettingsProvider : NSObject
+ (SPKSetting *)rootSetting;
@end
@interface SPKUrstaConfirmActionsSettingsProvider : NSObject
+ (SPKSetting *)rootSetting;
@end
