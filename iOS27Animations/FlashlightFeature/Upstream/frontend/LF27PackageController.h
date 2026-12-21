// Author Ning (upstream reference credit). Apple behavior statically reconstructed.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
NS_ASSUME_NONNULL_BEGIN
@interface LF27PackageController : NSObject
@property(nonatomic, readonly) UIView *packageView;
@property(nonatomic, readonly, getter=isCompatibleWithRuntime) BOOL compatibleWithRuntime;
@property(nonatomic, readonly, getter=isReady) BOOL ready;
@property(nonatomic, readonly, nullable) NSError *failureReason;
// Main thread only. Validates original resources, ABI, published layers and CA states.
- (instancetype)initWithResourceBundle:(NSBundle *)bundle;
- (BOOL)applyIntensity:(double)intensity width:(double)width expanded:(BOOL)expanded touching:(BOOL)touching animated:(BOOL)animated;
// Default hidden: host may supply the aperture rect, already converted into controller.view coordinates.
- (BOOL)layoutSensorShadowInLayer:(CALayer *)container apertureFrame:(CGRect)frame visible:(BOOL)visible;
@end
NS_ASSUME_NONNULL_END
