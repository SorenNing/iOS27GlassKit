#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "../Gate.h"
#import "ApplicationHookScope.h"

// Swift @objc names are deliberately distinct from the standalone tweak.
@interface I27EMMenuBridge : NSObject
+ (void)recordPresentationForView:(UIView *)view point:(CGPoint)point;
+ (void)clearPresentation;
+ (void)updateMenu:(UIView *)view;
+ (void)removeMenu:(UIView *)view;
@end

// Main-thread state. A dormant process has no UIKit hooks or UIKit observers.
static BOOL running, applying, flushQueued;
static Class menuClass, effectsWindowClass;
static NSHashTable<UIView *> *knownMenus, *dirtyMenus;
static NSArray<id> *lifecycleTokens;
static NSUInteger scanTicket;
static BOOL scanQueued;

static BOOL I27EMCanUpdate(void) {
    return NSThread.isMainThread && running && !applying && I27EMEnabled();
}

static void I27EMFlushUpdates(void) {
    flushQueued = NO;
    if (!I27EMCanUpdate()) return;
    // Take a strong snapshot just for this turn; never retain a menu across turns.
    NSArray<UIView *> *batch = dirtyMenus.allObjects;
    [dirtyMenus removeAllObjects];
    for (UIView *menu in batch) {
        if (!I27EMCanUpdate()) break;
        applying = YES;
        if ([menu.window isKindOfClass:effectsWindowClass] && !menu.hidden)
            [I27EMMenuBridge updateMenu:menu];
        else
            [I27EMMenuBridge removeMenu:menu];
        applying = NO;
    }
}

static void I27EMMark(UIView *menu) {
    if (!I27EMCanUpdate()) return;
    if (![menu.window isKindOfClass:effectsWindowClass] || menu.hidden) {
        if ([knownMenus containsObject:menu]) {
            [dirtyMenus removeObject:menu];
            [knownMenus removeObject:menu];
            applying = YES;
            [I27EMMenuBridge removeMenu:menu];
            applying = NO;
        }
        return;
    }
    [knownMenus addObject:menu];
    [dirtyMenus addObject:menu];
    if (flushQueued) return;
    flushQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ I27EMFlushUpdates(); });
}

static void I27EMMarkAncestor(UIView *view) {
    if (!I27EMCanUpdate() || ![view.window isKindOfClass:effectsWindowClass]) return;
    for (NSUInteger i = 0; view && i < 12; ++i, view = view.superview) {
        if ([view isKindOfClass:menuClass]) { I27EMMark(view); return; }
    }
}

// The budget caps width as well as depth. Only native effects windows are traversed.
static void I27EMFindMenus(UIView *view, NSUInteger depth, NSUInteger *budget) {
    if (!*budget) return;
    --*budget;
    if ([view isKindOfClass:menuClass]) { I27EMMark(view); return; }
    if (view.hidden || !depth) return;
    for (UIView *child in view.subviews) {
        if (!*budget) break;
        I27EMFindMenus(child, depth - 1, budget);
    }
}

static void I27EMConsiderWindow(UIWindow *window, NSMutableSet<UIWindow *> *seen,
                                NSUInteger *windowBudget, NSUInteger *nodeBudget) {
    if (!*windowBudget || !*nodeBudget) return;
    --*windowBudget;
    if (![window isKindOfClass:effectsWindowClass] || [seen containsObject:window]) return;
    [seen addObject:window];
    I27EMFindMenus(window, 12, nodeBudget);
}

