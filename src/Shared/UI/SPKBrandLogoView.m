#import "SPKBrandLogoView.h"

#import "../../AssetUtils.h"

// ابو العبد (2026-12-15): one mark everywhere — the cuneiform clipboard.
// The old twinkling Sparkle star logo is gone; this view now shows the
// drawn Ursta mark (SPKAssetUtils urstaMarkIcon) with a soft glow and a
// gentle breathing pulse. Public API unchanged for SPKPagedSheetViewController.

@interface SPKBrandLogoView ()
@property (nonatomic, strong) UIImageView *markImageView;
@end

@implementation SPKBrandLogoView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;

        _mainStarContainer = [[UIView alloc] initWithFrame:self.bounds];
        _mainStarContainer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_mainStarContainer];

        // Kept for API compatibility; the flanking twinkles are gone.
        _flankingStarsContainer = [[UIView alloc] initWithFrame:self.bounds];
        _flankingStarsContainer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_flankingStarsContainer];

        _markImageView = [[UIImageView alloc] initWithImage:[SPKAssetUtils urstaMarkIcon]];
        _markImageView.tintColor = [UIColor whiteColor];
        _markImageView.contentMode = UIViewContentModeScaleAspectFit;
        _markImageView.layer.shadowColor = [UIColor whiteColor].CGColor;
        _markImageView.layer.shadowOffset = CGSizeZero;
        _markImageView.layer.shadowRadius = 8.0;
        _markImageView.layer.shadowOpacity = 0.55;
        [_mainStarContainer addSubview:_markImageView];

        [self startAnimating];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];

    // Mark occupies ~62% of the smaller side, centered.
    CGFloat side = MIN(self.bounds.size.width, self.bounds.size.height) * 0.62;
    self.markImageView.frame = CGRectMake((self.bounds.size.width - side) / 2.0,
                                          (self.bounds.size.height - side) / 2.0,
                                          side,
                                          side);
}

- (void)startAnimating {
    [self stopAnimating];

    CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    pulse.fromValue = @0.96;
    pulse.toValue = @1.04;
    pulse.duration = 2.4;
    pulse.autoreverses = YES;
    pulse.repeatCount = HUGE_VALF;
    pulse.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.markImageView.layer addAnimation:pulse forKey:@"pulse"];
}

- (void)stopAnimating {
    [self.markImageView.layer removeAllAnimations];
}

- (void)setScrollProgress:(CGFloat)progress {
    // Gentle tilt instead of the old star spin; a clipboard spinning 90°
    // would look broken.
    CGFloat clamped = MAX(0.0, MIN(progress, 1.0));
    self.mainStarContainer.transform = CGAffineTransformMakeRotation(clamped * 0.12);
    self.flankingStarsContainer.alpha = 1.0;
}

@end
