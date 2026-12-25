// NotificationGlass (M03 Architecture) — Zero-IPC backboardd Liquid Glass + Native Notification Stack Shade
// Completely replaces legacy slot-IPC and manual occlusion-mask hacks with:
//  1) LNCompositorGlassLayer: zero-IPC CAFilter (`com.ning.lgui.lens`) with live 20-float inputLens & inputColorMatrix
//     + crisp diagonal specular bevel rim + subtle fill + clean shadow (0% CPU, 120Hz native QuartzCore).
//  2) LNNotificationShade: smooth native stack dimming via front-card `colorMatrix` filter (`lgShade`) and
//     presentationLayer-synced opacity animations (`whole` / `around`), eliminating stack flicker and dark slabs.
//  3) Full M03 Notification Center, Banner, Summary, Media, QuickActions, and Passcode hook matrix.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#include <atomic>
#include <math.h>
#include <string.h>
#import "LNNotificationIPC.h"

typedef struct LNColorMatrix {
    float m11, m12, m13, m14, m15;
    float m21, m22, m23, m24, m25;
    float m31, m32, m33, m34, m35;
    float m41, m42, m43, m44, m45;
} LNColorMatrix;

static const char *kLNCAColorMatrixEncoding = "{CAColorMatrix=ffffffffffffffffffff}";

// MARK: - Associated Keys & Global State

static char kLNGlassLayerKey;
static char kLNMaterialHiddenKey;
static char kLNPlatterGlassKey;
static char kLNPlatterWantsHiddenKey;
static char kLNShadeKey;

static IMP gOrigMatSetHidden = NULL;
static IMP gOrigMatSetAlpha = NULL;
static IMP gOrigMatSetFrame = NULL;
static IMP gOrigMatSetBounds = NULL;
static IMP gOrigMatSetCenter = NULL;
static IMP gOrigMatSetTransform = NULL;
static char kLNShadeDimAlphaKey;
static char kLNQuickOverlayHiddenKey;
static char kLNLegibilityOrigKey;
static char kLNPasscodeHighlightKey;
static char kLNOrigCornerCurveKey;

static BOOL gLNPrefsLoaded = NO;
static BOOL gLNEnabled = YES;
static BOOL gLNForceWhiteText = YES;
static BOOL gLNMilkyEnabled = NO;
static int gLNLocalMaterialMode = 0;   // 0 = Follow Global, 1 = Regular, 2 = Clear
static int gLNGlobalMaterialMode = 0;  // 0 = Regular, 1 = Clear (from LGMaterialMode)
static int gLNGlobalAppearanceMode = 0;// 0 = Auto, 1 = Light, 2 = Dark (from LGAppearanceMode)

static int gLNReadyToken = -1;
static uint64_t gLNReadyState = 0ULL;
static CFTimeInterval gLNReadyCheckTime = 0.0;
static std::atomic<uint64_t> gLNGroupCounter{1ULL};

@class LNCompositorGlassLayer;
@class LNNotificationShade;

// MARK: - Forward Declarations (Strict C99/C++ Ordering)

static Class LNBackdropLayerClass(void);
static Class LNFilterClass(void);
static Class LNMaterialViewClass(void);
static uint64_t LNReadBackboardReadyState(BOOL force);
static void LNReloadPreferences(void);
static BOOL LNIsEnabled(void);
static BOOL LNIsForceWhiteText(void);
static BOOL LNIsRegularMaterial(void);
static BOOL LNIsViewClass(UIView *view, const char *name);
static UIView *LNAncestorOfClass(UIView *view, const char *name);
static UIView *LNReadViewProperty(UIView *view, const char *selName);
static UIView *LNReadViewIvar(UIView *view, const char *ivarName);
static BOOL LNReadBoolProperty(id obj, const char *selName);
static BOOL LNIsDarkEnvironment(UIView *view);
static UIView *LNFindMaterialView(UIView *view);
static void LNHideLegacyMaterialChrome(UIView *material, BOOL hide);
static LNCompositorGlassLayer *LNAttachGlassToHost(UIView *host, UIView *material, CGFloat cornerRadius, BOOL isCapsule, BOOL isCompactPill, BOOL isPasscode);
static void LNDetachGlassFromHost(UIView *host, UIView *material);
static void LNRefreshPlatterView(UIView *view, BOOL isCompactPill, BOOL isPasscode);
static void LNSyncLegibility(UIView *view, BOOL apply);
static LNNotificationShade *LNShadeForContainer(UIView *container, BOOL createIfNeeded);
static void LNReconcileListStackShades(UIView *listView);
static void LNQueueGlobalRefresh(BOOL reloadPrefs);
static void LNScanAllWindows(void);
static void LNInstallAllHooks(void);

// MARK: - Runtime Helpers

static Class LNBackdropLayerClass(void) {
    static Class cls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"CABackdropLayer"); });
    return cls;
}

static Class LNFilterClass(void) {
    static Class cls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"CAFilter"); });
    return cls;
}

static Class LNMaterialViewClass(void) {
    static Class cls = Nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cls = NSClassFromString(@"MTMaterialView"); });
    return cls;
}

static NSHashTable<UIView *> *LNTrackedHosts(void) {
    static NSHashTable<UIView *> *table = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ table = [NSHashTable weakObjectsHashTable]; });
    return table;
}

static NSHashTable<UIView *> *LNTrackedLists(void) {
    static NSHashTable<UIView *> *table = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ table = [NSHashTable weakObjectsHashTable]; });
    return table;
}

static void LNSafeSetLayerValue(CALayer *layer, NSString *key, const char *setterName, id value) {
    if (!layer || !key || !setterName) return;
    if ([layer respondsToSelector:sel_registerName(setterName)]) {
        [layer setValue:value forKey:key];
    }
}

static uint64_t LNReadBackboardReadyState(BOOL force) {
    const CFTimeInterval now = CACurrentMediaTime();
    if (!force && (gLNReadyState == LN_READY_IDENTITY_HOOKED || gLNReadyState == LN_READY_PROBE_FALLBACK) && (now - gLNReadyCheckTime) < 5.0) {
        return gLNReadyState;
    }
    if (!force && gLNReadyCheckTime > 0.0 && (now - gLNReadyCheckTime) < 1.0) {
        return gLNReadyState;
    }
    gLNReadyCheckTime = now;

    if (gLNReadyToken < 0) {
        int tok = -1;
        if (notify_register_check(LN_UI_READY_STATE, &tok) == NOTIFY_STATUS_OK) {
            gLNReadyToken = tok;
        }
    }
    if (gLNReadyToken < 0) {
        gLNReadyState = LN_READY_OFF;
        return gLNReadyState;
    }
    uint64_t state = 0ULL;
    if (notify_get_state(gLNReadyToken, &state) == NOTIFY_STATUS_OK &&
        (state == LN_READY_IDENTITY_HOOKED || state == LN_READY_PROBE_FALLBACK)) {
        gLNReadyState = state;
    } else {
        gLNReadyState = LN_READY_OFF;
    }
    return gLNReadyState;
}

static int LNReadIntPref(NSUserDefaults *defaults, NSString *key, int fallback) {
    id obj = [defaults objectForKey:key];
    if (!obj || ![obj respondsToSelector:@selector(intValue)]) return fallback;
    return [obj intValue];
}

static BOOL LNReadBoolPref(NSUserDefaults *defaults, NSString *key, BOOL fallback) {
    id obj = [defaults objectForKey:key];
    if (!obj || ![obj respondsToSelector:@selector(boolValue)]) return fallback;
    return [obj boolValue];
}

static void LNReloadPreferences(void) {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@LN_PREFS_DOMAIN];
    [defaults synchronize];
    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.ning.ios2627anims"];
    [suite synchronize];

    id suiteEnabled = [suite objectForKey:@"NotificationGlassEnabled"];
    if (suiteEnabled != nil && [suiteEnabled respondsToSelector:@selector(boolValue)]) {
        gLNEnabled = [suiteEnabled boolValue];
    } else {
        gLNEnabled = LNReadBoolPref(defaults, @"Enabled", NO);
    }
    gLNForceWhiteText = LNReadBoolPref(defaults, @"ForceWhiteText", YES);
    gLNMilkyEnabled = LNReadBoolPref(defaults, @"MilkyEnabled", NO);
    gLNLocalMaterialMode = LNReadIntPref(defaults, @"MaterialMode", 0);
    gLNGlobalMaterialMode = LNReadIntPref(suite, @"LGMaterialMode", 0);
    gLNGlobalAppearanceMode = LNReadIntPref(suite, @"LGAppearanceMode", 0);
    gLNPrefsLoaded = YES;
}

static BOOL LNIsRegularMaterial(void) {
    if (!gLNPrefsLoaded) LNReloadPreferences();
    if (gLNLocalMaterialMode == 1) return YES; // Explicit Regular
    if (gLNLocalMaterialMode == 2) return NO;  // Explicit Clear
    if (gLNMilkyEnabled) return YES;           // Legacy milky toggle selects Regular
    return (gLNGlobalMaterialMode == 0);       // Follow global LGMaterialMode (0=Regular, 1=Clear)
}

static BOOL LNIsEnabled(void) {
    if (!gLNPrefsLoaded) LNReloadPreferences();
    return gLNEnabled;
}

static BOOL LNIsForceWhiteText(void) {
    if (!gLNPrefsLoaded) LNReloadPreferences();
    return gLNForceWhiteText;
}

