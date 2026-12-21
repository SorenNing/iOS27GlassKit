#import "Bridge.h"
#import "NGDockIPC.h"
#import <objc/runtime.h>
#import <dlfcn.h>

typedef void (*NGHookFunction)(Class, SEL, IMP, IMP *);
static NGHookFunction gNGHook;
static void (*gDockLayout)(id, SEL);
static void (*gDockWindow)(id, SEL);
static void (*gDockTraits)(id, SEL, UITraitCollection *);
static void (*gDockSetBackgroundAlpha)(id, SEL, CGFloat);
static CGFloat (*gDockBackgroundAlpha)(id, SEL);
static void (*gDockContrast)(id, SEL, id);
static void (*gDockSetBackgroundView)(id, SEL, id);
static void (*gFloatingLayout)(id, SEL);
static void (*gFloatingWindow)(id, SEL);
static void (*gFloatingTraits)(id, SEL, UITraitCollection *);
static void (*gFloatingSetBackgroundAlpha)(id, SEL, CGFloat);
static CGFloat (*gFloatingBackgroundAlpha)(id, SEL);
static void (*gFloatingSetBackgroundView)(id, SEL, id);

static void NGDockLayout(UIView *s, SEL c) {
    if (gDockLayout) gDockLayout(s, c);
    NGRefreshDock(s);
}
static void NGDockWindow(UIView *s, SEL c) {
    if (gDockWindow) gDockWindow(s, c);
    NGRefreshDock(s);
}
static void NGDockTraits(UIView *s, SEL c, UITraitCollection *prev) {
    NGDockWillChangeAppearance(s, prev);
    if (gDockTraits) gDockTraits(s, c, prev);
    NGRefreshDock(s);
}
static void NGDockSetBackgroundAlpha(UIView *s, SEL c, CGFloat alpha) {
    if (NGDockHandleBackgroundAlpha(s, alpha)) {
        if (gDockSetBackgroundAlpha) gDockSetBackgroundAlpha(s, c, 0.0);
        return;
    }
    if (gDockSetBackgroundAlpha) gDockSetBackgroundAlpha(s, c, alpha);
}
static CGFloat NGDockGetBackgroundAlpha(UIView *s, SEL c) {
    CGFloat alpha = 0.0;
    if (NGDockReadBackgroundAlpha(s, &alpha)) return alpha;
    return gDockBackgroundAlpha ? gDockBackgroundAlpha(s, c) : 0.0;
}
static void NGDockContrast(UIView *s, SEL c, id arg) {
    if (gDockContrast) gDockContrast(s, c, arg);
    NGRefreshDock(s);
}
static void NGDockSetBackgroundView(UIView *s, SEL c, id view) {
    if (gDockSetBackgroundView) gDockSetBackgroundView(s, c, view);
    NGRefreshDock(s);
}
static void NGFloatingLayout(UIView *s, SEL c) {
    if (gFloatingLayout) gFloatingLayout(s, c);
    NGRefreshDock(s);
}
static void NGFloatingWindow(UIView *s, SEL c) {
    if (gFloatingWindow) gFloatingWindow(s, c);
    NGRefreshDock(s);
}
static void NGFloatingTraits(UIView *s, SEL c, UITraitCollection *prev) {
    NGDockWillChangeAppearance(s, prev);
    if (gFloatingTraits) gFloatingTraits(s, c, prev);
    NGRefreshDock(s);
}
static void NGFloatingSetBackgroundAlpha(UIView *s, SEL c, CGFloat alpha) {
    if (NGDockHandleBackgroundAlpha(s, alpha)) {
        if (gFloatingSetBackgroundAlpha) gFloatingSetBackgroundAlpha(s, c, 0.0);
        return;
    }
    if (gFloatingSetBackgroundAlpha) gFloatingSetBackgroundAlpha(s, c, alpha);
}
static CGFloat NGFloatingGetBackgroundAlpha(UIView *s, SEL c) {
    CGFloat alpha = 0.0;
    if (NGDockReadBackgroundAlpha(s, &alpha)) return alpha;
    return gFloatingBackgroundAlpha ? gFloatingBackgroundAlpha(s, c) : 0.0;
}
static void NGFloatingSetBackgroundView(UIView *s, SEL c, id view) {
    if (gFloatingSetBackgroundView) gFloatingSetBackgroundView(s, c, view);
    NGRefreshDock(s);
}

