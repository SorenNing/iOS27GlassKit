/* GlassPlatter rim port; Theseus Copyright 2025 Vadim Drobinin. Apache-2.0.
 * Adapted for LiquidAlert's fixed-radius rounded rectangles; see NOTICE-GlassPlatter.
 */
#import "LiquidAlertGlassView.h"
#import "LAGlassPlatterMath.h"
#import <QuartzCore/QuartzCore.h>
#import <stdlib.h>
#import <string.h>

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

@interface LAGlassPlatterFill ()
@property(nonatomic,weak) UIVisualEffectView *view;
@property(nonatomic,strong) UIViewPropertyAnimator *animator;
@property(nonatomic) CGFloat transparency;
@property(nonatomic) BOOL dark;
@end

@implementation LAGlassPlatterFill
- (void)reset {
    if (self.animator) {
        [self.animator stopAnimation:YES];
        self.animator = nil;
    }
    self.view = nil;
}

- (void)applyToView:(UIVisualEffectView *)view dark:(BOOL)dark transparency:(CGFloat)transparency {
    if (self.view==view && self.dark==dark && self.transparency==transparency) return;
    [self.animator stopAnimation:YES];
    self.animator=nil;
    self.view=view;
    self.dark=dark;
    self.transparency=transparency;
    if (transparency<=0) {
        view.effect=LAGlassPlatterMaterial(dark);
        return;
    }
    view.effect=nil;
    if (transparency>=100) return;
    // Interpolate the UIKit effect, not the alpha of a view hierarchy.
    __weak UIVisualEffectView *weakView=view;
    UIViewPropertyAnimator *animator=[[UIViewPropertyAnimator alloc] initWithDuration:1 curve:UIViewAnimationCurveLinear animations:^{
        weakView.effect=LAGlassPlatterMaterial(dark);
    }];
    animator.scrubsLinearly=YES;
    [animator startAnimation];
    [animator pauseAnimation];
    animator.fractionComplete=1-transparency/100.0;
    self.animator=animator;
}
- (void)dealloc {
    [_animator stopAnimation:YES];
}
@end

static void LAGPFreePixels(void *info, const void *data, size_t size) {
    (void)info; (void)size;
    free((void *)data);
}

