#import "Host.h"
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <math.h>
#import <objc/message.h>
#import <limits.h>
#import <pthread.h>
#import <stdatomic.h>
#import <stdlib.h>
#import <string.h>

// The implementation lives in Swift; this narrow ObjC interface avoids importing a
// generated Swift header into the bridging header's own module.
@interface NGSystemTabsBridge : NSObject
+ (void)update:(UITabBar *)bar;
+ (void)detach:(UITabBar *)bar;
+ (void)suspend:(UITabBar *)bar;
+ (void)wakePresentation:(UITabBar *)bar;
+ (void)wakeTransition:(UITabBar *)bar duration:(double)duration;
+ (BOOL)usesOverlay:(UITabBar *)bar;
+ (BOOL)hasPresentedOverlay:(UITabBar *)bar;
+ (UIView * _Nullable)overlayViewForBar:(UITabBar *)bar;
+ (CGRect)overlayFrameInBar:(UITabBar *)bar;
+ (UIView * _Nullable)overlayForHitTest:(UITabBar *)bar;
@end

// Keep declarations before every static function (including upstream helpers).
static UIView *NGHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event);
static BOOL NGInstallHit(Class cls);
static UIControlEvents NGActivationEvent(UIControl *control);
static Class NGTabBarButtonClass(void);
static BOOL NGTabClassNameIgnored(const char *cname);
static UIImage *NGTabImageFromLayer(CALayer *layer, CGFloat scale);
static UIImage *NGTabSnapshotIconView(UIView *view, CGFloat scale);
static UIImage *NGTabExtractImageFromSubtree(UIView *root, CGFloat maxSlotWidth, CGFloat scale, BOOL allowSnapshot);
static NSArray<UIView *> *NGValidatedControls(UITabBar *bar, NSMutableArray<UIView *> *controls, NSUInteger count);
static BOOL NGIsBaseBar(UITabBar *bar);
static NSInteger NGFindWatchedLayerIndex(CALayer *layer);
static BOOL NGIsWatchedLayerPtrFast(void *ptr);
static void NGRemoveWatchedSlot(NSUInteger idx);
static void NGRemovePortalSlot(NSUInteger idx);
static void NGTrackPortalOverlay(CALayer *portalLayer);
static BOOL NGHasTrackedPortalOverlay(CALayer *portalLayer);
static UITabBar *NGFindWatchedBarForLayer(CALayer *layer, BOOL *outIsExact);
static UITabBar *NGFindWatchedBarForView(UIView *view, BOOL *outIsExact);
static void NGRenderOverlayInContextUnlocked(UIView *overlay, CGRect frameInBar, CGContextRef ctx);
static void NGRenderOverlayInContext(UIView *overlay, CGRect frameInBar, CGContextRef ctx);
static UIImage *NGRenderOverlayImage(UIView *overlay, CGRect frameInBar, CGFloat pad, CGFloat scale);
static UIView *NGMakeOverlaySnapshotView(UITabBar *bar, CGRect rect, BOOL afterUpdates);
static void NGClearPortalOverlay(CALayer *portalLayer);
static void NGApplyPortalOverlay(CALayer *portalLayer, UITabBar *bar);
static void NGPortalSetSourceLayer(CALayer *portalLayer, SEL cmd, CALayer *sourceLayer);
static void NGPortalViewSetSourceView(UIView *portalView, SEL cmd, UIView *sourceView);
static id NGPortalViewInitWithSourceView(UIView *portalView, SEL cmd, UIView *sourceView);
static UIView *NGSnapshotView(UITabBar *bar, SEL cmd, BOOL afterUpdates);
static UIView *NGSnapshotViewZeroArg(UITabBar *bar, SEL cmd);
static UIView *NGPrivateSnapshotView(UITabBar *bar, SEL cmd, BOOL afterUpdates);
static UIView *NGResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static UIView *NGPrivateResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static UIView *NGLegacyResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, UIEdgeInsets capInsets);
static BOOL NGDrawHierarchy(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates);
static void NGSetMask(CALayer *layer, SEL cmd, CALayer *mask);
static void NGRenderInContext(CALayer *layer, SEL cmd, CGContextRef ctx);
static IMP NGFindSubclassOrigIMP(Class cls, SEL sel, IMP fallback);
static void NGEnsureSubclassSnapshotHooks(Class cls);
static void NGLayout(UITabBar *bar, SEL cmd);
static void NGWakeBarForHost(UITabBar *bar, double qqDuration);
static void NGWindow(UITabBar *bar, SEL cmd);
static void NGSelected(UITabBar *bar, SEL cmd, UITabBarItem *item);
static void NGSuperview(UITabBar *bar, SEL cmd);
static void NGFrame(UITabBar *bar, SEL cmd, CGRect frame);
static void NGCenter(UITabBar *bar, SEL cmd, CGPoint center);
static void NGBounds(UITabBar *bar, SEL cmd, CGRect bounds);
static void NGHidden(UITabBar *bar, SEL cmd, BOOL hidden);
static void NGAlpha(UITabBar *bar, SEL cmd, CGFloat alpha);
static void NGTransform(UITabBar *bar, SEL cmd, CGAffineTransform transform);
static void NGUserInteraction(UITabBar *bar, SEL cmd, BOOL enabled);
static void NGInstall(Class cls, SEL sel, IMP replacement, IMP *original, unsigned nargs);
static void NGInstallArg(Class cls, SEL sel, IMP replacement, IMP *original, const char *argEncoding);
static void NGInstallSnapshotHooks(Class cls);
static void NGInstallLayerHooks(void);
static void NGInstallPortalHooks(void);
static Class NGQQSkinTabBarClass(void);
static Class NGQQButtonClass(void);
static Class NGQQToolBarRootViewClass(void);
static Class NGQQTabBarControllerClass(void);
static Class NGQQNavigationControllerClass(void);
static UIView *NGFindQQSkinTabBar(UITabBar *bar);
static UITabBar *NGFindQQBarForSkin(UIView *skin);
static UITabBar *NGFindQQBarForView(UIView *view);
static UITabBar *NGFindQQBarForNav(UINavigationController *nav);
static UITabBarController *NGFindQQTabBarController(UITabBar *bar);
static BOOL NGQQNavIsActivelyTransitioning(UINavigationController *nav);
static UIView *NGFindQQToolBarRootView(UIView *control);
static UIView *NGFindQQButtonInRootView(UIView *root);
static NSArray<UIView *> *NGQQTabControls(UITabBar *bar, NSInteger expectedCount);
static UIImage *NGQQExtractButtonIcon(UIView *control, BOOL selected, CGFloat scale);
static BOOL NGQQActivateControl(UITabBar *bar, UIView *control, NSInteger index);
static void NGQQScheduleBarUpdate(UITabBar *bar, BOOL wake);
static UIView *NGQQSkinHit(UIView *skin, SEL cmd, CGPoint pt, UIEvent *event);
static void NGQQSkinLayout(UIView *skin, SEL cmd);
static void NGQQSkinSetFrame(UIView *skin, SEL cmd, CGRect frame);
static void NGQQSkinSetCenter(UIView *skin, SEL cmd, CGPoint center);
static void NGQQSkinSetTransform(UIView *skin, SEL cmd, CGAffineTransform transform);
static void NGQQSkinSuperview(UIView *skin, SEL cmd);
static void NGQQSkinSetHidden(UIView *skin, SEL cmd, BOOL hidden);
static void NGQQSkinSetAlpha(UIView *skin, SEL cmd, CGFloat alpha);
static UIView *NGQQSkinSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates);
static UIView *NGQQSkinResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static BOOL NGQQSkinDrawHierarchy(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates);
static void NGQQSkinRefreshIcon(UIView *skin, SEL cmd, BOOL flag, BOOL fontChange);
static void NGQQSkinChangeStyle(UIView *skin, SEL cmd, BOOL isDark, id item);
static void NGQQSkinNotifyRefresh(UIView *skin, SEL cmd);
static void NGQQSkinNotifyHidden(UIView *skin, SEL cmd, id note);
static void NGQQRootDisplayUnread(UIView *root, SEL cmd, NSUInteger count);
static void NGQQRootDisplayUnreadTrace(UIView *root, SEL cmd, NSUInteger count, id trace);
static void NGQQRootRefreshUnread(UIView *root, SEL cmd);
static void NGQQRootClearUnread(UIView *root, SEL cmd);
static void NGQQRootDisplayNormalTag(UIView *root, SEL cmd);
static void NGQQTBCChangeTabs(UIViewController *tbc, SEL cmd, id tabs);
static void NGQQTBCSetToolBarHidden(UIViewController *tbc, SEL cmd, BOOL hidden);
static void NGQQTBCSetHiddenIOS18(UIViewController *tbc, SEL cmd, BOOL hidden, double duration);
static void NGQQTBCSetSelectedIndex(UITabBarController *tbc, SEL cmd, NSUInteger index);
static void NGQQTBCSetSelectedVC(UITabBarController *tbc, SEL cmd, UIViewController *vc);
static void NGQQTBCSetTabBarIndex(UITabBarController *tbc, SEL cmd, NSUInteger index);
static void NGQQNavWillShow(UINavigationController *nav, SEL cmd, UINavigationController *nc, UIViewController *vc, BOOL animated);
static void NGQQNavDidShow(UINavigationController *nav, SEL cmd, UINavigationController *nc, UIViewController *vc, BOOL animated);
static void NGQQNavBeginInteractive(UINavigationController *nav, SEL cmd);
static void NGQQNavWillPopArg(UINavigationController *nav, SEL cmd, id vc);
static void NGQQNavDismissDidEnd(UINavigationController *nav, SEL cmd, BOOL finished, BOOL cancelled);
static void NGInstallQQHooks(void);
static void NGInstallAll(void);

typedef UIView *(*NGHitIMP)(UITabBar *, SEL, CGPoint, UIEvent *);
static NGHitIMP NGOrigHit;

static UIView *NGHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && !NGSystemTabIsCapturing() &&
        [bar isKindOfClass:UITabBar.class] &&
        [NGSystemTabsBridge usesOverlay:bar]) {
        if (!bar.hidden && bar.alpha > 0.01 && bar.userInteractionEnabled &&
            CGRectContainsPoint(CGRectInset(bar.bounds, -4.0, -16.0), pt)) {
            UIView *overlay = [NGSystemTabsBridge overlayForHitTest:bar];
            if (overlay && overlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:overlay];
                if ([overlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [overlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
        }
        return nil;
    }
    return NGOrigHit(bar, cmd, pt, event);
}

static BOOL NGInstallHit(Class cls) {
    if (NGOrigHit) return YES;
    SEL sel = @selector(hitTest:withEvent:);
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 4) return NO;
    char ret[8] = {0}, point[64] = {0}, event[8] = {0};
    method_getReturnType(method, ret, sizeof(ret));
    method_getArgumentType(method, 2, point, sizeof(point));
    method_getArgumentType(method, 3, event, sizeof(event));
    if (ret[0] != '@' || strcmp(point, @encode(CGPoint)) || event[0] != '@') return NO;
    NGHitIMP orig = (NGHitIMP)method_getImplementation(method);
    if (!orig || orig == NGHit) return NGOrigHit != NULL;
    NGOrigHit = orig;
    if (!class_addMethod(cls, sel, (IMP)NGHit, method_getTypeEncoding(method))) {
        NGOrigHit = (NGHitIMP)method_setImplementation(method, (IMP)NGHit);
    }
    return YES;
}

static NSUInteger NGTabCaptureDepth;
void NGSystemTabCaptureBegin(void) { NGTabCaptureDepth++; }
void NGSystemTabCaptureEnd(void) {
    if (NGTabCaptureDepth) NGTabCaptureDepth--;
}
BOOL NGSystemTabIsCapturing(void) { return NGTabCaptureDepth != 0; }

static const UIControlEvents kNGPrimary = UIControlEventPrimaryActionTriggered;
static UIControlEvents NGActivationEvent(UIControl *control) {
    UIControlEvents events = control.allControlEvents;
    if (events & kNGPrimary) return kNGPrimary;
    if (events & UIControlEventTouchUpInside) return UIControlEventTouchUpInside;
    return 0;
}

static Class NGTabBarButtonClass(void) {
    static Class cached;
    if (!cached) cached = NSClassFromString(@"UITabBarButton");
    return cached;
}

static Class NGQQSkinTabBarClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQSkinTabBar"); });
    return cached;
}

static Class NGQQButtonClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQButton"); });
    return cached;
}

static Class NGQQToolBarRootViewClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQToolBarRootView"); });
    return cached;
}

static Class NGQQTabBarControllerClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQTabBarController"); });
    return cached;
}

static Class NGQQNavigationControllerClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQNavigationController"); });
    return cached;
}

BOOL NGSystemTabIsQQHost(void) {
    static BOOL isQQ;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        isQQ = (NGQQSkinTabBarClass() != nil && NGQQButtonClass() != nil);
    });
    return isQQ;
}

static char NGQQSkinBarAssocKey;
static char NGQQSkinDarkStyleAssocKey;
static _Atomic(void *) NGQQSkinLayerPtrAtomic = ATOMIC_VAR_INIT(NULL);
static __weak CALayer *NGQQSkinWatchedLayer;
static CALayer *NGQQSkinMaskLayer;

static UIView *NGFindQQSkinTabBar(UITabBar *bar) {
    if (!NGSystemTabIsQQHost() || !bar) return nil;
    Class skinCls = NGQQSkinTabBarClass();
    if (!skinCls) return nil;
    // 1. Inside UITabBar subviews (up to 2 levels deep).
    for (UIView *sub in bar.subviews) {
        if ([sub isKindOfClass:skinCls]) {
            objc_setAssociatedObject(sub, &NGQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
            return sub;
        }
        for (UIView *child in sub.subviews) {
            if ([child isKindOfClass:skinCls]) {
                objc_setAssociatedObject(child, &NGQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
                return child;
            }
        }
    }
    // 2. Sibling under bar.superview.
    UIView *parent = bar.superview;
    if (parent) {
        for (UIView *sib in parent.subviews) {
            if ([sib isKindOfClass:skinCls]) {
                objc_setAssociatedObject(sib, &NGQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
                return sib;
            }
        }
    }
    // 3. Fallback via QQTabBarController +appQQTabBarController / responder chain.
    Class tbcCls = NGQQTabBarControllerClass();
    if (tbcCls) {
        SEL tabBarViewSel = NSSelectorFromString(@"tabBarView");
        UIResponder *r = bar.nextResponder;
        for (int hop = 0; r && hop < 8; ++hop) {
            if ([r isKindOfClass:tbcCls] && tabBarViewSel && [r respondsToSelector:tabBarViewSel]) {
                id v = ((id (*)(id, SEL))objc_msgSend)(r, tabBarViewSel);
                if ([v isKindOfClass:skinCls]) {
                    objc_setAssociatedObject(v, &NGQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
                    return (UIView *)v;
                }
            }
            r = r.nextResponder;
        }
        SEL appSel = NSSelectorFromString(@"appQQTabBarController");
        if (appSel && [tbcCls respondsToSelector:appSel]) {
            id tbc = ((id (*)(id, SEL))objc_msgSend)(tbcCls, appSel);
            if ([tbc isKindOfClass:UITabBarController.class]) {
                UITabBarController *tc = (UITabBarController *)tbc;
                if (tc.tabBar == bar && tabBarViewSel && [tbc respondsToSelector:tabBarViewSel]) {
                    id v = ((id (*)(id, SEL))objc_msgSend)(tbc, tabBarViewSel);
                    if ([v isKindOfClass:skinCls]) {
                        objc_setAssociatedObject(v, &NGQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
                        return (UIView *)v;
                    }
                }
            }
        }
    }
    return nil;
}

static UITabBar *NGFindQQBarForSkin(UIView *skin) {
    if (!skin) return nil;
    // Check ancestors first (if QQSkinTabBar lives inside UITabBar).
    UIView *cur = skin.superview;
    for (int hop = 0; cur && hop < 4; ++hop) {
        if ([cur isKindOfClass:UITabBar.class]) return (UITabBar *)cur;
        cur = cur.superview;
    }
    // Check siblings under superview.
    UIView *parent = skin.superview;
    if (parent) {
        for (UIView *sib in parent.subviews) {
            if ([sib isKindOfClass:UITabBar.class]) return (UITabBar *)sib;
        }
    }
    // Check QQTabBarController +appQQTabBarController.
    Class tbcCls = NGQQTabBarControllerClass();
    if (tbcCls) {
        SEL appSel = NSSelectorFromString(@"appQQTabBarController");
        SEL tvSel = NSSelectorFromString(@"tabBarView");
        if (appSel && [tbcCls respondsToSelector:appSel]) {
            id tbc = ((id (*)(id, SEL))objc_msgSend)(tbcCls, appSel);
            if ([tbc isKindOfClass:UITabBarController.class] && tvSel && [tbc respondsToSelector:tvSel]) {
                id v = ((id (*)(id, SEL))objc_msgSend)(tbc, tvSel);
                if (v == skin) return ((UITabBarController *)tbc).tabBar;
            }
        }
    }
    id assoc = objc_getAssociatedObject(skin, &NGQQSkinBarAssocKey);
    if ([assoc isKindOfClass:UITabBar.class]) return (UITabBar *)assoc;
    return nil;
}

static UITabBar *NGFindQQBarForView(UIView *view) {
    if (!view) return nil;
    Class skinCls = NGQQSkinTabBarClass();
    UIView *cur = view;
    for (int hop = 0; cur && hop < 6; ++hop) {
        if ([cur isKindOfClass:UITabBar.class]) return (UITabBar *)cur;
        if (skinCls && [cur isKindOfClass:skinCls]) return NGFindQQBarForSkin(cur);
        cur = cur.superview;
    }
    return nil;
}

static UITabBar *NGFindQQBarForNav(UINavigationController *nav) {
    if ([nav isKindOfClass:UIViewController.class]) {
        UITabBarController *tbc = nav.tabBarController;
        if (tbc && tbc.tabBar) return tbc.tabBar;
    }
    Class tbcCls = NGQQTabBarControllerClass();
    if (tbcCls) {
        SEL appSel = NSSelectorFromString(@"appQQTabBarController");
        if (appSel && [tbcCls respondsToSelector:appSel]) {
            id tbc = ((id (*)(id, SEL))objc_msgSend)(tbcCls, appSel);
            if ([tbc isKindOfClass:UITabBarController.class]) {
                return ((UITabBarController *)tbc).tabBar;
            }
        }
    }
    return nil;
}

static UITabBarController *NGFindQQTabBarController(UITabBar *bar) {
    if (!NGSystemTabIsQQHost() || !bar) return nil;
    UIResponder *r = bar.nextResponder;
    for (int hop = 0; r && hop < 6; ++hop) {
        if ([r isKindOfClass:UITabBarController.class] && ((UITabBarController *)r).tabBar == bar) {
            return (UITabBarController *)r;
        }
        r = r.nextResponder;
    }
    Class tbcCls = NGQQTabBarControllerClass();
    if (tbcCls) {
        SEL appSel = NSSelectorFromString(@"appQQTabBarController");
        if (appSel && [tbcCls respondsToSelector:appSel]) {
            id tbc = ((id (*)(id, SEL))objc_msgSend)(tbcCls, appSel);
            if ([tbc isKindOfClass:UITabBarController.class] && ((UITabBarController *)tbc).tabBar == bar) {
                return (UITabBarController *)tbc;
            }
        }
    }
    return nil;
}

static BOOL NGQQNavIsActivelyTransitioning(UINavigationController *nav) {
    if (!nav) return NO;
    if (nav.transitionCoordinator != nil) return YES;
    static NSArray<NSString *> *sels;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sels = @[@"isTransitioning", @"isInTransitionAnimation", @"isAnimating", @"isPanning", @"transitioning"];
    });
    Class cls = object_getClass(nav);
    for (NSString *name in sels) {
        SEL sel = NSSelectorFromString(name);
        Method m = sel ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 2) {
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (strcmp(ret, @encode(BOOL)) == 0) {
                if (((BOOL (*)(id, SEL))objc_msgSend)(nav, sel)) return YES;
            }
        }
    }
    return NO;
}

static UIView *NGFindQQToolBarRootView(UIView *control) {
    if (!NGSystemTabIsQQHost() || !control) return nil;
    Class rootCls = NGQQToolBarRootViewClass();
    if (!rootCls) return nil;
    if ([control isKindOfClass:rootCls]) return control;
    UIView *cur = control.superview;
    for (int hop = 0; cur && hop < 3; ++hop) {
        if ([cur isKindOfClass:rootCls]) return cur;
        cur = cur.superview;
    }
    return nil;
}

static UIView *NGFindQQButtonInRootView(UIView *root) {
    if (!root) return nil;
    Class btnCls = NGQQButtonClass();
    if (!btnCls) return nil;
    if ([root isKindOfClass:btnCls]) return root;
    SEL btnSel = NSSelectorFromString(@"button");
    if (btnSel && [root respondsToSelector:btnSel]) {
        id b = ((id (*)(id, SEL))objc_msgSend)(root, btnSel);
        if ([b isKindOfClass:btnCls] && [b isKindOfClass:UIControl.class]) return (UIView *)b;
    }
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:btnCls] && [sub isKindOfClass:UIControl.class]) return sub;
    }
    return nil;
}

