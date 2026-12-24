/* 100% @glass-hq/liquid-glass Metal replacement for LiquidAlert (PopupGlass).
 * Bridges LiquidAlertGlassView & LAGlassPlatterChrome to the shared LGLiquidAlertGlassHost
 * (LGGlassSurface + 1:1 panel.ts [0.32, 0.8] spring expansion animation).
 */
#import "LiquidAlertGlassView.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>

static UIView *LACreateMetalHostView(CGRect frame, CGFloat radius, CGFloat transparency, UIView *excludedHost) {
    Class cls = NSClassFromString(@"LGLiquidAlertGlassHost");
    if (!cls) return nil;
    UIView *host = [[cls alloc] initWithFrame:frame];
    if (!host) return nil;
    SEL setRadius = NSSelectorFromString(@"setCornerRadiusPt:");
    if ([host respondsToSelector:setRadius]) {
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(host, setRadius, radius);
    }
    SEL setTrans = NSSelectorFromString(@"setTransparencyPct:");
    if ([host respondsToSelector:setTrans]) {
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(host, setTrans, transparency);
    }
    SEL setExcl = NSSelectorFromString(@"setExcludedHost:");
    if (excludedHost && [host respondsToSelector:setExcl]) {
        ((void (*)(id, SEL, id))objc_msgSend)(host, setExcl, excludedHost);
    }
    return host;
}

static void LAUpdateMetalHostView(UIView *host, CGRect frame, CGFloat radius, CGFloat transparency) {
    if (!host) return;
    if (!CGRectEqualToRect(host.frame, frame)) {
        host.frame = frame;
    }
    SEL setRadius = NSSelectorFromString(@"setCornerRadiusPt:");
    if ([host respondsToSelector:setRadius]) {
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(host, setRadius, radius);
    }
    SEL setTrans = NSSelectorFromString(@"setTransparencyPct:");
    if ([host respondsToSelector:setTrans]) {
        ((void (*)(id, SEL, CGFloat))objc_msgSend)(host, setTrans, transparency);
    }
}

UIBlurEffect *LAGlassPlatterMaterial(BOOL dark) {
    static UIBlurEffect *lightEffect;
    static UIBlurEffect *darkEffect;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lightEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight];
        darkEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    });
    return dark ? darkEffect : lightEffect;
}

@implementation LAGlassPlatterFill
- (void)reset {
}

- (void)applyToView:(UIVisualEffectView *)view dark:(BOOL)dark transparency:(CGFloat)transparency {
    (void)dark; (void)transparency;
    // Clear legacy UIVisualEffectView backdrop so the underlying Metal LGGlassSurface renders cleanly
    if (view) {
        view.effect = nil;
        view.backgroundColor = UIColor.clearColor;
    }
}
@end

@interface LAGlassPlatterChrome ()
@property (nonatomic, weak) UIView *targetView;
@property (nonatomic, strong) UIView *metalHost;
@end

@implementation LAGlassPlatterChrome

- (void)applyToView:(UIView *)view body:(CGRect)body radius:(CGFloat)radius dark:(BOOL)dark config:(LAConfig)config {
    (void)dark;
    if (!view || CGRectIsEmpty(body)) return;
    if (self.targetView != view) {
        [self detach];
        self.targetView = view;
    }
    if (!self.metalHost) {
        self.metalHost = LACreateMetalHostView(body, radius, config.glassTransparency, view);
        if (self.metalHost) {
            self.metalHost.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [view insertSubview:self.metalHost atIndex:0];
        }
    } else {
        if (self.metalHost.superview != view) {
            [view insertSubview:self.metalHost atIndex:0];
        }
        LAUpdateMetalHostView(self.metalHost, body, radius, config.glassTransparency);
    }
}

- (void)detach {
    [self.metalHost removeFromSuperview];
    self.metalHost = nil;
    self.targetView = nil;
}

- (void)dealloc {
    [self detach];
}

@end

@interface LiquidAlertGlassView ()
@property (nonatomic, assign) LAConfig config;
@property (nonatomic, strong) UIView *metalHost;
@end

@implementation LiquidAlertGlassView

- (instancetype)initWithFrame:(CGRect)frame config:(LAConfig)config {
    self = [super initWithFrame:frame];
    if (self) {
        _config = config;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.clipsToBounds = NO;
        self.userInteractionEnabled = NO;
        CGFloat rad = config.cornerRadius > 0 ? config.cornerRadius : 22.0;
        _metalHost = LACreateMetalHostView(self.bounds, rad, config.glassTransparency, self);
        if (_metalHost) {
            _metalHost.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self addSubview:_metalHost];
        }
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.metalHost || CGRectIsEmpty(self.bounds)) return;
    CGFloat rad = self.config.cornerRadius > 0 ? self.config.cornerRadius : 22.0;
    LAUpdateMetalHostView(self.metalHost, self.bounds, rad, self.config.glassTransparency);
}

- (void)updateAppearance:(LAConfig)config {
    self.config = config;
    if (self.metalHost) {
        CGFloat rad = config.cornerRadius > 0 ? config.cornerRadius : 22.0;
        LAUpdateMetalHostView(self.metalHost, self.bounds, rad, config.glassTransparency);
    }
}

- (void)fadeOutEffect {
    if (self.metalHost) {
        SEL sel = NSSelectorFromString(@"setGlassVisible:");
        if ([self.metalHost respondsToSelector:sel]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(self.metalHost, sel, NO);
        }
    }
}

- (void)restoreEffect {
    if (self.metalHost) {
        SEL sel = NSSelectorFromString(@"setGlassVisible:");
        if ([self.metalHost respondsToSelector:sel]) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(self.metalHost, sel, YES);
        }
    }
}

@end
