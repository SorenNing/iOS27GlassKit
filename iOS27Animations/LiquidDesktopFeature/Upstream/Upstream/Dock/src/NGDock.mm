#import "Bridge.h"
#import "NGDockIPC.h"
#import "NGDockAppearance.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <unistd.h>
#include <math.h>

static char kNGDockBindingKey;
#ifndef NG_TESTING
static int gNGReadyNotifyToken = -1;
static BOOL gNGHasCachedReadyState = NO;
static uint64_t gNGCachedReadyState = NG_DOCK_READY_OFF;
#endif
static int gNGStateTokens[2] = {-1, -1};
static uint64_t gNGPublishedStates[2] = {0ULL, 0ULL};
static BOOL gNGRefreshVariant = NO;

#ifdef NG_TESTING
static BOOL gNGHasTestReadyOverride = NO;
static uint64_t gNGTestReadyState = NG_DOCK_READY_IDENTITY_HOOKED;

void NGSetTestBackboardReadyState(uint64_t state) {
    gNGHasTestReadyOverride = YES;
    gNGTestReadyState = state;
    NGDockHandleBackboardStateChange();
}
#endif

@class NGDockBinding;

static NSHashTable<UIView *> *NGSeenDocks(void);
static void NGPublishDockGeometry(BOOL isFloating, uint64_t packed);
static UIView *NGDockBackground(UIView *dock);
static Class NGBackdropLayerClass(void);
static Class NGFilterClass(void);
static NSString *NGFilterNameForDock(BOOL isFloating, BOOL isDark, BOOL refreshVariant);
static float NGDockTargetShadowOpacity(BOOL isDark, CGFloat alpha);
static void NGDockRestoreShadow(NGDockBinding *binding);
static void NGDockSyncShadowOpacity(NGDockBinding *binding, BOOL isDark);
static void NGDockUpdateShadow(NGDockBinding *binding, UIView *dock, UIView *background, CGFloat radius, BOOL isDark);
static void NGDockRestore(NGDockBinding *binding);
static void NGDockApplyVisibility(NGDockBinding *binding, BOOL active);

static NSHashTable<UIView *> *NGSeenDocks(void) {
    static NSHashTable *seen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ seen = [NSHashTable weakObjectsHashTable]; });
    return seen;
}

uint64_t NGBackboardReadyState(void) {
#ifdef NG_TESTING
    if (gNGHasTestReadyOverride) return gNGTestReadyState;
    return NG_DOCK_READY_IDENTITY_HOOKED;
#else
    if (gNGReadyNotifyToken < 0) {
        int token = -1;
        if (notify_register_check(NG_DOCK_BACKBOARD_READY_STATE, &token) == NOTIFY_STATUS_OK) {
            gNGReadyNotifyToken = token;
        }
    }
    if (gNGReadyNotifyToken < 0) return NG_DOCK_READY_OFF;
    int changed = 0;
    if (gNGHasCachedReadyState && gNGCachedReadyState != NG_DOCK_READY_OFF) {
        if (notify_check(gNGReadyNotifyToken, &changed) == NOTIFY_STATUS_OK && changed == 0) {
            return gNGCachedReadyState;
        }
    }
    uint64_t state = NG_DOCK_READY_OFF;
    if (notify_get_state(gNGReadyNotifyToken, &state) != NOTIFY_STATUS_OK) {
        gNGHasCachedReadyState = NO;
        gNGCachedReadyState = NG_DOCK_READY_OFF;
        return NG_DOCK_READY_OFF;
    }
    gNGCachedReadyState = state;
    gNGHasCachedReadyState = YES;
    return state;
#endif
}

static void NGPublishDockGeometry(BOOL isFloating, uint64_t packed) {
    int slot = isFloating ? 1 : 0;
    if (gNGPublishedStates[slot] == packed && gNGStateTokens[slot] >= 0) return;
    static const char *const kSlotNames[2] = { NG_DOCK_STATE_SLOT_DOCK, NG_DOCK_STATE_SLOT_FLOATING };
    if (gNGStateTokens[slot] < 0) {
        int token = -1;
        if (notify_register_check(kSlotNames[slot], &token) == NOTIFY_STATUS_OK) {
            gNGStateTokens[slot] = token;
        }
    }
    if (gNGStateTokens[slot] >= 0) {
        notify_set_state(gNGStateTokens[slot], packed);
        notify_post(kSlotNames[slot]);
        gNGPublishedStates[slot] = packed;
    }
}

typedef struct NGDockBackgroundCacheEntry {
    Class cls;
    SEL getter;
    Ivar ivar;
} NGDockBackgroundCacheEntry;

static NGDockBackgroundCacheEntry gNGBackgroundCache[8];
static NSUInteger gNGBackgroundCacheCount = 0;

static Class NGBackdropLayerClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"CABackdropLayer"); });
    return cls;
}

static Class NGFilterClass(void) {
    static Class cls;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"CAFilter"); });
    return cls;
}

