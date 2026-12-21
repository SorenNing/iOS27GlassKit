// Copyright (c) Ning. Independent iOS 17 SystemAperture integration host for iOS 27.3 Dynamic Flashlight.
#import "LF27Integration.h"
#import "LF27RuntimeABI.hpp"
#include "LF27StatePolicy.hpp"
#import "../frontend/LF27PanelController.h"
#import "../backend/LF27TorchBridge.h"
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#include <dlfcn.h>
#include <pthread.h>
#include <cmath>
#include <cstdio>
#include <cstring>

using namespace LF27ABI;

@protocol LF27PrivateInitializers
- (instancetype)initWithIdentifier:(id)identifier contentProvider:(id)provider;
- (instancetype)initWithClientIdentifier:(NSString *)clientIdentifier elementIdentifier:(NSString *)elementIdentifier;
- (instancetype)initWithURL:(NSURL *)url;
@end

// Conforming SAElementIdentifying identifier passed to SBSystemApertureProvidedContentElement.
@interface LF27ElementIdentifier : NSObject <NSCopying>
@property(nonatomic,copy,readonly) NSString *clientIdentifier;
@property(nonatomic,copy,readonly) NSString *elementIdentifier;
- (instancetype)initWithClientIdentifier:(NSString *)clientIdentifier elementIdentifier:(NSString *)elementIdentifier;
@end

@implementation LF27ElementIdentifier
+ (void)initialize {
    if (self == [LF27ElementIdentifier class]) {
        Protocol *p = NSProtocolFromString(@"SAElementIdentifying");
        if (p) class_addProtocol(self, p);
    }
}
- (instancetype)initWithClientIdentifier:(NSString *)clientIdentifier elementIdentifier:(NSString *)elementIdentifier {
    if ((self = [super init])) {
        _clientIdentifier = [clientIdentifier copy] ?: @"com.apple.springboard";
        _elementIdentifier = [elementIdentifier copy] ?: @"com.ning.liquidflashlight27.activity";
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { (void)zone; return self; }
- (BOOL)isEqual:(id)other {
    if (self == other) return YES;
    if (!other) return NO;
    id c = get(other, "clientIdentifier");
    id e = get(other, "elementIdentifier");
    return [c isKindOfClass:NSString.class] && [e isKindOfClass:NSString.class] &&
        [_clientIdentifier isEqualToString:c] && [_elementIdentifier isEqualToString:e];
}
- (NSUInteger)hash { return _clientIdentifier.hash ^ _elementIdentifier.hash; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<LF27ElementIdentifier %@/%@>", _clientIdentifier, _elementIdentifier];
}
@end

@class LF27ActivityManager;

@interface LF27ElementState : NSObject
@property(nonatomic,weak) id element;
@property(nonatomic,weak) LF27ActivityManager *manager;
@property(nonatomic,strong) LF27PanelController *panel;
@property(nonatomic,strong) id leading;
@property(nonatomic,strong) id minimal;
@property(nonatomic,copy) NSString *lastCAState;
@property(nonatomic,weak) id activityHost;
@property(nonatomic,weak) id gestureHandler;
@property(nonatomic,weak) UIView *container;
@property(nonatomic,strong) id alertAssertion;
@property(nonatomic) BOOL settingLayout;
@property(nonatomic) BOOL observesPanel;
@property(nonatomic) BOOL hostSuppressed;
@property(nonatomic) long long currentLayoutMode;
@property(nonatomic) BOOL expandedViaPreferredMode;
@property(nonatomic) BOOL dismissRequested;
@property(nonatomic) CFAbsoluteTime expandedAtTime;
@property(nonatomic) BOOL transitioning;
@property(nonatomic) NSUInteger transitionToken;
@property(nonatomic) NSUInteger outsideDismissToken;
@property(nonatomic) CGSize lastPreferredSize;
@property(nonatomic) CFAbsoluteTime lastOutsetInvalidateTime;
@property(nonatomic) CGRect lastShadowBounds;
@property(nonatomic) BOOL lastSensorShadowVisible;
@property(nonatomic) BOOL lastSensorShadowLandscape;
@property(nonatomic) BOOL sensorShadowQueried;
@property(nonatomic,weak) UIView *cachedLeadingView;
@property(nonatomic,weak) UIView *cachedMinimalView;
@property(nonatomic) CFAbsoluteTime lastExpandTapTime;
@property(nonatomic) BOOL sensorHostResolved;
@property(nonatomic,weak) id sensorHost;
@property(nonatomic,weak) id sensorProvider;
@property(nonatomic) SEL sensorRegionSel;
@property(nonatomic) BOOL sensorRegionReverse;
@property(nonatomic) BOOL sensorShadowVisibleSupported;
@property(nonatomic) BOOL sensorShadowOpacitySupported;
@property(nonatomic) BOOL edgeOutsetsChecked;
@property(nonatomic) BOOL edgeOutsetsSupported;
- (void)dismissExpanded:(NSString *)reason;
- (void)applyTransitionLayoutInContainer:(UIView *)container targetSize:(CGSize)size expanding:(BOOL)expanding;
- (void)cancelSystemResizeGesture;
- (void)expandFromUserTap;
- (void)alertWithUserEscalation:(BOOL)fromUserTap;
- (void)alert;
- (void)layoutInContainer:(UIView *)container;
- (void)tap:(UITapGestureRecognizer *)tap;
@end

@interface LF27ActivityManager : NSObject <LF27PanelControllerDelegate> {
    LF27Policy::LastOnState _lastOn;
    LF27Policy::Recovery _recovery;
}
@property(nonatomic,strong) NSTimer *persistenceTimer;
@property(atomic) BOOL coveragePublished;
@property(nonatomic) BOOL backendWasBound;
@property(nonatomic) CFAbsoluteTime powerOnDeadline;
@property(nonatomic,strong) NSBundle *bundle;
@property(nonatomic,strong) id torch;
@property(nonatomic,strong) id observedFlashlight;
@property(nonatomic,strong) id registration;
@property(nonatomic,strong) id element;
@property(nonatomic,strong) LF27ElementState *state;
@property(nonatomic,weak) id stockManager;
@property(nonatomic) BOOL stockPreempted;
@property(nonatomic) BOOL started;
@property(nonatomic) BOOL refreshing;
@property(nonatomic) BOOL pendingRefresh;
@property(nonatomic) BOOL wasOn;
@property(nonatomic) BOOL observingHardware;
@property(nonatomic) BOOL writesEnabled;
@property(nonatomic) BOOL terminating;
@property(nonatomic) BOOL presentationSuppressed;
@property(nonatomic) BOOL applyingPanelWrite;
@property(nonatomic) BOOL pendingHWFlush;
@property(nonatomic) double pendingHWIntensity;
@property(nonatomic) double pendingHWWidth;
@property(nonatomic) double lastHWIntensity;
@property(nonatomic) double lastHWWidth;
@property(nonatomic) CFAbsoluteTime lastHWWriteTime;
@property(nonatomic) CFAbsoluteTime suppressHardwareRefreshUntil;
@property(nonatomic) CFAbsoluteTime lastAlertResetTime;
@property(nonatomic) CFAbsoluteTime lastDragCaptureTime;
@property(nonatomic) double width;
@property(nonatomic) double savedIntensity;
@property(nonatomic) unsigned retries;
@property(nonatomic) BOOL pendingAsyncReadFollowup;
- (void)start;
- (void)startFromUserAction;
- (id)ensureHardwareBound;
- (void)refresh;
- (void)requestRefresh;
- (void)stop;
- (void)suppressStockIfReplaced;
- (void)restoreStockActivityIfNeeded;
- (bool)readBrightness:(double *)value;
- (bool)setBrightness:(double)value;
- (void)applyHardwareIntensity:(double)intensity width:(double)width;
- (void)enqueueAsyncHardwareIntensity:(double)intensity width:(double)width;
- (void)dropElement:(NSString *)reason;
- (void)captureTorchState;
- (void)flushTorchState;
- (void)flushTorchStateAsync;
- (void)policyEnvironmentChanged;
- (void)disableCoverage;
@end

typedef void (*LF27HookMsgFn)(Class, SEL, IMP, IMP *);

static LF27ActivityManager *gManager;
static Class gElementClass;
static Class gElementBase;
static char gStateKey, gHardwareKVO, gPanelKVO;
static void (*gOriginalSetLevel)(id, SEL, float);
static void (*gOriginalStockLevel)(id, SEL, unsigned long long);
static double (*gOriginalContainerDescCornerRadius)(id, SEL);
static id (*gOriginalCustomTransitionSettings)(id, SEL);
static id (*gOriginalPopToCustomTransitionSettings)(id, SEL);
static id (*gOriginalCompactTransitionSettings)(id, SEL);
static bool (*gOriginalAVCShouldReceiveTouch)(id, SEL, id, id);
static bool (*gOriginalAVCShouldBegin)(id, SEL, id);
static bool (*gOriginalAVCSimultaneous)(id, SEL, id, id);
static bool (*gOriginalAVCCollapse)(id, SEL);
static void (*gOriginalAVCHandleResizePan)(id, SEL, id);
static void (*gOriginalAVCHandleContainerResizeGesture)(id, SEL, id);
static void (*gOriginalAVCHandleContainerDefaultPressGesture)(id, SEL, id);
static void (*gOriginalAVCHandleInteractionLongPress)(id, SEL, id);
static bool (*gOriginalAVCHandleContainerTapAction)(id, SEL, id);
static bool (*gOriginalEVCHandleTap)(id, SEL, id);
static bool (*gOriginalEVCSuperHandleTap)(id, SEL, id);
static bool (*gOriginalEVCHandleElementTap)(id, SEL, id);
static void (*gOriginalEVCInsertSnapshotView)(id, SEL, id);
static id (*gOriginalElementViewHitTest)(id, SEL, CGPoint, id);
static id (*gOriginalContainerViewHitTest)(id, SEL, CGPoint, id);
static void (*gOriginalContainerSetHitTestingEnabled)(id, SEL, bool);
static id (*gOriginalApertureWindowHitTest)(id, SEL, CGPoint, id);
static void (*gOriginalAppSendEvent)(id, SEL, id);
static id (*gOriginalAVCPropertyUpdateBlocks)(id, SEL, id, id, id, id, bool, __autoreleasing id *, __autoreleasing id *);
static __weak UITouch *gDirectTouch;
static bool gDirectTouchForwardedBegan;
static dispatch_queue_t gBgQueue;
static dispatch_queue_t gHWFallbackQueue;
static __weak id gCachedApertureController;
static __weak dispatch_queue_t gCachedTorchQueue;
static pthread_mutex_t gHWStateMutex = PTHREAD_MUTEX_INITIALIZER;
static bool gHWWorkerActive;
static bool gHWWorkerScheduled;
static bool gHWPendingValid;
static bool gHWPendingNeedBeam;
static double gHWPendingIntensity;
static double gHWPendingWidth;
static double gHWLastCommittedWidth = -1.0;
static double gHWLastCommittedIntensity = -1.0;
static CFAbsoluteTime gHWLastDispatchTime;
static uint64_t gHWGeneration;
static bool gDescHasBounds;
static bool gPropHookInstalled;
static bool gInStockLevel;
static bool gHWAsyncSetterSupported;
static bool gLF27ElementActive;
static bool gLF27ExpandedActive;
static int gLF27SpringWindowMode;
static CFAbsoluteTime gLF27SpringWindowUntil;
static id gLF27ExpandTransitionSettings;
static id gLF27CollapseTransitionSettings;
static id gLF27ExpandGeomBehavior;
static id gLF27ExpandCornerBehavior;
static id gLF27CollapseBehavior;
static unsigned long long gLF27PropSpringHits;
static unsigned long long gLF27SettingsSpringHits;
static unsigned long long gLF27CornerRadiusHits;
static unsigned long long gLF27PanBegins;
static unsigned long long gLF27OutsideDismisses;
static unsigned long long gLF27TapExpandHits;
static unsigned long long gLF27LandscapeLayoutHits;
static unsigned long long gLF27WindowHitPasses;
static unsigned long long gLF27ContainerHitPasses;
static unsigned long long gLF27HitTestForces;
static unsigned long long gLF27SendEventBeganInside;
static unsigned long long gLF27PanReenables;
static unsigned long long gLF27DirectTouchFallbacks;
static unsigned long long gLF27CrossWindowCaptures;
static unsigned long long gLF27RefreshHits;
static unsigned long long gLF27ExpandHits;
static CFAbsoluteTime gLF27LastExpandDiagTime;
static Ivar gIvarAVCResizePan;
static Ivar gIvarAVCLongPress;

// Cached hot-path selectors (zero per-frame method_copyReturnType heap allocations).
static SEL gSelDescIdentity;
static SEL gSelDescBounds;
static SEL gSelElementIdentifier;
static SEL gSelInterfaceElementProperty;
static SEL gSelViewProvider;
static SEL gSelIsValid;
static SEL gSelIsSuppressed;
static SEL gSelCancelResize;
static SEL gSelLeadingView;
static SEL gSelResetAlertTimer;
static SEL gSelLayoutHost;
static SEL gSelOutsetsDidInvalidate;
static SEL gSelLayoutModeDidInvalidate;
static SEL gSelEdgeOutsetsForSize;
static SEL gSelSetFlashlightLevel;
static SEL gSelIsAvailable;
static SEL gSelIsOverheated;
static SEL gSelTorchLevel;
static SEL gSelHWFlashlightLevel;
static SEL gSelHWSetFlashlightLevel;
static SEL gSelSetCAState;
static SEL gSelNoRetarget;
static SEL gSelDecompGeom;
static SEL gSelSensorShadowVisible;
static SEL gSelSensorShadowOpacity;
static SEL gSelMinimalView;
static SEL gSelElement;
static SEL gSelElementViewProvider;
static SEL gSelAssociatedInterfaceElementID;
static SEL gSelInterfaceElementID;
static SEL gSelContainerWithInterfaceElementID;
static SEL gSelElementForContainerView;
static SEL gSelElementViewController;
static SEL gSelSetPreferredLayoutModeReason;
static SEL gSelExpandFromUserAction;
static SEL gSelSetHitTestingEnabled;
static SEL gSelSetAllowsHitTesting;
static SEL gSelSetHitTestsAsOpaque;
static SEL gSelRank;
static bool gUIViewSupportsNoRetarget;
static bool gUIViewSupportsDecompGeom;
static Class gCAPortalLayerClass;
static Class gContainerViewClass;
static Ivar gIvarTorchFlashlight;
static Class gHWFlashlightClass;

// iOS 27.3 customLayout == 4 (TallRect) continuous corner radius (214/3 ~= 71.33pt vs iOS 17 default 44pt)
// and calibrated elastic pop-out spring parameters (damping 0.62 -> ~8.4% single crisp overshoot & smooth settle).
static constexpr double kLF27TallRectCornerRadius = 214.0 / 3.0;
static constexpr double kLF27PopExpandResponse = 0.44;
static constexpr double kLF27PopExpandDamping = 0.62;
static constexpr double kLF27PopExpandCornerResponse = 0.40;
static constexpr double kLF27PopExpandCornerDamping = 0.76;
static constexpr double kLF27CollapseResponse = 0.34;
static constexpr double kLF27CollapseDamping = 0.88;
static NSString * const kLF27ElementID = @"com.ning.liquidflashlight27.activity";

// Forward declarations for all static helpers (ISO C99/C++ strict order).
static dispatch_queue_t LF27BackgroundQueue(void);
static dispatch_queue_t LF27HWQueue(void);
static void LF27CancelPendingHWWrites(void);
static void LF27InitHotSelectors(void);
static void LF27WriteDiag(NSString *stage, NSString *detail, NSDictionary *extra);
static void LF27RecordException(NSString *stage, NSException *e);
static id LF27MakeIdentifier(void);
static bool LF27IsOurElementIdentityFast(id ident);
static bool LF27IsOurExpandedPanelActive(void);
static void LF27ArmSpringWindow(int mode);
static bool LF27IsSpringWindowActive(int expectedMode);
static void LF27ConfigureFluidBehavior(id behavior, double response, double damping);
static id LF27MakeFluidBehavior(double response, double damping);
static id LF27BuildTransitionSettings(id stockSettings, double geomResponse, double geomDamping, double cornerResponse, double cornerDamping);
static id LF27SettingsCustomTransition(id self, SEL cmd);
static id LF27SettingsPopToCustomTransition(id self, SEL cmd);
static id LF27SettingsCompactTransition(id self, SEL cmd);
static bool LF27IsOurAnimatedTarget(id object, id desc);
static id LF27AVCPropertyUpdateBlocks(id self, SEL cmd, id propIdentity, id object, id desc, id transitionDesc, bool forceSingle, __autoreleasing id *outBehaviors, __autoreleasing id *outDescriptions);
static bool LF27IsBlockableSystemGesture(id avc, id gesture, UIView *panelView);
static bool LF27PointInViewBounds(CGPoint pt, UIView *view, CGFloat pad);
static bool LF27TouchInsideView(UITouch *t, UIView *view, CGFloat pad);
static bool LF27GestureInsideView(UIGestureRecognizer *gr, UIView *view, CGFloat pad);
static double LF27TallRectRadiusForSize(CGSize size);
static double LF27ContainerDescCornerRadius(id self, SEL cmd);
static bool LF27AVCShouldReceiveTouch(id self, SEL cmd, id gesture, id touch);
static bool LF27AVCShouldBegin(id self, SEL cmd, id gesture);
static bool LF27AVCSimultaneous(id self, SEL cmd, id gestureA, id gestureB);
static bool LF27AVCCollapse(id self, SEL cmd);
static bool LF27CancelSystemGestureInsideExpandedPanel(id gesture);
static void LF27AVCHandleResizePan(id self, SEL cmd, id gesture);
static void LF27AVCHandleContainerResizeGesture(id self, SEL cmd, id gesture);
static void LF27AVCHandleContainerDefaultPressGesture(id self, SEL cmd, id gesture);
static void LF27AVCHandleInteractionLongPress(id self, SEL cmd, id gesture);
static bool LF27IsOurElementViewController(id vc);
static bool LF27IsOurContainerTapAction(id avc, id action);
static bool LF27AVCHandleContainerTapAction(id self, SEL cmd, id action);
static bool LF27EVCHandleTap(id self, SEL cmd, id gesture);
static bool LF27EVCSuperHandleTap(id self, SEL cmd, id gesture);
static bool LF27EVCHandleElementTap(id self, SEL cmd, id gesture);
static void LF27EVCInsertSnapshotView(id self, SEL cmd, id snapshotView);
static UIView *LF27FindApertureContainer(UIView *view);
static void LF27EnsureExpandedInteractionReady(UIView *container, UIView *panel);
static bool LF27IsLandscapeContainer(UIView *container, UIView *apertureContainer);
static CGPoint LF27VisibleCenterInContainer(UIView *container, CGSize fallbackSize, CGSize desiredSize, BOOL allowFallbackSize);
static id LF27ElementViewHitTest(id self, SEL cmd, CGPoint point, id event);
static id LF27ContainerViewHitTest(id self, SEL cmd, CGPoint point, id event);
static void LF27ContainerSetHitTestingEnabled(id self, SEL cmd, bool enabled);
static id LF27ApertureWindowHitTest(id self, SEL cmd, CGPoint point, id event);
static void LF27ClearDirectTouch(void);
static CGPoint LF27TouchPointInView(UITouch *touch, UIView *view);
static void LF27AppSendEvent(id self, SEL cmd, id event);
static bool LF27ShouldSuppressHardwareEcho(void);
static LF27HookMsgFn LF27TryHookMsgLib(const char *path);
static LF27HookMsgFn LF27FindHookMessageEx(void);
static bool LF27HookObjCMethod(Class cls, SEL sel, IMP replacement, IMP *outOriginal);
static void LF27HardwareSetter(id self, SEL cmd, float level);
static void LF27StockLevel(id self, SEL cmd, unsigned long long level);
static bool LF27BrightnessSet(double value, void *context);
static bool LF27BrightnessRead(double *value, void *context);
static bool LF27CreateElementClass(NSString **outError);
static bool LF27InstallHooks(NSString **outError);
static LF27ElementState *LF27State(id element);
static void LF27Layout(id element, UIView *container);
static void LF27AlertInvalidate(LF27ElementState *state, NSString *reason);
static bool LF27ActiveRegistration(void);
static id LF27MainWindowScene(void);
static id LF27ApertureController(void);
static id LF27CAProvider(NSBundle *bundle, NSString *name);
static void LF27UpdateCA(id provider, NSString *state);
static bool LF27ElementSuppressed(id element);
static bool LF27ReadSavedState(LF27Policy::TorchState *out);
static bool LF27WriteSavedState(LF27Policy::TorchState value);
static bool LF27Number(id value, double *out);
static bool LF27CanShowLocked(id self, SEL cmd);
static bool LF27SuppressCoversheet(id self, SEL cmd);
static bool LF27FixedOrientation(id self, SEL cmd);
static bool LF27SuppressApp(id self, SEL cmd, NSString *bundle);
static void LF27SetSuppressed(id self, SEL cmd, bool suppressed);
static id LF27ActivityHost(id self, SEL cmd);
static void LF27SetActivityHost(id self, SEL cmd, id host);
static id LF27GestureHost(id self, SEL cmd);
static void LF27SetGestureHost(id self, SEL cmd, id host);
static bool LF27HasActivity(id self, SEL cmd);
static id LF27CustomView(id self, SEL cmd);
static id LF27ClientIdentifier(id self, SEL cmd);
static long long LF27CustomLayout(id self, SEL cmd);
static long long LF27LayoutOptions(id self, SEL cmd);
static bool LF27InhibitGesture(id self, SEL cmd);
static void LF27SetLayoutMode(id self, SEL cmd, long long mode, long long reason);
static void LF27DidLayout(id self, SEL cmd, UIView *container);
static void LF27WillTransition(id self, SEL cmd, CGSize size, UIView *container, id coordinator);
static NSDirectionalEdgeInsets LF27Outsets(id self, SEL cmd, long long mode, NSDirectionalEdgeInsets suggested, NSDirectionalEdgeInsets maximum);
static bool LF27Concentric(id self, SEL cmd, id view, long long mode);
static void LF27BackendChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info);

static CFStringRef const gStateDomain = CFSTR("com.ning.liquidflashlight27.integration");

static dispatch_queue_t LF27BackgroundQueue(void) {
    static dispatch_once_t qOnce;
    dispatch_once(&qOnce, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        gBgQueue = dispatch_queue_create("com.ning.liquidflashlight27.bg", attr);
    });
    return gBgQueue;
}