// Takes ownership of pixels (malloc/calloc); zero-copy into CGImage.
static CGImageRef __attribute__((cf_returns_retained)) LAGPMakeImageOwned(uint8_t *pixels, size_t w, size_t h, CGColorSpaceRef space) {
    if (!pixels) return NULL;
    CGDataProviderRef provider=CGDataProviderCreateWithData(NULL,pixels,w*h*4,LAGPFreePixels);
    if (!provider) { free(pixels); return NULL; }
    CGImageRef image=CGImageCreate(w,h,8,32,w*4,space,kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst,
                                   provider,NULL,false,kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    return image;
}

static NSArray *LAGPRimImages(CGSize size, CGRect body, CGFloat radius, CGFloat scale, BOOL dark, CGFloat shadeGain, CGFloat glowGain, NSString *key) {
    static NSCache<NSString *,NSArray *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        cache=[NSCache new];
        cache.totalCostLimit=6*1024*1024;
        cache.countLimit=8;
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidReceiveMemoryWarningNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(__unused NSNotification *note) {
            [cache removeAllObjects];
        }];
    });
    NSArray *cached=[cache objectForKey:key];
    if (cached) return cached;
    if (size.width*scale>3072 || size.height*scale>3072) return nil;
    const size_t w=(size_t)llround(size.width*scale), h=(size_t)llround(size.height*scale);
    if (!w || !h || w*h>2000000) return nil;
    uint8_t *shade=calloc(w*h,4), *glow=calloc(w*h,4);
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!shade || !glow || !space) { free(shade); free(glow); if (space) CGColorSpaceRelease(space); return nil; }
    const double cx=CGRectGetMidX(body)*scale, cy=CGRectGetMidY(body)*scale;
    const double hw=body.size.width*scale/2, hh=body.size.height*scale/2, r=radius*scale;
    const double skipX=hw-fmax(r,128), skipY=hh-fmax(r,128);
    const double flatHalfW=hw-r;
    const double flatHalfH=hh-r;
    uint32_t *shade32=(uint32_t *)shade;
    uint32_t *glow32=(uint32_t *)glow;
    size_t midRowTemplate=h;

    for (size_t y=0;y<h;y++) {
        const double dy=(double)y+0.5-cy;
        const double absDy=fabs(dy);
        const size_t rowOffset=y*w;
        const BOOL inCenterY=(skipY>0 && absDy<skipY);
        // Inside the vertical straight band (absDy < hh - max(r, 128)), every non-zero
        // pixel has qx > qy so LAGPRim depends solely on dx. Reuse the first computed row.
        if (inCenterY) {
            if (midRowTemplate<h) {
                memcpy(shade32+rowOffset, shade32+midRowTemplate*w, w*sizeof(uint32_t));
                memcpy(glow32+rowOffset, glow32+midRowTemplate*w, w*sizeof(uint32_t));
                continue;
            }
            midRowTemplate=y;
        }
        const double qy=absDy-flatHalfH;

        // Horizontal straight band: for x where |dx| <= flatHalfW and qy > qx,
        // LAGPRim returns {qy - r, 0, sy} independent of dx. Fill via 32-bit word run.
        size_t flatStart=w, flatEnd=0;
        uint32_t flatShadeWord=0, flatGlowWord=0;
        if (flatHalfW>0 && !inCenterY) {
            // Condition: |dx| <= flatHalfW AND |dx| - flatHalfW < qy  =>  |dx| < flatHalfW + min(0, qy)
            const double limit=flatHalfW+(qy<0 ? qy : 0.0);
            if (limit>1.0) {
                double lo=cx-limit-0.5, hi=cx+limit-0.5;
                long s=(long)ceil(lo)+1, e=(long)floor(hi)-1;
                if (s<0) s=0;
                if (e>=(long)w) e=(long)w-1;
                if (s<=e) {
                    flatStart=(size_t)s;
                    flatEnd=(size_t)e;
                    LAGPRimBytes p=LAGPSampleRim(LAGPRim(0,dy,hw,hh,r),dark);
                    uint8_t sa=LAGPBoostByte(p.shade,shadeGain);
                    uint8_t ga=LAGPBoostByte(p.glow,glowGain);
                    flatShadeWord=((uint32_t)sa)<<24;
                    flatGlowWord=(uint32_t)ga | (((uint32_t)ga)<<8) | (((uint32_t)ga)<<16) | (((uint32_t)ga)<<24);
                }
            }
        }

        // Center zero-skip band: |dx| < skipX when inCenterY.
        size_t zeroStart=w, zeroEnd=0;
        if (inCenterY && skipX>1.0) {
            double lo=cx-skipX-0.5, hi=cx+skipX-0.5;
            long s=(long)ceil(lo)+1, e=(long)floor(hi)-1;
            if (s<0) s=0;
            if (e>=(long)w) e=(long)w-1;
            if (s<=e) { zeroStart=(size_t)s; zeroEnd=(size_t)e; }
        }

        for (size_t x=0;x<w;x++) {
            if (x==zeroStart) { x=zeroEnd; continue; }
            if (x==flatStart) {
                if (flatShadeWord) {
                    for (size_t fx=flatStart; fx<=flatEnd; fx++) shade32[rowOffset+fx]=flatShadeWord;
                }
                if (flatGlowWord) {
                    for (size_t fx=flatStart; fx<=flatEnd; fx++) glow32[rowOffset+fx]=flatGlowWord;
                }
                x=flatEnd;
                continue;
            }
            const double dx=(double)x+0.5-cx;
            if (inCenterY && fabs(dx)<skipX) continue;
            LAGPRimBytes p=LAGPSampleRim(LAGPRim(dx,dy,hw,hh,r),dark);
            if (p.shade) {
                shade[(rowOffset+x)*4+3]=LAGPBoostByte(p.shade,shadeGain);
            }
            if (p.glow) {
                uint8_t g=LAGPBoostByte(p.glow,glowGain);
                glow32[rowOffset+x]=(uint32_t)g | (((uint32_t)g)<<8) | (((uint32_t)g)<<16) | (((uint32_t)g)<<24);
            }
        }
    }
    CGImageRef a=LAGPMakeImageOwned(shade,w,h,space), b=LAGPMakeImageOwned(glow,w,h,space);
    CGColorSpaceRelease(space);
    NSArray *images=(a && b) ? @[(__bridge id)a,(__bridge id)b] : nil;
    if (images) [cache setObject:images forKey:key cost:w*h*8];
    if (a) CGImageRelease(a);
    if (b) CGImageRelease(b);
    return images;
}