static UIView *NGDockBackground(UIView *dock) {
    Class dockCls = dock.class;
    if (!dockCls) return nil;
    const NGDockBackgroundCacheEntry *entry = NULL;
    for (NSUInteger i = 0; i < gNGBackgroundCacheCount; ++i) {
        if (gNGBackgroundCache[i].cls == dockCls) {
            entry = &gNGBackgroundCache[i];
            break;
        }
    }
    NGDockBackgroundCacheEntry localEntry = {dockCls, NULL, NULL};
    if (!entry) {
        SEL getter = NSSelectorFromString(@"backgroundView");
        if ([dock respondsToSelector:getter]) {
            NSMethodSignature *signature = [dock methodSignatureForSelector:getter];
            if (signature.numberOfArguments == 2 && signature.methodReturnType[0] == '@') {
                localEntry.getter = getter;
            }
        }
        static const char *const kIvarNames[] = {
            "_backgroundView",
            "_backgroundMaterialView",
            "_platterView",
        };
        for (NSUInteger i = 0; i < 3; ++i) {
            Ivar ivar = class_getInstanceVariable(dockCls, kIvarNames[i]);
            if (ivar && ivar_getTypeEncoding(ivar)[0] == '@') {
                localEntry.ivar = ivar;
                break;
            }
        }
        if (gNGBackgroundCacheCount < 8) {
            gNGBackgroundCache[gNGBackgroundCacheCount] = localEntry;
            entry = &gNGBackgroundCache[gNGBackgroundCacheCount++];
        } else {
            entry = &localEntry;
        }
    }
    if (entry->getter) {
        id object = ((id(*)(id, SEL))objc_msgSend)(dock, entry->getter);
        if ([object isKindOfClass:UIView.class] && object != dock) return object;
    }
    if (entry->ivar) {
        id object = object_getIvar(dock, entry->ivar);
        if ([object isKindOfClass:UIView.class] && object != dock) return object;
    }
    return nil;
}

@interface NGDockBackdropView : UIView
@property(nonatomic, copy, readonly) NSString *appliedFilterType;
@property(nonatomic, readonly) BOOL filterAttached;
- (BOOL)applyFilterType:(NSString *)filterType useProbeRadius:(BOOL)useProbeRadius force:(BOOL)force;
- (void)ensureFilterIntact;
@end

@implementation NGDockBackdropView {
    NSString *_groupName;
    NSString *_appliedFilterType;
    id _appliedFilter;
    BOOL _backdropConfigured;
    BOOL _filterAttached;
    BOOL _appliedProbeRadius;
}

+ (Class)layerClass {
    return NGBackdropLayerClass() ?: CALayer.class;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        static uint32_t counter = 0;
        static uint32_t salt = 0;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ salt = arc4random(); });
        uint32_t identifier = __atomic_add_fetch(&counter, 1u, __ATOMIC_ACQ_REL);
        _groupName = [NSString stringWithFormat:@"com.ning.glassswitchdock.p%d.%08x.g%u",
                      (int)getpid(), salt, identifier];
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.accessibilityIdentifier = @"NGDockGlass";
    }
    return self;
}

- (NSString *)appliedFilterType { return _appliedFilterType; }
- (BOOL)filterAttached { return _filterAttached; }

- (void)configureBackdropLayerIfNeeded {
    CALayer *layer = self.layer;
    Class backdropClass = NGBackdropLayerClass();
    if (!backdropClass || ![layer isKindOfClass:backdropClass]) return;
    if (!_backdropConfigured) {
        @try {
            [layer setValue:@NO forKey:@"layerUsesCoreImageFilters"];
            [layer setValue:@NO forKey:@"windowServerAware"];
            [layer setValue:_groupName forKey:@"groupName"];
            [layer setValue:@"com.ning.glassswitchdock.glass" forKey:@"groupNamespace"];
            [layer setValue:@YES forKey:@"ignoresScreenClip"];
            [layer setValue:@(1.0) forKey:@"scale"];
            _backdropConfigured = YES;
        } @catch (__unused NSException *exception) {
            _backdropConfigured = NO;
        }
        if (_backdropConfigured) {
            static NSString *const kFalseKeys[] = {
                @"usesGlobalGroupNamespace",
                @"zoomEnabled",
                @"allowsInPlaceFiltering",
                @"reducesCaptureBitDepth",
            };
            for (NSUInteger i = 0; i < 4; ++i) {
                @try {
                    [layer setValue:@NO forKey:kFalseKeys[i]];
                } @catch (__unused NSException *exception) {
                }
            }
            @try {
                [layer setValue:@(0.0) forKey:@"marginWidth"];
            } @catch (__unused NSException *exception) {
            }
            @try {
                [layer setValue:@(0.0) forKey:@"zoom"];
            } @catch (__unused NSException *exception) {
            }
        }
    }
    static SEL kIsEnabledSel = NULL;
    static SEL kSetEnabledSel = NULL;
    static BOOL kHasDirectEnabled = NO;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SEL getter = NSSelectorFromString(@"isEnabled");
        SEL setter = NSSelectorFromString(@"setEnabled:");
        Method gm = class_getInstanceMethod(backdropClass, getter);
        Method sm = class_getInstanceMethod(backdropClass, setter);
        if (gm && sm && method_getNumberOfArguments(gm) == 2 && method_getNumberOfArguments(sm) == 3) {
            char ret[16] = {0};
            char arg[16] = {0};
            method_getReturnType(gm, ret, sizeof(ret));
            method_getArgumentType(sm, 2, arg, sizeof(arg));
            if ((ret[0] == 'B' || ret[0] == 'c') && (arg[0] == 'B' || arg[0] == 'c')) {
                kIsEnabledSel = getter;
                kSetEnabledSel = setter;
                kHasDirectEnabled = YES;
            }
        }
    });
    if (kHasDirectEnabled) {
        if (!((BOOL(*)(id, SEL))objc_msgSend)(layer, kIsEnabledSel)) {
            ((void(*)(id, SEL, BOOL))objc_msgSend)(layer, kSetEnabledSel, YES);
        }
        return;
    }
    @try {
        id enabledVal = [layer valueForKey:@"enabled"];
        if ([enabledVal isKindOfClass:NSNumber.class] && ![enabledVal boolValue]) {
            [layer setValue:@YES forKey:@"enabled"];
        }
    } @catch (__unused NSException *exception) {
    }
}

