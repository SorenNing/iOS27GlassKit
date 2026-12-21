#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <Foundation/Foundation.h>
#import "Bridge.h"

@interface NGTheseusProbe : NSObject
+ (NSDictionary *)inspectClear:(UIView *)view;
+ (NSDictionary *)snapshot:(UIView *)view path:(NSString *)path;
+ (void)renderNow:(UIView *)view;
+ (NSDictionary *)settings;
@end

@interface NGRecorder : NSObject
@property(nonatomic, readonly) NSMutableArray<NSDictionary *> *checks;
@property(nonatomic, readonly) NSString *output;
@property(nonatomic, readonly) NSUInteger failures;
- (instancetype)initWithOutput:(NSString *)output;
- (void)check:(BOOL)success name:(NSString *)name evidence:(id)evidence;
- (void)capture:(UIView *)view name:(NSString *)name;
- (void)finish;
@end

@interface NGEventSpy : NSObject
@property(nonatomic) NSUInteger count;
@property(nonatomic, strong) NSMutableArray<NSNumber *> *values;
@end

@interface NGPatternView : UIView
@property(nonatomic) NSUInteger phase;
@end

@interface SBDockView : UIView
@property(nonatomic, strong) UIView *backgroundView;
@property(nonatomic, strong) UIButton *icon;
- (void)setBackgroundAlpha:(CGFloat)alpha;
- (CGFloat)backgroundAlpha;
@end
@interface SBFloatingDockPlatterView : SBDockView
@end

FOUNDATION_EXPORT NSArray<UIView *> *NGDescendants(UIView *root);
FOUNDATION_EXPORT void NGPump(NSTimeInterval seconds);
FOUNDATION_EXPORT void NGWritePreferences(BOOL enabledDock);
FOUNDATION_EXPORT void NGRunDockTests(NGRecorder *recorder, UIView *root, dispatch_block_t completion);
FOUNDATION_EXPORT void NGRunResourceTests(NGRecorder *recorder);
FOUNDATION_EXPORT void NGRefreshFixtureDock(UIView *dock);