@interface LAGlassPlatterChrome ()
@property(nonatomic,strong) CALayer *shade;
@property(nonatomic,strong) CALayer *glow;
@property(nonatomic,strong) CALayer *shadow;
@property(nonatomic,copy) NSString *key;
@property(nonatomic) CGRect lastBody;
@property(nonatomic) CGFloat lastRadius;
@property(nonatomic) CGFloat lastScale;
@property(nonatomic) BOOL lastDark;
@property(nonatomic) float lastRimShade;
@property(nonatomic) float lastRimGlow;
@property(nonatomic) float lastCardShadow;
@property(nonatomic,weak) UIWindow *lastWindow;
@property(nonatomic,weak) CALayer *lastHostLayer;
@end

@implementation LAGlassPlatterChrome
- (instancetype)init {
    if (!(self=[super init])) return nil;
    _shade=[CALayer layer]; _glow=[CALayer layer]; _shadow=[CALayer layer];
    _glow.compositingFilter=@"plusL";
    _shadow.shadowColor=UIColor.blackColor.CGColor;
    _shadow.shadowOffset=CGSizeMake(0,LA_GP_SHADOW_OFFSET);
    _shadow.shadowRadius=LA_GP_SHADOW_SIGMA;
    return self;
}

- (void)detach {
    [self.shade removeFromSuperlayer];
    [self.glow removeFromSuperlayer];
    [self.shadow removeFromSuperlayer];
    self.lastHostLayer=nil;
}

- (void)dealloc {
    // No UIKit calls; owned decorative layers must not survive the styling state.
    [_shade removeFromSuperlayer]; [_glow removeFromSuperlayer]; [_shadow removeFromSuperlayer];
}

- (void)applyToView:(UIView *)view body:(CGRect)body radius:(CGFloat)radius dark:(BOOL)dark config:(LAConfig)config {
    if (CGRectIsEmpty(body) || CGRectIsInfinite(body) || !isfinite(radius)) { [self detach]; return; }
    UIWindow *window=view.window;
    CGFloat scale=MIN(3,MAX(1,view.traitCollection.displayScale ?: (window.screen.scale ?: UIScreen.mainScreen.scale)));
    CALayer *hostLayer=view.layer;
    if (self.lastHostLayer==hostLayer && self.lastWindow==window &&
        self.shadow.superlayer==hostLayer && self.shade.superlayer==hostLayer && self.glow.superlayer==hostLayer &&
        CGRectEqualToRect(self.lastBody,body) && self.lastRadius==radius && self.lastScale==scale &&
        self.lastDark==dark && self.lastRimShade==config.rimShade && self.lastRimGlow==config.rimGlow &&
        self.lastCardShadow==config.cardShadow) {
        return;
    }
    self.lastHostLayer=hostLayer;
    self.lastWindow=window;
    self.lastBody=body;
    self.lastRadius=radius;
    self.lastScale=scale;
    self.lastDark=dark;
    self.lastRimShade=config.rimShade;
    self.lastRimGlow=config.rimGlow;
    self.lastCardShadow=config.cardShadow;

    CGRect frame=CGRectInset(body,-2,-2);
    if (window) {
        CGRect mapped=[view convertRect:frame toView:window];
        if (fabs(mapped.size.width-frame.size.width)<0.01 && fabs(mapped.size.height-frame.size.height)<0.01) {
            CGFloat x=floor(CGRectGetMinX(mapped)*scale)/scale, y=floor(CGRectGetMinY(mapped)*scale)/scale;
            frame=CGRectMake(frame.origin.x+x-mapped.origin.x,frame.origin.y+y-mapped.origin.y,
                             ceil(CGRectGetMaxX(mapped)*scale)/scale-x,ceil(CGRectGetMaxY(mapped)*scale)/scale-y);
        }
    }
    CGRect local=CGRectOffset(body,-frame.origin.x,-frame.origin.y);
    NSString *key=[NSString stringWithFormat:@"%ld/%ld/%.2f/%.2f/%.2f/%.2f/%.2f/%.1f/%d/%.3f/%.3f",
                   (long)llround(frame.size.width*scale),(long)llround(frame.size.height*scale),
                   local.origin.x,local.origin.y,local.size.width,local.size.height,radius,scale,dark,config.rimShade,config.rimGlow];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (self.shadow.superlayer!=hostLayer) [hostLayer insertSublayer:self.shadow atIndex:0];
    if (self.shade.superlayer!=hostLayer) [hostLayer addSublayer:self.shade];
    if (self.glow.superlayer!=hostLayer) [hostLayer addSublayer:self.glow];
    self.shade.frame=self.glow.frame=frame;
    self.shadow.shadowOpacity=LA_GP_SHADOW_OPACITY*config.cardShadow;
    if (![self.key isEqualToString:key]) {
        NSArray *images=(config.rimGlow>0 || config.rimShade>0) ?
            LAGPRimImages(frame.size,local,radius,scale,dark,config.rimShade,config.rimGlow,key) : nil;
        self.shade.contents=images.count==2 ? images[0] : nil;
        self.glow.contents=images.count==2 ? images[1] : nil;
        self.shade.contentsScale=self.glow.contentsScale=scale;
        self.key=key;
    }
    if (!CGRectEqualToRect(self.shadow.frame,body) || self.shadow.cornerRadius!=radius) {
        self.shadow.frame=body;
        self.shadow.cornerRadius=radius;
        self.shadow.shadowPath=[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero,body.size} cornerRadius:radius].CGPath;
    }
    [CATransaction commit];
}
@end

