// Copyright (c) Ning. Independent iOS 27.3 Flashlight-Dynamic.ca controller.
#import "LF27PackageController.h"
#import "LF27Math.hpp"
#import <objc/runtime.h>
#import <objc/message.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>

@interface BSUICAPackageView : UIView
- (instancetype)initWithURL:(NSURL *)url;
- (id)publishedObjectWithName:(NSString *)name;
- (BOOL)setState:(NSString *)state animated:(BOOL)animated;
- (BOOL)setState:(NSString *)state onLayer:(CALayer *)layer animated:(BOOL)animated transitionSpeed:(double)speed completion:(id)completion;
@end

@interface CALayer (LF27PortalABI)
- (void)setSourceLayer:(CALayer *)source;
- (void)setHidesSourceLayer:(BOOL)hides;
@end

static NSError *LF27Error(NSString *text);
static const char *LF27Unqualified(const char *t);
static BOOL LF27ABI(Class cls, NSString *name, const char *result, NSArray<NSString *> *arguments);
static void LF27RelaxTransitionFrameRates(CALayer *layer, SEL stateTransitionsSel, SEL elementsSel, SEL animationSel, SEL rangeSel, SEL setRangeSel, bool rangeValid);
static void LF27OptimizePackageLayers(CALayer *layer, CALayer *indicatorLayer, CALayer *ticksringLayer, Class backdropClass, Class replicatorClass, SEL setEnabledSel, SEL setGroupNameSel, SEL stateTransitionsSel, SEL elementsSel, SEL animationSel, SEL rangeSel, SEL setRangeSel, bool rangeValid);
static NSString *gLF27VerifiedBundlePath;

static void LF27RelaxTransitionFrameRates(CALayer *layer, SEL stateTransitionsSel, SEL elementsSel, SEL animationSel, SEL rangeSel, SEL setRangeSel, bool rangeValid) {
    if (!rangeValid || !layer || !stateTransitionsSel || !elementsSel || !animationSel || !rangeSel || !setRangeSel) return;
    if (![layer respondsToSelector:stateTransitionsSel]) return;
    @try {
        id transitions = ((id(*)(id, SEL))objc_msgSend)(layer, stateTransitionsSel);
        if (![transitions isKindOfClass:NSArray.class]) return;
        for (id transition in (NSArray *)transitions) {
            if (![transition respondsToSelector:elementsSel]) continue;
            id elements = ((id(*)(id, SEL))objc_msgSend)(transition, elementsSel);
            if (![elements isKindOfClass:NSArray.class]) continue;
            for (id element in (NSArray *)elements) {
                if (![element respondsToSelector:animationSel]) continue;
                id anim = ((id(*)(id, SEL))objc_msgSend)(element, animationSel);
                if (![anim isKindOfClass:CAAnimation.class]) continue;
                if (![anim respondsToSelector:rangeSel] || ![anim respondsToSelector:setRangeSel]) continue;
                CAFrameRateRange range = ((CAFrameRateRange(*)(id, SEL))objc_msgSend)(anim, rangeSel);
                if (range.minimum > 60.0f) {
                    float maxRate = range.maximum >= 60.0f ? range.maximum : 120.0f;
                    float prefRate = range.preferred >= 60.0f ? range.preferred : 120.0f;
                    ((void(*)(id, SEL, CAFrameRateRange))objc_msgSend)(
                        anim, setRangeSel, CAFrameRateRangeMake(60.0f, maxRate, prefRate));
                }
            }
        }
    } @catch (NSException *) {}
}