static BOOL LNIsViewClass(UIView *view, const char *name) {
    if (!view || !name) return NO;
    const char *cls = class_getName(object_getClass(view));
    return cls != NULL && strcmp(cls, name) == 0;
}

static UIView *LNAncestorOfClass(UIView *view, const char *name) {
    for (UIView *node = view.superview; node != nil; node = node.superview) {
        if (LNIsViewClass(node, name)) return node;
    }
    return nil;
}

static UIView *LNReadViewProperty(UIView *view, const char *selName) {
    if (!view || !selName) return nil;
    SEL sel = sel_registerName(selName);
    Method method = class_getInstanceMethod(object_getClass(view), sel);
    if (!method || method_getNumberOfArguments(method) != 2) return nil;
    char retType[16] = {0};
    method_getReturnType(method, retType, sizeof(retType));
    if (retType[0] != '@') return nil;
    id value = ((id (*)(id, SEL))objc_msgSend)(view, sel);
    return [value isKindOfClass:UIView.class] ? (UIView *)value : nil;
}

static UIView *LNReadViewIvar(UIView *view, const char *ivarName) {
    if (!view || !ivarName) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(view), ivarName);
    if (!ivar) return nil;
    const char *enc = ivar_getTypeEncoding(ivar);
    if (!enc || enc[0] != '@') return nil;
    id value = object_getIvar(view, ivar);
    return [value isKindOfClass:UIView.class] ? (UIView *)value : nil;
}

static BOOL LNReadBoolProperty(id obj, const char *selName) {
    if (!obj || !selName) return NO;
    SEL sel = sel_registerName(selName);
    Method method = class_getInstanceMethod(object_getClass(obj), sel);
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char retType[16] = {0};
    method_getReturnType(method, retType, sizeof(retType));
    if (retType[0] != 'B' && retType[0] != 'c') return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel) != NO;
}

static BOOL LNIsDarkEnvironment(UIView *view) {
    if (!gLNPrefsLoaded) LNReloadPreferences();
    if (gLNGlobalAppearanceMode == 1) return NO;
    if (gLNGlobalAppearanceMode == 2) return YES;
    if (!view) return YES;
    if (view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) return YES;
    if (view.window && view.window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) return YES;
    return NO;
}

static id LNCreateFilter(NSString *typeName, NSString *filterName) {
    Class cls = LNFilterClass();
    if (!cls || !typeName) return nil;
    SEL sel = sel_registerName("filterWithType:");
    if (![cls respondsToSelector:sel]) return nil;
    id filter = ((id (*)(id, SEL, id))objc_msgSend)(cls, sel, typeName);
    if (filter && filterName && [filter respondsToSelector:@selector(setName:)]) {
        [filter setValue:filterName forKey:@"name"];
    }
    return filter;
}

static NSValue *LNBoxColorMatrix(const LNLensWireMatrix *m) {
    LNColorMatrix cm{};
    memcpy(&cm, m->m, sizeof(cm));
    return [NSValue valueWithBytes:&cm objCType:kLNCAColorMatrixEncoding];
}

static NSDictionary<NSString *, id<CAAction>> *LNNoActions(void) {
    static NSDictionary<NSString *, id<CAAction>> *dict = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        id nullAct = [NSNull null];
        dict = @{
            @"bounds": nullAct,
            @"position": nullAct,
            @"frame": nullAct,
            @"filters": nullAct,
            @"sublayers": nullAct,
            @"cornerRadius": nullAct,
            @"hidden": nullAct,
            @"opacity": nullAct,
            @"transform": nullAct,
            @"contents": nullAct
        };
    });
    return dict;
}

// MARK: - LNCompositorGlassLayer (Pure 100% @glass-hq/liquid-glass Zero-IPC 120Hz Backboardd Layer)

@interface LNCompositorGlassLayer : CALayer
@property (nonatomic, weak) UIView *hostView;
@property (nonatomic, strong) CALayer *backdropLayer;
@property (nonatomic, copy) NSString *groupName;
@property (nonatomic, assign) CGSize lastSize;
@property (nonatomic, assign) CGFloat lastRadius;
@property (nonatomic, assign) CGFloat lastPad;
@property (nonatomic, assign) CGFloat lastScale;
@property (nonatomic, assign) BOOL lastDark;
@property (nonatomic, assign) BOOL lastRegular;
@property (nonatomic, assign) BOOL lastCompact;
@property (nonatomic, assign) BOOL lastPasscode;
@property (nonatomic, assign) uint64_t lastReadyState;
@property (nonatomic, assign) BOOL lensFilterInstalled;
@property (nonatomic, assign) CGFloat highlightBoost;
@property (nonatomic, assign) CGFloat lastHighlightBoost;
- (void)updateWithBounds:(CGRect)bounds
            cornerRadius:(CGFloat)radius
               isCapsule:(BOOL)isCapsule
                  isDark:(BOOL)isDark
               isCompact:(BOOL)isCompact
              isPasscode:(BOOL)isPasscode
             hostClipped:(BOOL)hostClipped
             screenScale:(CGFloat)screenScale;
- (void)setHighlightBoost:(CGFloat)boost animated:(BOOL)animated;
@end

@implementation LNCompositorGlassLayer

- (instancetype)init {
    self = [super init];
    if (self) {
        self.masksToBounds = NO;
        self.allowsGroupOpacity = NO;
        self.backgroundColor = UIColor.clearColor.CGColor;
        self.shadowOpacity = 0.0f;
        self.actions = LNNoActions();

        uint64_t gid = gLNGroupCounter.fetch_add(1ULL, std::memory_order_relaxed);
        _groupName = [NSString stringWithFormat:@"com.ning.lgui.n%d.%llu", getpid(), (unsigned long long)gid];

        Class backdropCls = LNBackdropLayerClass();
        if (backdropCls) {
            CALayer *bd = [[backdropCls alloc] init];
            bd.masksToBounds = YES;
            bd.cornerCurve = kCACornerCurveContinuous;
            bd.allowsEdgeAntialiasing = YES;
            bd.actions = LNNoActions();
            LNSafeSetLayerValue(bd, @"scale", "setScale:", @(1.0));
            LNSafeSetLayerValue(bd, @"enabled", "setEnabled:", @YES);
            LNSafeSetLayerValue(bd, @"ignoresScreenClip", "setIgnoresScreenClip:", @NO);
            LNSafeSetLayerValue(bd, @"marginWidth", "setMarginWidth:", @(0.0));
            LNSafeSetLayerValue(bd, @"zoom", "setZoom:", @(0.0));
            LNSafeSetLayerValue(bd, @"allowsInPlaceFiltering", "setAllowsInPlaceFiltering:", @NO);
            LNSafeSetLayerValue(bd, @"reducesCaptureBitDepth", "setReducesCaptureBitDepth:", @NO);
            LNSafeSetLayerValue(bd, @"zoomEnabled", "setZoomEnabled:", @NO);
            LNSafeSetLayerValue(bd, @"usesGlobalGroupNamespace", "setUsesGlobalGroupNamespace:", @NO);
            LNSafeSetLayerValue(bd, @"layerUsesCoreImageFilters", "setLayerUsesCoreImageFilters:", @NO);
            LNSafeSetLayerValue(bd, @"windowServerAware", "setWindowServerAware:", @NO);
            LNSafeSetLayerValue(bd, @"groupNamespace", "setGroupNamespace:", LN_UI_GROUP_NAMESPACE);
            LNSafeSetLayerValue(bd, @"groupName", "setGroupName:", _groupName);
            _backdropLayer = bd;
            [self addSublayer:bd];
        }
        _lastScale = 3.0;
        _lastPad = -1.0;
        _lastHighlightBoost = -1.0;
    }
    return self;
}

- (NSValue *)buildLensVectorWithFullW:(CGFloat)fullW
                                fullH:(CGFloat)fullH
                               radius:(CGFloat)clampedR
                            isRegular:(BOOL)isRegular
                               isDark:(BOOL)isDark
                                  pad:(CGFloat)pad
                          screenScale:(CGFloat)scale
                       highlightBoost:(CGFloat)boost {
    LNLensWireMatrix lv{};
    memset(&lv, 0, sizeof(lv));
    lv.m[0] = LN_LENS_MAGIC;
    lv.m[1] = (float)fullW;
    lv.m[2] = (float)fullH;
    lv.m[3] = (float)clampedR;
    lv.m[4] = isRegular ? 1.0f : 0.0f;
    lv.m[5] = isDark ? 1.0f : 0.0f;
    lv.m[6] = (float)pad;
    lv.m[7] = (float)((scale >= 1.0 && scale <= 4.0) ? scale : 3.0);
    lv.m[8] = 6.0f;
    lv.m[12] = (float)fmin(1.0, fmax(0.0, boost));
    lv.m[13] = 0.0f;
    return LNBoxColorMatrix(&lv);
}