- (BOOL)hasIntactFilterForType:(NSString *)filterType {
    if (!filterType.length) return NO;
    NSArray *filters = self.layer.filters;
    if (filters.count != 1) return NO;
    id filter = filters.firstObject;
    if (_appliedFilter && filter == _appliedFilter && [_appliedFilterType isEqualToString:filterType]) {
        return YES;
    }
    @try {
        id currentType = [filter valueForKey:@"type"];
        if ([currentType isKindOfClass:NSString.class] && ![currentType isEqualToString:filterType]) {
            return NO;
        }
    } @catch (__unused NSException *exception) {
    }
    return YES;
}

- (BOOL)applyFilterType:(NSString *)filterType useProbeRadius:(BOOL)useProbeRadius force:(BOOL)force {
    if (!filterType.length) return NO;
    [self configureBackdropLayerIfNeeded];
    Class backdropClass = NGBackdropLayerClass();
    if (!backdropClass || ![self.layer isKindOfClass:backdropClass]) return NO;
    if (!force && _filterAttached && [_appliedFilterType isEqualToString:filterType] &&
        _appliedProbeRadius == useProbeRadius && [self hasIntactFilterForType:filterType]) {
        return YES;
    }
    Class filterClass = NGFilterClass();
    if (!filterClass) return NO;
    static SEL kFilterWithTypeSel = NULL;
    static dispatch_once_t selOnce;
    dispatch_once(&selOnce, ^{ kFilterWithTypeSel = NSSelectorFromString(@"filterWithType:"); });
    id filter = nil;
    @try {
        if ([filterClass respondsToSelector:kFilterWithTypeSel]) {
            filter = ((id(*)(id, SEL, id))objc_msgSend)(filterClass, kFilterWithTypeSel, filterType);
        }
        if (filter && useProbeRadius) {
            [filter setValue:@(0.01) forKey:@"inputRadius"];
        }
    } @catch (__unused NSException *exception) {
        filter = nil;
    }
    if (!filter) {
#ifdef NG_TESTING
        _appliedFilterType = [filterType copy];
        _appliedFilter = nil;
        _appliedProbeRadius = useProbeRadius;
        _filterAttached = YES;
        return YES;
#else
        _appliedFilter = nil;
        _filterAttached = NO;
        return NO;
#endif
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.layer.filters = @[filter];
    [CATransaction commit];
    _appliedFilterType = [filterType copy];
    _appliedFilter = filter;
    _appliedProbeRadius = useProbeRadius;
    _filterAttached = YES;
    return YES;
}

- (void)ensureFilterIntact {
    if (!self.window || !_appliedFilterType.length) return;
    [self configureBackdropLayerIfNeeded];
    if (![self hasIntactFilterForType:_appliedFilterType]) {
        [self applyFilterType:_appliedFilterType useProbeRadius:_appliedProbeRadius force:YES];
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self ensureFilterIntact];
    }
}

- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (self.superview && self.window) {
        [self ensureFilterIntact];
    }
}
@end

@interface NGDockBinding : NSObject
@property(nonatomic, weak) UIView *dock;
@property(nonatomic, weak) UIView *background;
@property(nonatomic, strong) NGDockBackdropView *backdropView;
@property(nonatomic) CGFloat backgroundAlpha;
@property(nonatomic) BOOL origBackgroundHidden;
@property(nonatomic) CGFloat radius;
@property(nonatomic) BOOL isFloating;
@property(nonatomic) BOOL continuousCapsule;
@property(nonatomic) uint64_t lastPackedState;
@property(nonatomic) BOOL filterIsDark;
@property(nonatomic) UIUserInterfaceStyle observedStyle;
@property(nonatomic) NGDockAppearanceState appearance;
@property(nonatomic) CGFloat pendingBackgroundAlpha;
@property(nonatomic) BOOL active;
@property(nonatomic, weak) CALayer *shadowHost;
@property(nonatomic, strong) CALayer *shadowBaseline;
@property(nonatomic) CGRect shadowRect;
@property(nonatomic) CGFloat shadowCorner;
@property(nonatomic) BOOL shadowApplied;
@property(nonatomic) CGRect cachedBgBounds;
@property(nonatomic) CGPoint cachedBgCenter;
@property(nonatomic) CGFloat cachedBgLayerRadius;
@property(nonatomic) CGFloat cachedDockLayerRadius;
@property(nonatomic, weak) CALayer *cachedChildRadiusLayer;
@property(nonatomic) CGFloat cachedChildLayerRadius;
@property(nonatomic, weak) UIView *cachedBgSuperview;
@property(nonatomic, weak) UIScreen *cachedScreen;
@property(nonatomic) uint64_t cachedReadyState;
@property(nonatomic) BOOL cachedRefreshVariant;
@end
@implementation NGDockBinding
@end

