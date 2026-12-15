#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Ursta brand mark view: the drawn cuneiform clipboard (one mark
/// everywhere, ابو العبد 2026-12-15) with a soft glow and breathing pulse.
/// Scales to fit its bounds.
@interface SPKBrandLogoView : UIView

@property (nonatomic, strong, readonly) UIView *mainStarContainer;
@property (nonatomic, strong, readonly) UIView *flankingStarsContainer;

/// Starts the breathing animation.
- (void)startAnimating;

/// Stops the animations.
- (void)stopAnimating;

/// Dynamically scales and fades the logo parts based on the scroll progress of the onboarding sheet.
- (void)setScrollProgress:(CGFloat)progress;

@end

NS_ASSUME_NONNULL_END