static NSArray<UIView *> *NGQQTabControls(UITabBar *bar, NSInteger expectedCount) {
    if (!NGSystemTabIsQQHost() || expectedCount < 2 || expectedCount > 5 || !bar.window) return nil;
    UIView *skin = NGFindQQSkinTabBar(bar);
    if (!skin || !skin.window) return nil;
    Class rootCls = NGQQToolBarRootViewClass();
    Class btnCls = NGQQButtonClass();
    if (!btnCls) return nil;
    NSUInteger count = (NSUInteger)expectedCount;

    NSMutableArray<UIView *> *roots = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<UIView *> *buttons = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<UIView *> *queue = [skin.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 128; ++i) {
        UIView *view = queue[i];
        if (view.hidden || view.alpha <= 0.01) continue;
        if (rootCls && [view isKindOfClass:rootCls]) {
            UIView *btn = NGFindQQButtonInRootView(view);
            if (btn && !btn.hidden && !CGRectIsEmpty(btn.bounds)) {
                [roots addObject:view];
                [buttons addObject:btn];
            }
            continue;
        }
        if ([view isKindOfClass:btnCls] && [view isKindOfClass:UIControl.class]) {
            if (!CGRectIsEmpty(view.bounds)) [buttons addObject:view];
            continue;
        }
        if (queue.count + view.subviews.count <= 128) [queue addObjectsFromArray:view.subviews];
    }

    if (buttons.count != count) return nil;

    // If every QQToolBarRootView exposes barItem matching bar.items, align in exact item order.
    NSArray<UITabBarItem *> *items = bar.items;
    SEL barItemSel = NSSelectorFromString(@"barItem");
    if (roots.count == count && items.count == count && barItemSel) {
        NSMutableArray<UIView *> *ordered = [NSMutableArray arrayWithCapacity:count];
        BOOL exactAll = YES;
        for (NSUInteger idx = 0; idx < count; ++idx) {
            UITabBarItem *targetItem = items[idx];
            UIView *matchedBtn = nil;
            for (NSUInteger rIdx = 0; rIdx < roots.count; ++rIdx) {
                UIView *root = roots[rIdx];
                if (![root respondsToSelector:barItemSel]) continue;
                id rItem = ((id (*)(id, SEL))objc_msgSend)(root, barItemSel);
                if (rItem == targetItem) {
                    matchedBtn = buttons[rIdx];
                    break;
                }
            }
            if (!matchedBtn) { exactAll = NO; break; }
            CGRect f = [matchedBtn convertRect:matchedBtn.bounds toView:bar];
            if (!isfinite(CGRectGetMidX(f)) || f.size.width < 20.0 ||
                !CGRectContainsPoint(CGRectInset(bar.bounds, -4.0, -8.0), CGPointMake(CGRectGetMidX(f), CGRectGetMidY(f)))) {
                exactAll = NO;
                break;
            }
            [ordered addObject:matchedBtn];
        }
        if (exactAll && ordered.count == count) {
            return ordered;
        }
    }

    return NGValidatedControls(bar, buttons, count);
}

void NGSystemTabNote(NSString *reason, UITabBar *bar) {
    static NSMutableDictionary<NSString *, NSNumber *> *counts;
    static dispatch_queue_t logQueue;
    static dispatch_once_t queueOnce;
    if (!NSThread.isMainThread) return;
    if (!counts) counts = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%@/%@", reason, bar ? NSStringFromClass(object_getClass(bar)) : @"process"];
    NSInteger count = [counts[key] integerValue];
    if (count >= 8) return;
    counts[key] = @(count + 1);
    NSString *line = [NSString stringWithFormat:@"%@ %@ bars=%lu selected=%@ view=%.0fx%.0f\n", [NSDate date], key, (unsigned long)bar.items.count, bar.selectedItem ? @"yes" : @"no", bar.bounds.size.width, bar.bounds.size.height];
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/TheseusSystemTabs.log"];
    dispatch_once(&queueOnce, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        logQueue = dispatch_queue_create("com.ning.ios27anims.tabbar.log", attr);
    });
    dispatch_async(logQueue, ^{
        @autoreleasepool {
            NSFileManager *fm = NSFileManager.defaultManager;
            [fm createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            if (![fm fileExistsAtPath:path]) [fm createFileAtPath:path contents:nil attributes:nil];
            NSFileHandle *fd = [NSFileHandle fileHandleForWritingAtPath:path];
            @try { [fd seekToEndOfFile]; [fd writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; } @catch (NSException *e) { (void)e; }
            [fd closeFile];
        }
    });
}

static NSArray<UIView *> *NGValidatedControls(UITabBar *bar, NSMutableArray<UIView *> *controls, NSUInteger count) {
    if (controls.count != count) return nil;
    [controls sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat ax = [a convertPoint:CGPointMake(CGRectGetMidX(a.bounds), CGRectGetMidY(a.bounds)) toView:bar].x;
        CGFloat bx = [b convertPoint:CGPointMake(CGRectGetMidX(b.bounds), CGRectGetMidY(b.bounds)) toView:bar].x;
        return ax < bx ? NSOrderedAscending : (ax > bx ? NSOrderedDescending : NSOrderedSame);
    }];
    if (bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) {
        controls = [[controls.reverseObjectEnumerator allObjects] mutableCopy];
    }
    CGFloat last = NAN;
    for (UIView *control in controls) {
        CGRect frame = [control convertRect:control.bounds toView:bar];
        CGFloat center = CGRectGetMidX(frame);
        if (!isfinite(center) || frame.size.width < 20 || !CGRectContainsPoint(bar.bounds, CGPointMake(center, CGRectGetMidY(frame))) || (isfinite(last) && fabs(last-center) < 15)) return nil;
        last = center;
    }
    return controls;
}

NSArray<UIView *> *NGSystemTabControls(UITabBar *bar, NSInteger expectedCount) {
    if (expectedCount < 2 || expectedCount > 5 || !bar.window) return nil;
    NSUInteger count = (NSUInteger)expectedCount;

    // Only UIKit-generated tab buttons qualify; custom bars remain untouched.
    Class button = NGTabBarButtonClass();
    if (!button) return nil;
    NSMutableArray<UIView *> *controls = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<UIView *> *queue = [bar.subviews mutableCopy];
    for (NSUInteger index = 0; index < queue.count && index < 128; index++) {
        UIView *view = queue[index];
        if (view.hidden) continue;
        if ([view isKindOfClass:button] && [view isKindOfClass:UIControl.class]) {
            if (CGRectIsEmpty(view.bounds)) return nil;
            [controls addObject:view];
        } else {
            [queue addObjectsFromArray:view.subviews];
        }
        if (queue.count > 128 || controls.count > count) return nil;
    }
    NSArray<UIView *> *validated = NGValidatedControls(bar, controls, count);
    if (validated) return validated;
    if (NGSystemTabIsQQHost()) return NGQQTabControls(bar, expectedCount);
    return nil;
}

