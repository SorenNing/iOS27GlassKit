#import "I27TB_TabBarIntegration.h"
#import "I27TB_Host.h"
#import "../../../shared/TabBarConfiguration.h"
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <dispatch/dispatch.h>
#import <stdatomic.h>
#import <stdbool.h>

// The generator namespaces this *interface*, not the standalone conflict string.
@interface I27TBSystemTabsBridge : NSObject
+ (void)update:(UIView *)bar;
+ (void)detachAll;
+ (void)refreshVisible;
@end

static atomic_bool I27TBEligible = ATOMIC_VAR_INIT(false);
static atomic_bool I27TBHasValidConfig = ATOMIC_VAR_INIT(false);
static atomic_bool I27TBEnabled = ATOMIC_VAR_INIT(false);
static atomic_bool I27TBStandaloneSearch = ATOMIC_VAR_INIT(false);
static atomic_bool I27TBAdaptiveWidth = ATOMIC_VAR_INIT(false);
static _Atomic(uint32_t) I27TBHiddenMask = ATOMIC_VAR_INIT(CG27TBHiddenMaskAll);
static atomic_bool I27TBLegacyConflict = ATOMIC_VAR_INIT(false);
static atomic_bool I27TBImageCheckPending = ATOMIC_VAR_INIT(false);
static BOOL I27TBNeedsCaptureReconcile;

static void I27TBRestoreOwnedUI(void);
static BOOL I27TBLoadConfig(CG27TBConfig *outConfig);
static BOOL I27TBAllowsMainApplication(void);
static void I27TBPreferencesChanged(CFNotificationCenterRef center, void *observer,
                                   CFStringRef name, const void *object, CFDictionaryRef userInfo);
static void I27TBImageAdded(const struct mach_header *header, intptr_t slide);
static void I27TBInitialize(void);

static void I27TBRestoreOwnedUI(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ I27TBRestoreOwnedUI(); });
        return;
    }
    if (I27TBSystemTabIsCapturing()) {
        I27TBNeedsCaptureReconcile = YES;
        return;
    }
    [I27TBSystemTabsBridge detachAll];
}

BOOL I27TBCanInstallHooks(void) {
    if (!atomic_load(&I27TBEligible) || atomic_load(&I27TBLegacyConflict)) return NO;
    // NAMESPACE CONTRACT: preserve this literal EXACTLY. It is the OTHER package.
    if (objc_lookUpClass("NGSystemTabsBridge") != Nil) {
        atomic_store(&I27TBEnabled, false);
        atomic_store(&I27TBStandaloneSearch, false);
        atomic_store(&I27TBAdaptiveWidth, false);
        if (!atomic_exchange(&I27TBLegacyConflict, true)) I27TBRestoreOwnedUI();
        return NO;
    }
    return YES;
}

BOOL I27TBIsEnabled(void) {
    // Hot-path lock-free atomic check: startup, reload, hook install and the
    // dyld add-image callback guard legacy conflict detection so CALayer/UIKit
    // hot hooks never contend on libobjc's global runtimeLock.
    return atomic_load_explicit(&I27TBEnabled, memory_order_relaxed) &&
           atomic_load_explicit(&I27TBEligible, memory_order_relaxed) &&
           !atomic_load_explicit(&I27TBLegacyConflict, memory_order_relaxed);
}

BOOL I27TBStandaloneSearchEnabled(void) {
    return I27TBIsEnabled() &&
           atomic_load_explicit(&I27TBStandaloneSearch, memory_order_relaxed);
}

BOOL I27TBAdaptiveWidthEnabled(void) {
    return I27TBIsEnabled() &&
           atomic_load_explicit(&I27TBAdaptiveWidth, memory_order_relaxed);
}

uint32_t I27TBHiddenTabMask(void) {
    return atomic_load_explicit(&I27TBHiddenMask, memory_order_relaxed);
}

static BOOL I27TBLoadConfig(CG27TBConfig *outConfig) {
    CG27TBConfig config = CG27TBDefaultConfig();
    // Exact-file libSandy access + shared snapshot; NEVER another app's CFPreferences.
    CG27TBAcquireReadAccess();
    if (!CG27TBReadSnapshotConfig(&config)) return NO;
    if (outConfig) *outConfig = config;
    return YES;
}

static BOOL I27TBAllowsMainApplication(void) {
    if (@available(iOS 16.0, *)) {
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *identifier = bundle.bundleIdentifier;
        NSString *path = bundle.bundlePath.lowercaseString;
        if (!identifier.length || ![path.pathExtension isEqualToString:@"app"] ||
            [path containsString:@".appex/"] ||
            [bundle.infoDictionary[@"NSExtension"] isKindOfClass:NSDictionary.class] ||
            [identifier isEqualToString:@"com.apple.springboard"] ||
            [NSProcessInfo.processInfo.processName isEqualToString:@"SpringBoard"]) return NO;
        NSString *executable = bundle.executableURL.lastPathComponent;
        if (!executable.length || ![executable isEqualToString:NSProcessInfo.processInfo.processName]) return NO;
        // Superset of KeyboardGlass/ApplicationHookScope.h's WeType exclusion.
        for (NSString *keyboard in @[@"com.tencent.wetype", @"com.sogou.sogouinput",
                @"com.baidu.inputMethod", @"com.baidu.inputMethodiPhone",
                @"com.iflytek.inputime", @"com.touchtype.swiftkey",
                @"com.google.ios.inputmethod", @"com.apple.Keyboard",
                @"com.apple.keyboard", @"com.apple.UIKit.KeyboardManagement"]) {
            if ([identifier isEqualToString:keyboard] ||
                [identifier hasPrefix:[keyboard stringByAppendingString:@"."]]) return NO;
        }
        return YES;
    }
    return NO;
}