- (void)updateWithBounds:(CGRect)bounds
            cornerRadius:(CGFloat)radius
               isCapsule:(BOOL)isCapsule
                  isDark:(BOOL)isDark
               isCompact:(BOOL)isCompact
              isPasscode:(BOOL)isPasscode
             hostClipped:(BOOL)hostClipped
             screenScale:(CGFloat)screenScale {
    if (bounds.size.width < 2.0 || bounds.size.height < 2.0) return;
    const CGFloat halfShort = fmin(bounds.size.width, bounds.size.height) * 0.5;
    const CGFloat clampedR = isCapsule ? halfShort : fmin(fmax(radius, 0.0), halfShort);
    const uint64_t readyState = LNReadBackboardReadyState(NO);
    const BOOL isRegular = LNIsRegularMaterial();
    const CGFloat effScale = (screenScale >= 1.0 && screenScale <= 4.0) ? screenScale : 3.0;
    // Match proven LiquidDesktop/GFFolder contract: exact card bounds + hardware continuous cornerRadius
    // (pad = 0, masksToBounds = YES) so QuartzCore always allocates a tight local offscreen surface.
    (void)hostClipped;
    const CGFloat pad = 0.0;

    const BOOL geomSame =
        fabs(self.lastSize.width - bounds.size.width) < 0.25 &&
        fabs(self.lastSize.height - bounds.size.height) < 0.25 &&
        fabs(self.lastRadius - clampedR) < 0.25 &&
        fabs(self.lastPad - pad) < 0.1 &&
        fabs(self.lastScale - effScale) < 0.1 &&
        fabs(self.lastHighlightBoost - self.highlightBoost) < 0.01 &&
        self.lastDark == isDark &&
        self.lastRegular == isRegular &&
        self.lastCompact == isCompact &&
        self.lastPasscode == isPasscode &&
        self.lastReadyState == readyState &&
        CGRectEqualToRect(self.frame, bounds);
    if (geomSame) return;

    self.lastSize = bounds.size;
    self.lastRadius = clampedR;
    self.lastPad = pad;
    self.lastScale = effScale;
    self.lastDark = isDark;
    self.lastRegular = isRegular;
    self.lastCompact = isCompact;
    self.lastPasscode = isPasscode;
    self.lastReadyState = readyState;
    self.lastHighlightBoost = self.highlightBoost;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    self.frame = bounds;

    if (self.backdropLayer) {
        CGRect bdFrame = CGRectMake(-pad, -pad, bounds.size.width + 2.0 * pad, bounds.size.height + 2.0 * pad);
        self.backdropLayer.frame = bdFrame;
        self.backdropLayer.cornerRadius = (pad > 0.0) ? 0.0 : clampedR;

        if (readyState == LN_READY_IDENTITY_HOOKED || readyState == LN_READY_PROBE_FALLBACK) {
            NSValue *vecVal = [self buildLensVectorWithFullW:bdFrame.size.width
                                                       fullH:bdFrame.size.height
                                                      radius:clampedR
                                                   isRegular:isRegular
                                                      isDark:isDark
                                                         pad:pad
                                                 screenScale:effScale
                                              highlightBoost:self.highlightBoost];
            if (!self.lensFilterInstalled) {
                id lensFilter = LNCreateFilter(@LN_LENS_FILTER_NAME, @"lgLens");
                if (lensFilter) {
                    // NEVER set inputRadius=0.01 unconditionally: only in probe fallback mode
                    // (proven GFFolder.mm contract so QuartzCore never bypasses offscreen allocation!).
                    if (readyState == LN_READY_PROBE_FALLBACK) {
                        [lensFilter setValue:@(0.01) forKey:@"inputRadius"];
                    }
                    [lensFilter setValue:vecVal forKey:@LN_LENS_INPUT_KEY];
                    self.backdropLayer.filters = @[ lensFilter ];
                    self.lensFilterInstalled = YES;
                }
            } else {
                // In-place KVC update: ZERO filter pipeline teardown -> ZERO flicker!
                [self.backdropLayer setValue:vecVal forKeyPath:@"filters.lgLens.inputLens"];
            }
        } else {
            self.lensFilterInstalled = NO;
            // Safe-Mode fallback: native QuartzCore gaussianBlur + colorMatrix
            LNLensWireMatrix cm = isRegular
                ? (isDark ? LNLensMakeToneColorMatrix(0.72f, 0.08f, 1.18f, 0.02f)
                          : LNLensMakeToneColorMatrix(1.03f, 0.34f, 1.15f, 0.16f))
                : (isDark ? LNLensMakeToneColorMatrix(0.92f, 0.04f, 1.12f, 0.02f)
                          : LNLensMakeToneColorMatrix(1.06f, 0.09f, 1.10f, 0.04f));
            NSMutableArray *fallback = [NSMutableArray arrayWithCapacity:2];
            id blurF = LNCreateFilter(@"gaussianBlur", @"lnFallbackBlur");
            if (blurF) {
                [blurF setValue:@(isRegular ? 8.0f : 2.0f) forKey:@"inputRadius"];
                [blurF setValue:@YES forKey:@"inputNormalizeEdges"];
                [fallback addObject:blurF];
            }
            id matF = LNCreateFilter(@"colorMatrix", @"lnFallbackMat");
            if (matF) {
                [matF setValue:LNBoxColorMatrix(&cm) forKey:@LN_LENS_COLOR_KEY];
                [fallback addObject:matF];
            }
            self.backdropLayer.filters = fallback;
        }
    }

    [CATransaction commit];
}

- (void)setHighlightBoost:(CGFloat)boost animated:(BOOL)animated {
    (void)animated;
    const CGFloat clamped = fmin(1.0, fmax(0.0, boost));
    if (fabs(self.highlightBoost - clamped) < 0.01) return;
    self.highlightBoost = clamped;
    self.lastHighlightBoost = clamped;
    if (!self.backdropLayer || !self.lensFilterInstalled || self.lastSize.width < 2.0) return;
    const CGFloat pad = self.lastPad >= 0.0 ? self.lastPad : 0.0;
    NSValue *vecVal = [self buildLensVectorWithFullW:self.lastSize.width + 2.0 * pad
                                               fullH:self.lastSize.height + 2.0 * pad
                                              radius:self.lastRadius
                                           isRegular:self.lastRegular
                                              isDark:self.lastDark
                                                 pad:pad
                                         screenScale:self.lastScale
                                      highlightBoost:clamped];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self.backdropLayer setValue:vecVal forKeyPath:@"filters.lgLens.inputLens"];
    [CATransaction commit];
}

@end

// MARK: - LNNotificationShade (Exact LGNotificationShade Architecture for Stack Dimming)

@interface LNNotificationShade : NSObject
@property (nonatomic, weak) UIView *content;
@property (nonatomic, strong) UIView *whole;
@property (nonatomic, strong) UIView *around;
@property (nonatomic, assign) NSInteger shade;
@property (nonatomic, assign) CGFloat strength;
@property (nonatomic, assign) NSUInteger turns;
- (UIView *)front;
- (void)place;
- (void)round;
- (void)fade:(CALayer *)layer to:(CGFloat)target;
- (CGFloat)shown;
- (void)darkenFront:(CGFloat)amount;
- (void)clearFront;
- (void)keepFront;
- (void)show:(NSInteger)mode;
- (void)remove;
@end

@implementation LNNotificationShade

- (instancetype)initWithContent:(UIView *)content {
    self = [super init];
    if (self) {
        _content = content;
        _shade = 0;
        _strength = 1.0;
        _turns = 0;
    }
    return self;
}

- (UIView *)front {
    UIView *container = self.content;
    if (!container) return nil;
    UIView *best = nil;
    CGFloat bestScore = -1e9;
    for (UIView *sub in container.subviews) {
        if (sub == self.whole || sub == self.around || sub.hidden || sub.alpha <= 0.01) continue;
        if (LNIsViewClass(sub, "NCNotificationShortLookView") ||
            LNIsViewClass(sub, "NCNotificationSummaryPlatterView") ||
            LNIsViewClass(sub, "PLPlatterView")) {
            CGFloat z = sub.layer.zPosition;
            if (z >= bestScore) {
                bestScore = z;
                best = sub;
            }
            continue;
        }
        // Check one level deeper (e.g. NCNotificationListCell -> NCDimmableView -> NCNotificationShortLookView)
        for (UIView *child in sub.subviews) {
            if (child.hidden || child.alpha <= 0.01) continue;
            if (LNIsViewClass(child, "NCNotificationShortLookView") ||
                LNIsViewClass(child, "NCNotificationSummaryPlatterView") ||
                LNIsViewClass(child, "PLPlatterView")) {
                CGFloat z = sub.layer.zPosition + child.layer.zPosition;
                if (z >= bestScore) {
                    bestScore = z;
                    best = child;
                }
            } else {
                for (UIView *grand in child.subviews) {
                    if (grand.hidden || grand.alpha <= 0.01) continue;
                    if (LNIsViewClass(grand, "NCNotificationShortLookView") ||
                        LNIsViewClass(grand, "NCNotificationSummaryPlatterView") ||
                        LNIsViewClass(grand, "PLPlatterView")) {
                        CGFloat z = sub.layer.zPosition + child.layer.zPosition + grand.layer.zPosition;
                        if (z >= bestScore) {
                            bestScore = z;
                            best = grand;
                        }
                    }
                }
            }
        }
    }
    return best;
}

- (void)place {
    UIView *container = self.content;
    if (!container) return;
    if (!self.whole) {
        self.whole = [[UIView alloc] initWithFrame:container.bounds];
        self.whole.backgroundColor = UIColor.blackColor;
        self.whole.userInteractionEnabled = NO;
        self.whole.layer.opacity = 0.0f;
        self.whole.layer.cornerCurve = kCACornerCurveContinuous;
    }
    if (!self.around) {
        self.around = [[UIView alloc] initWithFrame:container.bounds];
        self.around.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.28];
        self.around.userInteractionEnabled = NO;
        self.around.layer.opacity = 0.0f;
        self.around.layer.cornerCurve = kCACornerCurveContinuous;
    }
    for (UIView *scrim in @[ self.whole, self.around ]) {
        scrim.userInteractionEnabled = NO;
        if (scrim.superview != container) {
            [container insertSubview:scrim atIndex:0];
        }
        scrim.frame = container.bounds;
    }
    [self round];
}