NSString *NGSystemTabButtonTitle(UIView *control, NSString *badgeValue) {
    if (NGSystemTabIsQQHost() && [control isKindOfClass:NGQQButtonClass()]) {
        SEL lblSel = NSSelectorFromString(@"titleLabel");
        if (lblSel && [control respondsToSelector:lblSel]) {
            id lbl = ((id (*)(id, SEL))objc_msgSend)(control, lblSel);
            if ([lbl isKindOfClass:UILabel.class]) {
                NSString *t = [((UILabel *)lbl).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (t.length > 0 && ![t isEqualToString:badgeValue]) return t;
            }
        }
        SEL titleSel = NSSelectorFromString(@"title");
        if (titleSel && [control respondsToSelector:titleSel]) {
            id tObj = ((id (*)(id, SEL))objc_msgSend)(control, titleSel);
            if ([tObj isKindOfClass:NSString.class]) {
                NSString *t = [(NSString *)tObj stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (t.length > 0 && ![t isEqualToString:badgeValue]) return t;
            }
        }
    }
    // Do not use badge text or a full accessibility utterance as a visible title.
    NSMutableArray<UIView *> *queue = [control.subviews mutableCopy];
    NSString *title = nil;
    for (NSUInteger i = 0; i < queue.count && i < 32; ++i) {
        UIView *view = queue[i];
        const char *cname = class_getName([view class]);
        if (cname && strcasestr(cname, "badge") != NULL) continue;
        if ([view isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)view;
            NSString *text = [label.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (text.length > 0 && ![text isEqualToString:badgeValue] && (!view.hidden || title == nil)) {
                if (!view.hidden) return text;
                title = text;
            }
        }
        if (queue.count + view.subviews.count <= 32) [queue addObjectsFromArray:view.subviews];
    }
    return title;
}

static char NGTabImageVisibleKey;

static BOOL NGTabClassNameIgnored(const char *cname) {
    if (!cname) return NO;
    return strcasestr(cname, "badge") != NULL ||
           strcasestr(cname, "reddot") != NULL ||
           strcasestr(cname, "background") != NULL ||
           strcasestr(cname, "backdrop") != NULL ||
           strcasestr(cname, "separator") != NULL ||
           strcasestr(cname, "divider") != NULL ||
           strcasestr(cname, "shadow") != NULL ||
           strcasestr(cname, "theseus") != NULL;
}

BOOL NGSystemTabImageIsVisible(UIImage *image) {
    if (!image) return NO;
    CGSize size = image.size;
    if (!isfinite(size.width) || !isfinite(size.height) || size.width < 1.0 || size.height < 1.0) return NO;
    if (@available(iOS 13.0, *)) {
        if (image.symbolImage) return YES;
    }
    NSNumber *cached = objc_getAssociatedObject(image, &NGTabImageVisibleKey);
    if (cached != nil) return cached.boolValue;
    uint8_t alpha[16 * 16] = {0};
    CGContextRef ctx = CGBitmapContextCreate(alpha, 16, 16, 8, 16, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    BOOL visible = YES;
    if (ctx) {
        CGContextSetInterpolationQuality(ctx, kCGInterpolationLow);
        CGImageRef cg = image.CGImage;
        if (cg) {
            CGContextDrawImage(ctx, CGRectMake(0, 0, 16, 16), cg);
        } else {
            UIGraphicsPushContext(ctx);
            CGContextTranslateCTM(ctx, 0, 16);
            CGContextScaleCTM(ctx, 1, -1);
            [image drawInRect:CGRectMake(0, 0, 16, 16)];
            UIGraphicsPopContext();
        }
        CGContextRelease(ctx);
        visible = NO;
        for (NSUInteger i = 0; i < sizeof(alpha); ++i) {
            if (alpha[i] > 0) { visible = YES; break; }
        }
    }
    objc_setAssociatedObject(image, &NGTabImageVisibleKey, @(visible), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return visible;
}

static UIImage *NGTabImageFromLayer(CALayer *layer, CGFloat scale) {
    id contents = layer.contents;
    if (!contents || CFGetTypeID((__bridge CFTypeRef)contents) != CGImageGetTypeID()) return nil;
    CGImageRef cg = (__bridge CGImageRef)contents;
    CGFloat s = (isfinite(scale) && scale > 0) ? scale : 2.0;
    CGFloat w = (CGFloat)CGImageGetWidth(cg) / s;
    CGFloat h = (CGFloat)CGImageGetHeight(cg) / s;
    if (w < 4.0 || h < 4.0 || w > 128.0 || h > 128.0) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg scale:s orientation:UIImageOrientationUp];
    return NGSystemTabImageIsVisible(img) ? img : nil;
}

static UIImage *NGTabSnapshotIconView(UIView *view, CGFloat scale) {
    CGRect bounds = view.bounds;
    if (CGRectIsEmpty(bounds) || bounds.size.width < 10.0 || bounds.size.height < 10.0 ||
        bounds.size.width > 64.0 || bounds.size.height > 64.0) return nil;
    NSMutableArray<UIView *> *hiddenSubs = [NSMutableArray array];
    for (UIView *sub in view.subviews) {
        if (sub.hidden) continue;
        const char *cname = class_getName([sub class]);
        if ([sub isKindOfClass:UILabel.class] || (cname && (strcasestr(cname, "badge") != NULL || strcasestr(cname, "reddot") != NULL))) {
            sub.hidden = YES;
            [hiddenSubs addObject:sub];
        }
    }
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    fmt.scale = (isfinite(scale) && scale > 0) ? scale : 2.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:bounds.size format:fmt];
    UIImage *snap = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [view.layer renderInContext:ctx.CGContext];
    }];
    for (UIView *sub in hiddenSubs) sub.hidden = NO;
    if (!NGSystemTabImageIsVisible(snap)) return nil;
    return [snap imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static UIImage *NGTabExtractImageFromSubtree(UIView *root, CGFloat maxSlotWidth, CGFloat scale, BOOL allowSnapshot) {
    if (!root) return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    UIImage *hiddenImage = nil;
    UIImage *layerImage = nil;
    UIView *vectorCandidate = nil;
    for (NSUInteger i = 0; i < queue.count && i < 64; ++i) {
        UIView *view = queue[i];
        const char *cname = class_getName([view class]);
        if (view != root && NGTabClassNameIgnored(cname)) continue;
        BOOL visible = !view.hidden && view.alpha > 0.01;
        CGRect vb = view.bounds;
        BOOL reasonableSize = vb.size.width <= maxSlotWidth * 1.45 && vb.size.height <= 96.0;
        if ([view isKindOfClass:UIImageView.class]) {
            UIImageView *iv = (UIImageView *)view;
            UIImage *image = (iv.highlighted && iv.highlightedImage) ? iv.highlightedImage : (iv.image ?: iv.highlightedImage);
            if (image && image.size.width <= 128.0 && image.size.height <= 128.0 &&
                NGSystemTabImageIsVisible(image)) {
                if (visible) return image;
                if (!hiddenImage) hiddenImage = image;
            }
        } else if ([view isKindOfClass:UIButton.class]) {
            UIButton *btn = (UIButton *)view;
            UIImage *image = btn.currentImage ?: [btn imageForState:UIControlStateSelected] ?: [btn imageForState:UIControlStateNormal];
            if (image && image.size.width <= 128.0 && image.size.height <= 128.0 &&
                NGSystemTabImageIsVisible(image)) {
                if (visible) return image;
                if (!hiddenImage) hiddenImage = image;
            }
        } else if (visible && reasonableSize && ![view isKindOfClass:UILabel.class]) {
            if (!layerImage) {
                UIImage *cgImg = NGTabImageFromLayer(view.layer, scale);
                if (cgImg) layerImage = cgImg;
            }
            if (allowSnapshot && !vectorCandidate && view != root &&
                vb.size.width >= 14.0 && vb.size.height >= 14.0 &&
                vb.size.width <= 56.0 && vb.size.height <= 56.0 &&
                vb.size.width <= vb.size.height * 2.0 && vb.size.height <= vb.size.width * 2.0) {
                if (view.layer.sublayers.count > 0 || [view class] != UIView.class) {
                    vectorCandidate = view;
                }
            }
        }
        if (queue.count + view.subviews.count <= 64) [queue addObjectsFromArray:view.subviews];
    }
    if (layerImage) return layerImage;
    if (hiddenImage) return hiddenImage;
    if (allowSnapshot && vectorCandidate) {
        return NGTabSnapshotIconView(vectorCandidate, scale);
    }
    return nil;
}

UIImage *NGSystemTabButtonImage(UIView *control) {
    CGFloat scale = control.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0) scale = UIScreen.mainScreen.scale;
    CGFloat slotW = MAX(control.bounds.size.width, 64.0);
    return NGTabExtractImageFromSubtree(control, slotW, scale, NO);
}

UIImage *NGSystemTabBarIconForTab(UITabBar *bar, UIView *control, NSInteger index, NSInteger count) {
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
    CGRect slot = control ? [control convertRect:control.bounds toView:bar] : CGRectZero;
    if (CGRectIsEmpty(slot) && count > 0 && bar.bounds.size.width > 0) {
        CGFloat w = bar.bounds.size.width / (CGFloat)count;
        slot = CGRectMake((CGFloat)index * w, 0, w, bar.bounds.size.height);
    }
    CGFloat slotW = MAX(slot.size.width, 64.0);
    // 1. Standard UIKit UITabBarButton image / button / layer contents.
    UIImage *direct = control ? NGTabExtractImageFromSubtree(control, slotW, scale, NO) : nil;
    if (direct) return direct;
    // 2. Custom UITabBar subclasses (e.g. WeChat MMTabBar) place icon views as
    // siblings of UITabBarButton directly on bar or inside a wrapper subview.
    Class buttonCls = NGTabBarButtonClass();
    CGFloat minX = CGRectGetMinX(slot) - 8.0;
    CGFloat maxX = CGRectGetMaxX(slot) + 8.0;
    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    for (UIView *sub in bar.subviews) {
        if (sub == control || sub.hidden || sub.alpha <= 0.01) continue;
        if (buttonCls && [sub isKindOfClass:buttonCls]) continue;
        const char *cname = class_getName([sub class]);
        if (NGTabClassNameIgnored(cname)) continue;
        CGRect f = [sub convertRect:sub.bounds toView:bar];
        if (CGRectIsEmpty(f)) continue;
        if (f.size.width <= slotW * 1.45) {
            CGFloat cx = CGRectGetMidX(f);
            if (cx >= minX && cx <= maxX) [candidates addObject:sub];
        } else {
            // Full-width container inside custom tab bar holding per-tab item views.
            for (UIView *child in sub.subviews) {
                if (child == control || child.hidden || child.alpha <= 0.01) continue;
                if (buttonCls && [child isKindOfClass:buttonCls]) continue;
                const char *ccname = class_getName([child class]);
                if (NGTabClassNameIgnored(ccname)) continue;
                CGRect cf = [child convertRect:child.bounds toView:bar];
                if (CGRectIsEmpty(cf) || cf.size.width > slotW * 1.45) continue;
                CGFloat cx = CGRectGetMidX(cf);
                if (cx >= minX && cx <= maxX) [candidates addObject:child];
            }
        }
    }
    for (UIView *cand in candidates) {
        UIImage *img = NGTabExtractImageFromSubtree(cand, slotW, scale, NO);
        if (img) return img;
    }
    for (UIView *cand in candidates) {
        UIImage *img = NGTabExtractImageFromSubtree(cand, slotW, scale, YES);
        if (img) return img;
    }
    // 3. Fallback vector snapshot inside UITabBarButton itself.
    if (control) {
        return NGTabExtractImageFromSubtree(control, slotW, scale, YES);
    }
    return nil;
}

static UIImage *NGQQExtractButtonIcon(UIView *control, BOOL selected, CGFloat scale) {
    if (!control || ![control isKindOfClass:NGQQButtonClass()]) return nil;
    UIImage *img = nil;
    SEL ivSel = NSSelectorFromString(@"imageView");
    if (ivSel && [control respondsToSelector:ivSel]) {
        id ivObj = ((id (*)(id, SEL))objc_msgSend)(control, ivSel);
        if ([ivObj isKindOfClass:UIImageView.class]) {
            UIImageView *iv = (UIImageView *)ivObj;
            UIImage *primary = selected ? iv.highlightedImage : iv.image;
            UIImage *fallback = selected ? iv.image : iv.highlightedImage;
            if (NGSystemTabImageIsVisible(primary)) img = primary;
            else if (NGSystemTabImageIsVisible(fallback)) img = fallback;
        }
    }
    if (!img) {
        // Fallback for pure-Lottie / APNG QQ themes where imageView has no image.
        SEL lottieSel = NSSelectorFromString(selected ? @"highlightLottieView" : @"normalLottieView");
        if (lottieSel && [control respondsToSelector:lottieSel]) {
            id lv = ((id (*)(id, SEL))objc_msgSend)(control, lottieSel);
            if ([lv isKindOfClass:UIView.class]) {
                UIView *v = (UIView *)lv;
                if (!CGRectIsEmpty(v.bounds) && !v.hidden && v.alpha > 0.01) {
                    img = NGTabSnapshotIconView(v, scale);
                }
            }
        }
        if (!img) {
            SEL apngSel = NSSelectorFromString(@"apngImageView");
            if (apngSel && [control respondsToSelector:apngSel]) {
                id av = ((id (*)(id, SEL))objc_msgSend)(control, apngSel);
                if ([av isKindOfClass:UIImageView.class]) {
                    UIImageView *aiv = (UIImageView *)av;
                    if (NGSystemTabImageIsVisible(aiv.image)) img = aiv.image;
                    else if (!CGRectIsEmpty(aiv.bounds) && !aiv.hidden && aiv.alpha > 0.01) {
                        img = NGTabSnapshotIconView(aiv, scale);
                    }
                }
            }
        }
    }
    if (!img) {
        UIView *root = NGFindQQToolBarRootView(control);
        SEL rootIconSel = NSSelectorFromString(@"iconImage");
        if (root && rootIconSel && [root respondsToSelector:rootIconSel]) {
            id riv = ((id (*)(id, SEL))objc_msgSend)(root, rootIconSel);
            if ([riv isKindOfClass:UIImageView.class]) {
                UIImage *cand = ((UIImageView *)riv).image;
                if (NGSystemTabImageIsVisible(cand)) img = cand;
            }
        }
    }
    if (!img) {
        CGFloat slotW = MAX(control.bounds.size.width, 64.0);
        img = NGTabExtractImageFromSubtree(control, slotW, scale, YES);
    }
    if (!img) return nil;
    if (@available(iOS 13.0, *)) {
        if (img.symbolImage) return img;
    }
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

UIImage *NGSystemTabBarIconForState(UITabBar *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected) {
    if (NGSystemTabIsQQHost() && control && [control isKindOfClass:NGQQButtonClass()]) {
        CGFloat scale = bar.traitCollection.displayScale;
        if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
        UIImage *qqImg = NGQQExtractButtonIcon(control, selected, scale);
        if (qqImg) return qqImg;
    }
    return NGSystemTabBarIconForTab(bar, control, index, count);
}

NSString *NGSystemTabBadgeValue(UITabBar *bar, UIView *control, NSInteger index) {
    NSArray<UITabBarItem *> *items = bar.items;
    if (index >= 0 && (NSUInteger)index < items.count) {
        NSString *native = items[(NSUInteger)index].badgeValue;
        if (native.length > 0) return native;
    }
    if (!NGSystemTabIsQQHost() || !control) return nil;
    UIView *root = NGFindQQToolBarRootView(control);
    if (!root) return nil;

    NSUInteger unread = 0;
    SEL unreadSel = NSSelectorFromString(@"unreadCount");
    if (unreadSel && [root respondsToSelector:unreadSel]) {
        Method m = class_getInstanceMethod(object_getClass(root), unreadSel);
        if (m && method_getNumberOfArguments(m) == 2) {
            unread = ((NSUInteger (*)(id, SEL))objc_msgSend)(root, unreadSel);
        }
    }
    if (unread == 0) {
        SEL tagSel = NSSelectorFromString(@"unreadTagView");
        if (tagSel && [root respondsToSelector:tagSel]) {
            id tv = ((id (*)(id, SEL))objc_msgSend)(root, tagSel);
            if ([tv isKindOfClass:UIView.class] && !((UIView *)tv).hidden && ((UIView *)tv).alpha > 0.01) {
                if (unreadSel && [tv respondsToSelector:unreadSel]) {
                    unread = ((NSUInteger (*)(id, SEL))objc_msgSend)(tv, unreadSel);
                }
            }
        }
    }
    if (unread > 0) {
        return unread > 99 ? @"99+" : [NSString stringWithFormat:@"%lu", (unsigned long)unread];
    }

    BOOL hasRed = NO;
    SEL hasRedSel = NSSelectorFromString(@"hasRedBadge");
    if (hasRedSel && [root respondsToSelector:hasRedSel]) {
        hasRed = ((BOOL (*)(id, SEL))objc_msgSend)(root, hasRedSel);
    }
    if (hasRed) {
        SEL textSel = NSSelectorFromString(@"redBadgeText");
        if (textSel && [root respondsToSelector:textSel]) {
            id txt = ((id (*)(id, SEL))objc_msgSend)(root, textSel);
            if ([txt isKindOfClass:NSString.class]) {
                NSString *trimmed = [(NSString *)txt stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (trimmed.length > 0) return trimmed;
            }
        }
        return @"\u200B";
    }
    SEL normalTagSel = NSSelectorFromString(@"normalTagView");
    if (normalTagSel && [root respondsToSelector:normalTagSel]) {
        id nv = ((id (*)(id, SEL))objc_msgSend)(root, normalTagSel);
        if ([nv isKindOfClass:UIView.class] && !((UIView *)nv).hidden && ((UIView *)nv).alpha > 0.01) {
            return @"\u200B";
        }
    }
    return nil;
}

UIView *NGSystemTabSecondaryHostView(UITabBar *bar) {
    if (!NGSystemTabIsQQHost() || !bar) return nil;
    UIView *skin = NGFindQQSkinTabBar(bar);
    if (!skin || [skin isDescendantOfView:bar]) return nil;
    return skin;
}

UIView *NGSystemTabPreferredHostView(UITabBar *bar) {
    if (!NGSystemTabIsQQHost() || !bar) return nil;
    UITabBarController *tbc = NGFindQQTabBarController(bar);
    if (!tbc) return nil;

    // Case 1: Selected tab is a UINavigationController -> mount on its root VC view
    // so secondary pages (Chat) slide cleanly over the capsule and swipe-back reveals
    // the capsule on frame 1, immune to NSKVONotifying_UITabBar's bogus upward Y animation.
    UIViewController *selVC = tbc.selectedViewController;
    if ([selVC isKindOfClass:UINavigationController.class]) {
        UINavigationController *innerNav = (UINavigationController *)selVC;
        UIViewController *rootVC = innerNav.viewControllers.firstObject;
        UIView *rootView = rootVC.viewIfLoaded;
        if (rootView && ![rootView isKindOfClass:UIScrollView.class]) {
            UIWindow *win = rootView.window ?: bar.window;
            if (rootView.window && win) {
                CGRect box = [rootView convertRect:rootView.bounds toView:win];
                if (isfinite(box.size.width) && isfinite(box.size.height) &&
                    box.size.width >= win.bounds.size.width * 0.95 &&
                    CGRectGetMaxY(box) >= CGRectGetMaxY(win.bounds) - 2.0) {
                    return rootView;
                }
            } else if (rootView.bounds.size.width >= 260.0 && rootView.bounds.size.height >= 400.0) {
                return rootView;
            }
        }
    }

    // Case 2: QQTabBarController itself lives inside an outer QQNavigationController ->
    // mount on tbc.view and anchor to its bounds bottom instead of tracking bar.frame.minY.
    UIView *tbcView = tbc.viewIfLoaded;
    if (tbcView && ![tbcView isKindOfClass:UIScrollView.class]) {
        UIWindow *win = tbcView.window ?: bar.window;
        if (tbcView.window && win) {
            CGRect box = [tbcView convertRect:tbcView.bounds toView:win];
            if (isfinite(box.size.width) && isfinite(box.size.height) &&
                box.size.width >= win.bounds.size.width * 0.95 &&
                CGRectGetMaxY(box) >= CGRectGetMaxY(win.bounds) - 2.0) {
                return tbcView;
            }
        } else if (tbcView.bounds.size.width >= 260.0 && tbcView.bounds.size.height >= 400.0) {
            return tbcView;
        }
    }
    return nil;
}

NSInteger NGSystemTabTransitionState(UITabBar *bar) {
    if (!NGSystemTabIsQQHost() || !bar) return 0;
    UITabBarController *tbc = NGFindQQTabBarController(bar);
    if (!tbc) return 0;
    BOOL inSecondary = NO;
    UIViewController *selVC = tbc.selectedViewController;
    if ([selVC isKindOfClass:UINavigationController.class]) {
        UINavigationController *innerNav = (UINavigationController *)selVC;
        if (NGQQNavIsActivelyTransitioning(innerNav)) return 1;
        if (innerNav.viewControllers.count > 1) inSecondary = YES;
    }
    UINavigationController *outerNav = tbc.navigationController;
    if (outerNav) {
        if (NGQQNavIsActivelyTransitioning(outerNav)) return 1;
        if (outerNav.viewControllers.count > 1) inSecondary = YES;
    }
    return inSecondary ? 2 : 0;
}

BOOL NGSystemTabSecondaryHidden(UITabBar *bar) {
    if (!NGSystemTabIsQQHost() || !bar) return NO;
    UIView *skin = NGFindQQSkinTabBar(bar);
    if (!skin) return NO;
    if (skin.hidden) return YES;
    CGFloat opacity = skin.alpha;
    if (skin.layer.animationKeys.count > 0) {
        CALayer *pres = skin.layer.presentationLayer;
        if (pres) opacity = pres.opacity;
    }
    return opacity <= 0.01;
}

UIUserInterfaceStyle NGSystemTabEffectiveStyle(UITabBar *bar, UIUserInterfaceStyle baseStyle) {
    if (!NGSystemTabIsQQHost() || !bar) return baseStyle;
    UIView *skin = NGFindQQSkinTabBar(bar);
    if (skin) {
        NSNumber *darkStyle = objc_getAssociatedObject(skin, &NGQQSkinDarkStyleAssocKey);
        if (darkStyle != nil && darkStyle.boolValue) return UIUserInterfaceStyleDark;
    }
    return baseStyle;
}

void NGSystemTabSyncSecondaryMask(UITabBar *bar, BOOL presented) {
    if (!NGSystemTabIsQQHost() || !pthread_main_np()) return;
    UIView *skin = bar ? NGFindQQSkinTabBar(bar) : nil;
    if (!presented || !skin || [skin isDescendantOfView:bar]) {
        CALayer *prev = NGQQSkinWatchedLayer;
        if (prev && NGQQSkinMaskLayer && prev.mask == NGQQSkinMaskLayer) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            prev.mask = nil;
            [CATransaction commit];
        }
        NGQQSkinWatchedLayer = nil;
        atomic_store_explicit(&NGQQSkinLayerPtrAtomic, NULL, memory_order_release);
        return;
    }
    CALayer *layer = skin.layer;
    if (!layer) return;
    if (!NGQQSkinMaskLayer) {
        NGQQSkinMaskLayer = [CALayer layer];
        NGQQSkinMaskLayer.backgroundColor = UIColor.clearColor.CGColor;
    }
    if (NGQQSkinWatchedLayer != layer) {
        CALayer *old = NGQQSkinWatchedLayer;
        if (old && old.mask == NGQQSkinMaskLayer) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            old.mask = nil;
            [CATransaction commit];
        }
        NGQQSkinWatchedLayer = layer;
        atomic_store_explicit(&NGQQSkinLayerPtrAtomic, (__bridge void *)layer, memory_order_release);
    }
    if (layer.mask != NGQQSkinMaskLayer || !CGRectEqualToRect(NGQQSkinMaskLayer.frame, skin.bounds)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        NGQQSkinMaskLayer.frame = skin.bounds;
        if (layer.mask != NGQQSkinMaskLayer) layer.mask = NGQQSkinMaskLayer;
        [CATransaction commit];
    }
}

BOOL NGSystemTabControlSelected(UIView *control) {
    if ([control respondsToSelector:@selector(isSelected)]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(control, @selector(isSelected))) return YES;
    }
    if (NGSystemTabIsQQHost()) {
        UIView *root = NGFindQQToolBarRootView(control);
        if (root && [root respondsToSelector:@selector(isSelected)]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(root, @selector(isSelected));
        }
    }
    return NO;
}

BOOL NGSystemTabControlEnabled(UIView *control) {
    if ([control isKindOfClass:UIControl.class]) return ((UIControl *)control).enabled;
    return YES;
}

NSInteger NGSystemTabSelectedIndex(UITabBar *bar, NSArray<UIView *> *controls) {
    if (bar.selectedItem && bar.items) {
        NSUInteger index = [bar.items indexOfObjectIdenticalTo:bar.selectedItem];
        if (index != NSNotFound && index < controls.count) return (NSInteger)index;
    }
    for (NSUInteger i = 0; i < controls.count; i++) {
        if (NGSystemTabControlSelected(controls[i])) return (NSInteger)i;
    }
    if (NGSystemTabIsQQHost()) {
        Class tbcCls = NGQQTabBarControllerClass();
        SEL appSel = NSSelectorFromString(@"appQQTabBarController");
        if (tbcCls && appSel && [tbcCls respondsToSelector:appSel]) {
            id tbc = ((id (*)(id, SEL))objc_msgSend)(tbcCls, appSel);
            if ([tbc isKindOfClass:UITabBarController.class] && ((UITabBarController *)tbc).tabBar == bar) {
                NSUInteger idx = ((UITabBarController *)tbc).selectedIndex;
                if (idx < controls.count) return (NSInteger)idx;
            }
        }
    }
    return -1;
}

static BOOL NGQQActivateControl(UITabBar *bar, UIView *control, NSInteger index) {
    if (!NGSystemTabIsQQHost() || ![control isKindOfClass:NGQQButtonClass()] || ![control isKindOfClass:UIControl.class]) {
        return NO;
    }
    UIControl *button = (UIControl *)control;
    if (!button.enabled) return NO;
    UIView *skin = NGFindQQSkinTabBar(bar);
    NSArray<UITabBarItem *> *items = bar.items;
    NSInteger prevIndex = (bar.selectedItem && items) ? (NSInteger)[items indexOfObjectIdenticalTo:bar.selectedItem] : -1;

    static CFTimeInterval lastSameTapTime = 0;
    static NSInteger lastSameTapIndex = -1;
    CFTimeInterval now = CACurrentMediaTime();
    if (index == prevIndex) {
        BOOL isDouble = (lastSameTapIndex == index && (now - lastSameTapTime) <= 0.35);
        lastSameTapTime = isDouble ? 0 : now;
        lastSameTapIndex = index;
        if (isDouble && skin) {
            SEL dblSel = NSSelectorFromString(@"tabBarDoubleTap:");
            Method m = dblSel ? class_getInstanceMethod(object_getClass(skin), dblSel) : NULL;
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, arg[8] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, arg, sizeof(arg));
                if (ret[0] == 'v' && arg[0] == '@') {
                    id tapArg = nil;
                    for (UIGestureRecognizer *gr in skin.gestureRecognizers) {
                        if ([gr isKindOfClass:UITapGestureRecognizer.class] &&
                            ((UITapGestureRecognizer *)gr).numberOfTapsRequired == 2) {
                            tapArg = gr;
                            break;
                        }
                    }
                    ((void (*)(id, SEL, id))objc_msgSend)(skin, dblSel, tapArg ?: (id)button);
                    return YES;
                }
            }
        }
    } else {
        lastSameTapTime = 0;
        lastSameTapIndex = index;
    }

    // 1. Standard UIControl target-action if registered on QQButton.
    UIControlEvents nativeEvent = NGActivationEvent(button);
    if (nativeEvent) {
        [button sendActionsForControlEvents:nativeEvent];
    } else {
        // 2. QQButton internal single-tap gesture handler.
        UITapGestureRecognizer *singleTap = nil;
        for (UIGestureRecognizer *gr in button.gestureRecognizers) {
            if ([gr isKindOfClass:UITapGestureRecognizer.class] &&
                ((UITapGestureRecognizer *)gr).numberOfTapsRequired == 1) {
                singleTap = (UITapGestureRecognizer *)gr;
                break;
            }
        }
        SEL tapSel = NSSelectorFromString(@"handleTapGesture:");
        Method tm = tapSel ? class_getInstanceMethod(object_getClass(button), tapSel) : NULL;
        if (singleTap && tm && method_getNumberOfArguments(tm) == 3) {
            char ret[8] = {0}, arg[8] = {0};
            method_getReturnType(tm, ret, sizeof(ret));
            method_getArgumentType(tm, 2, arg, sizeof(arg));
            if (ret[0] == 'v' && arg[0] == '@') {
                ((void (*)(id, SEL, id))objc_msgSend)(button, tapSel, singleTap);
            }
        }
    }

    // 3. Direct QQSkinTabBar -onTabBarItemSingleClick: if selection did not advance yet.
    BOOL switched = (items && (NSUInteger)index < items.count && bar.selectedItem == items[(NSUInteger)index]);
    if (!switched && skin) {
        SEL clickSel = NSSelectorFromString(@"onTabBarItemSingleClick:");
        Method cm = clickSel ? class_getInstanceMethod(object_getClass(skin), clickSel) : NULL;
        if (cm && method_getNumberOfArguments(cm) == 3) {
            char ret[8] = {0}, arg[8] = {0};
            method_getReturnType(cm, ret, sizeof(ret));
            method_getArgumentType(cm, 2, arg, sizeof(arg));
            if (ret[0] == 'v' && arg[0] == '@') {
                ((void (*)(id, SEL, id))objc_msgSend)(skin, clickSel, button);
                switched = (items && (NSUInteger)index < items.count && bar.selectedItem == items[(NSUInteger)index]);
            }
        }
    }

    // 4. Final fallback: drive QQTabBarController selectedIndex directly.
    if (!switched && index != prevIndex) {
        Class tbcCls = NGQQTabBarControllerClass();
        UITabBarController *tbc = nil;
        UIResponder *r = bar.nextResponder;
        for (int hop = 0; r && hop < 8; ++hop) {
            if ([r isKindOfClass:UITabBarController.class]) { tbc = (UITabBarController *)r; break; }
            r = r.nextResponder;
        }
        if (!tbc && tbcCls) {
            SEL appSel = NSSelectorFromString(@"appQQTabBarController");
            if (appSel && [tbcCls respondsToSelector:appSel]) {
                id obj = ((id (*)(id, SEL))objc_msgSend)(tbcCls, appSel);
                if ([obj isKindOfClass:UITabBarController.class]) tbc = (UITabBarController *)obj;
            }
        }
        if (tbc && (NSUInteger)index < tbc.viewControllers.count) {
            tbc.selectedIndex = (NSUInteger)index;
            if (items && (NSUInteger)index < items.count &&
                [tbc respondsToSelector:@selector(tabBar:didSelectItem:)]) {
                [tbc tabBar:bar didSelectItem:items[(NSUInteger)index]];
            }
        }
    }
    return YES;
}