static float NGDockTargetShadowOpacity(BOOL isDark, CGFloat alpha) {
    CGFloat clamped = fmin(fmax(alpha, 0.0), 1.0);
    return (float)((isDark ? 0.14 : 0.10) * 1.8 * 0.8 * clamped);
}

static void NGDockRestoreShadow(NGDockBinding *binding) {
    if (!binding) return;
    CALayer *host = binding.shadowHost;
    CALayer *saved = binding.shadowBaseline;
    if (host && saved) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        host.shadowColor = saved.shadowColor;
        host.shadowOpacity = saved.shadowOpacity;
        host.shadowRadius = saved.shadowRadius;
        host.shadowOffset = saved.shadowOffset;
        host.shadowPath = saved.shadowPath;
        [CATransaction commit];
    }
    binding.shadowHost = nil;
    binding.shadowBaseline = nil;
    binding.shadowRect = CGRectNull;
    binding.shadowCorner = 0.0;
    binding.shadowApplied = NO;
}

static void NGDockSyncShadowOpacity(NGDockBinding *binding, BOOL isDark) {
    if (!binding || !binding.shadowHost || !binding.shadowApplied) return;
    float targetOpacity = binding.active ? NGDockTargetShadowOpacity(isDark, binding.backgroundAlpha) : 0.0f;
    if (fabsf(binding.shadowHost.shadowOpacity - targetOpacity) <= 1e-4f) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    binding.shadowHost.shadowOpacity = targetOpacity;
    [CATransaction commit];
}

static void NGDockUpdateShadow(NGDockBinding *binding, UIView *dock, UIView *background, CGFloat radius, BOOL isDark) {
    if (!binding || !dock || !background) return;
    if (!binding.active) {
        NGDockRestoreShadow(binding);
        return;
    }
    UIView *hostView = (background.superview && !background.superview.clipsToBounds) ? background.superview : dock;
    CALayer *host = hostView.layer;
    if (!host) return;
    CGRect rect = (hostView == background.superview && CGAffineTransformIsIdentity(background.transform))
        ? background.frame
        : [background convertRect:background.bounds toView:hostView];
    if (CGRectIsEmpty(rect) || !isfinite(rect.origin.x) || !isfinite(rect.origin.y)) return;
    if (binding.shadowHost != host) {
        NGDockRestoreShadow(binding);
        CALayer *saved = [CALayer layer];
        saved.shadowColor = host.shadowColor;
        saved.shadowOpacity = host.shadowOpacity;
        saved.shadowRadius = host.shadowRadius;
        saved.shadowOffset = host.shadowOffset;
        saved.shadowPath = host.shadowPath;
        binding.shadowHost = host;
        binding.shadowBaseline = saved;
        binding.shadowRect = CGRectNull;
        binding.shadowApplied = NO;
    }
    float targetOpacity = NGDockTargetShadowOpacity(isDark, binding.backgroundAlpha);
    BOOL needsPath = !CGRectEqualToRect(binding.shadowRect, rect) ||
                     fabs(binding.shadowCorner - radius) > 1e-3 ||
                     !host.shadowPath;
    if (!needsPath && binding.shadowApplied &&
        fabsf(host.shadowOpacity - targetOpacity) <= 1e-4f) {
        return;
    }
    static CGColorRef blackColor = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        const CGFloat components[] = {0.0, 0.0, 0.0, 1.0};
        blackColor = CGColorCreate(space, components);
        CGColorSpaceRelease(space);
    });
    BOOL needsProps = !binding.shadowApplied ||
                      fabsf(host.shadowOpacity - targetOpacity) > 1e-4f ||
                      fabs(host.shadowRadius - 8.0) > 1e-3 ||
                      fabs(host.shadowOffset.width) > 1e-3 ||
                      fabs(host.shadowOffset.height - 6.0) > 1e-3 ||
                      !host.shadowColor || !CGColorEqualToColor(host.shadowColor, blackColor);
    if (!needsPath && !needsProps) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!host.shadowColor || !CGColorEqualToColor(host.shadowColor, blackColor)) host.shadowColor = blackColor;
    if (fabsf(host.shadowOpacity - targetOpacity) > 1e-4f) host.shadowOpacity = targetOpacity;
    if (fabs(host.shadowRadius - 8.0) > 1e-3) host.shadowRadius = 8.0;
    if (fabs(host.shadowOffset.width) > 1e-3 || fabs(host.shadowOffset.height - 6.0) > 1e-3) {
        host.shadowOffset = CGSizeMake(0.0, 6.0);
    }
    if (needsPath) {
        CGPathRef path = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
        host.shadowPath = path;
        CGPathRelease(path);
        binding.shadowRect = rect;
        binding.shadowCorner = radius;
    }
    binding.shadowApplied = YES;
    [CATransaction commit];
}