static dispatch_queue_t LF27HWQueue(void) {
    static dispatch_once_t hwOnce;
    dispatch_once(&hwOnce, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        gHWFallbackQueue = dispatch_queue_create("com.ning.liquidflashlight27.hw", attr);
    });
    return gHWFallbackQueue;
}

static void LF27CancelPendingHWWrites(void) {
    pthread_mutex_lock(&gHWStateMutex);
    ++gHWGeneration;
    gHWPendingValid = false;
    gHWPendingNeedBeam = false;
    gHWWorkerScheduled = false;
    gHWLastCommittedWidth = -1.0;
    gHWLastCommittedIntensity = -1.0;
    gHWLastDispatchTime = 0.0;
    pthread_mutex_unlock(&gHWStateMutex);
}

static void LF27InitHotSelectors(void) {
    static dispatch_once_t selOnce;
    dispatch_once(&selOnce, ^{
        gSelDescIdentity = sel_registerName("associatedSystemApertureElementIdentity");
        gSelDescBounds = sel_registerName("bounds");
        gSelElementIdentifier = sel_registerName("elementIdentifier");
        gSelInterfaceElementProperty = sel_registerName("interfaceElementProperty");
        gSelViewProvider = sel_registerName("viewProvider");
        gSelIsValid = sel_registerName("isValid");
        gSelIsSuppressed = sel_registerName("isSuppressed");
        gSelCancelResize = sel_registerName("elementRequestsCancellingResizeGesture:");
        gSelLeadingView = sel_registerName("leadingView");
        gSelResetAlertTimer = sel_registerName("resetAutomaticInvalidationTimer");
        gSelLayoutHost = sel_registerName("layoutHost");
        gSelOutsetsDidInvalidate = sel_registerName("preferredEdgeOutsetsDidInvalidateForLayoutSpecifier:");
        gSelLayoutModeDidInvalidate = sel_registerName("preferredLayoutModeDidInvalidateForLayoutSpecifier:");
        gSelEdgeOutsetsForSize = sel_registerName("edgeOutsetsForSize:");
        gSelSetFlashlightLevel = sel_registerName("_setFlashlightLevel:");
        gSelIsAvailable = sel_registerName("isAvailable");
        gSelIsOverheated = sel_registerName("isOverheated");
        gSelTorchLevel = sel_registerName("level");
        gSelHWFlashlightLevel = sel_registerName("flashlightLevel");
        gSelHWSetFlashlightLevel = sel_registerName("setFlashlightLevel:withError:");
        gSelSetCAState = sel_registerName("setState:animated:");
        gSelNoRetarget = sel_registerName("_performWithoutRetargetingAnimations:");
        gSelDecompGeom = sel_registerName("_modifyAnimationsByDecomposingGeometricTypes:animations:");
        gSelSensorShadowVisible = sel_registerName("viewProviderShouldMakeSensorShadowVisible:");
        gSelSensorShadowOpacity = sel_registerName("viewProviderSensorShadowOpacityFactor:");
        gSelMinimalView = sel_registerName("minimalView");
        gSelElement = sel_registerName("element");
        gSelElementViewProvider = sel_registerName("elementViewProvider");
        gSelAssociatedInterfaceElementID = sel_registerName("associatedInterfaceElementIdentifier");
        gSelInterfaceElementID = sel_registerName("interfaceElementIdentifier");
        gSelContainerWithInterfaceElementID = sel_registerName("_containerViewWithInterfaceElementIdentifier:creatingIfNecessary:");
        gSelElementForContainerView = sel_registerName("_elementForContainerView:");
        gSelElementViewController = sel_registerName("elementViewController");
        gSelSetPreferredLayoutModeReason = sel_registerName("setPreferredLayoutMode:reason:");
        gSelExpandFromUserAction = sel_registerName("_expandToCustomLayoutModeFromUserActionIfPossible");
        gSelSetHitTestingEnabled = sel_registerName("setHitTestingEnabled:");
        gSelSetAllowsHitTesting = sel_registerName("setAllowsHitTesting:");
        gSelSetHitTestsAsOpaque = sel_registerName("setHitTestsAsOpaque:");
        gSelRank = sel_registerName("rank");
        gUIViewSupportsNoRetarget = object(UIView.class, "_performWithoutRetargetingAnimations:", "v", {"@?"});
        gUIViewSupportsDecompGeom = object(UIView.class, "_modifyAnimationsByDecomposingGeometricTypes:animations:", "v", {"B", "@?"});
        gCAPortalLayerClass = NSClassFromString(@"CAPortalLayer");
        gContainerViewClass = NSClassFromString(@"SBSystemApertureContainerView");
    });
}

static void LF27WriteDiag(NSString *stage, NSString *detail, NSDictionary *extra) {
    @try {
        dispatch_queue_t queue = LF27BackgroundQueue();
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        d[@"version"] = @"0.1.15";
        d[@"stage"] = stage ?: @"unknown";
        d[@"propHookInstalled"] = @(gPropHookInstalled);
        d[@"propSpringHits"] = @(gLF27PropSpringHits);
        d[@"settingsSpringHits"] = @(gLF27SettingsSpringHits);
        d[@"cornerRadiusHits"] = @(gLF27CornerRadiusHits);
        d[@"panBegins"] = @(gLF27PanBegins);
        d[@"outsideDismisses"] = @(gLF27OutsideDismisses);
        d[@"refreshHits"] = @(gLF27RefreshHits);
        d[@"expandHits"] = @(gLF27ExpandHits);
        d[@"tapExpandHits"] = @(gLF27TapExpandHits);
        d[@"landscapeLayoutHits"] = @(gLF27LandscapeLayoutHits);
        d[@"windowHitPasses"] = @(gLF27WindowHitPasses);
        d[@"containerHitPasses"] = @(gLF27ContainerHitPasses);
        d[@"hitTestForces"] = @(gLF27HitTestForces);
        d[@"sendEventBeganInside"] = @(gLF27SendEventBeganInside);
        d[@"panReenables"] = @(gLF27PanReenables);
        d[@"directTouchFallbacks"] = @(gLF27DirectTouchFallbacks);
        d[@"crossWindowCaptures"] = @(gLF27CrossWindowCaptures);
        if (detail) d[@"detail"] = detail;
        if (extra) [d addEntriesFromDictionary:extra];
        if (gManager) {
            d[@"started"] = @(gManager.started);
            d[@"writesEnabled"] = @(gManager.writesEnabled);
            d[@"wasOn"] = @(gManager.wasOn);
            d[@"backendBound"] = @(gManager.backendWasBound);
            d[@"activeRegistration"] = @(LF27ActiveRegistration());
            d[@"presentationSuppressed"] = @(gManager.presentationSuppressed);
            if (gManager.bundle) d[@"bundlePath"] = gManager.bundle.bundlePath;
            if (gManager.state.panel) {
                d[@"panelReady"] = @(gManager.state.panel.isReady);
                d[@"panelInWindow"] = @(gManager.state.panel.view.window != nil);
                d[@"panEnabled"] = @(gManager.state.panel.panEnabled);
                d[@"panState"] = @(gManager.state.panel.panState);
                if (gManager.state.panel.failureReason)
                    d[@"panelFailure"] = gManager.state.panel.failureReason.localizedDescription ?: @"unknown";
            }
            UIView *apertureContainer = LF27FindApertureContainer(gManager.state.container);
            if (apertureContainer && gSelRank && [apertureContainer respondsToSelector:gSelRank]) {
                unsigned long long rk = ((unsigned long long(*)(id, SEL))objc_msgSend)(apertureContainer, gSelRank);
                d[@"containerRank"] = @(rk);
            }
        }
        d[@"timestamp"] = @((long long)[[NSDate date] timeIntervalSince1970]);
        NSDictionary *snapshot = [d copy];
        // Never perform atomic disk I/O synchronously on SpringBoard's main animation thread.
        dispatch_async(queue, ^{
            @try {
                NSData *json = [NSJSONSerialization dataWithJSONObject:snapshot options:NSJSONWritingPrettyPrinted error:nil];
                if (json) [json writeToFile:@"/var/mobile/Library/Caches/lf27-state.json" atomically:YES];
            } @catch (...) {}
        });
    } @catch (...) {}
}

static void LF27RecordException(NSString *stage, NSException *e) {
    NSString *msg = [NSString stringWithFormat:@"%@: %@", e.name ?: @"NSException", e.reason ?: @""];
    NSArray<NSString *> *stack = e.callStackSymbols;
    NSArray<NSString *> *top = stack.count > 6 ? [stack subarrayWithRange:NSMakeRange(0, 6)] : (stack ?: @[]);
    LF27WriteDiag(stage ?: @"exception", msg, @{@"stack": top});
    NSLog(@"[LF27] Caught exception at %@: %@", stage, msg);
}

static id LF27MakeIdentifier(void) {
    NSString *client = @"com.apple.springboard";
    NSString *elem = kLF27ElementID;
    Class sysCls = NSClassFromString(@"SAElementIdentification");
    if (sysCls && method(sysCls, sel_registerName("initWithClientIdentifier:elementIdentifier:"), "@", {"@", "@"})) {
        id obj = [(id<LF27PrivateInitializers>)[sysCls alloc] initWithClientIdentifier:client elementIdentifier:elem];
        if (obj && get(obj, "elementIdentifier") && get(obj, "clientIdentifier")) return obj;
    }
    return [[LF27ElementIdentifier alloc] initWithClientIdentifier:client elementIdentifier:elem];
}

static bool LF27IsOurElementIdentityFast(id ident) {
    if (!ident || !gSelElementIdentifier) return false;
    if (![ident respondsToSelector:gSelElementIdentifier]) return false;
    id elemID = ((id(*)(id, SEL))objc_msgSend)(ident, gSelElementIdentifier);
    return [elemID isKindOfClass:NSString.class] && [(NSString *)elemID isEqualToString:kLF27ElementID];
}

static bool LF27IsOurExpandedPanelActive(void) {
    if (!gLF27ExpandedActive || !gLF27ElementActive || !gManager || !gManager.element || !LF27ActiveRegistration()) return false;
    LF27ElementState *st = gManager.state;
    LF27PanelController *panel = st.panel;
    return st && panel && panel.isReady && (st.currentLayoutMode == 3 || panel.isExpanded);
}

static void LF27ArmSpringWindow(int mode) {
    gLF27SpringWindowMode = mode;
    gLF27SpringWindowUntil = NSProcessInfo.processInfo.systemUptime + 0.65;
}

static bool LF27IsSpringWindowActive(int expectedMode) {
    if (!gLF27ElementActive || gLF27SpringWindowMode != expectedMode) return false;
    if (NSProcessInfo.processInfo.systemUptime >= gLF27SpringWindowUntil) {
        gLF27SpringWindowMode = 0;
        return false;
    }
    return true;
}

static void LF27ConfigureFluidBehavior(id behavior, double response, double damping) {
    if (!behavior) return;
    // behaviorType == 2 selects fluid spring interpolation (required for underdamped overshoot on iOS 17).
    if (object(behavior, "setBehaviorType:", "v", {"q"}))
        ((void(*)(id, SEL, long long))objc_msgSend)(behavior, sel_registerName("setBehaviorType:"), 2LL);
    if (object(behavior, "setResponse:", "v", {"d"}))
        ((void(*)(id, SEL, double))objc_msgSend)(behavior, sel_registerName("setResponse:"), response);
    if (object(behavior, "setDampingRatio:", "v", {"d"}))
        ((void(*)(id, SEL, double))objc_msgSend)(behavior, sel_registerName("setDampingRatio:"), damping);
    if (object(behavior, "setRetargetImpulse:", "v", {"d"}))
        ((void(*)(id, SEL, double))objc_msgSend)(behavior, sel_registerName("setRetargetImpulse:"), 0.0);
    if (object(behavior, "setFrameRateRange:highFrameRateReason:", "v", {@encode(CAFrameRateRange), "I"})) {
        CAFrameRateRange range = CAFrameRateRangeMake(80.0f, 120.0f, 120.0f);
        ((void(*)(id, SEL, CAFrameRateRange, unsigned int))objc_msgSend)(
            behavior, sel_registerName("setFrameRateRange:highFrameRateReason:"), range, (unsigned int)1703937);
    }
}

static id LF27MakeFluidBehavior(double response, double damping) {
    Class cls = NSClassFromString(@"SBFFluidBehaviorSettings");
    if (!cls) return nil;
    id behavior = nil;
    if (method(cls, sel_registerName("initWithDefaultValues"), "@", {})) {
        behavior = ((id(*)(id, SEL))objc_msgSend)([cls alloc], sel_registerName("initWithDefaultValues"));
    }
    if (!behavior) {
        behavior = [[cls alloc] init];
        if (behavior && object(behavior, "setDefaultValues", "v")) {
            ((void(*)(id, SEL))objc_msgSend)(behavior, sel_registerName("setDefaultValues"));
        }
    }
    LF27ConfigureFluidBehavior(behavior, response, damping);
    return behavior;
}

static id LF27BuildTransitionSettings(id stockSettings, double geomResponse, double geomDamping, double cornerResponse, double cornerDamping) {
    if (!stockSettings) return nil;
    @try {
        id copy = nil;
        if ([stockSettings conformsToProtocol:@protocol(NSCopying)]) {
            copy = [stockSettings copy];
        }
        if (!copy || copy == stockSettings) {
            Class cls = [stockSettings class];
            if (method(cls, sel_registerName("initWithDefaultValues"), "@", {})) {
                copy = ((id(*)(id, SEL))objc_msgSend)([cls alloc], sel_registerName("initWithDefaultValues"));
            }
            if (!copy) {
                copy = [[cls alloc] init];
                if (copy && object(copy, "setDefaultValues", "v")) {
                    ((void(*)(id, SEL))objc_msgSend)(copy, sel_registerName("setDefaultValues"));
                }
            }
        }
        if (!copy || copy == stockSettings) return stockSettings;

        struct PropSpec { const char *getter; const char *setter; double r; double d; };
        PropSpec specs[] = {
            {"defaultBehaviorSettings", "setDefaultBehaviorSettings:", geomResponse, geomDamping},
            {"centerBehaviorSettings", "setCenterBehaviorSettings:", geomResponse, geomDamping},
            {"boundsBehaviorSettings", "setBoundsBehaviorSettings:", geomResponse, geomDamping},
            {"cornerRadiusBehaviorSettings", "setCornerRadiusBehaviorSettings:", cornerResponse, cornerDamping},
        };
        bool appliedAny = false;
        for (unsigned i = 0; i < sizeof(specs) / sizeof(specs[0]); ++i) {
            id child = get(copy, specs[i].getter);
            id origChild = get(stockSettings, specs[i].getter);
            if (child && child != origChild) {
                LF27ConfigureFluidBehavior(child, specs[i].r, specs[i].d);
                appliedAny = true;
            } else if (object(copy, specs[i].setter, "v", {"@"})) {
                id freshBehavior = LF27MakeFluidBehavior(specs[i].r, specs[i].d);
                if (freshBehavior) {
                    set(copy, specs[i].setter, freshBehavior);
                    appliedAny = true;
                }
            }
        }
        return appliedAny ? copy : stockSettings;
    } @catch (NSException *e) {
        LF27RecordException(@"buildTransitionSettings", e);
        return stockSettings;
    }
}

static id LF27SettingsCustomTransition(id self, SEL cmd) {
    id orig = gOriginalCustomTransitionSettings(self, cmd);
    if (!LF27IsSpringWindowActive(1) || !orig) return orig;
    if (!gLF27ExpandTransitionSettings) {
        gLF27ExpandTransitionSettings = LF27BuildTransitionSettings(
            orig, kLF27PopExpandResponse, kLF27PopExpandDamping, kLF27PopExpandCornerResponse, kLF27PopExpandCornerDamping);
    }
    ++gLF27SettingsSpringHits;
    return gLF27ExpandTransitionSettings ?: orig;
}

static id LF27SettingsPopToCustomTransition(id self, SEL cmd) {
    id orig = gOriginalPopToCustomTransitionSettings(self, cmd);
    if (!LF27IsSpringWindowActive(1) || !orig) return orig;
    if (!gLF27ExpandTransitionSettings) {
        gLF27ExpandTransitionSettings = LF27BuildTransitionSettings(
            orig, kLF27PopExpandResponse, kLF27PopExpandDamping, kLF27PopExpandCornerResponse, kLF27PopExpandCornerDamping);
    }
    ++gLF27SettingsSpringHits;
    return gLF27ExpandTransitionSettings ?: orig;
}

static id LF27SettingsCompactTransition(id self, SEL cmd) {
    id orig = gOriginalCompactTransitionSettings(self, cmd);
    if (!LF27IsSpringWindowActive(-1) || !orig) return orig;
    if (!gLF27CollapseTransitionSettings) {
        gLF27CollapseTransitionSettings = LF27BuildTransitionSettings(
            orig, kLF27CollapseResponse, kLF27CollapseDamping, kLF27CollapseResponse, kLF27CollapseDamping);
    }
    ++gLF27SettingsSpringHits;
    return gLF27CollapseTransitionSettings ?: orig;
}

static bool LF27IsOurAnimatedTarget(id targetObj, id desc) {
    if (!gManager || !gManager.element || !LF27ActiveRegistration()) return false;
    if (desc && gSelDescIdentity && [desc respondsToSelector:gSelDescIdentity]) {
        id ident = ((id(*)(id, SEL))objc_msgSend)(desc, gSelDescIdentity);
        if (LF27IsOurElementIdentityFast(ident)) return true;
    }
    UIView *c = gManager.state.container;
    if (c && [targetObj isKindOfClass:UIView.class]) {
        UIView *v = (UIView *)targetObj;
        if (c == v || [c isDescendantOfView:v]) return true;
    }
    return false;
}

static id LF27AVCPropertyUpdateBlocks(id self, SEL cmd, id propIdentity, id targetObj, id desc, id transitionDesc, bool forceSingle, __autoreleasing id *outBehaviors, __autoreleasing id *outDescriptions) {
    id blocks = gOriginalAVCPropertyUpdateBlocks(self, cmd, propIdentity, targetObj, desc, transitionDesc, forceSingle, outBehaviors, outDescriptions);
    if (!gLF27ElementActive || !gLF27SpringWindowMode || !outBehaviors) return blocks;
    int mode = gLF27SpringWindowMode;
    if (!LF27IsSpringWindowActive(mode)) return blocks;
    @try {
        id rawBehaviors = *outBehaviors;
        if (![rawBehaviors isKindOfClass:NSArray.class]) return blocks;
        NSArray *origBehaviors = (NSArray *)rawBehaviors;
        if (origBehaviors.count == 0) return blocks;
        if (!LF27IsOurAnimatedTarget(targetObj, desc)) return blocks;

        NSString *propName = nil;
        if (propIdentity && gSelInterfaceElementProperty && [propIdentity respondsToSelector:gSelInterfaceElementProperty]) {
            id p = ((id(*)(id, SEL))objc_msgSend)(propIdentity, gSelInterfaceElementProperty);
            if ([p isKindOfClass:NSString.class]) propName = (NSString *)p;
        }
        BOOL isGeom = propName && ([propName isEqualToString:@"bounds"] || [propName isEqualToString:@"center"]);
        BOOL isCorner = propName && [propName isEqualToString:@"cornerRadius"];
        if (!isGeom && !isCorner) return blocks;

        id replacement = nil;
        if (mode == 1) {
            if (isGeom) {
                if (!gLF27ExpandGeomBehavior)
                    gLF27ExpandGeomBehavior = LF27MakeFluidBehavior(kLF27PopExpandResponse, kLF27PopExpandDamping);
                replacement = gLF27ExpandGeomBehavior;
            } else {
                if (!gLF27ExpandCornerBehavior)
                    gLF27ExpandCornerBehavior = LF27MakeFluidBehavior(kLF27PopExpandCornerResponse, kLF27PopExpandCornerDamping);
                replacement = gLF27ExpandCornerBehavior;
            }
        } else {
            if (!gLF27CollapseBehavior)
                gLF27CollapseBehavior = LF27MakeFluidBehavior(kLF27CollapseResponse, kLF27CollapseDamping);
            replacement = gLF27CollapseBehavior;
        }
        if (!replacement) return blocks;

        NSMutableArray *updated = [NSMutableArray arrayWithCapacity:origBehaviors.count];
        for (NSUInteger i = 0; i < origBehaviors.count; ++i) {
            [updated addObject:replacement];
        }
        *outBehaviors = [updated copy];
        ++gLF27PropSpringHits;
    } @catch (NSException *e) {
        LF27RecordException(@"avcPropertyUpdateBlocks", e);
    }
    return blocks;
}