static void LF27OptimizePackageLayers(CALayer *layer, CALayer *indicatorLayer, CALayer *ticksringLayer, Class backdropClass, Class replicatorClass, SEL setEnabledSel, SEL setGroupNameSel, SEL stateTransitionsSel, SEL elementsSel, SEL animationSel, SEL rangeSel, SEL setRangeSel, bool rangeValid) {
    if (!layer) return;
    if (layer.shouldRasterize) {
        layer.shouldRasterize = NO;
    }
    NSString *lname = layer.name;
    BOOL preserveEdgeAA = lname &&
        ([lname isEqualToString:@"circle"] ||
         [lname isEqualToString:@"tick"] ||
         [lname isEqualToString:@"arc_crop_left"] ||
         [lname isEqualToString:@"arc_crop_right"] ||
         [lname isEqualToString:@"bottom subtract"] ||
         [lname isEqualToString:@"moon"]);
    if (layer.allowsEdgeAntialiasing && !preserveEdgeAA) {
        layer.allowsEdgeAntialiasing = NO;
    }
    if (layer.allowsGroupOpacity && layer.sublayers.count == 0 && !(backdropClass && [layer isKindOfClass:backdropClass])) {
        layer.allowsGroupOpacity = NO;
    }
    if (lname && [lname isEqualToString:@"shadow by itself-v3b.png"] && layer.opacity <= 0.001f) {
        layer.hidden = YES;
    }
    if (lname && [lname isEqualToString:@"contents"] && layer.filters.count > 0) {
        @try {
            for (id flt in layer.filters) {
                if ([flt respondsToSelector:@selector(setValue:forKey:)]) {
                    id type = [flt valueForKey:@"type"];
                    if ([type isKindOfClass:NSString.class] && [(NSString *)type isEqualToString:@"gaussianBlur"]) {
                        [flt setValue:@"low" forKey:@"inputQuality"];
                    }
                }
            }
        } @catch (NSException *) {}
    }
    LF27RelaxTransitionFrameRates(layer, stateTransitionsSel, elementsSel, animationSel, rangeSel, setRangeSel, rangeValid);
    if (replicatorClass && [layer isKindOfClass:replicatorClass] && layer != ticksringLayer) {
        CAReplicatorLayer *rep = (CAReplicatorLayer *)layer;
        if (rep.instanceCount > 16) {
            rep.instanceCount = 16;
            rep.instanceTransform = CATransform3DMakeRotation((CGFloat)(M_PI / 16.0), 0.0, 1.0, 0.0);
        }
    }
    if (backdropClass && [layer isKindOfClass:backdropClass]) {
        if ([layer respondsToSelector:setEnabledSel]) {
            IMP imp = [layer methodForSelector:setEnabledSel];
            ((void(*)(id, SEL, BOOL))imp)(layer, setEnabledSel, NO);
        }
        if ([layer respondsToSelector:setGroupNameSel]) {
            IMP imp = [layer methodForSelector:setGroupNameSel];
            NSString *group = (layer == indicatorLayer) ? @"LF27.IndicatorDisabled" : @"LF27.BeamBackdropDisabled";
            ((void(*)(id, SEL, NSString *))imp)(layer, setGroupNameSel, group);
        }
        layer.filters = nil;
        if (layer == indicatorLayer) {
            BOOL hasBoost = NO;
            for (CALayer *sub in layer.sublayers) {
                if ([sub.name isEqualToString:@"LF27IndicatorBoost"]) {
                    hasBoost = YES;
                    break;
                }
            }
            if (!hasBoost) {
                CALayer *boost = [CALayer layer];
                boost.name = @"LF27IndicatorBoost";
                boost.frame = layer.bounds;
                boost.backgroundColor = [UIColor whiteColor].CGColor;
                boost.opacity = 0.58f;
                boost.zPosition = -1.0f;
                boost.actions = @{@"bounds": NSNull.null, @"position": NSNull.null, @"opacity": NSNull.null};
                [layer insertSublayer:boost atIndex:0];
            }
        } else {
            layer.hidden = YES;
            layer.opacity = 0.0f;
        }
    }
    if (layer.mask) {
        LF27OptimizePackageLayers(layer.mask, indicatorLayer, ticksringLayer, backdropClass, replicatorClass, setEnabledSel, setGroupNameSel, stateTransitionsSel, elementsSel, animationSel, rangeSel, setRangeSel, rangeValid);
    }
    for (CALayer *child in layer.sublayers) {
        LF27OptimizePackageLayers(child, indicatorLayer, ticksringLayer, backdropClass, replicatorClass, setEnabledSel, setGroupNameSel, stateTransitionsSel, elementsSel, animationSel, rangeSel, setRangeSel, rangeValid);
    }
}

static NSError *LF27Error(NSString *text) {
    return [NSError errorWithDomain:@"LF27Frontend" code:1 userInfo:@{NSLocalizedDescriptionKey: text}];
}

static const char *LF27Unqualified(const char *t) {
    while (t && *t && strchr("rnNoORV", *t)) ++t;
    return t ? t : "";
}