static NSString *NGFilterNameForDock(BOOL isFloating, BOOL isDark, BOOL refreshVariant) {
    if (isFloating) {
        if (isDark) return refreshVariant ? @NG_DOCK_FILTER_FLOATING_DARK ".v1" : @NG_DOCK_FILTER_FLOATING_DARK;
        return refreshVariant ? @NG_DOCK_FILTER_FLOATING_LIGHT ".v1" : @NG_DOCK_FILTER_FLOATING_LIGHT;
    }
    if (isDark) return refreshVariant ? @NG_DOCK_FILTER_DOCK_DARK ".v1" : @NG_DOCK_FILTER_DOCK_DARK;
    return refreshVariant ? @NG_DOCK_FILTER_DOCK_LIGHT ".v1" : @NG_DOCK_FILTER_DOCK_LIGHT;
}

static void NGDockRestore(NGDockBinding *binding) {
    if (!binding) return;
    binding.active = NO;
    NGDockRestoreShadow(binding);
    UIView *dock = binding.dock;
    CGFloat restoreAlpha = binding.backgroundAlpha;
    BOOL restoreHidden = (restoreAlpha > 0.01) ? NO : binding.origBackgroundHidden;
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        binding.backdropView.hidden = YES;
        binding.backdropView.alpha = 0.0;
        [binding.backdropView removeFromSuperview];
        if (binding.background) {
            binding.background.hidden = restoreHidden;
            binding.background.alpha = restoreAlpha;
        }
        if (dock) {
            static SEL setBgAlpha = NULL;
            static dispatch_once_t selOnce;
            dispatch_once(&selOnce, ^{ setBgAlpha = NSSelectorFromString(@"setBackgroundAlpha:"); });
            if ([dock respondsToSelector:setBgAlpha]) {
                NSMethodSignature *sig = [dock methodSignatureForSelector:setBgAlpha];
                if (sig.numberOfArguments == 3 &&
                    ([sig getArgumentTypeAtIndex:2][0] == 'd' || [sig getArgumentTypeAtIndex:2][0] == 'f')) {
                    ((void(*)(id, SEL, CGFloat))objc_msgSend)(dock, setBgAlpha, restoreAlpha);
                }
            }
        }
        [CATransaction commit];
    }];
}

void NGRemoveDock(UIView *dock) {
    if (!dock) return;
    NGDockBinding *binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    objc_setAssociatedObject(dock, &kNGDockBindingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NGDockRestore(binding);
}

static void NGDockApplyVisibility(NGDockBinding *binding, BOOL active) {
    binding.active = active;
    UIView *host = binding.background.superview;
    BOOL needsReparent = (host != nil && binding.backdropView.superview != host);
    BOOL needsReorder = NO;
    if (host && !needsReparent) {
        NSArray<UIView *> *siblings = host.subviews;
        NSUInteger nativeIdx = [siblings indexOfObjectIdenticalTo:binding.background];
        NSUInteger glassIdx = [siblings indexOfObjectIdenticalTo:binding.backdropView];
        needsReorder = (nativeIdx != NSNotFound && glassIdx != NSNotFound && glassIdx > nativeIdx);
    }
    CGFloat nativeAlpha = active ? 0.0 : binding.backgroundAlpha;
    BOOL nativeHidden = active ? YES : ((binding.backgroundAlpha > 0.01) ? NO : binding.origBackgroundHidden);
    CGFloat glassAlpha = active ? binding.backgroundAlpha : 0.0;
    BOOL glassHidden = active ? NO : YES;

    BOOL needsChange = needsReparent || needsReorder ||
                       (binding.background.hidden != nativeHidden) ||
                       (fabs(binding.background.alpha - nativeAlpha) > 1e-4) ||
                       (binding.backdropView.hidden != glassHidden) ||
                       (fabs(binding.backdropView.alpha - glassAlpha) > 1e-4);
    if (!needsChange) return;

    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (needsReparent) {
            [binding.backdropView removeFromSuperview];
            [host insertSubview:binding.backdropView belowSubview:binding.background];
        } else if (needsReorder) {
            [host insertSubview:binding.backdropView belowSubview:binding.background];
        }
        if (binding.background.hidden != nativeHidden) binding.background.hidden = nativeHidden;
        if (fabs(binding.background.alpha - nativeAlpha) > 1e-4) binding.background.alpha = nativeAlpha;
        if (binding.backdropView.hidden != glassHidden) binding.backdropView.hidden = glassHidden;
        if (fabs(binding.backdropView.alpha - glassAlpha) > 1e-4) binding.backdropView.alpha = glassAlpha;
        [CATransaction commit];
    }];
}

static BOOL NGDockIsPresented(UIView *dock) {
    if (!dock.window) return NO;
    UIView *view = dock;
    for (NSUInteger i = 0; view && i < 32; ++i, view = view.superview) {
        if (view.hidden || view.alpha <= 0.01) return NO;
    }
    return YES;
}