BOOL NGActivateSystemTabControl(UITabBar *bar, UIView *control, NSInteger index) {
    if (!NSThread.isMainThread || NGSystemTabIsCapturing()) return NO;
    if (!bar || !control || !control.window || !bar.window || index < 0) return NO;
    if (NGSystemTabIsQQHost() && [control isKindOfClass:NGQQButtonClass()]) {
        return NGQQActivateControl(bar, control, index);
    }
    Class buttonClass = NGTabBarButtonClass();
    if (![control isKindOfClass:buttonClass] || ![control isKindOfClass:UIControl.class]) return NO;
    UIControl *button = (UIControl *)control;
    if (!button.enabled) return NO;
    // UIKit handles selection before dispatching its private control event.
    SEL buttonUp = NSSelectorFromString(@"_buttonUp:");
    Method method = class_getInstanceMethod(object_getClass(bar), buttonUp);
    if (method && method_getNumberOfArguments(method) == 3) {
        char ret[8] = {0}, arg[8] = {0};
        method_getReturnType(method, ret, sizeof(ret));
        method_getArgumentType(method, 2, arg, sizeof(arg));
        if (ret[0] == 'v' && arg[0] == '@') {
            ((void (*)(id, SEL, id))objc_msgSend)(bar, buttonUp, control);
            return YES;
        }
    }
    UIControlEvents nativeEvent = NGActivationEvent(button);
    if (nativeEvent) {
        [button sendActionsForControlEvents:nativeEvent];
        return YES;
    }
    NGSystemTabNote(@"no-button-action", bar);
    return NO;
}

NSString *NGTabResourceBundlePath(void) {
    Dl_info info = {0};
    if (!dladdr((const void *)&NGTabResourceBundlePath, &info) || !info.dli_fname) return nil;
    NSString *file = [NSFileManager.defaultManager stringWithFileSystemRepresentation:info.dli_fname length:strlen(info.dli_fname)];
    return [file.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"TheseusSystemTabsResources.bundle"];
}

static BOOL NGIsBaseBar(UITabBar *bar) {
    return pthread_main_np() && !NGSystemTabIsCapturing() &&
           [bar isKindOfClass:UITabBar.class];
}

#define NG_MAX_WATCHED_BARS 16
static void *NGWatchedLayerPtrs[NG_MAX_WATCHED_BARS];
static void *NGWatchedMaskPtrs[NG_MAX_WATCHED_BARS];
static _Atomic(void *) NGWatchedLayerPtrsAtomic[NG_MAX_WATCHED_BARS];
static __weak UITabBar *NGWatchedBars[NG_MAX_WATCHED_BARS];
static __weak CALayer *NGWatchedMasks[NG_MAX_WATCHED_BARS];
static NSUInteger NGWatchedCount;
static atomic_uint NGWatchedCountAtomic = ATOMIC_VAR_INIT(0);

#define NG_MAX_PORTAL_OVERLAYS 16
static void *NGActivePortalPtrs[NG_MAX_PORTAL_OVERLAYS];
static __weak CALayer *NGActivePortalLayers[NG_MAX_PORTAL_OVERLAYS];
static NSUInteger NGActivePortalCount;
static atomic_uint NGActivePortalCountAtomic = ATOMIC_VAR_INIT(0);

static BOOL NGInOverlayRender;
static BOOL NGInOverlaySnapshot;

static NSInteger NGFindWatchedLayerIndex(CALayer *layer) {
    if (!layer || NGWatchedCount == 0) return -1;
    void *ptr = (__bridge void *)layer;
    for (NSUInteger i = 0; i < NGWatchedCount; ++i) {
        if (NGWatchedLayerPtrs[i] == ptr) return (NSInteger)i;
    }
    return -1;
}

static BOOL NGIsWatchedLayerPtrFast(void *ptr) {
    if (!ptr) return NO;
    if (__builtin_expect(atomic_load_explicit(&NGQQSkinLayerPtrAtomic, memory_order_relaxed) == ptr, 0)) {
        return YES;
    }
    unsigned int count = atomic_load_explicit(&NGWatchedCountAtomic, memory_order_relaxed);
    if (__builtin_expect(count == 0, 1)) return NO;
    if (count > NG_MAX_WATCHED_BARS) count = NG_MAX_WATCHED_BARS;
    for (unsigned int i = 0; i < count; ++i) {
        if (atomic_load_explicit(&NGWatchedLayerPtrsAtomic[i], memory_order_relaxed) == ptr) {
            return YES;
        }
    }
    return NO;
}

static void NGRemoveWatchedSlot(NSUInteger idx) {
    if (idx >= NGWatchedCount) return;
    NSUInteger last = NGWatchedCount - 1;
    if (idx != last) {
        NGWatchedLayerPtrs[idx] = NGWatchedLayerPtrs[last];
        NGWatchedMaskPtrs[idx] = NGWatchedMaskPtrs[last];
        atomic_store_explicit(&NGWatchedLayerPtrsAtomic[idx], NGWatchedLayerPtrs[last], memory_order_relaxed);
        NGWatchedBars[idx] = NGWatchedBars[last];
        NGWatchedMasks[idx] = NGWatchedMasks[last];
    }
    NGWatchedLayerPtrs[last] = NULL;
    NGWatchedMaskPtrs[last] = NULL;
    atomic_store_explicit(&NGWatchedLayerPtrsAtomic[last], NULL, memory_order_relaxed);
    NGWatchedBars[last] = nil;
    NGWatchedMasks[last] = nil;
    NGWatchedCount = last;
    atomic_store_explicit(&NGWatchedCountAtomic, (unsigned int)last, memory_order_release);
}

static void NGRemovePortalSlot(NSUInteger idx) {
    if (idx >= NGActivePortalCount) return;
    NSUInteger last = NGActivePortalCount - 1;
    if (idx != last) {
        NGActivePortalPtrs[idx] = NGActivePortalPtrs[last];
        NGActivePortalLayers[idx] = NGActivePortalLayers[last];
    }
    NGActivePortalPtrs[last] = NULL;
    NGActivePortalLayers[last] = nil;
    NGActivePortalCount = last;
    atomic_store_explicit(&NGActivePortalCountAtomic, (unsigned int)last, memory_order_release);
}

static void NGTrackPortalOverlay(CALayer *portalLayer) {
    if (!portalLayer) return;
    void *ptr = (__bridge void *)portalLayer;
    for (NSUInteger i = 0; i < NGActivePortalCount; ) {
        CALayer *existing = NGActivePortalLayers[i];
        if (!existing) {
            NGRemovePortalSlot(i);
            continue;
        }
        if (existing == portalLayer || NGActivePortalPtrs[i] == ptr) {
            NGActivePortalPtrs[i] = ptr;
            NGActivePortalLayers[i] = portalLayer;
            return;
        }
        ++i;
    }
    if (NGActivePortalCount < NG_MAX_PORTAL_OVERLAYS) {
        NGActivePortalPtrs[NGActivePortalCount] = ptr;
        NGActivePortalLayers[NGActivePortalCount] = portalLayer;
        NGActivePortalCount++;
        atomic_store_explicit(&NGActivePortalCountAtomic, (unsigned int)NGActivePortalCount, memory_order_release);
    }
}

static BOOL NGHasTrackedPortalOverlay(CALayer *portalLayer) {
    if (__builtin_expect(atomic_load_explicit(&NGActivePortalCountAtomic, memory_order_relaxed) == 0 || !portalLayer, 1)) {
        return NO;
    }
    void *ptr = (__bridge void *)portalLayer;
    for (NSUInteger i = 0; i < NGActivePortalCount; ++i) {
        if (NGActivePortalPtrs[i] == ptr) return YES;
    }
    return NO;
}

static char NGPortalOverlayLayerKey;
static Class NGPortalLayerClass;

static UITabBar *NGFindWatchedBarForLayer(CALayer *layer, BOOL *outIsExact) {
    if (outIsExact) *outIsExact = NO;
    if (!layer || NGWatchedCount == 0) return nil;
    void *qqSkinPtr = atomic_load_explicit(&NGQQSkinLayerPtrAtomic, memory_order_relaxed);
    CALayer *cur = layer;
    for (int hop = 0; cur && hop < 8; ++hop) {
        if (qqSkinPtr && (__bridge void *)cur == qqSkinPtr) {
            CALayer *watchedSkin = NGQQSkinWatchedLayer;
            if (watchedSkin == cur && [watchedSkin.delegate isKindOfClass:UIView.class]) {
                UITabBar *qqBar = NGFindQQBarForSkin((UIView *)watchedSkin.delegate);
                if (qqBar && NGFindWatchedLayerIndex(qqBar.layer) >= 0) {
                    if (outIsExact) *outIsExact = (hop == 0);
                    return qqBar;
                }
            }
        }
        NSInteger idx = NGFindWatchedLayerIndex(cur);
        if (idx >= 0) {
            UITabBar *bar = NGWatchedBars[idx];
            CALayer *expected = NGWatchedMasks[idx];
            if (!bar || !expected || bar.layer != cur) {
                NGRemoveWatchedSlot((NSUInteger)idx);
                return nil;
            }
            if (outIsExact) *outIsExact = (hop == 0);
            return bar;
        }
        cur = cur.superlayer;
    }
    return nil;
}

static UITabBar *NGFindWatchedBarForView(UIView *view, BOOL *outIsExact) {
    if (outIsExact) *outIsExact = NO;
    if (!view || NGWatchedCount == 0) return nil;
    Class qqSkinCls = NGSystemTabIsQQHost() ? NGQQSkinTabBarClass() : Nil;
    UIView *cur = view;
    for (int hop = 0; cur && hop < 8; ++hop) {
        if (qqSkinCls && [cur isKindOfClass:qqSkinCls]) {
            UITabBar *qqBar = NGFindQQBarForSkin(cur);
            if (qqBar && NGFindWatchedLayerIndex(qqBar.layer) >= 0) {
                if (outIsExact) *outIsExact = (hop == 0);
                return qqBar;
            }
        }
        if ([cur isKindOfClass:UITabBar.class]) {
            NSInteger idx = NGFindWatchedLayerIndex(cur.layer);
            if (idx >= 0) {
                UITabBar *bar = NGWatchedBars[idx];
                CALayer *expected = NGWatchedMasks[idx];
                if (!bar || !expected || bar != cur) {
                    NGRemoveWatchedSlot((NSUInteger)idx);
                    return nil;
                }
                if (outIsExact) *outIsExact = (hop == 0);
                return bar;
            }
        }
        cur = cur.superview;
    }
    return nil;
}

void NGSystemTabWatchBarLayer(UITabBar *bar, CALayer *mask) {
    if (!pthread_main_np() || !bar || !mask) return;
    CALayer *layer = bar.layer;
    if (!layer) return;
    void *ptr = (__bridge void *)layer;
    void *maskPtr = (__bridge void *)mask;
    // Steady-state O(1) fast return: avoids object_getClass and __weak lock
    // traffic on 120Hz presentation frames when the exact (layer, mask) is
    // already registered.
    for (NSUInteger i = 0; i < NGWatchedCount; ++i) {
        if (NGWatchedLayerPtrs[i] == ptr && NGWatchedMaskPtrs[i] == maskPtr) {
            return;
        }
    }
    Class barCls = object_getClass(bar);
    if (barCls && barCls != UITabBar.class) {
        NGEnsureSubclassSnapshotHooks(barCls);
    }
    for (NSUInteger i = 0; i < NGWatchedCount; ) {
        UITabBar *existingBar = NGWatchedBars[i];
        CALayer *existingMask = NGWatchedMasks[i];
        if (!existingBar || !existingMask) {
            NGRemoveWatchedSlot(i);
            continue;
        }
        if (existingBar == bar || NGWatchedLayerPtrs[i] == ptr) {
            NGWatchedLayerPtrs[i] = ptr;
            NGWatchedMaskPtrs[i] = maskPtr;
            atomic_store_explicit(&NGWatchedLayerPtrsAtomic[i], ptr, memory_order_release);
            NGWatchedBars[i] = bar;
            NGWatchedMasks[i] = mask;
            return;
        }
        ++i;
    }
    if (NGWatchedCount < NG_MAX_WATCHED_BARS) {
        NGWatchedLayerPtrs[NGWatchedCount] = ptr;
        NGWatchedMaskPtrs[NGWatchedCount] = maskPtr;
        atomic_store_explicit(&NGWatchedLayerPtrsAtomic[NGWatchedCount], ptr, memory_order_release);
        NGWatchedBars[NGWatchedCount] = bar;
        NGWatchedMasks[NGWatchedCount] = mask;
        NGWatchedCount++;
        atomic_store_explicit(&NGWatchedCountAtomic, (unsigned int)NGWatchedCount, memory_order_release);
    }
}

void NGSystemTabUnwatchBarLayer(UITabBar *bar) {
    if (!pthread_main_np() || !bar || NGWatchedCount == 0) return;
    void *ptr = (__bridge void *)bar.layer;
    for (NSUInteger i = 0; i < NGWatchedCount; ) {
        UITabBar *existingBar = NGWatchedBars[i];
        if (!existingBar || existingBar == bar || (ptr && NGWatchedLayerPtrs[i] == ptr)) {
            NGRemoveWatchedSlot(i);
            continue;
        }
        ++i;
    }
}

static void NGRenderOverlayInContextUnlocked(UIView *overlay, CGRect frameInBar, CGContextRef ctx) {
    if (!overlay || !ctx || CGRectIsEmpty(frameInBar)) return;
    BOOL wasHidden = overlay.hidden;
    CGFloat oldAlpha = overlay.alpha;
    BOOL needRestore = wasHidden || oldAlpha <= 0.01;
    if (needRestore) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        overlay.hidden = NO;
        overlay.alpha = 1.0;
        [CATransaction commit];
    }
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, frameInBar.origin.x, frameInBar.origin.y);
    CGRect bounds = overlay.bounds;
    if (!CGRectIsEmpty(bounds) && bounds.size.width > 0 && bounds.size.height > 0) {
        CGFloat sx = frameInBar.size.width / bounds.size.width;
        CGFloat sy = frameInBar.size.height / bounds.size.height;
        if (isfinite(sx) && isfinite(sy) && (fabs(sx - 1.0) > 0.001 || fabs(sy - 1.0) > 0.001)) {
            CGContextScaleCTM(ctx, sx, sy);
        }
        BOOL dark = (overlay.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        BOOL reduce = UIAccessibilityIsReduceTransparencyEnabled();
        CGFloat radius = MIN(bounds.size.width, bounds.size.height) * 0.5;
        CGPathRef pill = CGPathCreateWithRoundedRect(bounds, radius, radius, NULL);
        if (pill) {
            CGContextAddPath(ctx, pill);
            CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:(dark ? 0.145 : 0.992)
                                                                  alpha:(reduce ? 1.0 : (dark ? 0.96 : 0.985))].CGColor);
            CGContextFillPath(ctx);
            CGPathRelease(pill);
        }
        [overlay.layer renderInContext:ctx];
    }
    CGContextRestoreGState(ctx);
    if (needRestore) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        overlay.hidden = wasHidden;
        overlay.alpha = oldAlpha;
        [CATransaction commit];
    }
}