static void I27EMScanWindows(void) {
    UIApplication *app = UIApplication.sharedApplication;
    NSUInteger windowBudget = 64, nodeBudget = 512, sceneBudget = 16;
    NSMutableSet<UIWindow *> *seen = [NSMutableSet set];
    // Direct hooks also catch menus hosted in effects windows absent from these lists.
    for (UIView *menu in knownMenus.allObjects) I27EMMark(menu);
    for (UIScene *scene in app.connectedScenes) {
        if (!sceneBudget-- || !windowBudget || !nodeBudget) break;
        if (![scene isKindOfClass:UIWindowScene.class] ||
            scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (!windowBudget || !nodeBudget) break;
            I27EMConsiderWindow(window, seen, &windowBudget, &nodeBudget);
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    for (UIWindow *window in app.windows) {
        if (!windowBudget || !nodeBudget) break;
        I27EMConsiderWindow(window, seen, &windowBudget, &nodeBudget);
    }
#pragma clang diagnostic pop
}

// One outstanding discovery continuation per activation/presentation burst.
// Layout/setters only dirty a known menu; they do not schedule discovery.
static void I27EMScanStep(NSUInteger ticket, unsigned step) {
    if (ticket != scanTicket) return;
    if (!I27EMCanUpdate() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        scanQueued = NO;
        return;
    }
    I27EMScanWindows();
    static const int64_t delays[] = { 75 * NSEC_PER_MSEC, 225 * NSEC_PER_MSEC };
    if (step >= sizeof(delays) / sizeof(delays[0])) { scanQueued = NO; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delays[step]), dispatch_get_main_queue(), ^{
        I27EMScanStep(ticket, step + 1);
    });
}

static void I27EMQueueScans(void) {
    if (!I27EMCanUpdate() || scanQueued || !menuClass || !effectsWindowClass) return;
    scanQueued = YES;
    NSUInteger ticket = ++scanTicket;
    dispatch_async(dispatch_get_main_queue(), ^{ I27EMScanStep(ticket, 0); });
}

static void I27EMRestoreMenus(void) {
    ++scanTicket;
    scanQueued = NO;
    [dirtyMenus removeAllObjects];
    NSArray<UIView *> *menus = knownMenus.allObjects;
    [knownMenus removeAllObjects];
    BOOL wasApplying = applying;
    applying = YES;
    [I27EMMenuBridge clearPresentation];
    for (UIView *menu in menus) [I27EMMenuBridge removeMenu:menu];
    applying = wasApplying;
}

static void I27EMObserveActive(void) {
    if (lifecycleTokens) return;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    NSMutableArray *tokens = [NSMutableArray array];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification,
                                      UISceneDidActivateNotification,
                                      UIAccessibilityReduceTransparencyStatusDidChangeNotification]) {
        [tokens addObject:[center addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                                         usingBlock:^(__unused NSNotification *note) { I27EMQueueScans(); }]];
    }
    [tokens addObject:[center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil
                                          queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
        if (running) I27EMRestoreMenus();
    }]];
    lifecycleTokens = [tokens copy];
}

static void I27EMStopObserving(void) {
    for (id token in lifecycleTokens) [NSNotificationCenter.defaultCenter removeObserver:token];
    lifecycleTokens = nil;
}

// Store exact IMPs, never replace an inherited implementation on a superclass.
// Each wrapper chains to the prior implementation with the original arguments.
static BOOL I27EMInstall(Class cls, SEL sel, IMP replacement, IMP *original) {
    if (!cls || *original) return *original != NULL;
    Method method = class_getInstanceMethod(cls, sel);
    if (!method) return NO;
    *original = method_getImplementation(method);
    // Override on this class if inherited. Otherwise replace its own method.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) {
        Method ownMethod = class_getInstanceMethod(cls, sel);
        *original = method_setImplementation(ownMethod, replacement);
    }
    return *original != NULL;
}

static IMP presentOrig;
static void I27EMPresent(UIEditMenuInteraction *interaction, SEL cmd, UIEditMenuConfiguration *config) {
    if (I27EMCanUpdate()) {
        UIView *source = interaction.view;
        if (source.window) [I27EMMenuBridge recordPresentationForView:source point:config.sourcePoint];
    }
    ((void (*)(id, SEL, id))presentOrig)(interaction, cmd, config);
    I27EMQueueScans();
}