- (void)round {
    if (!self.whole || !self.around) return;
    UIView *frontCard = [self front];
    CGFloat radius = 20.0;
    if (frontCard) {
        UIView *mat = LNFindMaterialView(frontCard);
        if (mat && mat.layer.cornerRadius > 1.0) {
            radius = mat.layer.cornerRadius;
        } else if (frontCard.layer.cornerRadius > 1.0) {
            radius = frontCard.layer.cornerRadius;
        }
    }
    for (UIView *scrim in @[ self.whole, self.around ]) {
        scrim.layer.cornerRadius = radius;
        scrim.layer.cornerCurve = kCACornerCurveContinuous;
    }
}

- (void)fade:(CALayer *)layer to:(CGFloat)target {
    if (!layer) return;
    CALayer *pres = layer.presentationLayer;
    CGFloat fromOpacity = pres ? (CGFloat)pres.opacity : (CGFloat)layer.opacity;
    if (fabs(fromOpacity - target) < 0.005 && fabs((CGFloat)layer.opacity - target) < 0.005) {
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.opacity = (float)target;
    [CATransaction commit];

    CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"opacity"];
    anim.fromValue = @(fromOpacity);
    anim.toValue = @(target);
    anim.duration = 0.22;
    anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [layer addAnimation:anim forKey:@"lgShade"];
}

- (CGFloat)shown {
    CALayer *layer = self.whole.layer;
    if (!layer) return 0.0;
    CALayer *pres = layer.presentationLayer;
    return pres ? (CGFloat)pres.opacity : (CGFloat)layer.opacity;
}

static NSValue *LNMakeDarkenMatrixValue(CGFloat factor) {
    const float f = (float)fmin(1.0, fmax(0.25, factor));
    LNLensWireMatrix cm = {{
        f,    0.0f, 0.0f, 0.0f, 0.0f,
        0.0f, f,    0.0f, 0.0f, 0.0f,
        0.0f, 0.0f, f,    0.0f, 0.0f,
        0.0f, 0.0f, 0.0f, 1.0f, 0.0f
    }};
    return LNBoxColorMatrix(&cm);
}

- (void)darkenFront:(CGFloat)amount {
    UIView *frontCard = [self front];
    CALayer *frontLayer = frontCard.layer;
    if (!frontLayer) return;

    CGFloat clampedAmount = fmin(0.65, fmax(0.0, amount));
    if (frontLayer.zPosition < 0.0) {
        clampedAmount = 0.0;
    }
    if (clampedAmount <= 0.001 && [self shown] < 0.005 && frontLayer.filters.count == 0) {
        return;
    }

    NSString *keyPath = [NSString stringWithFormat:@"filters.%@.inputColorMatrix", @"lgShade"];
    NSValue *targetVal = LNMakeDarkenMatrixValue(1.0 - clampedAmount);
    id existing = nil;
    @try {
        existing = [frontLayer valueForKeyPath:keyPath];
    } @catch (__unused NSException *ex) {
        existing = nil;
    }

    if (existing != nil) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        @try {
            [frontLayer setValue:targetVal forKeyPath:keyPath];
        } @catch (__unused NSException *ex) {}
        [CATransaction commit];
    } else if (clampedAmount > 0.001) {
        id filter = LNCreateFilter(@"colorMatrix", @"lgShade");
        if (filter) {
            [filter setValue:targetVal forKey:@LN_LENS_COLOR_KEY];
            NSMutableArray *list = frontLayer.filters ? [frontLayer.filters mutableCopy] : [NSMutableArray array];
            [list addObject:filter];
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            frontLayer.filters = list;
            [CATransaction commit];
        }
    }

    if (clampedAmount <= 0.001) {
        [self clearFront];
    }
}

- (void)clearFront {
    UIView *frontCard = [self front];
    CALayer *frontLayer = frontCard.layer;
    if (!frontLayer || frontLayer.filters.count == 0) return;

    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:frontLayer.filters.count];
    BOOL removedAny = NO;
    for (id f in frontLayer.filters) {
        id name = nil;
        @try { name = [f valueForKey:@"name"]; } @catch (__unused NSException *ex) {}
        if ([name isEqual:@"lgShade"]) {
            removedAny = YES;
        } else {
            [kept addObject:f];
        }
    }
    if (removedAny) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        frontLayer.filters = kept.count > 0 ? kept : nil;
        [CATransaction commit];
    }
}

- (void)keepFront {
    if (self.shade != 2) return;
    UIView *frontCard = [self front];
    CALayer *frontLayer = frontCard.layer;
    if (!frontLayer) return;
    BOOL hasShade = NO;
    for (id f in frontLayer.filters) {
        id name = nil;
        @try { name = [f valueForKey:@"name"]; } @catch (__unused NSException *ex) {}
        if ([name isEqual:@"lgShade"]) {
            hasShade = YES;
            break;
        }
    }
    if (!hasShade) {
        [self darkenFront:fmin(0.45, self.strength * 0.38)];
    }
}

- (void)show:(NSInteger)mode {
    const CGFloat targetStrength = 1.0;
    if (self.shade == mode) {
        if (mode != 0 && fabs(self.strength - targetStrength) < 0.01) {
            [self place];
            [self keepFront];
            return;
        }
        if (mode == 0) {
            [self clearFront];
            return;
        }
    }
    self.shade = mode;
    self.strength = targetStrength;
    [self place];

    const CGFloat dimAmount = (mode == 2) ? fmin(0.42, targetStrength * 0.36) : ((mode == 1) ? fmin(0.22, targetStrength * 0.18) : 0.0);
    [self darkenFront:dimAmount];
    [self fade:self.whole.layer to:(mode == 2 ? 0.14 : 0.0)];
    [self fade:self.around.layer to:(mode == 1 ? 0.16 : 0.0)];
}

- (void)remove {
    [self clearFront];
    [self.whole removeFromSuperview];
    [self.around removeFromSuperview];
    self.whole = nil;
    self.around = nil;
    self.shade = 0;
}

@end

// MARK: - View Discovery & Material Chrome Management