static bool LF27IsBlockableSystemGesture(id avc, id gesture, UIView *panelView) {
    (void)avc;
    if (!gesture || ![gesture isKindOfClass:UIGestureRecognizer.class]) return false;
    UIGestureRecognizer *gr = (UIGestureRecognizer *)gesture;
    if (panelView && gr.view && [gr.view isDescendantOfView:panelView]) return false;
    // Any SBSystemApertureViewController-delegated gesture (pan, long-press, tap, or private SBSA press/resize)
    // outside our panelView must not receive touches or begin while adjusting inside our expanded panel.
    return true;
}

static bool LF27PointInViewBounds(CGPoint pt, UIView *view, CGFloat pad) {
    if (!view || !view.window || !std::isfinite(pt.x) || !std::isfinite(pt.y)) return false;
    return CGRectContainsPoint(CGRectInset(view.bounds, -pad, -pad), pt);
}

static bool LF27TouchInsideView(UITouch *t, UIView *view, CGFloat pad) {
    if (!t || !view || !view.window) return false;
    if (LF27PointInViewBounds([t locationInView:view], view, pad)) return true;
    UIWindow *tw = t.window;
    if (tw && tw != view.window) {
        CGPoint screenPt = [tw convertPoint:[t locationInView:tw] toWindow:nil];
        CGPoint winPt = [view.window convertPoint:screenPt fromWindow:nil];
        CGPoint localPt = [view convertPoint:winPt fromView:view.window];
        if (LF27PointInViewBounds(localPt, view, pad)) return true;
    }
    return false;
}

static bool LF27GestureInsideView(UIGestureRecognizer *gr, UIView *view, CGFloat pad) {
    if (!gr || !view || !view.window) return false;
    if (LF27PointInViewBounds([gr locationInView:view], view, pad)) return true;
    UIWindow *gw = gr.view.window;
    if (gw && gw != view.window) {
        CGPoint screenPt = [gw convertPoint:[gr locationInView:gw] toWindow:nil];
        CGPoint winPt = [view.window convertPoint:screenPt fromWindow:nil];
        CGPoint localPt = [view convertPoint:winPt fromView:view.window];
        if (LF27PointInViewBounds(localPt, view, pad)) return true;
    }
    return false;
}

static double LF27TallRectRadiusForSize(CGSize size) {
    if (std::isfinite(size.width) && std::isfinite(size.height) &&
        fmin(size.width, size.height) > 150.0 && fmax(size.width, size.height) > 180.0)
        return fmin(kLF27TallRectCornerRadius, fmin(size.width, size.height) * 0.45);
    return kLF27TallRectCornerRadius;
}

static double LF27ContainerDescCornerRadius(id self, SEL cmd) {
    double r = gOriginalContainerDescCornerRadius(self, cmd);
    if (!gLF27ElementActive || r <= 22.0 || !gManager || !gManager.element || !gDescHasBounds) return r;
    id reg = gManager.registration;
    if (!reg || !gSelIsValid || !((bool(*)(id, SEL))objc_msgSend)(reg, gSelIsValid)) return r;
    id ident = ((id(*)(id, SEL))objc_msgSend)(self, gSelDescIdentity);
    if (!LF27IsOurElementIdentityFast(ident)) return r;
    CGRect b = ((CGRect(*)(id, SEL))objc_msgSend)(self, gSelDescBounds);
    if (std::isfinite(b.size.width) && std::isfinite(b.size.height) &&
        fmin(b.size.width, b.size.height) > 150.0 && fmax(b.size.width, b.size.height) > 180.0) {
        ++gLF27CornerRadiusHits;
        return LF27TallRectRadiusForSize(b.size);
    }
    return r;
}

static bool LF27AVCShouldReceiveTouch(id self, SEL cmd, id gesture, id touch) {
    if (!gLF27ExpandedActive) return gOriginalAVCShouldReceiveTouch(self, cmd, gesture, touch);
    @try {
        if (LF27IsOurExpandedPanelActive()) {
            LF27ElementState *st = gManager.state;
            LF27PanelController *panel = st.panel;
            UIView *panelView = panel.view;
            BOOL insidePanel = NO;
            if ([touch isKindOfClass:UITouch.class]) {
                UITouch *t = (UITouch *)touch;
                UIView *apertureContainer = LF27FindApertureContainer(st.container);
                BOOL hasWindow = (panelView.window != nil || st.container.window != nil || apertureContainer.window != nil);
                insidePanel = LF27TouchInsideView(t, panelView, 24.0) ||
                              LF27TouchInsideView(t, apertureContainer, 24.0) ||
                              LF27TouchInsideView(t, st.container, 24.0);
                if (insidePanel || panel.isInteracting) {
                    ++st.outsideDismissToken;
                } else if (hasWindow && !st.dismissRequested &&
                           t.phase == UITouchPhaseBegan &&
                           (NSProcessInfo.processInfo.systemUptime - st.expandedAtTime) >= 0.25) {
                    // Defer outside-tap collapse by 40ms so panelView's own pan recognizer always wins first.
                    NSUInteger tok = ++st.outsideDismissToken;
                    CFAbsoluteTime armedAt = st.expandedAtTime;
                    __weak LF27ElementState *weakState = st;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(40 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                        LF27ElementState *s = weakState;
                        if (!s || s.outsideDismissToken != tok || s.expandedAtTime != armedAt) return;
                        if (s.dismissRequested || s.currentLayoutMode != 3 || s.panel.isInteracting) return;
                        ++gLF27OutsideDismisses;
                        [s dismissExpanded:@"LF27 tap outside"];
                    });
                }
            }
            if (LF27IsBlockableSystemGesture(self, gesture, panelView)) {
                if (panel.isInteracting || insidePanel) return false;
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"avcShouldReceiveTouch", e); }
    return gOriginalAVCShouldReceiveTouch(self, cmd, gesture, touch);
}