#define I27EM_VOID_HOOK(name, after) \
    static IMP name##Orig; \
    static void name(UIView *view, SEL cmd) { \
        ((void (*)(id, SEL))name##Orig)(view, cmd); \
        after(view); \
    }
#define I27EM_ARG_HOOK(name, type, after) \
    static IMP name##Orig; \
    static void name(UIView *view, SEL cmd, type value) { \
        ((void (*)(id, SEL, type))name##Orig)(view, cmd, value); \
        after(view); \
    }

I27EM_VOID_HOOK(I27EMMenuLayout, I27EMMark)
I27EM_VOID_HOOK(I27EMMenuWindow, I27EMMark)
I27EM_ARG_HOOK(I27EMMenuHidden, BOOL, I27EMMark)
I27EM_ARG_HOOK(I27EMMenuAlpha, CGFloat, I27EMMark)
I27EM_ARG_HOOK(I27EMMenuCenter, CGPoint, I27EMMark)
I27EM_ARG_HOOK(I27EMMenuFrame, CGRect, I27EMMark)
I27EM_ARG_HOOK(I27EMMenuBounds, CGRect, I27EMMark)
I27EM_ARG_HOOK(I27EMMenuTransform, CGAffineTransform, I27EMMark)
I27EM_ARG_HOOK(I27EMMenuTrait, UITraitCollection *, I27EMMark)
I27EM_VOID_HOOK(I27EMCollectionLayout, I27EMMarkAncestor)
I27EM_ARG_HOOK(I27EMCollectionOffset, CGPoint, I27EMMarkAncestor)
I27EM_ARG_HOOK(I27EMCollectionBounds, CGRect, I27EMMarkAncestor)
I27EM_VOID_HOOK(I27EMCellLayout, I27EMMarkAncestor)
I27EM_VOID_HOOK(I27EMPageLayout, I27EMMarkAncestor)
I27EM_ARG_HOOK(I27EMPageFrame, CGRect, I27EMMarkAncestor)
I27EM_ARG_HOOK(I27EMPageAlpha, CGFloat, I27EMMarkAncestor)

static void I27EMMarkContainer(UIView *view) {
    if (!I27EMCanUpdate() || ![view.window isKindOfClass:effectsWindowClass]) return;
    // A container hide must also invalidate its existing menus, so begin below
    // the hidden container. Descendant menu/window hooks still cover detach.
    NSUInteger budget = 64;
    for (UIView *child in view.subviews) {
        if (!budget) break;
        I27EMFindMenus(child, 3, &budget);
    }
}
I27EM_VOID_HOOK(I27EMContainerWindow, I27EMMarkContainer)
I27EM_ARG_HOOK(I27EMContainerHidden, BOOL, I27EMMarkContainer)
static IMP I27EMContainerAlphaOrig;
static void I27EMContainerAlpha(UIView *view, SEL cmd, CGFloat alpha) {
    BOOL watching = I27EMCanUpdate();
    CGFloat oldAlpha = watching ? view.alpha : 0;
    ((void (*)(id, SEL, CGFloat))I27EMContainerAlphaOrig)(view, cmd, alpha);
    // The normal fade is inherited. Only crossing the visibility threshold
    // can trigger view discovery from this setter, not animation samples.
    if (watching && (oldAlpha < 0.01) != (view.alpha < 0.01)) I27EMMarkContainer(view);
}

static BOOL I27EMInstallHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    menuClass = NSClassFromString(@"_UIEditMenuListView");
    effectsWindowClass = NSClassFromString(@"UITextEffectsWindow");
    if (!menuClass || !effectsWindowClass) return NO;
    Class container = NSClassFromString(@"_UIEditMenuContainerView");
    Class collection = NSClassFromString(@"_UIEditMenuCollectionView");
    Class page = NSClassFromString(@"_UIEditMenuPageButton");
    Class cell = NSClassFromString(@"_UIEditMenuListViewCell");
#define I27EM_HOOK(cls, sel, wrapper) I27EMInstall(cls, @selector(sel), (IMP)wrapper, &wrapper##Orig)
    if (!I27EM_HOOK(menuClass, layoutSubviews, I27EMMenuLayout)) return NO;
    I27EM_HOOK(menuClass, didMoveToWindow, I27EMMenuWindow);
    I27EM_HOOK(menuClass, setHidden:, I27EMMenuHidden);
    I27EM_HOOK(menuClass, setAlpha:, I27EMMenuAlpha);
    I27EM_HOOK(menuClass, setCenter:, I27EMMenuCenter);
    I27EM_HOOK(menuClass, setFrame:, I27EMMenuFrame);
    I27EM_HOOK(menuClass, setBounds:, I27EMMenuBounds);
    I27EM_HOOK(menuClass, setTransform:, I27EMMenuTransform);
    I27EM_HOOK(menuClass, traitCollectionDidChange:, I27EMMenuTrait);
    I27EM_HOOK(container, didMoveToWindow, I27EMContainerWindow);
    I27EM_HOOK(container, setHidden:, I27EMContainerHidden);
    I27EM_HOOK(container, setAlpha:, I27EMContainerAlpha);
    I27EM_HOOK(collection, layoutSubviews, I27EMCollectionLayout);
    I27EM_HOOK(collection, setContentOffset:, I27EMCollectionOffset);
    I27EM_HOOK(collection, setBounds:, I27EMCollectionBounds);
    I27EM_HOOK(cell, layoutSubviews, I27EMCellLayout);
    I27EM_HOOK(page, layoutSubviews, I27EMPageLayout);
    I27EM_HOOK(page, setFrame:, I27EMPageFrame);
    I27EM_HOOK(page, setAlpha:, I27EMPageAlpha);
    I27EMInstall(UIEditMenuInteraction.class, @selector(presentEditMenuWithConfiguration:),
                 (IMP)I27EMPresent, &presentOrig);
#undef I27EM_HOOK
    installed = YES;
    return YES;
}

void I27EMApplyEnabledChange(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ I27EMApplyEnabledChange(); });
        return;
    }
    if (!I27EMEnabled()) {
        if (!running) return;
        running = NO;
        I27EMStopObserving();
        I27EMRestoreMenus();
        return;
    }
    if (running || !NGAllowsApplicationHooks() || !I27EMInstallHooks()) return;
    knownMenus = [NSHashTable weakObjectsHashTable];
    dirtyMenus = [NSHashTable weakObjectsHashTable];
    running = YES;
    I27EMObserveActive();
    I27EMQueueScans();
}

#ifndef I27EM_RUNTIME_TESTING
__attribute__((constructor)) static void I27EMStart(void) {
    @autoreleasepool {
        if (!NGAllowsApplicationHooks()) return;
        I27EMStartGate();
        I27EMApplyEnabledChange();
    }
}
#endif
