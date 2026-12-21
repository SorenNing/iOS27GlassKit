#pragma once
#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
// Runtime-verified invocation bridge: no portable spring fallback.
@interface LF27NativeAnimator : NSObject
@property(nonatomic,readonly,getter=isReady) BOOL ready;
@property(nonatomic,readonly,nullable) NSError *failureReason;
@property(nonatomic,copy,nullable) void (^presentationChanged)(double width,double intensity);
// Also covers asynchronous presentation failures; the host must hide/refuse the panel.
@property(nonatomic,copy,nullable) void (^failureOccurred)(NSError *error);
- (instancetype)initWithWidth:(double)width intensity:(double)intensity;
- (BOOL)setWidth:(double)width intensity:(double)intensity tracking:(BOOL)tracking animated:(BOOL)animated;
- (BOOL)getPresentationWidth:(double *)width intensity:(double *)intensity;
- (void)invalidate;
@end
NS_ASSUME_NONNULL_END