static bool LF27AVCShouldBegin(id self, SEL cmd, id gesture) {
    if (!gLF27ExpandedActive) return gOriginalAVCShouldBegin(self, cmd, gesture);
    @try {
        if (LF27IsOurExpandedPanelActive()) {
            LF27ElementState *st = gManager.state;
            LF27PanelController *panel = st.panel;
            UIView *panelView = panel.view;
            if (LF27IsBlockableSystemGesture(self, gesture, panelView)) {
                if (panel.isInteracting) return false;
                UIGestureRecognizer *gr = (UIGestureRecognizer *)gesture;
                UIView *apertureContainer = LF27FindApertureContainer(st.container);
                if (LF27GestureInsideView(gr, panelView, 24.0) ||
                    LF27GestureInsideView(gr, apertureContainer, 24.0) ||
                    LF27GestureInsideView(gr, st.container, 24.0)) {
                    return false;
                }
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"avcShouldBegin", e); }
    return gOriginalAVCShouldBegin(self, cmd, gesture);
}

static bool LF27AVCSimultaneous(id self, SEL cmd, id gestureA, id gestureB) {
    if (!gLF27ExpandedActive) return gOriginalAVCSimultaneous(self, cmd, gestureA, gestureB);
    @try {
        if (LF27IsOurExpandedPanelActive()) {
            UIView *panelView = gManager.state.panel.view;
            UIView *va = [gestureA isKindOfClass:UIGestureRecognizer.class] ? ((UIGestureRecognizer *)gestureA).view : nil;
            UIView *vb = [gestureB isKindOfClass:UIGestureRecognizer.class] ? ((UIGestureRecognizer *)gestureB).view : nil;
            if (panelView && ((va && [va isDescendantOfView:panelView]) || (vb && [vb isDescendantOfView:panelView]))) {
                return false;
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"avcSimultaneous", e); }
    return gOriginalAVCSimultaneous(self, cmd, gestureA, gestureB);
}

static bool LF27AVCCollapse(id self, SEL cmd) {
    if (gLF27ExpandedActive && LF27IsOurExpandedPanelActive()) {
        if (gManager.state.panel.isInteracting) return false;
        bool collapsed = gOriginalAVCCollapse(self, cmd);
        if (!collapsed && LF27IsOurExpandedPanelActive()) {
            [gManager.state dismissExpanded:@"LF27 host collapse"];
            return true;
        }
        return collapsed;
    }
    return gOriginalAVCCollapse(self, cmd);
}

static bool LF27CancelSystemGestureInsideExpandedPanel(id gesture) {
    if (!LF27IsOurExpandedPanelActive() || ![gesture isKindOfClass:UIGestureRecognizer.class]) return false;
    UIGestureRecognizer *gr = (UIGestureRecognizer *)gesture;
    LF27ElementState *st = gManager.state;
    LF27PanelController *panel = st.panel;
    UIView *panelView = panel.view;
    if (panelView && gr.view && [gr.view isDescendantOfView:panelView]) return false;
    UIGestureRecognizerState stState = gr.state;
    if (stState == UIGestureRecognizerStateBegan || stState == UIGestureRecognizerStateChanged) {
        if (panel.isInteracting ||
            LF27GestureInsideView(gr, panelView, 24.0) ||
            LF27GestureInsideView(gr, LF27FindApertureContainer(st.container), 24.0) ||
            LF27GestureInsideView(gr, st.container, 24.0)) {
            ++st.outsideDismissToken;
            gr.enabled = NO;
            gr.enabled = YES;
            return true;
        }
    }
    return false;
}

static void LF27AVCHandleResizePan(id self, SEL cmd, id gesture) {
    if (!gLF27ExpandedActive) {
        gOriginalAVCHandleResizePan(self, cmd, gesture);
        return;
    }
    @try {
        if (LF27CancelSystemGestureInsideExpandedPanel(gesture)) return;
    } @catch (NSException *e) { LF27RecordException(@"avcHandleResizePan", e); }
    gOriginalAVCHandleResizePan(self, cmd, gesture);
}

static void LF27AVCHandleContainerResizeGesture(id self, SEL cmd, id gesture) {
    if (!gLF27ExpandedActive) {
        gOriginalAVCHandleContainerResizeGesture(self, cmd, gesture);
        return;
    }
    @try {
        if (LF27CancelSystemGestureInsideExpandedPanel(gesture)) return;
    } @catch (NSException *e) { LF27RecordException(@"avcHandleContainerResizeGesture", e); }
    gOriginalAVCHandleContainerResizeGesture(self, cmd, gesture);
}

static void LF27AVCHandleContainerDefaultPressGesture(id self, SEL cmd, id gesture) {
    if (!gLF27ExpandedActive) {
        gOriginalAVCHandleContainerDefaultPressGesture(self, cmd, gesture);
        return;
    }
    @try {
        if (LF27CancelSystemGestureInsideExpandedPanel(gesture)) return;
    } @catch (NSException *e) { LF27RecordException(@"avcHandleContainerDefaultPressGesture", e); }
    gOriginalAVCHandleContainerDefaultPressGesture(self, cmd, gesture);
}

static void LF27AVCHandleInteractionLongPress(id self, SEL cmd, id gesture) {
    if (!gLF27ExpandedActive) {
        gOriginalAVCHandleInteractionLongPress(self, cmd, gesture);
        return;
    }
    @try {
        if (LF27CancelSystemGestureInsideExpandedPanel(gesture)) return;
    } @catch (NSException *e) { LF27RecordException(@"avcHandleInteractionLongPress", e); }
    gOriginalAVCHandleInteractionLongPress(self, cmd, gesture);
}

static UIView *LF27FindApertureContainer(UIView *view) {
    if (!view || !gContainerViewClass) return nil;
    UIView *cur = view;
    for (int depth = 0; cur && depth < 12; ++depth) {
        if ([cur isKindOfClass:gContainerViewClass]) return cur;
        cur = cur.superview;
    }
    return nil;
}

static void LF27EnsureExpandedInteractionReady(UIView *container, UIView *panel) {
    if (!panel) return;
    LF27PanelController *pc = gManager ? gManager.state.panel : nil;
    if (pc && pc.view == panel) {
        if (!pc.panEnabled && pc.isExpanded && pc.isReady) ++gLF27PanReenables;
        [pc ensureInteractionReady];
    }
    CALayer *panelLayer = panel.layer;
    if (panelLayer && gSelSetHitTestsAsOpaque && [panelLayer respondsToSelector:gSelSetHitTestsAsOpaque]) {
        ((void(*)(id, SEL, bool))objc_msgSend)(panelLayer, gSelSetHitTestsAsOpaque, true);
    }
    UIView *apertureContainer = LF27FindApertureContainer(container ?: panel);
    UIView *cur = panel;
    for (int depth = 0; cur && depth < 20; ++depth) {
        if (!cur.userInteractionEnabled) cur.userInteractionEnabled = YES;
        CALayer *layer = cur.layer;
        if (layer && gSelSetAllowsHitTesting && [layer respondsToSelector:gSelSetAllowsHitTesting]) {
            ((void(*)(id, SEL, bool))objc_msgSend)(layer, gSelSetAllowsHitTesting, true);
        }
        if ([cur isKindOfClass:UIWindow.class]) break;
        cur = cur.superview;
    }
    if (apertureContainer && gSelSetHitTestingEnabled && [apertureContainer respondsToSelector:gSelSetHitTestingEnabled]) {
        ((void(*)(id, SEL, bool))objc_msgSend)(apertureContainer, gSelSetHitTestingEnabled, true);
    }
}

static bool LF27IsLandscapeContainer(UIView *container, UIView *apertureContainer) {
    if (!container) return false;
    if (apertureContainer && [container isDescendantOfView:apertureContainer]) {
        CGPoint p0 = [apertureContainer convertPoint:CGPointZero fromView:container];
        CGPoint p1 = [apertureContainer convertPoint:CGPointMake(1.0, 0.0) fromView:container];
        if (std::isfinite(p0.x) && std::isfinite(p0.y) && std::isfinite(p1.x) && std::isfinite(p1.y)) {
            if (fabs(p1.y - p0.y) > fabs(p1.x - p0.x) + 0.25) return true;
        }
    }
    UIWindow *win = container.window;
    if (win) {
        CGRect wb = win.bounds;
        if (std::isfinite(wb.size.width) && std::isfinite(wb.size.height) &&
            wb.size.width > wb.size.height + 1.0) {
            return true;
        }
    }
    return false;
}

static CGPoint LF27VisibleCenterInContainer(UIView *container, CGSize fallbackSize, CGSize desiredSize, BOOL allowFallbackSize) {
    if (!container) return CGPointZero;
    UIView *apertureContainer = LF27FindApertureContainer(container);
    bool isLandscape = LF27IsLandscapeContainer(container, apertureContainer);
    if (apertureContainer) {
        CGRect ab = apertureContainer.bounds;
        bool validApertureBounds = std::isfinite(ab.origin.x) && std::isfinite(ab.origin.y) &&
            std::isfinite(ab.size.width) && std::isfinite(ab.size.height) &&
            ab.size.width > 0 && ab.size.height > 0;
        bool expandedApertureBounds = validApertureBounds &&
            fmin(ab.size.width, ab.size.height) > 150.0 && fmax(ab.size.width, ab.size.height) > 180.0;
        if (validApertureBounds && (!allowFallbackSize || expandedApertureBounds)) {
            CGPoint apertureMid = CGPointMake(CGRectGetMidX(ab), CGRectGetMidY(ab));
            CGPoint localMid = [container convertPoint:apertureMid fromView:apertureContainer];
            if (std::isfinite(localMid.x) && std::isfinite(localMid.y)) {
                if (isLandscape) ++gLF27LandscapeLayoutHits;
                return localMid;
            }
        }
    }
    if (allowFallbackSize && std::isfinite(fallbackSize.width) && std::isfinite(fallbackSize.height) &&
        fallbackSize.width > 0 && fallbackSize.height > 0) {
        if (isLandscape && desiredSize.height > desiredSize.width && fallbackSize.width > fallbackSize.height) {
            ++gLF27LandscapeLayoutHits;
            return CGPointMake(fallbackSize.height * 0.5, fallbackSize.width * 0.5);
        }
        return CGPointMake(fallbackSize.width * 0.5, fallbackSize.height * 0.5);
    }
    CGRect cb = container.bounds;
    if (isLandscape && desiredSize.height > desiredSize.width && cb.size.width > cb.size.height) {
        ++gLF27LandscapeLayoutHits;
        return CGPointMake(cb.origin.x + cb.size.height * 0.5, cb.origin.y + cb.size.width * 0.5);
    }
    return CGPointMake(CGRectGetMidX(cb), CGRectGetMidY(cb));
}

static id LF27ElementViewHitTest(id self, SEL cmd, CGPoint point, id event) {
    if (gLF27ExpandedActive) {
        @try {
            if (LF27IsOurExpandedPanelActive() && [self isKindOfClass:UIView.class]) {
                UIView *selfView = (UIView *)self;
                LF27PanelController *pc = gManager.state.panel;
                UIView *panelView = pc.view;
                if (panelView && !panelView.hidden && panelView.userInteractionEnabled &&
                    panelView.alpha > 0.01 && [panelView isDescendantOfView:selfView]) {
                    CGPoint panelPt = [panelView convertPoint:point fromView:selfView];
                    if (std::isfinite(panelPt.x) && std::isfinite(panelPt.y) &&
                        [panelView pointInside:panelPt withEvent:event]) {
                        [pc ensureInteractionReady];
                        return panelView;
                    }
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"elementViewHitTest", e); }
    }
    return gOriginalElementViewHitTest ? gOriginalElementViewHitTest(self, cmd, point, event) : nil;
}

static id LF27ContainerViewHitTest(id self, SEL cmd, CGPoint point, id event) {
    if (gLF27ExpandedActive) {
        @try {
            if (LF27IsOurExpandedPanelActive() && [self isKindOfClass:UIView.class]) {
                UIView *selfView = (UIView *)self;
                LF27PanelController *pc = gManager.state.panel;
                UIView *panelView = pc.view;
                if (panelView && !panelView.hidden && panelView.userInteractionEnabled &&
                    panelView.alpha > 0.01 && panelView.window && selfView.window == panelView.window) {
                    CGPoint panelPt = [panelView convertPoint:point fromView:selfView];
                    if (std::isfinite(panelPt.x) && std::isfinite(panelPt.y) &&
                        [panelView pointInside:panelPt withEvent:event]) {
                        if ([panelView isDescendantOfView:selfView]) {
                            ++gLF27ContainerHitPasses;
                            [pc ensureInteractionReady];
                            return panelView;
                        }
                        // Another rank's SBSystemApertureContainerView sits above ours in z-order:
                        // never let the sibling container swallow touches meant for our expanded panel.
                        return nil;
                    }
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"containerViewHitTest", e); }
    }
    return gOriginalContainerViewHitTest ? gOriginalContainerViewHitTest(self, cmd, point, event) : nil;
}

static void LF27ContainerSetHitTestingEnabled(id self, SEL cmd, bool enabled) {
    if (!enabled && gLF27ExpandedActive) {
        @try {
            if (LF27IsOurExpandedPanelActive() && [self isKindOfClass:UIView.class]) {
                UIView *selfView = (UIView *)self;
                UIView *panelView = gManager.state.panel.view;
                if (panelView && [panelView isDescendantOfView:selfView]) {
                    ++gLF27HitTestForces;
                    enabled = true;
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"containerSetHitTestingEnabled", e); }
    }
    if (gOriginalContainerSetHitTestingEnabled) {
        gOriginalContainerSetHitTestingEnabled(self, cmd, enabled);
    }
}

static id LF27ApertureWindowHitTest(id self, SEL cmd, CGPoint point, id event) {
    if (gLF27ExpandedActive) {
        @try {
            if (LF27IsOurExpandedPanelActive() && [self isKindOfClass:UIWindow.class]) {
                UIWindow *win = (UIWindow *)self;
                LF27PanelController *pc = gManager.state.panel;
                UIView *panelView = pc.view;
                if (panelView && !panelView.hidden && panelView.userInteractionEnabled &&
                    panelView.alpha > 0.01 && panelView.window == win) {
                    CGPoint panelPt = [panelView convertPoint:point fromView:win];
                    if (std::isfinite(panelPt.x) && std::isfinite(panelPt.y) &&
                        [panelView pointInside:panelPt withEvent:event]) {
                        ++gLF27WindowHitPasses;
                        LF27EnsureExpandedInteractionReady(gManager.state.container, panelView);
                        return panelView;
                    }
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"apertureWindowHitTest", e); }
    }
    return gOriginalApertureWindowHitTest ? gOriginalApertureWindowHitTest(self, cmd, point, event) : nil;
}

static void LF27ClearDirectTouch(void) {
    gDirectTouch = nil;
    gDirectTouchForwardedBegan = false;
}

static CGPoint LF27TouchPointInView(UITouch *touch, UIView *view) {
    if (!touch || !view || !view.window) return CGPointMake(NAN, NAN);
    UIWindow *tw = touch.window;
    if (!tw || tw == view.window) return [touch locationInView:view];
    CGPoint screenPt = [tw convertPoint:[touch locationInView:tw] toWindow:nil];
    CGPoint winPt = [view.window convertPoint:screenPt fromWindow:nil];
    return [view convertPoint:winPt fromView:view.window];
}

static void LF27AppSendEvent(id self, SEL cmd, id event) {
    if (__builtin_expect(!gLF27ExpandedActive && !gDirectTouch, 1)) {
        gOriginalAppSendEvent(self, cmd, event);
        return;
    }
    @try {
        if ([event isKindOfClass:UIEvent.class] && ((UIEvent *)event).type == UIEventTypeTouches) {
            UIEvent *uiEvent = (UIEvent *)event;
            NSSet<UITouch *> *touches = [uiEvent allTouches];
            UITouch *claimed = gDirectTouch;
            if (claimed && [touches containsObject:claimed]) {
                LF27PanelController *pc = gManager ? gManager.state.panel : nil;
                UIView *panelView = pc.view;
                UITouchPhase phase = claimed.phase;
                if (pc && panelView && panelView.window && LF27IsOurExpandedPanelActive()) {
                    CGPoint pt = LF27TouchPointInView(claimed, panelView);
                    if (std::isfinite(pt.x) && std::isfinite(pt.y)) {
                        [pc handleDirectTouchPhase:phase locationInView:pt timestamp:claimed.timestamp];
                    }
                } else if (pc && (phase == UITouchPhaseEnded || phase == UITouchPhaseCancelled)) {
                    [pc handleDirectTouchPhase:UITouchPhaseCancelled locationInView:CGPointZero timestamp:claimed.timestamp];
                }
                if (phase == UITouchPhaseEnded || phase == UITouchPhaseCancelled) {
                    bool forwardEnd = gDirectTouchForwardedBegan;
                    LF27ClearDirectTouch();
                    if (forwardEnd) gOriginalAppSendEvent(self, cmd, event);
                }
                return;
            }
            if (claimed && !LF27IsOurExpandedPanelActive()) {
                LF27ClearDirectTouch();
            }
            if (!gDirectTouch && touches.count == 1 && LF27IsOurExpandedPanelActive()) {
                UITouch *t = [touches anyObject];
                if (t && t.phase == UITouchPhaseBegan) {
                    LF27ElementState *st = gManager.state;
                    LF27PanelController *pc = st.panel;
                    UIView *panelView = pc.view;
                    if (panelView && !panelView.hidden && panelView.alpha > 0.01 && panelView.window) {
                        CGPoint pt = LF27TouchPointInView(t, panelView);
                        if (std::isfinite(pt.x) && std::isfinite(pt.y) && [panelView pointInside:pt withEvent:uiEvent]) {
                            ++gLF27SendEventBeganInside;
                            LF27EnsureExpandedInteractionReady(st.container, panelView);
                            if (t.window == panelView.window) {
                                gOriginalAppSendEvent(self, cmd, event);
                                if (!pc.isPanActive && LF27IsOurExpandedPanelActive()) {
                                    ++gLF27DirectTouchFallbacks;
                                    gDirectTouch = t;
                                    gDirectTouchForwardedBegan = true;
                                    [pc handleDirectTouchPhase:UITouchPhaseBegan locationInView:pt timestamp:t.timestamp];
                                }
                                return;
                            } else {
                                ++gLF27CrossWindowCaptures;
                                gDirectTouch = t;
                                gDirectTouchForwardedBegan = false;
                                [pc handleDirectTouchPhase:UITouchPhaseBegan locationInView:pt timestamp:t.timestamp];
                                return;
                            }
                        }
                    }
                }
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"appSendEvent", e); }
    gOriginalAppSendEvent(self, cmd, event);
}

static void LF27EVCInsertSnapshotView(id self, SEL cmd, id snapshotView) {
    if (gOriginalEVCInsertSnapshotView) {
        gOriginalEVCInsertSnapshotView(self, cmd, snapshotView);
    }
    if (gLF27ElementActive && [snapshotView isKindOfClass:UIView.class]) {
        @try {
            if (LF27IsOurElementViewController(self)) {
                UIView *sv = (UIView *)snapshotView;
                sv.userInteractionEnabled = NO;
                if (gLF27ExpandedActive && LF27IsOurExpandedPanelActive()) {
                    sv.hidden = YES;
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"evcInsertSnapshotView", e); }
    }
}

static bool LF27IsOurElementViewController(id vc) {
    if (!gLF27ElementActive || !vc || !gManager) return false;
    id el = gManager.element;
    if (!el) return false;
    id provider = (gSelElementViewProvider && [vc respondsToSelector:gSelElementViewProvider])
        ? ((id(*)(id, SEL))objc_msgSend)(vc, gSelElementViewProvider) : nil;
    if (provider == el) return true;
    if (provider && gSelElement && [provider respondsToSelector:gSelElement]) {
        id providedEl = ((id(*)(id, SEL))objc_msgSend)(provider, gSelElement);
        if (providedEl == el) return true;
        if (LF27IsOurElementIdentityFast(providedEl)) return true;
    }
    if (LF27IsOurElementIdentityFast(provider)) return true;
    return false;
}

static bool LF27IsOurContainerTapAction(id avc, id action) {
    if (!gLF27ElementActive || !avc || !action || !gManager) return false;
    id ifaceID = (gSelAssociatedInterfaceElementID && [action respondsToSelector:gSelAssociatedInterfaceElementID])
        ? ((id(*)(id, SEL))objc_msgSend)(action, gSelAssociatedInterfaceElementID) : nil;
    if (!ifaceID && gSelInterfaceElementID && [action respondsToSelector:gSelInterfaceElementID]) {
        ifaceID = ((id(*)(id, SEL))objc_msgSend)(action, gSelInterfaceElementID);
    }
    if (ifaceID && gSelContainerWithInterfaceElementID && [avc respondsToSelector:gSelContainerWithInterfaceElementID]) {
        id cv = ((id(*)(id, SEL, id, bool))objc_msgSend)(avc, gSelContainerWithInterfaceElementID, ifaceID, false);
        if (cv) {
            if (gManager.state) {
                if (cv == gManager.state.container) return true;
                UIView *apertureContainer = LF27FindApertureContainer(gManager.state.container);
                if (apertureContainer && cv == apertureContainer) return true;
            }
            if (gSelElementForContainerView && [avc respondsToSelector:gSelElementForContainerView]) {
                id el = ((id(*)(id, SEL, id))objc_msgSend)(avc, gSelElementForContainerView, cv);
                if (el && (el == gManager.element || LF27IsOurElementIdentityFast(el))) return true;
            }
            if (gSelElementViewController && [cv respondsToSelector:gSelElementViewController]) {
                id vc = ((id(*)(id, SEL))objc_msgSend)(cv, gSelElementViewController);
                if (LF27IsOurElementViewController(vc)) return true;
            }
        }
    }
    return false;
}

static bool LF27AVCHandleContainerTapAction(id self, SEL cmd, id action) {
    if (gLF27ElementActive) {
        @try {
            if (LF27IsOurContainerTapAction(self, action)) {
                LF27ElementState *st = gManager.state;
                if (st && (st.currentLayoutMode != 3 || !st.panel.isExpanded)) {
                    [st expandFromUserTap];
                    return true;
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"avcHandleContainerTapAction", e); }
    }
    return gOriginalAVCHandleContainerTapAction ? gOriginalAVCHandleContainerTapAction(self, cmd, action) : false;
}

static bool LF27EVCHandleTap(id self, SEL cmd, id gesture) {
    if (gLF27ElementActive) {
        @try {
            if (LF27IsOurElementViewController(self)) {
                LF27ElementState *st = gManager.state;
                if (st && (st.currentLayoutMode != 3 || !st.panel.isExpanded)) {
                    [st expandFromUserTap];
                    return true;
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"evcHandleTap", e); }
    }
    return gOriginalEVCHandleTap ? gOriginalEVCHandleTap(self, cmd, gesture) : false;
}

static bool LF27EVCSuperHandleTap(id self, SEL cmd, id gesture) {
    if (gLF27ElementActive) {
        @try {
            if (LF27IsOurElementViewController(self)) {
                LF27ElementState *st = gManager.state;
                if (st && (st.currentLayoutMode != 3 || !st.panel.isExpanded)) {
                    [st expandFromUserTap];
                    return true;
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"evcSuperHandleTap", e); }
    }
    return gOriginalEVCSuperHandleTap ? gOriginalEVCSuperHandleTap(self, cmd, gesture) : false;
}

static bool LF27EVCHandleElementTap(id self, SEL cmd, id gesture) {
    if (gLF27ElementActive) {
        @try {
            if (LF27IsOurElementViewController(self)) {
                LF27ElementState *st = gManager.state;
                if (st && (st.currentLayoutMode != 3 || !st.panel.isExpanded)) {
                    [st expandFromUserTap];
                    return true;
                }
            }
        } @catch (NSException *e) { LF27RecordException(@"evcHandleElementTap", e); }
    }
    return gOriginalEVCHandleElementTap ? gOriginalEVCHandleElementTap(self, cmd, gesture) : false;
}

static bool LF27ShouldSuppressHardwareEcho(void) {
    if (!gManager) return false;
    if (gManager.applyingPanelWrite) return true;
    if (gManager.state && gManager.state.panel.isInteracting) return true;
    return NSProcessInfo.processInfo.systemUptime < gManager.suppressHardwareRefreshUntil;
}

static LF27HookMsgFn LF27TryHookMsgLib(const char *path) {
    if (!path || !path[0]) return nullptr;
    void *h = dlopen(path, RTLD_LAZY | RTLD_LOCAL);
    if (!h) return nullptr;
    void *sym = dlsym(h, "MSHookMessageEx");
    if (!sym) { dlclose(h); return nullptr; }
    return reinterpret_cast<LF27HookMsgFn>(sym);
}

static LF27HookMsgFn LF27FindHookMessageEx(void) {
    if (void *sym = dlsym(RTLD_DEFAULT, "MSHookMessageEx"))
        return reinterpret_cast<LF27HookMsgFn>(sym);
    const char *rel[] = {
        "/usr/lib/libellekit.dylib",
        "/usr/lib/libsubstrate.dylib",
        "/usr/lib/libhooker.dylib",
        "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
    };
    Dl_info info = {};
    if (dladdr(reinterpret_cast<const void *>(&LF27FindHookMessageEx), &info) && info.dli_fname) {
        char base[1024];
        snprintf(base, sizeof(base), "%s", info.dli_fname);
        char *firstSlash = strrchr(base, '/');
        if (firstSlash && firstSlash != base) {
            *firstSlash = '\0';
            for (unsigned r = 0; r < sizeof(rel) / sizeof(rel[0]); ++r) {
                char jbCand[1280];
                snprintf(jbCand, sizeof(jbCand), "%s/.jbroot%s", base, rel[r]);
                if (LF27HookMsgFn fn = LF27TryHookMsgLib(jbCand)) return fn;
            }
        }
        snprintf(base, sizeof(base), "%s", info.dli_fname);
        for (int depth = 0; depth < 8; ++depth) {
            char *slash = strrchr(base, '/');
            if (!slash || slash == base) break;
            *slash = '\0';
            for (unsigned r = 0; r < sizeof(rel) / sizeof(rel[0]); ++r) {
                char candidate[1280];
                snprintf(candidate, sizeof(candidate), "%s%s", base, rel[r]);
                if (LF27HookMsgFn fn = LF27TryHookMsgLib(candidate)) return fn;
            }
        }
    }
    typedef const char *(*LF27JBRootFn)(const char *);
    LF27JBRootFn jbrootFn = reinterpret_cast<LF27JBRootFn>(dlsym(RTLD_DEFAULT, "jbroot"));
    if (jbrootFn) {
        for (unsigned r = 0; r < sizeof(rel) / sizeof(rel[0]); ++r) {
            const char *resolved = jbrootFn(rel[r]);
            if (resolved && resolved[0]) {
                if (LF27HookMsgFn fn = LF27TryHookMsgLib(resolved)) return fn;
            }
        }
    }
    const char *fallbacks[] = {
        "/var/jb/usr/lib/libellekit.dylib",
        "/var/jb/usr/lib/libsubstrate.dylib",
        "/var/jb/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
        "/usr/lib/libellekit.dylib",
        "/usr/lib/libsubstrate.dylib",
        "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
    };
    for (unsigned i = 0; i < sizeof(fallbacks) / sizeof(fallbacks[0]); ++i) {
        if (LF27HookMsgFn fn = LF27TryHookMsgLib(fallbacks[i])) return fn;
    }
    return nullptr;
}

static bool LF27HookObjCMethod(Class cls, SEL sel, IMP replacement, IMP *outOriginal) {
    if (!cls || !sel || !replacement || !outOriginal) return false;
    if (LF27HookMsgFn msHook = LF27FindHookMessageEx()) {
        msHook(cls, sel, replacement, outOriginal);
        if (*outOriginal) return true;
    }
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return false;
    IMP orig = method_getImplementation(m);
    if (!orig) return false;
    const char *types = method_getTypeEncoding(m);
    if (class_addMethod(cls, sel, replacement, types)) {
        *outOriginal = orig;
        return true;
    }
    *outOriginal = method_setImplementation(m, replacement);
    return *outOriginal != nullptr;
}

static void LF27BackendChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    (void)center; (void)observer; (void)name; (void)object; (void)info;
    dispatch_async(dispatch_get_main_queue(), ^{ [gManager requestRefresh]; });
}

static LF27ElementState *LF27State(id element) { return objc_getAssociatedObject(element, &gStateKey); }

static bool LF27Number(id value, double *out) {
    if (!value || !out || CFGetTypeID((__bridge CFTypeRef)value) != CFNumberGetTypeID()) return false;
    *out = [(NSNumber *)value doubleValue];
    return std::isfinite(*out);
}

static bool LF27ReadSavedState(LF27Policy::TorchState *out) {
    if (!out) return false;
    id raw = CFBridgingRelease(CFPreferencesCopyValue(CFSTR("LastOnState"), gStateDomain,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    if (![raw isKindOfClass:NSDictionary.class]) return false;
    double schema = 0; LF27Policy::TorchState s;
    if (!LF27Number(raw[@"schema"], &schema) || schema != 1 ||
        !LF27Number(raw[@"intensity"], &s.intensity) || !LF27Number(raw[@"width"], &s.width) ||
        !LF27Policy::valid(s)) return false;
    *out = s;
    return true;
}

static bool LF27WriteSavedState(LF27Policy::TorchState value) {
    if (!LF27Policy::valid(value)) return false;
    NSDictionary *record = @{@"schema": @1, @"intensity": @(value.intensity), @"width": @(value.width)};
    CFPreferencesSetValue(CFSTR("LastOnState"), (__bridge CFPropertyListRef)record, gStateDomain,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    return CFPreferencesSynchronize(gStateDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
}

static bool LF27ElementSuppressed(id element) {
    LF27ElementState *st = LF27State(element);
    if (st.hostSuppressed) return true;
    return element && gSelIsSuppressed && [element respondsToSelector:gSelIsSuppressed] &&
        ((bool(*)(id, SEL))objc_msgSend)(element, gSelIsSuppressed);
}

static bool LF27CanShowLocked(id, SEL) { return true; }
static bool LF27SuppressCoversheet(id, SEL) { return false; }
static bool LF27FixedOrientation(id, SEL) { return false; }

static bool LF27SuppressApp(id self, SEL cmd, NSString *bundle) {
    if (LF27Policy::cameraBundle(bundle.UTF8String)) return true;
    Method m = class_getInstanceMethod(gElementBase, cmd);
    return m ? ((bool(*)(id, SEL, id))method_getImplementation(m))(self, cmd, bundle) : false;
}

static void LF27SetSuppressed(id self, SEL cmd, bool suppressed) {
    @try {
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) ((void(*)(id, SEL, bool))method_getImplementation(m))(self, cmd, suppressed);
        LF27ElementState *state = LF27State(self);
        state.hostSuppressed = suppressed;
        if (suppressed) [state.manager flushTorchState];
        [state.manager requestRefresh];
    } @catch (NSException *e) { LF27RecordException(@"setSuppressed", e); }
}

static bool LF27ActiveRegistration(void) {
    id reg = gManager.registration;
    return reg && gSelIsValid && [reg respondsToSelector:gSelIsValid] &&
        ((bool(*)(id, SEL))objc_msgSend)(reg, gSelIsValid);
}

static void LF27AlertInvalidate(LF27ElementState *state, NSString *reason) {
    id token = state.alertAssertion;
    state.alertAssertion = nil;
    invalidate(token, reason);
}

static id LF27ActivityHost(id self, SEL) { return LF27State(self).activityHost; }
static void LF27SetActivityHost(id self, SEL, id host) {
    @try {
        LF27ElementState *s = LF27State(self);
        s.activityHost = host;
        if (host && s.manager.wasOn && !s.alertAssertion) {
            __weak LF27ElementState *weakState = s;
            dispatch_async(dispatch_get_main_queue(), ^{
                LF27ElementState *strong = weakState;
                if (strong && strong.activityHost && !strong.alertAssertion && strong.manager.wasOn && LF27ActiveRegistration())
                    [strong alert];
            });
        }
    } @catch (NSException *e) { LF27RecordException(@"setActivityHost", e); }
}
static id LF27GestureHost(id self, SEL) { return LF27State(self).gestureHandler; }
static void LF27SetGestureHost(id self, SEL, id host) { LF27State(self).gestureHandler = host; }
static bool LF27HasActivity(id, SEL) { return true; }
static id LF27CustomView(id self, SEL) { return LF27State(self).panel.view; }
static id LF27ClientIdentifier(id, SEL) { return @"com.apple.springboard"; }
static long long LF27CustomLayout(id, SEL) { return 0; }
static long long LF27LayoutOptions(id, SEL) { return 2; }
static bool LF27InhibitGesture(id self, SEL) {
    LF27ElementState *s = LF27State(self);
    return (s && s.currentLayoutMode == 3) || s.panel.isExpanded;
}

static void LF27SetLayoutMode(id self, SEL cmd, long long mode, long long reason) {
    @try {
        LF27ElementState *s = LF27State(self);
        long long prevMode = s ? s.currentLayoutMode : 0;
        if (s && prevMode == mode) {
            Method m = class_getInstanceMethod(gElementBase, cmd);
            if (m) ((void(*)(id, SEL, long long, long long))method_getImplementation(m))(self, cmd, mode, reason);
            return;
        }
        BOOL leavingExpanded = (prevMode == 3 && mode != 3);
        if (leavingExpanded) {
            // Never synchronously CFPreferencesSynchronize on frame 0 of collapse animation.
            [s.manager captureTorchState];
            [s.manager flushTorchStateAsync];
        }
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) ((void(*)(id, SEL, long long, long long))method_getImplementation(m))(self, cmd, mode, reason);
        if (!s) return;
        s.currentLayoutMode = mode;
        gLF27ExpandedActive = (mode == 3);
        if (mode == 3) {
            s.expandedAtTime = NSProcessInfo.processInfo.systemUptime;
            s.dismissRequested = NO;
            LF27ArmSpringWindow(1);
        } else if (leavingExpanded) {
            // Exact iOS 27.3 SBDynamicFlashlightActivityElement setLayoutMode:reason: (0x22aa597cc):
            // invalidate alerting assertion when leaving custom layoutMode 3, without prematurely calling
            // [panel setExpanded:NO] or scheduling an artificial delay before teardown.
            LF27ClearDirectTouch();
            LF27ArmSpringWindow(-1);
            LF27AlertInvalidate(s, @"LF27 host collapsed");
            if (s.expandedViaPreferredMode) {
                s.expandedViaPreferredMode = NO;
                setInteger(self, "setPreferredLayoutMode:", 2);
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"setLayoutMode", e); }
}

static void LF27Layout(id element, UIView *container) {
    if (![container isKindOfClass:UIView.class]) return;
    @try {
        LF27ElementState *state = LF27State(element);
        [state layoutInContainer:container];
    } @catch (NSException *e) { LF27RecordException(@"layout", e); }
}

static void LF27DidLayout(id self, SEL cmd, UIView *container) {
    @try {
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) ((void(*)(id, SEL, id))method_getImplementation(m))(self, cmd, container);
        LF27Layout(self, container);
    } @catch (NSException *e) { LF27RecordException(@"didLayout", e); }
}

static void LF27WillTransition(id self, SEL cmd, CGSize size, UIView *container, id coordinator) {
    @try {
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) ((void(*)(id, SEL, CGSize, id, id))method_getImplementation(m))(self, cmd, size, container, coordinator);
        LF27ElementState *s = LF27State(self);
        if (!s || ![container isKindOfClass:UIView.class]) return;
        s.container = container;
        BOOL hasValidSize = std::isfinite(size.width) && std::isfinite(size.height) && size.width > 0 && size.height > 0;
        BOOL expanding = hasValidSize
            ? (fmin(size.width, size.height) > 150.0 && fmax(size.width, size.height) > 180.0)
            : (s.currentLayoutMode == 3);
        gLF27ExpandedActive = expanding;
        LF27ArmSpringWindow(expanding ? 1 : -1);
        if (expanding) {
            s.expandedAtTime = NSProcessInfo.processInfo.systemUptime;
            s.dismissRequested = NO;
        }

        // Keep panel frontmost inside container so no sibling/system subview intercepts 2D adjustment touches.
        UIView *panel = s.panel.view;
        if (panel && ![panel isDescendantOfView:container]) {
            void (^setupBlock)(void) = ^{
                [panel removeFromSuperview];
                [container addSubview:panel];
                [container bringSubviewToFront:panel];
                CGSize desired = s.panel.preferredContentSize;
                if (std::isfinite(desired.width) && std::isfinite(desired.height) && desired.width > 0 && desired.height > 0) {
                    CGPoint center = LF27VisibleCenterInContainer(container, size, desired, NO);
                    panel.bounds = CGRectMake(0, 0, desired.width, desired.height);
                    panel.center = center;
                }
                panel.alpha = 0.0;
                panel.hidden = !s.panel.isReady || !s.panel.available;
            };
            if (gUIViewSupportsNoRetarget && gSelNoRetarget) {
                ((void(*)(id, SEL, id))objc_msgSend)(UIView.class, gSelNoRetarget, setupBlock);
            } else {
                [UIView performWithoutAnimation:setupBlock];
            }
        } else if (panel && expanding) {
            [container bringSubviewToFront:panel];
        }

        if ([coordinator conformsToProtocol:@protocol(UIViewControllerTransitionCoordinator)]) {
            NSUInteger token = ++s.transitionToken;
            s.transitioning = YES;
            __weak id weakElement = self;
            __weak UIView *weakContainer = container;
            __weak LF27ElementState *weakState = s;
            [(id<UIViewControllerTransitionCoordinator>)coordinator animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                (void)context;
                void (^layoutBlock)(void) = ^{
                    LF27ElementState *st = weakState;
                    UIView *c = weakContainer;
                    if (!st || !c || st.transitionToken != token) return;
                    [st applyTransitionLayoutInContainer:c targetSize:size expanding:expanding];
                };
                // Exact iOS 27.3 contentProviderWillTransitionToSize: (0x22aa59c90):
                // decompose geometric animation types so CA State 0 <-> State 1 syncs with container spring.
                if (gUIViewSupportsDecompGeom && gSelDecompGeom) {
                    ((void(*)(id, SEL, bool, id))objc_msgSend)(UIView.class, gSelDecompGeom, true, layoutBlock);
                } else {
                    layoutBlock();
                }
            } completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
                (void)context;
                LF27ElementState *st = weakState;
                if (!st || st.transitionToken != token) return;
                st.transitioning = NO;
                LF27Layout(weakElement, weakContainer);
                if (expanding) {
                    CFAbsoluteTime now = NSProcessInfo.processInfo.systemUptime;
                    if (gLF27LastExpandDiagTime == 0.0 || (now - gLF27LastExpandDiagTime) >= 3.0) {
                        gLF27LastExpandDiagTime = now;
                        LF27WriteDiag(@"expanded", @"Dynamic Island expanded transition completed", nil);
                    }
                }
                if (st.currentLayoutMode != 3 && !st.manager.wasOn && st.manager.state == st) {
                    [st.manager dropElement:@"LF27 off and collapsed"];
                }
            }];
        } else {
            [s applyTransitionLayoutInContainer:container targetSize:size expanding:expanding];
            LF27Layout(self, container);
            if (!expanding && !s.manager.wasOn && s.manager.state == s) {
                [s.manager dropElement:@"LF27 off and collapsed"];
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"willTransition", e); }
}

static NSDirectionalEdgeInsets LF27Outsets(id self, SEL cmd, long long mode, NSDirectionalEdgeInsets suggested, NSDirectionalEdgeInsets maximum) {
    @try {
        if (mode == 3) {
            LF27ElementState *s = LF27State(self);
            id host = gSelLayoutHost ? ((id(*)(id, SEL))objc_msgSend)(self, gSelLayoutHost) : get(self, "layoutHost");
            if (host && s) {
                if (!s.edgeOutsetsChecked) {
                    s.edgeOutsetsChecked = YES;
                    s.edgeOutsetsSupported = object(host, "edgeOutsetsForSize:", @encode(NSDirectionalEdgeInsets), {@encode(CGSize)});
                }
                if (s.edgeOutsetsSupported && gSelEdgeOutsetsForSize) {
                    CGSize size = s.panel.preferredContentSize;
                    if (std::isfinite(size.width) && std::isfinite(size.height) && size.width > 0 && size.height > 0)
                        return ((NSDirectionalEdgeInsets(*)(id, SEL, CGSize))objc_msgSend)(host, gSelEdgeOutsetsForSize, size);
                }
            }
        }
        Method m = class_getInstanceMethod(gElementBase, cmd);
        if (m) return ((NSDirectionalEdgeInsets(*)(id, SEL, long long, NSDirectionalEdgeInsets, NSDirectionalEdgeInsets))method_getImplementation(m))(self, cmd, mode, suggested, maximum);
    } @catch (NSException *e) { LF27RecordException(@"outsets", e); }
    return suggested;
}

static bool LF27Concentric(id self, SEL cmd, id view, long long mode) {
    @try {
        if (view == LF27State(self).panel.view) return false;
        Method m = class_getInstanceMethod(gElementBase, cmd);
        return m ? ((bool(*)(id, SEL, id, long long))method_getImplementation(m))(self, cmd, view, mode) : false;
    } @catch (NSException *e) {
        LF27RecordException(@"concentric", e);
        return false;
    }
}

static bool LF27CreateElementClass(NSString **outError) {
    if (gElementClass) return true;
    gElementBase = NSClassFromString(@"SBSystemApertureProvidedContentElement");
    if (!gElementBase) {
        if (outError) *outError = @"SBSystemApertureProvidedContentElement class missing";
        return false;
    }
    struct Required { const char *name, *ret; std::initializer_list<const char *> args; };
    Required required[] = {
        {"initWithIdentifier:contentProvider:", "@", {"@", "@"}},
        {"setLayoutMode:reason:", "v", {"q", "q"}},
        {"layoutHostContainerViewDidLayoutSubviews:", "v", {"@"}},
        {"contentProviderWillTransitionToSize:inContainerView:transitionCoordinator:", "v", {@encode(CGSize), "@", "@"}},
        {"preferredEdgeOutsetsForLayoutMode:suggestedOutsets:maximumOutsets:", @encode(NSDirectionalEdgeInsets), {"q", @encode(NSDirectionalEdgeInsets), @encode(NSDirectionalEdgeInsets)}},
        {"setMinimumSupportedLayoutMode:", "v", {"q"}},
        {"setMaximumSupportedLayoutMode:", "v", {"q"}},
        {"setPreferredLayoutMode:", "v", {"q"}},
        {"layoutHost", "@", {}},
        {"layoutMode", "q", {}},
    };
    for (const auto &r : required) {
        if (!method(gElementBase, sel_registerName(r.name), r.ret, r.args)) {
            if (outError) *outError = [NSString stringWithFormat:@"Missing/mismatched element ABI: %s", r.name];
            return false;
        }
    }
    if (NSClassFromString(@"LF27ActivityElement")) {
        if (outError) *outError = @"LF27ActivityElement class name already exists";
        return false;
    }
    Class cls = objc_allocateClassPair(gElementBase, "LF27ActivityElement", 0);
    if (!cls) {
        if (outError) *outError = @"objc_allocateClassPair returned nil";
        return false;
    }
    bool ok = true;
    auto add = [&](const char *name, IMP imp, const char *types) {
        ok = class_addMethod(cls, sel_registerName(name), imp, types) && ok;
    };
    auto overrideBase = [&](const char *name, IMP imp) {
        Method m = class_getInstanceMethod(gElementBase, sel_registerName(name));
        if (!m) { ok = false; return; }
        add(name, imp, method_getTypeEncoding(m));
    };
    auto overrideOptional = [&](const char *name, IMP imp, const char *ret, std::initializer_list<const char *> args, const char *fallbackTypes) {
        if (method(gElementBase, sel_registerName(name), ret, args))
            overrideBase(name, imp);
        else if (fallbackTypes)
            add(name, imp, fallbackTypes);
    };

    add("hasActivityBehavior", (IMP)LF27HasActivity, "B@:");
    add("activityHost", (IMP)LF27ActivityHost, "@@:");
    add("setActivityHost:", (IMP)LF27SetActivityHost, "v@:@");
    add("gestureHandler", (IMP)LF27GestureHost, "@@:");
    add("setGestureHandler:", (IMP)LF27SetGestureHost, "v@:@");
    add("customView", (IMP)LF27CustomView, "@@:");
    overrideOptional("clientIdentifier", (IMP)LF27ClientIdentifier, "@", {}, "@@:");
    overrideOptional("_canShowWhileLocked", (IMP)LF27CanShowLocked, "B", {}, "B@:");
    overrideOptional("shouldSuppressElementWhileOnCoversheet", (IMP)LF27SuppressCoversheet, "B", {}, "B@:");
    const char *cameraSelector = "shouldSuppressElementWhilePresentingAppWithBundleId:";
    overrideOptional(cameraSelector, (IMP)LF27SuppressApp, "B", {"@"}, "B@:@");
    if (method(gElementBase, sel_registerName("setSuppressed:"), "v", {"B"}))
        overrideBase("setSuppressed:", (IMP)LF27SetSuppressed);
    add("isFixedInOrientation", (IMP)LF27FixedOrientation, "B@:");
    add("systemApertureCustomLayout", (IMP)LF27CustomLayout, "q@:");
    overrideOptional("systemApertureLayoutCustomizingOptions", (IMP)LF27LayoutOptions, "q", {}, "q@:");
    add("inhibitSystemPanGesture", (IMP)LF27InhibitGesture, "B@:");
    add("inhibitSystemLongPressGesture", (IMP)LF27InhibitGesture, "B@:");
    overrideBase("setLayoutMode:reason:", (IMP)LF27SetLayoutMode);
    overrideBase("layoutHostContainerViewDidLayoutSubviews:", (IMP)LF27DidLayout);
    overrideBase("contentProviderWillTransitionToSize:inContainerView:transitionCoordinator:", (IMP)LF27WillTransition);
    overrideBase("preferredEdgeOutsetsForLayoutMode:suggestedOutsets:maximumOutsets:", (IMP)LF27Outsets);
    if (method(gElementBase, sel_registerName("isProvidedViewConcentric:inLayoutMode:"), "B", {"@", "q"}))
        overrideBase("isProvidedViewConcentric:inLayoutMode:", (IMP)LF27Concentric);

    for (NSString *name in @[@"SAActivityBehavior", @"SBSystemApertureGestureCustomizing", @"SBSystemApertureContextProviding", @"SBSystemApertureLayoutCustomizing", @"SBSystemApertureSuppressible"]) {
        Protocol *p = NSProtocolFromString(name);
        if (p) class_addProtocol(cls, p);
    }
    if (!ok) {
        objc_disposeClassPair(cls);
        if (outError) *outError = @"Failed to register methods on LF27ActivityElement";
        return false;
    }
    objc_registerClassPair(cls);
    gElementClass = cls;
    return true;
}

@implementation LF27ElementState
- (void)cancelSystemResizeGesture {
    id handler = self.gestureHandler;
    if (handler && self.element && gSelCancelResize && [handler respondsToSelector:gSelCancelResize]) {
        ((void(*)(id, SEL, id))objc_msgSend)(handler, gSelCancelResize, self.element);
    }
}

- (void)dismissExpanded:(NSString *)reason {
    if (!self.element) return;
    @try {
        if (self.panel.isInteracting && ![reason isEqualToString:@"LF27 off timeout"]) return;
        self.dismissRequested = YES;
        ++self.outsideDismissToken;
        LF27ClearDirectTouch();
        LF27ArmSpringWindow(-1);
        LF27AlertInvalidate(self, reason ?: @"LF27 close requested");
        if (self.expandedViaPreferredMode || integer(self.element, "preferredLayoutMode") != 2) {
            self.expandedViaPreferredMode = NO;
            setInteger(self.element, "setPreferredLayoutMode:", 2);
        }
        id host = gSelLayoutHost ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelLayoutHost) : get(self.element, "layoutHost");
        if (host && gSelSetPreferredLayoutModeReason && [host respondsToSelector:gSelSetPreferredLayoutModeReason]) {
            ((void(*)(id, SEL, long long, long long))objc_msgSend)(host, gSelSetPreferredLayoutModeReason, 2LL, 3LL);
        }
        if (host && gSelLayoutModeDidInvalidate && [host respondsToSelector:gSelLayoutModeDidInvalidate])
            ((void(*)(id, SEL, id))objc_msgSend)(host, gSelLayoutModeDidInvalidate, self.element);
        else
            set(host, "preferredLayoutModeDidInvalidateForLayoutSpecifier:", self.element);
        if (!self.manager.wasOn && !self.transitioning && self.currentLayoutMode != 3) {
            [self.manager dropElement:@"LF27 dismissed while off"];
        }
    } @catch (NSException *e) { LF27RecordException(@"dismissExpanded", e); }
}

- (void)alertWithUserEscalation:(BOOL)fromUserTap {
    @try {
        self.dismissRequested = NO;
        ++self.outsideDismissToken;
        LF27ArmSpringWindow(1);
        LF27AlertInvalidate(self, @"LF27 replace alert");
        id host = self.activityHost;
        if (object(host, "alertWithReason:implicitlyDismissable:", "@", {"@", "B"}))
            self.alertAssertion = ((id(*)(id, SEL, id, bool))objc_msgSend)(host, sel_registerName("alertWithReason:implicitlyDismissable:"), @"LF27 system torch on", true);
        else if (object(host, "alertWithReason:", "@", {"@"}))
            self.alertAssertion = ((id(*)(id, SEL, id))objc_msgSend)(host, sel_registerName("alertWithReason:"), @"LF27 system torch on");
        id token = self.alertAssertion;
        if (token && object(token, "addInvalidationBlock:", "v", {"@?"})) {
            __weak LF27ElementState *weakSelf = self; __weak id weakToken = token;
            void (^block)(id, NSString *) = ^(id assertion, NSString *reason) {
                (void)assertion; (void)reason; id expected = weakToken;
                dispatch_async(dispatch_get_main_queue(), ^{
                    LF27ElementState *s = weakSelf;
                    if (s && expected && s.alertAssertion == expected) {
                        s.alertAssertion = nil;
                        if (s.panel.isInteracting) {
                            // Never auto-collapse mid-drag when alert assertion timer elapses.
                            [s alert];
                        } else {
                            [s dismissExpanded:@"LF27 alert invalidated"];
                        }
                    }
                });
            };
            ((void(*)(id, SEL, id))objc_msgSend)(token, sel_registerName("addInvalidationBlock:"), block);
        }
        [self cancelSystemResizeGesture];
        if (fromUserTap) {
            id layoutHost = gSelLayoutHost ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelLayoutHost) : get(self.element, "layoutHost");
            if (layoutHost && gSelExpandFromUserAction && [layoutHost respondsToSelector:gSelExpandFromUserAction]) {
                ((bool(*)(id, SEL))objc_msgSend)(layoutHost, gSelExpandFromUserAction);
            }
        }
        // Match 27.3: keep preferredLayoutMode == 2 so alerting expands natively and outside taps collapse.
        // On iOS 17 builds where alertWithReason: alone keeps compact/minimal mode (especially when detached),
        // escalate preferredLayoutMode for the lifetime of this interaction (and reset to 2 immediately on dismiss).
        __weak LF27ElementState *weakSelf = self;
        __weak id weakToken = token;
        dispatch_async(dispatch_get_main_queue(), ^{
            LF27ElementState *s = weakSelf;
            if (!s || !s.element || s.dismissRequested || s.currentLayoutMode == 3) return;
            if (weakToken && s.alertAssertion != weakToken) return;
            if (!fromUserTap && !s.alertAssertion) return;
            LF27ArmSpringWindow(1);
            s.expandedViaPreferredMode = YES;
            setInteger(s.element, "setPreferredLayoutMode:", 3);
            id layoutHost = gSelLayoutHost ? ((id(*)(id, SEL))objc_msgSend)(s.element, gSelLayoutHost) : get(s.element, "layoutHost");
            if (fromUserTap && layoutHost && gSelExpandFromUserAction && [layoutHost respondsToSelector:gSelExpandFromUserAction]) {
                ((bool(*)(id, SEL))objc_msgSend)(layoutHost, gSelExpandFromUserAction);
            }
            if (layoutHost && gSelSetPreferredLayoutModeReason && [layoutHost respondsToSelector:gSelSetPreferredLayoutModeReason]) {
                ((void(*)(id, SEL, long long, long long))objc_msgSend)(layoutHost, gSelSetPreferredLayoutModeReason, 3LL, 3LL);
            }
            if (layoutHost && gSelLayoutModeDidInvalidate && [layoutHost respondsToSelector:gSelLayoutModeDidInvalidate])
                ((void(*)(id, SEL, id))objc_msgSend)(layoutHost, gSelLayoutModeDidInvalidate, s.element);
            else
                set(layoutHost, "preferredLayoutModeDidInvalidateForLayoutSpecifier:", s.element);
        });
    } @catch (NSException *e) { LF27RecordException(@"alert", e); }
}

- (void)alert {
    [self alertWithUserEscalation:NO];
}

- (void)expandFromUserTap {
    if (!self.element) return;
    if (self.currentLayoutMode == 3 && self.panel.isExpanded) return;
    CFAbsoluteTime now = NSProcessInfo.processInfo.systemUptime;
    if ((now - self.lastExpandTapTime) < 0.35) return;
    self.lastExpandTapTime = now;
    ++gLF27TapExpandHits;
    [self alertWithUserEscalation:YES];
}

- (void)tap:(UITapGestureRecognizer *)tap {
    if (tap.state == UIGestureRecognizerStateRecognized) {
        [self expandFromUserTap];
    }
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)context {
    (void)change;
    if (context != &gPanelKVO) {
        [super observeValueForKeyPath:key ofObject:obj change:change context:context];
        return;
    }
    if (self.settingLayout) return;
    @try {
        if ([key isEqualToString:@"expanded"]) {
            if (!self.panel.expanded && (self.currentLayoutMode == 3 || integer(self.element, "layoutMode") == 3))
                [self dismissExpanded:@"LF27 off timeout"];
            return;
        }
        if ([key isEqualToString:@"preferredContentSize"]) {
            CGSize cur = self.panel.preferredContentSize;
            BOOL interacting = self.panel.isInteracting;
            CGFloat minDelta = interacting ? 3.0 : 0.5;
            if (fabs(cur.width - self.lastPreferredSize.width) < minDelta &&
                fabs(cur.height - self.lastPreferredSize.height) < minDelta) return;
            CFAbsoluteTime now = NSProcessInfo.processInfo.systemUptime;
            if (interacting && (now - self.lastOutsetInvalidateTime) < 0.050) return;
            self.lastPreferredSize = cur;
            self.lastOutsetInvalidateTime = now;
        }
        id host = gSelLayoutHost ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelLayoutHost) : get(self.element, "layoutHost");
        if (host && gSelOutsetsDidInvalidate && [host respondsToSelector:gSelOutsetsDidInvalidate])
            ((void(*)(id, SEL, id))objc_msgSend)(host, gSelOutsetsDidInvalidate, self.element);
        else
            set(host, "preferredEdgeOutsetsDidInvalidateForLayoutSpecifier:", self.element);
        [self.container setNeedsLayout];
    } @catch (NSException *e) { LF27RecordException(@"panelKVO", e); }
}

- (void)applyTransitionLayoutInContainer:(UIView *)container targetSize:(CGSize)size expanding:(BOOL)expanding {
    UIView *panel = self.panel.view;
    if (!container || !panel) return;
    CGSize desired = self.panel.preferredContentSize;
    if (std::isfinite(desired.width) && std::isfinite(desired.height) && desired.width > 0 && desired.height > 0) {
        CGPoint center = LF27VisibleCenterInContainer(container, size, desired, YES);
        panel.bounds = CGRectMake(0, 0, desired.width, desired.height);
        panel.center = center;
    }
    UIView *leading = self.cachedLeadingView ?: (gSelLeadingView && [self.element respondsToSelector:gSelLeadingView] ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelLeadingView) : nil);
    if ([leading isKindOfClass:UIView.class]) self.cachedLeadingView = leading;
    UIView *minimal = self.cachedMinimalView ?: (gSelMinimalView && [self.element respondsToSelector:gSelMinimalView] ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelMinimalView) : nil);
    if ([minimal isKindOfClass:UIView.class]) self.cachedMinimalView = minimal;

    BOOL suppressed = LF27ElementSuppressed(self.element);
    BOOL canShow = expanding && self.panel.isReady && self.panel.available && !suppressed;
    self.cachedLeadingView.alpha = expanding ? 0.0 : 1.0;
    self.cachedLeadingView.userInteractionEnabled = !expanding;
    self.cachedMinimalView.alpha = expanding ? 0.0 : 1.0;
    self.cachedMinimalView.userInteractionEnabled = !expanding;
    panel.hidden = !self.panel.isReady || !self.panel.available || suppressed;
    panel.alpha = canShow ? 1.0 : 0.0;
    panel.userInteractionEnabled = canShow;
    if (canShow) {
        [container bringSubviewToFront:panel];
        LF27EnsureExpandedInteractionReady(container, panel);
    }

    // Exact iOS 27.3 _layoutContentViewInContainerView: (0x22aa59a0c..0x22aa59a60):
    // trigger CA State 0 <-> State 1 inside the transition coordinator's alongside animation block.
    if (self.panel.isReady && self.panel.expanded != canShow) {
        self.settingLayout = YES;
        [self.panel setExpanded:canShow];
        self.settingLayout = NO;
    }
}

- (void)layoutInContainer:(UIView *)container {
    @try {
        self.container = container;
        long long mode = self.currentLayoutMode ?: integer(self.element, "layoutMode");
        BOOL expanded = mode == 3;
        UIView *panel = self.panel.view;
        if (!panel) return;
        if (panel.superview != container) { [panel removeFromSuperview]; [container addSubview:panel]; }
        if (expanded) [container bringSubviewToFront:panel];
        CGSize desired = self.panel.preferredContentSize;
        CGRect bounds = container.bounds;
        if (!std::isfinite(desired.width) || !std::isfinite(desired.height) || desired.width <= 0 || desired.height <= 0 ||
            !std::isfinite(bounds.origin.x) || !std::isfinite(bounds.origin.y) ||
            !std::isfinite(bounds.size.width) || !std::isfinite(bounds.size.height) ||
            bounds.size.width <= 0 || bounds.size.height <= 0) {
            panel.hidden = YES; panel.userInteractionEnabled = NO; return;
        }
        BOOL displayAllowed = !container.window || container.window.screen == UIScreen.mainScreen;
        if (!displayAllowed) { self.manager.presentationSuppressed = YES; [self.manager requestRefresh]; }
        BOOL suppressed = LF27ElementSuppressed(self.element) || !displayAllowed;
        // Keep full unclipped panel size centered inside the visible SystemAperture container (matching iOS 27.3
        // in both portrait and rotated landscape where SAUIElementView contentView bounds may remain untransposed).
        CGRect targetBounds = CGRectMake(0, 0, desired.width, desired.height);
        if (!CGRectEqualToRect(panel.bounds, targetBounds)) panel.bounds = targetBounds;
        CGPoint targetCenter = LF27VisibleCenterInContainer(container, CGSizeZero, desired, NO);
        if (fabs(panel.center.x - targetCenter.x) > 0.01 || fabs(panel.center.y - targetCenter.y) > 0.01)
            panel.center = targetCenter;

        UIView *leading = self.cachedLeadingView ?: (gSelLeadingView && [self.element respondsToSelector:gSelLeadingView] ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelLeadingView) : nil);
        if ([leading isKindOfClass:UIView.class]) self.cachedLeadingView = leading;
        UIView *minimal = self.cachedMinimalView ?: (gSelMinimalView && [self.element respondsToSelector:gSelMinimalView] ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelMinimalView) : nil);
        if ([minimal isKindOfClass:UIView.class]) self.cachedMinimalView = minimal;

        if (!self.transitioning) {
            BOOL canShow = expanded && self.panel.isReady && self.panel.available && !suppressed;
            if (self.panel.isReady && self.panel.expanded != canShow) {
                if (canShow) ++gLF27ExpandHits;
                self.settingLayout = YES;
                [self.panel setExpanded:canShow];
                self.settingLayout = NO;
            }
            panel.hidden = !canShow;
            panel.alpha = canShow ? 1.0 : 0.0;
            panel.userInteractionEnabled = canShow;
            self.cachedLeadingView.alpha = expanded ? 0.0 : 1.0;
            self.cachedLeadingView.userInteractionEnabled = !expanded;
            self.cachedMinimalView.alpha = expanded ? 0.0 : 1.0;
            self.cachedMinimalView.userInteractionEnabled = !expanded;
            if (canShow) LF27EnsureExpandedInteractionReady(container, panel);
        }

        if (!expanded) {
            if (self.lastSensorShadowVisible) {
                self.lastSensorShadowVisible = NO;
                self.lastShadowBounds = CGRectZero;
                [self.panel setSensorShadowApertureFrame:CGRectZero visible:NO];
            }
            self.sensorShadowQueried = NO;
            return;
        }
        // Hardware cutout never moves mid-drag; skip sensor-shadow IPC queries during active finger drags.
        if (self.panel.isInteracting && !self.transitioning) return;

        // Exact iOS 27.3 updateOrientation (0x22a72a744): hide top sensor-obstruction shadow in landscape
        // where the Dynamic Island cutout sits beside the panel rather than obstructing the top beam.
        BOOL isLandscape = LF27IsLandscapeContainer(container, LF27FindApertureContainer(container));
        if (isLandscape) {
            if (self.lastSensorShadowVisible || !self.lastSensorShadowLandscape) {
                self.lastSensorShadowVisible = NO;
                self.lastSensorShadowLandscape = YES;
                self.lastShadowBounds = CGRectZero;
                [self.panel setSensorShadowApertureFrame:CGRectZero visible:NO];
            }
            self.sensorShadowQueried = NO;
            return;
        }
        if (self.lastSensorShadowLandscape) {
            self.lastSensorShadowLandscape = NO;
            self.sensorShadowQueried = NO;
        }

        if (self.sensorShadowQueried && CGRectEqualToRect(bounds, self.lastShadowBounds)) return;
        self.sensorShadowQueried = YES;
        self.lastShadowBounds = bounds;

        if (!self.sensorHostResolved) {
            self.sensorHostResolved = YES;
            id provider = gSelViewProvider && [self.element respondsToSelector:gSelViewProvider]
                ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelViewProvider) : get(self.element, "viewProvider");
            id host = gSelLayoutHost ? ((id(*)(id, SEL))objc_msgSend)(self.element, gSelLayoutHost) : get(self.element, "layoutHost");
            const char *region = "sensorRegionObstructingViewProvider:inContentView:";
            const char *alternate = "sensorRegionInContentView:fromViewProvider:";
            if ((!object(host, region, @encode(CGRect), {"@", "@"}) && !object(host, alternate, @encode(CGRect), {"@", "@"})) ||
                !object(host, "viewProviderShouldMakeSensorShadowVisible:", "B", {"@"})) {
                id aperture = get(UIApplication.sharedApplication, "systemApertureControllerForMainDisplay");
                host = ivarObject(aperture, "_systemApertureViewController");
            }
            BOOL reverse = !object(host, region, @encode(CGRect), {"@", "@"});
            const char *chosen = reverse ? alternate : region;
            self.sensorProvider = provider;
            self.sensorHost = host;
            self.sensorRegionReverse = reverse;
            self.sensorRegionSel = (provider && object(host, chosen, @encode(CGRect), {"@", "@"})) ? sel_registerName(chosen) : nullptr;
            self.sensorShadowVisibleSupported = self.sensorRegionSel && object(host, "viewProviderShouldMakeSensorShadowVisible:", "B", {"@"});
            self.sensorShadowOpacitySupported = provider && object(host, "viewProviderSensorShadowOpacityFactor:", "d", {"@"});
        }

        id host = self.sensorHost;
        id provider = self.sensorProvider;
        BOOL visible = host && provider && self.sensorRegionSel && self.sensorShadowVisibleSupported && gSelSensorShadowVisible &&
            ((bool(*)(id, SEL, id))objc_msgSend)(host, gSelSensorShadowVisible, provider);
        CGRect obstruction = CGRectZero;
        if (visible) {
            obstruction = ((CGRect(*)(id, SEL, id, id))objc_msgSend)(
                host, self.sensorRegionSel, self.sensorRegionReverse ? panel : provider, self.sensorRegionReverse ? provider : panel);
        }
        if (visible && (CGRectIsNull(obstruction) || CGRectIsInfinite(obstruction) || CGRectIsEmpty(obstruction) ||
            !std::isfinite(obstruction.origin.x) || !std::isfinite(obstruction.origin.y) ||
            !std::isfinite(obstruction.size.width) || !std::isfinite(obstruction.size.height))) visible = NO;
        self.lastSensorShadowVisible = visible;
        [self.panel setSensorShadowApertureFrame:obstruction visible:visible];
        if (!self.panel.isReady) { self.manager.presentationSuppressed = YES; [self.manager requestRefresh]; }
        if (visible && self.sensorShadowOpacitySupported && gSelSensorShadowOpacity) {
            double factor = ((double(*)(id, SEL, id))objc_msgSend)(host, gSelSensorShadowOpacity, provider);
            if (std::isfinite(factor) && gCAPortalLayerClass)
                for (CALayer *layer in panel.layer.sublayers)
                    if ([layer isKindOfClass:gCAPortalLayerClass])
                        layer.opacity = (float)fmax(0, fmin(1, factor));
        }
    } @catch (NSException *e) { LF27RecordException(@"layoutInContainer", e); }
}

- (void)dealloc {
    if (_observesPanel) {
        [_panel removeObserver:self forKeyPath:@"preferredContentSize" context:&gPanelKVO];
        [_panel removeObserver:self forKeyPath:@"expanded" context:&gPanelKVO];
    }
    invalidate(_alertAssertion, @"LF27 element released");
    [_panel.view removeFromSuperview];
}
@end

static id LF27CAProvider(NSBundle *bundle, NSString *name) {
    @try {
        Class cls = NSClassFromString(@"SBUISystemApertureCAPackageContentProvider");
        if (!method(cls, sel_registerName("initWithURL:"), "@", {"@"}) ||
            !method(cls, sel_registerName("setIntrinsicPackageSize:"), "v", {@encode(CGSize)}) ||
            !method(cls, sel_registerName("setState:animated:"), "B", {"@", "B"}) ||
            !method(cls, sel_registerName("providedView"), "@", {})) return nil;
        NSURL *url = [bundle URLForResource:name withExtension:@"ca"];
        if (!url) return nil;
        id provider = [(id<LF27PrivateInitializers>)[cls alloc] initWithURL:url];
        if (!provider) return nil;
        ((void(*)(id, SEL, CGSize))objc_msgSend)(provider, sel_registerName("setIntrinsicPackageSize:"), CGSizeMake(110.0 / 3.0, 110.0 / 3.0));
        if (![get(provider, "providedView") isKindOfClass:UIView.class]) return nil;
        return provider;
    } @catch (NSException *e) {
        LF27RecordException(@"caProvider", e);
        return nil;
    }
}

static void LF27UpdateCA(id provider, NSString *state) {
    if (!provider || !state) return;
    if (gSelSetCAState && [provider respondsToSelector:gSelSetCAState])
        ((bool(*)(id, SEL, id, bool))objc_msgSend)(provider, gSelSetCAState, state, true);
}

static id LF27MainWindowScene(void) {
    id app = UIApplication.sharedApplication;
    const char *selectors[] = {"_mainDisplayWindowScene", "embeddedDisplayWindowScene", "activeDisplayWindowScene", "_windowScene"};
    for (unsigned i = 0; i < sizeof(selectors) / sizeof(selectors[0]); ++i) {
        id scene = get(app, selectors[i]);
        if (!scene) continue;
        if (object(scene, "isMainDisplayWindowScene", "B") && object(scene, "isExternalDisplayWindowScene", "B")) {
            if (LF27Policy::mainDisplay(boolean(scene, "isMainDisplayWindowScene"),
                                        boolean(scene, "isExternalDisplayWindowScene")))
                return scene;
            continue;
        }
        return scene;
    }
    id connected = get(app, "connectedScenes");
    if ([connected isKindOfClass:NSSet.class]) {
        id fallback = nil;
        for (id scene in (NSSet *)connected) {
            if (object(scene, "isExternalDisplayWindowScene", "B") && boolean(scene, "isExternalDisplayWindowScene"))
                continue;
            id ctrl = get(scene, "systemApertureController");
            if (object(ctrl, "registerElement:", "@", {"@"})) {
                if (object(scene, "isMainDisplayWindowScene", "B") && boolean(scene, "isMainDisplayWindowScene"))
                    return scene;
                if (!fallback) fallback = scene;
            }
        }
        if (fallback) return fallback;
    }
    return nil;
}

static id LF27ApertureController(void) {
    id cached = gCachedApertureController;
    if (cached) return cached;
    id app = UIApplication.sharedApplication;
    id controller = get(app, "systemApertureControllerForMainDisplay");
    if (object(controller, "registerElement:", "@", {"@"})) {
        gCachedApertureController = controller;
        return controller;
    }
    id scene = LF27MainWindowScene();
    id sceneController = get(scene, "systemApertureController");
    if (object(sceneController, "registerElement:", "@", {"@"})) {
        gCachedApertureController = sceneController;
        return sceneController;
    }
    return nil;
}

@implementation LF27ActivityManager
- (instancetype)init {
    if ((self = [super init])) {
        LF27Policy::TorchState restored;
        if (LF27ReadSavedState(&restored)) _lastOn.restore(restored);
        _width = _lastOn.value.width;
        _savedIntensity = _lastOn.value.intensity;
    }
    return self;
}

- (void)scheduleTorchStateSave {
    [self.persistenceTimer invalidate];
    NSTimeInterval delay = MAX(0.0, _lastOn.deadline - NSProcessInfo.processInfo.systemUptime);
    __weak LF27ActivityManager *weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:delay repeats:NO block:^(NSTimer *fired) {
        LF27ActivityManager *s = weakSelf;
        if (!s || s.persistenceTimer != fired) return;
        if (s->_lastOn.due(NSProcessInfo.processInfo.systemUptime)) [s flushTorchStateAsync];
        else [s scheduleTorchStateSave];
    }];
    timer.tolerance = LF27Policy::persistenceTolerance;
    self.persistenceTimer = timer;
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSDefaultRunLoopMode];
}