static void NGRenderOverlayInContext(UIView *overlay, CGRect frameInBar, CGContextRef ctx) {
    if (!overlay || !ctx || NGInOverlayRender || CGRectIsEmpty(frameInBar)) return;
    NGInOverlayRender = YES;
    NGRenderOverlayInContextUnlocked(overlay, frameInBar, ctx);
    NGInOverlayRender = NO;
}

static UIImage *NGRenderOverlayImage(UIView *overlay, CGRect frameInBar, CGFloat pad, CGFloat scale) {
    if (!overlay || CGRectIsEmpty(frameInBar)) return nil;
    CGSize canvas = CGSizeMake(frameInBar.size.width + pad * 2.0, frameInBar.size.height + pad * 2.0);
    if (canvas.width <= 0 || canvas.height <= 0) return nil;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    fmt.scale = (isfinite(scale) && scale > 0) ? scale : UIScreen.mainScreen.scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGRect target = CGRectMake(pad, pad, frameInBar.size.width, frameInBar.size.height);
        NGRenderOverlayInContext(overlay, target, ctx.CGContext);
    }];
}

static UIView *NGMakeOverlaySnapshotView(UITabBar *bar, CGRect rect, BOOL afterUpdates) {
    UIView *overlay = [NGSystemTabsBridge overlayViewForBar:bar];
    CGRect frameInBar = [NGSystemTabsBridge overlayFrameInBar:bar];
    if (!overlay || CGRectIsEmpty(frameInBar) || CGRectIsEmpty(rect)) return nil;
    NGInOverlaySnapshot = YES;
    CGRect shifted = CGRectOffset(frameInBar, -rect.origin.x, -rect.origin.y);
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, rect.size.width, rect.size.height)];
    wrap.backgroundColor = UIColor.clearColor;
    wrap.opaque = NO;
    wrap.clipsToBounds = NO;
    wrap.userInteractionEnabled = NO;
    UIView *snap = nil;
    SEL liveSel = NSSelectorFromString(@"ngMakeLiveSnapshotView");
    if (liveSel && [overlay respondsToSelector:liveSel]) {
        id liveObj = ((id (*)(id, SEL))objc_msgSend)(overlay, liveSel);
        if ([liveObj isKindOfClass:UIView.class]) {
            snap = (UIView *)liveObj;
        }
    }
    if (!snap && afterUpdates && !overlay.hidden && overlay.window != nil && overlay.alpha > 0.01 && !CGRectIsEmpty(overlay.bounds)) {
        snap = [overlay snapshotViewAfterScreenUpdates:YES];
    }
    if (snap) {
        snap.frame = shifted;
        [wrap addSubview:snap];
    } else {
        CGFloat pad = 12.0;
        CGFloat scale = bar.traitCollection.displayScale;
        if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
        UIImage *img = NGRenderOverlayImage(overlay, shifted, pad, scale);
        if (img) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:img];
            iv.frame = CGRectInset(shifted, -pad, -pad);
            [wrap addSubview:iv];
        }
    }
    NGInOverlaySnapshot = NO;
    NGSystemTabNote(@"snapshot-bar-intercepted", bar);
    NGWakeBarForHost(bar, 0.65);
    return wrap;
}

static void NGClearPortalOverlay(CALayer *portalLayer) {
    if (__builtin_expect(!NGHasTrackedPortalOverlay(portalLayer), 1)) return;
    void *ptr = (__bridge void *)portalLayer;
    for (NSUInteger i = 0; i < NGActivePortalCount; ) {
        CALayer *existingLayer = NGActivePortalLayers[i];
        if (!existingLayer || existingLayer == portalLayer || NGActivePortalPtrs[i] == ptr) {
            NGRemovePortalSlot(i);
            continue;
        }
        ++i;
    }
    CALayer *existing = objc_getAssociatedObject(portalLayer, &NGPortalOverlayLayerKey);
    if (existing) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [existing removeFromSuperlayer];
        [CATransaction commit];
        objc_setAssociatedObject(portalLayer, &NGPortalOverlayLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void NGApplyPortalOverlay(CALayer *portalLayer, UITabBar *bar) {
    if (!portalLayer || !bar) return;
    UIView *overlay = [NGSystemTabsBridge overlayViewForBar:bar];
    CGRect frameInBar = [NGSystemTabsBridge overlayFrameInBar:bar];
    if (!overlay || CGRectIsEmpty(frameInBar)) {
        NGClearPortalOverlay(portalLayer);
        return;
    }
    CGFloat pad = 12.0;
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
    UIImage *img = NGRenderOverlayImage(overlay, frameInBar, pad, scale);
    if (!img || !img.CGImage) {
        NGClearPortalOverlay(portalLayer);
        return;
    }
    CALayer *layer = objc_getAssociatedObject(portalLayer, &NGPortalOverlayLayerKey);
    if (!layer) {
        layer = [CALayer layer];
        layer.contentsGravity = kCAGravityResize;
        objc_setAssociatedObject(portalLayer, &NGPortalOverlayLayerKey, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NGTrackPortalOverlay(portalLayer);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.contents = (__bridge id)img.CGImage;
    layer.contentsScale = img.scale > 0 ? img.scale : scale;
    layer.frame = CGRectInset(frameInBar, -pad, -pad);
    layer.hidden = NO;
    layer.opacity = 1.0;
    if (layer.superlayer != portalLayer) {
        [layer removeFromSuperlayer];
        [portalLayer addSublayer:layer];
    }
    [CATransaction commit];
}

static UIView *(*NGOrigSnapshotView)(UITabBar *, SEL, BOOL);
static UIView *(*NGOrigSnapshotViewZeroArg)(UITabBar *, SEL);
static UIView *(*NGOrigPrivateSnapshotView)(UITabBar *, SEL, BOOL);
static UIView *(*NGOrigResizableSnapshotView)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets);
static UIView *(*NGOrigPrivateResizableSnapshotView)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets);
static UIView *(*NGOrigLegacyResizableSnapshotView)(UITabBar *, SEL, CGRect, UIEdgeInsets);
static BOOL (*NGOrigDrawHierarchy)(UITabBar *, SEL, CGRect, BOOL);
static void (*NGOrigSetMask)(CALayer *, SEL, CALayer *);
static void (*NGOrigRenderInContext)(CALayer *, SEL, CGContextRef);
static void (*NGOrigPortalSetSourceLayer)(CALayer *, SEL, CALayer *);
static void (*NGOrigPortalViewSetSourceView)(UIView *, SEL, UIView *);
static id (*NGOrigPortalViewInitWithSourceView)(UIView *, SEL, UIView *);

#define NG_MAX_SUBCLASS_SNAP_HOOKS 32
typedef struct {
    Class cls;
    SEL sel;
    IMP orig;
} NGSubclassSnapEntry;
static NGSubclassSnapEntry NGSubclassSnapHooks[NG_MAX_SUBCLASS_SNAP_HOOKS];
static NSUInteger NGSubclassSnapHookCount;
static Class NGCheckedSubclasses[8];
static NSUInteger NGCheckedSubclassCount;
static BOOL NGInSnapshotFallback;

static IMP NGFindSubclassOrigIMP(Class cls, SEL sel, IMP fallback) {
    if (NGInSnapshotFallback) return fallback;
    for (NSUInteger i = 0; i < NGSubclassSnapHookCount; ++i) {
        if (NGSubclassSnapHooks[i].cls == cls && NGSubclassSnapHooks[i].sel == sel) {
            return NGSubclassSnapHooks[i].orig;
        }
    }
    return fallback;
}

static void NGPortalSetSourceLayer(CALayer *portalLayer, SEL cmd, CALayer *sourceLayer) {
    if (sourceLayer &&
        atomic_load_explicit(&NGWatchedCountAtomic, memory_order_relaxed) > 0 &&
        pthread_main_np() && !NGSystemTabIsCapturing()) {
        BOOL exact = NO;
        UITabBar *bar = NGFindWatchedBarForLayer(sourceLayer, &exact);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            NGOrigPortalSetSourceLayer(portalLayer, cmd, nil);
            if (exact) NGApplyPortalOverlay(portalLayer, bar);
            else NGClearPortalOverlay(portalLayer);
            NGSystemTabNote(@"portal-layer-intercepted", bar);
            return;
        }
    }
    if (__builtin_expect(atomic_load_explicit(&NGActivePortalCountAtomic, memory_order_relaxed) > 0, 0) &&
        pthread_main_np()) {
        NGClearPortalOverlay(portalLayer);
    }
    NGOrigPortalSetSourceLayer(portalLayer, cmd, sourceLayer);
}

static void NGPortalViewSetSourceView(UIView *portalView, SEL cmd, UIView *sourceView) {
    NGOrigPortalViewSetSourceView(portalView, cmd, sourceView);
    if (__builtin_expect(atomic_load_explicit(&NGWatchedCountAtomic, memory_order_relaxed) == 0, 1)) {
        if (__builtin_expect(atomic_load_explicit(&NGActivePortalCountAtomic, memory_order_relaxed) > 0, 0) &&
            !sourceView && pthread_main_np()) {
            NGClearPortalOverlay(portalView.layer);
        }
        return;
    }
    if (!pthread_main_np() || NGSystemTabIsCapturing()) return;
    if (!sourceView) {
        if (__builtin_expect(atomic_load_explicit(&NGActivePortalCountAtomic, memory_order_relaxed) > 0, 0)) {
            NGClearPortalOverlay(portalView.layer);
        }
        return;
    }
    BOOL exact = NO;
    UITabBar *bar = NGFindWatchedBarForView(sourceView, &exact);
    if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        CALayer *layer = portalView.layer;
        if (NGOrigPortalSetSourceLayer && NGPortalLayerClass && [layer isKindOfClass:NGPortalLayerClass]) {
            NGOrigPortalSetSourceLayer(layer, @selector(setSourceLayer:), nil);
        }
        if (exact) NGApplyPortalOverlay(layer, bar);
        else NGClearPortalOverlay(layer);
        NGSystemTabNote(@"portal-view-intercepted", bar);
    }
}

static id NGPortalViewInitWithSourceView(UIView *portalView, SEL cmd, UIView *sourceView) {
    UIView *res = NGOrigPortalViewInitWithSourceView(portalView, cmd, sourceView);
    if (res && sourceView &&
        atomic_load_explicit(&NGWatchedCountAtomic, memory_order_relaxed) > 0 &&
        pthread_main_np() && !NGSystemTabIsCapturing()) {
        BOOL exact = NO;
        UITabBar *bar = NGFindWatchedBarForView(sourceView, &exact);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            CALayer *layer = res.layer;
            if (NGOrigPortalSetSourceLayer && NGPortalLayerClass && [layer isKindOfClass:NGPortalLayerClass]) {
                NGOrigPortalSetSourceLayer(layer, @selector(setSourceLayer:), nil);
            }
            if (exact) NGApplyPortalOverlay(layer, bar);
            else NGClearPortalOverlay(layer);
            NGSystemTabNote(@"portal-view-intercepted", bar);
        }
    }
    return res;
}

static UIView *NGSnapshotView(UITabBar *bar, SEL cmd, BOOL afterUpdates) {
    if (!NGInOverlaySnapshot && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = NGMakeOverlaySnapshotView(bar, bar.bounds, afterUpdates);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, BOOL) =
        (UIView *(*)(UITabBar *, SEL, BOOL))NGFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)NGOrigSnapshotView);
    BOOL prev = NGInSnapshotFallback;
    NGInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, afterUpdates);
    NGInSnapshotFallback = prev;
    return res;
}

static UIView *NGSnapshotViewZeroArg(UITabBar *bar, SEL cmd) {
    if (!NGInOverlaySnapshot && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = NGMakeOverlaySnapshotView(bar, bar.bounds, NO);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL) =
        (UIView *(*)(UITabBar *, SEL))NGFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)NGOrigSnapshotViewZeroArg);
    BOOL prev = NGInSnapshotFallback;
    NGInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd);
    NGInSnapshotFallback = prev;
    return res;
}

static UIView *NGPrivateSnapshotView(UITabBar *bar, SEL cmd, BOOL afterUpdates) {
    if (!NGInOverlaySnapshot && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = NGMakeOverlaySnapshotView(bar, bar.bounds, afterUpdates);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, BOOL) =
        (UIView *(*)(UITabBar *, SEL, BOOL))NGFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)NGOrigPrivateSnapshotView);
    BOOL prev = NGInSnapshotFallback;
    NGInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, afterUpdates);
    NGInSnapshotFallback = prev;
    return res;
}

static UIView *NGResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets) {
    if (!NGInOverlaySnapshot && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = NGMakeOverlaySnapshotView(bar, rect, afterUpdates);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets) =
        (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))NGFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)NGOrigResizableSnapshotView);
    BOOL prev = NGInSnapshotFallback;
    NGInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, rect, afterUpdates, capInsets);
    NGInSnapshotFallback = prev;
    return res;
}

static UIView *NGPrivateResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets) {
    if (!NGInOverlaySnapshot && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = NGMakeOverlaySnapshotView(bar, rect, afterUpdates);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets) =
        (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))NGFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)NGOrigPrivateResizableSnapshotView);
    BOOL prev = NGInSnapshotFallback;
    NGInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, rect, afterUpdates, capInsets);
    NGInSnapshotFallback = prev;
    return res;
}

static UIView *NGLegacyResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, UIEdgeInsets capInsets) {
    if (!NGInOverlaySnapshot && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = NGMakeOverlaySnapshotView(bar, rect, NO);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, CGRect, UIEdgeInsets) =
        (UIView *(*)(UITabBar *, SEL, CGRect, UIEdgeInsets))NGFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)NGOrigLegacyResizableSnapshotView);
    BOOL prev = NGInSnapshotFallback;
    NGInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, rect, capInsets);
    NGInSnapshotFallback = prev;
    return res;
}

static BOOL NGDrawHierarchy(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates) {
    if (!NGInOverlaySnapshot && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *overlay = [NGSystemTabsBridge overlayViewForBar:bar];
        CGRect frameInBar = [NGSystemTabsBridge overlayFrameInBar:bar];
        CGRect bounds = bar.bounds;
        if (overlay && !CGRectIsEmpty(frameInBar) && !CGRectIsEmpty(bounds) &&
            bounds.size.width > 0 && bounds.size.height > 0) {
            NGInOverlaySnapshot = YES;
            CGFloat sx = rect.size.width / bounds.size.width;
            CGFloat sy = rect.size.height / bounds.size.height;
            CGRect mapped = CGRectMake(rect.origin.x + frameInBar.origin.x * sx,
                                       rect.origin.y + frameInBar.origin.y * sy,
                                       frameInBar.size.width * sx,
                                       frameInBar.size.height * sy);
            BOOL ok = NO;
            if (afterUpdates && !overlay.hidden && overlay.window != nil && overlay.alpha > 0.01 && !CGRectIsEmpty(overlay.bounds)) {
                ok = [overlay drawViewHierarchyInRect:mapped afterScreenUpdates:YES];
            } else {
                CGContextRef ctx = UIGraphicsGetCurrentContext();
                if (ctx) {
                    NGRenderOverlayInContext(overlay, mapped, ctx);
                    ok = YES;
                }
            }
            NGInOverlaySnapshot = NO;
            if (ok) {
                NGSystemTabNote(@"snapshot-bar-intercepted", bar);
                return YES;
            }
        }
    }
    BOOL (*orig)(UITabBar *, SEL, CGRect, BOOL) =
        (BOOL (*)(UITabBar *, SEL, CGRect, BOOL))NGFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)NGOrigDrawHierarchy);
    BOOL prev = NGInSnapshotFallback;
    NGInSnapshotFallback = YES;
    BOOL res = orig(bar, cmd, rect, afterUpdates);
    NGInSnapshotFallback = prev;
    return res;
}

static void NGSetMask(CALayer *layer, SEL cmd, CALayer *mask) {
    // Ultra-fast lock-free pointer filter: 99.999% of CALayer -setMask: calls
    // (e.g. cell/avatar corner tweaks like XHWYCellCorner / WCRefine) exit in
    // ~1ns with zero ObjC messaging and zero runtime locks.
    if (__builtin_expect(!NGIsWatchedLayerPtrFast((__bridge void *)layer), 1)) {
        NGOrigSetMask(layer, cmd, mask);
        return;
    }
    if (pthread_main_np()) {
        if (atomic_load_explicit(&NGQQSkinLayerPtrAtomic, memory_order_relaxed) == (__bridge void *)layer) {
            CALayer *watched = NGQQSkinWatchedLayer;
            CALayer *expected = NGQQSkinMaskLayer;
            if (!watched || !expected || watched != layer) {
                NGQQSkinWatchedLayer = nil;
                atomic_store_explicit(&NGQQSkinLayerPtrAtomic, NULL, memory_order_release);
            } else if (mask != expected) {
                NGOrigSetMask(layer, cmd, expected);
                return;
            }
        }
        NSInteger idx = NGFindWatchedLayerIndex(layer);
        if (idx >= 0) {
            UITabBar *bar = NGWatchedBars[idx];
            CALayer *expected = NGWatchedMasks[idx];
            if (!bar || !expected || bar.layer != layer) {
                NGRemoveWatchedSlot((NSUInteger)idx);
            } else if (mask != expected) {
                NGOrigSetMask(layer, cmd, expected);
                NGSystemTabNote(@"mask-reset-blocked", bar);
                return;
            }
        }
    }
    NGOrigSetMask(layer, cmd, mask);
}

