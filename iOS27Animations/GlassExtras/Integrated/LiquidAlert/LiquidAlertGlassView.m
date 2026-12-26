/* 100% @glass-hq/liquid-glass Metal replacement for LiquidAlert (PopupGlass).
 * Main alert cards render through the shared LGLiquidAlertGlassHost (exact upstream LGGlassSurface recipe +
 * cross-window backdrop capture), while inner compact capsules (buttons/textfields inside the alert)
 * use lightweight translucent liquid-glass rim chrome so multiple surfaces never stack into a dark opaque slab.
 */
#import "LiquidAlertGlassView.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>

static UIView *LACreateMetalHostView(CGRect frame, CGFloat radius, CGFloat transparency, UIView *excludedHost);
static void LAUpdateMetalHostView(UIView *host, CGRect frame, CGFloat radius, CGFloat transparency);
static BOOL LAIsInnerCompactCapsule(UIView *view, CGRect body);

static void LASetGlassGains(UIView *host, LAConfig config) {
    SEL sel = NSSelectorFromString(@"applyGlow:shade:shadow:");
    if ([host respondsToSelector:sel]) {
        ((void (*)(id,SEL,CGFloat,CGFloat,CGFloat))objc_msgSend)(host,sel,config.rimGlow,config.rimShade,config.cardShadow);
    }
}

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

static BOOL LAIsInnerCompactCapsule(UIView *view, CGRect body) {
    if (body.size.height <= 68.0) return YES;
    UIView *cur = view.superview;
    int depth = 0;
    while (cur && depth < 5) {
        if ([cur isKindOfClass:[UIScrollView class]]) return YES;
        cur = cur.superview;
        depth++;
    }
    return NO;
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
    if (view) {
        view.effect = nil;
        view.backgroundColor = UIColor.clearColor;
    }
}
@end

@interface LAGlassPlatterChrome ()
@property (nonatomic, weak) UIView *targetView;
@property (nonatomic, strong) UIView *metalHost;
@property (nonatomic, strong) CALayer *capsuleRimLayer;
@end

@implementation LAGlassPlatterChrome

- (void)applyToView:(UIView *)view body:(CGRect)body radius:(CGFloat)radius dark:(BOOL)dark config:(LAConfig)config {
    if (!view || CGRectIsEmpty(body)) return;
    if (self.targetView != view) {
        [self detach];
        self.targetView = view;
    }

    if (LAIsInnerCompactCapsule(view, body)) {
        // Lightweight translucent liquid-glass pill rim for buttons/fields inside an already-glassed alert card
        if (self.metalHost) {
            [self.metalHost removeFromSuperview];
            self.metalHost = nil;
        }
        if (!self.capsuleRimLayer) {
            CALayer *rim = [CALayer layer];
            rim.cornerCurve = kCACornerCurveContinuous;
            [view.layer insertSublayer:rim atIndex:0];
            self.capsuleRimLayer = rim;
        }
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.capsuleRimLayer.opacity = 1.0 - config.glassTransparency / 100.0;
        self.capsuleRimLayer.frame = body;
        self.capsuleRimLayer.cornerRadius = radius;
        self.capsuleRimLayer.backgroundColor = dark
            ? [UIColor colorWithWhite:1.0 alpha:0.13].CGColor
            : [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;
        self.capsuleRimLayer.borderWidth = 0.75;
        self.capsuleRimLayer.borderColor = dark
            ? [UIColor colorWithWhite:1.0 alpha:0.26].CGColor
            : [UIColor colorWithWhite:1.0 alpha:0.65].CGColor;
        [CATransaction commit];
        return;
    }

    if (self.capsuleRimLayer) {
        [self.capsuleRimLayer removeFromSuperlayer];
        self.capsuleRimLayer = nil;
    }

    if (!self.metalHost) {
        self.metalHost = LACreateMetalHostView(body, radius, config.glassTransparency, view.superview ?: view);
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
    LASetGlassGains(self.metalHost, config);
}

- (void)detach {
    [self.metalHost removeFromSuperview];
    self.metalHost = nil;
    [self.capsuleRimLayer removeFromSuperlayer];
    self.capsuleRimLayer = nil;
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
        _metalHost = LACreateMetalHostView(self.bounds, rad, config.glassTransparency, nil);
        LASetGlassGains(_metalHost, config);
        if (_metalHost) {
            _metalHost.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [self addSubview:_metalHost];
        }
    }
    return self;
}

- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (self.metalHost && self.superview) {
        SEL setExcl = NSSelectorFromString(@"setExcludedHost:");
        if ([self.metalHost respondsToSelector:setExcl]) {
            ((void (*)(id, SEL, id))objc_msgSend)(self.metalHost, setExcl, self.superview.superview ?: self.superview);
        }
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.metalHost || CGRectIsEmpty(self.bounds)) return;
    CGFloat rad = self.config.cornerRadius > 0 ? self.config.cornerRadius : 22.0;
    LAUpdateMetalHostView(self.metalHost, self.bounds, rad, self.config.glassTransparency);
}

- (void)updateAppearance:(LAConfig)config {
    self.config = config;
    LASetGlassGains(self.metalHost, config);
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
