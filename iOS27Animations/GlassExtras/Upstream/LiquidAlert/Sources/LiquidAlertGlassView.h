#ifndef LIQUID_ALERT_GLASS_VIEW_H
#define LIQUID_ALERT_GLASS_VIEW_H

#import <UIKit/UIKit.h>
#import "LiquidAlertConfig.h"

@interface LiquidAlertGlassView : UIView

- (instancetype)initWithFrame:(CGRect)frame config:(LAConfig)config;
- (void)updateAppearance:(LAConfig)config;
- (void)fadeOutEffect;
- (void)restoreEffect;
@end

// Decorative layers only; leaves the native view tree and interaction untouched.
@interface LAGlassPlatterChrome : NSObject
- (void)applyToView:(UIView *)view body:(CGRect)body radius:(CGFloat)radius dark:(BOOL)dark config:(LAConfig)config;
- (void)detach;
@end

// Adjust only a dedicated decorative effect view, never a content container.
@interface LAGlassPlatterFill : NSObject
- (void)applyToView:(UIVisualEffectView *)view dark:(BOOL)dark transparency:(CGFloat)transparency;
- (void)reset;
@end

UIBlurEffect *LAGlassPlatterMaterial(BOOL dark);

#endif /* LIQUID_ALERT_GLASS_VIEW_H */