static void NGRenderInContext(CALayer *layer, SEL cmd, CGContextRef ctx) {
    if (__builtin_expect(atomic_load_explicit(&NGWatchedCountAtomic, memory_order_relaxed) == 0 ||
                         NGInOverlayRender || NGSystemTabIsCapturing() ||
                         !pthread_main_np(), 1)) {
        NGOrigRenderInContext(layer, cmd, ctx);
        return;
    }
    {
        BOOL exact = NO;
        UITabBar *directBar = NGFindWatchedBarForLayer(layer, &exact);
        if (directBar && [NGSystemTabsBridge hasPresentedOverlay:directBar]) {
            if (!exact) return;
            UIView *overlay = [NGSystemTabsBridge overlayViewForBar:directBar];
            CGRect frameInBar = [NGSystemTabsBridge overlayFrameInBar:directBar];
            if (overlay && !CGRectIsEmpty(frameInBar)) {
                NGRenderOverlayInContext(overlay, frameInBar, ctx);
                NGSystemTabNote(@"render-bar-intercepted", directBar);
                return;
            }
        }

        UITabBar *matchedBars[NG_MAX_WATCHED_BARS];
        UIView *matchedOverlays[NG_MAX_WATCHED_BARS];
        BOOL savedBarHidden[NG_MAX_WATCHED_BARS];
        BOOL savedOverlayHidden[NG_MAX_WATCHED_BARS];
        NSUInteger matchCount = 0;

        for (NSUInteger i = 0; i < NGWatchedCount; ) {
            UITabBar *bar = NGWatchedBars[i];
            CALayer *expected = NGWatchedMasks[i];
            if (!bar || !expected || (__bridge void *)bar.layer != NGWatchedLayerPtrs[i]) {
                NGRemoveWatchedSlot(i);
                continue;
            }
            // Check pointer ancestry FIRST before bridging into Swift
            // hasPresentedOverlay:, avoiding unnecessary Swift calls on
            // non-ancestor snapshots (cells, avatars, bubbles).
            CALayer *ancestor = bar.layer.superlayer;
            BOOL isAncestor = NO;
            for (int hop = 0; ancestor && hop < 10; ++hop) {
                if (ancestor == layer) {
                    isAncestor = YES;
                    break;
                }
                ancestor = ancestor.superlayer;
            }
            if (isAncestor && matchCount < NG_MAX_WATCHED_BARS &&
                [NGSystemTabsBridge hasPresentedOverlay:bar]) {
                matchedBars[matchCount] = bar;
                matchedOverlays[matchCount] = [NGSystemTabsBridge overlayViewForBar:bar];
                savedBarHidden[matchCount] = bar.layer.hidden;
                savedOverlayHidden[matchCount] = matchedOverlays[matchCount] ? matchedOverlays[matchCount].layer.hidden : YES;
                matchCount++;
            }
            ++i;
        }

        if (matchCount > 0) {
            NGInOverlayRender = YES;
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            for (NSUInteger k = 0; k < matchCount; ++k) {
                matchedBars[k].layer.hidden = YES;
                if (matchedOverlays[k]) matchedOverlays[k].layer.hidden = YES;
            }
            [CATransaction commit];

            NGOrigRenderInContext(layer, cmd, ctx);

            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            for (NSUInteger k = 0; k < matchCount; ++k) {
                matchedBars[k].layer.hidden = savedBarHidden[k];
                if (matchedOverlays[k]) matchedOverlays[k].layer.hidden = savedOverlayHidden[k];
            }
            [CATransaction commit];

            for (NSUInteger k = 0; k < matchCount; ++k) {
                UITabBar *bar = matchedBars[k];
                UIView *overlay = matchedOverlays[k];
                if (!overlay || savedBarHidden[k] || bar.alpha <= 0.01) continue;
                CGRect frameInBar = [NGSystemTabsBridge overlayFrameInBar:bar];
                if (CGRectIsEmpty(frameInBar)) continue;
                CGRect rectInLayer = [layer convertRect:frameInBar fromLayer:bar.layer];
                if (!CGRectIsEmpty(rectInLayer)) {
                    NGRenderOverlayInContextUnlocked(overlay, rectInLayer, ctx);
                    NGSystemTabNote(@"render-ancestor-intercepted", bar);
                }
            }
            NGInOverlayRender = NO;
            return;
        }
    }
    NGOrigRenderInContext(layer, cmd, ctx);
}

static void NGEnsureSubclassSnapshotHooks(Class cls) {
    if (!cls || cls == UITabBar.class) return;
    for (NSUInteger i = 0; i < NGCheckedSubclassCount; ++i) {
        if (NGCheckedSubclasses[i] == cls) return;
    }
    if (NGCheckedSubclassCount < 8) {
        NGCheckedSubclasses[NGCheckedSubclassCount++] = cls;
    }
    struct {
        SEL sel;
        IMP repl;
        IMP baseOrig;
    } specs[] = {
        { @selector(snapshotViewAfterScreenUpdates:), (IMP)NGSnapshotView, (IMP)NGOrigSnapshotView },
        { NSSelectorFromString(@"snapshotView"), (IMP)NGSnapshotViewZeroArg, (IMP)NGOrigSnapshotViewZeroArg },
        { NSSelectorFromString(@"_snapshotViewAfterScreenUpdates:"), (IMP)NGPrivateSnapshotView, (IMP)NGOrigPrivateSnapshotView },
        { @selector(resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:), (IMP)NGResizableSnapshotView, (IMP)NGOrigResizableSnapshotView },
        { NSSelectorFromString(@"_resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:"), (IMP)NGPrivateResizableSnapshotView, (IMP)NGOrigPrivateResizableSnapshotView },
        { NSSelectorFromString(@"resizableSnapshotFromRect:withCapInsets:"), (IMP)NGLegacyResizableSnapshotView, (IMP)NGOrigLegacyResizableSnapshotView },
        { @selector(drawViewHierarchyInRect:afterScreenUpdates:), (IMP)NGDrawHierarchy, (IMP)NGOrigDrawHierarchy },
    };
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    if (!methods) return;
    for (unsigned int mIdx = 0; mIdx < count; ++mIdx) {
        SEL mSel = method_getName(methods[mIdx]);
        for (size_t sIdx = 0; sIdx < sizeof(specs) / sizeof(specs[0]); ++sIdx) {
            if (specs[sIdx].sel && specs[sIdx].baseOrig && mSel == specs[sIdx].sel) {
                IMP cur = method_getImplementation(methods[mIdx]);
                if (cur && cur != specs[sIdx].repl && NGSubclassSnapHookCount < NG_MAX_SUBCLASS_SNAP_HOOKS) {
                    NGSubclassSnapHooks[NGSubclassSnapHookCount].cls = cls;
                    NGSubclassSnapHooks[NGSubclassSnapHookCount].sel = mSel;
                    NGSubclassSnapHooks[NGSubclassSnapHookCount].orig = method_setImplementation(methods[mIdx], specs[sIdx].repl);
                    NGSubclassSnapHookCount++;
                }
            }
        }
    }
    free(methods);
}

static void (*NGOrigLayout)(UITabBar *, SEL);
static void (*NGOrigWindow)(UITabBar *, SEL);
static void (*NGOrigSelected)(UITabBar *, SEL, UITabBarItem *);
static void (*NGOrigSuperview)(UITabBar *, SEL);
static void (*NGOrigFrame)(UITabBar *, SEL, CGRect);
static void (*NGOrigCenter)(UITabBar *, SEL, CGPoint);
static void (*NGOrigBounds)(UITabBar *, SEL, CGRect);
static void (*NGOrigHidden)(UITabBar *, SEL, BOOL);
static void (*NGOrigAlpha)(UITabBar *, SEL, CGFloat);
static void (*NGOrigTransform)(UITabBar *, SEL, CGAffineTransform);
static void (*NGOrigUserInteraction)(UITabBar *, SEL, BOOL);

static BOOL NGInLayout;

static void NGLayout(UITabBar *bar, SEL cmd) {
    NGOrigLayout(bar, cmd);
    if (NGInLayout) return;
    if (NGIsBaseBar(bar) && !NGSystemTabIsCapturing()) {
        NGInLayout = YES;
        NGSystemTabNote(@"layout", bar);
        [NGSystemTabsBridge update:bar];
        NGInLayout = NO;
    }
}

static void NGWakeBarForHost(UITabBar *bar, double qqDuration) {
    if (NGSystemTabIsQQHost()) [NGSystemTabsBridge wakeTransition:bar duration:qqDuration];
    else [NGSystemTabsBridge wakePresentation:bar];
}

static void NGWindow(UITabBar *bar, SEL cmd) {
    NGOrigWindow(bar, cmd);
    if (NGIsBaseBar(bar)) {
        if (!bar.window) [NGSystemTabsBridge suspend:bar];
        else {
            [NGSystemTabsBridge update:bar];
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) NGWakeBarForHost(bar, 0.65);
        }
    }
}

static void NGSelected(UITabBar *bar, SEL cmd, UITabBarItem *item) {
    NGOrigSelected(bar, cmd, item);
    if (NGIsBaseBar(bar) && bar.window) [bar setNeedsLayout];
}

static void NGSuperview(UITabBar *bar, SEL cmd) {
    NGOrigSuperview(bar, cmd);
    if (!NGIsBaseBar(bar)) return;
    if (!bar.superview || !bar.window) [NGSystemTabsBridge suspend:bar];
    else {
        [NGSystemTabsBridge update:bar];
        if ([NGSystemTabsBridge hasPresentedOverlay:bar]) NGWakeBarForHost(bar, 0.65);
    }
}

static void NGFrame(UITabBar *bar, SEL cmd, CGRect frame) {
    BOOL changed = !CGRectEqualToRect(bar.frame, frame);
    NGOrigFrame(bar, cmd, frame);
    if ((changed || bar.layer.animationKeys.count > 0) && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar])
        NGWakeBarForHost(bar, 0.65);
}

static void NGCenter(UITabBar *bar, SEL cmd, CGPoint center) {
    BOOL changed = !CGPointEqualToPoint(bar.center, center);
    NGOrigCenter(bar, cmd, center);
    if ((changed || bar.layer.animationKeys.count > 0) && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar])
        NGWakeBarForHost(bar, 0.65);
}

static void NGBounds(UITabBar *bar, SEL cmd, CGRect bounds) {
    BOOL changed = !CGRectEqualToRect(bar.bounds, bounds);
    NGOrigBounds(bar, cmd, bounds);
    if ((changed || bar.layer.animationKeys.count > 0) && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar])
        NGWakeBarForHost(bar, 0.65);
}

static void NGHidden(UITabBar *bar, SEL cmd, BOOL hidden) {
    BOOL changed = bar.hidden != hidden;
    NGOrigHidden(bar, cmd, hidden);
    if ((changed || bar.layer.animationKeys.count > 0) && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar])
        NGWakeBarForHost(bar, 0.65);
}

static void NGAlpha(UITabBar *bar, SEL cmd, CGFloat alpha) {
    BOOL changed = fabs(bar.alpha - alpha) > 0.001;
    NGOrigAlpha(bar, cmd, alpha);
    if ((changed || bar.layer.animationKeys.count > 0) && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar])
        NGWakeBarForHost(bar, 0.65);
}

static void NGTransform(UITabBar *bar, SEL cmd, CGAffineTransform transform) {
    BOOL changed = !CGAffineTransformEqualToTransform(bar.transform, transform);
    NGOrigTransform(bar, cmd, transform);
    if ((changed || bar.layer.animationKeys.count > 0) && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar])
        NGWakeBarForHost(bar, 0.65);
}

static void NGUserInteraction(UITabBar *bar, SEL cmd, BOOL enabled) {
    BOOL changed = bar.userInteractionEnabled != enabled;
    NGOrigUserInteraction(bar, cmd, enabled);
    if (changed && NGIsBaseBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar])
        [NGSystemTabsBridge wakePresentation:bar];
}

static void NGInstall(Class cls, SEL sel, IMP replacement, IMP *original, unsigned nargs) {
    Method method = class_getInstanceMethod(cls, sel);
    if (*original || !method || method_getNumberOfArguments(method) != nargs) return;
    char ret[8] = {0};
    method_getReturnType(method, ret, sizeof(ret));
    if (ret[0] != 'v') return;
    if (nargs == 3) {
        char arg[16] = {0};
        method_getArgumentType(method, 2, arg, sizeof(arg));
        if (arg[0] != '@') return;
    }
    IMP impl = method_getImplementation(method);
    if (!impl || impl == replacement) return;
    *original = impl;
    // Do not alter an inherited implementation on UIView.
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) {
        *original = method_setImplementation(method, replacement);
    }
}

static void NGInstallArg(Class cls, SEL sel, IMP replacement, IMP *original, const char *argEncoding) {
    Method method = class_getInstanceMethod(cls, sel);
    if (*original || !method || method_getNumberOfArguments(method) != 3) return;
    char ret[8] = {0}, arg[64] = {0};
    method_getReturnType(method, ret, sizeof(ret));
    method_getArgumentType(method, 2, arg, sizeof(arg));
    if (ret[0] != 'v' || strcmp(arg, argEncoding) != 0) return;
    IMP impl = method_getImplementation(method);
    if (!impl || impl == replacement) return;
    *original = impl;
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) {
        *original = method_setImplementation(method, replacement);
    }
}

static void NGInstallSnapshotHooks(Class cls) {
    if (!NGOrigSnapshotView) {
        SEL sel = @selector(snapshotViewAfterScreenUpdates:);
        Method m = class_getInstanceMethod(cls, sel);
        if (m && method_getNumberOfArguments(m) == 3) {
            char ret[8] = {0}, arg[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, arg, sizeof(arg));
            if (ret[0] == '@' && strcmp(arg, @encode(BOOL)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)NGSnapshotView) {
                    NGOrigSnapshotView = (UIView *(*)(UITabBar *, SEL, BOOL))orig;
                    if (!class_addMethod(cls, sel, (IMP)NGSnapshotView, method_getTypeEncoding(m))) {
                        NGOrigSnapshotView = (UIView *(*)(UITabBar *, SEL, BOOL))method_setImplementation(m, (IMP)NGSnapshotView);
                    }
                }
            }
        }
    }
    if (!NGOrigResizableSnapshotView) {
        SEL sel = @selector(resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:);
        Method m = class_getInstanceMethod(cls, sel);
        if (m && method_getNumberOfArguments(m) == 5) {
            char ret[8] = {0}, a0[64] = {0}, a1[16] = {0}, a2[64] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, a0, sizeof(a0));
            method_getArgumentType(m, 3, a1, sizeof(a1));
            method_getArgumentType(m, 4, a2, sizeof(a2));
            if (ret[0] == '@' && strcmp(a0, @encode(CGRect)) == 0 &&
                strcmp(a1, @encode(BOOL)) == 0 && strcmp(a2, @encode(UIEdgeInsets)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)NGResizableSnapshotView) {
                    NGOrigResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))orig;
                    if (!class_addMethod(cls, sel, (IMP)NGResizableSnapshotView, method_getTypeEncoding(m))) {
                        NGOrigResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))method_setImplementation(m, (IMP)NGResizableSnapshotView);
                    }
                }
            }
        }
    }
    if (!NGOrigSnapshotViewZeroArg) {
        SEL sel = NSSelectorFromString(@"snapshotView");
        Method m = sel ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 2) {
            char ret[8] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] == '@') {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)NGSnapshotViewZeroArg) {
                    NGOrigSnapshotViewZeroArg = (UIView *(*)(UITabBar *, SEL))orig;
                    if (!class_addMethod(cls, sel, (IMP)NGSnapshotViewZeroArg, method_getTypeEncoding(m))) {
                        NGOrigSnapshotViewZeroArg = (UIView *(*)(UITabBar *, SEL))method_setImplementation(m, (IMP)NGSnapshotViewZeroArg);
                    }
                }
            }
        }
    }
    if (!NGOrigPrivateSnapshotView) {
        SEL sel = NSSelectorFromString(@"_snapshotViewAfterScreenUpdates:");
        Method m = sel ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 3) {
            char ret[8] = {0}, arg[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, arg, sizeof(arg));
            if (ret[0] == '@' && strcmp(arg, @encode(BOOL)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)NGPrivateSnapshotView) {
                    NGOrigPrivateSnapshotView = (UIView *(*)(UITabBar *, SEL, BOOL))orig;
                    if (!class_addMethod(cls, sel, (IMP)NGPrivateSnapshotView, method_getTypeEncoding(m))) {
                        NGOrigPrivateSnapshotView = (UIView *(*)(UITabBar *, SEL, BOOL))method_setImplementation(m, (IMP)NGPrivateSnapshotView);
                    }
                }
            }
        }
    }
    if (!NGOrigPrivateResizableSnapshotView) {
        SEL sel = NSSelectorFromString(@"_resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:");
        Method m = sel ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 5) {
            char ret[8] = {0}, a0[64] = {0}, a1[16] = {0}, a2[64] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, a0, sizeof(a0));
            method_getArgumentType(m, 3, a1, sizeof(a1));
            method_getArgumentType(m, 4, a2, sizeof(a2));
            if (ret[0] == '@' && strcmp(a0, @encode(CGRect)) == 0 &&
                strcmp(a1, @encode(BOOL)) == 0 && strcmp(a2, @encode(UIEdgeInsets)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)NGPrivateResizableSnapshotView) {
                    NGOrigPrivateResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))orig;
                    if (!class_addMethod(cls, sel, (IMP)NGPrivateResizableSnapshotView, method_getTypeEncoding(m))) {
                        NGOrigPrivateResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))method_setImplementation(m, (IMP)NGPrivateResizableSnapshotView);
                    }
                }
            }
        }
    }
    if (!NGOrigLegacyResizableSnapshotView) {
        SEL sel = NSSelectorFromString(@"resizableSnapshotFromRect:withCapInsets:");
        Method m = sel ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 4) {
            char ret[8] = {0}, a0[64] = {0}, a1[64] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, a0, sizeof(a0));
            method_getArgumentType(m, 3, a1, sizeof(a1));
            if (ret[0] == '@' && strcmp(a0, @encode(CGRect)) == 0 && strcmp(a1, @encode(UIEdgeInsets)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)NGLegacyResizableSnapshotView) {
                    NGOrigLegacyResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, UIEdgeInsets))orig;
                    if (!class_addMethod(cls, sel, (IMP)NGLegacyResizableSnapshotView, method_getTypeEncoding(m))) {
                        NGOrigLegacyResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, UIEdgeInsets))method_setImplementation(m, (IMP)NGLegacyResizableSnapshotView);
                    }
                }
            }
        }
    }
    if (!NGOrigDrawHierarchy) {
        SEL sel = @selector(drawViewHierarchyInRect:afterScreenUpdates:);
        Method m = class_getInstanceMethod(cls, sel);
        if (m && method_getNumberOfArguments(m) == 4) {
            char ret[16] = {0}, a0[64] = {0}, a1[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, a0, sizeof(a0));
            method_getArgumentType(m, 3, a1, sizeof(a1));
            if (strcmp(ret, @encode(BOOL)) == 0 && strcmp(a0, @encode(CGRect)) == 0 &&
                strcmp(a1, @encode(BOOL)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)NGDrawHierarchy) {
                    NGOrigDrawHierarchy = (BOOL (*)(UITabBar *, SEL, CGRect, BOOL))orig;
                    if (!class_addMethod(cls, sel, (IMP)NGDrawHierarchy, method_getTypeEncoding(m))) {
                        NGOrigDrawHierarchy = (BOOL (*)(UITabBar *, SEL, CGRect, BOOL))method_setImplementation(m, (IMP)NGDrawHierarchy);
                    }
                }
            }
        }
    }
}