- (void)captureTorchState {
    double actual = 0;
    BOOL avail = (gSelIsAvailable && gSelIsOverheated)
        ? (((bool(*)(id, SEL))objc_msgSend)(self.torch, gSelIsAvailable) && !((bool(*)(id, SEL))objc_msgSend)(self.torch, gSelIsOverheated))
        : (boolean(self.torch, "isAvailable") && !boolean(self.torch, "isOverheated"));
    BOOL ready = self.started && !self.terminating && self.writesEnabled && LF27ActiveRegistration() &&
        self.state.panel.isReady && !LF27ElementSuppressed(self.element) && LF27ApertureController() &&
        self.state.container.window && self.state.container.window.screen == UIScreen.mainScreen &&
        avail && [self readBrightness:&actual];
    if (_lastOn.observe({actual, self.width}, ready, NSProcessInfo.processInfo.systemUptime)) {
        self.savedIntensity = _lastOn.value.intensity;
        [self scheduleTorchStateSave];
    }
}

- (void)flushTorchState {
    [self.persistenceTimer invalidate];
    self.persistenceTimer = nil;
    if (!_lastOn.dirty) return;
    if (LF27WriteSavedState(_lastOn.value)) _lastOn.didSave();
    else NSLog(@"[LF27] Plugin last-on preferences sync failed; retained dirty snapshot");
}

