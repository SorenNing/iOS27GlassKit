#import "TabBarFeature/Generated/I27TB_Host.h"
#import "TabBarFeature/Generated/I27TB_TabBarIntegration.h"
#import "LiquidGlassCore/LGShaderTypes.h"

#import <QuartzCore/QuartzCore.h>
NS_ASSUME_NONNULL_BEGIN
@interface LGSurfaceFilter : NSObject
+ (BOOL)install:(id)filter on:(CALayer *)layer NS_SWIFT_NAME(install(_:on:));
+ (BOOL)menusEnabled NS_SWIFT_NAME(menusEnabled());
+ (void)blur:(CGFloat)radius on:(CALayer *)layer NS_SWIFT_NAME(blur(_:on:));
@end
NS_ASSUME_NONNULL_END