static UIView *LNFindMaterialInSubtree(UIView *root, unsigned depth) {
    if (!root || depth > 5) return nil;
    Class matCls = LNMaterialViewClass();
    if (matCls && [root isKindOfClass:matCls]) return root;
    for (UIView *sub in root.subviews) {
        if (matCls && [sub isKindOfClass:matCls]) return sub;
    }
    for (UIView *sub in root.subviews) {
        if (LNIsViewClass(sub, "NCNotificationShortLookView") || LNIsViewClass(sub, "PLPlatterView")) continue;
        UIView *found = LNFindMaterialInSubtree(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

static UIView *LNFindMaterialView(UIView *view) {
    if (!view) return nil;
    Class matCls = LNMaterialViewClass();
    if (matCls && [view isKindOfClass:matCls]) return view;
    const char *props[] = { "backgroundMaterialView", "materialView", "backgroundView", "platterView" };
    for (size_t i = 0; i < sizeof(props) / sizeof(props[0]); ++i) {
        UIView *v = LNReadViewProperty(view, props[i]);
        if (v) {
            if (matCls && [v isKindOfClass:matCls]) return v;
            UIView *nested = LNFindMaterialInSubtree(v, 0);
            if (nested) return nested;
        }
    }
    const char *ivars[] = { "_backgroundMaterialView", "_materialView", "_backgroundView" };
    for (size_t i = 0; i < sizeof(ivars) / sizeof(ivars[0]); ++i) {
        UIView *v = LNReadViewIvar(view, ivars[i]);
        if (v && matCls && [v isKindOfClass:matCls]) return v;
    }
    return LNFindMaterialInSubtree(view, 0);
}

static void LNSyncPlatterGlassFromMaterial(UIView *material, LNCompositorGlassLayer *glass) {
    if (!material || !glass) return;
    NSNumber *wantsObj = objc_getAssociatedObject(material, &kLNPlatterWantsHiddenKey);
    const BOOL wantsHidden = wantsObj ? [wantsObj boolValue] : NO;
    const float targetOpacity = (float)fmin(1.0, fmax(0.0, material.alpha));

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (glass.hidden != wantsHidden) {
        glass.hidden = wantsHidden;
    }
    if (fabsf(glass.opacity - targetOpacity) > 0.004f) {
        glass.opacity = targetOpacity;
    }
    UIView *host = glass.hostView;
    if (host && host.window && [material isDescendantOfView:host]) {
        CGRect converted = [host convertRect:material.bounds fromView:material];
        if (converted.size.width >= 12.0 && converted.size.height >= 12.0 &&
            isfinite(converted.origin.x) && isfinite(converted.origin.y) &&
            isfinite(converted.size.width) && isfinite(converted.size.height)) {
            if (!CGRectEqualToRect(glass.frame, converted)) {
                const BOOL hostClipped = (host.clipsToBounds || host.layer.masksToBounds);
                const CGFloat scale = (host.window.screen.scale >= 1.0) ? host.window.screen.scale : 3.0;
                const BOOL isCapsule = glass.lastCompact || glass.lastPasscode;
                [glass updateWithBounds:converted
                           cornerRadius:glass.lastRadius
                              isCapsule:isCapsule
                                 isDark:glass.lastDark
                              isCompact:glass.lastCompact
                             isPasscode:glass.lastPasscode
                            hostClipped:hostClipped
                            screenScale:scale];
            }
        }
    }
    [CATransaction commit];
}

static void LNHideLegacyMaterialChrome(UIView *material, BOOL hide) {
    if (!material) return;
    if (hide) {
        if (!objc_getAssociatedObject(material, &kLNPlatterWantsHiddenKey)) {
            objc_setAssociatedObject(material, &kLNPlatterWantsHiddenKey, @(material.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(material, &kLNMaterialHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!material.hidden) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            if (gOrigMatSetHidden) {
                ((void (*)(id, SEL, BOOL))gOrigMatSetHidden)(material, @selector(setHidden:), YES);
            } else {
                material.hidden = YES;
            }
            [CATransaction commit];
        }
    } else {
        NSNumber *prev = objc_getAssociatedObject(material, &kLNMaterialHiddenKey);
        if (!prev || ![prev boolValue]) return;
        NSNumber *wantsObj = objc_getAssociatedObject(material, &kLNPlatterWantsHiddenKey);
        BOOL restoreHidden = wantsObj ? [wantsObj boolValue] : NO;
        objc_setAssociatedObject(material, &kLNPlatterGlassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(material, &kLNPlatterWantsHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(material, &kLNMaterialHiddenKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        if (gOrigMatSetHidden) {
            ((void (*)(id, SEL, BOOL))gOrigMatSetHidden)(material, @selector(setHidden:), restoreHidden);
        } else {
            material.hidden = restoreHidden;
        }
        [CATransaction commit];
    }
}

static void LNSyncQuickActionSublayers(UIView *button, BOOL hide) {
    if (!button) return;
    for (UIView *sub in button.subviews) {
        if ([sub isKindOfClass:UIImageView.class] || [sub isKindOfClass:UILabel.class]) continue;
        const char *cls = class_getName(object_getClass(sub));
        if (!cls) continue;
        if (strstr(cls, "Material") || strstr(cls, "VisualEffect") || strstr(cls, "Backdrop") || strstr(cls, "Platter")) {
            NSNumber *prev = objc_getAssociatedObject(sub, &kLNQuickOverlayHiddenKey);
            if (!prev || [prev boolValue] != hide) {
                objc_setAssociatedObject(sub, &kLNQuickOverlayHiddenKey, @(hide), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                sub.hidden = hide;
            }
        }
    }
}

static BOOL LNHasCustomLiveActivity(UIView *root, unsigned depth) {
    if (!root || depth > 5) return NO;
    const char *cls = class_getName(object_getClass(root));
    if (cls && (strstr(cls, "Activity") || strstr(cls, "WidgetHost") || strstr(cls, "CHUISWidget"))) {
        return YES;
    }
    for (UIView *sub in root.subviews) {
        if (LNHasCustomLiveActivity(sub, depth + 1)) return YES;
    }
    return NO;
}

static LNCompositorGlassLayer *LNAttachGlassToHost(UIView *host,
                                                   UIView *material,
                                                   CGFloat cornerRadius,
                                                   BOOL isCapsule,
                                                   BOOL isCompactPill,
                                                   BOOL isPasscode) {
    if (!host || !host.window) return nil;
    CGRect targetBounds = material ? [host convertRect:material.bounds fromView:material] : host.bounds;
    if (targetBounds.size.width < 12.0 || targetBounds.size.height < 12.0) {
        targetBounds = host.bounds;
    }
    if (targetBounds.size.width < 12.0 || targetBounds.size.height < 12.0) return nil;
    // Never attach notification glass to a full-screen container or oversized root view
    if (targetBounds.size.width > 480.0 || targetBounds.size.height > 680.0) return nil;
    if (host.window && targetBounds.size.height >= host.window.bounds.size.height * 0.80) return nil;

    LNCompositorGlassLayer *glass = objc_getAssociatedObject(host, &kLNGlassLayerKey);
    if (!glass) {
        glass = [[LNCompositorGlassLayer alloc] init];
        glass.zPosition = -1.0;
        objc_setAssociatedObject(host, &kLNGlassLayerKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [LNTrackedHosts() addObject:host];
    }
    glass.hostView = host;

    // Never call removeFromSuperlayer when already attached to host.layer:
    // detaching a CABackdropLayer destroys its QuartzCore compositor surface for 1 frame (flicker).
    if (glass.superlayer != host.layer) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [host.layer insertSublayer:glass atIndex:0];
        [CATransaction commit];
    }

    if (material) {
        objc_setAssociatedObject(material, &kLNPlatterGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        LNHideLegacyMaterialChrome(material, YES);
    }

    const BOOL isDark = LNIsDarkEnvironment(host);
    const BOOL hostClipped = (host.clipsToBounds || host.layer.masksToBounds);
    const CGFloat screenScale = (host.window.screen.scale >= 1.0) ? host.window.screen.scale : 3.0;
    [glass updateWithBounds:targetBounds
               cornerRadius:cornerRadius
                  isCapsule:isCapsule
                     isDark:isDark
                  isCompact:isCompactPill
                 isPasscode:isPasscode
                hostClipped:hostClipped
                screenScale:screenScale];
    if (material) {
        LNSyncPlatterGlassFromMaterial(material, glass);
    }
    return glass;
}

static void LNDetachGlassFromHost(UIView *host, UIView *material) {
    if (!host) return;
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(host, &kLNGlassLayerKey);
    if (glass) {
        [glass removeFromSuperlayer];
        objc_setAssociatedObject(host, &kLNGlassLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (material) {
        LNHideLegacyMaterialChrome(material, NO);
    }
    if (LNIsViewClass(host, "CSQuickActionsButton")) {
        LNSyncQuickActionSublayers(host, NO);
    }
    LNSyncLegibility(host, NO);
}

static void LNApplyTextShadowRecursive(UIView *root, BOOL apply, unsigned depth) {
    if (!root || depth > 6) return;
    if ([root isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)root;
        if (apply) {
            if (LNIsForceWhiteText()) {
                label.layer.shadowColor = UIColor.blackColor.CGColor;
                label.layer.shadowOpacity = 0.24f;
                label.layer.shadowRadius = 2.0f;
                label.layer.shadowOffset = CGSizeMake(0.0, 0.5);
            }
        } else {
            label.layer.shadowOpacity = 0.0f;
        }
    }
    for (UIView *sub in root.subviews) {
        LNApplyTextShadowRecursive(sub, apply, depth + 1);
    }
}

static void LNSyncLegibility(UIView *view, BOOL apply) {
    if (!view) return;
    NSNumber *cur = objc_getAssociatedObject(view, &kLNLegibilityOrigKey);
    BOOL want = apply && LNIsForceWhiteText();
    if (cur && [cur boolValue] == want) return;
    objc_setAssociatedObject(view, &kLNLegibilityOrigKey, @(want), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    LNApplyTextShadowRecursive(view, want, 0);
}

static void LNRefreshPlatterView(UIView *view, BOOL isCompactPill, BOOL isPasscode) {
    if (!view) return;
    UIView *material = LNFindMaterialView(view);
    if (!LNIsEnabled()) {
        LNDetachGlassFromHost(view, material);
        return;
    }
    if (!view.window || view.hidden || view.bounds.size.width < 12.0 || view.bounds.size.height < 12.0) return;

    // Skip custom Live Activities so third-party widgets preserve their bespoke art
    if (LNIsViewClass(view, "NCNotificationListSupplementaryHostingView") && LNHasCustomLiveActivity(view, 0)) {
        LNDetachGlassFromHost(view, material);
        return;
    }

    if (LNIsViewClass(view, "CSQuickActionsButton")) {
        LNSyncQuickActionSublayers(view, YES);
        view.backgroundColor = UIColor.clearColor;
    } else if (isPasscode) {
        view.backgroundColor = UIColor.clearColor;
        for (UIView *sub in view.subviews) {
            if ([sub isKindOfClass:UIVisualEffectView.class] || (LNMaterialViewClass() && [sub isKindOfClass:LNMaterialViewClass()])) {
                LNHideLegacyMaterialChrome(sub, YES);
            }
        }
    }

    BOOL isCapsule = isCompactPill || isPasscode || LNIsViewClass(view, "CSQuickActionsButton") ||
                     LNIsViewClass(view, "NCToggleControl") || LNIsViewClass(view, "NCSymbolButton");
    CGFloat radius = isCapsule ? (fmin(view.bounds.size.width, view.bounds.size.height) * 0.5) : 20.0;
    if (!isCapsule) {
        if (material && material.layer.cornerRadius > 1.0) {
            radius = material.layer.cornerRadius;
        } else if (view.layer.cornerRadius > 1.0) {
            radius = view.layer.cornerRadius;
        } else {
            radius = 22.0;
        }
    }

    if (isCapsule && view.layer.cornerCurve != kCACornerCurveCircular) {
        if (!objc_getAssociatedObject(view, &kLNOrigCornerCurveKey)) {
            objc_setAssociatedObject(view, &kLNOrigCornerCurveKey, view.layer.cornerCurve ?: kCACornerCurveContinuous, OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
        view.layer.cornerCurve = kCACornerCurveCircular;
    }

    LNAttachGlassToHost(view, material, radius, isCapsule, isCompactPill, isPasscode);
    if (!isPasscode && !LNIsViewClass(view, "CSQuickActionsButton")) {
        LNSyncLegibility(view, YES);
    }
}

// MARK: - Stack Shade Coordination (M03)

static LNNotificationShade *LNShadeForContainer(UIView *container, BOOL createIfNeeded) {
    if (!container) return nil;
    LNNotificationShade *shade = objc_getAssociatedObject(container, &kLNShadeKey);
    if (!shade && createIfNeeded) {
        shade = [[LNNotificationShade alloc] initWithContent:container];
        objc_setAssociatedObject(container, &kLNShadeKey, shade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [LNTrackedLists() addObject:container];
    }
    return shade;
}

static void LNReconcileListStackShades(UIView *listView) {
    if (!listView) return;
    LNNotificationShade *shade = LNShadeForContainer(listView, NO);
    if (!LNIsEnabled()) {
        if (shade) [shade remove];
        return;
    }
    const BOOL isGrouping = LNReadBoolProperty(listView, "isPerformingGroupingAnimation");
    if (shade) {
        if (isGrouping) {
            [shade show:2];
        } else if (shade.shade != 0) {
            [shade keepFront];
        }
    }
}

static void LNPlayBubbleSpring(UIView *view) {
    if (!view || !LNIsEnabled()) return;
    CALayer *layer = view.layer;
    if (!layer) return;

    CASpringAnimation *sx = [CASpringAnimation animationWithKeyPath:@"transform.scale.x"];
    sx.fromValue = @(0.92);
    sx.toValue = @(1.0);
    sx.mass = 1.0;
    sx.stiffness = 380.0;
    sx.damping = 24.0;
    sx.duration = sx.settlingDuration;

    CASpringAnimation *sy = [CASpringAnimation animationWithKeyPath:@"transform.scale.y"];
    sy.fromValue = @(0.88);
    sy.toValue = @(1.0);
    sy.mass = 1.0;
    sy.stiffness = 380.0;
    sy.damping = 24.0;
    sy.duration = sy.settlingDuration;

    [layer addAnimation:sx forKey:@"LGBubble.x"];
    [layer addAnimation:sy forKey:@"LGBubble.y"];
}

// MARK: - Hook Swizzling Helper (Strict One-Time Guard)

static void LNSwizzleMethod(Class cls, SEL sel, IMP replacement, IMP *outOriginal) {
    if (!cls || !sel || !replacement || !outOriginal) return;
    if (*outOriginal != NULL) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    IMP orig = method_getImplementation(method);
    if (!orig || orig == replacement) return;
    const char *types = method_getTypeEncoding(method);
    if (class_addMethod(cls, sel, replacement, types)) {
        *outOriginal = orig;
    } else {
        *outOriginal = method_setImplementation(method, replacement);
    }
}

// MARK: - M03 Hook Implementations

static IMP gOrigShortLookLayout = NULL;
static IMP gOrigShortLookWindow = NULL;
static IMP gOrigShortLookTraits = NULL;
static void LNShortLookLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigShortLookLayout)(self, _cmd);
    LNRefreshPlatterView(self, NO, NO);
}
static void LNShortLookWindow(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigShortLookWindow)(self, _cmd);
    LNRefreshPlatterView(self, NO, NO);
}
static void LNShortLookTraits(UIView *self, SEL _cmd, UITraitCollection *prev) {
    ((void (*)(id, SEL, id))gOrigShortLookTraits)(self, _cmd, prev);
    LNRefreshPlatterView(self, NO, NO);
}

static IMP gOrigLongLookLayout = NULL;
static void LNLongLookLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigLongLookLayout)(self, _cmd);
    LNRefreshPlatterView(self, NO, NO);
}

static IMP gOrigSuppHostLayout = NULL;
static void LNSuppHostLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigSuppHostLayout)(self, _cmd);
    UIView *platter = LNReadViewProperty(self, "platterView");
    LNRefreshPlatterView(platter ?: self, NO, NO);
}

static IMP gOrigSummaryLayout = NULL;
static void LNSummaryLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigSummaryLayout)(self, _cmd);
    LNRefreshPlatterView(self, NO, NO);
}

static IMP gOrigSummaryContLayout = NULL;
static void LNSummaryContLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigSummaryContLayout)(self, _cmd);
    UIView *summary = LNReadViewProperty(self, "summaryPlatterView");
    LNRefreshPlatterView(summary ?: self, NO, NO);
}

static IMP gOrigDigestLayout = NULL;
static void LNDigestLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigDigestLayout)(self, _cmd);
    LNRefreshPlatterView(self, NO, NO);
}

static IMP gOrigToggleLayout = NULL;
static void LNToggleLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigToggleLayout)(self, _cmd);
    LNRefreshPlatterView(self, YES, NO);
}

static IMP gOrigClickControlLayout = NULL;
static void LNClickControlLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigClickControlLayout)(self, _cmd);
    LNRefreshPlatterView(self, YES, NO);
}