static BOOL LF27ABI(Class cls, NSString *name, const char *result, NSArray<NSString *> *arguments) {
    Method m = cls ? class_getInstanceMethod(cls, NSSelectorFromString(name)) : nil;
    if (!m || method_getNumberOfArguments(m) != arguments.count + 2) return NO;
    NSMethodSignature *s = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    if (!s) return NO;
    auto matches = [](const char *a, const char *b) -> BOOL {
        a = LF27Unqualified(a);
        if (!strcmp(b, "@?")) return *a == '@';
        if (!strcmp(b, "@")) return *a == '@' && a[1] != '?';
        if (!strcmp(b, "B")) return !strcmp(a, "B") || !strcmp(a, "c");
        return strcmp(a, b) == 0;
    };
    if (!matches(s.methodReturnType, result)) return NO;
    for (NSUInteger i = 0; i < arguments.count; ++i)
        if (!matches([s getArgumentTypeAtIndex:i + 2], arguments[i].UTF8String)) return NO;
    return YES;
}

@implementation LF27PackageController {
    BSUICAPackageView *_view;
    NSDictionary<NSString *, CALayer *> *_layers;
    CALayer *_sensorHidingGradient, *_indicatorLayer, *_circleLayer;
    CALayer *_arcCropLeft, *_arcCropRight, *_tickLayer;
    CAReplicatorLayer *_ticksringLayer;
    CALayer *_glyphHolderLayer, *_glyphLayer, *_contentsLayer;
    CALayer *_wideRainbowLayer, *_rainLLayer, *_rainRLayer;
    CALayer *_spreadBeamLayer, *_straightBeamLayer;
    CALayer *_spreadDimmerLayer, *_straightDimmerLayer;
    CALayer *_rainLDimmerLayer, *_rainRDimmerLayer;
    CALayer *_flashlightImageLayer, *_wideRainbowDimmerLayer, *_middleGlowDimmerLayer;
    CALayer *_portal;
    LF27::Settings _settings;
    LF27::RootState _rootStateEnum;
    BOOL _rootStatePrimed, _touchingCached, _showingMaxCached;
    BOOL _hasAppliedGeometry;
    double _lastAppliedIntensity, _lastAppliedWidth;
    double _lastWidthForGeom, _lastIntensityForDimmer;
    BOOL _sensorVisibleCached;
    CGRect _sensorFrameCached;
    NSString *_rootState;
    BOOL _compatibleWithRuntime, _ready, _layerStateSupported, _layerSpeedIsFloat;
    NSError *_failureReason;
}

- (UIView *)packageView { return _view; }
- (BOOL)isCompatibleWithRuntime { return _compatibleWithRuntime; }
- (BOOL)isReady { return _ready; }
- (NSError *)failureReason { return _failureReason; }

- (BOOL)fail:(NSString *)reason {
    _ready = NO;
    _failureReason = LF27Error(reason);
    _view.hidden = YES;
    _view.userInteractionEnabled = NO;
    [_portal removeFromSuperlayer];
    return NO;
}