- (void)flushTorchStateAsync {
    [self.persistenceTimer invalidate];
    self.persistenceTimer = nil;
    if (!_lastOn.dirty) return;
    LF27Policy::TorchState snapshot = _lastOn.value;
    _lastOn.didSave();
    dispatch_async(LF27BackgroundQueue(), ^{
        LF27WriteSavedState(snapshot);
    });
}

- (void)panelWillBeginInteraction {
    ++self.state.outsideDismissToken;
    ++gLF27PanBegins;
    [self.state cancelSystemResizeGesture];
    id alert = self.state.alertAssertion;
    if (alert && gSelResetAlertTimer && [alert respondsToSelector:gSelResetAlertTimer]) {
        ((void(*)(id, SEL))objc_msgSend)(alert, gSelResetAlertTimer);
        self.lastAlertResetTime = NSProcessInfo.processInfo.systemUptime;
    }
}

- (void)policyEnvironmentChanged {
    if (!NSThread.isMainThread) {
        __weak LF27ActivityManager *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf policyEnvironmentChanged]; });
        return;
    }
    if (!self.started) { [self start]; return; }
    double actual = 0;
    BOOL eligible = !self.terminating && self.writesEnabled && LF27ApertureController() &&
        boolean(self.torch, "isAvailable") && !boolean(self.torch, "isOverheated") &&
        [self readBrightness:&actual] && actual > 0;
    if (_recovery.consume(self.presentationSuppressed, eligible)) self.presentationSuppressed = NO;
    [self requestRefresh];
}

- (void)disableCoverage {
    LF27CancelPendingHWWrites();
    if (!self.coveragePublished) return;
    self.coveragePublished = NO;
    BOOL published = LF27PublishBeamWidth(self.width, false);
    double actual = 0;
    if (published && !self.terminating && self.started && boolean(self.torch, "isAvailable") &&
        !boolean(self.torch, "isOverheated") && [self readBrightness:&actual] && actual > 0)
        [self setBrightness:actual];
}

- (void)startFromUserAction {
    if (self.started || self.terminating) return;
    self.retries = 0;
    [self start];
}

- (id)ensureHardwareBound {
    if (!NSThread.isMainThread || !self.torch) return nil;
    if (!gIvarTorchFlashlight) {
        gIvarTorchFlashlight = class_getInstanceVariable([self.torch class], "_flashlight");
    }
    if (!gCachedTorchQueue) {
        id torchQueue = ivarObject(self.torch, "_flashlightQueue");
        Class osQueueCls = NSClassFromString(@"OS_dispatch_queue");
        if (torchQueue && osQueueCls && [torchQueue isKindOfClass:osQueueCls]) {
            gCachedTorchQueue = (dispatch_queue_t)torchQueue;
        }
    }
    id hw = gIvarTorchFlashlight ? object_getIvar(self.torch, gIvarTorchFlashlight) : ivarObject(self.torch, "_flashlight");
    if (!hw) return nil;
    if (hw != self.observedFlashlight) {
        if (self.observingHardware && self.observedFlashlight) {
            @try {
                [self.observedFlashlight removeObserver:self forKeyPath:@"flashlightLevel" context:&gHardwareKVO];
            } @catch (NSException *) {}
            self.observingHardware = NO;
        }
        self.observedFlashlight = hw;
        gHWFlashlightClass = [hw class];
        gHWAsyncSetterSupported = object(hw, "setFlashlightLevel:withError:", "B", {"f", "^@"});
        if (self.started && !self.terminating) {
            @try {
                [hw addObserver:self forKeyPath:@"flashlightLevel" options:0 context:&gHardwareKVO];
                self.observingHardware = YES;
            } @catch (NSException *exception) {
                NSLog(@"[LF27] Hardware KVO unavailable: %@; setter and SBUI observer remain active", exception.name);
            }
        }
    }
    return hw;
}

- (void)start {
    if (self.started || self.terminating) return;
    @try {
        // Install hooks eagerly once SBUIFlashlightController is loaded so user flashlight toggles
        // can wake up startFromUserAction even if startup retries happened before first unlock.
        NSString *hookError = nil;
        LF27InstallHooks(&hookError);

        Class cls = NSClassFromString(@"SBUIFlashlightController");
        self.torch = get(cls, "sharedInstance");
        BOOL valid = object(self.torch, "level", "Q") && object(self.torch, "isAvailable", "B") &&
            object(self.torch, "isOverheated", "B") && object(self.torch, "_setFlashlightLevel:", "v", {"f"}) &&
            object(self.torch, "turnFlashlightOnForReason:", "v", {"@"}) && object(self.torch, "turnFlashlightOffForReason:", "v", {"@"}) &&
            object(self.torch, "addObserver:", "v", {"@"}) && object(self.torch, "removeObserver:", "v", {"@"});
        id aperture = LF27ApertureController();
        NSString *elemError = nil;
        BOOL elemOK = LF27CreateElementClass(&elemError);
        if (!valid || !aperture || !elemOK) {
            NSString *why = !valid ? @"SBUIFlashlightController ABI unavailable"
                          : !aperture ? @"systemApertureControllerForMainDisplay not ready yet"
                          : (elemError ?: @"element class creation failed");
            if (++self.retries <= 30) {
                LF27WriteDiag(@"start-retry", why, @{@"retries": @(self.retries)});
                __weak LF27ActivityManager *weakSelf = self;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{ [weakSelf start]; });
            } else {
                LF27WriteDiag(@"start-failed", why, @{@"retries": @(self.retries)});
                NSLog(@"[LF27] Integration deferred until user action: %@", why);
            }
            return;
        }
        hookError = nil;
        if (!LF27InstallHooks(&hookError)) {
            LF27WriteDiag(@"hooks-failed", hookError ?: @"hook installation failed", nil);
            NSLog(@"[LF27] Integration disabled: %@", hookError);
            return;
        }
        self.started = YES;
        self.writesEnabled = YES;
        gIvarTorchFlashlight = self.torch ? class_getInstanceVariable([self.torch class], "_flashlight") : nullptr;
        id hardware = [self ensureHardwareBound];
        LF27TorchBridgeConfigureBrightness(LF27BrightnessSet, LF27BrightnessRead, (__bridge void *)self);
        set(self.torch, "addObserver:", self);
        LF27PublishBeamWidth(self.width, false);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self,
            LF27BackendChanged, CFSTR(LF27_STATUS_CHANNEL), nullptr, CFNotificationSuspensionBehaviorDeliverImmediately);
        LF27WriteDiag(@"started", hardware ? @"integration active (hw bound)" : @"integration active (hw lazy)", nil);
        [self refresh];
    } @catch (NSException *e) {
        LF27RecordException(@"start-exception", e);
    }
}