static IMP gOrigSymbolBtnLayout = NULL;
static void LNSymbolBtnLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigSymbolBtnLayout)(self, _cmd);
    LNRefreshPlatterView(self, YES, NO);
}

static IMP gOrigPlatterActionLayout = NULL;
static void LNPlatterActionLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigPlatterActionLayout)(self, _cmd);
    LNRefreshPlatterView(self, YES, NO);
}

static IMP gOrigQuickActionLayout = NULL;
static IMP gOrigQuickActionEffect = NULL;
static void LNQuickActionLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigQuickActionLayout)(self, _cmd);
    LNRefreshPlatterView(self, YES, NO);
}
static void LNQuickActionEffect(UIView *self, SEL _cmd, CGFloat progress, BOOL ended) {
    ((void (*)(id, SEL, CGFloat, BOOL))gOrigQuickActionEffect)(self, _cmd, progress, ended);
    if (!LNIsEnabled()) return;
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNGlassLayerKey);
    if (glass) {
        [glass setHighlightBoost:(ended ? 0.0 : progress) animated:YES];
    }
}

static IMP gOrigMediaVCLayout = NULL;
static void LNMediaVCLayout(UIViewController *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigMediaVCLayout)(self, _cmd);
    if (!self.isViewLoaded) return;
    UIView *platter = LNReadViewProperty(self.view, "platterView");
    LNRefreshPlatterView(platter ?: self.view, NO, NO);
}

// Passcode keypad buttons (SBPasscodeNumberPadButton & SBLightPasscodeNumberPadButton)
static IMP gOrigPasscodeLayout = NULL;
static IMP gOrigPasscodeWindow = NULL;
static IMP gOrigPasscodeHighlight = NULL;
static void LNPasscodeLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigPasscodeLayout)(self, _cmd);
    LNRefreshPlatterView(self, YES, YES);
}
static void LNPasscodeWindow(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigPasscodeWindow)(self, _cmd);
    LNRefreshPlatterView(self, YES, YES);
}
static void LNPasscodeHighlight(UIView *self, SEL _cmd, BOOL highlighted) {
    ((void (*)(id, SEL, BOOL))gOrigPasscodeHighlight)(self, _cmd, highlighted);
    if (!LNIsEnabled()) return;
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNGlassLayerKey);
    if (glass) {
        [glass setHighlightBoost:(highlighted ? 1.0 : 0.0) animated:!highlighted];
    }
    objc_setAssociatedObject(self, &kLNPasscodeHighlightKey, @(highlighted), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static IMP gOrigLightPasscodeLayout = NULL;
static IMP gOrigLightPasscodeWindow = NULL;
static IMP gOrigLightPasscodeHighlight = NULL;
static void LNLightPasscodeLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigLightPasscodeLayout)(self, _cmd);
    LNRefreshPlatterView(self, YES, YES);
}
static void LNLightPasscodeWindow(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigLightPasscodeWindow)(self, _cmd);
    LNRefreshPlatterView(self, YES, YES);
}
static void LNLightPasscodeHighlight(UIView *self, SEL _cmd, BOOL highlighted) {
    ((void (*)(id, SEL, BOOL))gOrigLightPasscodeHighlight)(self, _cmd, highlighted);
    if (!LNIsEnabled()) return;
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNGlassLayerKey);
    if (glass) {
        [glass setHighlightBoost:(highlighted ? 1.0 : 0.0) animated:!highlighted];
    }
}

// Notification List stacking & insertion bubble spring (M03)
static IMP gOrigListInsertAnim = NULL;
static IMP gOrigListLayoutLeading = NULL;
static void LNListInsertAnim(UIView *self, SEL _cmd, UIView *view) {
    ((void (*)(id, SEL, id))gOrigListInsertAnim)(self, _cmd, view);
    if (!LNIsEnabled()) return;
    LNPlayBubbleSpring(view);
    LNReconcileListStackShades(self);
}
static void LNListLayoutLeading(UIView *self, SEL _cmd, BOOL ifNecessary, BOOL hasShadow, BOOL isExisting) {
    ((void (*)(id, SEL, BOOL, BOOL, BOOL))gOrigListLayoutLeading)(self, _cmd, ifNecessary, hasShadow, isExisting);
    if (!LNIsEnabled()) return;
    LNNotificationShade *shade = LNShadeForContainer(self, YES);
    if (hasShadow) {
        [shade show:2];
    } else {
        [shade show:0];
    }
}

// Stack Dimming Overlay View -> delegates cleanly to LNNotificationShade instead of muddy black rectangles!
static IMP gOrigStackDimMoveSuperview = NULL;
static IMP gOrigStackDimLayout = NULL;
static IMP gOrigStackDimSetAlpha = NULL;
static IMP gOrigStackDimSetHidden = NULL;

