// Author Ning (reference credit); see NOTES.md for reconstruction provenance.
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
@protocol LF27PanelControllerDelegate <NSObject>
- (void)panelRequestedIntensity:(double)intensity width:(double)width;
- (void)panelRequestedPower:(BOOL)on;
@optional
- (void)panelWillBeginInteraction;
@end
@interface LF27PanelController : UIViewController
@property(nonatomic,weak,nullable) id<LF27PanelControllerDelegate> delegate;
@property(nonatomic,readonly,getter=isReady) BOOL ready;
@property(nonatomic,readonly) BOOL readiness;
@property(nonatomic,readonly,getter=isCompatibleWithRuntime) BOOL compatibleWithRuntime;
@property(nonatomic,readonly,nullable) NSError *failureReason;
@property(nonatomic,readonly,getter=isExpanded) BOOL expanded;
@property(nonatomic,readonly,getter=isInteracting) BOOL interacting;
@property(nonatomic,readonly) BOOL available;
@property(nonatomic,readonly) BOOL panEnabled;
@property(nonatomic,readonly,getter=isPanActive) BOOL panActive;
@property(nonatomic,readonly) NSInteger panState;
// All methods/main view lifecycle are main-thread-only. Missing ABI/resources => !isReady,
// hidden noninteractive view. Host must check isReady BEFORE embedding.
- (instancetype)initWithResourceBundle:(NSBundle *)bundle;
// Unit hardware intensity and unit width, matching the delegate's units.
- (void)updateIntensity:(double)intensity width:(double)width on:(BOOL)on available:(BOOL)available;
- (void)setExpanded:(BOOL)expanded;
- (void)ensureInteractionReady;
- (void)handleDirectTouchPhase:(UITouchPhase)phase locationInView:(CGPoint)location timestamp:(CFTimeInterval)timestamp;
- (void)invalidate;
// Optional aperture geometry in controller.view coordinates, never a hardcoded island frame.
- (void)setSensorShadowApertureFrame:(CGRect)frame visible:(BOOL)visible;
@end
NS_ASSUME_NONNULL_END