static BOOL NGIsSpringBoard(void) {
    NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
    return [bundle isEqualToString:@"com.apple.springboard"] ||
           (!bundle.length && [NSProcessInfo.processInfo.processName isEqualToString:@"SpringBoard"]);
}

static void NGInstallMethod(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || !gNGHook || !replacement || !original || *original) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return;
    class_addMethod(cls, sel, method_getImplementation(method), method_getTypeEncoding(method));
    gNGHook(cls, sel, replacement, original);
}

static void NGInstallCGFloatGetter(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || !sel) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 2) return;
    char retType[16] = {0};
    method_getReturnType(method, retType, sizeof(retType));
    if (retType[0] != 'd' && retType[0] != 'f') return;
    NGInstallMethod(cls, sel, replacement, original);
}

static void NGInstallCGFloatSetter(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || !sel) return;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char argType[16] = {0};
    method_getArgumentType(method, 2, argType, sizeof(argType));
    if (argType[0] != 'd' && argType[0] != 'f') return;
    NGInstallMethod(cls, sel, replacement, original);
}

static void NGResolveHookBackend(void) {
    if (gNGHook) return;
    gNGHook = (NGHookFunction)dlsym(RTLD_DEFAULT, "MSHookMessageEx");
    if (gNGHook) return;
    const char *(*jbrootFn)(const char *) = (const char *(*)(const char *))dlsym(RTLD_DEFAULT, "jbroot");
    NSArray<NSString *> *paths = @[
        @"/usr/lib/libellekit.dylib",
        @"/usr/lib/libsubstrate.dylib",
        @"/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
        @"/var/jb/usr/lib/libellekit.dylib",
        @"/var/jb/usr/lib/libsubstrate.dylib",
    ];
    for (NSString *path in paths) {
        const char *resolved = jbrootFn ? jbrootFn(path.UTF8String) : path.UTF8String;
        if (!resolved) continue;
        void *handle = dlopen(resolved, RTLD_NOW | RTLD_LOCAL);
        if (handle) gNGHook = (NGHookFunction)dlsym(handle, "MSHookMessageEx");
        if (gNGHook) return;
    }
}

static BOOL gAllDockHooksInstalled = NO;
static BOOL gFoundDockInWindowScan = NO;

static void NGInstallDockHooks(void) {
    if (gAllDockHooksInstalled) return;
    NGResolveHookBackend();
    Class dock = NSClassFromString(@"SBDockView");
    NGInstallMethod(dock, @selector(layoutSubviews), (IMP)NGDockLayout, (IMP *)&gDockLayout);
    NGInstallMethod(dock, @selector(didMoveToWindow), (IMP)NGDockWindow, (IMP *)&gDockWindow);
    NGInstallMethod(dock, @selector(traitCollectionDidChange:), (IMP)NGDockTraits, (IMP *)&gDockTraits);
    NGInstallCGFloatSetter(dock, NSSelectorFromString(@"setBackgroundAlpha:"), (IMP)NGDockSetBackgroundAlpha, (IMP *)&gDockSetBackgroundAlpha);
    NGInstallCGFloatGetter(dock, NSSelectorFromString(@"backgroundAlpha"), (IMP)NGDockGetBackgroundAlpha, (IMP *)&gDockBackgroundAlpha);
    NGInstallMethod(dock, NSSelectorFromString(@"_backgroundContrastDidChange:"), (IMP)NGDockContrast, (IMP *)&gDockContrast);
    NGInstallMethod(dock, NSSelectorFromString(@"setBackgroundView:"), (IMP)NGDockSetBackgroundView, (IMP *)&gDockSetBackgroundView);

    Class floating = NSClassFromString(@"SBFloatingDockPlatterView");
    NGInstallMethod(floating, @selector(layoutSubviews), (IMP)NGFloatingLayout, (IMP *)&gFloatingLayout);
    NGInstallMethod(floating, @selector(didMoveToWindow), (IMP)NGFloatingWindow, (IMP *)&gFloatingWindow);
    NGInstallMethod(floating, @selector(traitCollectionDidChange:), (IMP)NGFloatingTraits, (IMP *)&gFloatingTraits);
    NGInstallCGFloatSetter(floating, NSSelectorFromString(@"setBackgroundAlpha:"), (IMP)NGFloatingSetBackgroundAlpha, (IMP *)&gFloatingSetBackgroundAlpha);
    NGInstallCGFloatGetter(floating, NSSelectorFromString(@"backgroundAlpha"), (IMP)NGFloatingGetBackgroundAlpha, (IMP *)&gFloatingBackgroundAlpha);
    NGInstallMethod(floating, NSSelectorFromString(@"setBackgroundView:"), (IMP)NGFloatingSetBackgroundView, (IMP *)&gFloatingSetBackgroundView);
    if ((dock || floating) && (!dock || gDockLayout) && (!floating || gFloatingLayout)) {
        gAllDockHooksInstalled = YES;
    }
}