void NGDockWillChangeAppearance(UIView *dock, UITraitCollection *previous) {
    if (!NSThread.isMainThread || ![dock isKindOfClass:UIView.class]) return;
    NGDockBinding *binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    if (!binding) return;
    UIUserInterfaceStyle style = dock.traitCollection.userInterfaceStyle;
    UIUserInterfaceStyle oldStyle = previous ? previous.userInterfaceStyle : binding.observedStyle;
    if (oldStyle == UIUserInterfaceStyleUnspecified || style == oldStyle ||
        binding.observedStyle == style) return;
    binding.observedStyle = style;
    if (binding.active && NGDockIsPresented(dock)) {
        // Multiple trait callbacks can arrive during one transition. Preserve its
        // original deadline and the most recent requested alpha instead of
        // replacing the pending one-shot with a stale baseline alpha.
        if (binding.appearance.alpha > 0.01 && CACurrentMediaTime() < binding.appearance.until) return;
        // Ignore only background-only crossfade requests during this appearance event.
        // Hiding/fading the Dock or an ancestor, disabling or backend-off still wins.
        binding.appearance = NGDockAppearanceBegin(CACurrentMediaTime(), binding.backgroundAlpha);
        binding.pendingBackgroundAlpha = binding.backgroundAlpha;
        double deadline = binding.appearance.until;
        if (deadline > 0.0) {
            __weak UIView *weakDock = dock;
            __weak NGDockBinding *weakBinding = binding;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                UIView *currentDock = weakDock;
                NGDockBinding *current = weakBinding;
                if (!currentDock || !current || !current.active ||
                    objc_getAssociatedObject(currentDock, &kNGDockBindingKey) != current ||
                    current.appearance.until != deadline) return;
                CGFloat pending = current.pendingBackgroundAlpha;
                current.appearance = (NGDockAppearanceState){0.0, 0.0};
                NGDockHandleBackgroundAlpha(currentDock, pending);
            });
        }
    }
}

BOOL NGDockReadBackgroundAlpha(UIView *dock, CGFloat *outAlpha) {
    if (!NSThread.isMainThread || ![dock isKindOfClass:UIView.class]) return NO;
    NGDockBinding *binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    if (!binding || !binding.active) return NO;
    if (outAlpha) *outAlpha = binding.backgroundAlpha;
    return YES;
}

BOOL NGDockHandleBackgroundAlpha(UIView *dock, CGFloat alpha) {
    if (!NSThread.isMainThread || ![dock isKindOfClass:UIView.class]) return NO;
    CGFloat clamped = fmin(fmax(alpha, 0.0), 1.0);
    NGDockBinding *binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    if (!binding) {
        NGRefreshDock(dock);
        binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    }
    if (!binding || !binding.active) return NO;
    if (binding.observedStyle != dock.traitCollection.userInterfaceStyle) {
        NGDockWillChangeAppearance(dock, nil);
    }
    binding.pendingBackgroundAlpha = clamped;
    BOOL presented = (binding.appearance.until > 0.0) ? NGDockIsPresented(dock) : NO;
    if (presented && NGDockAppearanceHolds(binding.appearance, CACurrentMediaTime(), presented, clamped)) {
        // The plugin already owns the material: do not mirror Apple's outgoing material fade.
        clamped = binding.appearance.alpha;
    } else if (!presented) {
        binding.appearance = (NGDockAppearanceState){0.0, 0.0};
    }
    binding.backgroundAlpha = clamped;
    if (binding.background && (!binding.background.hidden || binding.background.alpha != 0.0)) {
        [UIView performWithoutAnimation:^{
            binding.background.hidden = YES;
            binding.background.alpha = 0.0;
        }];
    }
    if (binding.backdropView) {
        if (binding.backdropView.hidden) {
            [UIView performWithoutAnimation:^{
                binding.backdropView.hidden = NO;
            }];
        }
        if (fabs(binding.backdropView.alpha - clamped) > 1e-4) {
            binding.backdropView.alpha = clamped;
        }
    }
    NGDockSyncShadowOpacity(binding, NGDockUnpackGeometryState(binding.lastPackedState).isDark);
    return YES;
}