- (bool)readBrightness:(double *)value {
    if (!value || !NSThread.isMainThread || !self.torch) return false;
    id hw = [self ensureHardwareBound];
    if (hw) {
        SEL levelSel = gSelHWFlashlightLevel ?: sel_registerName("flashlightLevel");
        if ((gHWFlashlightClass && [hw class] == gHWFlashlightClass) || object(hw, "flashlightLevel", "f")) {
            float actual = ((float(*)(id, SEL))objc_msgSend)(hw, levelSel);
            if (std::isfinite(actual) && actual >= 0 && actual <= 1) {
                *value = actual;
                return true;
            }
        }
    }
    if (object(self.torch, "level", "Q")) {
        unsigned long long lvl = ((unsigned long long(*)(id, SEL))objc_msgSend)(self.torch, gSelTorchLevel ?: sel_registerName("level"));
        *value = (lvl == 0) ? 0.0 : fmin(1.0, (double)lvl / 4.0);
        if (lvl > 0 && !self.pendingAsyncReadFollowup && self.started && !self.terminating) {
            self.pendingAsyncReadFollowup = YES;
            __weak LF27ActivityManager *weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(150 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                LF27ActivityManager *s = weakSelf;
                if (!s) return;
                s.pendingAsyncReadFollowup = NO;
                if (s.started && !s.terminating) [s requestRefresh];
            });
        }
        return true;
    }
    return false;
}

- (bool)setBrightness:(double)value {
    if (!self.writesEnabled || !NSThread.isMainThread || !std::isfinite(value) || value < 0 || value > 1 || !self.torch) return false;
    if (self.started && gSelSetFlashlightLevel && gSelIsAvailable && gSelIsOverheated) {
        if (value > 0 && (!((bool(*)(id, SEL))objc_msgSend)(self.torch, gSelIsAvailable) ||
                          ((bool(*)(id, SEL))objc_msgSend)(self.torch, gSelIsOverheated))) return false;
        ((void(*)(id, SEL, float))objc_msgSend)(self.torch, gSelSetFlashlightLevel, (float)value);
        return true;
    }
    if (!object(self.torch, "_setFlashlightLevel:", "v", {"f"}) ||
        (value > 0 && (!boolean(self.torch, "isAvailable") || boolean(self.torch, "isOverheated")))) return false;
    ((void(*)(id, SEL, float))objc_msgSend)(self.torch, sel_registerName("_setFlashlightLevel:"), (float)value);
    return true;
}

- (void)requestRefresh {
    if (!NSThread.isMainThread) {
        __weak LF27ActivityManager *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf requestRefresh]; });
        return;
    }
    if (self.pendingRefresh || self.terminating) return;
    self.pendingRefresh = YES;
    __weak LF27ActivityManager *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        LF27ActivityManager *s = weakSelf;
        s.pendingRefresh = NO;
        [s refresh];
    });
}

- (void)flashlightLevelDidChange:(unsigned long long)level {
    if (level > 0 && LF27ShouldSuppressHardwareEcho()) return;
    if (self.applyingPanelWrite) return;
    [self requestRefresh];
}
- (void)flashlightAvailabilityDidChange:(bool)available {
    if (available) [self policyEnvironmentChanged]; else [self requestRefresh];
}
- (void)flashlightOverheatedDidChange:(bool)overheated {
    if (!overheated) [self policyEnvironmentChanged]; else [self requestRefresh];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)context {
    if (context == &gHardwareKVO) {
        if (!LF27ShouldSuppressHardwareEcho()) [self requestRefresh];
        return;
    }
    [super observeValueForKeyPath:key ofObject:obj change:change context:context];
}

- (void)refresh {
    if (!self.started || self.refreshing || self.terminating) return;
    self.refreshing = YES;
    @try {
        double brightness = 0;
        BOOL available = (gSelIsAvailable && gSelIsOverheated)
            ? (((bool(*)(id, SEL))objc_msgSend)(self.torch, gSelIsAvailable) && !((bool(*)(id, SEL))objc_msgSend)(self.torch, gSelIsOverheated))
            : (boolean(self.torch, "isAvailable") && !boolean(self.torch, "isOverheated"));
        BOOL readable = [self readBrightness:&brightness];
        unsigned long long level = ((unsigned long long(*)(id, SEL))objc_msgSend)(self.torch, gSelTorchLevel ?: sel_registerName("level"));
        BOOL on = readable ? brightness > 0 : level != 0;
        if (readable) LF27TorchBridgeBrightnessDidChange(brightness);
        BOOL rising = readable && on && !self.wasOn;
        BOOL falling = readable && !on && self.wasOn;
        if (readable) self.wasOn = on;
        if (rising) { self.presentationSuppressed = NO; _recovery.newOnCycle(); }
        if (on || falling) self.powerOnDeadline = 0;
        if (falling) [self flushTorchState];

        // Idle fast path: when torch is OFF and no element/coverage is active, skip all IPC/host lookups.
        if (!on && !self.element && !self.coveragePublished) {
            self.stockPreempted = NO;
            return;
        }

        LF27BackendStatus admission = {};
        BOOL backendBound = LF27ReadBackendStatus(&admission) && (admission.flags & LF27StatusBound) && admission.error == LF27ErrorNone;
        self.backendWasBound = backendBound;
        BOOL displayReady = LF27ApertureController() != nil;
        if (self.state && !self.state.panel.isReady) self.presentationSuppressed = YES;
        BOOL admitted = LF27Policy::canPresent(available, readable, self.writesEnabled, self.presentationSuppressed) && displayReady;
        if (!admitted && self.element) {
            self.presentationSuppressed = YES;
            [self dropElement:@"LF27 unavailable, non-main host or rejected panel"];
        } else if (!admitted && on) {
            [self restoreStockActivityIfNeeded];
        }
        if (!on) [self disableCoverage];
        BOOL newRegistration = NO;
        if (admitted && on && !self.element) {
            LF27PanelController *panel = [[LF27PanelController alloc] initWithResourceBundle:self.bundle];
            [panel loadViewIfNeeded];
            // Single compact icon on the left only; omit trailing provider so the right side stays empty/pure black.
            id leading = panel.isReady ? LF27CAProvider(self.bundle, @"Flashlight-Leading-D83") : nil;
            id minimal = leading ? LF27CAProvider(self.bundle, @"Flashlight-Leading-D83") : nil;
            Class cpClass = NSClassFromString(@"SBUISystemApertureContentProvider");
            if (panel.isReady && leading &&
                method(cpClass, sel_registerName("setLeadingContentViewProvider:"), "v", {"@"})) {
                id cp = [[cpClass alloc] init];
                set(cp, "setLeadingContentViewProvider:", leading);
                set(cp, "setMinimalContentViewProvider:", minimal ?: leading);
                // Must pass an SAElementIdentifying object (not NSString) to initWithIdentifier:contentProvider:.
                id identifier = LF27MakeIdentifier();
                id element = [(id<LF27PrivateInitializers>)[gElementClass alloc] initWithIdentifier:identifier contentProvider:cp];
                if (!element) {
                    self.presentationSuppressed = YES;
                    LF27WriteDiag(@"element-init-nil", @"initWithIdentifier:contentProvider: returned nil", nil);
                    [self restoreStockActivityIfNeeded];
                } else {
                    LF27ElementState *state = [LF27ElementState new];
                    state.element = element; state.manager = self;
                    state.panel = panel; state.leading = leading; state.minimal = minimal;
                    panel.delegate = self;
                    objc_setAssociatedObject(element, &gStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    setInteger(element, "setMinimumSupportedLayoutMode:", 1);
                    setInteger(element, "setMaximumSupportedLayoutMode:", 3);
                    // Exact iOS 27.3 SBDynamicFlashlightActivityElement (0x22aa591c0):
                    // preferredLayoutMode stays compact (2); alerting expands to custom (3) so outside tap collapses.
                    setInteger(element, "setPreferredLayoutMode:", 2);
                    [panel setExpanded:NO];
                    [panel addObserver:state forKeyPath:@"preferredContentSize" options:0 context:&gPanelKVO];
                    [panel addObserver:state forKeyPath:@"expanded" options:0 context:&gPanelKVO];
                    state.observesPanel = YES;
                    NSMutableArray *providers = [NSMutableArray arrayWithObject:leading];
                    if (minimal) [providers addObject:minimal];
                    for (id p in providers) {
                        UIView *view = get(p, "providedView");
                        view.userInteractionEnabled = YES;
                        [view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:state action:@selector(tap:)]];
                    }
                    self.state = state;
                    self.element = element;
                    gLF27ElementActive = true;
                    LF27ArmSpringWindow(1);
                    id host = LF27ApertureController();
                    self.registration = ((id(*)(id, SEL, id))objc_msgSend)(host, sel_registerName("registerElement:"), element);
                    newRegistration = LF27ActiveRegistration();
                    if (!newRegistration) {
                        self.presentationSuppressed = YES;
                        LF27WriteDiag(@"register-rejected", @"registerElement: returned invalid assertion", nil);
                        [self dropElement:@"LF27 host rejected registration"];
                    } else {
                        if (object(self.registration, "addInvalidationBlock:", "v", {"@?"})) {
                            __weak LF27ActivityManager *weakSelf = self; __weak id weakRegistration = self.registration;
                            void (^block)(id, NSString *) = ^(id assertion, NSString *reason) {
                                (void)assertion; (void)reason; id expected = weakRegistration;
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    LF27ActivityManager *s = weakSelf;
                                    if (s && expected && s.registration == expected) {
                                        s.presentationSuppressed = YES;
                                        [s dropElement:@"LF27 host invalidated activity"];
                                    }
                                });
                            };
                            ((void(*)(id, SEL, id))objc_msgSend)(self.registration, sel_registerName("addInvalidationBlock:"), block);
                        }
                    }
                }
            } else {
                self.presentationSuppressed = YES;
                NSString *reason = panel.failureReason.localizedDescription
                    ?: (!leading ? @"leading CA provider nil" : @"SBUISystemApertureContentProvider ABI mismatch");
                LF27WriteDiag(@"panel-create-failed", reason, nil);
                NSLog(@"[LF27] Native panel/CA provider refused; preserving stock activity: %@", reason);
                [self restoreStockActivityIfNeeded];
            }
        }
        if (self.state) {
            BOOL suppressed = LF27ElementSuppressed(self.element);
            [self.state.panel updateIntensity:brightness width:self.width on:on available:available && readable && !suppressed];
            NSString *caState = !available ? @"unavailable" : on ? @"ON" : @"OFF";
            if (![caState isEqualToString:self.state.lastCAState]) {
                self.state.lastCAState = caState;
                LF27UpdateCA(self.state.leading, caState);
                if (self.state.minimal) LF27UpdateCA(self.state.minimal, caState);
            }
            if (suppressed) {
                [self disableCoverage];
            } else if (on && LF27ActiveRegistration() && !self.coveragePublished) {
                if (LF27PublishBeamWidth(self.width, true)) {
                    self.coveragePublished = YES;
                    if (backendBound) {
                        ++gLF27RefreshHits;
                        self.suppressHardwareRefreshUntil = NSProcessInfo.processInfo.systemUptime + 0.18;
                        self.applyingPanelWrite = YES;
                        @try {
                            [self setBrightness:brightness];
                        } @finally {
                            self.applyingPanelWrite = NO;
                        }
                    }
                }
            }
            if ((rising || newRegistration) && !suppressed && !self.state.alertAssertion) [self.state alert];
            [self captureTorchState];
            if (!on && !self.state.panel.expanded) [self dropElement:@"LF27 torch off"];
        }
        [self suppressStockIfReplaced];
    } @catch (NSException *e) {
        self.presentationSuppressed = YES;
        LF27RecordException(@"refresh-exception", e);
        [self dropElement:@"LF27 exception fail-safe"];
    } @finally {
        self.refreshing = NO;
    }
}

- (void)applyHardwareIntensity:(double)intensity width:(double)width {
    if (!self.started || self.terminating || !self.writesEnabled || !LF27ActiveRegistration() ||
        !self.state.panel.isReady || LF27ElementSuppressed(self.element)) return;
    if (!self.coveragePublished || fabs(width - self.lastHWWidth) >= 0.004) {
        if (LF27PublishBeamWidth(width, true)) self.coveragePublished = YES;
    }
    BOOL ok = NO;
    CFAbsoluteTime now = NSProcessInfo.processInfo.systemUptime;
    self.suppressHardwareRefreshUntil = now + 0.18;
    self.applyingPanelWrite = YES;
    @try {
        ok = LF27SetTorchBrightness(intensity);
    } @finally {
        self.applyingPanelWrite = NO;
    }
    if (!ok) {
        self.writesEnabled = NO;
        [self dropElement:@"LF27 continuous setter unavailable"];
        return;
    }
    self.lastHWIntensity = intensity;
    self.lastHWWidth = width;
    self.lastHWWriteTime = now;
    self.width = width;
}

- (void)enqueueAsyncHardwareIntensity:(double)intensity width:(double)width {
    id hw = [self ensureHardwareBound];
    if (!hw || !gSelHWSetFlashlightLevel) {
        [self applyHardwareIntensity:intensity width:width];
        return;
    }
    CFAbsoluteTime now = NSProcessInfo.processInfo.systemUptime;
    BOOL interacting = self.state.panel.isInteracting;
    double prevI = self.lastHWIntensity;
    self.suppressHardwareRefreshUntil = now + 0.30;
    self.lastHWIntensity = intensity;
    self.lastHWWidth = width;
    self.lastHWWriteTime = now;
    self.width = width;

    bool shouldDispatch = false;
    double dispatchAfterDelay = 0.0;
    uint64_t gen = 0;
    bool needBeam = !self.coveragePublished;
    pthread_mutex_lock(&gHWStateMutex);
    gHWPendingIntensity = intensity;
    gHWPendingWidth = width;
    if (needBeam || gHWLastCommittedWidth < 0.0 || fabs(width - gHWLastCommittedWidth) >= 0.004)
        gHWPendingNeedBeam = true;
    bool intensityDeltaSmall = (interacting && !gHWPendingNeedBeam && gHWLastCommittedIntensity >= 0.0 &&
                                fabs(intensity - gHWLastCommittedIntensity) < 0.008);
    if (!intensityDeltaSmall) {
        gHWPendingValid = true;
    }
    gen = gHWGeneration;
    if (!gHWWorkerActive && gHWPendingValid) {
        double delaySec = 0.0;
        if (interacting && !needBeam && gHWLastDispatchTime > 0.0 && fabs(intensity - prevI) < 0.12) {
            double elapsed = now - gHWLastDispatchTime;
            if (elapsed < 0.045) delaySec = 0.045 - elapsed;
        }
        if (delaySec >= 0.004) {
            if (!gHWWorkerScheduled) {
                gHWWorkerScheduled = true;
                dispatchAfterDelay = delaySec;
                shouldDispatch = true;
            }
        } else {
            gHWWorkerActive = true;
            gHWWorkerScheduled = false;
            gHWLastDispatchTime = now;
            shouldDispatch = true;
        }
    }
    pthread_mutex_unlock(&gHWStateMutex);

    if (!shouldDispatch) return;
    __weak LF27ActivityManager *weakSelf = self;
    __weak id weakHW = hw;
    dispatch_queue_t q = gCachedTorchQueue ?: LF27HWQueue();
    BOOL fromTimer = (dispatchAfterDelay > 0.0);
    dispatch_block_t runWorker = ^{
        pthread_mutex_lock(&gHWStateMutex);
        if (fromTimer) {
            if (!gHWWorkerScheduled || gHWWorkerActive || !gHWPendingValid || gHWGeneration != gen) {
                gHWWorkerScheduled = false;
                pthread_mutex_unlock(&gHWStateMutex);
                return;
            }
            gHWWorkerScheduled = false;
            gHWWorkerActive = true;
        }
        pthread_mutex_unlock(&gHWStateMutex);

        for (;;) {
            double reqI = 0.0, reqW = 0.0;
            bool publishBeam = false;
            pthread_mutex_lock(&gHWStateMutex);
            if (!gHWPendingValid || gHWGeneration != gen) {
                gHWWorkerActive = false;
                pthread_mutex_unlock(&gHWStateMutex);
                return;
            }
            reqI = gHWPendingIntensity;
            reqW = gHWPendingWidth;
            publishBeam = gHWPendingNeedBeam;
            gHWPendingValid = false;
            gHWPendingNeedBeam = false;
            gHWLastDispatchTime = NSProcessInfo.processInfo.systemUptime;
            pthread_mutex_unlock(&gHWStateMutex);

            if (publishBeam) {
                if (LF27PublishBeamWidth(reqW, true)) {
                    pthread_mutex_lock(&gHWStateMutex);
                    if (gHWGeneration == gen) gHWLastCommittedWidth = reqW;
                    pthread_mutex_unlock(&gHWStateMutex);
                    LF27ActivityManager *s = weakSelf;
                    if (s) s.coveragePublished = YES;
                }
            }
            id strongHW = weakHW;
            if (!strongHW || !gSelHWSetFlashlightLevel) {
                pthread_mutex_lock(&gHWStateMutex);
                gHWWorkerActive = false;
                pthread_mutex_unlock(&gHWStateMutex);
                return;
            }
            NSError *err = nil;
            BOOL ok = ((BOOL(*)(id, SEL, float, NSError *__autoreleasing *))objc_msgSend)(
                strongHW, gSelHWSetFlashlightLevel, (float)reqI, &err);
            if (ok) {
                pthread_mutex_lock(&gHWStateMutex);
                if (gHWGeneration == gen) gHWLastCommittedIntensity = reqI;
                pthread_mutex_unlock(&gHWStateMutex);
            } else {
                pthread_mutex_lock(&gHWStateMutex);
                gHWWorkerActive = false;
                pthread_mutex_unlock(&gHWStateMutex);
                dispatch_async(dispatch_get_main_queue(), ^{
                    LF27ActivityManager *s = weakSelf;
                    if (s && s.started && !s.terminating) [s requestRefresh];
                });
                return;
            }
        }
    };
    if (fromTimer) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(dispatchAfterDelay * (double)NSEC_PER_SEC)), q, runWorker);
    } else {
        dispatch_async(q, runWorker);
    }
}

- (void)panelRequestedIntensity:(double)intensity width:(double)width {
    @try {
        if (!self.started || self.terminating || !std::isfinite(intensity) || !std::isfinite(width) ||
            intensity < 0 || intensity > 1 || width < 0 || width > 1) return;
        if (intensity <= 0) {
            self.pendingHWFlush = NO;
            LF27CancelPendingHWWrites();
            [self panelRequestedPower:NO];
            return;
        }
        if (!self.writesEnabled || !LF27ActiveRegistration() || !self.state.panel.isReady ||
            LF27ElementSuppressed(self.element) || !LF27ApertureController()) return;
        CFAbsoluteTime now = NSProcessInfo.processInfo.systemUptime;
        if (!self.wasOn && now > self.powerOnDeadline) return;

        self.width = width;
        if (now - self.lastAlertResetTime >= 0.5) {
            self.lastAlertResetTime = now;
            id alert = self.state.alertAssertion;
            if (alert && gSelResetAlertTimer && [alert respondsToSelector:gSelResetAlertTimer])
                ((void(*)(id, SEL))objc_msgSend)(alert, gSelResetAlertTimer);
        }
        BOOL interacting = self.state.panel.isInteracting;
        if (!interacting && (now - self.lastDragCaptureTime >= 0.15 ||
            fabs(intensity - _lastOn.value.intensity) >= 0.005 ||
            fabs(width - _lastOn.value.width) >= 0.005)) {
            self.lastDragCaptureTime = now;
            [self captureTorchState];
        }

        // Skip redundant hardware writes when values barely changed.
        if (self.coveragePublished && fabs(intensity - self.lastHWIntensity) < 0.004 &&
            fabs(width - self.lastHWWidth) < 0.004 && (now - self.lastHWWriteTime) < 0.25) {
            return;
        }

        // Fast path: dispatch coalesced AVFlashlight & Darwin beam IPC completely off the main thread
        // onto SBUIFlashlightController._flashlightQueue so 120Hz UIKit/CA drag never stalls on mediaserverd XPC.
        if (gHWAsyncSetterSupported && gSelHWSetFlashlightLevel) {
            self.pendingHWFlush = NO;
            [self enqueueAsyncHardwareIntensity:intensity width:width];
            return;
        }

        // Fallback if AVFlashlight direct setter is unavailable: cap synchronous main-thread writes to ~25Hz.
        if (!self.coveragePublished || (now - self.lastHWWriteTime) >= 0.040) {
            self.pendingHWFlush = NO;
            [self applyHardwareIntensity:intensity width:width];
        } else {
            self.pendingHWIntensity = intensity;
            self.pendingHWWidth = width;
            if (!self.pendingHWFlush) {
                self.pendingHWFlush = YES;
                __weak LF27ActivityManager *weakSelf = self;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(42 * NSEC_PER_MSEC)), dispatch_get_main_queue(), ^{
                    LF27ActivityManager *s = weakSelf;
                    if (!s || !s.pendingHWFlush) return;
                    s.pendingHWFlush = NO;
                    [s applyHardwareIntensity:s.pendingHWIntensity width:s.pendingHWWidth];
                    [s captureTorchState];
                });
            }
        }
    } @catch (NSException *e) { LF27RecordException(@"panelRequestedIntensity", e); }
}