static void LNSyncStackDimOverlay(UIView *overlay, CGFloat requestedAlpha, BOOL requestedHidden) {
    if (!overlay) return;
    UIView *container = LNAncestorOfClass(overlay, "NCNotificationListView") ?: overlay.superview;
    if (!LNIsEnabled()) {
        LNNotificationShade *shade = LNShadeForContainer(container, NO);
        if (shade) [shade remove];
        return;
    }
    objc_setAssociatedObject(overlay, &kLNShadeDimAlphaKey, @(requestedAlpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Keep the stock muddy overlay invisible while LNNotificationShade drives smooth front-card dimming
    if (gOrigStackDimSetAlpha) {
        ((void (*)(id, SEL, CGFloat))gOrigStackDimSetAlpha)(overlay, @selector(setAlpha:), 0.0);
    }
    if (gOrigStackDimSetHidden) {
        ((void (*)(id, SEL, BOOL))gOrigStackDimSetHidden)(overlay, @selector(setHidden:), YES);
    }

    if (container) {
        LNNotificationShade *shade = LNShadeForContainer(container, YES);
        if (requestedHidden || requestedAlpha <= 0.02) {
            [shade show:0];
        } else if (requestedAlpha >= 0.25) {
            [shade show:2];
        } else {
            [shade show:1];
        }
    }
}

static void LNStackDimMoveSuperview(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigStackDimMoveSuperview)(self, _cmd);
    if (!LNIsEnabled()) return;
    if (!self.superview) {
        return;
    }
    NSNumber *saved = objc_getAssociatedObject(self, &kLNShadeDimAlphaKey);
    LNSyncStackDimOverlay(self, saved ? [saved doubleValue] : self.alpha, self.hidden);
}

static void LNStackDimLayout(UIView *self, SEL _cmd) {
    ((void (*)(id, SEL))gOrigStackDimLayout)(self, _cmd);
    if (!LNIsEnabled()) return;
    NSNumber *saved = objc_getAssociatedObject(self, &kLNShadeDimAlphaKey);
    LNSyncStackDimOverlay(self, saved ? [saved doubleValue] : self.alpha, self.hidden);
}

static void LNStackDimSetAlpha(UIView *self, SEL _cmd, CGFloat alpha) {
    if (!LNIsEnabled()) {
        ((void (*)(id, SEL, CGFloat))gOrigStackDimSetAlpha)(self, _cmd, alpha);
        return;
    }
    LNSyncStackDimOverlay(self, alpha, self.hidden);
}

static void LNStackDimSetHidden(UIView *self, SEL _cmd, BOOL hidden) {
    if (!LNIsEnabled()) {
        ((void (*)(id, SEL, BOOL))gOrigStackDimSetHidden)(self, _cmd, hidden);
        return;
    }
    NSNumber *saved = objc_getAssociatedObject(self, &kLNShadeDimAlphaKey);
    LNSyncStackDimOverlay(self, saved ? [saved doubleValue] : 0.0, hidden);
}

// Stack Background Dimming View (keep clear so stacked rear cards stay crisp liquid glass)
static IMP gOrigBgDimSetAlpha = NULL;
static IMP gOrigBgDimSetHidden = NULL;
static void LNBgDimSetAlpha(UIView *self, SEL _cmd, CGFloat alpha) {
    if (LNIsEnabled()) {
        ((void (*)(id, SEL, CGFloat))gOrigBgDimSetAlpha)(self, _cmd, 0.0);
        return;
    }
    ((void (*)(id, SEL, CGFloat))gOrigBgDimSetAlpha)(self, _cmd, alpha);
}
static void LNBgDimSetHidden(UIView *self, SEL _cmd, BOOL hidden) {
    if (LNIsEnabled()) {
        ((void (*)(id, SEL, BOOL))gOrigBgDimSetHidden)(self, _cmd, YES);
        return;
    }
    ((void (*)(id, SEL, BOOL))gOrigBgDimSetHidden)(self, _cmd, hidden);
}

// Banner transition smooth spring fade (BNBannerTransitionAnimator)
static IMP gOrigBannerActions = NULL;
static void LNBannerActions(id self, SEL _cmd, id transitionContext) {
    ((void (*)(id, SEL, id))gOrigBannerActions)(self, _cmd, transitionContext);
    if (!LNIsEnabled() || !transitionContext) return;
    const BOOL presenting = LNReadBoolProperty(self, "isPresenting");
    SEL viewKeySel = sel_registerName("viewForKey:");
    if (![transitionContext respondsToSelector:viewKeySel]) return;
    UIView *bannerView = ((id (*)(id, SEL, id))objc_msgSend)(
        transitionContext,
        viewKeySel,
        presenting ? UITransitionContextToViewKey : UITransitionContextFromViewKey
    );
    if (![bannerView isKindOfClass:UIView.class]) return;
    if (presenting) {
        LNPlayBubbleSpring(bannerView);
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @(0.0);
        fade.toValue = @(1.0);
        fade.duration = 0.20;
        [bannerView.layer addAnimation:fade forKey:@"LGBanner.fade"];
    }
}

static void LNMatSetHidden(UIView *self, SEL _cmd, BOOL hidden) {
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNPlatterGlassKey);
    if (glass) {
        objc_setAssociatedObject(self, &kLNPlatterWantsHiddenKey, @(hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (gOrigMatSetHidden) ((void (*)(id, SEL, BOOL))gOrigMatSetHidden)(self, _cmd, YES);
        LNSyncPlatterGlassFromMaterial(self, glass);
        return;
    }
    if (gOrigMatSetHidden) ((void (*)(id, SEL, BOOL))gOrigMatSetHidden)(self, _cmd, hidden);
}

static void LNMatSetAlpha(UIView *self, SEL _cmd, CGFloat alpha) {
    if (gOrigMatSetAlpha) ((void (*)(id, SEL, CGFloat))gOrigMatSetAlpha)(self, _cmd, alpha);
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNPlatterGlassKey);
    if (glass) LNSyncPlatterGlassFromMaterial(self, glass);
}

static void LNMatSetFrame(UIView *self, SEL _cmd, CGRect frame) {
    if (gOrigMatSetFrame) ((void (*)(id, SEL, CGRect))gOrigMatSetFrame)(self, _cmd, frame);
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNPlatterGlassKey);
    if (glass) LNSyncPlatterGlassFromMaterial(self, glass);
}

static void LNMatSetBounds(UIView *self, SEL _cmd, CGRect bounds) {
    if (gOrigMatSetBounds) ((void (*)(id, SEL, CGRect))gOrigMatSetBounds)(self, _cmd, bounds);
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNPlatterGlassKey);
    if (glass) LNSyncPlatterGlassFromMaterial(self, glass);
}

static void LNMatSetCenter(UIView *self, SEL _cmd, CGPoint center) {
    if (gOrigMatSetCenter) ((void (*)(id, SEL, CGPoint))gOrigMatSetCenter)(self, _cmd, center);
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNPlatterGlassKey);
    if (glass) LNSyncPlatterGlassFromMaterial(self, glass);
}

static void LNMatSetTransform(UIView *self, SEL _cmd, CGAffineTransform transform) {
    if (gOrigMatSetTransform) ((void (*)(id, SEL, CGAffineTransform))gOrigMatSetTransform)(self, _cmd, transform);
    LNCompositorGlassLayer *glass = objc_getAssociatedObject(self, &kLNPlatterGlassKey);
    if (glass) LNSyncPlatterGlassFromMaterial(self, glass);
}

// MARK: - Hook Installer & Window Scanner