void I27TBReloadPreferences(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ I27TBReloadPreferences(); });
        return;
    }
    if (!I27TBCanInstallHooks()) {
        atomic_store(&I27TBEnabled, false);
        atomic_store(&I27TBStandaloneSearch, false);
        atomic_store(&I27TBAdaptiveWidth, false);
        I27TBRestoreOwnedUI();
        return;
    }
    CG27TBConfig config = CG27TBDefaultConfig();
    // Retain last known valid state on transient sandbox/IO failure instead of detaching live bars.
    if (!I27TBLoadConfig(&config)) return;
    BOOL wasKnown = atomic_exchange(&I27TBHasValidConfig, true);
    BOOL previousEnabled = atomic_exchange(&I27TBEnabled, config.enabled);
    BOOL previousSearch = atomic_exchange(&I27TBStandaloneSearch, config.standaloneSearch);
    BOOL previousAdaptive = atomic_exchange(&I27TBAdaptiveWidth, config.adaptiveWidth);
    uint32_t previousHidden = atomic_exchange(&I27TBHiddenMask, config.hiddenTabMask);
    if (I27TBSystemTabIsCapturing()) { I27TBDeferUntilCaptureEnds(); return; }
    I27TBNeedsCaptureReconcile = NO;
    if (wasKnown && previousEnabled == config.enabled &&
        previousSearch == config.standaloneSearch &&
        previousAdaptive == config.adaptiveWidth && previousHidden == config.hiddenTabMask) return;
    if (!config.enabled) { I27TBRestoreOwnedUI(); return; }
    I27TBInstallHostHooks();
    [I27TBSystemTabsBridge refreshVisible];
}

void I27TBDeferUntilCaptureEnds(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ I27TBDeferUntilCaptureEnds(); });
        return;
    }
    I27TBNeedsCaptureReconcile = YES;
    if (!I27TBSystemTabIsCapturing()) I27TBReconcileAfterCapture();
}

void I27TBReconcileAfterCapture(void) {
    if (!NSThread.isMainThread || I27TBSystemTabIsCapturing() || !I27TBNeedsCaptureReconcile) return;
    I27TBNeedsCaptureReconcile = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!I27TBIsEnabled()) I27TBRestoreOwnedUI();
        else [I27TBSystemTabsBridge refreshVisible];
    });
}

static void I27TBPreferencesChanged(__unused CFNotificationCenterRef center, __unused void *observer,
                                   __unused CFStringRef name, __unused const void *object,
                                   __unused CFDictionaryRef userInfo) {
    I27TBReloadPreferences();
}

static void I27TBImageAdded(__unused const struct mach_header *header, __unused intptr_t slide) {
    // Never use ObjC/UIKit while dyld holds its loader lock. Coalesce on main.
    if (atomic_exchange(&I27TBImageCheckPending, true)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        atomic_store(&I27TBImageCheckPending, false);
        (void)I27TBCanInstallHooks();
    });
}

// Match standalone 27TabBar 0.5: install UITabBar hooks synchronously during load
// so frame-0 didMoveToWindow/layoutSubviews are never missed.
__attribute__((constructor)) static void I27TBInitialize(void) {
    @autoreleasepool {
        if (!I27TBAllowsMainApplication()) return;
        atomic_store(&I27TBEligible, true);
        _dyld_register_func_for_add_image(I27TBImageAdded);
        if (!I27TBCanInstallHooks()) return;
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
            I27TBPreferencesChanged, (__bridge CFStringRef)CG27TBChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        CG27TBConfig config = CG27TBDefaultConfig();
        if (I27TBLoadConfig(&config)) {
            atomic_store(&I27TBHasValidConfig, true);
            atomic_store(&I27TBEnabled, config.enabled);
            atomic_store(&I27TBStandaloneSearch, config.standaloneSearch);
            atomic_store(&I27TBAdaptiveWidth, config.adaptiveWidth);
            atomic_store(&I27TBHiddenMask, config.hiddenTabMask);
        }
        if (NSThread.isMainThread) I27TBInstallHostHooks();
        else dispatch_async(dispatch_get_main_queue(), ^{ I27TBInstallHostHooks(); });
        // Bounded recovery only if snapshot was unavailable during early dyld load.
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!atomic_load(&I27TBHasValidConfig)) {
                I27TBReloadPreferences();
                for (NSNumber *delay in @[@0.5, @2.0, @5.0]) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{
                        if (!atomic_load(&I27TBHasValidConfig)) I27TBReloadPreferences();
                    });
                }
            } else if (I27TBIsEnabled()) {
                [I27TBSystemTabsBridge refreshVisible];
            }
        });
    }
}