static void NGInstallLayerHooks(void) {
    Class layerCls = CALayer.class;
    NGInstall(layerCls, @selector(setMask:), (IMP)NGSetMask, (IMP *)&NGOrigSetMask, 3);
    if (!NGOrigRenderInContext) {
        SEL sel = @selector(renderInContext:);
        Method m = class_getInstanceMethod(layerCls, sel);
        if (m && method_getNumberOfArguments(m) == 3) {
            char ret[8] = {0}, arg[64] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, arg, sizeof(arg));
            if (ret[0] == 'v' && arg[0] == '^') {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)NGRenderInContext) {
                    NGOrigRenderInContext = (void (*)(CALayer *, SEL, CGContextRef))orig;
                    if (!class_addMethod(layerCls, sel, (IMP)NGRenderInContext, method_getTypeEncoding(m))) {
                        NGOrigRenderInContext = (void (*)(CALayer *, SEL, CGContextRef))method_setImplementation(m, (IMP)NGRenderInContext);
                    }
                }
            }
        }
    }
}

static void NGInstallPortalHooks(void) {
    Class portalLayerCls = NSClassFromString(@"CAPortalLayer");
    if (portalLayerCls) {
        NGPortalLayerClass = portalLayerCls;
        SEL sel = NSSelectorFromString(@"setSourceLayer:");
        if (sel) {
            NGInstall(portalLayerCls, sel, (IMP)NGPortalSetSourceLayer, (IMP *)&NGOrigPortalSetSourceLayer, 3);
        }
    }
    Class portalViewCls = NSClassFromString(@"_UIPortalView");
    if (portalViewCls) {
        SEL setSel = NSSelectorFromString(@"setSourceView:");
        if (setSel) {
            NGInstall(portalViewCls, setSel, (IMP)NGPortalViewSetSourceView, (IMP *)&NGOrigPortalViewSetSourceView, 3);
        }
        if (!NGOrigPortalViewInitWithSourceView) {
            SEL initSel = NSSelectorFromString(@"initWithSourceView:");
            Method m = initSel ? class_getInstanceMethod(portalViewCls, initSel) : NULL;
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, arg[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, arg, sizeof(arg));
                if (ret[0] == '@' && arg[0] == '@') {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGPortalViewInitWithSourceView) {
                        NGOrigPortalViewInitWithSourceView = (id (*)(UIView *, SEL, UIView *))orig;
                        if (!class_addMethod(portalViewCls, initSel, (IMP)NGPortalViewInitWithSourceView, method_getTypeEncoding(m))) {
                            NGOrigPortalViewInitWithSourceView = (id (*)(UIView *, SEL, UIView *))method_setImplementation(m, (IMP)NGPortalViewInitWithSourceView);
                        }
                    }
                }
            }
        }
    }
}

static UIView *(*NGOrigQQSkinHit)(UIView *, SEL, CGPoint, UIEvent *);
static void (*NGOrigQQSkinLayout)(UIView *, SEL);
static void (*NGOrigQQSkinSetHidden)(UIView *, SEL, BOOL);
static void (*NGOrigQQSkinSetAlpha)(UIView *, SEL, CGFloat);
static void (*NGOrigQQSkinRefreshIcon)(UIView *, SEL, BOOL, BOOL);
static void (*NGOrigQQSkinChangeStyle)(UIView *, SEL, BOOL, id);
static void (*NGOrigQQSkinNotifyRefresh)(UIView *, SEL);
static void (*NGOrigQQSkinNotifyTheme)(UIView *, SEL);
static void (*NGOrigQQSkinNotifyHidden)(UIView *, SEL, id);
static void (*NGOrigQQSkinNotifyHiddenPrivate)(UIView *, SEL, id);
static void (*NGOrigQQSkinSetFrame)(UIView *, SEL, CGRect);
static void (*NGOrigQQSkinSetCenter)(UIView *, SEL, CGPoint);
static void (*NGOrigQQSkinSetTransform)(UIView *, SEL, CGAffineTransform);
static void (*NGOrigQQSkinSuperview)(UIView *, SEL);
static UIView *(*NGOrigQQSkinSnapshotView)(UIView *, SEL, BOOL);
static UIView *(*NGOrigQQSkinResizableSnapshotView)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets);
static BOOL (*NGOrigQQSkinDrawHierarchy)(UIView *, SEL, CGRect, BOOL);
static void (*NGOrigQQRootDisplayUnread)(UIView *, SEL, NSUInteger);
static void (*NGOrigQQRootDisplayUnreadTrace)(UIView *, SEL, NSUInteger, id);
static void (*NGOrigQQRootRefreshUnread)(UIView *, SEL);
static void (*NGOrigQQRootClearUnread)(UIView *, SEL);
static void (*NGOrigQQRootDisplayNormalTag)(UIView *, SEL);
static void (*NGOrigQQTBCChangeTabs)(UIViewController *, SEL, id);
static void (*NGOrigQQTBCSetToolBarHidden)(UIViewController *, SEL, BOOL);
static void (*NGOrigQQTBCSetHiddenIOS18)(UIViewController *, SEL, BOOL, double);
static void (*NGOrigQQTBCSetSelectedIndex)(UITabBarController *, SEL, NSUInteger);
static void (*NGOrigQQTBCSetSelectedVC)(UITabBarController *, SEL, UIViewController *);
static void (*NGOrigQQTBCSetTabBarIndex)(UITabBarController *, SEL, NSUInteger);
static void (*NGOrigQQNavWillShow)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL);
static void (*NGOrigQQNavDidShow)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL);
static void (*NGOrigQQNavWillPop)(UINavigationController *, SEL, id);
static void (*NGOrigQQNavWillPopToRoot)(UINavigationController *, SEL, id);
static void (*NGOrigQQNavDidPop)(UINavigationController *, SEL);
static void (*NGOrigQQNavBeginInteractive)(UINavigationController *, SEL);
static void (*NGOrigQQNavDismissDidEnd)(UINavigationController *, SEL, BOOL, BOOL);

static BOOL NGQQUpdateQueued;

static void NGQQScheduleBarUpdate(UITabBar *bar, BOOL wake) {
    if (!bar || NGSystemTabIsCapturing()) return;
    if (wake && pthread_main_np() && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakeTransition:bar duration:0.65];
    }
    if (NGQQUpdateQueued) return;
    NGQQUpdateQueued = YES;
    __weak UITabBar *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        NGQQUpdateQueued = NO;
        UITabBar *strongBar = weakBar;
        if (!strongBar || NGSystemTabIsCapturing()) return;
        [NGSystemTabsBridge update:strongBar];
        if ([NGSystemTabsBridge hasPresentedOverlay:strongBar]) {
            [NGSystemTabsBridge wakeTransition:strongBar duration:wake ? 0.45 : 0.15];
        }
    });
}

static UIView *NGQQSkinHit(UIView *skin, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge usesOverlay:bar]) {
            if (!bar.hidden && !skin.hidden && skin.alpha > 0.01 && bar.alpha > 0.01 &&
                bar.userInteractionEnabled &&
                CGRectContainsPoint(CGRectInset(skin.bounds, -4.0, -16.0), pt)) {
                UIView *overlay = [NGSystemTabsBridge overlayForHitTest:bar];
                if (overlay && overlay.window == skin.window) {
                    CGPoint mapped = [skin convertPoint:pt toView:overlay];
                    if ([overlay pointInside:mapped withEvent:event]) {
                        UIView *hit = [overlay hitTest:mapped withEvent:event];
                        if (hit) return hit;
                    }
                }
            }
            return nil;
        }
    }
    return NGOrigQQSkinHit(skin, cmd, pt, event);
}

static void NGQQSkinLayout(UIView *skin, SEL cmd) {
    NGOrigQQSkinLayout(skin, cmd);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) NGQQScheduleBarUpdate(bar, NO);
    }
}

static void NGQQSkinSetFrame(UIView *skin, SEL cmd, CGRect frame) {
    BOOL changed = !CGRectEqualToRect(skin.frame, frame);
    NGOrigQQSkinSetFrame(skin, cmd, frame);
    if ((changed || skin.layer.animationKeys.count > 0) && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            [NGSystemTabsBridge wakeTransition:bar duration:0.65];
        }
    }
}

static void NGQQSkinSetCenter(UIView *skin, SEL cmd, CGPoint center) {
    BOOL changed = !CGPointEqualToPoint(skin.center, center);
    NGOrigQQSkinSetCenter(skin, cmd, center);
    if ((changed || skin.layer.animationKeys.count > 0) && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            [NGSystemTabsBridge wakeTransition:bar duration:0.65];
        }
    }
}

static void NGQQSkinSetTransform(UIView *skin, SEL cmd, CGAffineTransform transform) {
    BOOL changed = !CGAffineTransformEqualToTransform(skin.transform, transform);
    NGOrigQQSkinSetTransform(skin, cmd, transform);
    if ((changed || skin.layer.animationKeys.count > 0) && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            [NGSystemTabsBridge wakeTransition:bar duration:0.65];
        }
    }
}

static void NGQQSkinSuperview(UIView *skin, SEL cmd) {
    NGOrigQQSkinSuperview(skin, cmd);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) NGQQScheduleBarUpdate(bar, YES);
    }
}

static UIView *NGQQSkinSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates) {
    if (!NGInOverlaySnapshot && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:skin.bounds toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = NGMakeOverlaySnapshotView(bar, rectInBar, afterUpdates);
            if (wrap) return wrap;
        }
    }
    return NGOrigQQSkinSnapshotView(skin, cmd, afterUpdates);
}

static UIView *NGQQSkinResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets) {
    if (!NGInOverlaySnapshot && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:rect toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = NGMakeOverlaySnapshotView(bar, rectInBar, afterUpdates);
            if (wrap) return wrap;
        }
    }
    return NGOrigQQSkinResizableSnapshotView(skin, cmd, rect, afterUpdates, capInsets);
}

static BOOL NGQQSkinDrawHierarchy(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates) {
    if (!NGInOverlaySnapshot && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            return NGDrawHierarchy(bar, cmd, rect, afterUpdates);
        }
    }
    return NGOrigQQSkinDrawHierarchy(skin, cmd, rect, afterUpdates);
}

static void NGQQSkinSetHidden(UIView *skin, SEL cmd, BOOL hidden) {
    BOOL changed = skin.hidden != hidden;
    NGOrigQQSkinSetHidden(skin, cmd, hidden);
    if (changed && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) NGQQScheduleBarUpdate(bar, YES);
    }
}

static void NGQQSkinSetAlpha(UIView *skin, SEL cmd, CGFloat alpha) {
    BOOL changed = fabs(skin.alpha - alpha) > 0.001;
    NGOrigQQSkinSetAlpha(skin, cmd, alpha);
    if (changed && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) NGQQScheduleBarUpdate(bar, YES);
    }
}

static void NGQQSkinRefreshIcon(UIView *skin, SEL cmd, BOOL flag, BOOL fontChange) {
    NGOrigQQSkinRefreshIcon(skin, cmd, flag, fontChange);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) NGQQScheduleBarUpdate(bar, NO);
    }
}

static void NGQQSkinChangeStyle(UIView *skin, SEL cmd, BOOL isDark, id item) {
    NGOrigQQSkinChangeStyle(skin, cmd, isDark, item);
    if (pthread_main_np()) {
        objc_setAssociatedObject(skin, &NGQQSkinDarkStyleAssocKey, @(isDark), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!NGSystemTabIsCapturing()) {
            UITabBar *bar = NGFindQQBarForSkin(skin);
            if (bar) NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQSkinNotifyRefresh(UIView *skin, SEL cmd) {
    if (cmd == NSSelectorFromString(@"handleThemeChangeNotification")) {
        if (NGOrigQQSkinNotifyTheme) NGOrigQQSkinNotifyTheme(skin, cmd);
    } else if (NGOrigQQSkinNotifyRefresh) {
        NGOrigQQSkinNotifyRefresh(skin, cmd);
    }
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) NGQQScheduleBarUpdate(bar, NO);
    }
}

static void NGQQSkinNotifyHidden(UIView *skin, SEL cmd, id note) {
    if (cmd == NSSelectorFromString(@"p_handleQQTabBarControllerHidden:")) {
        if (NGOrigQQSkinNotifyHiddenPrivate) NGOrigQQSkinNotifyHiddenPrivate(skin, cmd, note);
    } else if (NGOrigQQSkinNotifyHidden) {
        NGOrigQQSkinNotifyHidden(skin, cmd, note);
    }
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) NGQQScheduleBarUpdate(bar, YES);
    }
}

static void NGQQRootDisplayUnread(UIView *root, SEL cmd, NSUInteger count) {
    NGOrigQQRootDisplayUnread(root, cmd, count);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForView(root);
        if (bar) NGQQScheduleBarUpdate(bar, NO);
    }
}

static void NGQQRootDisplayUnreadTrace(UIView *root, SEL cmd, NSUInteger count, id trace) {
    NGOrigQQRootDisplayUnreadTrace(root, cmd, count, trace);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForView(root);
        if (bar) NGQQScheduleBarUpdate(bar, NO);
    }
}

static void NGQQRootRefreshUnread(UIView *root, SEL cmd) {
    NGOrigQQRootRefreshUnread(root, cmd);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForView(root);
        if (bar) NGQQScheduleBarUpdate(bar, NO);
    }
}

static void NGQQRootClearUnread(UIView *root, SEL cmd) {
    NGOrigQQRootClearUnread(root, cmd);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForView(root);
        if (bar) NGQQScheduleBarUpdate(bar, NO);
    }
}

static void NGQQRootDisplayNormalTag(UIView *root, SEL cmd) {
    NGOrigQQRootDisplayNormalTag(root, cmd);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForView(root);
        if (bar) NGQQScheduleBarUpdate(bar, NO);
    }
}

static void NGQQTBCChangeTabs(UIViewController *tbc, SEL cmd, id tabs) {
    NGOrigQQTBCChangeTabs(tbc, cmd, tabs);
    if (pthread_main_np() && !NGSystemTabIsCapturing() && [tbc isKindOfClass:UITabBarController.class]) {
        NGQQScheduleBarUpdate(((UITabBarController *)tbc).tabBar, YES);
    }
}