void NGRefreshDock(UIView *dock) {
    if (!NSThread.isMainThread || ![dock isKindOfClass:UIView.class]) return;
    NGDockBinding *binding = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    if (!binding) [NGSeenDocks() addObject:dock];
    if (!NGDockEnabled()) {
        if (binding) NGRemoveDock(dock);
        return;
    }
    uint64_t readyState = NGBackboardReadyState();
    if (readyState == NG_DOCK_READY_OFF) {
        if (binding) NGRemoveDock(dock);
        return;
    }
    if (!dock.window) {
        // Keep binding intact across transient window detachments (transitions/lock/rotation).
        return;
    }
    UIView *background = NGDockBackground(dock);
    if (!background.superview || ![background isDescendantOfView:dock]) {
        // An appearance transition can temporarily unparent its outgoing material.
        // Keep the already-rendered glass until the replacement has valid geometry.
        return;
    }
    if (CGRectIsEmpty(background.bounds)) {
        // Transient zero-bounds layout pass: wait for valid geometry instead of tearing down.
        return;
    }

    NGDockWillChangeAppearance(dock, nil);
    if (binding && binding.background != background) {
        UIView *oldBackground = binding.background;
        BOOL oldHidden = binding.origBackgroundHidden;
        CGFloat oldAlpha = binding.backgroundAlpha;
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            // Restore only the outgoing native material; never remove the live glass layer.
            oldBackground.hidden = oldHidden;
            oldBackground.alpha = oldAlpha;
            binding.background = background;
            binding.origBackgroundHidden = background.hidden;
            binding.cachedReadyState = UINT64_MAX;
            background.hidden = YES;
            background.alpha = 0.0;
            [CATransaction commit];
        }];
    }
    if (!binding) {
        binding = [NGDockBinding new];
        binding.dock = dock;
        binding.background = background;
        binding.backgroundAlpha = (background.alpha > 0.01) ? fmin(background.alpha, 1.0) : 1.0;
        binding.origBackgroundHidden = background.hidden;
        binding.isFloating = [NSStringFromClass(dock.class) containsString:@"Floating"];
        binding.observedStyle = dock.traitCollection.userInterfaceStyle;
        binding.filterIsDark = binding.observedStyle == UIUserInterfaceStyleDark;
        binding.cachedReadyState = UINT64_MAX;
        CGRect frame = CGAffineTransformIsIdentity(background.transform)
            ? background.frame
            : [background convertRect:background.bounds toView:background.superview];
        binding.backdropView = [[NGDockBackdropView alloc] initWithFrame:frame];
        binding.backdropView.alpha = 0.0;
        binding.backdropView.hidden = YES;
        objc_setAssociatedObject(dock, &kNGDockBindingKey, binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [background.superview insertSubview:binding.backdropView belowSubview:background];
    } else if (!binding.active) {
        if (background.alpha > 0.01) binding.backgroundAlpha = fmin(background.alpha, 1.0);
    } else if (binding.backgroundAlpha <= 0.01 && background.alpha > 0.01 &&
               !dock.hidden && dock.alpha > 0.01) {
        // Self-heal if SpringBoard restored _backgroundView.alpha directly without setBackgroundAlpha:.
        binding.backgroundAlpha = fmin(fmax(background.alpha, 0.0), 1.0);
    }

    UIView *bgSuperview = background.superview;
    UIScreen *screen = dock.window.screen ?: UIScreen.mainScreen;
    BOOL isDark = (dock.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    CGFloat bgLayerRadius = background.layer.cornerRadius;
    CGFloat dockLayerRadius = dock.layer.cornerRadius;
    if (binding.active &&
        binding.lastPackedState != 0ULL &&
        binding.cachedReadyState == readyState &&
        binding.cachedRefreshVariant == gNGRefreshVariant &&
        binding.cachedBgSuperview == bgSuperview &&
        binding.backdropView.superview == bgSuperview &&
        binding.cachedScreen == screen &&
        NGDockUnpackGeometryState(binding.lastPackedState).isDark == isDark &&
        CGRectEqualToRect(background.bounds, binding.cachedBgBounds) &&
        CGPointEqualToPoint(background.center, binding.cachedBgCenter) &&
        CGAffineTransformIsIdentity(background.transform) &&
        fabs(bgLayerRadius - binding.cachedBgLayerRadius) <= 1e-3 &&
        fabs(dockLayerRadius - binding.cachedDockLayerRadius) <= 1e-3 &&
        (!binding.cachedChildRadiusLayer ||
         fabs(binding.cachedChildRadiusLayer.cornerRadius - binding.cachedChildLayerRadius) <= 1e-3) &&
        background.hidden &&
        fabs(background.alpha) <= 1e-4 &&
        !binding.backdropView.hidden &&
        fabs(binding.backdropView.alpha - binding.backgroundAlpha) <= 1e-4 &&
        binding.backdropView.filterAttached &&
        [binding.backdropView hasIntactFilterForType:binding.backdropView.appliedFilterType] &&
        binding.shadowApplied &&
        binding.shadowHost &&
        fabsf(binding.shadowHost.shadowOpacity - NGDockTargetShadowOpacity(isDark, binding.backgroundAlpha)) <= 1e-4f) {
        return;
    }

    CGRect frame = CGAffineTransformIsIdentity(background.transform)
        ? background.frame
        : [background convertRect:background.bounds toView:bgSuperview];
    CGFloat w = CGRectGetWidth(background.bounds);
    CGFloat h = CGRectGetHeight(background.bounds);
    CGFloat shortSide = MIN(w, h);
    CGFloat radius = bgLayerRadius;
    CALayer *childRadiusLayer = nil;
    if (radius <= 0.0) {
        for (UIView *child in background.subviews) {
            CGFloat cr = child.layer.cornerRadius;
            if (cr > radius) {
                radius = cr;
                childRadiusLayer = child.layer;
            }
        }
    }
    if (radius <= 0.0) radius = dockLayerRadius;
    if (radius <= 0.0) radius = shortSide * 0.5;
    radius = MIN(MAX(radius, 0.01), shortSide * 0.5);
    BOOL continuousCapsule = (radius >= shortSide * 0.5 - 0.5);
    CGFloat screenScale = screen.scale > 0.0 ? screen.scale : UIScreen.mainScreen.scale;

    uint64_t packed = NGDockPackGeometryState((float)w, (float)h, (float)radius,
                                              (float)screenScale, isDark, continuousCapsule);
    NGPublishDockGeometry(binding.isFloating, packed);

    CALayerCornerCurve targetCurve = continuousCapsule ? kCACornerCurveContinuous : kCACornerCurveCircular;
    CALayer *backdropLayer = binding.backdropView.layer;
    BOOL needsGeometryCommit = !CGRectEqualToRect(binding.backdropView.frame, frame) ||
                               (fabs(backdropLayer.cornerRadius - radius) > 1e-3) ||
                               ![backdropLayer.cornerCurve isEqualToString:targetCurve] ||
                               !backdropLayer.masksToBounds;
    if (needsGeometryCommit) {
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            if (!CGRectEqualToRect(binding.backdropView.frame, frame)) {
                binding.backdropView.frame = frame;
            }
            backdropLayer.cornerRadius = radius;
            backdropLayer.cornerCurve = targetCurve;
            backdropLayer.masksToBounds = YES;
            [CATransaction commit];
        }];
    }

    BOOL modeChanged = binding.lastPackedState != 0 &&
                       NGDockUnpackGeometryState(binding.lastPackedState).isDark != isDark;
    binding.radius = radius;
    binding.continuousCapsule = continuousCapsule;
    binding.lastPackedState = packed;
    if (modeChanged) [backdropLayer setNeedsDisplay];

    // The route stays installed. The backend reads the published appearance bit.
    NSString *filterName = NGFilterNameForDock(binding.isFloating, binding.filterIsDark, gNGRefreshVariant);
    BOOL useProbeRadius = (readyState == NG_DOCK_READY_PROBE_FALLBACK);
    BOOL attached = [binding.backdropView applyFilterType:filterName
                                           useProbeRadius:useProbeRadius
                                                    force:NO];
    NGDockApplyVisibility(binding, attached);
    NGDockUpdateShadow(binding, dock, background, radius, isDark);

    binding.cachedBgBounds = background.bounds;
    binding.cachedBgCenter = background.center;
    binding.cachedBgLayerRadius = bgLayerRadius;
    binding.cachedDockLayerRadius = dockLayerRadius;
    binding.cachedChildRadiusLayer = childRadiusLayer;
    binding.cachedChildLayerRadius = childRadiusLayer ? childRadiusLayer.cornerRadius : 0.0;
    binding.cachedBgSuperview = bgSuperview;
    binding.cachedScreen = screen;
    binding.cachedReadyState = readyState;
    binding.cachedRefreshVariant = gNGRefreshVariant;
}