- (instancetype)initWithResourceBundle:(NSBundle *)bundle {
    if (!(self = [super init])) return nil;
    if (!NSThread.isMainThread) { [self fail:@"Initialize the panel on the main thread"]; return self; }
    @try {
        Class cls = NSClassFromString(@"BSUICAPackageView");
        if (!cls) {
            dlopen("/System/Library/PrivateFrameworks/BaseBoardUI.framework/BaseBoardUI", RTLD_LAZY | RTLD_LOCAL);
            cls = NSClassFromString(@"BSUICAPackageView");
        }
        BOOL layerDouble = cls && LF27ABI(cls, @"setState:onLayer:animated:transitionSpeed:completion:", "B", @[@"@", @"@", @"B", @"d", @"@?"]);
        BOOL layerFloat = !layerDouble && cls && LF27ABI(cls, @"setState:onLayer:animated:transitionSpeed:completion:", "B", @[@"@", @"@", @"B", @"f", @"@?"]);
        _layerStateSupported = layerDouble || layerFloat;
        _layerSpeedIsFloat = layerFloat;
        _compatibleWithRuntime = cls && [cls isSubclassOfClass:UIView.class] &&
            LF27ABI(cls, @"initWithURL:", "@", @[@"@"]) &&
            LF27ABI(cls, @"publishedObjectWithName:", "@", @[@"@"]) &&
            LF27ABI(cls, @"setState:animated:", "B", @[@"@", @"B"]);
        if (!_compatibleWithRuntime) { [self fail:@"BSUICAPackageView selector/type-encoding mismatch"]; return self; }

        NSDictionary<NSString *, NSString *> *manifest =
#include "LF27ResourceManifest.inc"
        ;
        NSURL *root = [bundle URLForResource:@"Flashlight-Dynamic" withExtension:@"ca"];
        if (!root) { [self fail:@"Missing original Flashlight-Dynamic.ca"]; return self; }
        NSURL *base = [root URLByDeletingLastPathComponent];
        NSString *basePath = base.path;
        if (!basePath.length || ![gLF27VerifiedBundlePath isEqualToString:basePath]) {
            for (NSString *path in manifest) {
                NSURL *u = [base URLByAppendingPathComponent:path];
                NSData *data = [NSData dataWithContentsOfURL:u options:NSDataReadingMappedIfSafe error:nil];
                if (!data || data.length > UINT32_MAX) { [self fail:[@"Missing resource: " stringByAppendingString:path]]; return self; }
                unsigned char digest[CC_SHA256_DIGEST_LENGTH];
                CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
                NSMutableString *actual = [NSMutableString string];
                for (unsigned char byte : digest) [actual appendFormat:@"%02x", byte];
                if (![actual isEqualToString:manifest[path]]) {
                    [self fail:[@"Original-firmware SHA256 mismatch: " stringByAppendingString:path]];
                    return self;
                }
            }
            gLF27VerifiedBundlePath = [basePath copy];
        }
        _view = [(BSUICAPackageView *)[cls alloc] initWithURL:root];
        if (!_view) { [self fail:@"BSUICAPackageView initWithURL: returned nil"]; return self; }
        NSArray<NSString *> *names=@[
            @"sensor hiding gradient", @"indicator", @"circle", @"arc_crop_left", @"arc_crop_right",
            @"tick", @"ticksring", @"glyph_holder", @"glyph", @"contents", @"wide rainbow",
            @"rainL", @"rainR", @"spreadBeamImage", @"straightBeamImage", @"circle flares shifter",
            @"spreadBeamDimmer", @"straightBeamDimmer", @"rainLdimmer", @"rainRdimmer",
            @"flashlightImage", @"widerainbowdimmer", @"middleglowDimmer"
        ];
        NSMutableDictionary *layers = [NSMutableDictionary dictionary];
        for (NSString *name in names) {
            id layer = [_view publishedObjectWithName:name];
            if (![layer isKindOfClass:CALayer.class]) {
                [self fail:[@"Missing/non-layer published object: " stringByAppendingString:name]];
                return self;
            }
            layers[name] = layer;
        }
        if (![layers[@"ticksring"] isKindOfClass:CAReplicatorLayer.class]) {
            [self fail:@"ticksring is not CAReplicatorLayer"];
            return self;
        }
        _layers = layers.copy;
        _sensorHidingGradient = layers[@"sensor hiding gradient"];
        _indicatorLayer = layers[@"indicator"];
        _circleLayer = layers[@"circle"];
        _arcCropLeft = layers[@"arc_crop_left"];
        _arcCropRight = layers[@"arc_crop_right"];
        _tickLayer = layers[@"tick"];
        _ticksringLayer = (CAReplicatorLayer *)layers[@"ticksring"];
        _glyphHolderLayer = layers[@"glyph_holder"];
        _glyphLayer = layers[@"glyph"];
        _contentsLayer = layers[@"contents"];
        _wideRainbowLayer = layers[@"wide rainbow"];
        _rainLLayer = layers[@"rainL"];
        _rainRLayer = layers[@"rainR"];
        _spreadBeamLayer = layers[@"spreadBeamImage"];
        _straightBeamLayer = layers[@"straightBeamImage"];
        _spreadDimmerLayer = layers[@"spreadBeamDimmer"];
        _straightDimmerLayer = layers[@"straightBeamDimmer"];
        _rainLDimmerLayer = layers[@"rainLdimmer"];
        _rainRDimmerLayer = layers[@"rainRdimmer"];
        _flashlightImageLayer = layers[@"flashlightImage"];
        _wideRainbowDimmerLayer = layers[@"widerainbowdimmer"];
        _middleGlowDimmerLayer = layers[@"middleglowDimmer"];
        _view.clipsToBounds = YES;
        _view.layer.masksToBounds = YES;
        BOOL caRangeABI = LF27ABI(CAAnimation.class, @"preferredFrameRateRange", @encode(CAFrameRateRange), @[]) &&
                          LF27ABI(CAAnimation.class, @"setPreferredFrameRateRange:", "v", @[@(@encode(CAFrameRateRange))]);
        LF27OptimizePackageLayers(_view.layer,
                                  _indicatorLayer,
                                  _ticksringLayer,
                                  NSClassFromString(@"CABackdropLayer"),
                                  CAReplicatorLayer.class,
                                  sel_registerName("setEnabled:"),
                                  sel_registerName("setGroupName:"),
                                  sel_registerName("stateTransitions"),
                                  sel_registerName("elements"),
                                  sel_registerName("animation"),
                                  sel_registerName("preferredFrameRateRange"),
                                  sel_registerName("setPreferredFrameRateRange:"),
                                  caRangeABI);
        _spreadBeamLayer.opacity = 0.165f;
        _view.userInteractionEnabled = NO;
        _ready = YES;

        // Prime initial states without treating no-op (already-in-state) NO returns as fatal.
        [_view setState:@"State 0" animated:NO];
        _rootState = @"State 0";
        _rootStateEnum = LF27::RootState::Collapsed;
        _rootStatePrimed = YES;
        [self layerState:@"normal" layer:_indicatorLayer animated:NO];
        [self layerState:@"normal" layer:_contentsLayer animated:NO];
        _touchingCached = NO;
        _showingMaxCached = NO;
        _sensorHidingGradient.hidden = YES;
    } @catch (NSException *e) {
        [self fail:[@"Package preparation: " stringByAppendingString:e.reason ?: e.name]];
    }
    return self;
}