static void NGQQTBCSetToolBarHidden(UIViewController *tbc, SEL cmd, BOOL hidden) {
    NGOrigQQTBCSetToolBarHidden(tbc, cmd, hidden);
    if (pthread_main_np() && !NGSystemTabIsCapturing() && [tbc isKindOfClass:UITabBarController.class]) {
        UITabBar *bar = ((UITabBarController *)tbc).tabBar;
        if (bar) {
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) [NGSystemTabsBridge wakeTransition:bar duration:0.65];
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQTBCSetHiddenIOS18(UIViewController *tbc, SEL cmd, BOOL hidden, double duration) {
    NGOrigQQTBCSetHiddenIOS18(tbc, cmd, hidden, duration);
    if (pthread_main_np() && !NGSystemTabIsCapturing() && [tbc isKindOfClass:UITabBarController.class]) {
        UITabBar *bar = ((UITabBarController *)tbc).tabBar;
        if (bar) {
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) [NGSystemTabsBridge wakeTransition:bar duration:MAX(duration + 0.25, 0.65)];
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQTBCSetSelectedIndex(UITabBarController *tbc, SEL cmd, NSUInteger index) {
    NGOrigQQTBCSetSelectedIndex(tbc, cmd, index);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = tbc.tabBar;
        if (bar) {
            [NGSystemTabsBridge update:bar];
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQTBCSetSelectedVC(UITabBarController *tbc, SEL cmd, UIViewController *vc) {
    NGOrigQQTBCSetSelectedVC(tbc, cmd, vc);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = tbc.tabBar;
        if (bar) {
            [NGSystemTabsBridge update:bar];
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQTBCSetTabBarIndex(UITabBarController *tbc, SEL cmd, NSUInteger index) {
    NGOrigQQTBCSetTabBarIndex(tbc, cmd, index);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = tbc.tabBar;
        if (bar) {
            [NGSystemTabsBridge update:bar];
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQNavWillShow(UINavigationController *nav, SEL cmd, UINavigationController *nc, UIViewController *vc, BOOL animated) {
    NGOrigQQNavWillShow(nav, cmd, nc, vc, animated);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForNav(nc ?: nav);
        if (bar) {
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) {
                [NGSystemTabsBridge wakeTransition:bar duration:animated ? 0.85 : 0.30];
            }
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQNavDidShow(UINavigationController *nav, SEL cmd, UINavigationController *nc, UIViewController *vc, BOOL animated) {
    NGOrigQQNavDidShow(nav, cmd, nc, vc, animated);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForNav(nc ?: nav);
        if (bar) {
            [NGSystemTabsBridge update:bar];
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) {
                [NGSystemTabsBridge wakeTransition:bar duration:0.35];
            }
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQNavBeginInteractive(UINavigationController *nav, SEL cmd) {
    if (cmd == NSSelectorFromString(@"didPopViewControllers")) {
        if (NGOrigQQNavDidPop) NGOrigQQNavDidPop(nav, cmd);
    } else if (cmd == NSSelectorFromString(@"beginInteractiveTransition")) {
        if (NGOrigQQNavBeginInteractive) NGOrigQQNavBeginInteractive(nav, cmd);
    }
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForNav(nav);
        if (bar) {
            [NGSystemTabsBridge update:bar];
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) {
                [NGSystemTabsBridge wakeTransition:bar duration:0.85];
            }
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQNavWillPopArg(UINavigationController *nav, SEL cmd, id vc) {
    if (cmd == NSSelectorFromString(@"willPopToRootViewController:")) {
        if (NGOrigQQNavWillPopToRoot) NGOrigQQNavWillPopToRoot(nav, cmd, vc);
    } else if (NGOrigQQNavWillPop) {
        NGOrigQQNavWillPop(nav, cmd, vc);
    }
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForNav(nav);
        if (bar) {
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) {
                [NGSystemTabsBridge wakeTransition:bar duration:0.85];
            }
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQNavDismissDidEnd(UINavigationController *nav, SEL cmd, BOOL finished, BOOL cancelled) {
    NGOrigQQNavDismissDidEnd(nav, cmd, finished, cancelled);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForNav(nav);
        if (bar) {
            [NGSystemTabsBridge update:bar];
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) {
                [NGSystemTabsBridge wakeTransition:bar duration:0.35];
            }
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGInstallQQHooks(void) {
    static BOOL gQQHooksInstalled = NO;
    if (gQQHooksInstalled || !NGSystemTabIsQQHost()) return;
    gQQHooksInstalled = YES;

    Class skinCls = NGQQSkinTabBarClass();
    if (skinCls) {
        if (!NGOrigQQSkinHit) {
            SEL hitSel = @selector(hitTest:withEvent:);
            Method hm = class_getInstanceMethod(skinCls, hitSel);
            if (hm && method_getNumberOfArguments(hm) == 4) {
                char ret[8] = {0}, pt[64] = {0}, ev[8] = {0};
                method_getReturnType(hm, ret, sizeof(ret));
                method_getArgumentType(hm, 2, pt, sizeof(pt));
                method_getArgumentType(hm, 3, ev, sizeof(ev));
                if (ret[0] == '@' && strcmp(pt, @encode(CGPoint)) == 0 && ev[0] == '@') {
                    IMP orig = method_getImplementation(hm);
                    if (orig && orig != (IMP)NGQQSkinHit) {
                        NGOrigQQSkinHit = (UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))orig;
                        if (!class_addMethod(skinCls, hitSel, (IMP)NGQQSkinHit, method_getTypeEncoding(hm))) {
                            NGOrigQQSkinHit = (UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))method_setImplementation(hm, (IMP)NGQQSkinHit);
                        }
                    }
                }
            }
        }
        NGInstall(skinCls, @selector(layoutSubviews), (IMP)NGQQSkinLayout, (IMP *)&NGOrigQQSkinLayout, 2);
        NGInstall(skinCls, @selector(didMoveToSuperview), (IMP)NGQQSkinSuperview, (IMP *)&NGOrigQQSkinSuperview, 2);
        NGInstallArg(skinCls, @selector(setFrame:), (IMP)NGQQSkinSetFrame, (IMP *)&NGOrigQQSkinSetFrame, @encode(CGRect));
        NGInstallArg(skinCls, @selector(setCenter:), (IMP)NGQQSkinSetCenter, (IMP *)&NGOrigQQSkinSetCenter, @encode(CGPoint));
        NGInstallArg(skinCls, @selector(setTransform:), (IMP)NGQQSkinSetTransform, (IMP *)&NGOrigQQSkinSetTransform, @encode(CGAffineTransform));
        NGInstallArg(skinCls, @selector(setHidden:), (IMP)NGQQSkinSetHidden, (IMP *)&NGOrigQQSkinSetHidden, @encode(BOOL));
        NGInstallArg(skinCls, @selector(setAlpha:), (IMP)NGQQSkinSetAlpha, (IMP *)&NGOrigQQSkinSetAlpha, @encode(CGFloat));

        if (!NGOrigQQSkinSnapshotView) {
            SEL sel = @selector(snapshotViewAfterScreenUpdates:);
            Method m = class_getInstanceMethod(skinCls, sel);
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, a0[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                if (ret[0] == '@' && strcmp(a0, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinSnapshotView) {
                        NGOrigQQSkinSnapshotView = (UIView *(*)(UIView *, SEL, BOOL))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)NGQQSkinSnapshotView, method_getTypeEncoding(m))) {
                            NGOrigQQSkinSnapshotView = (UIView *(*)(UIView *, SEL, BOOL))method_setImplementation(m, (IMP)NGQQSkinSnapshotView);
                        }
                    }
                }
            }
        }
        if (!NGOrigQQSkinResizableSnapshotView) {
            SEL sel = @selector(resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:);
            Method m = class_getInstanceMethod(skinCls, sel);
            if (m && method_getNumberOfArguments(m) == 5) {
                char ret[8] = {0}, a0[64] = {0}, a1[16] = {0}, a2[64] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                method_getArgumentType(m, 4, a2, sizeof(a2));
                if (ret[0] == '@' && strcmp(a0, @encode(CGRect)) == 0 &&
                    strcmp(a1, @encode(BOOL)) == 0 && strcmp(a2, @encode(UIEdgeInsets)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinResizableSnapshotView) {
                        NGOrigQQSkinResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)NGQQSkinResizableSnapshotView, method_getTypeEncoding(m))) {
                            NGOrigQQSkinResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets))method_setImplementation(m, (IMP)NGQQSkinResizableSnapshotView);
                        }
                    }
                }
            }
        }
        if (!NGOrigQQSkinDrawHierarchy) {
            SEL sel = @selector(drawViewHierarchyInRect:afterScreenUpdates:);
            Method m = class_getInstanceMethod(skinCls, sel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[16] = {0}, a0[64] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (strcmp(ret, @encode(BOOL)) == 0 && strcmp(a0, @encode(CGRect)) == 0 && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinDrawHierarchy) {
                        NGOrigQQSkinDrawHierarchy = (BOOL (*)(UIView *, SEL, CGRect, BOOL))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)NGQQSkinDrawHierarchy, method_getTypeEncoding(m))) {
                            NGOrigQQSkinDrawHierarchy = (BOOL (*)(UIView *, SEL, CGRect, BOOL))method_setImplementation(m, (IMP)NGQQSkinDrawHierarchy);
                        }
                    }
                }
            }
        }

        SEL refSel = NSSelectorFromString(@"refreshIconStyle:fontChange:");
        if (refSel && !NGOrigQQSkinRefreshIcon) {
            Method m = class_getInstanceMethod(skinCls, refSel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(BOOL)) == 0 && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinRefreshIcon) {
                        NGOrigQQSkinRefreshIcon = (void (*)(UIView *, SEL, BOOL, BOOL))orig;
                        if (!class_addMethod(skinCls, refSel, (IMP)NGQQSkinRefreshIcon, method_getTypeEncoding(m))) {
                            NGOrigQQSkinRefreshIcon = (void (*)(UIView *, SEL, BOOL, BOOL))method_setImplementation(m, (IMP)NGQQSkinRefreshIcon);
                        }
                    }
                }
            }
        }
        SEL styleSel = NSSelectorFromString(@"changeStyleOfTabBar:tabbarItem:");
        if (styleSel && !NGOrigQQSkinChangeStyle) {
            Method m = class_getInstanceMethod(skinCls, styleSel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(BOOL)) == 0 && a1[0] == '@') {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinChangeStyle) {
                        NGOrigQQSkinChangeStyle = (void (*)(UIView *, SEL, BOOL, id))orig;
                        if (!class_addMethod(skinCls, styleSel, (IMP)NGQQSkinChangeStyle, method_getTypeEncoding(m))) {
                            NGOrigQQSkinChangeStyle = (void (*)(UIView *, SEL, BOOL, id))method_setImplementation(m, (IMP)NGQQSkinChangeStyle);
                        }
                    }
                }
            }
        }
        SEL notifRef = NSSelectorFromString(@"handleSkinTabBarRefreshNoitification");
        if (notifRef) NGInstall(skinCls, notifRef, (IMP)NGQQSkinNotifyRefresh, (IMP *)&NGOrigQQSkinNotifyRefresh, 2);
        SEL themeRef = NSSelectorFromString(@"handleThemeChangeNotification");
        if (themeRef) NGInstall(skinCls, themeRef, (IMP)NGQQSkinNotifyRefresh, (IMP *)&NGOrigQQSkinNotifyTheme, 2);
        SEL hidNoti = NSSelectorFromString(@"handleQQTabBarControllerHiddenNoti:");
        if (hidNoti) NGInstall(skinCls, hidNoti, (IMP)NGQQSkinNotifyHidden, (IMP *)&NGOrigQQSkinNotifyHidden, 3);
        SEL hidPriv = NSSelectorFromString(@"p_handleQQTabBarControllerHidden:");
        if (hidPriv) NGInstall(skinCls, hidPriv, (IMP)NGQQSkinNotifyHidden, (IMP *)&NGOrigQQSkinNotifyHiddenPrivate, 3);
    }

    Class rootCls = NGQQToolBarRootViewClass();
    if (rootCls) {
        SEL u1 = NSSelectorFromString(@"displayWithUnreadCount:");
        if (u1) NGInstallArg(rootCls, u1, (IMP)NGQQRootDisplayUnread, (IMP *)&NGOrigQQRootDisplayUnread, @encode(NSUInteger));
        SEL u2 = NSSelectorFromString(@"displayWithUnreadCount:traceInfo:");
        if (u2 && !NGOrigQQRootDisplayUnreadTrace) {
            Method m = class_getInstanceMethod(rootCls, u2);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(NSUInteger)) == 0 && a1[0] == '@') {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQRootDisplayUnreadTrace) {
                        NGOrigQQRootDisplayUnreadTrace = (void (*)(UIView *, SEL, NSUInteger, id))orig;
                        if (!class_addMethod(rootCls, u2, (IMP)NGQQRootDisplayUnreadTrace, method_getTypeEncoding(m))) {
                            NGOrigQQRootDisplayUnreadTrace = (void (*)(UIView *, SEL, NSUInteger, id))method_setImplementation(m, (IMP)NGQQRootDisplayUnreadTrace);
                        }
                    }
                }
            }
        }
        SEL refU = NSSelectorFromString(@"refreshUnreadTagView");
        if (refU) NGInstall(rootCls, refU, (IMP)NGQQRootRefreshUnread, (IMP *)&NGOrigQQRootRefreshUnread, 2);
        SEL clrU = NSSelectorFromString(@"clearUnread");
        if (clrU) NGInstall(rootCls, clrU, (IMP)NGQQRootClearUnread, (IMP *)&NGOrigQQRootClearUnread, 2);
        SEL normU = NSSelectorFromString(@"displayNormalTagHint");
        if (normU) NGInstall(rootCls, normU, (IMP)NGQQRootDisplayNormalTag, (IMP *)&NGOrigQQRootDisplayNormalTag, 2);
    }

    Class tbcCls = NGQQTabBarControllerClass();
    if (tbcCls) {
        SEL chTabs = NSSelectorFromString(@"changeDisplayTabs:");
        if (chTabs) NGInstall(tbcCls, chTabs, (IMP)NGQQTBCChangeTabs, (IMP *)&NGOrigQQTBCChangeTabs, 3);
        SEL toolHid = NSSelectorFromString(@"setToolBarHidden:");
        if (toolHid) NGInstallArg(tbcCls, toolHid, (IMP)NGQQTBCSetToolBarHidden, (IMP *)&NGOrigQQTBCSetToolBarHidden, @encode(BOOL));
        NGInstallArg(tbcCls, @selector(setSelectedIndex:), (IMP)NGQQTBCSetSelectedIndex, (IMP *)&NGOrigQQTBCSetSelectedIndex, @encode(NSUInteger));
        NGInstall(tbcCls, @selector(setSelectedViewController:), (IMP)NGQQTBCSetSelectedVC, (IMP *)&NGOrigQQTBCSetSelectedVC, 3);
        SEL setIdxSel = NSSelectorFromString(@"setTabBarIndex:");
        if (setIdxSel) NGInstallArg(tbcCls, setIdxSel, (IMP)NGQQTBCSetTabBarIndex, (IMP *)&NGOrigQQTBCSetTabBarIndex, @encode(NSUInteger));
        SEL hid18 = NSSelectorFromString(@"setTabBarHiddenForIOS18:withAnimationIn:");
        if (hid18 && !NGOrigQQTBCSetHiddenIOS18) {
            Method m = class_getInstanceMethod(tbcCls, hid18);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(BOOL)) == 0 && strcmp(a1, @encode(double)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQTBCSetHiddenIOS18) {
                        NGOrigQQTBCSetHiddenIOS18 = (void (*)(UIViewController *, SEL, BOOL, double))orig;
                        if (!class_addMethod(tbcCls, hid18, (IMP)NGQQTBCSetHiddenIOS18, method_getTypeEncoding(m))) {
                            NGOrigQQTBCSetHiddenIOS18 = (void (*)(UIViewController *, SEL, BOOL, double))method_setImplementation(m, (IMP)NGQQTBCSetHiddenIOS18);
                        }
                    }
                }
            }
        }
    }

    Class navCls = NGQQNavigationControllerClass();
    if (navCls) {
        SEL willShowSel = @selector(navigationController:willShowViewController:animated:);
        if (!NGOrigQQNavWillShow) {
            Method m = class_getInstanceMethod(navCls, willShowSel);
            if (m && method_getNumberOfArguments(m) == 5) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0}, a2[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                method_getArgumentType(m, 4, a2, sizeof(a2));
                if (ret[0] == 'v' && a0[0] == '@' && a1[0] == '@' && strcmp(a2, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQNavWillShow) {
                        NGOrigQQNavWillShow = (void (*)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL))orig;
                        if (!class_addMethod(navCls, willShowSel, (IMP)NGQQNavWillShow, method_getTypeEncoding(m))) {
                            NGOrigQQNavWillShow = (void (*)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL))method_setImplementation(m, (IMP)NGQQNavWillShow);
                        }
                    }
                }
            }
        }
        SEL didShowSel = @selector(navigationController:didShowViewController:animated:);
        if (!NGOrigQQNavDidShow) {
            Method m = class_getInstanceMethod(navCls, didShowSel);
            if (m && method_getNumberOfArguments(m) == 5) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0}, a2[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                method_getArgumentType(m, 4, a2, sizeof(a2));
                if (ret[0] == 'v' && a0[0] == '@' && a1[0] == '@' && strcmp(a2, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQNavDidShow) {
                        NGOrigQQNavDidShow = (void (*)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL))orig;
                        if (!class_addMethod(navCls, didShowSel, (IMP)NGQQNavDidShow, method_getTypeEncoding(m))) {
                            NGOrigQQNavDidShow = (void (*)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL))method_setImplementation(m, (IMP)NGQQNavDidShow);
                        }
                    }
                }
            }
        }
        SEL willPopSel = NSSelectorFromString(@"willPopViewController:");
        if (willPopSel) NGInstall(navCls, willPopSel, (IMP)NGQQNavWillPopArg, (IMP *)&NGOrigQQNavWillPop, 3);
        SEL willPopRootSel = NSSelectorFromString(@"willPopToRootViewController:");
        if (willPopRootSel) NGInstall(navCls, willPopRootSel, (IMP)NGQQNavWillPopArg, (IMP *)&NGOrigQQNavWillPopToRoot, 3);
        SEL didPopSel = NSSelectorFromString(@"didPopViewControllers");
        if (didPopSel) NGInstall(navCls, didPopSel, (IMP)NGQQNavBeginInteractive, (IMP *)&NGOrigQQNavDidPop, 2);
        SEL beginInterSel = NSSelectorFromString(@"beginInteractiveTransition");
        if (beginInterSel) NGInstall(navCls, beginInterSel, (IMP)NGQQNavBeginInteractive, (IMP *)&NGOrigQQNavBeginInteractive, 2);
        SEL dismissEndSel = NSSelectorFromString(@"dismissAnimationDidEnd:cancelled:");
        if (dismissEndSel && !NGOrigQQNavDismissDidEnd) {
            Method m = class_getInstanceMethod(navCls, dismissEndSel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(BOOL)) == 0 && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQNavDismissDidEnd) {
                        NGOrigQQNavDismissDidEnd = (void (*)(UINavigationController *, SEL, BOOL, BOOL))orig;
                        if (!class_addMethod(navCls, dismissEndSel, (IMP)NGQQNavDismissDidEnd, method_getTypeEncoding(m))) {
                            NGOrigQQNavDismissDidEnd = (void (*)(UINavigationController *, SEL, BOOL, BOOL))method_setImplementation(m, (IMP)NGQQNavDismissDidEnd);
                        }
                    }
                }
            }
        }
    }
    NGSystemTabNote(@"qq-hooks-installed", nil);
}

static void NGInstallAll(void) {
    NGSystemTabNote(@"loaded-own-replacement", nil);
    Class cls = UITabBar.class;
    if (!NGInstallHit(cls)) { NGSystemTabNote(@"hit-hook-rejected", nil); return; }
    NGInstall(cls, @selector(layoutSubviews), (IMP)NGLayout, (IMP *)&NGOrigLayout, 2);
    NGInstall(cls, @selector(didMoveToWindow), (IMP)NGWindow, (IMP *)&NGOrigWindow, 2);
    NGInstall(cls, @selector(setSelectedItem:), (IMP)NGSelected, (IMP *)&NGOrigSelected, 3);
    NGInstall(cls, @selector(didMoveToSuperview), (IMP)NGSuperview, (IMP *)&NGOrigSuperview, 2);
    if (NGSystemTabIsQQHost()) {
        NGInstallArg(cls, @selector(setFrame:), (IMP)NGFrame, (IMP *)&NGOrigFrame, @encode(CGRect));
    }
    NGInstallArg(cls, @selector(setCenter:), (IMP)NGCenter, (IMP *)&NGOrigCenter, @encode(CGPoint));
    NGInstallArg(cls, @selector(setBounds:), (IMP)NGBounds, (IMP *)&NGOrigBounds, @encode(CGRect));
    NGInstallArg(cls, @selector(setHidden:), (IMP)NGHidden, (IMP *)&NGOrigHidden, @encode(BOOL));
    NGInstallArg(cls, @selector(setAlpha:), (IMP)NGAlpha, (IMP *)&NGOrigAlpha, @encode(CGFloat));
    NGInstallArg(cls, @selector(setTransform:), (IMP)NGTransform, (IMP *)&NGOrigTransform, @encode(CGAffineTransform));
    NGInstallArg(cls, @selector(setUserInteractionEnabled:), (IMP)NGUserInteraction, (IMP *)&NGOrigUserInteraction, @encode(BOOL));
    NGInstallSnapshotHooks(cls);
    NGInstallLayerHooks();
    NGInstallPortalHooks();
    if (NGSystemTabIsQQHost()) NGInstallQQHooks();
    NGSystemTabNote(NGOrigLayout ? @"own-replacement-hooks-installed" : @"layout-hook-rejected", nil);
}

static BOOL NGAllowsMainApplication(void) {
    if (@available(iOS 16.0, *)) {
        NSBundle *main = NSBundle.mainBundle;
        NSString *identifier = main.bundleIdentifier;
        NSString *path = main.bundlePath.lowercaseString;
        if (!identifier.length || ![path.pathExtension isEqualToString:@"app"] ||
            [path containsString:@".appex/"] ||
            [main.infoDictionary[@"NSExtension"] isKindOfClass:NSDictionary.class] ||
            [identifier isEqualToString:@"com.apple.springboard"] ||
            [NSProcessInfo.processInfo.processName isEqualToString:@"SpringBoard"]) return NO;
        NSString *executable = main.executableURL.lastPathComponent;
        if (!executable.length || ![executable isEqualToString:NSProcessInfo.processInfo.processName]) return NO;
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

__attribute__((constructor)) static void NGStart(void) {
    @autoreleasepool {
        if (!NGAllowsMainApplication()) return;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            if (NSThread.isMainThread) NGInstallAll();
            else dispatch_async(dispatch_get_main_queue(), ^{ NGInstallAll(); });
        });
    }
}