@interface LiquidAlertGlassView ()
@property(nonatomic,strong) UIVisualEffectView *platter;
@property(nonatomic,strong) LAGlassPlatterChrome *chrome;
@property(nonatomic) LAConfig appearance;
@property(nonatomic,strong) LAGlassPlatterFill *fill;
@end

@implementation LiquidAlertGlassView
- (instancetype)initWithFrame:(CGRect)frame config:(LAConfig)config {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.userInteractionEnabled=NO;
    self.opaque=NO;
    _appearance=config;
    _platter=[[UIVisualEffectView alloc] initWithEffect:nil];
    _fill=[LAGlassPlatterFill new];
    _platter.userInteractionEnabled=NO;
    _platter.clipsToBounds=YES;
    [self addSubview:_platter];
    _chrome=[LAGlassPlatterChrome new];
    return self;
}

- (void)updateAppearance:(LAConfig)config {
    LAConfig old=self.appearance;
    if (old.cornerRadius==config.cornerRadius && old.rimGlow==config.rimGlow &&
        old.rimShade==config.rimShade && old.cardShadow==config.cardShadow &&
        old.glassTransparency==config.glassTransparency) return;
    self.appearance=config;
    [self setNeedsLayout];
}

- (void)fadeOutEffect {
    [self.fill reset];
    self.platter.effect=nil;
}

- (void)restoreEffect {
    BOOL dark=self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    [self.fill applyToView:self.platter dark:dark transparency:self.appearance.glassTransparency];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (CGRectIsEmpty(self.bounds)) return;
    CGRect shell=CGRectInset(self.bounds,LA_GP_SIDE_INSET,-LA_GP_OUTSET);
    CGRect body=CGRectInset(shell,LA_GP_BODY_INSET,LA_GP_BODY_INSET);
    if (CGRectIsEmpty(body)) return;
    CGFloat radius=LAGPRadius(body.size.width,body.size.height,self.appearance.cornerRadius);
    BOOL dark=self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self.fill applyToView:self.platter dark:dark transparency:self.appearance.glassTransparency];
    if (!CGRectEqualToRect(self.platter.frame,body)) self.platter.frame=body;
    if (self.platter.layer.cornerRadius!=radius) self.platter.layer.cornerRadius=radius;
    [self.chrome applyToView:self body:body radius:radius dark:dark config:self.appearance];
    [CATransaction commit];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!previousTraitCollection ||
        [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection] ||
        self.traitCollection.displayScale!=previousTraitCollection.displayScale) {
        [self setNeedsLayout];
        if (self.window && self.bounds.size.width > 2.0 && self.bounds.size.height > 2.0) {
            [UIView performWithoutAnimation:^{
                [self layoutIfNeeded];
            }];
        }
    }
}
@end