static void NGPrefsChangedCallback(CFNotificationCenterRef center, void *observer,
                                   CFStringRef name, const void *object, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NGPreferencesReload();
        NGRefreshAll();
    });
}

static void NGBackboardStateCallback(CFNotificationCenterRef center, void *observer,
                                     CFStringRef name, const void *object, CFDictionaryRef info) {
    NGDockHandleBackboardStateChange();
}

static void NGLockStateCallback(CFNotificationCenterRef center, void *observer,
                                CFStringRef name, const void *object, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NGRefreshDocks();
    });
}

#ifndef NG_TESTING
static void NGFindExistingDocks(UIView *view, NSUInteger *budget, Class dockCls, Class floatingCls, BOOL *foundAny) {
    if (!view || !*budget) return;
    (*budget)--;
    if ((dockCls && [view isKindOfClass:dockCls]) ||
        (floatingCls && [view isKindOfClass:floatingCls])) {
        if (foundAny) *foundAny = YES;
        NGRefreshDock(view);
    }
    for (UIView *child in view.subviews) NGFindExistingDocks(child, budget, dockCls, floatingCls, foundAny);
}

static BOOL NGScanAllWindows(void) {
    Class dockCls = NSClassFromString(@"SBDockView");
    Class floatingCls = NSClassFromString(@"SBFloatingDockPlatterView");
    if (!dockCls && !floatingCls) return NO;
    NSUInteger budget = 2400;
    BOOL foundAny = NO;
    NSMutableOrderedSet<UIWindow *> *windows = [NSMutableOrderedSet orderedSet];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class]) {
            [windows addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
    }
    [windows addObjectsFromArray:UIApplication.sharedApplication.windows];
    for (UIWindow *window in windows) {
        NGFindExistingDocks(window, &budget, dockCls, floatingCls, &foundAny);
    }
    return foundAny;
}

__attribute__((constructor)) static void NGInitialize(void) {
    if (!NGIsSpringBoard()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            NGPreferencesReload();
            CFNotificationCenterRef darwin = CFNotificationCenterGetDarwinNotifyCenter();
            CFNotificationCenterAddObserver(darwin, NULL, NGPrefsChangedCallback,
                                            CFSTR(NG_DOCK_PREFS_CHANGED_NOTIFY), NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, NGBackboardStateCallback,
                                            CFSTR(NG_DOCK_BACKBOARD_READY_NOTIFY), NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, NGBackboardStateCallback,
                                            CFSTR(NG_DOCK_BACKBOARD_SAFEMODE_NOTIFY), NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            CFNotificationCenterAddObserver(darwin, NULL, NGLockStateCallback,
                                            CFSTR("com.apple.springboard.lockstate"), NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                            object:nil
                                                             queue:nil
                                                        usingBlock:^(__unused NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    NGRefreshDocks();
                });
            }];
            static const int64_t kDelaysSec[] = {0, 1, 3, 6};
            for (NSUInteger i = 0; i < 4; ++i) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kDelaysSec[i] * NSEC_PER_SEC),
                               dispatch_get_main_queue(), ^{
                    if (i > 0 && gAllDockHooksInstalled && gFoundDockInWindowScan) return;
                    NGInstallDockHooks();
                    if (NGScanAllWindows()) gFoundDockInWindowScan = YES;
                });
            }
        });
    });
}
#endif