void NGRefreshDocks(void) {
    for (UIView *dock in NGSeenDocks().allObjects) {
        NGRefreshDock(dock);
    }
}

void NGDockHandleBackboardStateChange(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ NGDockHandleBackboardStateChange(); });
        return;
    }
#ifndef NG_TESTING
    gNGHasCachedReadyState = NO;
#endif
    gNGRefreshVariant = !gNGRefreshVariant;
    gNGPublishedStates[0] = 0ULL;
    gNGPublishedStates[1] = 0ULL;
    NGRefreshDocks();
}

#ifdef NG_TESTING
NSDictionary *NGDockDiagnostics(UIView *dock) {
    NGDockBinding *b = objc_getAssociatedObject(dock, &kNGDockBindingKey);
    if (!b) return @{@"mode": @"backboard-cabackdrop", @"bound": @NO, @"hasWallpaperCapture": @NO};
    BOOL belowNative = NO;
    UIView *host = b.background.superview;
    if (host && b.backdropView.superview == host) {
        NSArray<UIView *> *siblings = host.subviews;
        NSUInteger nativeIdx = [siblings indexOfObjectIdenticalTo:b.background];
        NSUInteger glassIdx = [siblings indexOfObjectIdenticalTo:b.backdropView];
        belowNative = (nativeIdx != NSNotFound && glassIdx != NSNotFound && glassIdx < nativeIdx);
    }
    return @{
        @"mode": @"backboard-cabackdrop",
        @"bound": @YES,
        @"active": @(b.active),
        @"hasWallpaperCapture": @NO,
        @"isFloating": @(b.isFloating),
        @"radius": @(b.radius),
        @"continuousCapsule": @(b.continuousCapsule),
        @"packedState": @(b.lastPackedState),
        @"renderIsDark": @(NGDockUnpackGeometryState(b.lastPackedState).isDark),
        @"glassIdentity": [NSString stringWithFormat:@"%p", (__bridge void *)b.backdropView],
        @"filterType": b.backdropView.appliedFilterType ?: @"",
        @"filterAttached": @(b.backdropView.filterAttached),
        @"trackedAlpha": @(b.backgroundAlpha),
        @"nativeAlpha": @(b.background.alpha),
        @"nativeHidden": @(b.background.hidden),
        @"glassAlpha": @(b.backdropView.alpha),
        @"glassHidden": @(b.backdropView.hidden),
        @"backdropBelowNative": @(belowNative),
        @"shadowApplied": @(b.shadowApplied),
        @"shadowOpacity": @(b.shadowHost ? b.shadowHost.shadowOpacity : 0.0f),
        @"shadowRadius": @(b.shadowHost ? b.shadowHost.shadowRadius : 0.0),
        @"shadowOffsetY": @(b.shadowHost ? b.shadowHost.shadowOffset.height : 0.0),
        @"shadowPathPresent": @(b.shadowHost && b.shadowHost.shadowPath != NULL),
        @"shadowHostUnclipped": @(b.shadowHost && !b.shadowHost.masksToBounds),
        @"readyState": @(NGBackboardReadyState()),
    };
}
#endif