- (BOOL)root:(NSString *)state animated:(BOOL)animated {
    if ([_rootState isEqualToString:state]) return YES;
    // BSUICAPackageView may return NO when already in target state; update tracking without killing the UI.
    [_view setState:state animated:animated];
    _rootState = state;
    return YES;
}

- (BOOL)layerState:(NSString *)state layer:(CALayer *)layer animated:(BOOL)animated {
    if (!_layerStateSupported || !layer) return YES;
    SEL sel = @selector(setState:onLayer:animated:transitionSpeed:completion:);
    if (_layerSpeedIsFloat) {
        ((BOOL(*)(id, SEL, id, id, BOOL, float, id))objc_msgSend)(_view, sel, state, layer, animated, 1.0f, nil);
    } else {
        [_view setState:state onLayer:layer animated:animated transitionSpeed:1.0 completion:nil];
    }
    return YES;
}

- (BOOL)applyIntensity:(double)intensity width:(double)width expanded:(BOOL)expanded touching:(BOOL)touching animated:(BOOL)animated {
    if (!_ready || !NSThread.isMainThread) return NO;
    if (!std::isfinite(intensity) || !std::isfinite(width)) return [self fail:@"Non-finite presentation state"];
    LF27::Point p{width, intensity};
    LF27::RootState nextRoot = LF27::state(p, expanded, _settings);

    // Match native iOS 27.3 _transitionToCollapsedState: animate directly to "State 0"
    // without overwriting model layers afterward (which would clobber the collapse transition).
    if (!expanded) {
        _hasAppliedGeometry = NO;
        @try {
            if (_touchingCached) {
                [self layerState:@"normal" layer:_indicatorLayer animated:animated];
                _touchingCached = NO;
            }
            if (!_rootStatePrimed || _rootStateEnum != LF27::RootState::Collapsed) {
                [CATransaction begin];
                BOOL ok = [self root:@"State 0" animated:animated];
                [CATransaction commit];
                if (!ok) return NO;
                _rootStateEnum = LF27::RootState::Collapsed;
                _rootStatePrimed = YES;
            }
            return YES;
        } @catch (NSException *e) {
            return [self fail:[@"Collapse state write: " stringByAppendingString:e.reason ?: e.name]];
        }
    }

    BOOL expandingFromCollapsed = (!_rootStatePrimed || _rootStateEnum == LF27::RootState::Collapsed);
    if (!expandingFromCollapsed && nextRoot == _rootStateEnum && touching == _touchingCached &&
        _hasAppliedGeometry && fabs(intensity - _lastAppliedIntensity) < 5e-4 &&
        fabs(width - _lastAppliedWidth) < 5e-4) {
        return YES;
    }
    NSString *rootState = @"State 1";
    switch (nextRoot) {
        case LF27::RootState::Collapsed: rootState = @"State 0"; break;
        case LF27::RootState::Off: rootState = @"Off"; break;
        case LF27::RootState::Narrow: rootState = @"State 1 - narrowest"; break;
        case LF27::RootState::On: rootState = @"State 1"; break;
    }

    // When already expanded, update discrete CA state transitions (On/Narrow/Off) outside setDisableActions:YES.
    if (!expandingFromCollapsed && nextRoot != _rootStateEnum) {
        @try {
            [CATransaction begin];
            BOOL ok = [self root:rootState animated:animated];
            [CATransaction commit];
            if (!ok) return NO;
            _rootStateEnum = nextRoot;
            _rootStatePrimed = YES;
        } @catch (NSException *e) {
            return [self fail:[@"Root state write: " stringByAppendingString:e.reason ?: e.name]];
        }
    }

    BOOL firstApply = !_hasAppliedGeometry;
    BOOL widthChanged = firstApply || fabs(width - _lastWidthForGeom) >= 5e-4;
    BOOL intensityChanged = firstApply || fabs(intensity - _lastIntensityForDimmer) >= 5e-4;
    LF27::Indicator d = LF27::indicator(p);
    if (widthChanged || intensityChanged) {
        LF27::Beam b = LF27::beam(p);
        auto rotation = [](double degrees) { return CGAffineTransformMakeRotation(degrees * M_PI / 180); };
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        @try {
            // Exact final model-layer writes reconstructed from iOS 27.3 (24C5058a), zero dictionary lookups;
            // skip pure-width layers during vertical brightness drags and pure-intensity dimmers during width drags.
            if (widthChanged) {
                _wideRainbowLayer.affineTransform = CGAffineTransformMakeScale(b.rainbowX, b.rainbowY);
                _wideRainbowLayer.opacity = b.rainbowOpacity;
                _wideRainbowLayer.position = CGPointMake(237.6717, LF27::mix(width, 390, 312));
                _spreadBeamLayer.transform = CATransform3DMakeScale(b.spreadX, b.spreadY, b.spreadZ);
                _straightBeamLayer.opacity = (float)fmin(1.0, b.straightOpacity * 1.85);
                _straightBeamLayer.affineTransform = CGAffineTransformMakeScale(b.straightX, b.straightY);
                double boostedRainOpacity = fmin(1.0, b.rainOpacity * 3.0);
                _rainLLayer.opacity = (float)boostedRainOpacity;
                _rainRLayer.opacity = (float)boostedRainOpacity;
                _rainLLayer.affineTransform = CGAffineTransformConcat(rotation(b.rainLeftDegrees), CGAffineTransformMakeScale(3.56, 3.56));
                _rainRLayer.affineTransform = CGAffineTransformConcat(rotation(b.rainRightDegrees), CGAffineTransformMakeScale(3.56, 3.56));
                _arcCropLeft.affineTransform = rotation(d.leftDegrees);
                _arcCropRight.affineTransform = rotation(d.rightDegrees);
                _tickLayer.position = CGPointMake(19, d.tickY);
                _ticksringLayer.instanceTransform = CATransform3DMakeRotation(d.instanceDegrees * M_PI / 180, 0, 0, 1);
                _ticksringLayer.transform = CATransform3DMakeRotation(d.ringDegrees * M_PI / 180, 0, 0, 1);
                _lastWidthForGeom = width;
            }
            if (intensityChanged) {
                _spreadDimmerLayer.opacity = b.beamDimmer;
                _straightDimmerLayer.opacity = b.beamDimmer;
                _rainLDimmerLayer.opacity = b.rainDimmer;
                _rainRDimmerLayer.opacity = b.rainDimmer;
                _flashlightImageLayer.opacity = (float)fmin(1.0, b.flashlightOpacity * 1.65);
                _wideRainbowDimmerLayer.opacity = b.rainbowDimmer;
                _middleGlowDimmerLayer.opacity = b.middleDimmer;
                _lastIntensityForDimmer = intensity;
            }
            _glyphHolderLayer.affineTransform = rotation(d.holderDegrees);
            _circleLayer.bounds = CGRectMake(0, 0, d.circleSize, d.circleSize);
            _circleLayer.cornerRadius = d.circleSize * .5;
            _glyphLayer.position = CGPointMake(d.glyphX, d.glyphY);
            _hasAppliedGeometry = YES;
            _lastAppliedIntensity = intensity;
            _lastAppliedWidth = width;
        } @catch (NSException *e) {
            return [self fail:[@"Layer/state write: " stringByAppendingString:e.reason ?: e.name]];
        } @finally {
            [CATransaction commit];
        }
    }

    // Match native iOS 27.3 _transitionToExpandedStateWithIntensity:width: prime beam layers first,
    // then transition root CA state from "State 0" -> active state with animation enabled.
    @try {
        if (expandingFromCollapsed) {
            [CATransaction begin];
            BOOL ok = [self root:rootState animated:animated];
            [CATransaction commit];
            if (!ok) return NO;
            _rootStateEnum = nextRoot;
            _rootStatePrimed = YES;
        }
        if (touching != _touchingCached) {
            NSString *touch = touching ? @"touching" : @"normal";
            [self layerState:touch layer:_indicatorLayer animated:YES];
            _touchingCached = touching;
        }
        if ((BOOL)d.showingMax != _showingMaxCached) {
            NSString *glyph = d.showingMax ? @"showing_max" : @"normal";
            [self layerState:glyph layer:_contentsLayer animated:YES];
            _showingMaxCached = d.showingMax;
        }
        return YES;
    } @catch (NSException *e) {
        return [self fail:[@"Layer substate write: " stringByAppendingString:e.reason ?: e.name]];
    }
}