- (void)panelRequestedPower:(BOOL)on {
    @try {
        if (!self.started || self.terminating) return;
        self.pendingHWFlush = NO;
        LF27CancelPendingHWWrites();
        if (!on) {
            [self captureTorchState]; [self flushTorchStateAsync]; self.powerOnDeadline = 0;
            if (LF27PublishBeamWidth(self.width, false)) self.coveragePublished = NO;
            set(self.torch, "turnFlashlightOffForReason:", @"LiquidFlashlight27 native panel");
            [self requestRefresh];
            return;
        }
        if (!self.writesEnabled || !LF27ActiveRegistration() || !self.state.panel.isReady ||
            LF27ElementSuppressed(self.element) || !LF27ApertureController() ||
            !boolean(self.torch, "isAvailable") || boolean(self.torch, "isOverheated")) return;
        if (LF27PublishBeamWidth(self.width, true)) self.coveragePublished = YES;
        self.powerOnDeadline = NSProcessInfo.processInfo.systemUptime + 0.5;
        set(self.torch, "turnFlashlightOnForReason:", @"LiquidFlashlight27 native panel");
        self.suppressHardwareRefreshUntil = NSProcessInfo.processInfo.systemUptime + 0.18;
        self.applyingPanelWrite = YES;
        BOOL ok = NO;
        @try {
            ok = LF27SetTorchBrightness(self.savedIntensity);
        } @finally {
            self.applyingPanelWrite = NO;
        }
        if (!ok) {
            self.writesEnabled = NO;
            [self dropElement:@"LF27 power-on setter rejected"];
        }
        [self requestRefresh];
    } @catch (NSException *e) { LF27RecordException(@"panelRequestedPower", e); }
}

- (void)dropElement:(NSString *)reason {
    @try {
        gLF27ElementActive = false;
        gLF27ExpandedActive = false;
        gLF27SpringWindowMode = 0;
        LF27ClearDirectTouch();
        self.pendingHWFlush = NO;
        LF27CancelPendingHWWrites();
        id old = self.registration; self.registration = nil;
        LF27ElementState *state = self.state; self.state = nil;
        state.settingLayout = YES;
        LF27AlertInvalidate(state, reason);
        [state.panel setExpanded:NO];
        [state.panel invalidate];
        [state.panel.view removeFromSuperview];
        state.panel.delegate = nil;
        invalidate(old, reason);
        self.element = nil;
        BOOL shouldRestoreStock = (old != nil || self.stockPreempted);
        self.stockPreempted = NO;
        id stock = self.stockManager;
        if (shouldRestoreStock && stock && gOriginalStockLevel && object(self.torch, "level", "Q")) {
            unsigned long long level = ((unsigned long long(*)(id, SEL))objc_msgSend)(self.torch, gSelTorchLevel ?: sel_registerName("level"));
            if (old || level > 0) {
                gInStockLevel = true;
                @try {
                    gOriginalStockLevel(stock, sel_registerName("flashlightLevelDidChange:"), level);
                } @finally {
                    gInStockLevel = false;
                }
            }
        }
        if (self.coveragePublished && !self.terminating && self.started) {
            self.coveragePublished = NO;
            double actual = 0;
            if (LF27PublishBeamWidth(self.width, false) && [self readBrightness:&actual] && actual > 0)
                [self setBrightness:actual];
        }
    } @catch (NSException *e) { LF27RecordException(@"dropElement", e); }
}

- (void)suppressStockIfReplaced {
    if (!LF27ActiveRegistration() || !self.state.panel.isReady) return;
    id token = ivarObject(self.stockManager, "_flashlightActivityAssertion");
    invalidate(token, @"LF27 verified custom activity owns presentation");
}

- (void)restoreStockActivityIfNeeded {
    if (!self.stockPreempted) return;
    self.stockPreempted = NO;
    id stock = self.stockManager;
    if (!stock || !gOriginalStockLevel || !self.torch) return;
    unsigned long long level = ((unsigned long long(*)(id, SEL))objc_msgSend)(self.torch, gSelTorchLevel ?: sel_registerName("level"));
    if (level > 0) {
        gInStockLevel = true;
        @try {
            gOriginalStockLevel(stock, sel_registerName("flashlightLevelDidChange:"), level);
        } @finally {
            gInStockLevel = false;
        }
    }
}

- (void)stop {
    if (self.terminating) return;
    // Capture while registration/panel and lifecycle admission are still intact.
    if (self.started) [self captureTorchState];
    [self flushTorchState]; // Synchronous: do not lose the pending debounce on exit.
    [self dropElement:@"LF27 SpringBoard lifecycle stop"];
    self.terminating = YES; self.started = NO;
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self, CFSTR(LF27_STATUS_CHANNEL), nullptr);
    set(self.torch, "removeObserver:", self);
    if (self.observingHardware) {
        [self.observedFlashlight removeObserver:self forKeyPath:@"flashlightLevel" context:&gHardwareKVO];
        self.observingHardware = NO;
    }
    self.observedFlashlight = nil;
    LF27TorchBridgeConfigureBrightness(nullptr, nullptr, nullptr);
}
@end

static bool LF27BrightnessSet(double value, void *context) { return [(__bridge LF27ActivityManager *)context setBrightness:value]; }
static bool LF27BrightnessRead(double *value, void *context) { return [(__bridge LF27ActivityManager *)context readBrightness:value]; }

static void LF27HardwareSetter(id self, SEL cmd, float level) {
    gOriginalSetLevel(self, cmd, level);
    if (level > 0 && LF27ShouldSuppressHardwareEcho()) return;
    if (gManager && gManager.applyingPanelWrite) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!gManager || gManager.terminating) return;
        if (!gManager.started) [gManager startFromUserAction];
        if (self == gManager.torch) [gManager requestRefresh];
    });
}

static void LF27StockLevel(id self, SEL cmd, unsigned long long level) {
    if (gInStockLevel) {
        gOriginalStockLevel(self, cmd, level);
        return;
    }
    if (gManager) {
        gManager.stockManager = self;
        if (level > 0 && !gManager.started && !gManager.terminating && NSThread.isMainThread) {
            [gManager startFromUserAction];
        }
    }
    // Extra safety preemption: when our plugin is started and eligible to own presentation,
    // block SBFlashlightActivityManager from flashing a stock capsule frame on torch-on;
    // if registration or panel creation later fails, restoreStockActivityIfNeeded replays this safely.
    if (level > 0 && gManager && gManager.started && !gManager.terminating &&
        gManager.writesEnabled && !gManager.presentationSuppressed && LF27ApertureController()) {
        gManager.stockPreempted = YES;
        if (LF27ShouldSuppressHardwareEcho() || gManager.applyingPanelWrite) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gManager) {
                gManager.stockManager = self;
                [gManager requestRefresh];
            }
        });
        return;
    }
    if (level == 0 && gManager) gManager.stockPreempted = NO;
    gOriginalStockLevel(self, cmd, level);
    if (level > 0 && gManager && LF27ActiveRegistration() && gManager.state.panel.isReady)
        [gManager suppressStockIfReplaced];
    if (level > 0 && LF27ShouldSuppressHardwareEcho()) return;
    if (gManager && gManager.applyingPanelWrite) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!gManager || gManager.terminating) return;
        gManager.stockManager = self;
        if (!gManager.started) [gManager startFromUserAction];
        [gManager requestRefresh];
    });
}

static bool LF27InstallHooks(NSString **outError) {
    LF27InitHotSelectors();
    Class torch = NSClassFromString(@"SBUIFlashlightController");
    Class stock = NSClassFromString(@"SBFlashlightActivityManager");
    SEL torchSEL = sel_registerName("_setFlashlightLevel:");
    SEL stockSEL = sel_registerName("flashlightLevelDidChange:");
    if (!gOriginalSetLevel) {
        if (!method(torch, torchSEL, "v", {"f"})) {
            if (outError) *outError = @"SBUIFlashlightController _setFlashlightLevel: ABI mismatch";
            return false;
        }
        if (!LF27HookObjCMethod(torch, torchSEL, (IMP)LF27HardwareSetter, (IMP *)&gOriginalSetLevel)) {
            if (outError) *outError = @"Failed to hook SBUIFlashlightController _setFlashlightLevel:";
            return false;
        }
    }
    if (!gOriginalStockLevel && method(stock, stockSEL, "v", {"Q"})) {
        LF27HookObjCMethod(stock, stockSEL, (IMP)LF27StockLevel, (IMP *)&gOriginalStockLevel);
    }
    // iOS 27.3 TallRect (~71.33pt continuous corner radius) target fed directly into SpringBoard's native spring
    // description (no global setIDCornerRadius: setter clamping that fights spring interpolation).
    Class descCls = NSClassFromString(@"SBSAContainerViewDescription");
    SEL crSEL = sel_registerName("cornerRadius");
    if (!gOriginalContainerDescCornerRadius && descCls && method(descCls, crSEL, "d", {})) {
        gDescHasBounds = method(descCls, gSelDescIdentity, "@", {}) && method(descCls, gSelDescBounds, @encode(CGRect), {});
        if (gDescHasBounds) {
            LF27HookObjCMethod(descCls, crSEL, (IMP)LF27ContainerDescCornerRadius, (IMP *)&gOriginalContainerDescCornerRadius);
        }
    }
    // iOS 27.3 SBSystemApertureSettings popToCustom elastic expand (response=0.40, dampingRatio=0.78)
    // and crisp compact collapse (response=0.36, dampingRatio=0.86), strictly scoped to our transition window.
    Class settingsCls = NSClassFromString(@"SBSystemApertureSettings");
    if (settingsCls) {
        SEL customTrSEL = sel_registerName("customInterfaceElementTransitionSettings");
        if (!gOriginalCustomTransitionSettings && method(settingsCls, customTrSEL, "@", {})) {
            LF27HookObjCMethod(settingsCls, customTrSEL, (IMP)LF27SettingsCustomTransition, (IMP *)&gOriginalCustomTransitionSettings);
        }
        SEL popTrSEL = sel_registerName("popToCustomInterfaceElementTransitionSettings");
        if (!gOriginalPopToCustomTransitionSettings && method(settingsCls, popTrSEL, "@", {})) {
            LF27HookObjCMethod(settingsCls, popTrSEL, (IMP)LF27SettingsPopToCustomTransition, (IMP *)&gOriginalPopToCustomTransitionSettings);
        }
        SEL compactTrSEL = sel_registerName("compactInterfaceElementTransitionSettings");
        if (!gOriginalCompactTransitionSettings && method(settingsCls, compactTrSEL, "@", {})) {
            LF27HookObjCMethod(settingsCls, compactTrSEL, (IMP)LF27SettingsCompactTransition, (IMP *)&gOriginalCompactTransitionSettings);
        }
    }
    // Minimal iOS 17 gesture protection & tap-outside dismiss: iOS 17 lacks inhibitSystemPanGesture and
    // alertWithReason:implicitlyDismissable:, so SBSystemApertureViewController hooks gate upward drags inside
    // our panel while allowing outside taps to collapse cleanly (O(1) single-bool exit when idle).
    Class avcCls = NSClassFromString(@"SBSystemApertureViewController");
    if (avcCls) {
        if (!gIvarAVCResizePan) gIvarAVCResizePan = class_getInstanceVariable(avcCls, "_resizePanGesture");
        if (!gIvarAVCLongPress) gIvarAVCLongPress = class_getInstanceVariable(avcCls, "_interactionLongPressGesture");
        SEL recvSEL = sel_registerName("gestureRecognizer:shouldReceiveTouch:");
        if (!gOriginalAVCShouldReceiveTouch && method(avcCls, recvSEL, "B", {"@", "@"})) {
            LF27HookObjCMethod(avcCls, recvSEL, (IMP)LF27AVCShouldReceiveTouch, (IMP *)&gOriginalAVCShouldReceiveTouch);
        }
        SEL beginSEL = sel_registerName("gestureRecognizerShouldBegin:");
        if (!gOriginalAVCShouldBegin && method(avcCls, beginSEL, "B", {"@"})) {
            LF27HookObjCMethod(avcCls, beginSEL, (IMP)LF27AVCShouldBegin, (IMP *)&gOriginalAVCShouldBegin);
        }
        SEL simSEL = sel_registerName("gestureRecognizer:shouldRecognizeSimultaneouslyWithGestureRecognizer:");
        if (!gOriginalAVCSimultaneous && method(avcCls, simSEL, "B", {"@", "@"})) {
            LF27HookObjCMethod(avcCls, simSEL, (IMP)LF27AVCSimultaneous, (IMP *)&gOriginalAVCSimultaneous);
        }
        SEL collapseSEL = sel_registerName("_collapseExpandedElementIfPossible");
        if (!gOriginalAVCCollapse && method(avcCls, collapseSEL, "B", {})) {
            LF27HookObjCMethod(avcCls, collapseSEL, (IMP)LF27AVCCollapse, (IMP *)&gOriginalAVCCollapse);
        }
        SEL resizePanSEL = sel_registerName("_handleResizePan:");
        if (!gOriginalAVCHandleResizePan && method(avcCls, resizePanSEL, "v", {"@"})) {
            LF27HookObjCMethod(avcCls, resizePanSEL, (IMP)LF27AVCHandleResizePan, (IMP *)&gOriginalAVCHandleResizePan);
        }
        SEL containerResizeSEL = sel_registerName("_handleContainerResizeGesture:");
        if (!gOriginalAVCHandleContainerResizeGesture && method(avcCls, containerResizeSEL, "v", {"@"})) {
            LF27HookObjCMethod(avcCls, containerResizeSEL, (IMP)LF27AVCHandleContainerResizeGesture, (IMP *)&gOriginalAVCHandleContainerResizeGesture);
        }
        SEL defaultPressSEL = sel_registerName("_handleContainerDefaultPressGesture:");
        if (!gOriginalAVCHandleContainerDefaultPressGesture && method(avcCls, defaultPressSEL, "v", {"@"})) {
            LF27HookObjCMethod(avcCls, defaultPressSEL, (IMP)LF27AVCHandleContainerDefaultPressGesture, (IMP *)&gOriginalAVCHandleContainerDefaultPressGesture);
        }
        SEL interactionLongPressSEL = sel_registerName("_handleInteractionLongPress:");
        if (!gOriginalAVCHandleInteractionLongPress && method(avcCls, interactionLongPressSEL, "v", {"@"})) {
            LF27HookObjCMethod(avcCls, interactionLongPressSEL, (IMP)LF27AVCHandleInteractionLongPress, (IMP *)&gOriginalAVCHandleInteractionLongPress);
        }
        SEL propUpdateSEL = sel_registerName("_propertyUpdateBlockArrayForPropertyIdentity:ofObject:withDescription:withTransitionDescription:forceSingle:behaviorSettingsArray:updateDescriptionsArray:");
        if (!gOriginalAVCPropertyUpdateBlocks && method(avcCls, propUpdateSEL, "@", {"@", "@", "@", "@", "B", "^@", "^@"})) {
            gPropHookInstalled = LF27HookObjCMethod(avcCls, propUpdateSEL, (IMP)LF27AVCPropertyUpdateBlocks, (IMP *)&gOriginalAVCPropertyUpdateBlocks);
        }
        SEL containerTapSEL = sel_registerName("_handleContainerTapAction:");
        if (!gOriginalAVCHandleContainerTapAction && method(avcCls, containerTapSEL, "B", {"@"})) {
            LF27HookObjCMethod(avcCls, containerTapSEL, (IMP)LF27AVCHandleContainerTapAction, (IMP *)&gOriginalAVCHandleContainerTapAction);
        }
    }
    Class evcCls = NSClassFromString(@"SAUIElementViewController");
    Class evcSuperCls = NSClassFromString(@"SAUILayoutSpecifyingElementViewController");
    SEL handleTapSEL = sel_registerName("handleTap:");
    if (evcCls) {
        if (!gOriginalEVCHandleTap && method(evcCls, handleTapSEL, "B", {"@"})) {
            LF27HookObjCMethod(evcCls, handleTapSEL, (IMP)LF27EVCHandleTap, (IMP *)&gOriginalEVCHandleTap);
        }
        SEL handleElTapSEL = sel_registerName("handleElementTap:");
        if (!gOriginalEVCHandleElementTap && method(evcCls, handleElTapSEL, "B", {"@"})) {
            LF27HookObjCMethod(evcCls, handleElTapSEL, (IMP)LF27EVCHandleElementTap, (IMP *)&gOriginalEVCHandleElementTap);
        }
    }
    if (!gOriginalEVCSuperHandleTap && evcSuperCls && evcSuperCls != evcCls && method(evcSuperCls, handleTapSEL, "B", {"@"})) {
        Method subM = evcCls ? class_getInstanceMethod(evcCls, handleTapSEL) : nullptr;
        Method supM = class_getInstanceMethod(evcSuperCls, handleTapSEL);
        if (supM && (!subM || method_getImplementation(supM) != method_getImplementation(subM))) {
            LF27HookObjCMethod(evcSuperCls, handleTapSEL, (IMP)LF27EVCSuperHandleTap, (IMP *)&gOriginalEVCSuperHandleTap);
        }
    }
    Class snapCls = evcSuperCls ?: evcCls;
    if (snapCls) {
        SEL insertSnapSEL = sel_registerName("_insertSnapshotView:");
        if (!gOriginalEVCInsertSnapshotView && method(snapCls, insertSnapSEL, "v", {"@"})) {
            LF27HookObjCMethod(snapCls, insertSnapSEL, (IMP)LF27EVCInsertSnapshotView, (IMP *)&gOriginalEVCInsertSnapshotView);
        }
    }
    Class elemViewCls = NSClassFromString(@"SAUIElementView");
    if (elemViewCls) {
        SEL hitTestSEL = sel_registerName("hitTest:withEvent:");
        if (!gOriginalElementViewHitTest && method(elemViewCls, hitTestSEL, "@", {@encode(CGPoint), "@"})) {
            LF27HookObjCMethod(elemViewCls, hitTestSEL, (IMP)LF27ElementViewHitTest, (IMP *)&gOriginalElementViewHitTest);
        }
    }
    Class containerViewCls = NSClassFromString(@"SBSystemApertureContainerView");
    if (containerViewCls) {
        SEL hitTestSEL = sel_registerName("hitTest:withEvent:");
        if (!gOriginalContainerViewHitTest && method(containerViewCls, hitTestSEL, "@", {@encode(CGPoint), "@"})) {
            LF27HookObjCMethod(containerViewCls, hitTestSEL, (IMP)LF27ContainerViewHitTest, (IMP *)&gOriginalContainerViewHitTest);
        }
        SEL setHitTestSEL = sel_registerName("setHitTestingEnabled:");
        if (!gOriginalContainerSetHitTestingEnabled && method(containerViewCls, setHitTestSEL, "v", {"B"})) {
            LF27HookObjCMethod(containerViewCls, setHitTestSEL, (IMP)LF27ContainerSetHitTestingEnabled, (IMP *)&gOriginalContainerSetHitTestingEnabled);
        }
    }
    Class apertureWinCls = NSClassFromString(@"SBSystemApertureWindow");
    if (apertureWinCls) {
        SEL hitTestSEL = sel_registerName("hitTest:withEvent:");
        if (!gOriginalApertureWindowHitTest && method(apertureWinCls, hitTestSEL, "@", {@encode(CGPoint), "@"})) {
            LF27HookObjCMethod(apertureWinCls, hitTestSEL, (IMP)LF27ApertureWindowHitTest, (IMP *)&gOriginalApertureWindowHitTest);
        }
    }
    Class appCls = UIApplication.sharedApplication ? [UIApplication.sharedApplication class] : UIApplication.class;
    if (appCls) {
        SEL sendEventSEL = sel_registerName("sendEvent:");
        if (!gOriginalAppSendEvent && method(appCls, sendEventSEL, "v", {"@"})) {
            LF27HookObjCMethod(appCls, sendEventSEL, (IMP)LF27AppSendEvent, (IMP *)&gOriginalAppSendEvent);
        }
    }
    return gOriginalSetLevel != nullptr;
}

static void LF27EnsureLifecycleObservers(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        LF27InitHotSelectors();
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            (void)n;
            dispatch_async(dispatch_get_main_queue(), ^{ if (gManager && !gManager.terminating && !gManager.started) [gManager startFromUserAction]; });
        }];
        [nc addObserverForName:UISceneDidActivateNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            (void)n;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!gManager || gManager.terminating) return;
                if (!gManager.started) [gManager startFromUserAction];
                else if (gManager.wasOn || gManager.element) [gManager requestRefresh];
            });
        }];
        [nc addObserverForName:UIApplicationWillTerminateNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
            (void)n;
            if (NSThread.isMainThread) [gManager stop];
            else dispatch_sync(dispatch_get_main_queue(), ^{ [gManager stop]; });
        }];
    });
}

extern "C" void LF27SetIntegrationEnabled(BOOL enabled, NSBundle *resourceBundle) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *bid = NSBundle.mainBundle.bundleIdentifier;
        NSString *proc = NSProcessInfo.processInfo.processName;
        if (![bid isEqualToString:@"com.apple.springboard"] && ![proc isEqualToString:@"SpringBoard"]) return;
        if (!enabled) {
            if (gManager) {
                [gManager stop];
                gManager = nil;
                LF27WriteDiag(@"disabled", @"integration disabled by preference", nil);
            }
            return;
        }
        if (!resourceBundle) return;
        LF27EnsureLifecycleObservers();
        if (gManager && !gManager.terminating) {
            if (!gManager.started) [gManager startFromUserAction];
            return;
        }
        gManager = [LF27ActivityManager new];
        gManager.bundle = resourceBundle;
        [gManager start];
    });
}

extern "C" void LF27InstallIntegration(NSBundle *resourceBundle) {
    LF27SetIntegrationEnabled(YES, resourceBundle);
}