static void LNInstallAllHooks(void) {
    Class matCls = LNMaterialViewClass();
    LNSwizzleMethod(matCls, @selector(setHidden:), (IMP)LNMatSetHidden, &gOrigMatSetHidden);
    LNSwizzleMethod(matCls, @selector(setAlpha:), (IMP)LNMatSetAlpha, &gOrigMatSetAlpha);
    LNSwizzleMethod(matCls, @selector(setFrame:), (IMP)LNMatSetFrame, &gOrigMatSetFrame);
    LNSwizzleMethod(matCls, @selector(setBounds:), (IMP)LNMatSetBounds, &gOrigMatSetBounds);
    LNSwizzleMethod(matCls, @selector(setCenter:), (IMP)LNMatSetCenter, &gOrigMatSetCenter);
    LNSwizzleMethod(matCls, @selector(setTransform:), (IMP)LNMatSetTransform, &gOrigMatSetTransform);

    Class shortLook = NSClassFromString(@"NCNotificationShortLookView");
    LNSwizzleMethod(shortLook, @selector(layoutSubviews), (IMP)LNShortLookLayout, &gOrigShortLookLayout);
    LNSwizzleMethod(shortLook, @selector(didMoveToWindow), (IMP)LNShortLookWindow, &gOrigShortLookWindow);
    LNSwizzleMethod(shortLook, @selector(traitCollectionDidChange:), (IMP)LNShortLookTraits, &gOrigShortLookTraits);

    LNSwizzleMethod(NSClassFromString(@"NCNotificationLongLookView"), @selector(layoutSubviews), (IMP)LNLongLookLayout, &gOrigLongLookLayout);
    LNSwizzleMethod(NSClassFromString(@"NCNotificationListSupplementaryHostingView"), @selector(layoutSubviews), (IMP)LNSuppHostLayout, &gOrigSuppHostLayout);
    LNSwizzleMethod(NSClassFromString(@"NCNotificationSummaryPlatterView"), @selector(layoutSubviews), (IMP)LNSummaryLayout, &gOrigSummaryLayout);
    LNSwizzleMethod(NSClassFromString(@"NCNotificationSummaryPlatterContainingView"), @selector(layoutSubviews), (IMP)LNSummaryContLayout, &gOrigSummaryContLayout);
    LNSwizzleMethod(NSClassFromString(@"NCDigestSummaryPlatterView"), @selector(layoutSubviews), (IMP)LNDigestLayout, &gOrigDigestLayout);

    LNSwizzleMethod(NSClassFromString(@"NCToggleControl"), @selector(layoutSubviews), (IMP)LNToggleLayout, &gOrigToggleLayout);
    LNSwizzleMethod(NSClassFromString(@"NCClickInteractionPresentedControl"), @selector(layoutSubviews), (IMP)LNClickControlLayout, &gOrigClickControlLayout);
    LNSwizzleMethod(NSClassFromString(@"NCSymbolButton"), @selector(layoutSubviews), (IMP)LNSymbolBtnLayout, &gOrigSymbolBtnLayout);
    LNSwizzleMethod(NSClassFromString(@"PLPlatterActionButton"), @selector(layoutSubviews), (IMP)LNPlatterActionLayout, &gOrigPlatterActionLayout);

    Class quickCls = NSClassFromString(@"CSQuickActionsButton");
    LNSwizzleMethod(quickCls, @selector(layoutSubviews), (IMP)LNQuickActionLayout, &gOrigQuickActionLayout);
    LNSwizzleMethod(quickCls, sel_registerName("_animateEffectUpdateWithProgress:ended:"), (IMP)LNQuickActionEffect, &gOrigQuickActionEffect);

    LNSwizzleMethod(NSClassFromString(@"CSMediaControlsViewController"), @selector(viewDidLayoutSubviews), (IMP)LNMediaVCLayout, &gOrigMediaVCLayout);

    Class passCls = NSClassFromString(@"SBPasscodeNumberPadButton");
    LNSwizzleMethod(passCls, @selector(layoutSubviews), (IMP)LNPasscodeLayout, &gOrigPasscodeLayout);
    LNSwizzleMethod(passCls, @selector(didMoveToWindow), (IMP)LNPasscodeWindow, &gOrigPasscodeWindow);
    LNSwizzleMethod(passCls, @selector(setHighlighted:), (IMP)LNPasscodeHighlight, &gOrigPasscodeHighlight);

    Class lightPassCls = NSClassFromString(@"SBLightPasscodeNumberPadButton");
    LNSwizzleMethod(lightPassCls, @selector(layoutSubviews), (IMP)LNLightPasscodeLayout, &gOrigLightPasscodeLayout);
    LNSwizzleMethod(lightPassCls, @selector(didMoveToWindow), (IMP)LNLightPasscodeWindow, &gOrigLightPasscodeWindow);
    LNSwizzleMethod(lightPassCls, @selector(setHighlighted:), (IMP)LNLightPasscodeHighlight, &gOrigLightPasscodeHighlight);

    Class listCls = NSClassFromString(@"NCNotificationListView");
    LNSwizzleMethod(listCls, sel_registerName("_performInsertionAnimationForView:"), (IMP)LNListInsertAnim, &gOrigListInsertAnim);
    LNSwizzleMethod(listCls, sel_registerName("_layoutLeadingViewForGroupingLayoutIfNecessary:hasShadow:isExistingView:"), (IMP)LNListLayoutLeading, &gOrigListLayoutLeading);

    Class dimOvCls = NSClassFromString(@"NCNotificationListStackDimmingOverlayView");
    LNSwizzleMethod(dimOvCls, @selector(didMoveToSuperview), (IMP)LNStackDimMoveSuperview, &gOrigStackDimMoveSuperview);
    LNSwizzleMethod(dimOvCls, @selector(layoutSubviews), (IMP)LNStackDimLayout, &gOrigStackDimLayout);
    LNSwizzleMethod(dimOvCls, @selector(setAlpha:), (IMP)LNStackDimSetAlpha, &gOrigStackDimSetAlpha);
    LNSwizzleMethod(dimOvCls, @selector(setHidden:), (IMP)LNStackDimSetHidden, &gOrigStackDimSetHidden);

    Class dimBgCls = NSClassFromString(@"NCNotificationListStackBackgroundDimmingView");
    LNSwizzleMethod(dimBgCls, @selector(setAlpha:), (IMP)LNBgDimSetAlpha, &gOrigBgDimSetAlpha);
    LNSwizzleMethod(dimBgCls, @selector(setHidden:), (IMP)LNBgDimSetHidden, &gOrigBgDimSetHidden);

    Class bannerCls = NSClassFromString(@"BNBannerTransitionAnimator");
    LNSwizzleMethod(bannerCls, sel_registerName("actionsForTransition:"), (IMP)LNBannerActions, &gOrigBannerActions);
}

static void LNScanSubtree(UIView *view, NSUInteger *budget) {
    if (!view || !*budget) return;
    --(*budget);
    if (LNIsViewClass(view, "NCNotificationShortLookView") ||
        LNIsViewClass(view, "NCNotificationLongLookView") ||
        LNIsViewClass(view, "NCNotificationSummaryPlatterView") ||
        LNIsViewClass(view, "NCDigestSummaryPlatterView")) {
        LNRefreshPlatterView(view, NO, NO);
    } else if (LNIsViewClass(view, "CSQuickActionsButton") ||
               LNIsViewClass(view, "NCToggleControl") ||
               LNIsViewClass(view, "NCSymbolButton") ||
               LNIsViewClass(view, "PLPlatterActionButton")) {
        LNRefreshPlatterView(view, YES, NO);
    } else if (LNIsViewClass(view, "SBPasscodeNumberPadButton") ||
               LNIsViewClass(view, "SBLightPasscodeNumberPadButton")) {
        LNRefreshPlatterView(view, YES, YES);
    }
    for (UIView *child in view.subviews) {
        LNScanSubtree(child, budget);
    }
}

static void LNScanAllWindows(void) {
    NSUInteger budget = 10000;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *win in ((UIWindowScene *)scene).windows) {
            LNScanSubtree(win, &budget);
        }
    }
}

static void LNQueueGlobalRefresh(BOOL reloadPrefs) {
    static std::atomic<unsigned> pending{0u};
    if (reloadPrefs) {
        LNReloadPreferences();
        (void)LNReadBackboardReadyState(YES);
    }
    if (pending.fetch_or(1u, std::memory_order_acq_rel)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        pending.store(0u, std::memory_order_release);
        for (UIView *host in LNTrackedHosts().allObjects) {
            if (!LNIsEnabled()) {
                LNDetachGlassFromHost(host, LNFindMaterialView(host));
            } else {
                const BOOL isPass = LNIsViewClass(host, "SBPasscodeNumberPadButton") ||
                                    LNIsViewClass(host, "SBLightPasscodeNumberPadButton");
                const BOOL isCompact = isPass || LNIsViewClass(host, "CSQuickActionsButton") ||
                                       LNIsViewClass(host, "NCToggleControl") ||
                                       LNIsViewClass(host, "NCSymbolButton") ||
                                       LNIsViewClass(host, "PLPlatterActionButton");
                LNRefreshPlatterView(host, isCompact, isPass);
            }
        }
        for (UIView *list in LNTrackedLists().allObjects) {
            LNReconcileListStackShades(list);
        }
        if (LNIsEnabled()) {
            LNScanAllWindows();
        }
    });
}

static void LNNotifyPrefsCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef info) {
    (void)c; (void)o; (void)n; (void)obj; (void)info;
    LNQueueGlobalRefresh(YES);
}

static void LNNotifyLifecycleCallback(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef info) {
    (void)c; (void)o; (void)n; (void)obj; (void)info;
    LNQueueGlobalRefresh(NO);
}

__attribute__((constructor)) static void LNNotificationInit(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if ([NSThread isMainThread]) LNInstallAllHooks();
        dispatch_async(dispatch_get_main_queue(), ^{
            LNInstallAllHooks();
            __block id bundleObs = nil;
            bundleObs = [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification
                                                                        object:nil
                                                                         queue:nil
                                                                    usingBlock:^(__unused NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    LNInstallAllHooks();
                });
            }];
            (void)bundleObs;

            CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
            CFNotificationCenterAddObserver(center, NULL, LNNotifyPrefsCallback, CFSTR(LN_PREFS_CHANGED_NOTIFY), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center, NULL, LNNotifyPrefsCallback, CFSTR("com.ning.ios2627anims/changed"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center, NULL, LNNotifyPrefsCallback, CFSTR("com.ning.ios2627anims/PrefsChanged"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center, NULL, LNNotifyPrefsCallback, CFSTR(LN_BACKBOARD_READY_NOTIFY), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center, NULL, LNNotifyPrefsCallback, CFSTR(LN_UI_READY_STATE), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(center, NULL, LNNotifyLifecycleCallback, CFSTR("com.apple.springboard.lockstate"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);

            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                            object:nil
                                                             queue:nil
                                                        usingBlock:^(__unused NSNotification *note) {
                LNQueueGlobalRefresh(NO);
            }];

            LNReloadPreferences();
            (void)LNReadBackboardReadyState(YES);
            if (LNIsEnabled()) {
                LNScanAllWindows();
            }
        });
    });
}