- (BOOL)layoutSensorShadowInLayer:(CALayer *)container apertureFrame:(CGRect)frame visible:(BOOL)visible {
    if (!_ready || !NSThread.isMainThread) return NO;
    CALayer *source = _sensorHidingGradient;
    if (!visible) {
        if (_sensorVisibleCached || !source.hidden || (_portal && !_portal.hidden)) {
            source.hidden = YES;
            _portal.hidden = YES;
            _sensorVisibleCached = NO;
            _sensorFrameCached = CGRectZero;
        }
        return YES;
    }
    if (![container isKindOfClass:CALayer.class] || CGRectIsNull(frame) || CGRectIsInfinite(frame) || CGRectIsEmpty(frame) ||
        !std::isfinite(frame.origin.x) || !std::isfinite(frame.origin.y) ||
        !std::isfinite(frame.size.width) || !std::isfinite(frame.size.height)) {
        source.hidden = YES; _portal.hidden = YES;
        _sensorVisibleCached = NO; _sensorFrameCached = CGRectZero;
        return YES;
    }
    if (_sensorVisibleCached && _portal && _portal.superlayer == container &&
        fabs(frame.origin.x - _sensorFrameCached.origin.x) < 0.5 &&
        fabs(frame.origin.y - _sensorFrameCached.origin.y) < 0.5 &&
        fabs(frame.size.width - _sensorFrameCached.size.width) < 0.5 &&
        fabs(frame.size.height - _sensorFrameCached.size.height) < 0.5) {
        return YES;
    }
    @try {
        if (!_portal) {
            Class cls = NSClassFromString(@"CAPortalLayer");
            if (!cls || ![cls isSubclassOfClass:CALayer.class] ||
                !LF27ABI(cls, @"setSourceLayer:", "v", @[@"@"]) ||
                !LF27ABI(cls, @"setHidesSourceLayer:", "v", @[@"B"])) {
                source.hidden = YES;
                return YES;
            }
            _portal = [cls layer];
            [_portal setSourceLayer:source];
            [_portal setHidesSourceLayer:YES];
            _portal.geometryFlipped = YES;
            _portal.bounds = (CGRect){CGPointZero, source.bounds.size};
            _portal.affineTransform = CGAffineTransformMakeScale(1.0 / 3, 1.0 / 3);
        }
        source.hidden = NO;
        _portal.hidden = NO;
        if (_portal.superlayer != container) [container addSublayer:_portal];
        _portal.position = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame) + CGRectGetHeight(_portal.frame) * .5);
        _sensorVisibleCached = YES;
        _sensorFrameCached = frame;
        return YES;
    } @catch (NSException *) {
        source.hidden = YES;
        [_portal removeFromSuperlayer];
        _portal = nil;
        _sensorVisibleCached = NO;
        _sensorFrameCached = CGRectZero;
        return YES;
    }
}

@end
