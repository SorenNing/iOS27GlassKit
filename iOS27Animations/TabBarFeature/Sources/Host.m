#import "Host.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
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
+ (void)update:(UIView *)bar;
+ (void)detach:(UIView *)bar;
+ (void)suspend:(UIView *)bar;
+ (void)refreshVisible;
+ (void)wakePresentation:(UIView *)bar;
+ (void)wakeTransition:(UIView *)bar duration:(double)duration;
+ (BOOL)usesOverlay:(UIView *)bar;
+ (BOOL)hasPresentedOverlay:(UIView *)bar;
+ (UIView * _Nullable)overlayViewForBar:(UIView *)bar;
+ (CGRect)overlayFrameInBar:(UIView *)bar;
+ (UIView * _Nullable)overlayForHitTest:(UIView *)bar;
+ (UIView * _Nullable)searchOverlayViewForBar:(UIView *)bar;
+ (CGRect)searchOverlayFrameInBar:(UIView *)bar;
+ (UIView * _Nullable)searchOverlayForHitTest:(UIView *)bar;
@end

// Keep declarations before every static function (including upstream helpers).
static BOOL NGIsSearchLabelString(NSString *text);
static BOOL NGImageLooksLikeSearch(UIImage *image);
static CGFloat NGSearchRimCoverage(CGFloat distance, CGFloat normalX, CGFloat normalY);
static CGFloat NGSearchGlowSample(const CGFloat *values, NSUInteger count, CGFloat depth);
static NSArray *NGSearchCircleEdgeImages(CGSize size, CGFloat scale, BOOL isDark);
static void NGRenderSearchOverlaySubtree(UIView *bar, UIView *wrap, CGRect rect, BOOL afterUpdates);
static UIView *NGHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event);
static BOOL NGInstallHit(Class cls);
static UIControlEvents NGActivationEvent(UIControl *control);
static Class NGTabBarButtonClass(void);
static BOOL NGTabClassNameIgnored(const char *cname);
static UIImage *NGTabImageFromLayer(CALayer *layer, CGFloat scale);
static UIImage *NGTabSnapshotIconView(UIView *view, CGFloat scale);
static UIImage *NGTabExtractImageFromSubtree(UIView *root, CGFloat maxSlotWidth, CGFloat scale, BOOL allowSnapshot);
static NSArray<UIView *> *NGValidatedControls(UIView *bar, NSMutableArray<UIView *> *controls, NSUInteger count);
static BOOL NGIsBaseBar(UIView *bar);
static NSInteger NGFindWatchedLayerIndex(CALayer *layer);
static BOOL NGIsWatchedLayerPtrFast(void *ptr);
static void NGRemoveWatchedSlot(NSUInteger idx);
static void NGRemovePortalSlot(NSUInteger idx);
static void NGTrackPortalOverlay(CALayer *portalLayer);
static BOOL NGHasTrackedPortalOverlay(CALayer *portalLayer);
static UIView *NGFindWatchedBarForLayer(CALayer *layer, BOOL *outIsExact);
static UIView *NGFindWatchedBarForView(UIView *view, BOOL *outIsExact);
static void NGRenderOverlayInContextUnlocked(UIView *overlay, CGRect frameInBar, CGContextRef ctx);
static void NGRenderOverlayInContext(UIView *overlay, CGRect frameInBar, CGContextRef ctx);
static UIImage *NGRenderOverlayImage(UIView *overlay, CGRect frameInBar, CGFloat pad, CGFloat scale);
static UIView *NGMakeOverlaySnapshotView(UIView *bar, CGRect rect, BOOL afterUpdates);
static void NGClearPortalOverlay(CALayer *portalLayer);
static void NGApplyPortalOverlay(CALayer *portalLayer, UIView *bar);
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
static void NGWakeBarForHost(UIView *bar, double qqDuration);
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
static void NGQQMaskSecondarySkin(UIView *skin, UITabBar *bar);
static void NGQQRestoreMaskedTransViews(void);
static BOOL NGQQViewLooksLikeTransitionTabBar(UIView *view, UIView *container, CGFloat winW, Class skinCls, Class rootCls, Class btnCls);
static void NGQQSuppressTransitionBars(UITabBar *bar);
static UIView *NGQQSkinHit(UIView *skin, SEL cmd, CGPoint pt, UIEvent *event);
static void NGQQSkinLayout(UIView *skin, SEL cmd);
static void NGQQSkinSetFrame(UIView *skin, SEL cmd, CGRect frame);
static void NGQQSkinSetCenter(UIView *skin, SEL cmd, CGPoint center);
static void NGQQSkinSetTransform(UIView *skin, SEL cmd, CGAffineTransform transform);
static void NGQQSkinSuperview(UIView *skin, SEL cmd);
static void NGQQSkinSetHidden(UIView *skin, SEL cmd, BOOL hidden);
static void NGQQSkinSetAlpha(UIView *skin, SEL cmd, CGFloat alpha);
static UIView *NGQQSkinSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates);
static UIView *NGQQSkinSnapshotViewZeroArg(UIView *skin, SEL cmd);
static UIView *NGQQSkinPrivateSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates);
static UIView *NGQQSkinResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static UIView *NGQQSkinPrivateResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static UIView *NGQQSkinLegacyResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, UIEdgeInsets capInsets);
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
static UIViewController *NGQQNavPopAnimated(UINavigationController *nav, SEL cmd, BOOL animated);
static NSArray<UIViewController *> *NGQQNavPopToRootAnimated(UINavigationController *nav, SEL cmd, BOOL animated);
static NSArray<UIViewController *> *NGQQNavPopToVCAnimated(UINavigationController *nav, SEL cmd, UIViewController *vc, BOOL animated);
static void NGQQNavDismissDidEnd(UINavigationController *nav, SEL cmd, BOOL finished, BOOL cancelled);
static BOOL NGQQCallZeroArgBoolMethod(id obj, SEL sel, BOOL *outVal);
static id NGQQCallZeroArgObjectMethod(id obj, SEL sel);
static BOOL NGQQCallZeroArgULongMethod(id obj, SEL sel, unsigned long long *outVal);
static NSInteger NGQQQueryManagersDarkState(void);
static BOOL NGColorRelativeLuminance(UIColor *color, UITraitCollection *traits, CGFloat *outChroma, CGFloat *outLuma);
static NSInteger NGQQInspectVisualDarkState(UITabBar *bar, UIView * _Nullable skin);
static void NGQQClearSkinStyleCache(UIView * _Nullable skin, BOOL includeTabOverride);
static void NGScheduleQQThemeFollowUps(UITabBar *bar);
static void NGTabBarTraitCollectionDidChange(UITabBar *bar, SEL cmd, UITraitCollection *prev);
static void NGQQSkinTraitCollectionDidChange(UIView *skin, SEL cmd, UITraitCollection *prev);
static void NGQQSkinUpdateTitleColor(UIView *skin, SEL cmd, id button, BOOL isDarkTabBar);
static void NGQQSkinHandleBgEffect(UIView *skin, SEL cmd, BOOL isDark);
static void NGQQSkinChangeTabStyle(UIView *skin, SEL cmd);
static void NGQQSkinUpdateBgNeedChange(UIView *skin, SEL cmd, BOOL need);
static void NGQQToolBarHandleThemeChanged(UIView *root, SEL cmd, id note);
static void NGInstallQQHooks(void);
static Class NGDouyinTabBarClass(void);
static Class NGDouyinGeneralButtonClass(void);
static Class NGDouyinPlusButtonClass(void);
static Class NGDouyinPlusInnerButtonClass(void);
static Class NGDouyinTextViewClass(void);
static Class NGDouyinBadgeContainerClass(void);
static Class NGDouyinDUXBadgeClass(void);
static BOOL NGDouyinViewIsBackgroundChrome(UIView *view);
static BOOL NGDouyinViewIsPlusCandidate(UIView *view);
static BOOL NGDouyinViewHasInteractiveAction(UIView *view);
static UITabBar *NGFindDouyinBarForView(UIView *view);
static UITabBarController *NGDouyinTabBarController(UITabBar *bar);
static NSInteger NGDouyinButtonValidIndex(UIView *control);
static NSArray<UIView *> *NGDouyinTabControls(UITabBar *bar);
static NSInteger NGDouyinButtonStatus(UIView *control);
static NSString *NGDouyinButtonTitle(UIView *control, NSString *badgeValue);
static NSString *NGDouyinBadgeValue(UIView *control);
static UIUserInterfaceStyle NGDouyinEffectiveStyle(UITabBar *bar, UIUserInterfaceStyle baseStyle);
static BOOL NGColorLuminance(UIColor *color, CGFloat *outLuminance);
static void NGDouyinPurifyClearBackdrop(UIVisualEffectView *platter, BOOL clearDark);
static UIControlEvents NGDouyinActivationEvents(UIControl *control);
static BOOL NGInvokeTapGestureTargets(UIView *root);
static BOOL NGDouyinActivateControl(UITabBar *bar, UIView *control, NSInteger index);
static void NGDouyinAttachTouchShield(UIView *view);
static void NGDouyinWrapGlassGestures(UIView *glass);
static BOOL NGDouyinViewIsAboveBar(UIView *candidate, UIView *bar, UIView *overlay, UIView *searchOverlay);
static UIView *NGDouyinWindowHit(UIWindow *window, SEL cmd, CGPoint pt, UIEvent *event);
static void NGDouyinLogTreeOnce(UITabBar *bar, NSArray<UIView *> *controls, UIView *plus);
static void NGDouyinScheduleBarUpdate(UITabBar *bar);
static UIView *NGDouyinBarHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event);
static void NGDouyinBarLayout(UITabBar *bar, SEL cmd);
static void NGDouyinBarSetHidden(UITabBar *bar, SEL cmd, BOOL hidden);
static void NGDouyinButtonSetStatus(UIView *button, SEL cmd, NSInteger status);
static void NGDouyinBadgeLayout(UIView *badgeContainer, SEL cmd);
static void NGInstallDouyinHooks(void);
static NSInteger NGCustomHostProfile(void);
static BOOL NGCustomClassNameBlacklisted(const char *cname);
static BOOL NGCustomClassNameLooksLikeTabBar(const char *cname);
static BOOL NGCustomClassNameLooksLikeTabSlot(const char *cname);
static BOOL NGCustomViewHasDisqualifyingDescendant(UIView *view);
static BOOL NGCustomViewIsInPushedDetailController(UIView *view);
static BOOL NGCustomViewHasBarGeometry(UIView *view, UIWindow *win);
static BOOL NGCustomViewIsChrome(UIView *view);
static BOOL NGCustomViewIsPlusCandidate(UIView *view);
static BOOL NGCustomViewIsInteractiveSlot(UIView *view);
static NSArray<UIView *> *NGCustomValidatedControls(UIView *bar, NSMutableArray<UIView *> *controls, NSUInteger maxCount);
static NSArray<UIView *> *NGCustomTabControls(UIView *bar);
static UIView *NGCustomControllerTabBarCandidate(UIViewController *rootVC);
static void NGCustomLogOnce(UIView *bar, NSArray<UIView *> *controls, UIView *plus, BOOL dark);
static BOOL NGImageIsMulticolor(UIImage *image);
static UIImage *NGCustomRenderGlyphLabel(UILabel *label, CGFloat scale);
static UIImage *NGCustomApplyImageRenderingMode(UIImage *image, BOOL forceTemplate);
static NSString *NGCustomCleanA11yTitle(NSString *raw);
static NSString *NGCustomButtonTitle(UIView *control, NSString *badgeValue);
static NSString *NGCustomBadgeValue(UIView *control);
static NSString *NGExtractBadgeTextFromView(UIView *badgeView);
static NSString *NGWeChatBadgeValueInBar(UIView *bar, UIView *control);
static void NGWeChatNotifyBarForBadgeView(UIView *badgeView);
static void NGWeChatBadgeLayout(UIView *badge, SEL cmd);
static void NGWeChatBadgeDidMoveToWindow(UIView *badge, SEL cmd);
static void NGWeChatBadgeSetHidden(UIView *badge, SEL cmd, BOOL hidden);
static void NGWeChatBadgeSetAlpha(UIView *badge, SEL cmd, CGFloat alpha);
static UIColor *NGParseHexColorString(NSString *raw);
static id NGActiveThemeBoxTheme(void);
static id NGActiveThemeBoxInfo(void);
static UIImage *NGThemeBoxImageForSelector(id theme, const char *selName);
static void NGThemeBadgeLayout(UIView *badge, SEL cmd);
static void NGThemeBadgeDidMoveToWindow(UIView *badge, SEL cmd);
static void NGThemeBadgeSetHidden(UIView *badge, SEL cmd, BOOL hidden);
static void NGThemeBadgeSetAlpha(UIView *badge, SEL cmd, CGFloat alpha);
static UIImage *NGWeChatLiquidGlassIcon(NSInteger index, BOOL selected, CGFloat scale);
static id NGWeSVGCatalogAvailHook(id self, SEL _cmd, id image, BOOL preferRedesign);
static id NGWeSVGCatalogCandHook(id self, SEL _cmd, id image, BOOL preferRedesign);
static id NGWeSVGCatalogExpHook(id self, SEL _cmd, id image, BOOL preferRedesign);
static id NGWeSVGCatalogResHook(id self, SEL _cmd, id image, BOOL preferRedesign);
static void NGInstallWeChatRedesignIconHooks(void);
static void NGProbeWeChatTabBarOnce(void);
static void NGInstallWeChatBadgeHooks(void);
static UILabel *NGCustomPrimaryTitleLabel(UIView *control, NSString *badgeValue);
static BOOL NGCustomViewHasSelectedFlag(UIView *view);
static NSInteger NGCustomSelectedIndex(UIView *bar, NSArray<UIView *> *controls);
static NSInteger NGCustomBarVisualIsDark(UIView *bar, NSArray<UIView *> *controls);
static UIUserInterfaceStyle NGCustomEffectiveStyle(UIView *bar, UIUserInterfaceStyle baseStyle);
static UIColor *NGCustomPreferredSelectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle, UIView *selectedControl);
static UIColor *NGCustomPreferredUnselectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle);
static BOOL NGCustomActivateControl(UIView *bar, UIView *control, NSInteger index);
static void NGCustomScheduleBarUpdate(UIView *bar);
static IMP NGCustomFindOrigIMP(Class cls, SEL sel);
static void NGCustomBarLayout(UIView *bar, SEL cmd);
static void NGCustomBarDidMoveToWindow(UIView *bar, SEL cmd);
static void NGCustomBarDidMoveToSuperview(UIView *bar, SEL cmd);
static void NGCustomBarSetHidden(UIView *bar, SEL cmd, BOOL hidden);
static void NGCustomBarSetAlpha(UIView *bar, SEL cmd, CGFloat alpha);
static void NGCustomBarSetFrame(UIView *bar, SEL cmd, CGRect frame);
static void NGCustomBarSetBounds(UIView *bar, SEL cmd, CGRect bounds);
static void NGCustomBarSetCenter(UIView *bar, SEL cmd, CGPoint center);
static void NGCustomBarSetTransform(UIView *bar, SEL cmd, CGAffineTransform transform);
static void NGCustomBarTraitChanged(UIView *bar, SEL cmd, UITraitCollection *prev);
static UIView *NGCustomBarHit(UIView *bar, SEL cmd, CGPoint pt, UIEvent *event);
static void NGInstallManagedWindowHitHook(void);
static void NGInstallCustomTargetHooks(void);
static BOOL NGTabStringHasCJK(NSString * _Nullable s);
static UIImage *NGTabImageFromImageView(UIImageView *iv, BOOL selected);
static UIImage *NGTabImageFromButton(UIButton *btn, BOOL selected);
static UIImage *NGCustomExtractVendorIcon(UIView *control, BOOL selected);
static BOOL NGCustomIsKnownBarClass(Class cls);
static BOOL NGCustomIsKnownSlotClass(Class cls);
static BOOL NGCustomHasKnownSlotSubview(UIView *bar);
static BOOL NGCustomViewIsPreservedAccessory(UIView *sub, UIView *bar);
static BOOL NGCustomHitIsPreservedAccessory(UIView *hit, UIView *bar);
static BOOL NGCustomIsBaseUITabBarHookIMP(IMP imp);
static void NGCustomVCDidAppear(UIViewController *vc, SEL cmd, BOOL animated);
static void NGInstallCustomVCDidAppearHook(void);
static BOOL NGCustomIsForbiddenSystemBaseClass(Class cls);
static void NGCustomHookConcreteBarClass(Class cls, UIView * _Nullable bar);
static BOOL NGTabViewLooksLikeDotOrBadge(UIView *view);
static BOOL NGImageIsSolidDisc(UIImage *image);
static BOOL NGImageIsPlainSolidDisc(UIImage *image);
static BOOL NGTabLabelIsIconGlyph(UILabel *label);
static BOOL NGCustomTapGestureEligible(UIGestureRecognizer *gr);
static BOOL NGNetEaseIsBottomBlurView(UIView *view, UIView *bar);
static NSArray<NSString *> *NGCustomCollectSlotLabels(UIView *control, UITabBarItem * _Nullable item);
static UIImage *NGCustomNormalizeIconImage(UIImage *image);
static UIImage *NGCustomExtractXTabIcon(UIView *control, BOOL selected);
static void NGCustomSlotDidMoveToWindow(UIView *slot, SEL cmd);
static void NGCustomSlotLayout(UIView *slot, SEL cmd);
static void NGCustomTryAttachFromSlot(UIView *slot);
static void NGCustomInstallSlotStartup(Class cls);
static void NGCustomPrehookKnownTargetClasses(void);
static void NGInstallAll(void);

typedef UIView *(*NGHitIMP)(UITabBar *, SEL, CGPoint, UIEvent *);
static NGHitIMP NGOrigHit;

static UIView *NGHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && I27TBIsEnabled() && !NGSystemTabIsCapturing() &&
        [bar isKindOfClass:UITabBar.class] &&
        [NGSystemTabsBridge usesOverlay:bar]) {
        if (NGSystemTabUsesChildMasking(bar)) {
            UIView *origHit = NGOrigHit(bar, cmd, pt, event);
            if (origHit && NGCustomHitIsPreservedAccessory(origHit, bar)) {
                return origHit;
            }
        }
        if (!bar.hidden && bar.alpha > 0.01 && bar.userInteractionEnabled &&
            CGRectContainsPoint(CGRectInset(bar.bounds, -4.0, -16.0), pt)) {
            UIView *searchOverlay = [NGSystemTabsBridge searchOverlayForHitTest:bar];
            if (searchOverlay && searchOverlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:searchOverlay];
                if ([searchOverlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [searchOverlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
            UIView *overlay = [NGSystemTabsBridge overlayForHitTest:bar];
            if (overlay && overlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:overlay];
                if ([overlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [overlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
        }
        if (NGSystemTabUsesChildMasking(bar)) {
            UIView *origHit = NGOrigHit(bar, cmd, pt, event);
            if (origHit && NGCustomHitIsPreservedAccessory(origHit, bar)) {
                return origHit;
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
    if (!NGTabCaptureDepth) I27TBReconcileAfterCapture();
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

static Class NGDouyinTabBarClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBar"); });
    return cached;
}

static Class NGDouyinGeneralButtonClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarGeneralButton"); });
    return cached;
}

static Class NGDouyinPlusButtonClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarGeneralPlusButton"); });
    return cached;
}

static Class NGDouyinPlusInnerButtonClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarGeneralPlusInnerButton"); });
    return cached;
}

static Class NGDouyinTextViewClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarTextView"); });
    return cached;
}

static Class NGDouyinBadgeContainerClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarBadgeContainerView"); });
    return cached;
}

static Class NGDouyinDUXBadgeClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"DUXBadge"); });
    return cached;
}

static BOOL NGDouyinViewIsBackgroundChrome(UIView *view) {
    if (!view) return NO;
    const char *cname = class_getName([view class]);
    if (!cname) return NO;
    return strstr(cname, "_UIBarBackground") != NULL ||
           strstr(cname, "TabBarSkin") != NULL ||
           strstr(cname, "TabBarBlur") != NULL ||
           strstr(cname, "Theseus") != NULL ||
           strstr(cname, "LGTabBar") != NULL ||
           strstr(cname, "LGGlassSurface") != NULL ||
           strstr(cname, "LGSearchGlassButton") != NULL ||
           strstr(cname, "NGSystemTabSearchButton") != NULL;
}

static BOOL NGDouyinViewIsPlusCandidate(UIView *view) {
    if (!view) return NO;
    Class plusCls = NGDouyinPlusButtonClass();
    if (plusCls && [view isKindOfClass:plusCls]) return YES;
    Class innerCls = NGDouyinPlusInnerButtonClass();
    if (innerCls && [view isKindOfClass:innerCls]) return YES;
    const char *cname = class_getName([view class]);
    if (cname && strcasestr(cname, "tabbar") != NULL &&
        (strcasestr(cname, "plus") != NULL || strcasestr(cname, "create") != NULL ||
         strcasestr(cname, "publish") != NULL || strcasestr(cname, "camera") != NULL)) {
        return YES;
    }
    if (![view isKindOfClass:UILabel.class] && ![view isKindOfClass:UIImageView.class]) {
        NSString *a11y = [view.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (a11y.length > 0 && a11y.length <= 16) {
            NSString *lower = a11y.lowercaseString;
            if ([a11y isEqualToString:@"拍摄"] || [a11y isEqualToString:@"发布"] ||
                [a11y isEqualToString:@"创作"] || [a11y isEqualToString:@"加号"] ||
                [a11y containsString:@"拍摄"] || [a11y containsString:@"发布"] ||
                [lower isEqualToString:@"create"] || [lower isEqualToString:@"post"] ||
                [lower isEqualToString:@"camera"] || [lower isEqualToString:@"publish"] ||
                [lower isEqualToString:@"record"] || [lower isEqualToString:@"plus"] ||
                [lower isEqualToString:@"upload"] || [lower isEqualToString:@"add"]) {
                return YES;
            }
        }
    }
    return NO;
}

static BOOL NGDouyinViewHasInteractiveAction(UIView *view) {
    if (!view) return NO;
    if (view.userInteractionEnabled) {
        if ([view isKindOfClass:UIControl.class] && ((UIControl *)view).enabled) return YES;
        for (UIGestureRecognizer *gr in view.gestureRecognizers) {
            if (gr.enabled && [gr isKindOfClass:UITapGestureRecognizer.class]) return YES;
        }
    }
    NSMutableArray<UIView *> *q = [view.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 32; ++i) {
        UIView *sub = q[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        if (sub.userInteractionEnabled) {
            if ([sub isKindOfClass:UIControl.class] && ((UIControl *)sub).enabled) return YES;
            for (UIGestureRecognizer *gr in sub.gestureRecognizers) {
                if (gr.enabled && [gr isKindOfClass:UITapGestureRecognizer.class]) return YES;
            }
        }
        if (q.count + sub.subviews.count <= 32) [q addObjectsFromArray:sub.subviews];
    }
    return view.userInteractionEnabled;
}

static __weak UITabBar *NGDouyinActiveBar;

void NGSystemTabRegisterDouyinBar(UIView * _Nullable bar) {
    if (!NSThread.isMainThread) return;
    if (!bar) {
        NGDouyinActiveBar = nil;
        return;
    }
    if (NGSystemTabIsDouyinBar(bar) && [bar isKindOfClass:UITabBar.class]) {
        NGDouyinActiveBar = (UITabBar *)bar;
    }
}

BOOL NGSystemTabIsDouyinHost(void) {
    static BOOL isDouyin;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        isDouyin = (NGDouyinTabBarClass() != nil && NGDouyinGeneralButtonClass() != nil);
    });
    return isDouyin;
}

BOOL NGSystemTabIsDouyinBar(UIView *bar) {
    if (!NGSystemTabIsDouyinHost() || !bar) return NO;
    Class cls = NGDouyinTabBarClass();
    return cls != nil && [bar isKindOfClass:cls] && [bar isKindOfClass:UITabBar.class];
}

static UITabBar *NGFindDouyinBarForView(UIView *view) {
    if (!NGSystemTabIsDouyinHost() || !view) return nil;
    Class cls = NGDouyinTabBarClass();
    UIView *cur = view;
    for (int hop = 0; cur && hop < 8; ++hop) {
        if (cls && [cur isKindOfClass:cls] && [cur isKindOfClass:UITabBar.class]) {
            return (UITabBar *)cur;
        }
        cur = cur.superview;
    }
    return nil;
}

static UITabBarController *NGDouyinTabBarController(UITabBar *bar) {
    if (!bar) return nil;
    UIResponder *r = bar.nextResponder;
    for (int hop = 0; r && hop < 12; ++hop) {
        if ([r isKindOfClass:UITabBarController.class]) {
            return (UITabBarController *)r;
        }
        r = r.nextResponder;
    }
    SEL yySel = NSSelectorFromString(@"yy_viewController");
    if (yySel && [bar respondsToSelector:yySel]) {
        id vc = ((id (*)(id, SEL))objc_msgSend)(bar, yySel);
        if ([vc isKindOfClass:UITabBarController.class]) return (UITabBarController *)vc;
    }
    UIViewController *root = bar.window.rootViewController;
    if ([root isKindOfClass:UITabBarController.class] && ((UITabBarController *)root).tabBar == bar) {
        return (UITabBarController *)root;
    }
    if ([root isKindOfClass:UINavigationController.class]) {
        for (UIViewController *vc in ((UINavigationController *)root).viewControllers) {
            if ([vc isKindOfClass:UITabBarController.class] && ((UITabBarController *)vc).tabBar == bar) {
                return (UITabBarController *)vc;
            }
        }
    }
    return nil;
}

static NSInteger NGDouyinButtonValidIndex(UIView *control) {
    if (!control || !NGSystemTabIsDouyinHost()) return -1;
    @try {
        id val = [control valueForKey:@"validIndex"];
        if ([val isKindOfClass:NSNumber.class]) return [(NSNumber *)val integerValue];
    } @catch (__unused NSException *exception) {
    }
    return -1;
}

static void NGDouyinLogTreeOnce(UITabBar *bar, NSArray<UIView *> *controls, UIView *plus) {
    static BOOL gLogged = NO;
    if (gLogged || !bar) return;
    gLogged = YES;
    UIView *parent = bar.superview;
    NSUInteger barIdx = parent ? [parent.subviews indexOfObjectIdenticalTo:bar] : NSNotFound;
    NSUInteger sibCount = parent ? parent.subviews.count : 0;
    NSString *superName = parent ? NSStringFromClass(object_getClass(parent)) : @"nil";
    NSString *plusName = plus ? NSStringFromClass(object_getClass(plus)) : @"none";
    NSMutableArray<NSString *> *subNames = [NSMutableArray array];
    for (UIView *sub in bar.subviews) {
        if (sub.hidden || sub.alpha <= 0.01) continue;
        NSString *cn = NSStringFromClass(object_getClass(sub));
        if (cn.length > 0 && subNames.count < 8) [subNames addObject:cn];
    }
    NSString *note = [NSString stringWithFormat:@"douyin-tree:tabs=%lu,plus=%d,plusCls=%@,super=%@,barIdx=%lu/%lu,subs=%@",
                      (unsigned long)controls.count, plus != nil ? 1 : 0, plusName, superName,
                      (unsigned long)(barIdx == NSNotFound ? 999 : barIdx), (unsigned long)sibCount,
                      [subNames componentsJoinedByString:@"|"]];
    NGSystemTabNote(note, bar);
}

static NSArray<UIView *> *NGDouyinTabControls(UITabBar *bar) {
    if (!NGSystemTabIsDouyinBar(bar) || !bar.window) return nil;
    Class btnCls = NGDouyinGeneralButtonClass();
    Class sysBtnCls = NGTabBarButtonClass();
    if (!btnCls) return nil;
    NSMutableArray<UIView *> *controls = [NSMutableArray arrayWithCapacity:5];
    NSMutableArray<UIView *> *queue = [bar.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 192; ++i) {
        UIView *sub = queue[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        if (NGDouyinViewIsBackgroundChrome(sub) || (sysBtnCls && [sub isKindOfClass:sysBtnCls])) {
            continue;
        }
        // Check plus candidate BEFORE general button class so a plus subclass is never misread as a tab.
        if (NGDouyinViewIsPlusCandidate(sub)) {
            continue;
        }
        if ([sub isKindOfClass:btnCls]) {
            if (!CGRectIsEmpty(sub.bounds)) [controls addObject:sub];
            continue;
        }
        if (queue.count + sub.subviews.count <= 192) {
            [queue addObjectsFromArray:sub.subviews];
        }
    }
    if (controls.count < 2 || controls.count > 5) return nil;
    NSArray<UIView *> *validated = NGValidatedControls(bar, controls, controls.count);
    if (validated) {
        NGDouyinLogTreeOnce(bar, validated, NGSystemTabDouyinPlusButton(bar));
    }
    return validated;
}

UIView *NGSystemTabDouyinPlusButton(UIView *barView) {
    if (!NGSystemTabIsDouyinBar(barView) || !barView.window) return nil;
    UITabBar *bar = (UITabBar *)barView;
    Class btnCls = NGDouyinGeneralButtonClass();
    Class sysBtnCls = NGTabBarButtonClass();
    // 1. Search inside AWENormalModeTabBar (skipping background/skin/blur chrome).
    NSMutableArray<UIView *> *queue = [bar.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 192; ++i) {
        UIView *sub = queue[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        if (NGDouyinViewIsBackgroundChrome(sub) || (sysBtnCls && [sub isKindOfClass:sysBtnCls])) {
            continue;
        }
        if (NGDouyinViewIsPlusCandidate(sub)) {
            if (!CGRectIsEmpty(sub.bounds) && NGDouyinViewHasInteractiveAction(sub)) {
                return sub;
            }
            if (queue.count + sub.subviews.count <= 192) {
                [queue addObjectsFromArray:sub.subviews];
            }
            continue;
        }
        if (btnCls && [sub isKindOfClass:btnCls]) {
            continue;
        }
        if (queue.count + sub.subviews.count <= 192) {
            [queue addObjectsFromArray:sub.subviews];
        }
    }
    // 2. Fallback: sibling of bar inside bar.superview overlapping the bottom bar band.
    UIView *parent = bar.superview;
    if (parent) {
        CGRect barBand = CGRectInset(bar.frame, -8.0, -24.0);
        for (UIView *sib in parent.subviews) {
            if (sib == bar || sib.hidden || sib.alpha <= 0.01) continue;
            if (NGDouyinViewIsBackgroundChrome(sib)) continue;
            if (!CGRectIntersectsRect(barBand, sib.frame)) continue;
            if (NGDouyinViewIsPlusCandidate(sib) && !CGRectIsEmpty(sib.bounds) && NGDouyinViewHasInteractiveAction(sib)) {
                return sib;
            }
        }
    }
    return nil;
}

static NSInteger NGDouyinButtonStatus(UIView *control) {
    if (!control || !NGSystemTabIsDouyinHost()) return -1;
    SEL statusSel = NSSelectorFromString(@"status");
    Method m = statusSel ? class_getInstanceMethod(object_getClass(control), statusSel) : NULL;
    if (!m || method_getNumberOfArguments(m) != 2) return -1;
    char ret[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    switch (ret[0]) {
        case 'q': return (NSInteger)((long long (*)(id, SEL))objc_msgSend)(control, statusSel);
        case 'Q': return (NSInteger)((unsigned long long (*)(id, SEL))objc_msgSend)(control, statusSel);
        case 'l': return (NSInteger)((long (*)(id, SEL))objc_msgSend)(control, statusSel);
        case 'L': return (NSInteger)((unsigned long (*)(id, SEL))objc_msgSend)(control, statusSel);
        case 'i': return (NSInteger)((int (*)(id, SEL))objc_msgSend)(control, statusSel);
        case 'I': return (NSInteger)((unsigned int (*)(id, SEL))objc_msgSend)(control, statusSel);
        default: return -1;
    }
}

static NSString *NGDouyinButtonTitle(UIView *control, NSString *badgeValue) {
    if (!control) return nil;
    Class textViewCls = NGDouyinTextViewClass();
    Class badgeContainerCls = NGDouyinBadgeContainerClass();
    Class duxBadgeCls = NGDouyinDUXBadgeClass();
    NSMutableArray<UIView *> *queue = [control.subviews mutableCopy];
    NSString *preferred = nil;
    NSString *fallback = nil;
    for (NSUInteger i = 0; i < queue.count && i < 48; ++i) {
        UIView *view = queue[i];
        if ((badgeContainerCls && [view isKindOfClass:badgeContainerCls]) ||
            (duxBadgeCls && [view isKindOfClass:duxBadgeCls])) continue;
        const char *cname = class_getName([view class]);
        if (cname && (strcasestr(cname, "badge") != NULL || strcasestr(cname, "reddot") != NULL)) continue;
        if (textViewCls && [view isKindOfClass:textViewCls] && !view.hidden && view.alpha > 0.01) {
            for (UIView *child in view.subviews) {
                if ([child isKindOfClass:UILabel.class] && !child.hidden && child.alpha > 0.01) {
                    NSString *t = [((UILabel *)child).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    if (t.length > 0 && ![t isEqualToString:badgeValue]) {
                        preferred = t;
                        break;
                    }
                }
            }
            if (preferred.length > 0) return preferred;
        }
        if ([view isKindOfClass:UILabel.class] && !view.hidden && view.alpha > 0.01) {
            NSString *t = [((UILabel *)view).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (t.length > 0 && ![t isEqualToString:badgeValue] && !fallback) {
                fallback = t;
            }
        }
        if (queue.count + view.subviews.count <= 48) [queue addObjectsFromArray:view.subviews];
    }
    if (fallback.length > 0) return fallback;
    NSString *a11y = [control.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (a11y.length > 0 && a11y.length <= 12) return a11y;
    return nil;
}

static NSString *NGDouyinBadgeValue(UIView *control) {
    if (!control) return nil;
    Class badgeContainerCls = NGDouyinBadgeContainerClass();
    Class duxBadgeCls = NGDouyinDUXBadgeClass();
    NSMutableArray<UIView *> *queue = [control.subviews mutableCopy];
    BOOL sawDot = NO;
    for (NSUInteger i = 0; i < queue.count && i < 48; ++i) {
        UIView *view = queue[i];
        if (view.hidden || view.alpha <= 0.01) continue;
        BOOL isBadge = (duxBadgeCls && [view isKindOfClass:duxBadgeCls]) ||
                       (badgeContainerCls && [view isKindOfClass:badgeContainerCls]);
        if (!isBadge) {
            const char *cname = class_getName([view class]);
            if (cname && (strcasestr(cname, "duxbadge") != NULL || strcasestr(cname, "badgecontainer") != NULL)) {
                isBadge = YES;
            }
        }
        if (isBadge) {
            NSMutableArray<UIView *> *bq = [view.subviews mutableCopy];
            for (NSUInteger j = 0; j < bq.count && j < 24; ++j) {
                UIView *sub = bq[j];
                if (sub.hidden || sub.alpha <= 0.01) continue;
                if ([sub isKindOfClass:UILabel.class]) {
                    NSString *txt = [((UILabel *)sub).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    if (txt.length > 0 && txt.length <= 4) return txt;
                }
                if (duxBadgeCls && [sub isKindOfClass:duxBadgeCls]) {
                    CGRect f = sub.bounds;
                    if (f.size.width >= 4.0 && f.size.width <= 36.0 &&
                        f.size.height >= 4.0 && f.size.height <= 24.0) {
                        sawDot = YES;
                    }
                }
                if (bq.count + sub.subviews.count <= 24) [bq addObjectsFromArray:sub.subviews];
            }
            if (duxBadgeCls && [view isKindOfClass:duxBadgeCls]) {
                CGRect f = view.bounds;
                if (f.size.width >= 4.0 && f.size.width <= 36.0 &&
                    f.size.height >= 4.0 && f.size.height <= 24.0) {
                    sawDot = YES;
                }
            }
            continue;
        }
        if (queue.count + view.subviews.count <= 48) [queue addObjectsFromArray:view.subviews];
    }
    return sawDot ? @"\u200B" : nil;
}

static BOOL NGColorLuminance(UIColor *color, CGFloat *outLuminance) {
    if (!color || !outLuminance) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([color getRed:&r green:&g blue:&b alpha:&a]) {
        if (a <= 0.05) return NO;
        *outLuminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        return YES;
    }
    CGFloat w = 0;
    if ([color getWhite:&w alpha:&a]) {
        if (a <= 0.05) return NO;
        *outLuminance = w;
        return YES;
    }
    return NO;
}

static UIUserInterfaceStyle NGDouyinEffectiveStyle(UITabBar *bar, UIUserInterfaceStyle baseStyle) {
    NSArray<UIView *> *controls = NGDouyinTabControls(bar);
    UIView *selected = nil;
    NSInteger selIdx = controls.count > 0 ? NGSystemTabSelectedIndex(bar, controls) : -1;
    if (selIdx >= 0 && (NSUInteger)selIdx < controls.count) {
        selected = controls[(NSUInteger)selIdx];
    }
    if (!selected) {
        for (UIView *c in controls) {
            if (NGDouyinButtonStatus(c) == 2 || NGSystemTabControlSelected(c)) {
                selected = c;
                break;
            }
        }
    }
    if (selected) {
        // 1. Inspect the native label's rendered text color first so dark video tabs
        //    (white selected text) vs light inbox/profile tabs (dark selected text)
        //    resolve accurately even when users rename tab titles via DYYY.
        Class badgeContainerCls = NGDouyinBadgeContainerClass();
        Class duxBadgeCls = NGDouyinDUXBadgeClass();
        NSMutableArray<UIView *> *q = [selected.subviews mutableCopy];
        for (NSUInteger i = 0; i < q.count && i < 32; ++i) {
            UIView *v = q[i];
            if (v.hidden || v.alpha <= 0.01) continue;
            if ((badgeContainerCls && [v isKindOfClass:badgeContainerCls]) ||
                (duxBadgeCls && [v isKindOfClass:duxBadgeCls])) continue;
            if ([v isKindOfClass:UILabel.class]) {
                UILabel *lbl = (UILabel *)v;
                if (lbl.text.length > 0) {
                    UIColor *resolved = [lbl.textColor resolvedColorWithTraitCollection:bar.traitCollection];
                    CGFloat lum = 0.0;
                    if (NGColorLuminance(resolved, &lum)) {
                        if (lum >= 0.72) return UIUserInterfaceStyleDark;
                        if (lum <= 0.38) return UIUserInterfaceStyleLight;
                    }
                }
            }
            if (q.count + v.subviews.count <= 32) [q addObjectsFromArray:v.subviews];
        }
        // 2. Fallback via accessibilityLabel (unaffected by DYYY title replacement).
        NSString *a11y = selected.accessibilityLabel;
        if ([a11y isEqualToString:@"首页"] || [a11y containsString:@"朋友"] ||
            [a11y caseInsensitiveCompare:@"Home"] == NSOrderedSame ||
            [a11y caseInsensitiveCompare:@"Friends"] == NSOrderedSame ||
            [a11y caseInsensitiveCompare:@"For You"] == NSOrderedSame) {
            return UIUserInterfaceStyleDark;
        }
    }
    if (baseStyle != UIUserInterfaceStyleUnspecified) return baseStyle;
    return bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark
        ? UIUserInterfaceStyleDark
        : UIUserInterfaceStyleLight;
}

UIImage *NGSystemTabDouyinTextIcon(UIView *bar, NSString *title) {
    NSString *trimmed = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) return nil;
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
    if (!isfinite(scale) || scale <= 0.0) scale = 3.0;

    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 48;
    });
    NSString *key = [NSString stringWithFormat:@"%@@%.2f", trimmed, (double)scale];
    UIImage *cached = [cache objectForKey:key];
    if (cached) return cached;

    const CGSize canvas = CGSizeMake(38.0, 28.0);
    CGFloat fontSize = 15.5;
    if (trimmed.length >= 4) fontSize = 11.5;
    else if (trimmed.length == 3) fontSize = 13.0;

    UIFont *font = [UIFont systemFontOfSize:fontSize weight:UIFontWeightSemibold];
    NSDictionary *attrs = @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: UIColor.whiteColor,
    };
    CGSize measured = [trimmed sizeWithAttributes:attrs];
    while (measured.width > canvas.width - 2.0 && fontSize > 10.0) {
        fontSize -= 0.5;
        font = [UIFont systemFontOfSize:fontSize weight:UIFontWeightSemibold];
        attrs = @{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: UIColor.whiteColor,
        };
        measured = [trimmed sizeWithAttributes:attrs];
    }

    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    fmt.scale = scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        CGRect drawRect = CGRectMake(
            round(((canvas.width - measured.width) * 0.5) * scale) / scale,
            round(((canvas.height - measured.height) * 0.5) * scale) / scale,
            ceil(measured.width),
            ceil(measured.height)
        );
        [trimmed drawInRect:drawRect withAttributes:attrs];
    }];
    UIImage *templated = [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (templated) [cache setObject:templated forKey:key];
    return templated;
}

UIImage *NGSystemTabDouyinPlusIcon(UIView *bar) {
    UIImageSymbolConfiguration *cfg =
        [UIImageSymbolConfiguration configurationWithPointSize:19.0 weight:UIImageSymbolWeightSemibold];
    UIImage *sym = [UIImage systemImageNamed:@"plus" withConfiguration:cfg];
    if (sym) return [sym imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];

    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
    if (!isfinite(scale) || scale <= 0.0) scale = 3.0;
    const CGSize sz = CGSizeMake(20.0, 20.0);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    fmt.scale = scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        CGContextSetStrokeColorWithColor(c, UIColor.whiteColor.CGColor);
        CGContextSetLineWidth(c, 2.2);
        CGContextSetLineCap(c, kCGLineCapRound);
        CGContextMoveToPoint(c, 10.0, 3.0);
        CGContextAddLineToPoint(c, 10.0, 17.0);
        CGContextMoveToPoint(c, 3.0, 10.0);
        CGContextAddLineToPoint(c, 17.0, 10.0);
        CGContextStrokePath(c);
    }];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

UIColor *NGSystemTabDouyinTintColor(BOOL selected, BOOL dark) {
    if (dark) {
        return selected ? UIColor.whiteColor : [UIColor colorWithWhite:1.0 alpha:0.62];
    }
    return selected ? UIColor.blackColor : [UIColor colorWithWhite:0.0 alpha:0.54];
}

static char NGDouyinPlatterModeKey;

static void NGDouyinPurifyClearBackdrop(UIVisualEffectView *platter, BOOL clearDark) {
    if (!platter) return;
    if (clearDark && platter.subviews.count <= 1) {
        [platter setNeedsLayout];
        [platter layoutIfNeeded];
    }
    for (UIView *sub in platter.subviews) {
        if (sub == platter.contentView) continue;
        const char *cname = class_getName([sub class]);
        if (cname && strstr(cname, "Backdrop") != NULL) {
            if (!clearDark) continue;
            NSArray *filters = sub.layer.filters;
            if (filters.count == 0) continue;
            BOOL needsUpdate = NO;
            NSMutableArray *kept = [NSMutableArray arrayWithCapacity:2];
            for (id f in filters) {
                NSString *ftype = nil;
                NSString *fname = nil;
                @try { ftype = [f valueForKey:@"type"]; } @catch (__unused NSException *e) {}
                @try { fname = [f valueForKey:@"name"]; } @catch (__unused NSException *e) {}
                BOOL isBlur = ([ftype isKindOfClass:NSString.class] && [ftype isEqualToString:@"gaussianBlur"]) ||
                              ([fname isKindOfClass:NSString.class] && [fname isEqualToString:@"gaussianBlur"]);
                BOOL isSat = ([ftype isKindOfClass:NSString.class] && [ftype isEqualToString:@"colorSaturate"]) ||
                             ([fname isKindOfClass:NSString.class] && [fname isEqualToString:@"colorSaturate"]);
                if (isBlur) {
                    id radiusVal = nil;
                    @try { radiusVal = [f valueForKey:@"inputRadius"]; } @catch (__unused NSException *e) {}
                    if ([radiusVal isKindOfClass:NSNumber.class] && [radiusVal doubleValue] > 12.5) {
                        id copyF = [f respondsToSelector:@selector(copy)] ? [f copy] : f;
                        @try { [copyF setValue:@(12.0) forKey:@"inputRadius"]; } @catch (__unused NSException *e) {}
                        [kept addObject:copyF];
                        needsUpdate = YES;
                    } else {
                        [kept addObject:f];
                    }
                } else if (isSat) {
                    id amtVal = nil;
                    @try { amtVal = [f valueForKey:@"inputAmount"]; } @catch (__unused NSException *e) {}
                    if ([amtVal isKindOfClass:NSNumber.class] && [amtVal doubleValue] > 1.38) {
                        id copyF = [f respondsToSelector:@selector(copy)] ? [f copy] : f;
                        @try { [copyF setValue:@(1.30) forKey:@"inputAmount"]; } @catch (__unused NSException *e) {}
                        [kept addObject:copyF];
                        needsUpdate = YES;
                    } else {
                        [kept addObject:f];
                    }
                } else {
                    // Strip luminanceCurveMap / colorMatrix / colorBrightness / vibrantDark gray fog.
                    needsUpdate = YES;
                }
            }
            if (needsUpdate && kept.count > 0) {
                sub.layer.filters = kept;
            }
        } else {
            // Suppress any extra UIKit gray tint subview (_UIVisualEffectSubview) in clear dark mode.
            CGFloat targetAlpha = clearDark ? 0.0 : 1.0;
            if (fabs(sub.alpha - targetAlpha) > 0.01) {
                sub.alpha = targetAlpha;
            }
        }
    }
}

void NGSystemTabStyleDouyinGlass(UIView *glass, BOOL dark) {
    if (!glass || (!NGSystemTabIsDouyinHost() && !NGSystemTabIsCustomTargetHost())) return;
    BOOL reduce = UIAccessibilityIsReduceTransparencyEnabled();
    NSNumber *targetMode = @(dark ? (reduce ? 3 : 2) : (reduce ? 1 : 0));

    UIVisualEffectView *platter = nil;
    UIView *selectionPill = nil;
    NSMutableArray<UIView *> *queue = [glass.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 48; ++i) {
        UIView *v = queue[i];
        if (!platter && [v isKindOfClass:UIVisualEffectView.class]) {
            platter = (UIVisualEffectView *)v;
            continue;
        }
        if (!selectionPill && !v.userInteractionEnabled) {
            const char *cname = class_getName([v class]);
            if (cname && strstr(cname, "TheseusView") != NULL && v.backgroundColor != nil) {
                selectionPill = v;
                continue;
            }
        }
        if (queue.count + v.subviews.count <= 48) {
            [queue addObjectsFromArray:v.subviews];
        }
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (platter) {
        [platter.contentView.layer removeAnimationForKey:@"ngHosted.backgroundColor"];
        NSNumber *prevMode = objc_getAssociatedObject(platter, &NGDouyinPlatterModeKey);
        if (dark) {
            BOOL effectChanged = (!prevMode || prevMode.integerValue != targetMode.integerValue);
            if (effectChanged) {
                platter.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
                platter.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
                objc_setAssociatedObject(platter, &NGDouyinPlatterModeKey, targetMode, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [platter setNeedsLayout];
                [platter layoutIfNeeded];
            }
            NGDouyinPurifyClearBackdrop(platter, !reduce);
            if (effectChanged && !reduce) {
                __weak UIVisualEffectView *weakPlatter = platter;
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIVisualEffectView *p = weakPlatter;
                    if (!p || UIAccessibilityIsReduceTransparencyEnabled()) return;
                    NSNumber *cur = objc_getAssociatedObject(p, &NGDouyinPlatterModeKey);
                    if (cur && cur.integerValue == 2) {
                        NGDouyinPurifyClearBackdrop(p, YES);
                    }
                });
            }
            UIColor *darkTint = [UIColor colorWithWhite:0.0 alpha:(reduce ? 0.88 : 0.04)];
            platter.contentView.layer.backgroundColor = darkTint.CGColor;
        } else {
            if (!prevMode || prevMode.integerValue != targetMode.integerValue) {
                platter.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
                platter.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialLight];
                objc_setAssociatedObject(platter, &NGDouyinPlatterModeKey, targetMode, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [platter setNeedsLayout];
                [platter layoutIfNeeded];
            }
            NGDouyinPurifyClearBackdrop(platter, NO);
            UIColor *lightTint = [UIColor colorWithWhite:1.0 alpha:(reduce ? 1.0 : 0.22)];
            platter.contentView.layer.backgroundColor = lightTint.CGColor;
        }
    }
    if (selectionPill) {
        [selectionPill.layer removeAnimationForKey:@"ngPillAppearance"];
        UIColor *pillFill = dark
            ? [UIColor colorWithWhite:1.0 alpha:(reduce ? 0.26 : 0.12)]
            : [UIColor colorWithWhite:0.88 alpha:1.0];
        if (![selectionPill.backgroundColor isEqual:pillFill]) {
            selectionPill.backgroundColor = pillFill;
        }
    }
    [CATransaction commit];
}

static UIControlEvents NGDouyinActivationEvents(UIControl *control) {
    if (!control) return 0;
    UIControlEvents events = control.allControlEvents;
    if (events & UIControlEventPrimaryActionTriggered) return UIControlEventPrimaryActionTriggered;
    if (events & UIControlEventTouchUpInside) return UIControlEventTouchUpInside;
    if (events & UIControlEventTouchDown) return UIControlEventTouchDown;
    UIControlEvents touchMask = (events & UIControlEventAllTouchEvents);
    if (touchMask != 0) return touchMask;
    return 0;
}

static BOOL NGCustomTapGestureEligible(UIGestureRecognizer *gr) {
    if (!gr || !gr.enabled) return NO;
    if ([gr isKindOfClass:UITapGestureRecognizer.class]) {
        return ((UITapGestureRecognizer *)gr).numberOfTapsRequired == 1;
    }
    const char *cname = class_getName(object_getClass(gr));
    if (!cname) return NO;
    if (strcasestr(cname, "LongPress") != NULL || strcasestr(cname, "Double") != NULL ||
        strcasestr(cname, "Pan") != NULL || strcasestr(cname, "Swipe") != NULL ||
        strcasestr(cname, "Pinch") != NULL) {
        return NO;
    }
    return (strcasestr(cname, "Tap") != NULL || strcasestr(cname, "Click") != NULL);
}

static BOOL NGInvokeTapGestureTargets(UIView *root) {
    if (!root) return NO;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 32; ++i) {
        UIView *view = queue[i];
        for (UIGestureRecognizer *gr in view.gestureRecognizers) {
            if (!NGCustomTapGestureEligible(gr)) continue;
            @try {
                id targets = [gr valueForKey:@"_targets"];
                if (![targets isKindOfClass:NSArray.class]) continue;
                BOOL invoked = NO;
                for (id entry in (NSArray *)targets) {
                    id target = [entry valueForKey:@"_target"];
                    if (!target) continue;
                    SEL action = NULL;
                    Ivar actIvar = class_getInstanceVariable([entry class], "_action");
                    if (actIvar) {
                        const char *base = (const char *)(__bridge const void *)entry;
                        memcpy(&action, base + ivar_getOffset(actIvar), sizeof(action));
                    }
                    if (!action || ![target respondsToSelector:action]) continue;
                    Method m = class_getInstanceMethod(object_getClass(target), action);
                    if (!m) continue;
                    unsigned int argc = method_getNumberOfArguments(m);
                    if (argc == 2) {
                        ((void (*)(id, SEL))objc_msgSend)(target, action);
                        invoked = YES;
                    } else if (argc == 3) {
                        ((void (*)(id, SEL, id))objc_msgSend)(target, action, gr);
                        invoked = YES;
                    }
                }
                if (invoked) return YES;
            } @catch (NSException *exception) {
                (void)exception;
            }
        }
        if (queue.count + view.subviews.count <= 32) [queue addObjectsFromArray:view.subviews];
    }
    return NO;
}

static BOOL NGDouyinActivateControl(UITabBar *bar, UIView *control, NSInteger index) {
    if (!NGSystemTabIsDouyinBar(bar) || !control) return NO;
    UITabBarController *tbc = NGDouyinTabBarController(bar);
    NSInteger validIdx = NGDouyinButtonValidIndex(control);
    BOOL wasSelected = (NGDouyinButtonStatus(control) == 2) ||
                       (tbc != nil && validIdx >= 0 && validIdx == (NSInteger)tbc.selectedIndex);
    // Respect DYYYDisableHomeRefresh (which sets userInteractionEnabled=NO on the currently selected Home tab),
    // while never letting userInteractionEnabled block switching to a different tab.
    if (wasSelected && !control.userInteractionEnabled) return NO;

    BOOL fired = NO;
    // 1. Primary native Douyin 40.x tab-switch path:
    //    -[AWETabBarController tabBarButtonDidTouchUpInside:gestureRecognizer:]
    //    Direct selectedIndex assignment is overridden/swallowed by Douyin, and
    //    AWENormalModeTabBarGeneralButton switches via this controller callback + singleTapGes.
    if (tbc) {
        SEL clickSel = NSSelectorFromString(@"tabBarButtonDidTouchUpInside:gestureRecognizer:");
        Method m = clickSel ? class_getInstanceMethod(object_getClass(tbc), clickSel) : NULL;
        if (m && method_getNumberOfArguments(m) == 4) {
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] == 'v') {
                id tapGes = nil;
                @try { tapGes = [control valueForKey:@"singleTapGes"]; } @catch (__unused NSException *e) {}
                if (!tapGes) {
                    for (UIGestureRecognizer *gr in control.gestureRecognizers) {
                        if ([gr isKindOfClass:UITapGestureRecognizer.class] &&
                            ((UITapGestureRecognizer *)gr).numberOfTapsRequired == 1) {
                            tapGes = gr;
                            break;
                        }
                    }
                }
                ((void (*)(id, SEL, id, id))objc_msgSend)(tbc, clickSel, control, tapGes);
                fired = YES;
                NGSystemTabNote(@"douyin-act-native", bar);
            }
        }
    }
    // 2. Fallback: direct UIControl target-action on button itself.
    if (!fired && [control isKindOfClass:UIControl.class]) {
        UIControl *button = (UIControl *)control;
        if (button.enabled) {
            UIControlEvents nativeEvent = NGDouyinActivationEvents(button);
            if (nativeEvent) {
                [button sendActionsForControlEvents:nativeEvent];
                fired = YES;
            }
        }
    }
    // 3. Fallback: inner UIControl subviews.
    if (!fired) {
        NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
        for (NSUInteger i = 0; i < q.count && i < 32; ++i) {
            UIView *sub = q[i];
            if (sub.hidden || sub.alpha <= 0.01) continue;
            if ([sub isKindOfClass:UIControl.class]) {
                UIControl *btn = (UIControl *)sub;
                if (btn.enabled && btn.userInteractionEnabled) {
                    UIControlEvents ev = NGDouyinActivationEvents(btn);
                    if (ev) {
                        [btn sendActionsForControlEvents:ev];
                        fired = YES;
                        break;
                    }
                }
            }
            if (q.count + sub.subviews.count <= 32) [q addObjectsFromArray:sub.subviews];
        }
    }
    // 4. Fallback: single-tap gesture recognizer targets on button or its subtree.
    if (!fired && NGInvokeTapGestureTargets(control)) {
        fired = YES;
    }
    // 5. Final fallback: tabBarController selectedIndex (using validIndex when available).
    if (!fired && tbc) {
        NSInteger targetIdx = validIdx >= 0 ? validIdx : index;
        if (targetIdx >= 0 && (NSUInteger)targetIdx < tbc.viewControllers.count) {
            tbc.selectedIndex = (NSUInteger)targetIdx;
            fired = YES;
            NGSystemTabNote(@"douyin-act-fallback", bar);
        }
    }
    if (fired) {
        NGDouyinScheduleBarUpdate(bar);
        return YES;
    }
    return NO;
}

BOOL NGActivateDouyinPlusButton(UIView *barView) {
    if (!NSThread.isMainThread || NGSystemTabIsCapturing() || !NGSystemTabIsDouyinBar(barView)) return NO;
    UITabBar *bar = (UITabBar *)barView;
    UIView *plus = NGSystemTabDouyinPlusButton(bar);
    if (!plus || !plus.window) return NO;

    // 1. Direct UIControl target-action on plus container itself.
    if ([plus isKindOfClass:UIControl.class] && plus.userInteractionEnabled) {
        UIControl *ctrl = (UIControl *)plus;
        if (ctrl.enabled) {
            UIControlEvents ev = NGDouyinActivationEvents(ctrl);
            if (ev) {
                [ctrl sendActionsForControlEvents:ev];
                return YES;
            }
        }
    }
    // 2. Inner UIControl (e.g. AWENormalModeTabBarGeneralPlusInnerButton / UIButton).
    NSMutableArray<UIView *> *queue = [plus.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 48; ++i) {
        UIView *sub = queue[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        if ([sub isKindOfClass:UIControl.class]) {
            UIControl *ctrl = (UIControl *)sub;
            if (ctrl.enabled && ctrl.userInteractionEnabled) {
                UIControlEvents ev = NGDouyinActivationEvents(ctrl);
                if (ev) {
                    [ctrl sendActionsForControlEvents:ev];
                    return YES;
                }
            }
        }
        if (queue.count + sub.subviews.count <= 48) [queue addObjectsFromArray:sub.subviews];
    }
    // 3. Single-tap gesture recognizer on plus button or its inner button.
    if (NGInvokeTapGestureTargets(plus)) return YES;
    // 4. Controller plus callback fallback: -[AWETabBarController plusTabBarButtonDidClick:]
    UITabBarController *tbc = NGDouyinTabBarController(bar);
    if (tbc) {
        SEL plusSel = NSSelectorFromString(@"plusTabBarButtonDidClick:");
        Method m = plusSel ? class_getInstanceMethod(object_getClass(tbc), plusSel) : NULL;
        if (m && method_getNumberOfArguments(m) == 3) {
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] == 'v') {
                ((void (*)(id, SEL, id))objc_msgSend)(tbc, plusSel, plus);
                return YES;
            }
        }
    }
    NGSystemTabNote(@"douyin-plus-no-action", bar);
    return NO;
}

@interface NGDouyinTouchShieldGesture : UIGestureRecognizer <UIGestureRecognizerDelegate>
@end

@implementation NGDouyinTouchShieldGesture
- (instancetype)init {
    self = [super initWithTarget:nil action:nil];
    if (self) {
        self.cancelsTouchesInView = NO;
        self.delaysTouchesBegan = NO;
        self.delaysTouchesEnded = NO;
        self.delegate = self;
    }
    return self;
}

- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)preventedGestureRecognizer {
    (void)preventedGestureRecognizer;
    return NO;
}

- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)preventingGestureRecognizer {
    (void)preventingGestureRecognizer;
    return NO;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    (void)gestureRecognizer;
    UIView *v = self.view;
    UIView *ov = otherGestureRecognizer.view;
    return (v != nil && ov != nil && (ov == v || [ov isDescendantOfView:v]));
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    (void)gestureRecognizer;
    UIView *v = self.view;
    UIView *ov = otherGestureRecognizer.view;
    if (!v || !ov) return NO;
    return (ov != v && ![ov isDescendantOfView:v]);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
    self.state = UIGestureRecognizerStateEnded;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
    self.state = UIGestureRecognizerStateFailed;
}
@end

static char NGDouyinTouchShieldKey;

static void NGDouyinAttachTouchShield(UIView *view) {
    if (!view || (!NGSystemTabIsDouyinHost() && !NGSystemTabIsCustomTargetHost())) return;
    if (objc_getAssociatedObject(view, &NGDouyinTouchShieldKey) != nil) return;
    NGDouyinTouchShieldGesture *shield = [[NGDouyinTouchShieldGesture alloc] init];
    [view addGestureRecognizer:shield];
    objc_setAssociatedObject(view, &NGDouyinTouchShieldKey, shield, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@interface NGDouyinGlassGestureDelegate : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIView *glass;
@property (nonatomic, weak) id<UIGestureRecognizerDelegate> originalDelegate;
@end

@implementation NGDouyinGlassGestureDelegate
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    id<UIGestureRecognizerDelegate> orig = self.originalDelegate;
    if (orig && [orig respondsToSelector:@selector(gestureRecognizerShouldBegin:)]) {
        return [orig gestureRecognizerShouldBegin:gestureRecognizer];
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
       shouldReceiveTouch:(UITouch *)touch {
    id<UIGestureRecognizerDelegate> orig = self.originalDelegate;
    if (orig && [orig respondsToSelector:@selector(gestureRecognizer:shouldReceiveTouch:)]) {
        return [orig gestureRecognizer:gestureRecognizer shouldReceiveTouch:touch];
    }
    return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    UIView *v = self.glass;
    UIView *ov = otherGestureRecognizer.view;
    if (v && ov && (ov == v || [ov isDescendantOfView:v])) {
        id<UIGestureRecognizerDelegate> orig = self.originalDelegate;
        if (orig && [orig respondsToSelector:@selector(gestureRecognizer:shouldRecognizeSimultaneouslyWithGestureRecognizer:)]) {
            return [orig gestureRecognizer:gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:otherGestureRecognizer];
        }
        return NO;
    }
    return NO;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    UIView *v = self.glass;
    UIView *ov = otherGestureRecognizer.view;
    if (!v || !ov) return NO;
    if (ov != v && ![ov isDescendantOfView:v]) {
        return YES;
    }
    id<UIGestureRecognizerDelegate> orig = self.originalDelegate;
    if (orig && [orig respondsToSelector:@selector(gestureRecognizer:shouldBeRequiredToFailByGestureRecognizer:)]) {
        return [orig gestureRecognizer:gestureRecognizer shouldBeRequiredToFailByGestureRecognizer:otherGestureRecognizer];
    }
    return NO;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
shouldRequireFailureOfGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    UIView *v = self.glass;
    UIView *ov = otherGestureRecognizer.view;
    if (v && ov && ov != v && ![ov isDescendantOfView:v]) {
        return NO;
    }
    id<UIGestureRecognizerDelegate> orig = self.originalDelegate;
    if (orig && [orig respondsToSelector:@selector(gestureRecognizer:shouldRequireFailureOfGestureRecognizer:)]) {
        return [orig gestureRecognizer:gestureRecognizer shouldRequireFailureOfGestureRecognizer:otherGestureRecognizer];
    }
    return NO;
}
@end

static char NGDouyinGlassGestureProxiesKey;

static void NGDouyinWrapGlassGestures(UIView *glass) {
    if (!glass || (!NGSystemTabIsDouyinHost() && !NGSystemTabIsCustomTargetHost())) return;
    if (objc_getAssociatedObject(glass, &NGDouyinGlassGestureProxiesKey) != nil) return;
    NSMutableArray<NGDouyinGlassGestureDelegate *> *proxies = [NSMutableArray array];
    for (UIGestureRecognizer *gr in glass.gestureRecognizers) {
        if ([gr.delegate isKindOfClass:NGDouyinGlassGestureDelegate.class]) continue;
        NGDouyinGlassGestureDelegate *proxy = [[NGDouyinGlassGestureDelegate alloc] init];
        proxy.glass = glass;
        proxy.originalDelegate = gr.delegate;
        gr.delegate = proxy;
        [proxies addObject:proxy];
    }
    objc_setAssociatedObject(glass, &NGDouyinGlassGestureProxiesKey, proxies, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void NGSystemTabAttachDouyinSameTabTap(UIView *glass,
                                       UIView *bar,
                                       NSInteger (^selectedIndexProvider)(void),
                                       BOOL (^isDraggingProvider)(void)) {
    (void)selectedIndexProvider;
    (void)isDraggingProvider;
    if (!NGSystemTabIsDouyinBar(bar) || !glass) return;
    // Wrap TheseusTabBar's own press/pan/tap recognizers directly so Douyin's ancestor
    // feed/sidebar/window gestures yield to tap & drag without adding conflicting recognizers.
    // Same-tab taps already route through ngTap -> selectItem(at:) -> ngActivateNative.
    NGDouyinWrapGlassGestures(glass);
}

static char NGQQSkinBarAssocKey;
static char NGQQSkinDarkStyleAssocKey;
static char NGQQSkinEffectDarkAssocKey;
static char NGQQSkinTitleDarkAssocKey;
static _Atomic(NSUInteger) NGQQThemeRevisionAtomic = ATOMIC_VAR_INIT(0);
static NSUInteger NGQQThemeFollowUpGen = 0;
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

void NGSystemTabNote(NSString *reason, UIView *bar) {
    static NSMutableDictionary<NSString *, NSNumber *> *counts;
    static dispatch_queue_t logQueue;
    static dispatch_once_t queueOnce;
    if (!NSThread.isMainThread) return;
    if (!counts) counts = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%@/%@", reason, bar ? NSStringFromClass(object_getClass(bar)) : @"process"];
    NSInteger count = [counts[key] integerValue];
    if (count >= 8) return;
    counts[key] = @(count + 1);
    UITabBar *tb = [bar isKindOfClass:UITabBar.class] ? (UITabBar *)bar : nil;
    NSString *line = [NSString stringWithFormat:@"%@ %@ bars=%lu selected=%@ view=%.0fx%.0f\n", [NSDate date], key, (unsigned long)tb.items.count, tb.selectedItem ? @"yes" : @"no", bar.bounds.size.width, bar.bounds.size.height];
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

static NSArray<UIView *> *NGValidatedControls(UIView *bar, NSMutableArray<UIView *> *controls, NSUInteger count) {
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

NSArray<UIView *> *NGSystemTabControls(UIView *bar, NSInteger expectedCount) {
    if (!bar || !bar.window) return nil;
    if (NGSystemTabIsDouyinBar(bar)) return NGDouyinTabControls((UITabBar *)bar);
    if (NGSystemTabIsCustomBar(bar)) return NGCustomTabControls(bar);
    if (![bar isKindOfClass:UITabBar.class]) {
        return NGSystemTabIsCustomTargetHost() ? NGCustomTabControls(bar) : nil;
    }
    UITabBar *tabBar = (UITabBar *)bar;
    if (expectedCount < 2 || expectedCount > 5) {
        if (NGSystemTabIsCustomTargetHost()) return NGCustomTabControls(bar);
        return nil;
    }
    NSUInteger count = (NSUInteger)expectedCount;

    // Only UIKit-generated tab buttons qualify; custom bars remain untouched.
    Class button = NGTabBarButtonClass();
    if (!button) return NGSystemTabIsCustomTargetHost() ? NGCustomTabControls(bar) : nil;
    NSMutableArray<UIView *> *controls = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<UIView *> *queue = [tabBar.subviews mutableCopy];
    for (NSUInteger index = 0; index < queue.count && index < 128; index++) {
        UIView *view = queue[index];
        if (view.hidden) continue;
        if ([view isKindOfClass:button] && [view isKindOfClass:UIControl.class]) {
            if (CGRectIsEmpty(view.bounds)) { [controls removeAllObjects]; break; }
            [controls addObject:view];
        } else {
            [queue addObjectsFromArray:view.subviews];
        }
        if (queue.count > 128 || controls.count > count) { [controls removeAllObjects]; break; }
    }
    NSArray<UIView *> *validated = NGValidatedControls(tabBar, controls, count);
    if (validated) return validated;
    if (NGSystemTabIsQQHost()) return NGQQTabControls(tabBar, expectedCount);
    if (NGSystemTabIsCustomTargetHost()) return NGCustomTabControls(bar);
    return nil;
}

NSString *NGSystemTabButtonTitle(UIView *control, NSString *badgeValue) {
    if (NGSystemTabIsDouyinHost() && [control isKindOfClass:NGDouyinGeneralButtonClass()]) {
        return NGDouyinButtonTitle(control, badgeValue);
    }
    if (NGSystemTabIsCustomTargetHost() &&
        !(NGTabBarButtonClass() && [control isKindOfClass:NGTabBarButtonClass()])) {
        return NGCustomButtonTitle(control, badgeValue);
    }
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

static BOOL NGTabViewLooksLikeDotOrBadge(UIView *view) {
    if (!view) return NO;
    const char *cname = class_getName(object_getClass(view));
    if (cname && (strcasestr(cname, "badge") != NULL || strcasestr(cname, "reddot") != NULL ||
                  strcasestr(cname, "unread") != NULL || strcasestr(cname, "bubble") != NULL ||
                  strcasestr(cname, "dot") != NULL || strcasestr(cname, "pip") != NULL ||
                  strcasestr(cname, "indicator") != NULL)) {
        return YES;
    }
    CGRect b = view.bounds;
    if (b.size.width > 0.0 && b.size.height > 0.0 && b.size.width <= 13.0 && b.size.height <= 13.0) {
        return YES;
    }
    return NO;
}

static BOOL NGImageIsSolidDisc(UIImage *image) {
    CGImageRef cg = image.CGImage;
    if (!cg) return NO;
    size_t iw = CGImageGetWidth(cg), ih = CGImageGetHeight(cg);
    if (iw < 6 || ih < 6) return NO;
    const size_t w = 16, h = 16;
    uint8_t buf[16 * 16 * 4];
    memset(buf, 0, sizeof(buf));
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, w, h, 8, w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NO;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(ctx);
    NSUInteger innerTotal = 0, innerOpaque = 0, totalOpaque = 0;
    for (size_t y = 0; y < h; ++y) {
        for (size_t x = 0; x < w; ++x) {
            uint8_t a = buf[(y * w + x) * 4 + 3];
            if (a >= 128) totalOpaque++;
            CGFloat dx = ((CGFloat)x + 0.5) - 8.0;
            CGFloat dy = ((CGFloat)y + 0.5) - 8.0;
            if (dx * dx + dy * dy <= 25.0) {
                innerTotal++;
                if (a >= 180) innerOpaque++;
            }
        }
    }
    // A solid opaque circle fills almost 100% of its inner disk and >= 60% of the whole bounding square,
    // unlike stroked/hollow icons (house, bell, magnifier, envelope) which have transparent interiors.
    if (innerTotal > 0 && innerOpaque * 100 >= innerTotal * 94 && totalOpaque >= 145) {
        // Also check perimeter corners are mostly transparent (disc vs square) or completely solid fill.
        NSUInteger cornerClear = 0;
        size_t corners[4][2] = {{0, 0}, {15, 0}, {0, 15}, {15, 15}};
        for (int c = 0; c < 4; ++c) {
            if (buf[(corners[c][1] * w + corners[c][0]) * 4 + 3] < 32) cornerClear++;
        }
        if (cornerClear >= 3 || totalOpaque >= 230) return YES;
    }
    return NO;
}

static char NGPlainDiscResultKey;

static BOOL NGImageIsPlainSolidDisc(UIImage *image) {
    if (!image || image.isSymbolImage) return NO;
    NSNumber *memo = objc_getAssociatedObject(image, &NGPlainDiscResultKey);
    if (memo) return memo.boolValue;
    UIImage *source = NGCustomNormalizeIconImage(image) ?: image;
    if (!NGImageIsSolidDisc(source)) {
        objc_setAssociatedObject(image, &NGPlainDiscResultKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return NO;
    }
    CGImageRef cg = source.CGImage;
    if (!cg) return NO;
    const size_t w = 16, h = 16;
    uint8_t buf[16 * 16 * 4];
    memset(buf, 0, sizeof(buf));
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, w, h, 8, w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NO;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(ctx);
    CGFloat minLuma = 1.0, maxLuma = 0.0;
    CGFloat minChroma = 1.0, maxChroma = 0.0;
    NSUInteger innerCount = 0, chromatic = 0;
    for (size_t y = 0; y < h; ++y) {
        for (size_t x = 0; x < w; ++x) {
            CGFloat dx = ((CGFloat)x + 0.5) - 8.0;
            CGFloat dy = ((CGFloat)y + 0.5) - 8.0;
            if (dx * dx + dy * dy > 20.25) continue; // inner disc r <= 4.5
            uint8_t a = buf[(y * w + x) * 4 + 3];
            if (a < 180) continue;
            CGFloat af = (CGFloat)a / 255.0;
            CGFloat r = MIN(1.0, ((CGFloat)buf[(y * w + x) * 4 + 0] / 255.0) / af);
            CGFloat g = MIN(1.0, ((CGFloat)buf[(y * w + x) * 4 + 1] / 255.0) / af);
            CGFloat b = MIN(1.0, ((CGFloat)buf[(y * w + x) * 4 + 2] / 255.0) / af);
            CGFloat luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            CGFloat chroma = MAX(r, MAX(g, b)) - MIN(r, MIN(g, b));
            if (luma < minLuma) minLuma = luma;
            if (luma > maxLuma) maxLuma = luma;
            if (chroma < minChroma) minChroma = chroma;
            if (chroma > maxChroma) maxChroma = chroma;
            innerCount++;
            if (chroma > 0.30 && luma > 0.22) chromatic++;
        }
    }
    if (innerCount < 16) return NO;
    // A real logo badge (e.g. orange circle with white "淘" or arrow inside) has strong luminance/chroma contrast inside the disc.
    // A blank solid/gradient circle has smooth uniform color with negligible internal contrast.
    BOOL blank = chromatic * 100 >= innerCount * 98 ||
        ((maxLuma - minLuma) < 0.26 && (maxChroma - minChroma) < 0.28);
    objc_setAssociatedObject(image, &NGPlainDiscResultKey, @(blank), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return blank;
}

static BOOL NGTabLabelIsIconGlyph(UILabel *label) {
    if (!label) return NO;
    NSString *t = label.text.length > 0 ? label.text : label.attributedText.string;
    if (t.length == 0 || t.length > 2) return NO;
    UIFont *font = label.font;
    if (!font || font.pointSize < 16.0) return NO;
    unichar ch = [t characterAtIndex:0];
    return (ch >= 0xE000 && ch <= 0xF8FF);
}

static UIImage *NGTabSnapshotIconView(UIView *view, CGFloat scale) {
    if (!view || [view isKindOfClass:UILabel.class] || NGTabViewLooksLikeDotOrBadge(view)) return nil;
    CGRect bounds = view.bounds;
    if (CGRectIsEmpty(bounds) || bounds.size.width < 10.0 || bounds.size.height < 10.0 ||
        bounds.size.width > 64.0 || bounds.size.height > 64.0) return nil;
    // Recursively hide ALL nested text UILabels (including UIButton.titleLabel) and badge/dot views,
    // while keeping PUA icon-font UILabels (e.g. Taobao omni.ttf white glyph over orange badge) visible.
    NSMutableArray<UIView *> *hiddenSubs = [NSMutableArray array];
    NSMutableArray<UIView *> *q = [view.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 64; ++i) {
        UIView *sub = q[i];
        if (sub.hidden) continue;
        if (([sub isKindOfClass:UILabel.class] && !NGTabLabelIsIconGlyph((UILabel *)sub)) ||
            NGTabViewLooksLikeDotOrBadge(sub)) {
            sub.hidden = YES;
            [hiddenSubs addObject:sub];
            continue;
        }
        if (q.count + sub.subviews.count <= 64) [q addObjectsFromArray:sub.subviews];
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

static BOOL NGTabStringHasCJK(NSString * _Nullable s) {
    if (!s.length) return NO;
    for (NSUInteger i = 0; i < s.length; ++i) {
        unichar ch = [s characterAtIndex:i];
        if ((ch >= 0x4E00 && ch <= 0x9FFF) || (ch >= 0x3400 && ch <= 0x4DBF)) return YES;
    }
    return NO;
}

static UIImage *NGTabImageFromImageView(UIImageView *iv, BOOL selected) {
    if (!iv) return nil;
    UIImage *image = ((selected || iv.highlighted) && iv.highlightedImage) ? iv.highlightedImage : (iv.image ?: iv.highlightedImage);
    if (image && image.size.width <= 128.0 && image.size.height <= 128.0 && NGSystemTabImageIsVisible(image)) {
        return image;
    }
    // Animated image views (FLAnimatedImageView / YYAnimatedImageView / SDAnimatedImageView).
    SEL frameSel = NSSelectorFromString(@"currentFrame");
    if (frameSel && [iv respondsToSelector:frameSel]) {
        Method m = class_getInstanceMethod(object_getClass(iv), frameSel);
        if (m && method_getNumberOfArguments(m) == 2) {
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] == '@') {
                id obj = ((id (*)(id, SEL))objc_msgSend)(iv, frameSel);
                if ([obj isKindOfClass:UIImage.class] && NGSystemTabImageIsVisible((UIImage *)obj)) {
                    UIImage *fi = (UIImage *)obj;
                    if (fi.size.width <= 128.0 && fi.size.height <= 128.0) return fi;
                }
            }
        }
    }
    SEL animSel = NSSelectorFromString(@"animatedImage");
    if (animSel && [iv respondsToSelector:animSel]) {
        Method m = class_getInstanceMethod(object_getClass(iv), animSel);
        if (m && method_getNumberOfArguments(m) == 2) {
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] == '@') {
                id anim = ((id (*)(id, SEL))objc_msgSend)(iv, animSel);
                if (anim) {
                    SEL posterSel = NSSelectorFromString(@"posterImage");
                    if (posterSel && [anim respondsToSelector:posterSel]) {
                        Method pm = class_getInstanceMethod(object_getClass(anim), posterSel);
                        if (pm && method_getNumberOfArguments(pm) == 2) {
                            char pret[16] = {0};
                            method_getReturnType(pm, pret, sizeof(pret));
                            if (pret[0] == '@') {
                                id pi = ((id (*)(id, SEL))objc_msgSend)(anim, posterSel);
                                if ([pi isKindOfClass:UIImage.class] && NGSystemTabImageIsVisible((UIImage *)pi)) {
                                    UIImage *pimg = (UIImage *)pi;
                                    if (pimg.size.width <= 128.0 && pimg.size.height <= 128.0) return pimg;
                                }
                            }
                        }
                    }
                    SEL lazySel = NSSelectorFromString(@"imageLazilyCachedAtIndex:");
                    if (lazySel && [anim respondsToSelector:lazySel]) {
                        Method lm = class_getInstanceMethod(object_getClass(anim), lazySel);
                        if (lm && method_getNumberOfArguments(lm) == 3) {
                            char lret[16] = {0};
                            method_getReturnType(lm, lret, sizeof(lret));
                            if (lret[0] == '@') {
                                id li = ((id (*)(id, SEL, NSUInteger))objc_msgSend)(anim, lazySel, 0);
                                if ([li isKindOfClass:UIImage.class] && NGSystemTabImageIsVisible((UIImage *)li)) {
                                    UIImage *limg = (UIImage *)li;
                                    if (limg.size.width <= 128.0 && limg.size.height <= 128.0) return limg;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    UIImage *firstAnim = iv.animationImages.firstObject;
    if (firstAnim && firstAnim.size.width <= 128.0 && firstAnim.size.height <= 128.0 && NGSystemTabImageIsVisible(firstAnim)) {
        return firstAnim;
    }
    return nil;
}

static UIImage *NGTabImageFromButton(UIButton *btn, BOOL selected) {
    if (!btn) return nil;
    UIImage *img = selected
        ? ([btn imageForState:UIControlStateSelected] ?: [btn imageForState:UIControlStateHighlighted] ?: btn.currentImage ?: [btn imageForState:UIControlStateNormal])
        : ([btn imageForState:UIControlStateNormal] ?: btn.currentImage ?: [btn imageForState:UIControlStateSelected]);
    if (img && img.size.width <= 128.0 && img.size.height <= 128.0 && NGSystemTabImageIsVisible(img)) {
        return img;
    }
    UIImage *bg = selected
        ? ([btn backgroundImageForState:UIControlStateSelected] ?: [btn backgroundImageForState:UIControlStateHighlighted] ?: btn.currentBackgroundImage ?: [btn backgroundImageForState:UIControlStateNormal])
        : ([btn backgroundImageForState:UIControlStateNormal] ?: btn.currentBackgroundImage ?: [btn backgroundImageForState:UIControlStateSelected]);
    if (bg && bg.size.width <= 128.0 && bg.size.height <= 128.0 && NGSystemTabImageIsVisible(bg)) {
        return bg;
    }
    return nil;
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
        if (view != root && (NGTabClassNameIgnored(cname) || NGTabViewLooksLikeDotOrBadge(view))) continue;
        BOOL visible = !view.hidden && view.alpha > 0.01;
        CGRect vb = view.bounds;
        BOOL reasonableSize = vb.size.width <= maxSlotWidth * 1.45 && vb.size.height <= 96.0;
        BOOL matchedDirect = NO;
        if ([view isKindOfClass:UIImageView.class]) {
            UIImageView *iv = (UIImageView *)view;
            UIImage *image = NGTabImageFromImageView(iv, iv.highlighted);
            if (image) {
                matchedDirect = YES;
                if (visible) return image;
                if (!hiddenImage) hiddenImage = image;
            }
        } else if ([view isKindOfClass:UIButton.class]) {
            UIButton *btn = (UIButton *)view;
            UIImage *image = NGTabImageFromButton(btn, btn.selected);
            if (image) {
                matchedDirect = YES;
                if (visible) return image;
                if (!hiddenImage) hiddenImage = image;
            }
        }
        if (!matchedDirect && visible && reasonableSize && ![view isKindOfClass:UILabel.class]) {
            if (!layerImage) {
                UIImage *cgImg = NGTabImageFromLayer(view.layer, scale);
                if (cgImg) layerImage = cgImg;
            }
            if (allowSnapshot && !vectorCandidate && view != root &&
                vb.size.width >= 12.0 && vb.size.height >= 12.0 &&
                vb.size.width <= 72.0 && vb.size.height <= 72.0 &&
                vb.size.width <= vb.size.height * 2.2 && vb.size.height <= vb.size.width * 2.2) {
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

UIImage *NGSystemTabBarIconForTab(UIView *bar, UIView *control, NSInteger index, NSInteger count) {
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
        if (NGSystemTabIsCustomTargetHost() && NGCustomViewIsPreservedAccessory(sub, bar)) continue;
        const char *cname = class_getName([sub class]);
        if (NGTabClassNameIgnored(cname)) continue;
        CGRect f = [sub convertRect:sub.bounds toView:bar];
        if (CGRectIsEmpty(f)) continue;
        // Skip floating bars protruding above the tab row (e.g. NetEase MiniPlayer).
        if (NGSystemTabIsCustomTargetHost() && CGRectGetMaxY(f) <= 6.0) continue;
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
    if (img.renderingMode == UIImageRenderingModeAlwaysTemplate) return img;
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static UIImage *NGWeChatLiquidGlassIcon(NSInteger index, BOOL selected, CGFloat scale) {
    if (index < 0 || index > 3) return nil;
    CGFloat s = (isfinite(scale) && scale >= 1.0 && scale <= 4.0) ? scale : (UIScreen.mainScreen.scale ?: 3.0);
    static NSMutableDictionary<NSString *, UIImage *> *cache = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    NSString *key = [NSString stringWithFormat:@"%ld_%d_%.1f", (long)index, selected ? 1 : 0, s];
    UIImage *cached = cache[key];
    if (cached) return cached;

    const CGSize size = CGSizeMake(28.0, 28.0);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = s;
    fmt.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        CGContextSetAllowsAntialiasing(c, YES);
        CGContextSetShouldAntialias(c, YES);
        CGContextSetLineCap(c, kCGLineCapRound);
        CGContextSetLineJoin(c, kCGLineJoinRound);
        const CGFloat lw = 2.4;
        [[UIColor blackColor] setFill];
        [[UIColor blackColor] setStroke];

        if (index == 0) {
            // WeChat: plump rounded speech bubble + short soft bottom-left tail
            UIBezierPath *p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(14.0, 4.6)];
            [p addCurveToPoint:CGPointMake(24.6, 13.4) controlPoint1:CGPointMake(20.4, 4.6) controlPoint2:CGPointMake(24.6, 8.5)];
            [p addCurveToPoint:CGPointMake(14.0, 22.2) controlPoint1:CGPointMake(24.6, 18.3) controlPoint2:CGPointMake(20.4, 22.2)];
            [p addCurveToPoint:CGPointMake(9.2, 21.25) controlPoint1:CGPointMake(12.2, 22.2) controlPoint2:CGPointMake(10.6, 21.85)];
            [p addQuadCurveToPoint:CGPointMake(5.8, 22.8) controlPoint:CGPointMake(7.2, 22.4)];
            [p addQuadCurveToPoint:CGPointMake(6.5, 19.3) controlPoint:CGPointMake(6.1, 20.8)];
            [p addCurveToPoint:CGPointMake(3.4, 13.4) controlPoint1:CGPointMake(4.5, 17.7) controlPoint2:CGPointMake(3.4, 15.7)];
            [p addCurveToPoint:CGPointMake(14.0, 4.6) controlPoint1:CGPointMake(3.4, 8.5) controlPoint2:CGPointMake(7.6, 4.6)];
            [p closePath];
            p.lineWidth = lw;
            p.lineJoinStyle = kCGLineJoinRound;
            if (selected) {
                [p fill];
                p.lineWidth = 0.8;
                [p stroke];
            } else {
                [p stroke];
            }
        } else if (index == 1) {
            // Contacts: round head + wide rounded shoulder arch + 3 bold rounded bars
            UIBezierPath *head = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(6.8, 5.6, 6.8, 6.8)];
            head.lineWidth = lw;
            UIBezierPath *body = [UIBezierPath bezierPath];
            [body moveToPoint:CGPointMake(3.8, 21.0)];
            [body addCurveToPoint:CGPointMake(10.2, 15.3) controlPoint1:CGPointMake(3.8, 17.2) controlPoint2:CGPointMake(6.6, 15.3)];
            [body addCurveToPoint:CGPointMake(16.6, 21.0) controlPoint1:CGPointMake(13.8, 15.3) controlPoint2:CGPointMake(16.6, 17.2)];
            [body addQuadCurveToPoint:CGPointMake(14.8, 22.6) controlPoint:CGPointMake(16.6, 22.6)];
            [body addLineToPoint:CGPointMake(5.6, 22.6)];
            [body addQuadCurveToPoint:CGPointMake(3.8, 21.0) controlPoint:CGPointMake(3.8, 22.6)];
            [body closePath];
            body.lineWidth = lw;
            body.lineJoinStyle = kCGLineJoinRound;
            if (selected) {
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(6.4, 5.2, 7.6, 7.6)] fill];
                [body fill];
                body.lineWidth = 0.8;
                [body stroke];
            } else {
                [head stroke];
                [body stroke];
            }
            CGContextSetLineWidth(c, lw);
            CGContextMoveToPoint(c, 18.6, 11.2); CGContextAddLineToPoint(c, 24.4, 11.2);
            CGContextMoveToPoint(c, 18.6, 14.8); CGContextAddLineToPoint(c, 25.2, 14.8);
            CGContextMoveToPoint(c, 18.6, 18.4); CGContextAddLineToPoint(c, 23.4, 18.4);
            CGContextStrokePath(c);
        } else if (index == 2) {
            // Discover: bold compass circle + 45-deg diamond needle
            UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(4.6, 4.6, 18.8, 18.8)];
            circle.lineWidth = lw;
            UIBezierPath *needle = [UIBezierPath bezierPath];
            [needle moveToPoint:CGPointMake(18.6, 9.4)];
            [needle addLineToPoint:CGPointMake(15.7, 15.7)];
            [needle addLineToPoint:CGPointMake(9.4, 18.6)];
            [needle addLineToPoint:CGPointMake(12.3, 12.3)];
            [needle closePath];
            if (selected) {
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(4.0, 4.0, 20.0, 20.0)] fill];
                CGContextSaveGState(c);
                CGContextSetBlendMode(c, kCGBlendModeClear);
                [needle fill];
                CGContextRestoreGState(c);
            } else {
                [circle stroke];
                [needle fill];
            }
        } else {
            // Me: centered round head + wide rounded shoulder arch
            UIBezierPath *head = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(10.3, 5.1, 7.4, 7.4)];
            head.lineWidth = lw;
            UIBezierPath *body = [UIBezierPath bezierPath];
            [body moveToPoint:CGPointMake(5.6, 21.0)];
            [body addCurveToPoint:CGPointMake(14.0, 15.2) controlPoint1:CGPointMake(5.6, 17.0) controlPoint2:CGPointMake(9.2, 15.2)];
            [body addCurveToPoint:CGPointMake(22.4, 21.0) controlPoint1:CGPointMake(18.8, 15.2) controlPoint2:CGPointMake(22.4, 17.0)];
            [body addQuadCurveToPoint:CGPointMake(20.4, 22.6) controlPoint:CGPointMake(22.4, 22.6)];
            [body addLineToPoint:CGPointMake(7.6, 22.6)];
            [body addQuadCurveToPoint:CGPointMake(5.6, 21.0) controlPoint:CGPointMake(5.6, 22.6)];
            [body closePath];
            body.lineWidth = lw;
            body.lineJoinStyle = kCGLineJoinRound;
            if (selected) {
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(9.9, 4.7, 8.2, 8.2)] fill];
                [body fill];
                body.lineWidth = 0.8;
                [body stroke];
            } else {
                [head stroke];
                [body stroke];
            }
        }
    }];
    UIImage *templated = [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (templated) cache[key] = templated;
    return templated;
}

UIImage *NGSystemTabBarIconForState(UIView *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected) {
    if (NSClassFromString(@"MMTabBar") != nil && count == 4 && index >= 0 && index < 4 && !NGActiveThemeBoxTheme()) {
        CGFloat scale = bar.traitCollection.displayScale;
        if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
        UIImage *wcImg = NGWeChatLiquidGlassIcon(index, selected, scale);
        if (wcImg) return wcImg;
    }
    if (NGSystemTabIsQQHost() && control && [control isKindOfClass:NGQQButtonClass()]) {
        CGFloat scale = bar.traitCollection.displayScale;
        if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
        UIImage *qqImg = NGQQExtractButtonIcon(control, selected, scale);
        if (qqImg) return qqImg;
    }
    if (NGSystemTabIsCustomBar(bar)) {
        return NGSystemTabCustomIconForState(bar, control, index, count, selected);
    }
    return NGSystemTabBarIconForTab(bar, control, index, count);
}

static UIColor *NGParseHexColorString(NSString *raw) {
    if (![raw isKindOfClass:NSString.class]) return nil;
    NSString *s = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (s.length == 0) return nil;
    if ([s hasPrefix:@"#"]) s = [s substringFromIndex:1];
    else if ([s.lowercaseString hasPrefix:@"0x"]) s = [s substringFromIndex:2];
    if (s.length != 6 && s.length != 8) return nil;
    NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"];
    if ([s rangeOfCharacterFromSet:hex.invertedSet].location != NSNotFound) return nil;
    unsigned long long val = 0;
    NSScanner *scanner = [NSScanner scannerWithString:s];
    if (![scanner scanHexLongLong:&val] || !scanner.isAtEnd) return nil;
    if (s.length == 6) {
        return [UIColor colorWithRed:((val >> 16) & 0xFF) / 255.0
                               green:((val >> 8) & 0xFF) / 255.0
                                blue:(val & 0xFF) / 255.0
                               alpha:1.0];
    }
    return [UIColor colorWithRed:((val >> 24) & 0xFF) / 255.0
                           green:((val >> 16) & 0xFF) / 255.0
                            blue:((val >> 8) & 0xFF) / 255.0
                           alpha:(val & 0xFF) / 255.0];
}

static id NGActiveThemeBoxTheme(void) {
    Class cfgCls = objc_getClass("ThemeBoxConfig");
    if (cfgCls) {
        SEL sharedSel = NSSelectorFromString(@"shared");
        if ([cfgCls respondsToSelector:sharedSel]) {
            id cfg = ((id (*)(id, SEL))objc_msgSend)(cfgCls, sharedSel);
            if (cfg) {
                SEL enabledSel = NSSelectorFromString(@"enabled");
                if ([cfg respondsToSelector:enabledSel]) {
                    BOOL cfgEnabled = ((BOOL (*)(id, SEL))objc_msgSend)(cfg, enabledSel);
                    if (!cfgEnabled) return nil;
                }
                SEL origBadgeSel = NSSelectorFromString(@"enabledOirgBadge");
                if ([cfg respondsToSelector:origBadgeSel]) {
                    BOOL origBadge = ((BOOL (*)(id, SEL))objc_msgSend)(cfg, origBadgeSel);
                    if (origBadge) return nil;
                }
            }
        }
    }
    Class mgrCls = objc_getClass("ThemeBoxMgr");
    if (mgrCls) {
        SEL sharedSel = NSSelectorFromString(@"shared");
        if ([mgrCls respondsToSelector:sharedSel]) {
            id mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel);
            SEL pathSel = NSSelectorFromString(@"currentThemePath");
            if (mgr && [mgr respondsToSelector:pathSel]) {
                id pathObj = ((id (*)(id, SEL))objc_msgSend)(mgr, pathSel);
                if (![pathObj isKindOfClass:NSString.class] || ((NSString *)pathObj).length == 0) {
                    return nil;
                }
            }
        }
    }
    Class themeCls = objc_getClass("ThemeBoxTheme");
    if (!themeCls) return nil;
    SEL sharedSel = NSSelectorFromString(@"shared");
    if (![themeCls respondsToSelector:sharedSel]) return nil;
    id theme = ((id (*)(id, SEL))objc_msgSend)(themeCls, sharedSel);
    if (!theme) return nil;
    SEL enabledSel = NSSelectorFromString(@"enabled");
    if ([theme respondsToSelector:enabledSel]) {
        BOOL enabled = ((BOOL (*)(id, SEL))objc_msgSend)(theme, enabledSel);
        if (!enabled) return nil;
    }
    return theme;
}

static id NGActiveThemeBoxInfo(void) {
    if (!NGActiveThemeBoxTheme()) return nil;
    Class mgrCls = objc_getClass("ThemeBoxMgr");
    if (!mgrCls) return nil;
    SEL sharedSel = NSSelectorFromString(@"shared");
    if (![mgrCls respondsToSelector:sharedSel]) return nil;
    id mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel);
    if (!mgr) return nil;
    SEL infoSel = NSSelectorFromString(@"currentThemeInfo");
    if (!infoSel || ![mgr respondsToSelector:infoSel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(mgr, infoSel);
}

static UIImage *NGThemeBoxImageForSelector(id theme, const char *selName) {
    SEL sel = sel_registerName(selName);
    if (![theme respondsToSelector:sel]) return nil;
    id obj = ((id (*)(id, SEL))objc_msgSend)(theme, sel);
    if ([obj isKindOfClass:UIImage.class]) {
        UIImage *img = (UIImage *)obj;
        if (img.size.width > 0.5 && img.size.height > 0.5) {
            return img; // Preserve identity for periodic checks; render as original in the view.
        }
    }
    return nil;
}

UIImage *NGSystemTabBadgeImage(UIView *bar, UIView *control, NSInteger index, NSString *badge) {
    (void)bar; (void)control; (void)index;
    if (badge.length == 0) return nil;
    id theme = NGActiveThemeBoxTheme();
    if (!theme) return nil;
    BOOL isRedDot = [badge isEqualToString:@"\u200B"];
    if (isRedDot) {
        UIImage *small = NGThemeBoxImageForSelector(theme, "badgeSmall");
        if (small) return small;
    }
    UIImage *tabBadge = NGThemeBoxImageForSelector(theme, "tabBarBadge");
    if (tabBadge) return tabBadge;
    return NGThemeBoxImageForSelector(theme, "badge");
}

UIColor *NGSystemTabBadgeColor(UIView *bar, UIView *control, NSInteger index, UIColor *fallbackColor, BOOL dark) {
    (void)bar; (void)control; (void)index;
    id info = NGActiveThemeBoxInfo();
    if (info) {
        SEL primarySel = NSSelectorFromString(dark ? @"badgeColorDark" : @"badgeColor");
        SEL secondarySel = NSSelectorFromString(dark ? @"badgeColor" : @"badgeColorDark");
        if (primarySel && [info respondsToSelector:primarySel]) {
            UIColor *c = NGParseHexColorString(((id (*)(id, SEL))objc_msgSend)(info, primarySel));
            if (c) return c;
        }
        if (secondarySel && [info respondsToSelector:secondarySel]) {
            UIColor *c = NGParseHexColorString(((id (*)(id, SEL))objc_msgSend)(info, secondarySel));
            if (c) return c;
        }
    }
    return fallbackColor;
}

UIColor *NGSystemTabBadgeTextColor(UIView *bar, UIView *control, NSInteger index, BOOL dark) {
    (void)bar; (void)control; (void)index;
    id info = NGActiveThemeBoxInfo();
    if (info) {
        SEL primarySel = NSSelectorFromString(dark ? @"badgeTextColorDark" : @"badgeTextColor");
        SEL secondarySel = NSSelectorFromString(dark ? @"badgeTextColor" : @"badgeTextColorDark");
        if (primarySel && [info respondsToSelector:primarySel]) {
            UIColor *c = NGParseHexColorString(((id (*)(id, SEL))objc_msgSend)(info, primarySel));
            if (c) return c;
        }
        if (secondarySel && [info respondsToSelector:secondarySel]) {
            UIColor *c = NGParseHexColorString(((id (*)(id, SEL))objc_msgSend)(info, secondarySel));
            if (c) return c;
        }
    }
    return nil;
}

NSString *NGSystemTabBadgeValue(UIView *bar, UIView *control, NSInteger index) {
    if (NGSystemTabIsDouyinBar(bar)) {
        return NGDouyinBadgeValue(control);
    }
    UITabBar *tabBar = [bar isKindOfClass:UITabBar.class] ? (UITabBar *)bar : nil;
    NSArray<UITabBarItem *> *items = tabBar.items;
    if (index >= 0 && (NSUInteger)index < items.count) {
        NSString *native = items[(NSUInteger)index].badgeValue;
        if (native.length > 0) return native;
    }
    if (NGSystemTabIsCustomBar(bar)) {
        return NGCustomBadgeValue(control);
    }
    if (NSClassFromString(@"MMTabBar") != nil && control) {
        NSString *wcBadge = NGCustomBadgeValue(control);
        if (wcBadge.length > 0) return wcBadge;
        wcBadge = NGWeChatBadgeValueInBar(bar, control);
        if (wcBadge.length > 0) return wcBadge;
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

UIView *NGSystemTabSecondaryHostView(UIView *bar) {
    if (!NGSystemTabIsQQHost() || ![bar isKindOfClass:UITabBar.class]) return nil;
    UIView *skin = NGFindQQSkinTabBar((UITabBar *)bar);
    if (!skin || [skin isDescendantOfView:bar]) return nil;
    return skin;
}

UIView *NGSystemTabPreferredHostView(UIView *bar) {
    if (!NGSystemTabIsQQHost() || ![bar isKindOfClass:UITabBar.class]) return nil;
    UITabBarController *tbc = NGFindQQTabBarController((UITabBar *)bar);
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

NSInteger NGSystemTabTransitionState(UIView *bar) {
    if (!NGSystemTabIsQQHost() || ![bar isKindOfClass:UITabBar.class]) return 0;
    UITabBarController *tbc = NGFindQQTabBarController((UITabBar *)bar);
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

BOOL NGSystemTabSecondaryHidden(UIView *bar) {
    if (!bar) return NO;
    if (NGSystemTabIsQQHost() && [bar isKindOfClass:UITabBar.class]) {
        UIView *skin = NGFindQQSkinTabBar((UITabBar *)bar);
        if (!skin) return NO;
        if (skin.hidden) return YES;
        CGFloat opacity = skin.alpha;
        if (skin.layer.animationKeys.count > 0) {
            CALayer *pres = skin.layer.presentationLayer;
            if (pres) opacity = pres.opacity;
        }
        return opacity <= 0.01;
    }
    if (NGSystemTabIsCustomBar(bar)) {
        UIView *cur = bar.superview;
        UIWindow *win = bar.window;
        for (int hop = 0; cur && cur != win && hop < 12; ++hop) {
            if (cur.hidden || cur.alpha <= 0.01) return YES;
            if (cur.layer.animationKeys.count > 0) {
                CALayer *pres = cur.layer.presentationLayer;
                if (pres && pres.opacity <= 0.01) return YES;
            }
            cur = cur.superview;
        }
    }
    return NO;
}

static BOOL NGQQCallZeroArgBoolMethod(id obj, SEL sel, BOOL *outVal) {
    if (!obj || !sel || ![obj respondsToSelector:sel]) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    char ret[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    if (ret[0] != 'B' && ret[0] != 'c') return NO;
    if (outVal) *outVal = ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel);
    return YES;
}

static id NGQQCallZeroArgObjectMethod(id obj, SEL sel) {
    if (!obj || !sel || ![obj respondsToSelector:sel]) return nil;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m || method_getNumberOfArguments(m) != 2) return nil;
    char ret[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    if (ret[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static BOOL NGQQCallZeroArgULongMethod(id obj, SEL sel, unsigned long long *outVal) {
    if (!obj || !sel || ![obj respondsToSelector:sel]) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    char ret[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    switch (ret[0]) {
        case 'Q':
            if (outVal) *outVal = ((unsigned long long (*)(id, SEL))objc_msgSend)(obj, sel);
            return YES;
        case 'L':
            if (outVal) *outVal = (unsigned long long)((unsigned long (*)(id, SEL))objc_msgSend)(obj, sel);
            return YES;
        case 'I':
            if (outVal) *outVal = (unsigned long long)((unsigned int (*)(id, SEL))objc_msgSend)(obj, sel);
            return YES;
        case 'q':
            if (outVal) *outVal = (unsigned long long)((long long (*)(id, SEL))objc_msgSend)(obj, sel);
            return YES;
        case 'l':
            if (outVal) *outVal = (unsigned long long)((long (*)(id, SEL))objc_msgSend)(obj, sel);
            return YES;
        case 'i':
            if (outVal) *outVal = (unsigned long long)((int (*)(id, SEL))objc_msgSend)(obj, sel);
            return YES;
        default:
            return NO;
    }
}

static NSInteger NGQQQueryManagersDarkState(void) {
    BOOL answered = NO;
    BOOL val = NO;

    Class tmCls = NSClassFromString(@"QQThemeManager");
    id tm = NGQQCallZeroArgObjectMethod(tmCls, NSSelectorFromString(@"getInstance"));
    if (tm) {
        static const char *const kDarkSelectors[] = {
            "isNightSwitchOn",
            "isNightModeThemeEnabled",
            "isCommonNightModeThemeEnabled",
            "isConciseNightModeThemeEnabled",
        };
        for (size_t i = 0; i < sizeof(kDarkSelectors) / sizeof(kDarkSelectors[0]); ++i) {
            SEL s = NSSelectorFromString([NSString stringWithUTF8String:kDarkSelectors[i]]);
            if (NGQQCallZeroArgBoolMethod(tm, s, &val)) {
                answered = YES;
                if (val) return 1;
            }
        }
        unsigned long long tid = 0;
        if (NGQQCallZeroArgULongMethod(tm, NSSelectorFromString(@"currThemeId"), &tid) && tid > 0) {
            SEL nightTidSel = NSSelectorFromString(@"isNightThemeId:");
            if (nightTidSel && [tm respondsToSelector:nightTidSel]) {
                Method m = class_getInstanceMethod(object_getClass(tm), nightTidSel);
                if (m && method_getNumberOfArguments(m) == 3) {
                    char ret[16] = {0}, a0[16] = {0};
                    method_getReturnType(m, ret, sizeof(ret));
                    method_getArgumentType(m, 2, a0, sizeof(a0));
                    if ((ret[0] == 'B' || ret[0] == 'c') && (a0[0] == 'I' || a0[0] == 'i' || a0[0] == 'Q' || a0[0] == 'q')) {
                        BOOL isNightTid = (a0[0] == 'Q' || a0[0] == 'q')
                            ? ((BOOL (*)(id, SEL, unsigned long long))objc_msgSend)(tm, nightTidSel, tid)
                            : ((BOOL (*)(id, SEL, unsigned int))objc_msgSend)(tm, nightTidSel, (unsigned int)tid);
                        answered = YES;
                        if (isNightTid) return 1;
                    }
                }
            }
        }
    }

    Class quiCls = NSClassFromString(@"QUIThemeManager");
    id qui = NGQQCallZeroArgObjectMethod(quiCls, NSSelectorFromString(@"sharedInstance"));
    if (qui) {
        unsigned long long tid = 0;
        if (NGQQCallZeroArgULongMethod(qui, NSSelectorFromString(@"curThemeID"), &tid)) {
            SEL themeSel = NSSelectorFromString(@"themeWithThemeID:");
            if (themeSel && [qui respondsToSelector:themeSel]) {
                Method m = class_getInstanceMethod(object_getClass(qui), themeSel);
                if (m && method_getNumberOfArguments(m) == 3) {
                    char ret[16] = {0}, a0[16] = {0};
                    method_getReturnType(m, ret, sizeof(ret));
                    method_getArgumentType(m, 2, a0, sizeof(a0));
                    if (ret[0] == '@' && (a0[0] == 'Q' || a0[0] == 'L' || a0[0] == 'I' || a0[0] == 'q')) {
                        id theme = ((id (*)(id, SEL, unsigned long long))objc_msgSend)(qui, themeSel, tid);
                        if (theme && NGQQCallZeroArgBoolMethod(theme, NSSelectorFromString(@"isDarkTheme"), &val)) {
                            answered = YES;
                            if (val) return 1;
                        }
                    }
                }
            }
        }
    }

    Class procCls = NSClassFromString(@"QQThemeDayNightProcessor");
    id proc = NGQQCallZeroArgObjectMethod(procCls, NSSelectorFromString(@"sharedInstance"));
    if (proc && NGQQCallZeroArgBoolMethod(proc, NSSelectorFromString(@"isNightSwitchOn"), &val)) {
        answered = YES;
        if (val) return 1;
    }

    Class gproCls = NSClassFromString(@"QQGProNightModeUtil");
    if (gproCls && NGQQCallZeroArgBoolMethod(gproCls, NSSelectorFromString(@"isNightMode"), &val)) {
        answered = YES;
        if (val) return 1;
    }

    Class hippyCls = NSClassFromString(@"QQHippyNightModeThemeHelper");
    if (hippyCls && NGQQCallZeroArgBoolMethod(hippyCls, NSSelectorFromString(@"isNightModeThemeEnabled"), &val)) {
        answered = YES;
        if (val) return 1;
    }

    return answered ? 0 : -1;
}

static BOOL NGColorRelativeLuminance(UIColor *color, UITraitCollection *traits, CGFloat *outChroma, CGFloat *outLuma) {
    if (!color) return NO;
    UIColor *resolved = color;
    if (traits) {
        if (@available(iOS 13.0, *)) {
            resolved = [color resolvedColorWithTraitCollection:traits];
        }
    }
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![resolved getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if (![resolved getWhite:&w alpha:&a]) return NO;
        r = g = b = w;
    }
    if (a < 0.15) return NO;
    if (outChroma) {
        CGFloat maxC = MAX(r, MAX(g, b));
        CGFloat minC = MIN(r, MIN(g, b));
        *outChroma = maxC - minC;
    }
    if (outLuma) {
        *outLuma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    }
    return YES;
}

static NSInteger NGQQInspectVisualDarkState(UITabBar *bar, UIView * _Nullable skin) {
    NSInteger darkVotes = 0;
    NSInteger lightVotes = 0;
    UITraitCollection *traits = skin ? skin.traitCollection : bar.traitCollection;
    NSArray<UIView *> *controls = NGQQTabControls(bar, (NSInteger)bar.items.count);
    SEL tlSel = NSSelectorFromString(@"titleLabel");
    for (UIView *ctrl in controls) {
        if (NGSystemTabControlSelected(ctrl)) continue;
        id tlObj = tlSel ? NGQQCallZeroArgObjectMethod(ctrl, tlSel) : nil;
        if (![tlObj isKindOfClass:UILabel.class]) continue;
        UILabel *tl = (UILabel *)tlObj;
        if (tl.hidden || tl.alpha <= 0.01 || tl.text.length == 0) continue;
        CGFloat luma = 0;
        if (NGColorRelativeLuminance(tl.textColor, traits, NULL, &luma)) {
            if (luma > 0.60) darkVotes++;
            else if (luma < 0.40) lightVotes++;
        }
    }
    if (darkVotes != lightVotes) return darkVotes > lightVotes ? 1 : 0;

    if (skin) {
        CGFloat luma = 0;
        if (NGColorRelativeLuminance(skin.backgroundColor, traits, NULL, &luma)) {
            if (luma < 0.35) return 1;
            if (luma > 0.65) return 0;
        }
        Ivar bgIv = class_getInstanceVariable(object_getClass(skin), "_bgImageEffectView");
        const char *enc = bgIv ? ivar_getTypeEncoding(bgIv) : NULL;
        if (enc && enc[0] == '@') {
            id bgEffect = object_getIvar(skin, bgIv);
            if ([bgEffect isKindOfClass:UIView.class]) {
                UIView *ev = (UIView *)bgEffect;
                if (!ev.hidden && ev.alpha > 0.25 && NGColorRelativeLuminance(ev.backgroundColor, traits, NULL, &luma)) {
                    if (luma < 0.35) return 1;
                    if (luma > 0.65) return 0;
                }
            }
        }
    }
    return -1;
}

static void NGQQClearSkinStyleCache(UIView * _Nullable skin, BOOL includeTabOverride) {
    if (!skin || !pthread_main_np()) return;
    if (includeTabOverride) {
        objc_setAssociatedObject(skin, &NGQQSkinDarkStyleAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(skin, &NGQQSkinEffectDarkAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(skin, &NGQQSkinTitleDarkAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

NSUInteger NGSystemTabQQThemeRevision(void) {
    return atomic_load_explicit(&NGQQThemeRevisionAtomic, memory_order_acquire);
}

void NGSystemTabBumpQQThemeRevision(void) {
    atomic_fetch_add_explicit(&NGQQThemeRevisionAtomic, 1, memory_order_acq_rel);
}

NSArray<NSString *> *NGSystemTabHostThemeNotificationNames(void) {
    if (!NGSystemTabIsQQHost()) return @[];
    static NSArray<NSString *> *cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSetWithArray:@[
            @"kQQThemeChangeNotification",
            @"QQThemeChangeNotification",
            @"QQThemeChangedNotification",
            @"QUIThemeChangeNotification",
            @"QQNightModeChangeNotification",
            @"kQQNightModeChangeNotification",
            @"QQSkinTabBarRefreshNotification",
            @"kQQSkinTabBarRefreshNotification",
        ]];
        const char *const kClsNames[] = {
            "QQTheme.QQThemeDayNightManager",
            "_TtC7QQTheme22QQThemeDayNightManager",
        };
        const char *const kSelNames[] = {
            "darkModeChangedNotification",
            "followSystemChangedNotification",
        };
        for (size_t c = 0; c < sizeof(kClsNames) / sizeof(kClsNames[0]); ++c) {
            Class dnCls = NSClassFromString([NSString stringWithUTF8String:kClsNames[c]]);
            if (!dnCls) continue;
            for (size_t s = 0; s < sizeof(kSelNames) / sizeof(kSelNames[0]); ++s) {
                id val = NGQQCallZeroArgObjectMethod(dnCls, NSSelectorFromString([NSString stringWithUTF8String:kSelNames[s]]));
                if ([val isKindOfClass:NSString.class] && [val length] > 0) {
                    [names addObject:val];
                }
            }
        }
        cached = [names array];
    });
    return cached ?: @[];
}

UIUserInterfaceStyle NGSystemTabEffectiveStyle(UIView *bar, UIUserInterfaceStyle baseStyle) {
    if (NGSystemTabIsDouyinBar(bar)) return NGDouyinEffectiveStyle((UITabBar *)bar, baseStyle);
    if (NGSystemTabIsCustomBar(bar)) return NGCustomEffectiveStyle(bar, baseStyle);
    if (!NGSystemTabIsQQHost() || ![bar isKindOfClass:UITabBar.class]) return baseStyle;
    UITabBar *tabBar = (UITabBar *)bar;
    UIView *skin = NGFindQQSkinTabBar(tabBar);
    if (skin) {
        NSNumber *tabDark = objc_getAssociatedObject(skin, &NGQQSkinDarkStyleAssocKey);
        if (tabDark != nil && tabDark.boolValue) return UIUserInterfaceStyleDark;
    }

    NSInteger mgrDark = NGQQQueryManagersDarkState();
    if (mgrDark == 1) return UIUserInterfaceStyleDark;

    NSInteger skinDark = -1;
    if (skin) {
        NSNumber *effDark = objc_getAssociatedObject(skin, &NGQQSkinEffectDarkAssocKey);
        NSNumber *titleDark = objc_getAssociatedObject(skin, &NGQQSkinTitleDarkAssocKey);
        if ((effDark != nil && effDark.boolValue) || (titleDark != nil && titleDark.boolValue)) {
            skinDark = 1;
        } else if (effDark != nil || titleDark != nil) {
            skinDark = 0;
        }
    }

    NSInteger visDark = NGQQInspectVisualDarkState(tabBar, skin);
    if (mgrDark == 0) {
        // QQ theme managers explicitly report Light mode: only stay Dark if live
        // visual cues confirm a dark-styled sub-tab; never let a stale skin flag
        // trap the bar in Dark mode after switching back to Light.
        if (visDark == 1) return UIUserInterfaceStyleDark;
        return UIUserInterfaceStyleLight;
    }
    if (skinDark == 1) return UIUserInterfaceStyleDark;
    if (visDark == 1) return UIUserInterfaceStyleDark;
    if (visDark == 0 || skinDark == 0) return UIUserInterfaceStyleLight;

    if (baseStyle != UIUserInterfaceStyleUnspecified) return baseStyle;
    UIUserInterfaceStyle barStyle = tabBar.traitCollection.userInterfaceStyle;
    if (barStyle != UIUserInterfaceStyleUnspecified) return barStyle;
    return baseStyle;
}

UIColor *NGSystemTabPreferredSelectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle, UIView * _Nullable selectedControl) {
    if (NGSystemTabIsCustomBar(bar)) {
        return NGCustomPreferredSelectedTint(bar, effectiveStyle, selectedControl);
    }
    UIColor *fallback = bar.tintColor ?: UIColor.systemBlueColor;
    if (!NGSystemTabIsQQHost() || !bar) return fallback;
    BOOL isDark = (effectiveStyle == UIUserInterfaceStyleDark) ||
        (effectiveStyle == UIUserInterfaceStyleUnspecified && bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:
        (isDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight)];

    if (selectedControl) {
        id tlObj = NGQQCallZeroArgObjectMethod(selectedControl, NSSelectorFromString(@"titleLabel"));
        if ([tlObj isKindOfClass:UILabel.class]) {
            UILabel *tl = (UILabel *)tlObj;
            CGFloat chroma = 0, luma = 0;
            if (!tl.hidden && tl.alpha > 0.01 && tl.textColor &&
                NGColorRelativeLuminance(tl.textColor, traits, &chroma, &luma)) {
                BOOL ok = isDark ? ((chroma > 0.18 && luma >= 0.15) || luma >= 0.45) : (luma <= 0.78);
                if (ok) return [tl.textColor resolvedColorWithTraitCollection:traits];
            }
        }
    }

    CGFloat chroma = 0, luma = 0;
    if (bar.tintColor && NGColorRelativeLuminance(bar.tintColor, traits, &chroma, &luma)) {
        BOOL ok = isDark ? ((chroma > 0.18 && luma >= 0.15) || luma >= 0.45) : (luma <= 0.78);
        if (ok) return [bar.tintColor resolvedColorWithTraitCollection:traits];
    }
    return isDark ? [UIColor.systemBlueColor resolvedColorWithTraitCollection:traits] : fallback;
}

UIColor * _Nullable NGSystemTabPreferredUnselectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle) {
    if (NGSystemTabIsCustomBar(bar)) {
        return NGCustomPreferredUnselectedTint(bar, effectiveStyle);
    }
    UITabBar *tabBar = [bar isKindOfClass:UITabBar.class] ? (UITabBar *)bar : nil;
    if (!NGSystemTabIsQQHost() || !tabBar) return tabBar.unselectedItemTintColor;
    UIColor *raw = tabBar.unselectedItemTintColor;
    if (!raw) return nil;
    BOOL isDark = (effectiveStyle == UIUserInterfaceStyleDark) ||
        (effectiveStyle == UIUserInterfaceStyleUnspecified && bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:
        (isDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight)];
    CGFloat luma = 0;
    if (!NGColorRelativeLuminance(raw, traits, NULL, &luma)) return nil;
    if (isDark && luma < 0.55) return nil;
    if (!isDark && luma > 0.55) return nil;
    return [raw resolvedColorWithTraitCollection:traits];
}

static char NGQQExtraSkinMaskKey;
static char NGQQTransBarMaskKey;
#define NG_MAX_QQ_MASKED_TRANS 16
static __weak UIView *NGQQMaskedTransViews[NG_MAX_QQ_MASKED_TRANS];
static __weak CALayer *NGQQMaskedTransMasks[NG_MAX_QQ_MASKED_TRANS];
static NSUInteger NGQQMaskedTransCount;

static void NGQQRestoreMaskedTransViews(void) {
    if (!pthread_main_np() || NGQQMaskedTransCount == 0) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < NGQQMaskedTransCount; ++i) {
        UIView *v = NGQQMaskedTransViews[i];
        CALayer *m = NGQQMaskedTransMasks[i];
        if (v && m && v.layer.mask == m) {
            v.layer.mask = nil;
        }
        NGQQMaskedTransViews[i] = nil;
        NGQQMaskedTransMasks[i] = nil;
    }
    NGQQMaskedTransCount = 0;
    [CATransaction commit];
}

static void NGQQMaskSecondarySkin(UIView *skin, UITabBar *bar) {
    if (!NGSystemTabIsQQHost() || !pthread_main_np() || !skin || !bar) return;
    if (![NGSystemTabsBridge hasPresentedOverlay:bar]) return;
    CALayer *layer = skin.layer;
    if (!layer) return;
    UIView *primary = NGFindQQSkinTabBar(bar);
    if (!primary || primary == skin) {
        NGSystemTabSyncSecondaryMask(bar, YES);
        return;
    }
    CALayer *extraMask = objc_getAssociatedObject(skin, &NGQQExtraSkinMaskKey);
    if (!extraMask) {
        extraMask = [CALayer layer];
        extraMask.backgroundColor = UIColor.clearColor.CGColor;
        objc_setAssociatedObject(skin, &NGQQExtraSkinMaskKey, extraMask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (layer.mask != extraMask || !CGRectEqualToRect(extraMask.frame, skin.bounds)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        extraMask.frame = skin.bounds;
        if (layer.mask != extraMask) layer.mask = extraMask;
        [CATransaction commit];
    }
    // Track so detach restores cleanly if this view persists.
    BOOL tracked = NO;
    for (NSUInteger i = 0; i < NGQQMaskedTransCount; ) {
        UIView *ev = NGQQMaskedTransViews[i];
        if (!ev) {
            NSUInteger last = NGQQMaskedTransCount - 1;
            NGQQMaskedTransViews[i] = NGQQMaskedTransViews[last];
            NGQQMaskedTransMasks[i] = NGQQMaskedTransMasks[last];
            NGQQMaskedTransViews[last] = nil;
            NGQQMaskedTransMasks[last] = nil;
            NGQQMaskedTransCount = last;
            continue;
        }
        if (ev == skin) { tracked = YES; break; }
        ++i;
    }
    if (!tracked && NGQQMaskedTransCount < NG_MAX_QQ_MASKED_TRANS) {
        NGQQMaskedTransViews[NGQQMaskedTransCount] = skin;
        NGQQMaskedTransMasks[NGQQMaskedTransCount] = extraMask;
        NGQQMaskedTransCount++;
    }
}

static BOOL NGQQViewLooksLikeTransitionTabBar(UIView *view, UIView *container, CGFloat winW,
                                              Class skinCls, Class rootCls, Class btnCls) {
    if (!view || !container || view.hidden || view.alpha <= 0.01) return NO;
    CGRect f = view.frame;
    if (!isfinite(f.size.width) || !isfinite(f.size.height) || !isfinite(f.origin.y)) return NO;
    if (f.size.width < winW * 0.90 || f.size.height < 40.0 || f.size.height > 116.0) return NO;
    if (CGRectGetMaxY(f) < container.bounds.size.height - 16.0) return NO;
    if (skinCls && [view isKindOfClass:skinCls]) return YES;
    if ([view isKindOfClass:UIImageView.class]) return YES;
    const char *cname = class_getName([view class]);
    if (cname && (strstr(cname, "Snapshot") || strstr(cname, "Replicant") ||
                  strstr(cname, "Portal") || strstr(cname, "TabBar") ||
                  strstr(cname, "ToolBar"))) {
        return YES;
    }
    // Bounded check (max 16 descendants) for wrapper views hosting QQSkinTabBar/QQButton/UITabBar.
    NSMutableArray<UIView *> *q = [view.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 16; ++i) {
        UIView *sub = q[i];
        if ([sub isKindOfClass:UITabBar.class] ||
            (skinCls && [sub isKindOfClass:skinCls]) ||
            (rootCls && [sub isKindOfClass:rootCls]) ||
            (btnCls && [sub isKindOfClass:btnCls])) {
            return YES;
        }
        if (q.count + sub.subviews.count <= 16) [q addObjectsFromArray:sub.subviews];
    }
    return NO;
}

static void NGQQSuppressTransitionBars(UITabBar *bar) {
    if (!NGSystemTabIsQQHost() || !pthread_main_np() || !bar || NGSystemTabIsCapturing()) return;
    if (![NGSystemTabsBridge hasPresentedOverlay:bar]) return;
    if (!NGSystemTabPreferredHostView(bar)) return;
    UIView *overlay = [NGSystemTabsBridge overlayViewForBar:bar];
    UIWindow *win = bar.window ?: overlay.window;
    if (!win) return;
    CGFloat winW = win.bounds.size.width;
    if (!isfinite(winW) || winW < 260.0) return;

    Class skinCls = NGQQSkinTabBarClass();
    Class rootCls = NGQQToolBarRootViewClass();
    Class btnCls = NGQQButtonClass();
    UITabBarController *tbc = NGFindQQTabBarController(bar);

    NSMutableArray<UIView *> *containers = [NSMutableArray arrayWithCapacity:8];
    void (^addContainer)(UIView *) = ^(UIView *c) {
        if (!c || c == overlay || [containers containsObject:c]) return;
        [containers addObject:c];
    };
    addContainer(bar.superview);
    if (tbc) {
        addContainer(tbc.viewIfLoaded);
        UIViewController *selVC = tbc.selectedViewController;
        if ([selVC isKindOfClass:UINavigationController.class]) {
            addContainer(selVC.viewIfLoaded);
        }
        if (tbc.navigationController) {
            addContainer(tbc.navigationController.viewIfLoaded);
        }
    }
    // Expand 1 level into UIKit transition / layout container views.
    NSUInteger baseCount = containers.count;
    for (NSUInteger ci = 0; ci < baseCount && containers.count < 12; ++ci) {
        UIView *c = containers[ci];
        for (UIView *sub in c.subviews) {
            const char *cname = class_getName([sub class]);
            if (cname && (strstr(cname, "TransitionView") || strstr(cname, "LayoutContainer"))) {
                addContainer(sub);
                if (containers.count >= 12) break;
            }
        }
    }

    NSUInteger scanned = 0;
    for (UIView *container in containers) {
        for (UIView *sub in container.subviews) {
            if (++scanned > 48) return;
            if (sub == bar || sub == overlay) continue;
            if (overlay && ([overlay isDescendantOfView:sub] || [sub isDescendantOfView:overlay])) continue;
            if (!NGQQViewLooksLikeTransitionTabBar(sub, container, winW, skinCls, rootCls, btnCls)) continue;
            CALayer *layer = sub.layer;
            if (!layer) continue;
            if (NGQQSkinWatchedLayer == layer && NGQQSkinMaskLayer && layer.mask == NGQQSkinMaskLayer) continue;
            CALayer *tMask = objc_getAssociatedObject(sub, &NGQQTransBarMaskKey);
            if (!tMask) {
                tMask = [CALayer layer];
                tMask.backgroundColor = UIColor.clearColor.CGColor;
                objc_setAssociatedObject(sub, &NGQQTransBarMaskKey, tMask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (layer.mask != tMask || !CGRectEqualToRect(tMask.frame, sub.bounds)) {
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                tMask.frame = sub.bounds;
                if (layer.mask != tMask) layer.mask = tMask;
                [CATransaction commit];
                NGSystemTabNote([NSString stringWithFormat:@"qq-trans-bar-masked:%s", class_getName([sub class])], bar);
            }
            BOOL tracked = NO;
            for (NSUInteger i = 0; i < NGQQMaskedTransCount; ) {
                UIView *ev = NGQQMaskedTransViews[i];
                if (!ev) {
                    NSUInteger last = NGQQMaskedTransCount - 1;
                    NGQQMaskedTransViews[i] = NGQQMaskedTransViews[last];
                    NGQQMaskedTransMasks[i] = NGQQMaskedTransMasks[last];
                    NGQQMaskedTransViews[last] = nil;
                    NGQQMaskedTransMasks[last] = nil;
                    NGQQMaskedTransCount = last;
                    continue;
                }
                if (ev == sub) { tracked = YES; break; }
                ++i;
            }
            if (!tracked && NGQQMaskedTransCount < NG_MAX_QQ_MASKED_TRANS) {
                NGQQMaskedTransViews[NGQQMaskedTransCount] = sub;
                NGQQMaskedTransMasks[NGQQMaskedTransCount] = tMask;
                NGQQMaskedTransCount++;
            }
        }
    }
}

void NGSystemTabSyncSecondaryMask(UIView *bar, BOOL presented) {
    if (!NGSystemTabIsQQHost() || !pthread_main_np()) return;
    UIView *skin = [bar isKindOfClass:UITabBar.class] ? NGFindQQSkinTabBar((UITabBar *)bar) : nil;
    if (!presented || !skin) {
        CALayer *prev = NGQQSkinWatchedLayer;
        if (prev && NGQQSkinMaskLayer && prev.mask == NGQQSkinMaskLayer) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            prev.mask = nil;
            [CATransaction commit];
        }
        NGQQSkinWatchedLayer = nil;
        atomic_store_explicit(&NGQQSkinLayerPtrAtomic, NULL, memory_order_release);
        if (!presented) NGQQRestoreMaskedTransViews();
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
    if (NGSystemTabTransitionState(bar) == 1 && [bar isKindOfClass:UITabBar.class]) {
        NGQQSuppressTransitionBars((UITabBar *)bar);
    }
}

BOOL NGSystemTabControlSelected(UIView *control) {
    if (NGSystemTabIsDouyinHost() && [control isKindOfClass:NGDouyinGeneralButtonClass()]) {
        NSInteger st = NGDouyinButtonStatus(control);
        if (st >= 0) return st == 2;
    }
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
    if (NGSystemTabIsDouyinHost() && [control isKindOfClass:NGDouyinGeneralButtonClass()]) {
        return !control.hidden && control.alpha > 0.01;
    }
    if (NGSystemTabIsCustomTargetHost() &&
        !(NGTabBarButtonClass() && [control isKindOfClass:NGTabBarButtonClass()])) {
        return !control.hidden && control.alpha > 0.01;
    }
    if ([control isKindOfClass:UIControl.class]) return ((UIControl *)control).enabled;
    return YES;
}

NSInteger NGSystemTabSelectedIndex(UIView *bar, NSArray<UIView *> *controls) {
    if (NGSystemTabIsDouyinBar(bar)) {
        UITabBarController *tbc = NGDouyinTabBarController((UITabBar *)bar);
        if (tbc) {
            NSInteger curSel = (NSInteger)tbc.selectedIndex;
            for (NSUInteger i = 0; i < controls.count; i++) {
                NSInteger validIdx = NGDouyinButtonValidIndex(controls[i]);
                if (validIdx >= 0 && validIdx == curSel) return (NSInteger)i;
            }
        }
        for (NSUInteger i = 0; i < controls.count; i++) {
            if (NGSystemTabControlSelected(controls[i])) return (NSInteger)i;
        }
        return -1;
    }
    if (NGSystemTabIsCustomBar(bar)) {
        return NGCustomSelectedIndex(bar, controls);
    }
    UITabBar *tabBar = [bar isKindOfClass:UITabBar.class] ? (UITabBar *)bar : nil;
    if (tabBar.selectedItem && tabBar.items) {
        NSUInteger index = [tabBar.items indexOfObjectIdenticalTo:tabBar.selectedItem];
        if (index != NSNotFound && index < controls.count) return (NSInteger)index;
    }
    for (NSUInteger i = 0; i < controls.count; i++) {
        if (NGSystemTabControlSelected(controls[i])) return (NSInteger)i;
    }
    if (NGSystemTabIsQQHost() && tabBar) {
        Class tbcCls = NGQQTabBarControllerClass();
        SEL appSel = NSSelectorFromString(@"appQQTabBarController");
        if (tbcCls && appSel && [tbcCls respondsToSelector:appSel]) {
            id tbc = ((id (*)(id, SEL))objc_msgSend)(tbcCls, appSel);
            if ([tbc isKindOfClass:UITabBarController.class] && ((UITabBarController *)tbc).tabBar == tabBar) {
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

BOOL NGActivateSystemTabControl(UIView *bar, UIView *control, NSInteger index) {
    if (!NSThread.isMainThread || NGSystemTabIsCapturing()) return NO;
    if (!bar || !control || !control.window || !bar.window || index < 0) return NO;
    if (NGSystemTabIsDouyinBar(bar) && [control isKindOfClass:NGDouyinGeneralButtonClass()]) {
        return NGDouyinActivateControl((UITabBar *)bar, control, index);
    }
    if (NGSystemTabIsQQHost() && [bar isKindOfClass:UITabBar.class] && [control isKindOfClass:NGQQButtonClass()]) {
        return NGQQActivateControl((UITabBar *)bar, control, index);
    }
    if (NGSystemTabIsCustomBar(bar)) {
        return NGCustomActivateControl(bar, control, index);
    }
    if (![bar isKindOfClass:UITabBar.class]) return NO;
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

static int I27TBResourceAnchor;

NSString *NGTabResourceBundlePath(void) {
    NSString *relative = @"Library/Application Support/iOS27Animations/LiquidGlassResources.bundle";
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    // Anchor only to this integrated image, never to 27TabBar's standalone dylib.
    Dl_info info = {0};
    if (dladdr(&I27TBResourceAnchor, &info) && info.dli_fname) {
        char resolved[PATH_MAX] = {0};
        const char *raw = realpath(info.dli_fname, resolved) ?: info.dli_fname;
        NSString *image = [NSString stringWithUTF8String:raw];
        for (NSString *suffix in @[@"/Library/MobileSubstrate/DynamicLibraries/iOS2627Anims.dylib",
                                   @"/usr/lib/TweakInject/iOS2627Anims.dylib"]) {
            if ([image hasSuffix:suffix]) {
                NSString *prefix = [image substringToIndex:image.length - suffix.length];
                [candidates addObject:[prefix stringByAppendingPathComponent:relative]];
            }
        }
        [candidates addObject:[image.stringByDeletingLastPathComponent
                               stringByAppendingPathComponent:@"LiquidGlassResources.bundle"]];
    }
    const char *(*resolveJBRoot)(const char *) = (const char *(*)(const char *))dlsym(RTLD_DEFAULT, "jbroot");
    if (resolveJBRoot) {
        const char *path = resolveJBRoot("/Library/Application Support/iOS27Animations/LiquidGlassResources.bundle");
        if (path) {
            NSString *translated = [NSString stringWithUTF8String:path];
            if (translated.length) [candidates addObject:translated];
        }
    }
    [candidates addObject:[@"/var/jb" stringByAppendingPathComponent:relative]];
    [candidates addObject:[@"/" stringByAppendingPathComponent:relative]];
    for (NSString *path in candidates) {
        if ([NSFileManager.defaultManager fileExistsAtPath:
                [path stringByAppendingPathComponent:@"default.metallib"]]) return path;
    }
    return nil;
}

static BOOL NGIsBaseBar(UIView *bar) {
    if (!pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing() || !bar) return NO;
    if ([bar isKindOfClass:UITabBar.class]) return YES;
    return NGSystemTabIsCustomBar(bar);
}

#define NG_MAX_WATCHED_BARS 16
static void *NGWatchedLayerPtrs[NG_MAX_WATCHED_BARS];
static void *NGWatchedMaskPtrs[NG_MAX_WATCHED_BARS];
static _Atomic(void *) NGWatchedLayerPtrsAtomic[NG_MAX_WATCHED_BARS];
static __weak UIView *NGWatchedBars[NG_MAX_WATCHED_BARS];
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

static UIView *NGFindWatchedBarForLayer(CALayer *layer, BOOL *outIsExact) {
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
            UIView *bar = NGWatchedBars[idx];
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

static UIView *NGFindWatchedBarForView(UIView *view, BOOL *outIsExact) {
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
        NSInteger idx = NGFindWatchedLayerIndex(cur.layer);
        if (idx >= 0) {
            UIView *bar = NGWatchedBars[idx];
            CALayer *expected = NGWatchedMasks[idx];
            if (!bar || !expected || bar != cur) {
                NGRemoveWatchedSlot((NSUInteger)idx);
                return nil;
            }
            if (outIsExact) *outIsExact = (hop == 0);
            return bar;
        }
        cur = cur.superview;
    }
    return nil;
}

void NGSystemTabWatchBarLayer(UIView *bar, CALayer *mask) {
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
    if (barCls && barCls != UITabBar.class && barCls != UIView.class) {
        NGEnsureSubclassSnapshotHooks(barCls);
    }
    for (NSUInteger i = 0; i < NGWatchedCount; ) {
        UIView *existingBar = NGWatchedBars[i];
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

void NGSystemTabUnwatchBarLayer(UIView *bar) {
    if (!pthread_main_np() || !bar || NGWatchedCount == 0) return;
    void *ptr = (__bridge void *)bar.layer;
    for (NSUInteger i = 0; i < NGWatchedCount; ) {
        UIView *existingBar = NGWatchedBars[i];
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

static UIView *NGMakeOverlaySnapshotView(UIView *bar, CGRect rect, BOOL afterUpdates) {
    UIView *overlay = [NGSystemTabsBridge overlayViewForBar:bar];
    CGRect frameInBar = [NGSystemTabsBridge overlayFrameInBar:bar];
    if (!overlay || CGRectIsEmpty(frameInBar) || CGRectIsEmpty(rect)) return nil;
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, rect.size.width, rect.size.height)];
    wrap.backgroundColor = UIColor.clearColor;
    wrap.opaque = NO;
    wrap.clipsToBounds = NO;
    wrap.userInteractionEnabled = NO;
    if (NGSystemTabIsQQHost() && NGSystemTabPreferredHostView(bar) != nil) {
        NGSystemTabNote(@"qq-snapshot-suppressed", bar);
        NGWakeBarForHost(bar, 0.65);
        return wrap;
    }
    NGInOverlaySnapshot = YES;
    CGRect shifted = CGRectOffset(frameInBar, -rect.origin.x, -rect.origin.y);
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
        if ((NGSystemTabIsDouyinBar(bar) || NGSystemTabIsCustomBar(bar)) &&
            NGSystemTabEffectiveStyle(bar, bar.traitCollection.userInterfaceStyle) == UIUserInterfaceStyleDark) {
            NGSystemTabStyleDouyinGlass(snap, YES);
        }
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
    NGRenderSearchOverlaySubtree(bar, wrap, rect, afterUpdates);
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

static void NGApplyPortalOverlay(CALayer *portalLayer, UIView *bar) {
    if (!portalLayer || !bar) return;
    if (NGSystemTabIsQQHost() && NGSystemTabPreferredHostView(bar) != nil) {
        NGClearPortalOverlay(portalLayer);
        NGSystemTabNote(@"qq-portal-suppressed", bar);
        return;
    }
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
        UIView *bar = NGFindWatchedBarForLayer(sourceLayer, &exact);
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
    UIView *bar = NGFindWatchedBarForView(sourceView, &exact);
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
        UIView *bar = NGFindWatchedBarForView(sourceView, &exact);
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
        if (NGSystemTabIsQQHost() && NGSystemTabPreferredHostView(bar) != nil) {
            NGSystemTabNote(@"qq-draw-suppressed", bar);
            return YES;
        }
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
            UIView *bar = NGWatchedBars[idx];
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
        UIView *directBar = NGFindWatchedBarForLayer(layer, &exact);
        if (directBar && [NGSystemTabsBridge hasPresentedOverlay:directBar]) {
            if (!exact) return;
            if (NGSystemTabIsQQHost() && NGSystemTabPreferredHostView(directBar) != nil) {
                NGSystemTabNote(@"qq-render-suppressed", directBar);
                return;
            }
            UIView *overlay = [NGSystemTabsBridge overlayViewForBar:directBar];
            CGRect frameInBar = [NGSystemTabsBridge overlayFrameInBar:directBar];
            if (overlay && !CGRectIsEmpty(frameInBar)) {
                NGRenderOverlayInContext(overlay, frameInBar, ctx);
                NGSystemTabNote(@"render-bar-intercepted", directBar);
                return;
            }
        }

        UIView *matchedBars[NG_MAX_WATCHED_BARS];
        UIView *matchedOverlays[NG_MAX_WATCHED_BARS];
        BOOL savedBarHidden[NG_MAX_WATCHED_BARS];
        BOOL savedOverlayHidden[NG_MAX_WATCHED_BARS];
        NSUInteger matchCount = 0;

        for (NSUInteger i = 0; i < NGWatchedCount; ) {
            UIView *bar = NGWatchedBars[i];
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
                UIView *bar = matchedBars[k];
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
    if (!cls || cls == UITabBar.class || cls == UIView.class) return;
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

static void NGWakeBarForHost(UIView *bar, double qqDuration) {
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

static void (*NGOrigTabBarTraitDidChange)(UITabBar *, SEL, UITraitCollection *);

static void NGTabBarTraitCollectionDidChange(UITabBar *bar, SEL cmd, UITraitCollection *prev) {
    if (NGSystemTabIsQQHost() && pthread_main_np()) {
        NGQQClearSkinStyleCache(NGFindQQSkinTabBar(bar), YES);
    }
    if (NGOrigTabBarTraitDidChange) NGOrigTabBarTraitDidChange(bar, cmd, prev);
    if (!pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing() || !NGIsBaseBar(bar)) return;
    BOOL appearanceChanged = NO;
    if (@available(iOS 13.0, *)) {
        appearanceChanged = [bar.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:prev];
    } else {
        appearanceChanged = (bar.traitCollection.userInterfaceStyle != prev.userInterfaceStyle);
    }
    if (appearanceChanged) {
        if (NGSystemTabIsQQHost()) {
            NGSystemTabBumpQQThemeRevision();
            NGScheduleQQThemeFollowUps(bar);
        }
        [NGSystemTabsBridge update:bar];
        if ([NGSystemTabsBridge hasPresentedOverlay:bar]) {
            NGWakeBarForHost(bar, 0.35);
        }
    }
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
    Class layerCls = objc_getClass("CALayer");
    if (!layerCls) return;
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
static void (*NGOrigQQSkinTraitDidChange)(UIView *, SEL, UITraitCollection *);
static void (*NGOrigQQSkinUpdateTitleColor)(UIView *, SEL, id, BOOL);
static void (*NGOrigQQSkinHandleBgEffect)(UIView *, SEL, BOOL);
static void (*NGOrigQQSkinChangeTabStyle)(UIView *, SEL);
static void (*NGOrigQQSkinUpdateBgNeedChange)(UIView *, SEL, BOOL);
static void (*NGOrigQQToolBarHandleTheme)(UIView *, SEL, id);
static void (*NGOrigQQSkinSetFrame)(UIView *, SEL, CGRect);
static void (*NGOrigQQSkinSetCenter)(UIView *, SEL, CGPoint);
static void (*NGOrigQQSkinSetTransform)(UIView *, SEL, CGAffineTransform);
static void (*NGOrigQQSkinSuperview)(UIView *, SEL);
static UIView *(*NGOrigQQSkinSnapshotView)(UIView *, SEL, BOOL);
static UIView *(*NGOrigQQSkinSnapshotViewZeroArg)(UIView *, SEL);
static UIView *(*NGOrigQQSkinPrivateSnapshotView)(UIView *, SEL, BOOL);
static UIView *(*NGOrigQQSkinResizableSnapshotView)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets);
static UIView *(*NGOrigQQSkinPrivateResizableSnapshotView)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets);
static UIView *(*NGOrigQQSkinLegacyResizableSnapshotView)(UIView *, SEL, CGRect, UIEdgeInsets);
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
static UIViewController *(*NGOrigQQNavPopAnimated)(UINavigationController *, SEL, BOOL);
static NSArray<UIViewController *> *(*NGOrigQQNavPopToRootAnimated)(UINavigationController *, SEL, BOOL);
static NSArray<UIViewController *> *(*NGOrigQQNavPopToVCAnimated)(UINavigationController *, SEL, UIViewController *, BOOL);
static void (*NGOrigQQNavDidPop)(UINavigationController *, SEL);
static void (*NGOrigQQNavBeginInteractive)(UINavigationController *, SEL);
static void (*NGOrigQQNavDismissDidEnd)(UINavigationController *, SEL, BOOL, BOOL);

static BOOL NGQQUpdateQueued;

static void NGQQScheduleBarUpdate(UITabBar *bar, BOOL wake) {
    if (!I27TBIsEnabled() || !bar || NGSystemTabIsCapturing()) return;
    if (wake && pthread_main_np() && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakeTransition:bar duration:0.65];
    }
    if (NGQQUpdateQueued) return;
    NGQQUpdateQueued = YES;
    __weak UITabBar *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        NGQQUpdateQueued = NO;
        UITabBar *strongBar = weakBar;
        if (!I27TBIsEnabled() || !strongBar || NGSystemTabIsCapturing()) return;
        [NGSystemTabsBridge update:strongBar];
        if ([NGSystemTabsBridge hasPresentedOverlay:strongBar]) {
            [NGSystemTabsBridge wakeTransition:strongBar duration:wake ? 0.45 : 0.15];
        }
    });
}

static UIView *NGQQSkinHit(UIView *skin, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && I27TBIsEnabled() && !NGSystemTabIsCapturing()) {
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
        if (bar) {
            NGQQMaskSecondarySkin(skin, bar);
            NGQQScheduleBarUpdate(bar, NO);
        }
    }
}

static void NGQQSkinSetFrame(UIView *skin, SEL cmd, CGRect frame) {
    BOOL changed = !CGRectEqualToRect(skin.frame, frame);
    NGOrigQQSkinSetFrame(skin, cmd, frame);
    if ((changed || skin.layer.animationKeys.count > 0) && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            NGQQMaskSecondarySkin(skin, bar);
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
            NGQQMaskSecondarySkin(skin, bar);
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
            NGQQMaskSecondarySkin(skin, bar);
            [NGSystemTabsBridge wakeTransition:bar duration:0.65];
        }
    }
}

static void NGQQSkinSuperview(UIView *skin, SEL cmd) {
    NGOrigQQSkinSuperview(skin, cmd);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) {
            NGQQMaskSecondarySkin(skin, bar);
            NGQQScheduleBarUpdate(bar, YES);
        }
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

static UIView *NGQQSkinSnapshotViewZeroArg(UIView *skin, SEL cmd) {
    if (!NGInOverlaySnapshot && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:skin.bounds toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = NGMakeOverlaySnapshotView(bar, rectInBar, NO);
            if (wrap) return wrap;
        }
    }
    return NGOrigQQSkinSnapshotViewZeroArg(skin, cmd);
}

static UIView *NGQQSkinPrivateSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates) {
    if (!NGInOverlaySnapshot && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:skin.bounds toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = NGMakeOverlaySnapshotView(bar, rectInBar, afterUpdates);
            if (wrap) return wrap;
        }
    }
    return NGOrigQQSkinPrivateSnapshotView(skin, cmd, afterUpdates);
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

static UIView *NGQQSkinPrivateResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets) {
    if (!NGInOverlaySnapshot && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:rect toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = NGMakeOverlaySnapshotView(bar, rectInBar, afterUpdates);
            if (wrap) return wrap;
        }
    }
    return NGOrigQQSkinPrivateResizableSnapshotView(skin, cmd, rect, afterUpdates, capInsets);
}

static UIView *NGQQSkinLegacyResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, UIEdgeInsets capInsets) {
    if (!NGInOverlaySnapshot && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:rect toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = NGMakeOverlaySnapshotView(bar, rectInBar, NO);
            if (wrap) return wrap;
        }
    }
    return NGOrigQQSkinLegacyResizableSnapshotView(skin, cmd, rect, capInsets);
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
        if (bar) {
            NGQQMaskSecondarySkin(skin, bar);
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQSkinSetAlpha(UIView *skin, SEL cmd, CGFloat alpha) {
    BOOL changed = fabs(skin.alpha - alpha) > 0.001;
    NGOrigQQSkinSetAlpha(skin, cmd, alpha);
    if (changed && pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) {
            NGQQMaskSecondarySkin(skin, bar);
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGScheduleQQThemeFollowUps(UITabBar *bar) {
    if (!pthread_main_np() || !NGSystemTabIsQQHost() || !bar || !I27TBIsEnabled()) return;
    NSUInteger gen = ++NGQQThemeFollowUpGen;
    __weak UITabBar *weakBar = bar;
    static const double kDelays[] = {0.05, 0.25, 0.60};
    for (size_t i = 0; i < sizeof(kDelays) / sizeof(kDelays[0]); ++i) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kDelays[i] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (gen != NGQQThemeFollowUpGen) return;
            UITabBar *strongBar = weakBar;
            if (!I27TBIsEnabled() || !strongBar || NGSystemTabIsCapturing()) return;
            NGSystemTabBumpQQThemeRevision();
            [NGSystemTabsBridge update:strongBar];
            if ([NGSystemTabsBridge hasPresentedOverlay:strongBar]) {
                [NGSystemTabsBridge wakeTransition:strongBar duration:0.35];
            }
        });
    }
}

static void NGQQSkinRefreshIcon(UIView *skin, SEL cmd, BOOL flag, BOOL fontChange) {
    NGOrigQQSkinRefreshIcon(skin, cmd, flag, fontChange);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        NGSystemTabBumpQQThemeRevision();
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) {
            [NGSystemTabsBridge update:bar];
            NGScheduleQQThemeFollowUps(bar);
        }
    }
}

static void NGQQSkinChangeStyle(UIView *skin, SEL cmd, BOOL isDark, id item) {
    NGOrigQQSkinChangeStyle(skin, cmd, isDark, item);
    if (pthread_main_np()) {
        objc_setAssociatedObject(skin, &NGQQSkinDarkStyleAssocKey, @(isDark), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NGSystemTabBumpQQThemeRevision();
        if (!NGSystemTabIsCapturing()) {
            UITabBar *bar = NGFindQQBarForSkin(skin);
            if (bar) {
                [NGSystemTabsBridge update:bar];
                NGQQScheduleBarUpdate(bar, YES);
            }
        }
    }
}

static void NGQQSkinNotifyRefresh(UIView *skin, SEL cmd) {
    BOOL isTheme = (cmd == NSSelectorFromString(@"handleThemeChangeNotification"));
    if (isTheme && pthread_main_np()) {
        NGQQClearSkinStyleCache(skin, YES);
    }
    if (isTheme) {
        if (NGOrigQQSkinNotifyTheme) NGOrigQQSkinNotifyTheme(skin, cmd);
    } else if (NGOrigQQSkinNotifyRefresh) {
        NGOrigQQSkinNotifyRefresh(skin, cmd);
    }
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        NGSystemTabBumpQQThemeRevision();
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) {
            [NGSystemTabsBridge update:bar];
            NGScheduleQQThemeFollowUps(bar);
        }
    }
}

static void NGQQSkinTraitCollectionDidChange(UIView *skin, SEL cmd, UITraitCollection *prev) {
    if (pthread_main_np()) {
        NGQQClearSkinStyleCache(skin, YES);
    }
    if (NGOrigQQSkinTraitDidChange) NGOrigQQSkinTraitDidChange(skin, cmd, prev);
    if (!pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing()) return;
    BOOL appearanceChanged = NO;
    if (@available(iOS 13.0, *)) {
        appearanceChanged = [skin.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:prev];
    } else {
        appearanceChanged = (skin.traitCollection.userInterfaceStyle != prev.userInterfaceStyle);
    }
    if (appearanceChanged) {
        NGSystemTabBumpQQThemeRevision();
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) {
            [NGSystemTabsBridge update:bar];
            NGScheduleQQThemeFollowUps(bar);
        }
    }
}

static void NGQQSkinUpdateTitleColor(UIView *skin, SEL cmd, id button, BOOL isDarkTabBar) {
    if (NGOrigQQSkinUpdateTitleColor) NGOrigQQSkinUpdateTitleColor(skin, cmd, button, isDarkTabBar);
    if (pthread_main_np()) {
        NSNumber *prev = objc_getAssociatedObject(skin, &NGQQSkinTitleDarkAssocKey);
        objc_setAssociatedObject(skin, &NGQQSkinTitleDarkAssocKey, @(isDarkTabBar), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (prev == nil || prev.boolValue != isDarkTabBar) {
            NGSystemTabBumpQQThemeRevision();
            if (!NGSystemTabIsCapturing()) {
                UITabBar *bar = NGFindQQBarForSkin(skin);
                if (bar) NGQQScheduleBarUpdate(bar, YES);
            }
        }
    }
}

static void NGQQSkinHandleBgEffect(UIView *skin, SEL cmd, BOOL isDark) {
    if (NGOrigQQSkinHandleBgEffect) NGOrigQQSkinHandleBgEffect(skin, cmd, isDark);
    if (pthread_main_np()) {
        NSNumber *prev = objc_getAssociatedObject(skin, &NGQQSkinEffectDarkAssocKey);
        objc_setAssociatedObject(skin, &NGQQSkinEffectDarkAssocKey, @(isDark), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (prev == nil || prev.boolValue != isDark) {
            NGSystemTabBumpQQThemeRevision();
            if (!NGSystemTabIsCapturing()) {
                UITabBar *bar = NGFindQQBarForSkin(skin);
                if (bar) NGQQScheduleBarUpdate(bar, YES);
            }
        }
    }
}

static void NGQQSkinChangeTabStyle(UIView *skin, SEL cmd) {
    if (pthread_main_np()) {
        NGQQClearSkinStyleCache(skin, NO);
    }
    if (NGOrigQQSkinChangeTabStyle) NGOrigQQSkinChangeTabStyle(skin, cmd);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        NGSystemTabBumpQQThemeRevision();
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) {
            [NGSystemTabsBridge update:bar];
            NGScheduleQQThemeFollowUps(bar);
        }
    }
}

static void NGQQSkinUpdateBgNeedChange(UIView *skin, SEL cmd, BOOL need) {
    if (NGOrigQQSkinUpdateBgNeedChange) NGOrigQQSkinUpdateBgNeedChange(skin, cmd, need);
    if (need && pthread_main_np() && !NGSystemTabIsCapturing()) {
        NGSystemTabBumpQQThemeRevision();
        UITabBar *bar = NGFindQQBarForSkin(skin);
        if (bar) NGQQScheduleBarUpdate(bar, YES);
    }
}

static void NGQQToolBarHandleThemeChanged(UIView *root, SEL cmd, id note) {
    UITabBar *preBar = pthread_main_np() ? NGFindQQBarForView(root) : nil;
    if (preBar) {
        NGQQClearSkinStyleCache(NGFindQQSkinTabBar(preBar), YES);
    }
    if (NGOrigQQToolBarHandleTheme) NGOrigQQToolBarHandleTheme(root, cmd, note);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        NGSystemTabBumpQQThemeRevision();
        UITabBar *bar = preBar ?: NGFindQQBarForView(root);
        if (bar) {
            [NGSystemTabsBridge update:bar];
            NGScheduleQQThemeFollowUps(bar);
        }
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
                NGSystemTabSyncSecondaryMask(bar, YES);
                NGQQSuppressTransitionBars(bar);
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
                NGSystemTabSyncSecondaryMask(bar, YES);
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
                NGSystemTabSyncSecondaryMask(bar, YES);
                NGQQSuppressTransitionBars(bar);
                [NGSystemTabsBridge wakeTransition:bar duration:0.85];
            }
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void NGQQNavWillPopArg(UINavigationController *nav, SEL cmd, id vc) {
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *preBar = NGFindQQBarForNav(nav);
        if (preBar && [NGSystemTabsBridge hasPresentedOverlay:preBar]) {
            NGSystemTabSyncSecondaryMask(preBar, YES);
        }
    }
    if (cmd == NSSelectorFromString(@"willPopToRootViewController:")) {
        if (NGOrigQQNavWillPopToRoot) NGOrigQQNavWillPopToRoot(nav, cmd, vc);
    } else if (NGOrigQQNavWillPop) {
        NGOrigQQNavWillPop(nav, cmd, vc);
    }
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindQQBarForNav(nav);
        if (bar) {
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) {
                NGSystemTabSyncSecondaryMask(bar, YES);
                NGQQSuppressTransitionBars(bar);
                [NGSystemTabsBridge wakeTransition:bar duration:0.85];
            }
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
}

static UIViewController *NGQQNavPopAnimated(UINavigationController *nav, SEL cmd, BOOL animated) {
    UITabBar *preBar = (pthread_main_np() && !NGSystemTabIsCapturing()) ? NGFindQQBarForNav(nav) : nil;
    if (preBar && [NGSystemTabsBridge hasPresentedOverlay:preBar]) {
        NGSystemTabSyncSecondaryMask(preBar, YES);
    }
    UIViewController *popped = NGOrigQQNavPopAnimated(nav, cmd, animated);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = preBar ?: NGFindQQBarForNav(nav);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            NGSystemTabSyncSecondaryMask(bar, YES);
            NGQQSuppressTransitionBars(bar);
            [NGSystemTabsBridge wakeTransition:bar duration:animated ? 0.85 : 0.30];
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
    return popped;
}

static NSArray<UIViewController *> *NGQQNavPopToRootAnimated(UINavigationController *nav, SEL cmd, BOOL animated) {
    UITabBar *preBar = (pthread_main_np() && !NGSystemTabIsCapturing()) ? NGFindQQBarForNav(nav) : nil;
    if (preBar && [NGSystemTabsBridge hasPresentedOverlay:preBar]) {
        NGSystemTabSyncSecondaryMask(preBar, YES);
    }
    NSArray<UIViewController *> *popped = NGOrigQQNavPopToRootAnimated(nav, cmd, animated);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = preBar ?: NGFindQQBarForNav(nav);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            NGSystemTabSyncSecondaryMask(bar, YES);
            NGQQSuppressTransitionBars(bar);
            [NGSystemTabsBridge wakeTransition:bar duration:animated ? 0.85 : 0.30];
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
    return popped;
}

static NSArray<UIViewController *> *NGQQNavPopToVCAnimated(UINavigationController *nav, SEL cmd, UIViewController *vc, BOOL animated) {
    UITabBar *preBar = (pthread_main_np() && !NGSystemTabIsCapturing()) ? NGFindQQBarForNav(nav) : nil;
    if (preBar && [NGSystemTabsBridge hasPresentedOverlay:preBar]) {
        NGSystemTabSyncSecondaryMask(preBar, YES);
    }
    NSArray<UIViewController *> *popped = NGOrigQQNavPopToVCAnimated(nav, cmd, vc, animated);
    if (pthread_main_np() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = preBar ?: NGFindQQBarForNav(nav);
        if (bar && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
            NGSystemTabSyncSecondaryMask(bar, YES);
            NGQQSuppressTransitionBars(bar);
            [NGSystemTabsBridge wakeTransition:bar duration:animated ? 0.85 : 0.30];
            NGQQScheduleBarUpdate(bar, YES);
        }
    }
    return popped;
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
        if (!NGOrigQQSkinSnapshotViewZeroArg) {
            SEL sel = NSSelectorFromString(@"snapshotView");
            Method m = sel ? class_getInstanceMethod(skinCls, sel) : NULL;
            if (m && method_getNumberOfArguments(m) == 2) {
                char ret[8] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                if (ret[0] == '@') {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinSnapshotViewZeroArg) {
                        NGOrigQQSkinSnapshotViewZeroArg = (UIView *(*)(UIView *, SEL))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)NGQQSkinSnapshotViewZeroArg, method_getTypeEncoding(m))) {
                            NGOrigQQSkinSnapshotViewZeroArg = (UIView *(*)(UIView *, SEL))method_setImplementation(m, (IMP)NGQQSkinSnapshotViewZeroArg);
                        }
                    }
                }
            }
        }
        if (!NGOrigQQSkinPrivateSnapshotView) {
            SEL sel = NSSelectorFromString(@"_snapshotViewAfterScreenUpdates:");
            Method m = sel ? class_getInstanceMethod(skinCls, sel) : NULL;
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, a0[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                if (ret[0] == '@' && strcmp(a0, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinPrivateSnapshotView) {
                        NGOrigQQSkinPrivateSnapshotView = (UIView *(*)(UIView *, SEL, BOOL))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)NGQQSkinPrivateSnapshotView, method_getTypeEncoding(m))) {
                            NGOrigQQSkinPrivateSnapshotView = (UIView *(*)(UIView *, SEL, BOOL))method_setImplementation(m, (IMP)NGQQSkinPrivateSnapshotView);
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
        if (!NGOrigQQSkinPrivateResizableSnapshotView) {
            SEL sel = NSSelectorFromString(@"_resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:");
            Method m = sel ? class_getInstanceMethod(skinCls, sel) : NULL;
            if (m && method_getNumberOfArguments(m) == 5) {
                char ret[8] = {0}, a0[64] = {0}, a1[16] = {0}, a2[64] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                method_getArgumentType(m, 4, a2, sizeof(a2));
                if (ret[0] == '@' && strcmp(a0, @encode(CGRect)) == 0 &&
                    strcmp(a1, @encode(BOOL)) == 0 && strcmp(a2, @encode(UIEdgeInsets)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinPrivateResizableSnapshotView) {
                        NGOrigQQSkinPrivateResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)NGQQSkinPrivateResizableSnapshotView, method_getTypeEncoding(m))) {
                            NGOrigQQSkinPrivateResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets))method_setImplementation(m, (IMP)NGQQSkinPrivateResizableSnapshotView);
                        }
                    }
                }
            }
        }
        if (!NGOrigQQSkinLegacyResizableSnapshotView) {
            SEL sel = NSSelectorFromString(@"resizableSnapshotFromRect:withCapInsets:");
            Method m = sel ? class_getInstanceMethod(skinCls, sel) : NULL;
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[64] = {0}, a1[64] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == '@' && strcmp(a0, @encode(CGRect)) == 0 && strcmp(a1, @encode(UIEdgeInsets)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinLegacyResizableSnapshotView) {
                        NGOrigQQSkinLegacyResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, UIEdgeInsets))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)NGQQSkinLegacyResizableSnapshotView, method_getTypeEncoding(m))) {
                            NGOrigQQSkinLegacyResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, UIEdgeInsets))method_setImplementation(m, (IMP)NGQQSkinLegacyResizableSnapshotView);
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
        NGInstall(skinCls, @selector(traitCollectionDidChange:), (IMP)NGQQSkinTraitCollectionDidChange, (IMP *)&NGOrigQQSkinTraitDidChange, 3);
        SEL titleColSel = NSSelectorFromString(@"updateTitleColorWithButton:isDarkTabBar:");
        if (titleColSel && !NGOrigQQSkinUpdateTitleColor) {
            Method m = class_getInstanceMethod(skinCls, titleColSel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && a0[0] == '@' && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQSkinUpdateTitleColor) {
                        NGOrigQQSkinUpdateTitleColor = (void (*)(UIView *, SEL, id, BOOL))orig;
                        if (!class_addMethod(skinCls, titleColSel, (IMP)NGQQSkinUpdateTitleColor, method_getTypeEncoding(m))) {
                            NGOrigQQSkinUpdateTitleColor = (void (*)(UIView *, SEL, id, BOOL))method_setImplementation(m, (IMP)NGQQSkinUpdateTitleColor);
                        }
                    }
                }
            }
        }
        SEL bgEffSel = NSSelectorFromString(@"handleBgEffectViewWhileChangeTabStyle:");
        if (bgEffSel) NGInstallArg(skinCls, bgEffSel, (IMP)NGQQSkinHandleBgEffect, (IMP *)&NGOrigQQSkinHandleBgEffect, @encode(BOOL));
        SEL chStyleSel = NSSelectorFromString(@"changeTabStyle");
        if (chStyleSel) NGInstall(skinCls, chStyleSel, (IMP)NGQQSkinChangeTabStyle, (IMP *)&NGOrigQQSkinChangeTabStyle, 2);
        SEL updBgSel = NSSelectorFromString(@"updateBackgroundViewNeedChangeStyle:");
        if (updBgSel) NGInstallArg(skinCls, updBgSel, (IMP)NGQQSkinUpdateBgNeedChange, (IMP *)&NGOrigQQSkinUpdateBgNeedChange, @encode(BOOL));
    }

    Class rootCls = NGQQToolBarRootViewClass();
    if (rootCls) {
        SEL themeChangedSel = NSSelectorFromString(@"handleQQThemeChangedNotification:");
        if (themeChangedSel) NGInstall(rootCls, themeChangedSel, (IMP)NGQQToolBarHandleThemeChanged, (IMP *)&NGOrigQQToolBarHandleTheme, 3);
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
        if (!NGOrigQQNavPopAnimated) {
            SEL sel = @selector(popViewControllerAnimated:);
            Method m = class_getInstanceMethod(navCls, sel);
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, a0[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                if (ret[0] == '@' && strcmp(a0, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQNavPopAnimated) {
                        NGOrigQQNavPopAnimated = (UIViewController *(*)(UINavigationController *, SEL, BOOL))orig;
                        if (!class_addMethod(navCls, sel, (IMP)NGQQNavPopAnimated, method_getTypeEncoding(m))) {
                            NGOrigQQNavPopAnimated = (UIViewController *(*)(UINavigationController *, SEL, BOOL))method_setImplementation(m, (IMP)NGQQNavPopAnimated);
                        }
                    }
                }
            }
        }
        if (!NGOrigQQNavPopToRootAnimated) {
            SEL sel = @selector(popToRootViewControllerAnimated:);
            Method m = class_getInstanceMethod(navCls, sel);
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, a0[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                if (ret[0] == '@' && strcmp(a0, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQNavPopToRootAnimated) {
                        NGOrigQQNavPopToRootAnimated = (NSArray<UIViewController *> *(*)(UINavigationController *, SEL, BOOL))orig;
                        if (!class_addMethod(navCls, sel, (IMP)NGQQNavPopToRootAnimated, method_getTypeEncoding(m))) {
                            NGOrigQQNavPopToRootAnimated = (NSArray<UIViewController *> *(*)(UINavigationController *, SEL, BOOL))method_setImplementation(m, (IMP)NGQQNavPopToRootAnimated);
                        }
                    }
                }
            }
        }
        if (!NGOrigQQNavPopToVCAnimated) {
            SEL sel = @selector(popToViewController:animated:);
            Method m = class_getInstanceMethod(navCls, sel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == '@' && a0[0] == '@' && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)NGQQNavPopToVCAnimated) {
                        NGOrigQQNavPopToVCAnimated = (NSArray<UIViewController *> *(*)(UINavigationController *, SEL, UIViewController *, BOOL))orig;
                        if (!class_addMethod(navCls, sel, (IMP)NGQQNavPopToVCAnimated, method_getTypeEncoding(m))) {
                            NGOrigQQNavPopToVCAnimated = (NSArray<UIViewController *> *(*)(UINavigationController *, SEL, UIViewController *, BOOL))method_setImplementation(m, (IMP)NGQQNavPopToVCAnimated);
                        }
                    }
                }
            }
        }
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

static BOOL NGIsSearchLabelString(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return NO;
    NSString *trimmed = [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    if (trimmed.length == 0 || trimmed.length > 16) return NO;
    return [trimmed isEqualToString:@"搜索"] ||
           [trimmed isEqualToString:@"搜尋"] ||
           [trimmed isEqualToString:@"search"] ||
           [trimmed isEqualToString:@"検索"] ||
           [trimmed isEqualToString:@"검색"] ||
           [trimmed isEqualToString:@"查找"];
}

static BOOL NGImageLooksLikeSearch(UIImage *image) {
    if (!image) return NO;
    SEL assetSel = NSSelectorFromString(@"imageAsset");
    if (assetSel && [image respondsToSelector:assetSel]) {
        id asset = ((id (*)(id, SEL))objc_msgSend)(image, assetSel);
        SEL nameSel = NSSelectorFromString(@"assetName");
        if (asset && nameSel && [asset respondsToSelector:nameSel]) {
            id nameObj = ((id (*)(id, SEL))objc_msgSend)(asset, nameSel);
            if ([nameObj isKindOfClass:NSString.class]) {
                NSString *lower = [(NSString *)nameObj lowercaseString];
                if ([lower containsString:@"magnifyingglass"] ||
                    [lower isEqualToString:@"search"] ||
                    [lower isEqualToString:@"tab_search"] ||
                    [lower isEqualToString:@"tabbar_search"] ||
                    [lower isEqualToString:@"icon_search"] ||
                    [lower hasSuffix:@"_search"] ||
                    [lower hasSuffix:@".search"]) {
                    return YES;
                }
            }
        }
    }
    return NO;
}

BOOL NGSystemTabItemIsSearch(UITabBarItem *item, UIView *control, NSString * _Nullable title) {
    if (!item) return NO;
    SEL isSysSel = NSSelectorFromString(@"isSystemItem");
    SEL sysSel = NSSelectorFromString(@"systemItem");
    if (isSysSel && sysSel && [item respondsToSelector:isSysSel] && [item respondsToSelector:sysSel]) {
        BOOL isSys = ((BOOL (*)(id, SEL))objc_msgSend)(item, isSysSel);
        if (isSys) {
            UITabBarSystemItem sysItem = ((UITabBarSystemItem (*)(id, SEL))objc_msgSend)(item, sysSel);
            if (sysItem == UITabBarSystemItemSearch) return YES;
        }
    }
    if (NGIsSearchLabelString(title) ||
        NGIsSearchLabelString(item.title) ||
        NGIsSearchLabelString(item.accessibilityLabel) ||
        NGIsSearchLabelString(control.accessibilityLabel)) {
        return YES;
    }
    if (NGImageLooksLikeSearch(item.image) || NGImageLooksLikeSearch(item.selectedImage)) {
        return YES;
    }
    return NO;
}

static CGFloat NGSearchRimCoverage(CGFloat distance, CGFloat normalX, CGFloat normalY) {
    CGFloat major = fmax(fabs(normalX), fabs(normalY));
    CGFloat minor = fmin(fabs(normalX), fabs(normalY));
    CGFloat outer = (major + minor) * 0.5;
    CGFloat offset = fabs(distance);
    if (offset >= outer) return distance < 0.0 ? 1.0 : 0.0;
    if (offset <= (major - minor) * 0.5 || minor < 0.0001) {
        return fmin(fmax(0.5 - distance / fmax(major, 0.0001), 0.0), 1.0);
    }
    CGFloat tail = outer - offset;
    CGFloat area = (tail * tail) / (2.0 * major * minor);
    return distance < 0.0 ? (1.0 - area) : area;
}

static CGFloat NGSearchGlowSample(const CGFloat *values, NSUInteger count, CGFloat depth) {
    CGFloat position = depth - 0.5;
    if (position >= (CGFloat)(count - 1)) return 0.0;
    if (position <= 0.0) return values[0];
    NSUInteger idx = (NSUInteger)position;
    CGFloat frac = position - (CGFloat)idx;
    return values[idx] + (values[idx + 1] - values[idx]) * frac;
}

static NSArray *NGSearchCircleEdgeImages(CGSize size, CGFloat scale, BOOL isDark) {
    static NSCache<NSString *, NSArray *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 8;
    });
    CGFloat s = (isfinite(scale) && scale > 0.0) ? scale : 2.0;
    int width = (int)llround((size.width + 2.0) * s);
    int height = (int)llround((size.height + 2.0) * s);
    if (width <= 0 || height <= 0 || width > 512 || height > 512) return @[];
    NSString *key = [NSString stringWithFormat:@"%dx%d@%.2f_%d", width, height, (double)s, isDark ? 1 : 0];
    NSArray *cached = [cache objectForKey:key];
    if (cached) return cached;

    static const CGFloat darkGlow[17] = {53, 38, 25, 10, 8, 7, 6, 5, 4, 4, 3, 3, 2, 2, 2, 1, 1};
    static const CGFloat lightGlow[10] = {43, 30, 17, 6, 4, 3, 2, 2, 1, 1};
    const CGFloat *profile = isDark ? darkGlow : lightGlow;
    NSUInteger profileCount = isDark ? 17 : 10;

    size_t bytesLen = (size_t)width * (size_t)height * 4;
    uint8_t *shade = calloc(1, bytesLen);
    uint8_t *glow = calloc(1, bytesLen);
    if (!shade || !glow) {
        free(shade);
        free(glow);
        return @[];
    }
    const CGFloat bodyInset = 2.0 / 3.0;
    CGFloat bodyW = fmax(size.width - 2.0 * bodyInset, 1.0);
    CGFloat bodyH = fmax(size.height - 2.0 * bodyInset, 1.0);
    CGFloat radius = fmin(bodyW, bodyH) * s * 0.5;
    CGFloat centerX = (1.0 + size.width * 0.5) * s;
    CGFloat centerY = (1.0 + size.height * 0.5) * s;
    CGFloat straight = fmax(bodyW * s * 0.5 - radius, 0.0);

    for (int y = 0; y < height; ++y) {
        CGFloat dy = (CGFloat)y + 0.5 - centerY;
        CGFloat qy = fabs(dy);
        for (int x = 0; x < width; ++x) {
            CGFloat dx = (CGFloat)x + 0.5 - centerX;
            CGFloat qx = fabs(dx) - straight;
            CGFloat nx = 0.0;
            CGFloat ny = dy < 0.0 ? -1.0 : 1.0;
            CGFloat dist = 0.0;
            if (qx > 0.0) {
                CGFloat len = fmax(hypot(qx, qy), 0.0001);
                dist = len - radius;
                nx = qx / len;
                ny = (dy < 0.0 ? -1.0 : 1.0) * (qy / len);
            } else {
                dist = qy - radius;
            }
            CGFloat nx2 = nx * nx;
            CGFloat ny2 = ny * ny;
            CGFloat side = nx2 * nx2 * nx2;
            CGFloat vertical = pow(ny2, 0.8);
            CGFloat inside = NGSearchRimCoverage(dist, nx, ny);
            CGFloat near = NGSearchRimCoverage(dist - 1.0, nx, ny);
            CGFloat far = NGSearchRimCoverage(dist - 2.0, nx, ny);
            CGFloat shadeAlpha = (near - inside) * (isDark ? 0.70 * side : (0.12 + 0.23 * side))
                + (far - near) * (isDark ? 0.34 * side : (0.06 + 0.11 * side));
            CGFloat glowLevel = 0.0;
            if (inside > 0.0) {
                CGFloat depth = fmax(-dist, 0.0);
                glowLevel = NGSearchGlowSample(profile, profileCount, depth) * vertical * inside;
                if (ny < 0.0) {
                    CGFloat u = (depth - 33.0) / 18.0;
                    shadeAlpha += 0.016 * exp(-(u * u)) * ny2 * inside;
                }
                CGFloat v = depth / 35.0;
                shadeAlpha += 0.021 * exp(-(v * v)) * nx2 * inside;
            }
            size_t off = ((size_t)y * (size_t)width + (size_t)x) * 4;
            uint8_t sb = (uint8_t)(fmin(fmax(shadeAlpha, 0.0), 1.0) * 255.0);
            shade[off + 3] = sb;
            uint8_t gb = (uint8_t)fmin(fmax(glowLevel, 0.0), 255.0);
            glow[off] = gb;
            glow[off + 1] = gb;
            glow[off + 2] = gb;
            glow[off + 3] = gb;
        }
    }

    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGBitmapInfo bi = (CGBitmapInfo)kCGBitmapByteOrder32Little | (CGBitmapInfo)kCGImageAlphaPremultipliedFirst;
    CGContextRef sc = space ? CGBitmapContextCreate(shade, (size_t)width, (size_t)height, 8, (size_t)width * 4, space, bi) : NULL;
    CGContextRef gc = space ? CGBitmapContextCreate(glow, (size_t)width, (size_t)height, 8, (size_t)width * 4, space, bi) : NULL;
    CGImageRef shadeImg = sc ? CGBitmapContextCreateImage(sc) : NULL;
    CGImageRef glowImg = gc ? CGBitmapContextCreateImage(gc) : NULL;
    if (sc) CGContextRelease(sc);
    if (gc) CGContextRelease(gc);
    if (space) CGColorSpaceRelease(space);
    free(shade);
    free(glow);

    NSMutableArray *pair = [NSMutableArray arrayWithCapacity:2];
    if (shadeImg) {
        [pair addObject:(__bridge id)shadeImg];
        CGImageRelease(shadeImg);
    } else {
        [pair addObject:NSNull.null];
    }
    if (glowImg) {
        [pair addObject:(__bridge id)glowImg];
        CGImageRelease(glowImg);
    } else {
        [pair addObject:NSNull.null];
    }
    [cache setObject:pair forKey:key];
    return pair;
}

@interface NGSystemTabSearchButton : UIView
@property (nonatomic, copy, nullable) void (^onTap)(void);
@property (nonatomic, strong) UIView *contentContainer;
@property (nonatomic, strong) CALayer *shadowLayer;
@property (nonatomic, strong) UIVisualEffectView *platterView;
@property (nonatomic, strong) CALayer *edgeShadeLayer;
@property (nonatomic, strong) CALayer *edgeGlowLayer;
@property (nonatomic, strong) UIView *selectionDisc;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *fallbackLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UIView *redDotView;
@property (nonatomic) BOOL ngSelected;
@property (nonatomic) BOOL ngEnabled;
@property (nonatomic) BOOL ngDark;
@property (nonatomic) BOOL ngPressed;
@property (nonatomic, copy) NSString *lastEdgeKey;
@property (nonatomic, strong, nullable) UIImage *normalIcon;
@property (nonatomic, strong, nullable) UIImage *selectedIcon;
@property (nonatomic, strong) UIColor *selectedTint;
@property (nonatomic, strong) UIColor *unselectedTint;
- (UIView * _Nullable)ngMakeLiveSnapshotView;
@end

@implementation NGSystemTabSearchButton

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.clipsToBounds = NO;
        self.autoresizingMask = UIViewAutoresizingNone;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        _ngEnabled = YES;
        _selectedTint = UIColor.systemBlueColor;
        _unselectedTint = UIColor.secondaryLabelColor;

        _contentContainer = [[UIView alloc] initWithFrame:self.bounds];
        _contentContainer.backgroundColor = UIColor.clearColor;
        _contentContainer.opaque = NO;
        _contentContainer.clipsToBounds = NO;
        _contentContainer.userInteractionEnabled = NO;
        [self addSubview:_contentContainer];

        _shadowLayer = [CALayer layer];
        _shadowLayer.backgroundColor = UIColor.clearColor.CGColor;
        _shadowLayer.shadowColor = UIColor.blackColor.CGColor;
        _shadowLayer.shadowOffset = CGSizeMake(0.0, 4.0);
        _shadowLayer.shadowRadius = 10.0;
        _shadowLayer.shadowOpacity = 0.12f;
        [_contentContainer.layer addSublayer:_shadowLayer];

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialLight];
        _platterView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _platterView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        _platterView.userInteractionEnabled = NO;
        _platterView.clipsToBounds = YES;
        [_contentContainer addSubview:_platterView];

        _edgeShadeLayer = [CALayer layer];
        _edgeShadeLayer.allowsEdgeAntialiasing = YES;
        [_contentContainer.layer addSublayer:_edgeShadeLayer];

        _edgeGlowLayer = [CALayer layer];
        _edgeGlowLayer.allowsEdgeAntialiasing = YES;
        _edgeGlowLayer.compositingFilter = @"plusL";
        [_contentContainer.layer addSublayer:_edgeGlowLayer];

        _selectionDisc = [[UIView alloc] initWithFrame:CGRectZero];
        _selectionDisc.userInteractionEnabled = NO;
        _selectionDisc.layer.cornerCurve = kCACornerCurveContinuous;
        _selectionDisc.hidden = YES;
        [_contentContainer addSubview:_selectionDisc];

        _iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.userInteractionEnabled = NO;
        [_contentContainer addSubview:_iconView];

        _fallbackLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _fallbackLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightMedium];
        _fallbackLabel.textAlignment = NSTextAlignmentCenter;
        _fallbackLabel.userInteractionEnabled = NO;
        _fallbackLabel.hidden = YES;
        [_contentContainer addSubview:_fallbackLabel];

        _badgeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _badgeLabel.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
        _badgeLabel.textColor = UIColor.whiteColor;
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.backgroundColor = UIColor.systemRedColor;
        _badgeLabel.clipsToBounds = YES;
        _badgeLabel.userInteractionEnabled = NO;
        _badgeLabel.hidden = YES;
        [_contentContainer addSubview:_badgeLabel];

        _redDotView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8.0, 8.0)];
        _redDotView.backgroundColor = UIColor.systemRedColor;
        _redDotView.layer.cornerRadius = 4.0;
        _redDotView.userInteractionEnabled = NO;
        _redDotView.hidden = YES;
        [_contentContainer addSubview:_redDotView];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    if (CGRectIsEmpty(bounds)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _contentContainer.bounds = bounds;
    _contentContainer.center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));

    const CGFloat bodyInset = 2.0 / 3.0;
    CGRect bodyFrame = CGRectInset(bounds, bodyInset, bodyInset);
    CGFloat bodyRadius = MIN(bodyFrame.size.width, bodyFrame.size.height) * 0.5;
    _platterView.frame = bodyFrame;
    _platterView.layer.cornerRadius = bodyRadius;
    _platterView.layer.cornerCurve = kCACornerCurveContinuous;

    _shadowLayer.frame = bounds;
    CGPathRef circlePath = CGPathCreateWithRoundedRect(bodyFrame, bodyRadius, bodyRadius, NULL);
    if (circlePath) {
        _shadowLayer.shadowPath = circlePath;
        CGPathRelease(circlePath);
    }

    CGRect edgeFrame = CGRectInset(bounds, -1.0, -1.0);
    _edgeShadeLayer.frame = edgeFrame;
    _edgeGlowLayer.frame = edgeFrame;

    CGRect discFrame = CGRectInset(bounds, 4.0, 4.0);
    _selectionDisc.frame = discFrame;
    _selectionDisc.layer.cornerRadius = MIN(discFrame.size.width, discFrame.size.height) * 0.5;

    CGFloat iconSide = MIN(23.0, round(MIN(bounds.size.width, bounds.size.height) * 0.40));
    _iconView.frame = CGRectMake(round((bounds.size.width - iconSide) * 0.5),
                                 round((bounds.size.height - iconSide) * 0.5),
                                 iconSide, iconSide);
    _fallbackLabel.frame = CGRectInset(bounds, 6.0, 6.0);

    if (!_redDotView.hidden) {
        _redDotView.frame = CGRectMake(CGRectGetMaxX(_iconView.frame) - 2.0,
                                       CGRectGetMinY(_iconView.frame) - 3.0,
                                       8.0, 8.0);
    }
    if (!_badgeLabel.hidden) {
        [_badgeLabel sizeToFit];
        CGFloat bh = 16.0;
        CGFloat bw = MAX(_badgeLabel.bounds.size.width + 8.0, bh);
        _badgeLabel.frame = CGRectMake(MIN(bounds.size.width - bw - 4.0, CGRectGetMaxX(_iconView.frame) - 4.0),
                                       MAX(6.0, CGRectGetMinY(_iconView.frame) - 6.0),
                                       bw, bh);
        _badgeLabel.layer.cornerRadius = bh * 0.5;
    }
    [self ngSyncVisualLayers];
    [CATransaction commit];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.traitCollection.userInterfaceStyle != previousTraitCollection.userInterfaceStyle) {
        if (self.overrideUserInterfaceStyle != UIUserInterfaceStyleUnspecified) {
            _ngDark = (self.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
        } else {
            _ngDark = (self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        }
        [self ngSyncVisualLayers];
    }
}

- (void)ngSyncVisualLayers {
    BOOL dark = _ngDark;
    BOOL reduce = UIAccessibilityIsReduceTransparencyEnabled();
    BOOL clearGlassHost = (NGSystemTabIsDouyinHost() || NGSystemTabIsCustomTargetHost());
    BOOL clearDark = (dark && clearGlassHost);
    if (clearDark) {
        BOOL effectChanged = (_platterView.overrideUserInterfaceStyle != UIUserInterfaceStyleDark);
        if (effectChanged) {
            _platterView.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            _platterView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
            [_platterView setNeedsLayout];
            [_platterView layoutIfNeeded];
        }
        NGDouyinPurifyClearBackdrop(_platterView, !reduce);
        if (effectChanged && !reduce) {
            __weak NGSystemTabSearchButton *weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                NGSystemTabSearchButton *s = weakSelf;
                if (!s || !s->_ngDark || UIAccessibilityIsReduceTransparencyEnabled()) return;
                NGDouyinPurifyClearBackdrop(s->_platterView, YES);
            });
        }
        UIColor *tint = [UIColor colorWithWhite:0.0 alpha:(reduce ? 0.88 : 0.04)];
        _platterView.contentView.layer.backgroundColor = tint.CGColor;
        _shadowLayer.shadowOpacity = 0.16f;
        _selectionDisc.backgroundColor = [UIColor colorWithWhite:1.0 alpha:(reduce ? 0.26 : 0.12)];
    } else {
        if (_platterView.overrideUserInterfaceStyle != UIUserInterfaceStyleLight) {
            _platterView.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
            _platterView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialLight];
            [_platterView setNeedsLayout];
            [_platterView layoutIfNeeded];
        }
        if (clearGlassHost) {
            NGDouyinPurifyClearBackdrop(_platterView, NO);
        }
        UIColor *tint = [UIColor colorWithWhite:(dark ? 0.04 : 1.0) alpha:(reduce ? 1.0 : (dark ? 0.76 : 0.22))];
        _platterView.contentView.layer.backgroundColor = tint.CGColor;
        _shadowLayer.shadowOpacity = dark ? 0.24f : 0.12f;
        _selectionDisc.backgroundColor = [UIColor colorWithWhite:(dark ? 0.26 : 0.88) alpha:1.0];
    }
    _selectionDisc.hidden = !_ngSelected;

    CGFloat scale = self.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = self.window.screen.scale ?: UIScreen.mainScreen.scale;
    CGRect bounds = self.bounds;
    if (!CGRectIsEmpty(bounds)) {
        NSString *key = [NSString stringWithFormat:@"%.1fx%.1f@%.2f_%d",
                         (double)bounds.size.width, (double)bounds.size.height, (double)scale, dark ? 1 : 0];
        if (![key isEqualToString:_lastEdgeKey]) {
            _lastEdgeKey = key;
            NSArray *pair = NGSearchCircleEdgeImages(bounds.size, scale, dark);
            _edgeShadeLayer.contentsScale = scale;
            _edgeGlowLayer.contentsScale = scale;
            _edgeShadeLayer.contents = (pair.count > 0 && pair[0] != NSNull.null) ? pair[0] : nil;
            _edgeGlowLayer.contents = (pair.count > 1 && pair[1] != NSNull.null) ? pair[1] : nil;
        }
    }

    UIImage *activeIcon = (_ngSelected && _selectedIcon) ? _selectedIcon : (_normalIcon ?: _selectedIcon);
    if (!activeIcon) {
        UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:19.0 weight:UIImageSymbolWeightMedium];
        activeIcon = [UIImage systemImageNamed:@"magnifyingglass" withConfiguration:symCfg];
    }
    UIColor *resolvedSelected = _selectedTint ?: UIColor.systemBlueColor;
    UIUserInterfaceStyle targetStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    resolvedSelected = [resolvedSelected resolvedColorWithTraitCollection:
        [UITraitCollection traitCollectionWithUserInterfaceStyle:targetStyle]];
    UIColor *resolvedUnselected = dark
        ? [UIColor colorWithWhite:1.0 alpha:0.92]
        : [UIColor colorWithWhite:0.0 alpha:0.86];
    UIColor *activeTint = _ngSelected ? resolvedSelected : resolvedUnselected;
    if (activeIcon) {
        _iconView.hidden = NO;
        _fallbackLabel.hidden = YES;
        _iconView.image = activeIcon;
        _iconView.tintColor = activeTint;
        _iconView.alpha = _ngEnabled ? 1.0 : 0.4;
    } else {
        _iconView.hidden = YES;
        _fallbackLabel.hidden = NO;
        _fallbackLabel.textColor = activeTint;
        _fallbackLabel.alpha = _ngEnabled ? 1.0 : 0.4;
    }
    self.accessibilityTraits = UIAccessibilityTraitButton | (_ngSelected ? UIAccessibilityTraitSelected : 0);
}

- (void)ngSetPressed:(BOOL)pressed {
    if (_ngPressed == pressed) return;
    _ngPressed = pressed;
    CGAffineTransform target = pressed ? CGAffineTransformMakeScale(1.08, 1.08) : CGAffineTransformIdentity;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        _contentContainer.transform = target;
        return;
    }
    [UIView animateWithDuration:(pressed ? 0.14 : 0.24)
                          delay:0.0
         usingSpringWithDamping:(pressed ? 0.82 : 0.68)
          initialSpringVelocity:0.4
                        options:(UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction)
                     animations:^{
                         self->_contentContainer.transform = target;
                     }
                     completion:nil];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    (void)touches; (void)event;
    if (!_ngEnabled || !self.userInteractionEnabled) return;
    [self ngSetPressed:YES];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    (void)event;
    UITouch *touch = touches.anyObject;
    if (!touch) return;
    CGPoint pt = [touch locationInView:self];
    BOOL inside = CGRectContainsPoint(CGRectInset(self.bounds, -16.0, -16.0), pt);
    [self ngSetPressed:inside];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    (void)event;
    BOOL wasPressed = _ngPressed;
    [self ngSetPressed:NO];
    if (!wasPressed || !_ngEnabled || !self.userInteractionEnabled) return;
    UITouch *touch = touches.anyObject;
    if (touch && CGRectContainsPoint(CGRectInset(self.bounds, -16.0, -16.0), [touch locationInView:self])) {
        if (_onTap) _onTap();
    }
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    (void)touches; (void)event;
    [self ngSetPressed:NO];
}

- (UIView * _Nullable)ngMakeLiveSnapshotView {
    if (CGRectIsEmpty(self.bounds)) return nil;
    UIView *snap = [[UIView alloc] initWithFrame:self.bounds];
    snap.backgroundColor = UIColor.clearColor;
    snap.opaque = NO;
    snap.clipsToBounds = NO;
    snap.userInteractionEnabled = NO;
    snap.overrideUserInterfaceStyle = self.overrideUserInterfaceStyle;

    CALayer *sh = [CALayer layer];
    sh.frame = _shadowLayer.frame;
    sh.shadowColor = _shadowLayer.shadowColor;
    sh.shadowOffset = _shadowLayer.shadowOffset;
    sh.shadowRadius = _shadowLayer.shadowRadius;
    sh.shadowOpacity = _shadowLayer.shadowOpacity;
    sh.shadowPath = _shadowLayer.shadowPath;
    [snap.layer addSublayer:sh];

    BOOL clearDark = (_ngDark && (NGSystemTabIsDouyinHost() || NGSystemTabIsCustomTargetHost()));
    UIVisualEffectView *platter = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:(clearDark ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemChromeMaterialLight)]];
    platter.overrideUserInterfaceStyle = clearDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    platter.userInteractionEnabled = NO;
    platter.clipsToBounds = YES;
    platter.frame = _platterView.frame;
    platter.layer.cornerRadius = _platterView.layer.cornerRadius;
    platter.layer.cornerCurve = _platterView.layer.cornerCurve;
    platter.contentView.layer.backgroundColor = _platterView.contentView.layer.backgroundColor;
    [snap addSubview:platter];
    if (clearDark && !UIAccessibilityIsReduceTransparencyEnabled()) {
        NGDouyinPurifyClearBackdrop(platter, YES);
    }

    if (_edgeShadeLayer.contents) {
        CALayer *sCopy = [CALayer layer];
        sCopy.frame = _edgeShadeLayer.frame;
        sCopy.contents = _edgeShadeLayer.contents;
        sCopy.contentsScale = _edgeShadeLayer.contentsScale;
        [snap.layer addSublayer:sCopy];
    }
    if (_edgeGlowLayer.contents) {
        CALayer *gCopy = [CALayer layer];
        gCopy.frame = _edgeGlowLayer.frame;
        gCopy.contents = _edgeGlowLayer.contents;
        gCopy.contentsScale = _edgeGlowLayer.contentsScale;
        gCopy.compositingFilter = @"plusL";
        [snap.layer addSublayer:gCopy];
    }
    if (!_selectionDisc.hidden) {
        UIView *dCopy = [[UIView alloc] initWithFrame:_selectionDisc.frame];
        dCopy.backgroundColor = _selectionDisc.backgroundColor;
        dCopy.layer.cornerRadius = _selectionDisc.layer.cornerRadius;
        dCopy.layer.cornerCurve = _selectionDisc.layer.cornerCurve;
        [snap addSubview:dCopy];
    }
    if (!_iconView.hidden && _iconView.image) {
        UIImageView *iCopy = [[UIImageView alloc] initWithFrame:_iconView.frame];
        iCopy.contentMode = UIViewContentModeScaleAspectFit;
        iCopy.image = _iconView.image;
        iCopy.tintColor = _iconView.tintColor;
        iCopy.alpha = _iconView.alpha;
        [snap addSubview:iCopy];
    }
    return snap;
}

@end

UIView *NGSystemTabCreateSearchButton(void (^onTap)(void)) {
    NGSystemTabSearchButton *btn = [[NGSystemTabSearchButton alloc] initWithFrame:CGRectZero];
    btn.onTap = onTap;
    if (NGSystemTabIsDouyinHost() || NGSystemTabIsCustomTargetHost()) NGDouyinAttachTouchShield(btn);
    return btn;
}

void NGSystemTabConfigureSearchButton(UIView *button,
                                      UIImage * _Nullable icon,
                                      UIImage * _Nullable selectedIcon,
                                      NSString * _Nullable title,
                                      NSString * _Nullable accessibilityLabel,
                                      NSString * _Nullable badge,
                                      UIColor * _Nullable badgeColor,
                                      UIColor *selectedTint,
                                      UIColor *unselectedTint,
                                      BOOL selected,
                                      BOOL enabled,
                                      BOOL dark,
                                      UIUserInterfaceStyle overrideStyle) {
    if (![button isKindOfClass:NGSystemTabSearchButton.class]) return;
    NGSystemTabSearchButton *btn = (NGSystemTabSearchButton *)button;
    btn.overrideUserInterfaceStyle = overrideStyle;
    btn.normalIcon = icon;
    btn.selectedIcon = selectedIcon;
    btn.selectedTint = selectedTint;
    btn.unselectedTint = unselectedTint;
    btn.ngSelected = selected;
    btn.ngEnabled = enabled;
    btn.ngDark = dark;
    btn.fallbackLabel.text = title ?: @"搜索";
    btn.accessibilityLabel = accessibilityLabel ?: title ?: @"搜索";

    BOOL isDot = [badge isEqualToString:@"\u200B"];
    BOOL hasText = (!isDot && badge.length > 0);
    btn.redDotView.hidden = !isDot;
    btn.redDotView.backgroundColor = badgeColor ?: UIColor.systemRedColor;
    btn.badgeLabel.hidden = !hasText;
    if (hasText) {
        btn.badgeLabel.text = badge;
        btn.badgeLabel.backgroundColor = badgeColor ?: UIColor.systemRedColor;
    }
    [btn ngSyncVisualLayers];
    [btn setNeedsLayout];
}

void NGSystemTabTeardownSearchButton(UIView *button) {
    if (![button isKindOfClass:NGSystemTabSearchButton.class]) return;
    NGSystemTabSearchButton *btn = (NGSystemTabSearchButton *)button;
    btn.onTap = nil;
    [btn.layer removeAllAnimations];
    [btn.contentContainer.layer removeAllAnimations];
    btn.hidden = YES;
    btn.userInteractionEnabled = NO;
    [btn removeFromSuperview];
}

static void NGRenderSearchOverlaySubtree(UIView *bar, UIView *wrap, CGRect rect, BOOL afterUpdates) {
    UIView *searchOverlay = [NGSystemTabsBridge searchOverlayViewForBar:bar];
    CGRect searchFrame = [NGSystemTabsBridge searchOverlayFrameInBar:bar];
    if (!searchOverlay || CGRectIsEmpty(searchFrame)) return;
    CGRect shifted = CGRectOffset(searchFrame, -rect.origin.x, -rect.origin.y);
    UIView *snap = nil;
    if ([searchOverlay isKindOfClass:NGSystemTabSearchButton.class]) {
        snap = [(NGSystemTabSearchButton *)searchOverlay ngMakeLiveSnapshotView];
    }
    if (!snap && afterUpdates && !searchOverlay.hidden && searchOverlay.window != nil &&
        searchOverlay.alpha > 0.01 && !CGRectIsEmpty(searchOverlay.bounds)) {
        snap = [searchOverlay snapshotViewAfterScreenUpdates:YES];
    }
    if (snap) {
        snap.frame = shifted;
        [wrap addSubview:snap];
    } else {
        CGFloat pad = 12.0;
        CGFloat scale = bar.traitCollection.displayScale;
        if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
        UIImage *img = NGRenderOverlayImage(searchOverlay, shifted, pad, scale);
        if (img) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:img];
            iv.frame = CGRectInset(shifted, -pad, -pad);
            [wrap addSubview:iv];
        }
    }
}

static BOOL NGDouyinUpdateQueued;

static void NGDouyinScheduleBarUpdate(UITabBar *bar) {
    if (!NGSystemTabIsDouyinBar(bar) || !pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing()) return;
    if (NGDouyinUpdateQueued) return;
    NGDouyinUpdateQueued = YES;
    __weak UITabBar *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        NGDouyinUpdateQueued = NO;
        UITabBar *strongBar = weakBar;
        if (strongBar && I27TBIsEnabled() && !NGSystemTabIsCapturing()) {
            [NGSystemTabsBridge update:strongBar];
        }
    });
}

static NGHitIMP NGOrigDouyinBarHit;
static UIView *(*NGOrigDouyinWindowHit)(UIWindow *, SEL, CGPoint, UIEvent *);
static BOOL NGDouyinInWindowHit;
static void (*NGOrigDouyinBarLayout)(UITabBar *, SEL);
static void (*NGOrigDouyinBarSetHidden)(UITabBar *, SEL, BOOL);
static void (*NGOrigDouyinButtonSetStatus)(UIView *, SEL, NSInteger);
static void (*NGOrigDouyinBadgeLayout)(UIView *, SEL);

static __weak UIView *NGCustomActiveBar;

static BOOL NGDouyinViewIsAboveBar(UIView *candidate, UIView *bar, UIView *overlay, UIView *searchOverlay) {
    if (!candidate || !bar || candidate == bar || [candidate isDescendantOfView:bar]) return NO;
    if ([bar isDescendantOfView:candidate]) return NO;
    if (overlay && (candidate == overlay || [candidate isDescendantOfView:overlay])) return NO;
    if (searchOverlay && (candidate == searchOverlay || [candidate isDescendantOfView:searchOverlay])) return NO;

    NSMutableArray<UIView *> *barChain = [NSMutableArray arrayWithCapacity:16];
    for (UIView *v = bar; v != nil && barChain.count < 32; v = v.superview) {
        [barChain addObject:v];
    }
    NSMutableArray<UIView *> *candChain = [NSMutableArray arrayWithCapacity:16];
    for (UIView *v = candidate; v != nil && candChain.count < 32; v = v.superview) {
        [candChain addObject:v];
    }
    for (NSUInteger ci = 0; ci < candChain.count; ++ci) {
        UIView *ancestor = candChain[ci];
        NSUInteger bi = [barChain indexOfObjectIdenticalTo:ancestor];
        if (bi != NSNotFound) {
            if (ci == 0 || bi == 0) return NO;
            UIView *candBranch = candChain[ci - 1];
            UIView *barBranch = barChain[bi - 1];
            if (candBranch == barBranch) return NO;
            NSArray<UIView *> *subs = ancestor.subviews;
            NSUInteger cIdx = [subs indexOfObjectIdenticalTo:candBranch];
            NSUInteger bIdx = [subs indexOfObjectIdenticalTo:barBranch];
            if (cIdx != NSNotFound && bIdx != NSNotFound) {
                return cIdx > bIdx;
            }
            return NO;
        }
    }
    return NO;
}

static UIView *NGDouyinWindowHit(UIWindow *window, SEL cmd, CGPoint pt, UIEvent *event) {
    UIView *origHit = NGOrigDouyinWindowHit(window, cmd, pt, event);
    if (NGDouyinInWindowHit || !pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing()) {
        return origHit;
    }
    UIView *bar = NGDouyinActiveBar ?: NGCustomActiveBar;
    if (!bar || bar.window != window || bar.hidden || bar.alpha <= 0.01 ||
        !bar.userInteractionEnabled || NGSystemTabSecondaryHidden(bar)) {
        return origHit;
    }
    if (![NGSystemTabsBridge usesOverlay:bar]) return origHit;

    UIView *searchOverlay = [NGSystemTabsBridge searchOverlayForHitTest:bar];
    UIView *overlay = [NGSystemTabsBridge overlayForHitTest:bar];
    if (!overlay && !searchOverlay) return origHit;

    if (origHit && ((overlay && [origHit isDescendantOfView:overlay]) ||
                    (searchOverlay && [origHit isDescendantOfView:searchOverlay]))) {
        return origHit;
    }
    BOOL isJDDecoration = NO;
    if (origHit && ![origHit isKindOfClass:UIControl.class] && !origHit.gestureRecognizers.count) {
        for (UIView *v = origHit; v && v != window; v = v.superview) {
            if ([v isKindOfClass:UIControl.class] || v.gestureRecognizers.count) break;
            const char *name = class_getName(object_getClass(v));
            if (strcmp(name, "JDTabBarGlassBackMaskView") == 0 || strcmp(name, "JDTabBarSkinImageBackView") == 0) {
                isJDDecoration = YES;
                break;
            }
        }
    }
    if (origHit && origHit != window && !isJDDecoration && NGDouyinViewIsAboveBar(origHit, bar, overlay, searchOverlay)) {
        return origHit;
    }
    if (origHit && NGSystemTabUsesChildMasking(bar) && NGCustomHitIsPreservedAccessory(origHit, bar)) {
        return origHit;
    }

    NGDouyinInWindowHit = YES;
    UIView *routed = nil;
    if (searchOverlay && searchOverlay.window == window && !searchOverlay.hidden &&
        searchOverlay.alpha > 0.01 && searchOverlay.userInteractionEnabled) {
        CGPoint mapped = [window convertPoint:pt toView:searchOverlay];
        if ([searchOverlay pointInside:mapped withEvent:event]) {
            routed = [searchOverlay hitTest:mapped withEvent:event] ?: searchOverlay;
        }
    }
    if (!routed && overlay && overlay.window == window && !overlay.hidden &&
        overlay.alpha > 0.01 && overlay.userInteractionEnabled) {
        CGPoint mapped = [window convertPoint:pt toView:overlay];
        if ([overlay pointInside:mapped withEvent:event]) {
            routed = [overlay hitTest:mapped withEvent:event] ?: overlay;
        }
    }
    NGDouyinInWindowHit = NO;
    return routed ?: origHit;
}

static UIView *NGDouyinBarHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && I27TBIsEnabled() && !NGSystemTabIsCapturing() &&
        NGSystemTabIsDouyinBar(bar) && [NGSystemTabsBridge usesOverlay:bar]) {
        if (!bar.hidden && bar.alpha > 0.01 && bar.userInteractionEnabled &&
            CGRectContainsPoint(CGRectInset(bar.bounds, -4.0, -16.0), pt)) {
            UIView *searchOverlay = [NGSystemTabsBridge searchOverlayForHitTest:bar];
            if (searchOverlay && searchOverlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:searchOverlay];
                if ([searchOverlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [searchOverlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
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
    return NGOrigDouyinBarHit(bar, cmd, pt, event);
}

static void NGDouyinBarLayout(UITabBar *bar, SEL cmd) {
    NGOrigDouyinBarLayout(bar, cmd);
    if (NGIsBaseBar(bar) && NGSystemTabIsDouyinBar(bar)) {
        NGSystemTabRegisterDouyinBar(bar);
        [NGSystemTabsBridge update:bar];
    }
}

static void NGDouyinBarSetHidden(UITabBar *bar, SEL cmd, BOOL hidden) {
    BOOL changed = (bar.hidden != hidden);
    NGOrigDouyinBarSetHidden(bar, cmd, hidden);
    if (changed && NGIsBaseBar(bar) && NGSystemTabIsDouyinBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakePresentation:bar];
        NGDouyinScheduleBarUpdate(bar);
    }
}

static void NGDouyinButtonSetStatus(UIView *button, SEL cmd, NSInteger status) {
    NGOrigDouyinButtonSetStatus(button, cmd, status);
    if (pthread_main_np() && I27TBIsEnabled() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindDouyinBarForView(button);
        if (bar) NGDouyinScheduleBarUpdate(bar);
    }
}

static void NGDouyinBadgeLayout(UIView *badgeContainer, SEL cmd) {
    NGOrigDouyinBadgeLayout(badgeContainer, cmd);
    if (pthread_main_np() && I27TBIsEnabled() && !NGSystemTabIsCapturing()) {
        UITabBar *bar = NGFindDouyinBarForView(badgeContainer);
        if (bar) NGDouyinScheduleBarUpdate(bar);
    }
}

static void NGInstallDouyinHooks(void) {
    static BOOL gDoneDouyinHooks = NO;
    if (gDoneDouyinHooks) return;
    gDoneDouyinHooks = YES;

    Class barCls = NGDouyinTabBarClass();
    if (barCls && [barCls isSubclassOfClass:UITabBar.class]) {
        // Only hook subclass overrides on AWENormalModeTabBar; if a selector is
        // inherited directly from UITabBar, the base UITabBar hook already handles it.
        Method hitM = class_getInstanceMethod(barCls, @selector(hitTest:withEvent:));
        if (hitM && method_getNumberOfArguments(hitM) == 4) {
            IMP curHit = method_getImplementation(hitM);
            if (curHit && curHit != (IMP)NGHit && curHit != (IMP)NGDouyinBarHit && !NGOrigDouyinBarHit) {
                char ret[8] = {0}, ptEnc[64] = {0}, evEnc[8] = {0};
                method_getReturnType(hitM, ret, sizeof(ret));
                method_getArgumentType(hitM, 2, ptEnc, sizeof(ptEnc));
                method_getArgumentType(hitM, 3, evEnc, sizeof(evEnc));
                if (ret[0] == '@' && strcmp(ptEnc, @encode(CGPoint)) == 0 && evEnc[0] == '@') {
                    NGOrigDouyinBarHit = (NGHitIMP)curHit;
                    if (!class_addMethod(barCls, @selector(hitTest:withEvent:), (IMP)NGDouyinBarHit, method_getTypeEncoding(hitM))) {
                        NGOrigDouyinBarHit = (NGHitIMP)method_setImplementation(hitM, (IMP)NGDouyinBarHit);
                    }
                }
            }
        }
        Method layM = class_getInstanceMethod(barCls, @selector(layoutSubviews));
        if (layM && method_getNumberOfArguments(layM) == 2) {
            IMP curLay = method_getImplementation(layM);
            if (curLay && curLay != (IMP)NGLayout && curLay != (IMP)NGDouyinBarLayout && !NGOrigDouyinBarLayout) {
                NGOrigDouyinBarLayout = (void (*)(UITabBar *, SEL))curLay;
                if (!class_addMethod(barCls, @selector(layoutSubviews), (IMP)NGDouyinBarLayout, method_getTypeEncoding(layM))) {
                    NGOrigDouyinBarLayout = (void (*)(UITabBar *, SEL))method_setImplementation(layM, (IMP)NGDouyinBarLayout);
                }
            }
        }
        Method hidM = class_getInstanceMethod(barCls, @selector(setHidden:));
        if (hidM && method_getNumberOfArguments(hidM) == 3) {
            IMP curHid = method_getImplementation(hidM);
            if (curHid && curHid != (IMP)NGHidden && curHid != (IMP)NGDouyinBarSetHidden && !NGOrigDouyinBarSetHidden) {
                char arg[16] = {0};
                method_getArgumentType(hidM, 2, arg, sizeof(arg));
                if (strcmp(arg, @encode(BOOL)) == 0) {
                    NGOrigDouyinBarSetHidden = (void (*)(UITabBar *, SEL, BOOL))curHid;
                    if (!class_addMethod(barCls, @selector(setHidden:), (IMP)NGDouyinBarSetHidden, method_getTypeEncoding(hidM))) {
                        NGOrigDouyinBarSetHidden = (void (*)(UITabBar *, SEL, BOOL))method_setImplementation(hidM, (IMP)NGDouyinBarSetHidden);
                    }
                }
            }
        }
    }

    Class btnCls = NGDouyinGeneralButtonClass();
    if (btnCls) {
        SEL setStatusSel = NSSelectorFromString(@"setStatus:");
        Method stM = setStatusSel ? class_getInstanceMethod(btnCls, setStatusSel) : NULL;
        if (stM && method_getNumberOfArguments(stM) == 3 && !NGOrigDouyinButtonSetStatus) {
            char ret[16] = {0}, arg[16] = {0};
            method_getReturnType(stM, ret, sizeof(ret));
            method_getArgumentType(stM, 2, arg, sizeof(arg));
            if (ret[0] == 'v' && (arg[0] == 'q' || arg[0] == 'Q' || arg[0] == 'l' || arg[0] == 'L' || arg[0] == 'i' || arg[0] == 'I')) {
                IMP cur = method_getImplementation(stM);
                if (cur && cur != (IMP)NGDouyinButtonSetStatus) {
                    NGOrigDouyinButtonSetStatus = (void (*)(UIView *, SEL, NSInteger))cur;
                    if (!class_addMethod(btnCls, setStatusSel, (IMP)NGDouyinButtonSetStatus, method_getTypeEncoding(stM))) {
                        NGOrigDouyinButtonSetStatus = (void (*)(UIView *, SEL, NSInteger))method_setImplementation(stM, (IMP)NGDouyinButtonSetStatus);
                    }
                }
            }
        }
    }

    Class badgeCls = NGDouyinBadgeContainerClass();
    if (badgeCls) {
        Method bm = class_getInstanceMethod(badgeCls, @selector(layoutSubviews));
        if (bm && method_getNumberOfArguments(bm) == 2 && !NGOrigDouyinBadgeLayout) {
            IMP cur = method_getImplementation(bm);
            if (cur && cur != (IMP)NGDouyinBadgeLayout) {
                NGOrigDouyinBadgeLayout = (void (*)(UIView *, SEL))cur;
                if (!class_addMethod(badgeCls, @selector(layoutSubviews), (IMP)NGDouyinBadgeLayout, method_getTypeEncoding(bm))) {
                    NGOrigDouyinBadgeLayout = (void (*)(UIView *, SEL))method_setImplementation(bm, (IMP)NGDouyinBadgeLayout);
                }
            }
        }
    }

    NGInstallManagedWindowHitHook();
    NGSystemTabNote(@"douyin-hooks-installed", nil);
}

#pragma mark - 12-App Unified Custom TabBar Engine

typedef NS_ENUM(NSInteger, NGCustomAppID) {
    NGCustomAppNone = 0,
    NGCustomAppNetEase = 1,
    NGCustomAppTaobao = 2,
    NGCustomAppJD = 3,
    NGCustomAppMeituan = 4,
    NGCustomAppPinduoduo = 5,
    NGCustomAppTencentVideo = 6,
    NGCustomAppHongguo = 7,
    NGCustomAppSodaMusic = 8,
    NGCustomAppX = 9,
    NGCustomAppTikTok = 10,
    NGCustomAppTongcheng = 11,
    NGCustomAppChinaTelecom = 12,
};

static NSInteger NGCustomHostProfile(void) {
    static NSInteger cached = -1;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *bid = bundle.bundleIdentifier ?: @"";
        NSString *exe = bundle.executableURL.lastPathComponent ?: @"";
        if ([bid isEqualToString:@"com.netease.cloudmusic"] || [bid hasPrefix:@"com.netease.cloudmusic."] ||
            [exe isEqualToString:@"neteasemusic"]) {
            cached = NGCustomAppNetEase;
        } else if ([bid isEqualToString:@"com.taobao.taobao4iphone"] || [bid hasPrefix:@"com.taobao.taobao4iphone."] ||
                   [exe isEqualToString:@"Taobao4iPhone"]) {
            cached = NGCustomAppTaobao;
        } else if ([bid isEqualToString:@"com.360buy.jdmobile"] || [bid hasPrefix:@"com.360buy.jdmobile."] ||
                   [exe isEqualToString:@"JD4iPhone"]) {
            cached = NGCustomAppJD;
        } else if ([bid isEqualToString:@"com.meituan.imeituan"] || [bid hasPrefix:@"com.meituan.imeituan."] ||
                   [exe isEqualToString:@"imeituan"]) {
            cached = NGCustomAppMeituan;
        } else if ([bid isEqualToString:@"com.xunmeng.pinduoduo"] || [bid hasPrefix:@"com.xunmeng.pinduoduo."] ||
                   [exe isEqualToString:@"pinduoduo"]) {
            cached = NGCustomAppPinduoduo;
        } else if ([bid isEqualToString:@"com.tencent.live4iphone"] || [bid hasPrefix:@"com.tencent.live4iphone."] ||
                   [exe isEqualToString:@"live4iphoneRel"]) {
            cached = NGCustomAppTencentVideo;
        } else if ([bid isEqualToString:@"com.phoenix.video"] || [bid hasPrefix:@"com.phoenix.video."] ||
                   [exe isEqualToString:@"Eggplant"]) {
            cached = NGCustomAppHongguo;
        } else if ([bid isEqualToString:@"com.soda.music"] || [bid hasPrefix:@"com.soda.music."] ||
                   [exe isEqualToString:@"SchubertAppStore"]) {
            cached = NGCustomAppSodaMusic;
        } else if ([bid isEqualToString:@"com.atebits.Tweetie2"] || [bid hasPrefix:@"com.atebits.Tweetie2."] ||
                   [exe isEqualToString:@"Twitter"] ||
                   NSClassFromString(@"_TtC11XNavigation10TabBarView") != Nil ||
                   NSClassFromString(@"T1TabBarViewController") != Nil) {
            cached = NGCustomAppX;
        } else if ([bid isEqualToString:@"com.zhiliaoapp.musically"] || [bid hasPrefix:@"com.zhiliaoapp.musically."] ||
                   [exe isEqualToString:@"TikTok"]) {
            cached = NGCustomAppTikTok;
        } else if ([bid isEqualToString:@"com.tongcheng.iphone"] || [bid hasPrefix:@"com.tongcheng.iphone."] ||
                   [exe isEqualToString:@"TCTravel_IPhone_release"]) {
            cached = NGCustomAppTongcheng;
        } else if ([bid isEqualToString:@"CtClient"] || [bid hasPrefix:@"CtClient."] ||
                   [exe isEqualToString:@"CTPocket"]) {
            cached = NGCustomAppChinaTelecom;
        } else {
            cached = NGCustomAppNone;
        }
    });
    return cached;
}

BOOL NGSystemTabIsCustomTargetHost(void) {
    return NGCustomHostProfile() != NGCustomAppNone;
}

static Class NGCustomVerifiedBarClass;
static char NGCustomBarTagKey;
static char NGCustomLastIndexKey;

void NGSystemTabRegisterCustomBar(UIView * _Nullable bar) {
    if (!NSThread.isMainThread) return;
    if (!bar) {
        NGCustomActiveBar = nil;
        return;
    }
    if (NGSystemTabIsCustomBar(bar)) {
        NGCustomActiveBar = bar;
        Class cls = object_getClass(bar);
        if (cls && cls != UIView.class && cls != UITabBar.class && !NGCustomVerifiedBarClass) {
            NGCustomVerifiedBarClass = cls;
        }
        static BOOL gCustomLoggedOnce = NO;
        if (!gCustomLoggedOnce) {
            NSArray<UIView *> *controls = NGCustomTabControls(bar);
            if (controls.count >= 2) {
                gCustomLoggedOnce = YES;
                BOOL dark = (NGCustomEffectiveStyle(bar, bar.traitCollection.userInterfaceStyle) == UIUserInterfaceStyleDark);
                NGCustomLogOnce(bar, controls, NGSystemTabCustomPlusButton(bar), dark);
            }
        }
    }
}

static BOOL NGCustomIsKnownBarClass(Class cls) {
    if (!cls) return NO;
    const char *cname = class_getName(cls);
    if (!cname || !cname[0]) return NO;
    static const char *const kKnownBars[] = {
        "TTKTabBar",
        "JDTabBar", "JDSystemTabBarView", "JDTabBarFloatingView",
        "PFBGroupTabBar", "MTTabBar", "PFBGroupBuyTabBarView", "PFBElderTabBar", "MRNLiquidGlassTabBarView",
        "SSTabBar",
        "AMNewTabBar", "AMDuoNativeTabBarHost",
        "TBTabbar", "RVPTabBar", "TMSActTabBarView",
        "ESTabBar", "RootTabBar",
        "TCTSlideTab",
        "XNavigation10TabBarView", "TFNCustomTabBar",
    };
    for (size_t i = 0; i < sizeof(kKnownBars) / sizeof(kKnownBars[0]); ++i) {
        if (strcmp(cname, kKnownBars[i]) == 0 || strstr(cname, kKnownBars[i]) != NULL) return YES;
    }
    return NO;
}

static BOOL NGCustomIsKnownSlotClass(Class cls) {
    if (!cls) return NO;
    const char *cname = class_getName(cls);
    if (!cname || !cname[0]) return NO;
    // Match any Meituan PFBGroupTabBar*ItemView / PFBElderTabBar*Item* / MTTabBar*Item* (prevents dropping "我的").
    if ((strstr(cname, "PFBGroupTabBar") != NULL || strstr(cname, "PFBGroupBuyTabBar") != NULL ||
         strstr(cname, "PFBElderTabBar") != NULL || strstr(cname, "MTTabBar") != NULL) &&
        ((strcasestr(cname, "ItemView") != NULL && strcasestr(cname, "Badge") == NULL) || strcasestr(cname, "Button") != NULL)) {
        return YES;
    }
    static const char *const kKnownSlots[] = {
        "TTKTabBarButton", "AWETabBarButton",
        "ESTabBarItemContainer", "ESTabbarButton",
        "JDTabBarButton",
        "SSTabBarButton", "SSTabBarTextButton",
        "PFBGroupTabBarHomePageItemView", "PFBGroupTabBarAITuanItemView",
        "PFBGroupTabBarAbnormalityItemView", "PFBGroupBuyTabBarItemView",
        "AMNewTabBarItemView",
        "IndexTabControl",
        "XNavigation14TabBarItemView",
        "T1TabView",
    };
    for (size_t i = 0; i < sizeof(kKnownSlots) / sizeof(kKnownSlots[0]); ++i) {
        if (strcmp(cname, kKnownSlots[i]) == 0 || strstr(cname, kKnownSlots[i]) != NULL) return YES;
    }
    return NO;
}

static BOOL NGCustomHasKnownSlotSubview(UIView *bar) {
    if (!bar) return NO;
    NSMutableArray<UIView *> *q = [bar.subviews mutableCopy];
    NSUInteger hits = 0;
    for (NSUInteger i = 0; i < q.count && i < 64; ++i) {
        UIView *v = q[i];
        if (v.hidden || v.alpha <= 0.01) continue;
        if (NGCustomIsKnownSlotClass(object_getClass(v))) {
            hits++;
            if (hits >= 2) return YES;
            continue;
        }
        if (q.count + v.subviews.count <= 64) [q addObjectsFromArray:v.subviews];
    }
    return NO;
}

static BOOL NGCustomViewIsPreservedAccessory(UIView *sub, UIView *bar) {
    if (!sub || !bar || sub == bar) return NO;
    const char *cname = class_getName(object_getClass(sub));
    if (!cname) return NO;
    if (strstr(cname, "Theseus") != NULL || strstr(cname, "LGTabBar") != NULL ||
        strstr(cname, "LGGlassSurface") != NULL || strstr(cname, "LGSearchGlassButton") != NULL ||
        strstr(cname, "NGSystemTab") != NULL) return NO;
    if (strcasestr(cname, "PlayingMediaBackground") != NULL ||
        strcasestr(cname, "MediaBackground") != NULL ||
        strcasestr(cname, "MCBlurView") != NULL) {
        return NO;
    }
    Class sysBtn = NGTabBarButtonClass();
    if (sysBtn && [sub isKindOfClass:sysBtn]) return NO;
    if (NGCustomIsKnownSlotClass(object_getClass(sub))) return NO;
    if (NGCustomViewIsChrome(sub)) return NO;

    static const char *const kAccTokens[] = {
        "MiniBar", "PlayBar", "MiniPlayer", "PlayerBar", "NowPlaying",
        "MusicBar", "AudioBar", "PlayCtrl", "MiniPlay", "PlayControl",
        "FloatPlayer", "DockPlayer", "FloatingPlay", "BottomPlayer",
        "PlayingMedia", "MediaBaseFloating", "MediaSongFloating", "MediaAIDJFloating",
        "MediaProgram", "MediaAIDJ", "MediaMiniProgram", "TabBarMedia",
    };
    for (size_t i = 0; i < sizeof(kAccTokens) / sizeof(kAccTokens[0]); ++i) {
        if (strcasestr(cname, kAccTokens[i]) != NULL) return YES;
    }
    // Check direct/2-level children for an embedded MiniPlayer bar.
    for (UIView *c in sub.subviews) {
        const char *cc = class_getName(object_getClass(c));
        if (!cc) continue;
        for (size_t i = 0; i < sizeof(kAccTokens) / sizeof(kAccTokens[0]); ++i) {
            if (strcasestr(cc, kAccTokens[i]) != NULL) return YES;
        }
    }
    // Protruding visible floating bar above bar.bounds.minY (classic NetEase MiniPlayer).
    if (!sub.hidden && sub.alpha > 0.01 &&
        sub.bounds.size.height >= 24.0 &&
        sub.bounds.size.width >= bar.bounds.size.width * 0.45 &&
        CGRectGetMinY(sub.frame) < -4.0) {
        return YES;
    }
    // Upper-half MiniPlayer stacked inside a tall NetEase tabBar container.
    if (NGCustomHostProfile() == NGCustomAppNetEase &&
        bar.bounds.size.height >= 96.0 && !sub.hidden && sub.alpha > 0.01 &&
        sub.bounds.size.height >= 30.0 &&
        sub.bounds.size.width >= bar.bounds.size.width * 0.45 &&
        CGRectGetMaxY(sub.frame) <= bar.bounds.size.height - 46.0) {
        return YES;
    }
    return NO;
}

static BOOL NGCustomHitIsPreservedAccessory(UIView *hit, UIView *bar) {
    if (!hit || !bar || ![hit isDescendantOfView:bar]) return NO;
    UIView *cur = hit;
    for (int hop = 0; cur && cur != bar && hop < 12; ++hop) {
        if (cur.superview == bar) {
            return NGCustomViewIsPreservedAccessory(cur, bar);
        }
        cur = cur.superview;
    }
    return NO;
}

BOOL NGSystemTabUsesChildMasking(UIView *bar) {
    if (!bar || !NGSystemTabIsCustomTargetHost()) return NO;
    if (NGCustomHostProfile() == NGCustomAppNetEase) return YES;
    for (UIView *sub in bar.subviews) {
        if (NGCustomViewIsPreservedAccessory(sub, bar)) return YES;
    }
    return NO;
}

static char NGCustomChildMaskKey;
static char NGCustomSavedBgKey;

static BOOL NGNetEaseIsBottomBlurView(UIView *view, UIView *bar) {
    if (!view || !bar || view == bar) return NO;
    const char *cname = class_getName(object_getClass(view));
    if (!cname) return NO;
    if (strstr(cname, "Theseus") != NULL || strstr(cname, "LGTabBar") != NULL ||
        strstr(cname, "LGGlassSurface") != NULL || strstr(cname, "LGSearchGlassButton") != NULL ||
        strstr(cname, "NGSystemTab") != NULL) return NO;
    if (strcasestr(cname, "PlayingMediaBackground") != NULL ||
        strcasestr(cname, "MediaBackground") != NULL ||
        strcasestr(cname, "TabBarBackground") != NULL ||
        strcasestr(cname, "MCBlurView") != NULL) {
        return YES;
    }
    if ([view isKindOfClass:UIVisualEffectView.class] && view.superview == bar.superview) {
        CGRect f = view.frame;
        CGRect bf = bar.frame;
        if (f.size.width >= bf.size.width * 0.80 && f.size.height <= 210.0 &&
            CGRectGetMaxY(f) >= CGRectGetMaxY(bf) - 24.0) {
            return YES;
        }
    }
    return NO;
}

void NGSystemTabSyncChildMasks(UIView *bar, BOOL hide) {
    if (!bar || !NSThread.isMainThread) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL isNetEase = (NGCustomHostProfile() == NGCustomAppNetEase);
    if (hide) {
        if (!objc_getAssociatedObject(bar, &NGCustomSavedBgKey)) {
            UIColor *origBg = bar.backgroundColor;
            objc_setAssociatedObject(bar, &NGCustomSavedBgKey, origBg ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (origBg && origBg != UIColor.clearColor) {
                bar.backgroundColor = UIColor.clearColor;
            }
        }
        for (UIView *sub in bar.subviews) {
            const char *cname = class_getName(object_getClass(sub));
            if (cname && (strstr(cname, "Theseus") != NULL || strstr(cname, "LGTabBar") != NULL ||
                          strstr(cname, "LGGlassSurface") != NULL || strstr(cname, "LGSearchGlassButton") != NULL ||
                          strstr(cname, "NGSystemTab") != NULL)) continue;
            if (NGCustomViewIsPreservedAccessory(sub, bar)) {
                CALayer *prevMask = objc_getAssociatedObject(sub, &NGCustomChildMaskKey);
                if (prevMask && sub.layer.mask == prevMask) {
                    sub.layer.mask = nil;
                }
                // Strip NetEase MiniPlayer top fade mask / blur subviews while preserving the crisp pill itself.
                if (isNetEase) {
                    SEL topMaskSel = NSSelectorFromString(@"topMaskView");
                    Method tm = topMaskSel ? class_getInstanceMethod(object_getClass(sub), topMaskSel) : NULL;
                    if (tm && method_getNumberOfArguments(tm) == 2) {
                        char ret[16] = {0};
                        method_getReturnType(tm, ret, sizeof(ret));
                        if (ret[0] == '@') {
                            id tmv = ((id (*)(id, SEL))objc_msgSend)(sub, topMaskSel);
                            if ([tmv isKindOfClass:UIView.class]) {
                                UIView *mv = (UIView *)tmv;
                                CALayer *mm = objc_getAssociatedObject(mv, &NGCustomChildMaskKey);
                                if (!mm) {
                                    mm = [CALayer layer];
                                    mm.backgroundColor = UIColor.clearColor.CGColor;
                                    objc_setAssociatedObject(mv, &NGCustomChildMaskKey, mm, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                                }
                                if (!CGRectEqualToRect(mm.frame, mv.bounds)) mm.frame = mv.bounds;
                                if (mv.layer.mask != mm) mv.layer.mask = mm;
                            }
                        }
                    }
                    for (UIView *child in sub.subviews) {
                        if (NGNetEaseIsBottomBlurView(child, bar)) {
                            CALayer *cm = objc_getAssociatedObject(child, &NGCustomChildMaskKey);
                            if (!cm) {
                                cm = [CALayer layer];
                                cm.backgroundColor = UIColor.clearColor.CGColor;
                                objc_setAssociatedObject(child, &NGCustomChildMaskKey, cm, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                            }
                            if (!CGRectEqualToRect(cm.frame, child.bounds)) cm.frame = child.bounds;
                            if (child.layer.mask != cm) child.layer.mask = cm;
                        }
                    }
                }
                continue;
            }
            CALayer *cmask = objc_getAssociatedObject(sub, &NGCustomChildMaskKey);
            if (!cmask) {
                cmask = [CALayer layer];
                cmask.backgroundColor = UIColor.clearColor.CGColor;
                objc_setAssociatedObject(sub, &NGCustomChildMaskKey, cmask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (!CGRectEqualToRect(cmask.frame, sub.bounds)) cmask.frame = sub.bounds;
            if (sub.layer.mask != cmask) sub.layer.mask = cmask;
        }
        // Mask NetEase NMTabBarPlayingMediaBackgroundView (sibling in NMTabBarController.view / mediaBgView).
        if (isNetEase) {
            NSMutableArray<UIView *> *blurViews = [NSMutableArray array];
            for (UIView *sib in bar.superview.subviews) {
                if (NGNetEaseIsBottomBlurView(sib, bar)) [blurViews addObject:sib];
            }
            UIResponder *resp = bar.nextResponder;
            for (int hop = 0; resp && hop < 8; ++hop) {
                if ([resp isKindOfClass:UIViewController.class]) {
                    SEL bgSel = NSSelectorFromString(@"mediaBgView");
                    Method bm = bgSel ? class_getInstanceMethod(object_getClass(resp), bgSel) : NULL;
                    if (bm && method_getNumberOfArguments(bm) == 2) {
                        char ret[16] = {0};
                        method_getReturnType(bm, ret, sizeof(ret));
                        if (ret[0] == '@') {
                            id bgObj = ((id (*)(id, SEL))objc_msgSend)(resp, bgSel);
                            if ([bgObj isKindOfClass:UIView.class] && ![blurViews containsObject:bgObj]) {
                                [blurViews addObject:(UIView *)bgObj];
                            }
                        }
                    }
                    break;
                }
                resp = resp.nextResponder;
            }
            for (UIView *bv in blurViews) {
                CALayer *bm = objc_getAssociatedObject(bv, &NGCustomChildMaskKey);
                if (!bm) {
                    bm = [CALayer layer];
                    bm.backgroundColor = UIColor.clearColor.CGColor;
                    objc_setAssociatedObject(bv, &NGCustomChildMaskKey, bm, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (!CGRectEqualToRect(bm.frame, bv.bounds)) bm.frame = bv.bounds;
                if (bv.layer.mask != bm) bv.layer.mask = bm;
            }
        }
    } else {
        id savedBg = objc_getAssociatedObject(bar, &NGCustomSavedBgKey);
        if (savedBg) {
            bar.backgroundColor = [savedBg isKindOfClass:UIColor.class] ? (UIColor *)savedBg : nil;
            objc_setAssociatedObject(bar, &NGCustomSavedBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        for (UIView *sub in bar.subviews) {
            CALayer *cmask = objc_getAssociatedObject(sub, &NGCustomChildMaskKey);
            if (cmask && sub.layer.mask == cmask) {
                sub.layer.mask = nil;
            }
            if (isNetEase) {
                for (UIView *child in sub.subviews) {
                    CALayer *cm = objc_getAssociatedObject(child, &NGCustomChildMaskKey);
                    if (cm && child.layer.mask == cm) child.layer.mask = nil;
                }
            }
        }
        if (isNetEase) {
            for (UIView *sib in bar.superview.subviews) {
                CALayer *bm = objc_getAssociatedObject(sib, &NGCustomChildMaskKey);
                if (bm && sib.layer.mask == bm) sib.layer.mask = nil;
            }
        }
    }
    [CATransaction commit];
}

BOOL NGSystemTabIsCustomBar(UIView *bar) {
    if (!bar || !NGSystemTabIsCustomTargetHost()) return NO;
    if (NGSystemTabIsDouyinBar(bar)) return NO;
    if (NGSystemTabIsQQHost() && [bar isKindOfClass:UITabBar.class]) return NO;
    if (objc_getAssociatedObject(bar, &NGCustomBarTagKey) != nil) return YES;
    Class cls = object_getClass(bar);
    if (NGCustomIsKnownBarClass(cls)) return YES;
    if (![bar isKindOfClass:UITabBar.class]) {
        if (NGCustomVerifiedBarClass && [bar isKindOfClass:NGCustomVerifiedBarClass]) return YES;
        const char *cname = class_getName(cls);
        if (NGCustomClassNameLooksLikeTabBar(cname) && !NGCustomClassNameBlacklisted(cname)) return YES;
        return NO;
    }
    // Even if a UITabBar subclass keeps native UITabBarButtons unhidden behind its own
    // custom buttons (e.g. TikTok TTKTabBar, Soda Music ESTabBar, China Telecom), force custom path.
    NSInteger profile = NGCustomHostProfile();
    if (profile == NGCustomAppTikTok || profile == NGCustomAppSodaMusic ||
        profile == NGCustomAppChinaTelecom || profile == NGCustomAppHongguo ||
        profile == NGCustomAppJD || profile == NGCustomAppMeituan ||
        profile == NGCustomAppTongcheng) {
        if (NGCustomHasKnownSlotSubview(bar)) return YES;
    }
    // For a UITabBar inside one of the 12 target apps: if UIKit's native UITabBarButton
    // children are absent or hidden (or bar.items is empty), treat it as a custom bar.
    UITabBar *tabBar = (UITabBar *)bar;
    Class sysBtn = NGTabBarButtonClass();
    NSUInteger nativeCount = 0;
    if (sysBtn && tabBar.items.count >= 2) {
        for (UIView *sub in tabBar.subviews) {
            if (!sub.hidden && sub.alpha > 0.01 && [sub isKindOfClass:sysBtn] && !CGRectIsEmpty(sub.bounds)) {
                nativeCount++;
            }
        }
        if (nativeCount == tabBar.items.count) return NO;
    }
    return YES;
}

static BOOL NGCustomClassNameBlacklisted(const char *cname) {
    if (!cname || !cname[0]) return YES;
    static const char *const kAlwaysBlocked[] = {
        "Theseus", "LGTabBar", "LGGlassSurface", "LGSearchGlassButton", "NGSystemTab", "_UIBarBackground", "UIVisualEffect",
        "TTKFakeTabBar",
        "UIToolbar", "Toolbar", "ToolBar", "ActionBar", "BuyBar", "CartBar",
        "Checkout", "OrderBar", "GoodsBar", "ProductBar", "DetailBar", "ShopBar",
        "Comment", "InputBar", "InputAccessory", "ChatBar", "Keyboard",
        "MiniPlayer", "PlayBar", "PlayerBar", "PlayerControl", "LiveRoom",
        "Popup", "Sheet", "Alert", "Dialog", "Toast", "Banner", "AdView",
        "Segment", "TopTab", "CategoryBar", "NavBar", "NavigationBar",
        "GiftBar", "Sticker", "SearchBar",
        "WKWebView", "FlutterView", "ScrollBar", "Slider", "ProgressBar",
    };
    for (size_t i = 0; i < sizeof(kAlwaysBlocked) / sizeof(kAlwaysBlocked[0]); ++i) {
        if (strcasestr(cname, kAlwaysBlocked[i]) != NULL) return YES;
    }
    // Allow JDTabBarFloatingView and Tencent Video FloatTabBar / FloatingTabBar while still blocking generic floating widgets.
    if (strcasestr(cname, "Floating") != NULL || strcasestr(cname, "FloatBar") != NULL) {
        if (!NGCustomClassNameLooksLikeTabBar(cname)) return YES;
    }
    return NO;
}

static BOOL NGCustomClassNameLooksLikeTabBar(const char *cname) {
    if (!cname || !cname[0]) return NO;
    static const char *const kTokens[] = {
        "TabBar", "Tabbar", "TabStrip", "TabContainer", "TabMenu",
        "BottomTab", "MainTab", "HomeTab", "FootTab", "TFNCustomTabBar",
        "XNavigation10TabBarView", "TabBarView",
    };
    for (size_t i = 0; i < sizeof(kTokens) / sizeof(kTokens[0]); ++i) {
        if (strcasestr(cname, kTokens[i]) != NULL) return YES;
    }
    return NO;
}

static BOOL NGCustomClassNameLooksLikeTabSlot(const char *cname) {
    if (!cname || !cname[0]) return NO;
    static const char *const kTokens[] = {
        "TabItem", "TabBtn", "TabButton", "TabCell", "TabView",
        "TabControl", "TabBarItem", "TabBarButton", "IndexTabControl",
        "T1TabView", "TabBarItemView",
    };
    for (size_t i = 0; i < sizeof(kTokens) / sizeof(kTokens[0]); ++i) {
        if (strcasestr(cname, kTokens[i]) != NULL) return YES;
    }
    return NO;
}

static BOOL NGCustomViewHasDisqualifyingDescendant(UIView *view) {
    if (!view) return YES;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:view];
    for (NSUInteger i = 0; i < q.count && i < 64; ++i) {
        UIView *v = q[i];
        if ([v isKindOfClass:UITextField.class] ||
            [v isKindOfClass:UITextView.class] ||
            [v isKindOfClass:UISlider.class] ||
            [v isKindOfClass:UISearchBar.class]) {
            return YES;
        }
        if (q.count + v.subviews.count <= 64) [q addObjectsFromArray:v.subviews];
    }
    return NO;
}

static BOOL NGCustomViewIsInPushedDetailController(UIView *view) {
    if (!view) return NO;
    UIResponder *r = view.nextResponder;
    for (int hop = 0; r && hop < 12; ++hop) {
        if ([r isKindOfClass:UIViewController.class]) {
            UIViewController *vc = (UIViewController *)r;
            if ([vc isKindOfClass:UITabBarController.class]) return NO;
            const char *vname = class_getName(object_getClass(vc));
            if (vname && (strcasestr(vname, "TabBar") != NULL || strcasestr(vname, "Main") != NULL ||
                          strcasestr(vname, "Root") != NULL)) {
                return NO;
            }
            UINavigationController *nav = vc.navigationController;
            if (nav && nav.viewControllers.count > 1 && nav.viewControllers.firstObject != vc) {
                return YES;
            }
            return NO;
        }
        r = r.nextResponder;
    }
    return NO;
}

BOOL NGSystemTabShouldIgnoreBar(UIView *bar) {
    if (!bar || !NGSystemTabIsCustomTargetHost()) return NO;
    const char *cname = class_getName(object_getClass(bar));
    if (cname && strstr(cname, "TTKFakeTabBar") != NULL) return YES;
    return NO;
}

static BOOL NGCustomViewHasBarGeometry(UIView *view, UIWindow *win) {
    if (!view || !win || view.hidden || view.alpha <= 0.01) return NO;
    CGRect box = [view convertRect:view.bounds toView:win];
    CGFloat winW = win.bounds.size.width;
    CGFloat winH = win.bounds.size.height;
    CGFloat safeBottom = win.safeAreaInsets.bottom;
    if (!isfinite(box.origin.x) || !isfinite(box.origin.y) ||
        !isfinite(box.size.width) || !isfinite(box.size.height)) return NO;
    if (winW < 260.0 || winH < 400.0) return NO;
    NSInteger profile = NGCustomHostProfile();
    CGFloat minW = (profile == NGCustomAppTencentVideo)
        ? MAX(200.0, winW * 0.56)
        : ((NGCustomIsKnownBarClass(object_getClass(view)) || profile == NGCustomAppJD)
            ? MAX(230.0, winW * 0.68) : (winW * 0.80));
    if (box.size.width < minW) return NO;
    CGFloat maxH = (profile == NGCustomAppNetEase) ? 164.0 : ((profile == NGCustomAppTencentVideo) ? 148.0 : 138.0);
    if (box.size.height < 38.0 || box.size.height > maxH || box.size.height >= winH * 0.24) return NO;
    CGFloat maxY = CGRectGetMaxY(box);
    CGFloat bottomSlack = (profile == NGCustomAppTencentVideo) ? 44.0 : 28.0;
    if (maxY > winH + 16.0 || maxY < winH - safeBottom - bottomSlack) return NO;
    if (!CGRectIntersectsRect(box, win.bounds)) return NO;
    return YES;
}

static BOOL NGCustomViewIsChrome(UIView *view) {
    if (!view) return YES;
    if ([view isKindOfClass:UIVisualEffectView.class]) return YES;
    const char *cname = class_getName(object_getClass(view));
    if (!cname) return NO;
    if (strstr(cname, "_UIBarBackground") != NULL ||
        strstr(cname, "Theseus") != NULL ||
        strstr(cname, "LGTabBar") != NULL ||
        strstr(cname, "LGGlassSurface") != NULL ||
        strstr(cname, "LGSearchGlassButton") != NULL ||
        strstr(cname, "NGSystemTab") != NULL ||
        strcasestr(cname, "Shadow") != NULL ||
        strcasestr(cname, "Separator") != NULL ||
        strcasestr(cname, "Divider") != NULL ||
        strcasestr(cname, "Hairline") != NULL ||
        strcasestr(cname, "Backdrop") != NULL ||
        strcasestr(cname, "BlurView") != NULL ||
        strcasestr(cname, "BackgroundView") != NULL ||
        strcasestr(cname, "BgView") != NULL ||
        strcasestr(cname, "SkinView") != NULL ||
        strcasestr(cname, "Indicator") != NULL) {
        return YES;
    }
    // Thin horizontal divider lines.
    if (view.bounds.size.height <= 2.5 && view.bounds.size.width > 40.0) return YES;
    return NO;
}

static BOOL NGCustomViewIsPlusCandidate(UIView *view) {
    if (!view) return NO;
    NSInteger profile = NGCustomHostProfile();
    if (profile != NGCustomAppTikTok && profile != NGCustomAppHongguo) return NO;
    return NGDouyinViewIsPlusCandidate(view);
}

static BOOL NGCustomViewIsInteractiveSlot(UIView *view) {
    if (!view || view.hidden || view.alpha <= 0.01) return NO;
    if ([view isKindOfClass:UIControl.class]) return YES;
    if ([view isKindOfClass:UICollectionViewCell.class]) return YES;
    const char *cname = class_getName(object_getClass(view));
    if (NGCustomClassNameLooksLikeTabSlot(cname)) return YES;
    for (UIGestureRecognizer *gr in view.gestureRecognizers) {
        if (gr.enabled && [gr isKindOfClass:UITapGestureRecognizer.class]) return YES;
    }
    return NO;
}

static NSArray<UIView *> *NGCustomValidatedControls(UIView *bar, NSMutableArray<UIView *> *controls, NSUInteger maxCount) {
    if (!bar || controls.count < 2 || controls.count > maxCount) return nil;
    CGFloat barW = bar.bounds.size.width;
    CGFloat minBarW = (NGCustomHostProfile() == NGCustomAppTencentVideo) ? 196.0 : 240.0;
    if (!isfinite(barW) || barW < minBarW) return nil;
    [controls sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat ax = [a convertPoint:CGPointMake(CGRectGetMidX(a.bounds), CGRectGetMidY(a.bounds)) toView:bar].x;
        CGFloat bx = [b convertPoint:CGPointMake(CGRectGetMidX(b.bounds), CGRectGetMidY(b.bounds)) toView:bar].x;
        return ax < bx ? NSOrderedAscending : (ax > bx ? NSOrderedDescending : NSOrderedSame);
    }];
    if (bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft) {
        controls = [[controls.reverseObjectEnumerator allObjects] mutableCopy];
    }
    CGFloat minW = CGFLOAT_MAX, maxW = 0.0;
    CGFloat firstMidY = NAN;
    CGFloat prevMidX = NAN;
    CGFloat prevMaxX = -CGFLOAT_MAX;
    CGFloat coveredW = 0.0;
    CGRect insetBounds = CGRectInset(bar.bounds, -6.0, -10.0);
    for (UIView *c in controls) {
        CGRect f = [c convertRect:c.bounds toView:bar];
        if (!isfinite(f.origin.x) || !isfinite(f.origin.y) ||
            !isfinite(f.size.width) || !isfinite(f.size.height)) return nil;
        if (f.size.width < 26.0 || f.size.height < 22.0) return nil;
        CGFloat midX = CGRectGetMidX(f);
        CGFloat midY = CGRectGetMidY(f);
        if (!CGRectContainsPoint(insetBounds, CGPointMake(midX, midY))) return nil;
        if (isfinite(firstMidY) && fabs(midY - firstMidY) > 28.0) return nil;
        if (!isfinite(firstMidY)) firstMidY = midY;
        if (isfinite(prevMidX) && fabs(midX - prevMidX) < 16.0) return nil;
        if (bar.effectiveUserInterfaceLayoutDirection != UIUserInterfaceLayoutDirectionRightToLeft) {
            if (prevMaxX > -1e6 && f.origin.x < prevMaxX - 16.0) return nil;
            prevMaxX = CGRectGetMaxX(f);
        }
        prevMidX = midX;
        if (f.size.width < minW) minW = f.size.width;
        if (f.size.width > maxW) maxW = f.size.width;
        coveredW += f.size.width;
    }
    if (minW <= 0.0 || (maxW / minW) > 2.25) return nil;
    if (coveredW < barW * 0.50) return nil;
    return controls;
}

static NSArray<UIView *> *NGCustomTabControls(UIView *bar) {
    if (!bar || !bar.window || !NGSystemTabIsCustomTargetHost()) return nil;
    NSInteger profile = NGCustomHostProfile();
    NSUInteger maxSlots = (profile == NGCustomAppX || profile == NGCustomAppTencentVideo) ? 6 : 5;
    Class sysBtn = NGTabBarButtonClass();

    // 0a. JDTabBar explicit itemAtIndex: / getItemBtnsCount API.
    if (NGCustomHostProfile() == NGCustomAppJD) {
        SEL cntSel = NSSelectorFromString(@"getItemBtnsCount");
        SEL atSel = NSSelectorFromString(@"itemAtIndex:");
        Method cm = cntSel ? class_getInstanceMethod(object_getClass(bar), cntSel) : NULL;
        Method am = atSel ? class_getInstanceMethod(object_getClass(bar), atSel) : NULL;
        if (cm && am && method_getNumberOfArguments(cm) == 2 && method_getNumberOfArguments(am) == 3) {
            NSInteger cnt = (NSInteger)((long long (*)(id, SEL))objc_msgSend)(bar, cntSel);
            if (cnt >= 2 && cnt <= (NSInteger)maxSlots + 1) {
                NSMutableArray<UIView *> *jdBtns = [NSMutableArray arrayWithCapacity:(NSUInteger)cnt];
                for (NSInteger idx = 0; idx < cnt; ++idx) {
                    id obj = ((id (*)(id, SEL, NSInteger))objc_msgSend)(bar, atSel, idx);
                    if ([obj isKindOfClass:UIView.class]) {
                        UIView *v = (UIView *)obj;
                        if (!v.hidden && v.alpha > 0.01 && !CGRectIsEmpty(v.bounds)) [jdBtns addObject:v];
                    }
                }
                NSArray<UIView *> *validJD = NGCustomValidatedControls(bar, jdBtns, maxSlots);
                if (validJD) return validJD;
            }
        }
    }

    if (profile == NGCustomAppMeituan) {
        SEL sel = NSSelectorFromString(@"itemViews");
        Method method = class_getInstanceMethod(object_getClass(bar), sel);
        char ret[16] = {0};
        if (method && method_getNumberOfArguments(method) == 2) method_getReturnType(method, ret, sizeof(ret));
        id value = ret[0] == '@' ? ((id (*)(id, SEL))objc_msgSend)(bar, sel) : nil;
        if ([value isKindOfClass:NSArray.class]) {
            NSArray *items = value;
            if (items.count >= 3 && items.count <= maxSlots) {
                NSMutableArray<UIView *> *views = [NSMutableArray arrayWithCapacity:items.count];
                for (id v in items) {
                    if (![v isKindOfClass:UIView.class] || ![(UIView *)v isDescendantOfView:bar] ||
                        ((UIView *)v).hidden || ((UIView *)v).alpha <= 0.01) break;
                    [views addObject:v];
                }
                if (views.count == items.count) {
                    NSArray<UIView *> *checked = NGCustomValidatedControls(bar, [views mutableCopy], maxSlots);
                    if (checked) return views; // Keep the native itemViews indices.
                }
            }
        }
    }

    // 0b. Binary-verified custom slot subclasses (TTKTabBarButton, ESTabBarItemContainer,
    // ESTabbarButton, JDTabBarButton, SSTabBarButton, PFBGroupTabBar*ItemView, AMNewTabBarItemView, IndexTabControl).
    {
        NSMutableArray<UIView *> *known = [NSMutableArray arrayWithCapacity:maxSlots];
        NSMutableArray<UIView *> *kq = [bar.subviews mutableCopy];
        for (NSUInteger i = 0; i < kq.count && i < 160; ++i) {
            UIView *sub = kq[i];
            if (sub.hidden || sub.alpha <= 0.01) continue;
            if (NGCustomViewIsChrome(sub) || NGCustomViewIsPreservedAccessory(sub, bar)) continue;
            if (NGCustomViewIsPlusCandidate(sub)) continue;
            if (NGCustomIsKnownSlotClass(object_getClass(sub))) {
                CGRect f = [sub convertRect:sub.bounds toView:bar];
                if (f.size.width >= 24.0 && f.size.width < bar.bounds.size.width * 0.65 && f.size.height >= 20.0) {
                    [known addObject:sub];
                    continue;
                }
            }
            if (kq.count + sub.subviews.count <= 160) [kq addObjectsFromArray:sub.subviews];
        }
        // Include any visible non-overlapping sibling tab in the same parent row (e.g. Meituan's 4th "我的" tab
        // whose class name differs from the first 3 known slot subclasses).
        if (known.count >= 2 && known.count < maxSlots) {
            UIView *slotParent = known.firstObject.superview;
            BOOL sameParent = (slotParent != nil);
            for (UIView *k in known) {
                if (k.superview != slotParent) { sameParent = NO; break; }
            }
            if (sameParent) {
                CGFloat refMinY = CGFLOAT_MAX, refMaxY = -CGFLOAT_MAX, refAvgW = 0.0;
                for (UIView *k in known) {
                    CGRect kf = [k convertRect:k.bounds toView:bar];
                    if (CGRectGetMinY(kf) < refMinY) refMinY = CGRectGetMinY(kf);
                    if (CGRectGetMaxY(kf) > refMaxY) refMaxY = CGRectGetMaxY(kf);
                    refAvgW += kf.size.width;
                }
                refAvgW /= (CGFloat)known.count;
                for (UIView *sib in slotParent.subviews) {
                    if ([known containsObject:sib] || sib.hidden || sib.alpha <= 0.01) continue;
                    if (NGCustomViewIsChrome(sib) || NGCustomViewIsPreservedAccessory(sib, bar) || NGCustomViewIsPlusCandidate(sib)) continue;
                    if (sysBtn && [sib isKindOfClass:sysBtn]) continue;
                    CGRect sf = [sib convertRect:sib.bounds toView:bar];
                    if (sf.size.width < MAX(24.0, refAvgW * 0.45) || sf.size.width > MIN(bar.bounds.size.width * 0.65, refAvgW * 2.1)) continue;
                    if (sf.size.height < 20.0 || CGRectGetMidY(sf) < refMinY - 12.0 || CGRectGetMidY(sf) > refMaxY + 12.0) continue;
                    BOOL overlaps = NO;
                    for (UIView *k in known) {
                        CGRect kf = [k convertRect:k.bounds toView:bar];
                        if (CGRectIntersectsRect(CGRectInset(kf, 6.0, 2.0), CGRectInset(sf, 6.0, 2.0))) {
                            overlaps = YES;
                            break;
                        }
                    }
                    if (!overlaps && (NGCustomViewIsInteractiveSlot(sib) || sib.subviews.count > 0)) {
                        [known addObject:sib];
                    }
                }
            }
        }
        NSArray<UIView *> *validKnown = NGCustomValidatedControls(bar, known, maxSlots);
        if (validKnown) {
            CGFloat totalW = 0.0;
            for (UIView *v in validKnown) totalW += [v convertRect:v.bounds toView:bar].size.width;
            // Only short-circuit if known slots cover >= 78% of bar width (or TikTok/Hongguo with + button excluded).
            BOOL hasPlus = (NGCustomHostProfile() == NGCustomAppTikTok || NGCustomHostProfile() == NGCustomAppHongguo);
            if (hasPlus || totalW >= bar.bounds.size.width * (profile == NGCustomAppMeituan ? 0.90 : 0.78)) {
                return validKnown;
            }
        }
    }

    // 1. Check explicit tabViews / tabButtons / itemViews / buttons arrays exposed on bar or its VC.
    static NSArray<NSString *> *arraySels;
    static dispatch_once_t selOnce;
    dispatch_once(&selOnce, ^{
        arraySels = @[@"tabViews", @"tabButtons", @"tabBarButtons", @"itemViews", @"tabItems", @"buttons"];
    });
    id sources[2] = { bar, nil };
    UIResponder *resp = bar.nextResponder;
    for (int hop = 0; resp && hop < 6; ++hop) {
        if ([resp isKindOfClass:UIViewController.class]) { sources[1] = resp; break; }
        resp = resp.nextResponder;
    }
    for (int s = 0; s < 2; ++s) {
        id src = sources[s];
        if (!src) continue;
        for (NSString *name in arraySels) {
            SEL sel = NSSelectorFromString(name);
            Method m = sel ? class_getInstanceMethod(object_getClass(src), sel) : NULL;
            if (!m || method_getNumberOfArguments(m) != 2) continue;
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] != '@') continue;
            id arrObj = ((id (*)(id, SEL))objc_msgSend)(src, sel);
            if (![arrObj isKindOfClass:NSArray.class]) continue;
            NSArray *arr = (NSArray *)arrObj;
            if (arr.count < 2 || arr.count > maxSlots + 1) continue;
            NSMutableArray<UIView *> *found = [NSMutableArray arrayWithCapacity:arr.count];
            for (id elem in arr) {
                if (![elem isKindOfClass:UIView.class]) continue;
                UIView *v = (UIView *)elem;
                if (v.hidden || v.alpha <= 0.01 || CGRectIsEmpty(v.bounds)) continue;
                if (![v isDescendantOfView:bar]) continue;
                if (NGCustomViewIsPlusCandidate(v)) continue;
                [found addObject:v];
            }
            NSArray<UIView *> *valid = NGCustomValidatedControls(bar, found, maxSlots);
            if (valid) return valid;
        }
    }

    // 2. BFS inside bar for interactive slot views (UIControl / TabItem / TabView / UICollectionViewCell / tap-gesture view).
    NSMutableArray<UIView *> *slots = [NSMutableArray arrayWithCapacity:maxSlots];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithCapacity:32];
    NSMutableArray<NSNumber *> *depths = [NSMutableArray arrayWithCapacity:32];
    for (UIView *sub in bar.subviews) {
        [queue addObject:sub];
        [depths addObject:@(1)];
    }
    for (NSUInteger i = 0; i < queue.count && i < 192; ++i) {
        UIView *sub = queue[i];
        NSInteger depth = depths[i].integerValue;
        if (sub.hidden || sub.alpha <= 0.01) continue;
        if (NGCustomViewIsChrome(sub)) continue;
        if (sysBtn && [sub isKindOfClass:sysBtn]) continue;
        if (NGCustomViewIsPlusCandidate(sub)) continue;
        if (NGCustomViewIsInteractiveSlot(sub)) {
            CGRect f = [sub convertRect:sub.bounds toView:bar];
            // Skip full-bar wrapper views (e.g. a container spanning >= 85% width with a tap gesture).
            if (f.size.width >= 26.0 && f.size.width < bar.bounds.size.width * 0.65 && f.size.height >= 22.0) {
                [slots addObject:sub];
                continue;
            }
        }
        NSInteger maxSlotDepth = (profile == NGCustomAppTencentVideo) ? 7 : 4;
        if (depth < maxSlotDepth && queue.count + sub.subviews.count <= 192) {
            for (UIView *child in sub.subviews) {
                [queue addObject:child];
                [depths addObject:@(depth + 1)];
            }
        }
    }
    NSArray<UIView *> *validSlots = NGCustomValidatedControls(bar, slots, maxSlots);
    if (validSlots) return validSlots;

    // 3. Uniform side-by-side non-chrome children (for bars using a single bar-level tap gesture / touchesEnded
    // or KMM/Kuikly nested flex-row containers like Tencent Video).
    NSMutableArray<UIView *> *containers = [NSMutableArray arrayWithObject:bar];
    NSMutableArray<NSNumber *> *cDepths = [NSMutableArray arrayWithObject:@(0)];
    NSInteger maxRowDepth = (profile == NGCustomAppTencentVideo) ? 6 : 2;
    CGFloat minContainerW = (profile == NGCustomAppTencentVideo) ? (bar.bounds.size.width * 0.65) : (bar.bounds.size.width * 0.85);
    for (NSUInteger ci = 0; ci < containers.count && containers.count < 48; ++ci) {
        UIView *cur = containers[ci];
        NSInteger cd = cDepths[ci].integerValue;
        if (cd >= maxRowDepth) continue;
        for (UIView *sub in cur.subviews) {
            if (sub.hidden || sub.alpha <= 0.01 || NGCustomViewIsChrome(sub)) continue;
            if ([sub isKindOfClass:UILabel.class] || [sub isKindOfClass:UIImageView.class]) continue;
            CGRect sf = [sub convertRect:sub.bounds toView:bar];
            if (sf.size.width >= minContainerW && sub.subviews.count >= 1 && sub.subviews.count <= maxSlots + 4) {
                [containers addObject:sub];
                [cDepths addObject:@(cd + 1)];
                if (containers.count >= 48) break;
            }
        }
    }
    for (UIView *c in containers) {
        NSMutableArray<UIView *> *row = [NSMutableArray arrayWithCapacity:maxSlots];
        for (UIView *sub in c.subviews) {
            if (sub.hidden || sub.alpha <= 0.01 || NGCustomViewIsChrome(sub)) continue;
            if (sysBtn && [sub isKindOfClass:sysBtn]) continue;
            if (NGCustomViewIsPlusCandidate(sub)) continue;
            if ([sub isKindOfClass:UILabel.class] || [sub isKindOfClass:UIImageView.class]) continue;
            CGRect f = [sub convertRect:sub.bounds toView:bar];
            if (f.size.width >= 28.0 && f.size.width < bar.bounds.size.width * 0.60 && f.size.height >= 24.0) {
                [row addObject:sub];
            }
        }
        NSArray<UIView *> *validRow = NGCustomValidatedControls(bar, row, maxSlots);
        if (validRow) return validRow;
    }
    return nil;
}

static UIView *NGCustomControllerTabBarCandidate(UIViewController *rootVC) {
    if (!rootVC) return nil;
    static NSArray<NSString *> *propNames;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        propNames = @[
            @"customTabBar", @"groupTabBarView", @"mainTabBar", @"tabBarView", @"tabbarView",
            @"bottomTabBar", @"realTabBar", @"ssTabBar", @"jdTabBar", @"mtTabBar",
            @"pddTabBar", @"tbTabBar", @"nmTabBar", @"ctTabBar", @"tctTabBar",
            @"qlTabBar", @"qnbTabBar", @"floatTabBar", @"kmmTabBar", @"customTabbar", @"bottomBar", @"tabBar",
        ];
    });
    NSMutableArray<UIViewController *> *vcs = [NSMutableArray arrayWithObject:rootVC];
    for (NSUInteger i = 0; i < vcs.count && i < 24; ++i) {
        UIViewController *vc = vcs[i];
        // Check custom bar properties FIRST so controllers subclassing UITabBarController
        // (e.g. Hongguo SSTabBarController:CYLTabBarController, Meituan PFBGroupTabBarController)
        // never short-circuit onto a hidden/empty system UITabBar.
        for (NSString *name in propNames) {
            SEL sel = NSSelectorFromString(name);
            Method m = sel ? class_getInstanceMethod(object_getClass(vc), sel) : NULL;
            if (!m || method_getNumberOfArguments(m) != 2) continue;
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] != '@') continue;
            id obj = ((id (*)(id, SEL))objc_msgSend)(vc, sel);
            if ([obj isKindOfClass:UIView.class] && ((UIView *)obj).window != nil) {
                UIView *cand = (UIView *)obj;
                if (cand.hidden || cand.alpha <= 0.01) continue;
                const char *cname = class_getName(object_getClass(cand));
                if (!NGCustomClassNameBlacklisted(cname) &&
                    NGCustomViewHasBarGeometry(cand, cand.window) &&
                    NGCustomTabControls(cand) != nil) {
                    return cand;
                }
            }
        }
        if ([vc isKindOfClass:UITabBarController.class]) {
            UITabBar *tb = ((UITabBarController *)vc).tabBar;
            if (tb.window && !tb.hidden && tb.alpha > 0.01 &&
                NGCustomViewHasBarGeometry(tb, tb.window) &&
                NGCustomTabControls(tb) != nil) {
                return tb;
            }
        }
        if ([vc isKindOfClass:UINavigationController.class]) {
            UIViewController *first = ((UINavigationController *)vc).viewControllers.firstObject;
            if (first && ![vcs containsObject:first]) [vcs addObject:first];
        }
        for (UIViewController *child in vc.childViewControllers) {
            if (vcs.count < 24 && ![vcs containsObject:child]) [vcs addObject:child];
        }
    }
    return nil;
}

static void NGCustomLogOnce(UIView *bar, NSArray<UIView *> *controls, UIView *plus, BOOL dark) {
    static BOOL gLogged = NO;
    if (gLogged || !bar) return;
    gLogged = YES;
    NSString *barCls = NSStringFromClass(object_getClass(bar));
    NSString *slotCls = controls.firstObject ? NSStringFromClass(object_getClass(controls.firstObject)) : @"none";
    NSString *superCls = bar.superview ? NSStringFromClass(object_getClass(bar.superview)) : @"nil";
    NSString *note = [NSString stringWithFormat:@"custom-bar:profile=%ld,cls=%@,slot=%@,n=%lu,plus=%d,dark=%d,super=%@",
                      (long)NGCustomHostProfile(), barCls, slotCls,
                      (unsigned long)controls.count, plus != nil ? 1 : 0, dark ? 1 : 0, superCls];
    NGSystemTabNote(note, bar);
}

UIView * _Nullable NGSystemTabFindCustomBarInWindow(UIWindow *window) {
    if (!window || !NGSystemTabIsCustomTargetHost()) return nil;
    if (NGSystemTabIsDouyinHost() && NGDouyinActiveBar && NGDouyinActiveBar.window == window) {
        return nil;
    }

    // Fast path 1: already verified active bar in this window.
    UIView *active = NGCustomActiveBar;
    if (active && active.window == window && !active.hidden && active.alpha > 0.01 &&
        NGCustomViewHasBarGeometry(active, window)) {
        return active;
    }

    // Fast path 2: root view controller's exposed tabBar / customTabBar / tabBarView.
    UIView *vcCand = NGCustomControllerTabBarCandidate(window.rootViewController);
    if (vcCand && vcCand.window == window && !NGSystemTabIsDouyinBar(vcCand)) {
        objc_setAssociatedObject(vcCand, &NGCustomBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return vcCand;
    }

    // Fast path 3: reverse-order BFS (tab bars sit on top at the end of subviews)
    // while pruning massive feed UIScrollView/UITableView/UICollectionView subtrees.
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:window];
    NSMutableArray<NSNumber *> *depths = [NSMutableArray arrayWithObject:@(0)];
    UIView *bestNamed = nil;
    NSInteger bestNamedDepth = -1;
    UIView *bestGeneric = nil;
    NSInteger bestGenericDepth = -1;

    NSInteger maxWinDepth = (NGCustomHostProfile() == NGCustomAppTencentVideo) ? 28 : 20;
    NSUInteger maxWinQueue = (NGCustomHostProfile() == NGCustomAppTencentVideo) ? 2560 : 1536;
    for (NSUInteger i = 0; i < queue.count && i < maxWinQueue; ++i) {
        UIView *view = queue[i];
        NSInteger depth = depths[i].integerValue;
        if (view != window) {
            if (view.hidden || view.alpha <= 0.01) continue;
            const char *cname = class_getName(object_getClass(view));
            if (NGCustomClassNameBlacklisted(cname)) continue;
            if (NGSystemTabIsDouyinBar(view)) continue;

            if (NGCustomViewHasBarGeometry(view, window) &&
                !NGCustomViewHasDisqualifyingDescendant(view) &&
                !NGCustomViewIsInPushedDetailController(view)) {
                BOOL isExactKnown = NGCustomIsKnownBarClass(object_getClass(view)) ||
                                    (NGCustomVerifiedBarClass && [view isKindOfClass:NGCustomVerifiedBarClass]);
                BOOL namedLikeTabBar = isExactKnown || [view isKindOfClass:UITabBar.class] ||
                                       NGCustomClassNameLooksLikeTabBar(cname);
                NSArray<UIView *> *slots = NGCustomTabControls(view);
                if (slots) {
                    BOOL slotNamed = NO;
                    for (UIView *sl in slots) {
                        Class slCls = object_getClass(sl);
                        if (NGCustomIsKnownSlotClass(slCls) || NGCustomClassNameLooksLikeTabSlot(class_getName(slCls))) {
                            slotNamed = YES;
                            break;
                        }
                    }
                    if (isExactKnown) {
                        objc_setAssociatedObject(view, &NGCustomBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        return view;
                    }
                    if (namedLikeTabBar || slotNamed) {
                        if (depth >= bestNamedDepth) {
                            bestNamed = view;
                            bestNamedDepth = depth;
                        }
                    } else if (!NGCustomVerifiedBarClass && slots.count >= 3 && depth >= bestGenericDepth) {
                        bestGeneric = view;
                        bestGenericDepth = depth;
                    }
                }
            }
            // Do not descend into massive scrollable feed lists (JD/Meituan/Taobao/Hongguo home feeds).
            if ([view isKindOfClass:UIScrollView.class] && !NGCustomClassNameLooksLikeTabBar(cname)) {
                continue;
            }
        }
        if (depth < maxWinDepth && queue.count < maxWinQueue) {
            NSArray<UIView *> *subs = view.subviews;
            for (NSInteger si = (NSInteger)subs.count - 1; si >= 0 && queue.count < maxWinQueue; --si) {
                [queue addObject:subs[(NSUInteger)si]];
                [depths addObject:@(depth + 1)];
            }
        }
    }
    UIView *winner = bestNamed ?: bestGeneric;
    // If the matched bar is a plain system base class (e.g. Tongcheng UIScrollView inside TCTSlideTab),
    // promote to its enclosing custom container when geometry & slots still match.
    if (winner && NGCustomIsForbiddenSystemBaseClass(object_getClass(winner))) {
        UIView *parent = winner.superview;
        if (parent && parent != window &&
            !NGCustomIsForbiddenSystemBaseClass(object_getClass(parent)) &&
            !NGCustomClassNameBlacklisted(class_getName(object_getClass(parent))) &&
            NGCustomViewHasBarGeometry(parent, window) &&
            NGCustomTabControls(parent) != nil) {
            winner = parent;
        }
    }
    if (winner) {
        objc_setAssociatedObject(winner, &NGCustomBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return winner;
}

UIView * _Nullable NGSystemTabCustomPlusButton(UIView *bar) {
    if (!bar || !bar.window || !NGSystemTabIsCustomBar(bar)) return nil;
    NSInteger profile = NGCustomHostProfile();
    if (profile != NGCustomAppTikTok && profile != NGCustomAppHongguo) return nil;
    NSMutableArray<UIView *> *queue = [bar.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 128; ++i) {
        UIView *sub = queue[i];
        if (sub.hidden || sub.alpha <= 0.01 || NGCustomViewIsChrome(sub)) continue;
        if (NGCustomViewIsPlusCandidate(sub) && !CGRectIsEmpty(sub.bounds) && NGDouyinViewHasInteractiveAction(sub)) {
            return sub;
        }
        if (queue.count + sub.subviews.count <= 128) [queue addObjectsFromArray:sub.subviews];
    }
    return nil;
}

BOOL NGActivateCustomPlusButton(UIView *bar) {
    if (!NSThread.isMainThread || NGSystemTabIsCapturing() || !NGSystemTabIsCustomBar(bar)) return NO;
    UIView *plus = NGSystemTabCustomPlusButton(bar);
    if (!plus || !plus.window) return NO;

    // 1. Direct UIControl target-action on plus container itself (matches proven Douyin + path).
    if ([plus isKindOfClass:UIControl.class] && plus.userInteractionEnabled) {
        UIControl *ctrl = (UIControl *)plus;
        if (ctrl.enabled && ctrl.allTargets.count > 0) {
            UIControlEvents ev = NGDouyinActivationEvents(ctrl);
            if (ev) {
                [ctrl sendActionsForControlEvents:ev];
                return YES;
            }
        }
    }
    // 2. Inner UIControl / UIButton with real target-actions.
    NSMutableArray<UIView *> *q = [plus.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
        UIView *sub = q[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        if ([sub isKindOfClass:UIControl.class]) {
            UIControl *ctrl = (UIControl *)sub;
            if (ctrl.enabled && ctrl.userInteractionEnabled && ctrl.allTargets.count > 0) {
                UIControlEvents ev = NGDouyinActivationEvents(ctrl);
                if (ev) {
                    [ctrl sendActionsForControlEvents:ev];
                    return YES;
                }
            }
        }
        if (q.count + sub.subviews.count <= 48) [q addObjectsFromArray:sub.subviews];
    }
    // 3. Single-tap gesture recognizer targets on plus or its subviews.
    if (NGInvokeTapGestureTargets(plus)) return YES;
    // 4. Controller plus/camera/publish callbacks (TikTok TTKTabBarController / AWETabBarController / Hongguo).
    UIResponder *r = bar.nextResponder;
    for (int hop = 0; r && hop < 10; ++hop) {
        if ([r isKindOfClass:UIViewController.class] || [r isKindOfClass:UIView.class]) {
            SEL tbtSel = NSSelectorFromString(@"tabBarButtonDidTouchUpInside:gestureRecognizer:");
            Method tbtm = tbtSel ? class_getInstanceMethod(object_getClass(r), tbtSel) : NULL;
            if (tbtm && method_getNumberOfArguments(tbtm) == 4) {
                id tapGes = nil;
                for (UIGestureRecognizer *gr in plus.gestureRecognizers) {
                    if ([gr isKindOfClass:UITapGestureRecognizer.class]) { tapGes = gr; break; }
                }
                ((void (*)(id, SEL, id, id))objc_msgSend)(r, tbtSel, plus, tapGes);
                return YES;
            }
            NSArray<NSString *> *oneArgSels = @[
                @"plusTabBarButtonDidClick:", @"didClickPlusButton:", @"onPlusButtonClick:",
                @"cameraButtonClicked:", @"didTapCameraButton:", @"publishButtonClicked:",
                @"handlePlusButtonTap:", @"onClickPublishButton:",
            ];
            for (NSString *sn in oneArgSels) {
                SEL sel = NSSelectorFromString(sn);
                Method m = sel ? class_getInstanceMethod(object_getClass(r), sel) : NULL;
                if (m && method_getNumberOfArguments(m) == 3) {
                    char ret[16] = {0};
                    method_getReturnType(m, ret, sizeof(ret));
                    if (ret[0] == 'v') {
                        ((void (*)(id, SEL, id))objc_msgSend)(r, sel, plus);
                        return YES;
                    }
                }
            }
            NSArray<NSString *> *zeroArgSels = @[
                @"plusTabBarButtonDidClick", @"didClickPlusButton", @"onPlusButtonClick",
                @"cameraButtonClicked", @"publishButtonClicked",
            ];
            for (NSString *sn in zeroArgSels) {
                SEL sel = NSSelectorFromString(sn);
                Method m = sel ? class_getInstanceMethod(object_getClass(r), sel) : NULL;
                if (m && method_getNumberOfArguments(m) == 2) {
                    char ret[16] = {0};
                    method_getReturnType(m, ret, sizeof(ret));
                    if (ret[0] == 'v') {
                        ((void (*)(id, SEL))objc_msgSend)(r, sel);
                        return YES;
                    }
                }
            }
        }
        r = r.nextResponder;
    }
    // 5. Fallback to TTKTabBarButton onTouchUpInside: / generic activation.
    return NGCustomActivateControl(bar, plus, -1);
}

BOOL NGSystemTabCustomBarIsSlim(UIView *bar) {
    if (!bar) return NO;
    if (NGSystemTabIsDouyinBar(bar)) return YES;
    NSInteger profile = NGCustomHostProfile();
    if (profile == NGCustomAppX || profile == NGCustomAppTikTok || profile == NGCustomAppNetEase) return YES;
    if (profile == NGCustomAppHongguo || profile == NGCustomAppSodaMusic) {
        return NGSystemTabCustomBarWantsTextOnly(bar);
    }
    return NO;
}

BOOL NGSystemTabCustomBarWantsTextOnly(UIView *bar) {
    if (!bar || !NGSystemTabIsCustomBar(bar)) return NO;
    NSInteger profile = NGCustomHostProfile();
    if (profile != NGCustomAppTikTok && profile != NGCustomAppHongguo && profile != NGCustomAppSodaMusic) {
        return NO;
    }
    NSArray<UIView *> *controls = NGCustomTabControls(bar);
    if (controls.count < 2) return NO;
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = 3.0;
    NSUInteger withTitle = 0, withImage = 0;
    for (UIView *c in controls) {
        if (NGCustomButtonTitle(c, nil).length > 0) withTitle++;
        if (NGTabExtractImageFromSubtree(c, MAX(c.bounds.size.width, 64.0), scale, NO) != nil) withImage++;
    }
    return withTitle >= controls.count && withImage == 0;
}

static BOOL NGImageIsMulticolor(UIImage *image) {
    CGImageRef cg = image.CGImage;
    if (!cg) return NO;
    const size_t w = 16, h = 16;
    uint8_t buf[16 * 16 * 4];
    memset(buf, 0, sizeof(buf));
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, w, h, 8, w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NO;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(ctx);

    NSUInteger opaqueCount = 0;
    NSUInteger chromaCount = 0;
    BOOL hasRed = NO, hasGreen = NO, hasBlue = NO;
    CGFloat minLuma = 1.0, maxLuma = 0.0;
    for (size_t i = 0; i < w * h; ++i) {
        uint8_t a = buf[i * 4 + 3];
        if (a < 48) continue;
        opaqueCount++;
        CGFloat af = (CGFloat)a / 255.0;
        CGFloat r = MIN(1.0, ((CGFloat)buf[i * 4 + 0] / 255.0) / af);
        CGFloat g = MIN(1.0, ((CGFloat)buf[i * 4 + 1] / 255.0) / af);
        CGFloat b = MIN(1.0, ((CGFloat)buf[i * 4 + 2] / 255.0) / af);
        CGFloat mx = MAX(r, MAX(g, b));
        CGFloat mn = MIN(r, MIN(g, b));
        CGFloat luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        if (luma < minLuma) minLuma = luma;
        if (luma > maxLuma) maxLuma = luma;
        if ((mx - mn) > 0.24) {
            chromaCount++;
            if (r > g + 0.18 && r > b + 0.18) hasRed = YES;
            if (g > r + 0.18 && g > b + 0.18) hasGreen = YES;
            if (b > r + 0.18 && b > g + 0.18) hasBlue = YES;
        }
    }
    if (opaqueCount == 0) return NO;
    int hueBuckets = (hasRed ? 1 : 0) + (hasGreen ? 1 : 0) + (hasBlue ? 1 : 0);
    if (hueBuckets >= 2) return YES;
    // Brand-colored single-hue filled icons (e.g. Taobao orange Home badge, JD red, Meituan yellow)
    // must preserve original colors rather than being flattened into a solid system-blue template blob.
    if (chromaCount >= MAX((NSUInteger)6, opaqueCount / 5) &&
        ((maxLuma - minLuma) > 0.05 || chromaCount * 2 >= opaqueCount)) {
        return YES;
    }
    return NO;
}

static char NGCustomNormIconCacheKey;

static UIImage *NGCustomNormalizeIconImage(UIImage *image) {
    if (!image || image.isSymbolImage) return image;
    UIImage *cached = objc_getAssociatedObject(image, &NGCustomNormIconCacheKey);
    if (cached) return cached;
    CGImageRef cg = image.CGImage;
    if (!cg) return image;
    size_t iw = CGImageGetWidth(cg);
    size_t ih = CGImageGetHeight(cg);
    if (iw < 16 || ih < 16 || iw > 512 || ih > 512) return image;
    // Sample onto a small alpha grid (up to 64x64) to detect excessive transparent margins fast.
    size_t sw = MIN(iw, (size_t)64);
    size_t sh = MIN(ih, (size_t)64);
    uint8_t *buf = (uint8_t *)calloc(sw * sh, 1);
    if (!buf) return image;
    CGContextRef ctx = CGBitmapContextCreate(buf, sw, sh, 8, sw, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    if (!ctx) { free(buf); return image; }
    CGContextDrawImage(ctx, CGRectMake(0, 0, sw, sh), cg);
    CGContextRelease(ctx);
    size_t minX = sw, minY = sh, maxX = 0, maxY = 0;
    BOOL found = NO;
    for (size_t y = 0; y < sh; ++y) {
        for (size_t x = 0; x < sw; ++x) {
            if (buf[y * sw + x] >= 16) {
                found = YES;
                if (x < minX) minX = x;
                if (y < minY) minY = y;
                if (x > maxX) maxX = x;
                if (y > maxY) maxY = y;
            }
        }
    }
    free(buf);
    if (!found) return image;
    size_t cw = maxX - minX + 1;
    size_t ch = maxY - minY + 1;
    // Only trim when transparent padding eats >= 18% of width or height (e.g. JD / Taobao padded canvases).
    if (cw < 4 || ch < 4 || (cw * 100 >= sw * 82 && ch * 100 >= sh * 82)) {
        objc_setAssociatedObject(image, &NGCustomNormIconCacheKey, image, OBJC_ASSOCIATION_ASSIGN);
        return image;
    }
    CGFloat rx = (CGFloat)iw / (CGFloat)sw;
    CGFloat ry = (CGFloat)ih / (CGFloat)sh;
    CGFloat cropX = floor((CGFloat)minX * rx);
    CGFloat cropY = floor((CGFloat)minY * ry);
    CGFloat cropW = ceil((CGFloat)cw * rx);
    CGFloat cropH = ceil((CGFloat)ch * ry);
    // Keep a gentle 6% breathing margin so icons fill ~24pt inside 28pt iconBox without touching the title.
    CGFloat padX = ceil(cropW * 0.06);
    CGFloat padY = ceil(cropH * 0.06);
    cropX = MAX(0.0, cropX - padX);
    cropY = MAX(0.0, cropY - padY);
    cropW = MIN((CGFloat)iw - cropX, cropW + padX * 2.0);
    cropH = MIN((CGFloat)ih - cropY, cropH + padY * 2.0);
    if (cropW < 8.0 || cropH < 8.0) return image;
    CGImageRef cropped = CGImageCreateWithImageInRect(cg, CGRectMake(cropX, cropY, cropW, cropH));
    if (!cropped) return image;
    UIImage *outImg = [UIImage imageWithCGImage:cropped scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(cropped);
    if (outImg) {
        outImg = [outImg imageWithRenderingMode:image.renderingMode];
        objc_setAssociatedObject(image, &NGCustomNormIconCacheKey, outImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return outImg;
    }
    return image;
}

static UIImage *NGCustomExtractXTabIcon(UIView *control, BOOL selected) {
    if (!control) return nil;
    // 1. Check explicit T1TabView / XNavigation icon imageView properties first.
    NSArray<NSString *> *props = @[@"imageView", @"iconImageView", @"iconView", @"tabImageView", @"glyphImageView"];
    for (NSString *prop in props) {
        SEL sel = NSSelectorFromString(prop);
        Method m = sel ? class_getInstanceMethod(object_getClass(control), sel) : NULL;
        if (!m || method_getNumberOfArguments(m) != 2) continue;
        char ret[16] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        if (ret[0] != '@') continue;
        id obj = ((id (*)(id, SEL))objc_msgSend)(control, sel);
        if ([obj isKindOfClass:UIImageView.class]) {
            UIImageView *iv = (UIImageView *)obj;
            if (NGTabViewLooksLikeDotOrBadge(iv)) continue;
            UIImage *img = NGTabImageFromImageView(iv, selected);
            if (img && !NGImageIsSolidDisc(img)) return img;
        }
    }
    // 2. Pick the largest visible non-badge, non-solid-disc UIImageView inside the slot.
    UIImage *bestImg = nil;
    CGFloat bestArea = 0.0;
    NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
        UIView *v = q[i];
        if (v.hidden || v.alpha <= 0.01 || NGTabViewLooksLikeDotOrBadge(v)) continue;
        if ([v isKindOfClass:UIImageView.class]) {
            UIImageView *iv = (UIImageView *)v;
            CGFloat area = iv.bounds.size.width * iv.bounds.size.height;
            if (iv.bounds.size.width >= 16.0 && iv.bounds.size.height >= 16.0 && area > bestArea) {
                UIImage *img = NGTabImageFromImageView(iv, selected);
                if (img && !NGImageIsSolidDisc(img)) {
                    bestImg = img;
                    bestArea = area;
                }
            }
        }
        if (q.count + v.subviews.count <= 48) [q addObjectsFromArray:v.subviews];
    }
    return bestImg;
}

static UIImage *NGCustomRenderGlyphLabel(UILabel *label, CGFloat scale) {
    if (!label || label.hidden || label.alpha <= 0.01) return nil;
    NSString *text = label.text;
    if (text.length == 0 || text.length > 2) return nil;
    UIFont *font = label.font;
    if (!font || font.pointSize < 16.0) return nil;
    unichar ch = [text characterAtIndex:0];
    BOOL isPUA = (ch >= 0xE000 && ch <= 0xF8FF);
    if (!isPUA && font.pointSize < 20.0) return nil;
    CGSize sz = CGSizeMake(28.0, 28.0);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    fmt.scale = (isfinite(scale) && scale > 0.0) ? scale : 3.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        (void)ctx;
        NSDictionary *attrs = @{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: UIColor.whiteColor,
        };
        CGSize m = [text sizeWithAttributes:attrs];
        CGRect r = CGRectMake((sz.width - m.width) * 0.5, (sz.height - m.height) * 0.5, m.width, m.height);
        [text drawInRect:r withAttributes:attrs];
    }];
    return NGSystemTabImageIsVisible(img) ? [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : nil;
}

static UIImage *NGCustomApplyImageRenderingMode(UIImage *image, BOOL forceTemplate) {
    if (!image) return nil;
    UIImage *norm = NGCustomNormalizeIconImage(image) ?: image;
    if (forceTemplate) return [norm imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (NGImageIsMulticolor(norm)) {
        return [norm imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    return [norm imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

UIImage * _Nullable NGSystemTabSanitizeIconImage(UIView *bar,
                                                 UIView *control,
                                                 UIImage * _Nullable image,
                                                 UIImage * _Nullable fallbackImage,
                                                 NSInteger index,
                                                 NSInteger count,
                                                 BOOL selected) {
    if (!image && !fallbackImage) return nil;
    image = image ?: fallbackImage;
    NSInteger profile = NGCustomHostProfile();
    if (profile != NGCustomAppTaobao && profile != NGCustomAppX) return image;
    if (!NGImageIsPlainSolidDisc(image)) return image;

    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;

    // 1. Try compositing control's icon container WITH PUA icon-font UILabels preserved (captures Taobao orange circle + white "淘").
    if (control) {
        NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
        UIImage *glyphFallback = nil;
        for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
            UIView *v = q[i];
            if (v.hidden || v.alpha <= 0.01 || NGTabViewLooksLikeDotOrBadge(v)) continue;
            if ([v isKindOfClass:UILabel.class]) {
                if (!glyphFallback && NGTabLabelIsIconGlyph((UILabel *)v)) {
                    glyphFallback = NGCustomRenderGlyphLabel((UILabel *)v, scale);
                }
                continue;
            }
            if ([v isKindOfClass:UIImageView.class]) {
                UIImage *ivImg = NGTabImageFromImageView((UIImageView *)v, selected);
                if (ivImg && !NGImageIsPlainSolidDisc(ivImg)) {
                    return NGCustomApplyImageRenderingMode(ivImg, profile == NGCustomAppX);
                }
            }
            if (v.bounds.size.width >= 18.0 && v.bounds.size.width <= 56.0 &&
                v.bounds.size.height >= 18.0 && v.bounds.size.height <= 56.0 &&
                v.subviews.count > 0) {
                UIImage *comp = NGTabSnapshotIconView(v, scale);
                if (comp && !NGImageIsPlainSolidDisc(comp)) {
                    return NGCustomApplyImageRenderingMode(comp, profile == NGCustomAppX);
                }
            }
            if (q.count + v.subviews.count <= 48) [q addObjectsFromArray:v.subviews];
        }
        // Try compositing the upper icon portion of control itself (hiding title text labels, preserving PUA glyphs + layered views).
        if (control.bounds.size.width >= 20.0 && control.bounds.size.width <= 96.0 &&
            control.bounds.size.height >= 20.0 && control.bounds.size.height <= 80.0) {
            UIImage *snapped = NGSystemTabBarIconForTab(bar, control, index, count);
            if (snapped && !NGImageIsPlainSolidDisc(snapped)) {
                return NGCustomApplyImageRenderingMode(snapped, profile == NGCustomAppX);
            }
        }
        if (glyphFallback) return glyphFallback;
    }

    // 2. Fall back to non-disc normal icon (e.g. crisp unselected Home house icon rendered as template).
    if (fallbackImage && !NGImageIsPlainSolidDisc(fallbackImage)) {
        return [fallbackImage imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    if (profile == NGCustomAppTaobao && index == 0) {
        return [[UIImage systemImageNamed:(selected ? @"house.fill" : @"house")] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    return nil;
}

static char NGCustomDataImgCacheKey;

static UIImage *NGCustomExtractVendorIcon(UIView *control, BOOL selected) {
    if (!control) return nil;
    // 1. China Telecom ESTabbarButton / ESTabbarGifBtn + Meituan / Hongguo / Tongcheng / PDD sub-controls.
    NSArray<NSString *> *btnProps = @[@"imageBtn", @"topImageBtn"];
    for (NSString *prop in btnProps) {
        SEL sel = NSSelectorFromString(prop);
        Method m = sel ? class_getInstanceMethod(object_getClass(control), sel) : NULL;
        if (!m || method_getNumberOfArguments(m) != 2) continue;
        char ret[16] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        if (ret[0] != '@') continue;
        id subObj = ((id (*)(id, SEL))objc_msgSend)(control, sel);
        if ([subObj isKindOfClass:UIButton.class]) {
            UIImage *bi = NGTabImageFromButton((UIButton *)subObj, selected);
            if (bi) return bi;
        }
        if ([subObj isKindOfClass:UIView.class]) {
            // Check ESTabbarGifBtn gifIV & raw image NSData properties.
            SEL gifSel = NSSelectorFromString(@"gifIV");
            Method gm = gifSel ? class_getInstanceMethod(object_getClass(subObj), gifSel) : NULL;
            if (gm && method_getNumberOfArguments(gm) == 2) {
                char gret[16] = {0};
                method_getReturnType(gm, gret, sizeof(gret));
                if (gret[0] == '@') {
                    id giv = ((id (*)(id, SEL))objc_msgSend)(subObj, gifSel);
                    if ([giv isKindOfClass:UIImageView.class]) {
                        UIImage *gi = NGTabImageFromImageView((UIImageView *)giv, selected);
                        if (gi) return gi;
                    }
                }
            }
            NSArray<NSString *> *dataProps = selected
                ? @[@"smallSelectImgData", @"bigSelectImgData", @"smallImgData", @"bigImgData"]
                : @[@"smallImgData", @"bigImgData", @"smallSelectImgData", @"bigSelectImgData"];
            for (NSString *dp in dataProps) {
                SEL dsel = NSSelectorFromString(dp);
                Method dm = dsel ? class_getInstanceMethod(object_getClass(subObj), dsel) : NULL;
                if (!dm || method_getNumberOfArguments(dm) != 2) continue;
                char dret[16] = {0};
                method_getReturnType(dm, dret, sizeof(dret));
                if (dret[0] != '@') continue;
                id dobj = ((id (*)(id, SEL))objc_msgSend)(subObj, dsel);
                if ([dobj isKindOfClass:NSData.class] && ((NSData *)dobj).length > 16) {
                    UIImage *cached = objc_getAssociatedObject(dobj, &NGCustomDataImgCacheKey);
                    if (!cached) {
                        cached = [UIImage imageWithData:(NSData *)dobj scale:UIScreen.mainScreen.scale];
                        if (cached) objc_setAssociatedObject(dobj, &NGCustomDataImgCacheKey, cached, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    if (NGSystemTabImageIsVisible(cached)) return cached;
                }
            }
        }
    }
    NSArray<NSString *> *ivProps = selected
        ? @[@"selectedIconImageView", @"tabImageIconView", @"yyimgIcon", @"yyimgView", @"iconImageView", @"iconView", @"gifIV"]
        : @[@"normalIconImageView", @"tabImageIconView", @"yyimgIcon", @"yyimgView", @"iconImageView", @"iconView", @"gifIV"];
    for (NSString *prop in ivProps) {
        SEL sel = NSSelectorFromString(prop);
        Method m = sel ? class_getInstanceMethod(object_getClass(control), sel) : NULL;
        if (!m || method_getNumberOfArguments(m) != 2) continue;
        char ret[16] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        if (ret[0] != '@') continue;
        id obj = ((id (*)(id, SEL))objc_msgSend)(control, sel);
        if ([obj isKindOfClass:UIImageView.class]) {
            UIImage *img = NGTabImageFromImageView((UIImageView *)obj, selected);
            if (img) return img;
        } else if ([obj isKindOfClass:UIButton.class]) {
            UIImage *img = NGTabImageFromButton((UIButton *)obj, selected);
            if (img) return img;
        }
    }
    NSArray<NSString *> *directProps = selected
        ? @[@"selectedImage", @"defaultImage"]
        : @[@"defaultImage", @"selectedImage"];
    for (NSString *prop in directProps) {
        SEL sel = NSSelectorFromString(prop);
        Method m = sel ? class_getInstanceMethod(object_getClass(control), sel) : NULL;
        if (!m || method_getNumberOfArguments(m) != 2) continue;
        char ret[16] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        if (ret[0] != '@') continue;
        id obj = ((id (*)(id, SEL))objc_msgSend)(control, sel);
        if ([obj isKindOfClass:UIImage.class] && NGSystemTabImageIsVisible((UIImage *)obj)) {
            UIImage *img = (UIImage *)obj;
            if (img.size.width <= 128.0 && img.size.height <= 128.0) return img;
        }
    }
    return nil;
}

UIImage * _Nullable NGSystemTabCustomIconForState(UIView *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected) {
    if (!bar || !control) return nil;
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
    CGFloat slotW = MAX(control.bounds.size.width, 64.0);
    NSInteger profile = NGCustomHostProfile();
    BOOL forceTemplate = (profile == NGCustomAppX || profile == NGCustomAppTikTok);

    // 0. X (Twitter) T1TabView / XNavigation: avoid unread dot / solid-circle subviews.
    if (profile == NGCustomAppX) {
        UIImage *xImg = NGCustomExtractXTabIcon(control, selected);
        if (xImg) return NGCustomApplyImageRenderingMode(xImg, YES);
    }

    // 1. UIButton explicit state images & background images.
    if ([control isKindOfClass:UIButton.class]) {
        UIImage *img = NGTabImageFromButton((UIButton *)control, selected);
        if (img) {
            UIImage *styled = NGCustomApplyImageRenderingMode(img, forceTemplate);
            UIImage *alt = selected ? NGTabImageFromButton((UIButton *)control, NO) : nil;
            UIImage *san = NGSystemTabSanitizeIconImage(bar, control, styled, alt, index, count, selected);
            if (san) return san;
        }
    }

    // 1b. Binary-verified vendor icon properties (China Telecom ESTabbarButton/GifBtn,
    // Meituan PFBGroupBuyTabBarItemView, Hongguo SSTabBarButton, Tongcheng IndexTabControl, PDD).
    UIImage *vendorImg = NGCustomExtractVendorIcon(control, selected);
    if (vendorImg) {
        UIImage *styled = NGCustomApplyImageRenderingMode(vendorImg, forceTemplate);
        UIImage *alt = selected ? NGCustomExtractVendorIcon(control, NO) : nil;
        UIImage *san = NGSystemTabSanitizeIconImage(bar, control, styled, alt, index, count, selected);
        if (san) return san;
    }

    // 2. Direct UIImageView / UIButton / AnimatedImage / CALayer.contents inside slot.
    UIImage *direct = NGTabExtractImageFromSubtree(control, slotW, scale, NO);
    if (NGSystemTabImageIsVisible(direct)) {
        UIImage *styled = NGCustomApplyImageRenderingMode(direct, forceTemplate);
        UIImage *san = NGSystemTabSanitizeIconImage(bar, control, styled, nil, index, count, selected);
        if (san) return san;
    }

    // 3. Icon-font UILabel (e.g. Taobao omni.ttf, Meituan RooIconFont, Soda Music iconfont.ttf).
    NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
        UIView *v = q[i];
        if (v.hidden || v.alpha <= 0.01) continue;
        if ([v isKindOfClass:UILabel.class]) {
            UIImage *glyph = NGCustomRenderGlyphLabel((UILabel *)v, scale);
            if (glyph) return glyph;
        }
        if (q.count + v.subviews.count <= 48) [q addObjectsFromArray:v.subviews];
    }

    // 4. Snapshot vector/Lottie/PAG/GIF/custom icon subview cleanly (excluding text labels & badges).
    UIImage *snapped = NGSystemTabBarIconForTab(bar, control, index, count);
    if (NGSystemTabImageIsVisible(snapped)) {
        UIImage *clean = NGSystemTabSanitizeIconImage(bar, control, snapped, nil, index, count, selected);
        if (clean) return NGCustomApplyImageRenderingMode(clean, forceTemplate);
    }

    // 5. Fallback to owning UITabBar.items[index] if the custom slot uses SwiftUI/Metal drawing.
    if ([bar isKindOfClass:UITabBar.class] && index >= 0) {
        UITabBar *tb = (UITabBar *)bar;
        if ((NSUInteger)index < tb.items.count) {
            UITabBarItem *item = tb.items[(NSUInteger)index];
            UIImage *itemImg = selected
                ? (item.selectedImage ?: item.image)
                : (item.image ?: item.selectedImage);
            if (NGSystemTabImageIsVisible(itemImg)) {
                UIImage *clean = NGSystemTabSanitizeIconImage(bar, control, itemImg, item.image, index, count, selected);
                if (clean) return NGCustomApplyImageRenderingMode(clean, forceTemplate);
            }
        }
    }
    return nil;
}

static NSString *NGCustomCleanA11yTitle(NSString *raw) {
    if (!raw.length) return nil;
    NSString *s = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSArray<NSString *> *seps = @[@",", @"，", @"。", @" "];
    for (NSString *sep in seps) {
        NSRange r = [s rangeOfString:sep];
        if (r.location != NSNotFound && r.location >= 1) {
            NSString *head = [s substringToIndex:r.location];
            if (head.length >= 1 && head.length <= 8) s = head;
        }
    }
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (s.length == 0 || s.length > 8) return nil;
    return s;
}

static UILabel *NGCustomPrimaryTitleLabel(UIView *control, NSString *badgeValue) {
    if (!control) return nil;
    UILabel *best = nil;
    CGFloat bestY = -CGFLOAT_MAX;
    NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
        UIView *v = q[i];
        if (v.hidden || v.alpha <= 0.01) continue;
        const char *cname = class_getName(object_getClass(v));
        if (cname && (strcasestr(cname, "badge") != NULL || strcasestr(cname, "reddot") != NULL ||
                      strcasestr(cname, "unread") != NULL || strcasestr(cname, "bubble") != NULL ||
                      strcasestr(cname, "corner") != NULL || strcasestr(cname, "tag") != NULL)) {
            continue;
        }
        if ([v isKindOfClass:UILabel.class]) {
            UILabel *lbl = (UILabel *)v;
            NSString *rawText = lbl.text.length > 0 ? lbl.text : lbl.attributedText.string;
            NSString *t = [rawText stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (t.length == 0 || t.length > 10) continue;
            if (badgeValue.length > 0 && [t isEqualToString:badgeValue]) continue;
            // Skip icon-font PUA glyphs.
            unichar ch = [t characterAtIndex:0];
            if (t.length <= 2 && ch >= 0xE000 && ch <= 0xF8FF) continue;
            // Skip pure numeric badge text.
            NSCharacterSet *nonDigits = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789+"] invertedSet];
            if ([t rangeOfCharacterFromSet:nonDigits].location == NSNotFound) continue;
            CGRect f = [lbl convertRect:lbl.bounds toView:control];
            CGFloat midY = CGRectGetMidY(f);
            BOOL curCJK = NGTabStringHasCJK(t);
            BOOL bestCJK = best ? NGTabStringHasCJK(best.text.length > 0 ? best.text : best.attributedText.string) : NO;
            if (!best || (curCJK && !bestCJK) || (curCJK == bestCJK && midY > bestY)) {
                bestY = midY;
                best = lbl;
            }
            continue;
        }
        if (q.count + v.subviews.count <= 48) [q addObjectsFromArray:v.subviews];
    }
    return best;
}

static NSString *NGCustomButtonTitle(UIView *control, NSString *badgeValue) {
    if (!control) return nil;
    NSInteger profile = NGCustomHostProfile();
    if (profile == NGCustomAppX || profile == NGCustomAppSodaMusic) return nil;
    UILabel *lbl = NGCustomPrimaryTitleLabel(control, badgeValue);
    NSString *lblRaw = lbl ? (lbl.text.length > 0 ? lbl.text : lbl.attributedText.string) : nil;
    NSString *lblTrim = [lblRaw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (lblTrim.length > 0) return lblTrim;
    if ([control isKindOfClass:UIButton.class]) {
        NSString *bt = [((UIButton *)control).currentTitle stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (bt.length > 0 && bt.length <= 10 && ![bt isEqualToString:badgeValue]) return bt;
    }
    NSString *a11y = NGCustomCleanA11yTitle(control.accessibilityLabel);
    if (a11y.length > 0 && ![a11y isEqualToString:badgeValue]) return a11y;
    // Scan visible descendants' accessibilityLabel (covers SwiftUI hosting views like Soda Music tab 0).
    NSMutableArray<UIView *> *aq = [control.subviews mutableCopy];
    NSString *asciiA11y = nil;
    for (NSUInteger i = 0; i < aq.count && i < 32; ++i) {
        UIView *sub = aq[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        NSString *sa = NGCustomCleanA11yTitle(sub.accessibilityLabel);
        if (sa.length > 0 && ![sa isEqualToString:badgeValue]) {
            if (NGTabStringHasCJK(sa)) return sa;
            if (!asciiA11y) asciiA11y = sa;
        }
        if (aq.count + sub.subviews.count <= 32) [aq addObjectsFromArray:sub.subviews];
    }
    return asciiA11y;
}

static NSArray<NSString *> *NGCustomCollectSlotLabels(UIView *control, UITabBarItem * _Nullable item) {
    NSMutableArray<NSString *> *out = [NSMutableArray arrayWithCapacity:8];
    void (^addStr)(NSString *) = ^(NSString *raw) {
        if (![raw isKindOfClass:NSString.class]) return;
        NSString *t = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (t.length == 0 || t.length > 48) return;
        if (![out containsObject:t]) [out addObject:t];
    };
    if (item) {
        addStr(item.title);
        addStr(item.accessibilityLabel);
        addStr(item.accessibilityIdentifier);
    }
    if (!control) return out;
    addStr(control.accessibilityLabel);
    addStr(control.accessibilityIdentifier);
    if ([control isKindOfClass:UIButton.class]) {
        UIButton *btn = (UIButton *)control;
        addStr(btn.currentTitle);
        addStr([btn titleForState:UIControlStateNormal]);
        addStr([btn titleForState:UIControlStateSelected]);
    }
    // Scan visible UILabels & accessibility labels/identifiers inside control (never suppressed for X / Soda Music).
    NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
        UIView *sub = q[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        addStr(sub.accessibilityLabel);
        addStr(sub.accessibilityIdentifier);
        if ([sub isKindOfClass:UILabel.class]) {
            UILabel *lbl = (UILabel *)sub;
            if (!NGTabLabelIsIconGlyph(lbl)) {
                addStr(lbl.text.length > 0 ? lbl.text : lbl.attributedText.string);
            }
        }
        if (q.count + sub.subviews.count <= 48) [q addObjectsFromArray:sub.subviews];
    }
    // Read safe string metadata properties on control and its item/model (Meituan tabName, X/Soda identifiers, etc.).
    static NSArray<NSString *> *metaSels;
    static NSArray<NSString *> *modelSels;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        metaSels = @[@"tabName", @"tabTitle", @"title", @"identifier", @"tabId", @"pageKey", @"itemName", @"bizKey", @"moduleName"];
        modelSels = @[@"item", @"model", @"tabItem", @"config"];
    });
    id targets[5] = { control, nil, nil, nil, nil };
    int tCount = 1;
    for (NSString *ms in modelSels) {
        SEL sel = NSSelectorFromString(ms);
        Method m = sel ? class_getInstanceMethod(object_getClass(control), sel) : NULL;
        if (!m || method_getNumberOfArguments(m) != 2) continue;
        char ret[16] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        if (ret[0] != '@') continue;
        id obj = ((id (*)(id, SEL))objc_msgSend)(control, sel);
        if (obj && tCount < 5) targets[tCount++] = obj;
    }
    for (int ti = 0; ti < tCount; ++ti) {
        id obj = targets[ti];
        for (NSString *ps in metaSels) {
            SEL sel = NSSelectorFromString(ps);
            Method m = sel ? class_getInstanceMethod(object_getClass(obj), sel) : NULL;
            if (!m || method_getNumberOfArguments(m) != 2) continue;
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] != '@') continue;
            id val = ((id (*)(id, SEL))objc_msgSend)(obj, sel);
            if ([val isKindOfClass:NSString.class]) addStr((NSString *)val);
        }
    }
    return out;
}

BOOL NGSystemTabShouldHideSlot(UIView *bar, UIView *control, UITabBarItem * _Nullable item, NSInteger index) {
    (void)bar;
    (void)index;
    NSInteger profile = NGCustomHostProfile();
    if (!control) return NO;
    uint32_t mask = I27TBHiddenTabMask();
    switch (profile) {
        case NGCustomAppPinduoduo: mask &= (I27TBHideBitPDDVideo); break;
        case NGCustomAppTaobao: mask &= (I27TBHideBitTaobaoVideo); break;
        case NGCustomAppJD: mask &= (I27TBHideBitJDGuang); break;
        case NGCustomAppMeituan: mask &= (I27TBHideBitMeituanVideo | I27TBHideBitMeituanXiaotuan); break;
        case NGCustomAppChinaTelecom: mask &= (I27TBHideBitCTXingboke); break;
        case NGCustomAppSodaMusic: mask &= (I27TBHideBitSodaDouyin); break;
        case NGCustomAppX: mask &= (I27TBHideBitXGrok); break;
        case NGCustomAppTencentVideo: mask &= (I27TBHideBitTencentShort | I27TBHideBitTencentShop); break;
        case NGCustomAppHongguo: mask &= (I27TBHideBitHongguoMall); break;
        case NGCustomAppTongcheng: mask &= (I27TBHideBitTongchengWelfare); break;
        default: return NO;
    }
    if (!mask) return NO;

    const char *cname = class_getName(object_getClass(control));
    if (profile == NGCustomAppMeituan) {
        // Prefer the user-facing label, not the message in a promo badge.
        UILabel *label = NGCustomPrimaryTitleLabel(control, nil);
        NSString *title = item.title.length ? item.title : (label.text.length ? label.text : label.attributedText.string);
        title = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
        if (title.length) {
            if ([@[@"视频", @"短视频", @"video", @"shortvideo", @"ugcvideo"] containsObject:title])
                return (mask & I27TBHideBitMeituanVideo) != 0;
            if ([@[@"小团", @"ai团", @"aituan", @"xiaotuan"] containsObject:title])
                return (mask & I27TBHideBitMeituanXiaotuan) != 0;
            if (NGTabStringHasCJK(title)) return NO;
        }
    }
    NSArray<NSString *> *labels = NGCustomCollectSlotLabels(control, item);

    switch (profile) {
        case NGCustomAppPinduoduo:
            for (NSString *s in labels) {
                if ([s containsString:@"多多视频"] || [s isEqualToString:@"视频"]) return YES;
            }
            return NO;
        case NGCustomAppTaobao:
            for (NSString *s in labels) {
                if ([s isEqualToString:@"视频"] || [s isEqualToString:@"短视频"] ||
                    [s containsString:@"淘视频"] || [s containsString:@"逛逛"]) return YES;
            }
            return NO;
        case NGCustomAppJD:
            for (NSString *s in labels) {
                if ([s isEqualToString:@"逛"] || [s isEqualToString:@"逛逛"] ||
                    [s containsString:@"逛逛"]) return YES;
            }
            return NO;
        case NGCustomAppMeituan:
            if ((mask & I27TBHideBitMeituanXiaotuan) && cname &&
                (strcmp(cname, "PFBGroupTabBarAITuanItemView") == 0)) return YES;
            for (NSString *s in labels) {
                NSString *sl = s.lowercaseString;
                if ((mask & I27TBHideBitMeituanVideo) &&
                    [@[@"视频", @"短视频", @"video", @"shortvideo", @"ugcvideo"] containsObject:sl]) return YES;
                if ((mask & I27TBHideBitMeituanXiaotuan) &&
                    [@[@"小团", @"ai团", @"aituan", @"xiaotuan"] containsObject:sl]) return YES;
            }
            return NO;
        case NGCustomAppChinaTelecom:
            for (NSString *s in labels) {
                if ([s containsString:@"星播客"]) return YES;
            }
            return NO;
        case NGCustomAppSodaMusic:
            for (NSString *s in labels) {
                NSString *sl = s.lowercaseString;
                if ([s containsString:@"听抖音"] || [sl containsString:@"tingdouyin"] ||
                    [sl containsString:@"listen_douyin"] || [sl isEqualToString:@"douyin"]) {
                    return YES;
                }
            }
            return NO;
        case NGCustomAppX:
            if (cname && strcasestr(cname, "Grok") != NULL) return YES;
            for (NSString *s in labels) {
                if ([s.lowercaseString containsString:@"grok"]) return YES;
            }
            return NO;
        case NGCustomAppTencentVideo:
            for (NSString *s in labels) {
                NSString *sl = s.lowercaseString;
                if ((mask & I27TBHideBitTencentShort) &&
                    ([s containsString:@"短剧"] || [@[@"duanju", @"short_video", @"shortvideo", @"short"] containsObject:sl])) return YES;
                if ((mask & I27TBHideBitTencentShop) &&
                    ([s containsString:@"购物"] || [@[@"shopping", @"shop", @"mall"] containsObject:sl])) return YES;
            }
            return NO;
        case NGCustomAppHongguo:
            for (NSString *s in labels) {
                NSString *sl = s.lowercaseString;
                if ([s containsString:@"商城"] || [sl isEqualToString:@"mall"] ||
                    [sl isEqualToString:@"shop"] || [sl isEqualToString:@"shopping"]) {
                    return YES;
                }
            }
            return NO;
        case NGCustomAppTongcheng:
            for (NSString *s in labels) {
                if ([s containsString:@"领福利"] || [s isEqualToString:@"福利"] ||
                    [s containsString:@"福利中心"]) {
                    return YES;
                }
            }
            return NO;
        default:
            return NO;
    }
}

static NSString *NGExtractBadgeTextFromView(UIView *badgeView) {
    if (!badgeView || badgeView.hidden || badgeView.alpha <= 0.01) return nil;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:badgeView];
    for (NSUInteger i = 0; i < q.count && i < 24; ++i) {
        UIView *cur = q[i];
        if (cur.hidden || cur.alpha <= 0.01) continue;
        if ([cur isKindOfClass:UILabel.class]) {
            NSString *t = [((UILabel *)cur).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (t.length > 0 && t.length <= 6) return t;
        } else if ([cur isKindOfClass:UIButton.class]) {
            NSString *t = [[((UIButton *)cur) titleForState:UIControlStateNormal] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (t.length > 0 && t.length <= 6) return t;
        }
        if (q.count + cur.subviews.count <= 24) [q addObjectsFromArray:cur.subviews];
    }
    return nil;
}

static NSString *NGWeChatBadgeValueInBar(UIView *bar, UIView *control) {
    if (!bar || !control || CGRectIsEmpty(control.bounds)) return nil;
    CGRect cf = [control convertRect:control.bounds toView:bar];
    CGFloat minX = CGRectGetMinX(cf) - 10.0;
    CGFloat maxX = CGRectGetMaxX(cf) + 10.0;
    NSMutableArray<UIView *> *q = [bar.subviews mutableCopy];
    BOOL sawRedDot = NO;
    for (NSUInteger i = 0; i < q.count && i < 96; ++i) {
        UIView *v = q[i];
        if (v == control || v.hidden || v.alpha <= 0.01 || CGRectIsEmpty(v.bounds)) continue;
        const char *cname = class_getName(object_getClass(v));
        BOOL looksBadge = (cname != NULL) &&
            (strcasestr(cname, "badge") != NULL || strcasestr(cname, "reddot") != NULL ||
             strcasestr(cname, "unread") != NULL || strcasestr(cname, "remind") != NULL ||
             strcasestr(cname, "redpoint") != NULL);
        if (looksBadge) {
            CGRect vf = [v convertRect:v.bounds toView:bar];
            CGFloat midX = CGRectGetMidX(vf);
            if (midX >= minX && midX <= maxX) {
                NSString *txt = NGExtractBadgeTextFromView(v);
                if (txt.length > 0) return txt;
                if (v.bounds.size.width >= 4.0 && v.bounds.size.height >= 4.0 &&
                    v.bounds.size.width <= 52.0 && v.bounds.size.height <= 28.0) {
                    sawRedDot = YES;
                }
            }
            continue;
        }
        if (q.count + v.subviews.count <= 96) [q addObjectsFromArray:v.subviews];
    }
    return sawRedDot ? @"\u200B" : nil;
}

static BOOL NGWeChatBadgeUpdateQueued = NO;
static void (*NGOrigWeChatBadgeLayout)(UIView *, SEL);
static void (*NGOrigWeChatBadgeWindow)(UIView *, SEL);
static void (*NGOrigWeChatBadgeSetHidden)(UIView *, SEL, BOOL);
static void (*NGOrigWeChatBadgeSetAlpha)(UIView *, SEL, CGFloat);

static void NGWeChatNotifyBarForBadgeView(UIView *badgeView) {
    if (!badgeView || !pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing()) return;
    UIView *cur = badgeView.superview;
    UITabBar *tabBar = nil;
    for (int depth = 0; cur && depth < 10; ++depth, cur = cur.superview) {
        if ([cur isKindOfClass:UITabBar.class]) {
            tabBar = (UITabBar *)cur;
            break;
        }
    }
    if (!tabBar || ![NGSystemTabsBridge usesOverlay:tabBar]) return;
    if (NGWeChatBadgeUpdateQueued) return;
    NGWeChatBadgeUpdateQueued = YES;
    __weak UITabBar *weakBar = tabBar;
    dispatch_async(dispatch_get_main_queue(), ^{
        NGWeChatBadgeUpdateQueued = NO;
        UITabBar *strongBar = weakBar;
        if (strongBar && I27TBIsEnabled() && !NGSystemTabIsCapturing()) {
            [NGSystemTabsBridge update:strongBar];
        }
    });
}

static void NGWeChatBadgeLayout(UIView *badge, SEL cmd) {
    if (NGOrigWeChatBadgeLayout) NGOrigWeChatBadgeLayout(badge, cmd);
    NGWeChatNotifyBarForBadgeView(badge);
}

static void NGWeChatBadgeDidMoveToWindow(UIView *badge, SEL cmd) {
    if (NGOrigWeChatBadgeWindow) NGOrigWeChatBadgeWindow(badge, cmd);
    NGWeChatNotifyBarForBadgeView(badge);
}

static void NGWeChatBadgeSetHidden(UIView *badge, SEL cmd, BOOL hidden) {
    BOOL changed = (badge.hidden != hidden);
    if (NGOrigWeChatBadgeSetHidden) NGOrigWeChatBadgeSetHidden(badge, cmd, hidden);
    if (changed) NGWeChatNotifyBarForBadgeView(badge);
}

static void NGWeChatBadgeSetAlpha(UIView *badge, SEL cmd, CGFloat alpha) {
    BOOL changed = (fabs(badge.alpha - alpha) > 0.01);
    if (NGOrigWeChatBadgeSetAlpha) NGOrigWeChatBadgeSetAlpha(badge, cmd, alpha);
    if (changed) NGWeChatNotifyBarForBadgeView(badge);
}

static void (*NGOrigThemeBadgeLayout)(UIView *, SEL);
static void (*NGOrigThemeBadgeWindow)(UIView *, SEL);
static void (*NGOrigThemeBadgeSetHidden)(UIView *, SEL, BOOL);
static void (*NGOrigThemeBadgeSetAlpha)(UIView *, SEL, CGFloat);

static void NGThemeBadgeLayout(UIView *badge, SEL cmd) {
    if (NGOrigThemeBadgeLayout) NGOrigThemeBadgeLayout(badge, cmd);
    NGWeChatNotifyBarForBadgeView(badge);
}

static void NGThemeBadgeDidMoveToWindow(UIView *badge, SEL cmd) {
    if (NGOrigThemeBadgeWindow) NGOrigThemeBadgeWindow(badge, cmd);
    NGWeChatNotifyBarForBadgeView(badge);
}

static void NGThemeBadgeSetHidden(UIView *badge, SEL cmd, BOOL hidden) {
    BOOL changed = (badge.hidden != hidden);
    if (NGOrigThemeBadgeSetHidden) NGOrigThemeBadgeSetHidden(badge, cmd, hidden);
    if (changed) NGWeChatNotifyBarForBadgeView(badge);
}

static void NGThemeBadgeSetAlpha(UIView *badge, SEL cmd, CGFloat alpha) {
    BOOL changed = (fabs(badge.alpha - alpha) > 0.01);
    if (NGOrigThemeBadgeSetAlpha) NGOrigThemeBadgeSetAlpha(badge, cmd, alpha);
    if (changed) NGWeChatNotifyBarForBadgeView(badge);
}

static void NGProbeWeChatTabBarOnce(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
        if (![bid isEqualToString:@"com.tencent.xin"] && !objc_getClass("MMTabBar")) return;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
                       dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
            @autoreleasepool {
                NSMutableString *out = [NSMutableString stringWithCapacity:16384];
                [out appendFormat:@"bundle=%@ ver=%@\n", bid,
                 NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @""];
                int numClasses = objc_getClassList(NULL, 0);
                if (numClasses > 0) {
                    Class *classes = (Class *)malloc(sizeof(Class) * (size_t)numClasses);
                    if (classes) {
                        numClasses = objc_getClassList(classes, numClasses);
                        NSUInteger lines = 0;
                        for (int i = 0; i < numClasses && lines < 650; ++i) {
                            Class c = classes[i];
                            const char *cn = class_getName(c);
                            if (!cn) continue;
                            if (strncmp(cn, "I27TB", 5) == 0 || strncmp(cn, "NG", 2) == 0 || strncmp(cn, "ThemeBox", 8) == 0) continue;
                            BOOL classMatch =
                                strcasestr(cn, "TabBar") != NULL ||
                                strcasestr(cn, "MainFrame") != NULL ||
                                strcasestr(cn, "LiquidGlass") != NULL ||
                                strcasestr(cn, "iOS26") != NULL ||
                                strcasestr(cn, "WeSVG") != NULL ||
                                strcasestr(cn, "SVGImage") != NULL ||
                                strcmp(cn, "MMUIUtil") == 0 ||
                                strcmp(cn, "CUtility") == 0;
                            if (!classMatch) continue;
                            BOOL printedHeader = NO;
                            for (int meta = 0; meta < 2 && lines < 650; ++meta) {
                                Class target = meta ? object_getClass(c) : c;
                                if (!target) continue;
                                unsigned int mCount = 0;
                                Method *methods = class_copyMethodList(target, &mCount);
                                if (!methods) continue;
                                for (unsigned int m = 0; m < mCount && lines < 650; ++m) {
                                    const char *sn = sel_getName(method_getName(methods[m]));
                                    if (!sn) continue;
                                    BOOL selMatch =
                                        strcasestr(sn, "26") != NULL ||
                                        strcasestr(sn, "27") != NULL ||
                                        strcasestr(sn, "glass") != NULL ||
                                        strcasestr(sn, "liquid") != NULL ||
                                        strcasestr(sn, "icon") != NULL ||
                                        strcasestr(sn, "svg") != NULL ||
                                        strcasestr(sn, "tabbar") != NULL ||
                                        strcasestr(sn, "style") != NULL ||
                                        strcasestr(sn, "image") != NULL;
                                    if (!selMatch) continue;
                                    if (!printedHeader) {
                                        [out appendFormat:@"[%s]\n", cn];
                                        printedHeader = YES;
                                        ++lines;
                                    }
                                    [out appendFormat:@"  %c%s\n", meta ? '+' : '-', sn];
                                    ++lines;
                                }
                                free(methods);
                            }
                        }
                        free(classes);
                    }
                }
                NSString *docPath = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/i27_wechat_tab_probe.txt"];
                [out writeToFile:docPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
                [out writeToFile:@"/tmp/i27_wechat_tab_probe.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
            }
        });
    });
}

typedef id (*NGWeSVGCatalogPreferIMP)(id, SEL, id, BOOL);
static NGWeSVGCatalogPreferIMP gNGOrigWeSVGAvail = NULL;
static NGWeSVGCatalogPreferIMP gNGOrigWeSVGCand = NULL;
static NGWeSVGCatalogPreferIMP gNGOrigWeSVGExp = NULL;
static NGWeSVGCatalogPreferIMP gNGOrigWeSVGRes = NULL;

static id NGWeSVGCatalogAvailHook(id self, SEL _cmd, id image, BOOL preferRedesign) {
    (void)preferRedesign;
    return gNGOrigWeSVGAvail ? gNGOrigWeSVGAvail(self, _cmd, image, YES) : nil;
}
static id NGWeSVGCatalogCandHook(id self, SEL _cmd, id image, BOOL preferRedesign) {
    (void)preferRedesign;
    return gNGOrigWeSVGCand ? gNGOrigWeSVGCand(self, _cmd, image, YES) : nil;
}
static id NGWeSVGCatalogExpHook(id self, SEL _cmd, id image, BOOL preferRedesign) {
    (void)preferRedesign;
    return gNGOrigWeSVGExp ? gNGOrigWeSVGExp(self, _cmd, image, YES) : nil;
}
static id NGWeSVGCatalogResHook(id self, SEL _cmd, id image, BOOL preferRedesign) {
    (void)preferRedesign;
    return gNGOrigWeSVGRes ? gNGOrigWeSVGRes(self, _cmd, image, YES) : nil;
}

static void NGInstallWeChatRedesignIconHooks(void) {
    static BOOL installed = NO;
    if (installed) return;
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if (![bid isEqualToString:@"com.tencent.xin"] && !objc_getClass("MMTabBar")) return;
    Class catalogCls = objc_getClass("WeSVGImageCatalog");
    if (!catalogCls) return;
    installed = YES;
    struct { const char *name; IMP hook; NGWeSVGCatalogPreferIMP *orig; } entries[] = {
        { "availableVariantsForImage:preferRedesign:", (IMP)NGWeSVGCatalogAvailHook, &gNGOrigWeSVGAvail },
        { "candidateNamesForImage:preferRedesign:",    (IMP)NGWeSVGCatalogCandHook,  &gNGOrigWeSVGCand  },
        { "expectedNameForImage:preferRedesign:",      (IMP)NGWeSVGCatalogExpHook,   &gNGOrigWeSVGExp   },
        { "resolvedNameForImage:preferRedesign:",      (IMP)NGWeSVGCatalogResHook,   &gNGOrigWeSVGRes   },
    };
    for (size_t i = 0; i < sizeof(entries) / sizeof(entries[0]); ++i) {
        SEL sel = sel_registerName(entries[i].name);
        Method m = class_getClassMethod(catalogCls, sel);
        if (!m) continue;
        IMP prev = method_setImplementation(m, entries[i].hook);
        if (prev && prev != entries[i].hook) {
            *(entries[i].orig) = (NGWeSVGCatalogPreferIMP)prev;
        }
    }
}

static void NGInstallWeChatBadgeHooks(void) {
    NGInstallWeChatRedesignIconHooks();
    NGProbeWeChatTabBarOnce();
    static BOOL installed = NO;
    if (installed) return;
    Class cls = objc_getClass("MMBadgeView");
    Class tbCls = (cls || objc_getClass("MMTabBar")) ? objc_getClass("ThemeBadgeView") : Nil;
    if (!cls && !tbCls) return;
    installed = YES;
    if (cls) {
        NGInstall(cls, @selector(layoutSubviews), (IMP)NGWeChatBadgeLayout, (IMP *)&NGOrigWeChatBadgeLayout, 2);
        NGInstall(cls, @selector(didMoveToWindow), (IMP)NGWeChatBadgeDidMoveToWindow, (IMP *)&NGOrigWeChatBadgeWindow, 2);
        NGInstallArg(cls, @selector(setHidden:), (IMP)NGWeChatBadgeSetHidden, (IMP *)&NGOrigWeChatBadgeSetHidden, @encode(BOOL));
        NGInstallArg(cls, @selector(setAlpha:), (IMP)NGWeChatBadgeSetAlpha, (IMP *)&NGOrigWeChatBadgeSetAlpha, @encode(CGFloat));
    }
    if (tbCls) {
        NGInstall(tbCls, @selector(layoutSubviews), (IMP)NGThemeBadgeLayout, (IMP *)&NGOrigThemeBadgeLayout, 2);
        NGInstall(tbCls, @selector(didMoveToWindow), (IMP)NGThemeBadgeDidMoveToWindow, (IMP *)&NGOrigThemeBadgeWindow, 2);
        NGInstallArg(tbCls, @selector(setHidden:), (IMP)NGThemeBadgeSetHidden, (IMP *)&NGOrigThemeBadgeSetHidden, @encode(BOOL));
        NGInstallArg(tbCls, @selector(setAlpha:), (IMP)NGThemeBadgeSetAlpha, (IMP *)&NGOrigThemeBadgeSetAlpha, @encode(CGFloat));
    }
}

static NSString *NGCustomBadgeValue(UIView *control) {
    if (!control) return nil;
    NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
    BOOL sawRedDot = NO;
    CGRect cb = control.bounds;
    for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
        UIView *v = q[i];
        if (v.hidden || v.alpha <= 0.01 || CGRectIsEmpty(v.bounds)) continue;
        const char *cname = class_getName(object_getClass(v));
        BOOL looksBadge = (cname != NULL) &&
            (strcasestr(cname, "badge") != NULL || strcasestr(cname, "reddot") != NULL ||
             strcasestr(cname, "unread") != NULL || strcasestr(cname, "remind") != NULL ||
             strcasestr(cname, "redpoint") != NULL);
        if (looksBadge) {
            // Check if badge exposes a visible numeric label anywhere inside.
            NSString *txt = NGExtractBadgeTextFromView(v);
            if (txt.length > 0) return txt;
            if (v.bounds.size.width >= 4.0 && v.bounds.size.height >= 4.0 &&
                v.bounds.size.width <= 52.0 && v.bounds.size.height <= 28.0) {
                sawRedDot = YES;
            }
            continue;
        }
        // Heuristic: small reddish pill/dot in top-right quadrant of slot.
        if (v.bounds.size.width >= 5.0 && v.bounds.size.width <= 34.0 &&
            v.bounds.size.height >= 5.0 && v.bounds.size.height <= 20.0) {
            CGRect f = [v convertRect:v.bounds toView:control];
            if (CGRectGetMidX(f) >= cb.size.width * 0.45 && CGRectGetMidY(f) <= cb.size.height * 0.55) {
                UIColor *bg = v.backgroundColor;
                if (bg) {
                    CGFloat r = 0, g = 0, b = 0, a = 0;
                    if ([bg getRed:&r green:&g blue:&b alpha:&a] && a > 0.7 && r > 0.75 && g < 0.35 && b < 0.35) {
                        if ([v isKindOfClass:UILabel.class]) {
                            NSString *t = [((UILabel *)v).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                            if (t.length > 0 && t.length <= 4) return t;
                        }
                        sawRedDot = YES;
                        continue;
                    }
                }
            }
        }
        if (q.count + v.subviews.count <= 48) [q addObjectsFromArray:v.subviews];
    }
    return sawRedDot ? @"\u200B" : nil;
}

static BOOL NGCustomViewHasSelectedFlag(UIView *view) {
    if (!view) return NO;
    if ([view isKindOfClass:UIControl.class] && ((UIControl *)view).selected) return YES;
    if ((view.accessibilityTraits & UIAccessibilityTraitSelected) != 0) return YES;
    static NSArray<NSString *> *boolSels;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        boolSels = @[@"isSelected", @"selected", @"isChecked", @"isActive", @"isCurrent"];
    });
    for (NSString *name in boolSels) {
        SEL sel = NSSelectorFromString(name);
        if (!sel || ![view respondsToSelector:sel]) continue;
        Method m = class_getInstanceMethod(object_getClass(view), sel);
        if (!m || method_getNumberOfArguments(m) != 2) continue;
        char ret[16] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        if (ret[0] == 'B' || ret[0] == 'c') {
            if (((BOOL (*)(id, SEL))objc_msgSend)(view, sel)) return YES;
        }
    }
    SEL statusSel = NSSelectorFromString(@"status");
    if (statusSel && [view respondsToSelector:statusSel]) {
        Method m = class_getInstanceMethod(object_getClass(view), statusSel);
        if (m && method_getNumberOfArguments(m) == 2) {
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] == 'q' || ret[0] == 'Q' || ret[0] == 'l' || ret[0] == 'L' || ret[0] == 'i' || ret[0] == 'I') {
                NSInteger st = (NSInteger)((long long (*)(id, SEL))objc_msgSend)(view, statusSel);
                if (st == 2) return YES;
            }
        }
    }
    return NO;
}

static NSInteger NGCustomSelectedIndex(UIView *bar, NSArray<UIView *> *controls) {
    if (!bar || controls.count == 0) return -1;
    NSUInteger n = controls.count;

    // 1. Check UITabBar.selectedItem or custom bar items/selectedItem or owning controller / bar selectedIndex.
    if ([bar isKindOfClass:UITabBar.class]) {
        UITabBar *tb = (UITabBar *)bar;
        if (tb.selectedItem && tb.items.count == n) {
            NSUInteger idx = [tb.items indexOfObjectIdenticalTo:tb.selectedItem];
            if (idx != NSNotFound && idx < n) return (NSInteger)idx;
        }
    } else {
        SEL itemsSel = NSSelectorFromString(@"items");
        SEL selItemSel = NSSelectorFromString(@"selectedItem");
        Method im = itemsSel ? class_getInstanceMethod(object_getClass(bar), itemsSel) : NULL;
        Method sm = selItemSel ? class_getInstanceMethod(object_getClass(bar), selItemSel) : NULL;
        if (im && sm && method_getNumberOfArguments(im) == 2 && method_getNumberOfArguments(sm) == 2) {
            id arrObj = ((id (*)(id, SEL))objc_msgSend)(bar, itemsSel);
            id selObj = ((id (*)(id, SEL))objc_msgSend)(bar, selItemSel);
            if ([arrObj isKindOfClass:NSArray.class] && selObj && ((NSArray *)arrObj).count == n) {
                NSUInteger idx = [(NSArray *)arrObj indexOfObjectIdenticalTo:selObj];
                if (idx != NSNotFound && idx < n) return (NSInteger)idx;
            }
        }
    }
    UIResponder *r = bar.nextResponder;
    for (int hop = 0; r && hop < 10; ++hop) {
        if ([r isKindOfClass:UITabBarController.class]) {
            UITabBarController *tbc = (UITabBarController *)r;
            // TikTok TTKTabBarController: match selectedButtonType or validIndex against controls (since + is excluded).
            if (NGCustomHostProfile() == NGCustomAppTikTok) {
                SEL typeSel = NSSelectorFromString(@"selectedButtonType");
                SEL btnTypeSel = NSSelectorFromString(@"type");
                Method tm = typeSel ? class_getInstanceMethod(object_getClass(tbc), typeSel) : NULL;
                if (tm && method_getNumberOfArguments(tm) == 2) {
                    NSInteger curType = (NSInteger)((long long (*)(id, SEL))objc_msgSend)(tbc, typeSel);
                    for (NSUInteger ci = 0; ci < n; ++ci) {
                        Method btm = btnTypeSel ? class_getInstanceMethod(object_getClass(controls[ci]), btnTypeSel) : NULL;
                        if (btm && method_getNumberOfArguments(btm) == 2) {
                            NSInteger bt = (NSInteger)((long long (*)(id, SEL))objc_msgSend)(controls[ci], btnTypeSel);
                            if (bt == curType) return (NSInteger)ci;
                        }
                    }
                }
                NSInteger curSel = (NSInteger)tbc.selectedIndex;
                for (NSUInteger ci = 0; ci < n; ++ci) {
                    NSInteger vIdx = NGDouyinButtonValidIndex(controls[ci]);
                    if (vIdx >= 0 && vIdx == curSel) return (NSInteger)ci;
                }
            }
            NSUInteger idx = tbc.selectedIndex;
            if (idx < n) return (NSInteger)idx;
            break;
        }
        if ([r isKindOfClass:UIViewController.class]) {
            const char *vname = class_getName(object_getClass(r));
            if (vname && strcasestr(vname, "TabBar") != NULL) {
                for (NSString *cSelName in @[@"selectedTabIndex", @"selectedIndex", @"selectIndex"]) {
                    SEL sel = NSSelectorFromString(cSelName);
                    Method m = sel ? class_getInstanceMethod(object_getClass(r), sel) : NULL;
                    if (m && method_getNumberOfArguments(m) == 2) {
                        char ret[16] = {0};
                        method_getReturnType(m, ret, sizeof(ret));
                        if (ret[0] == 'q' || ret[0] == 'Q' || ret[0] == 'l' || ret[0] == 'L' || ret[0] == 'i' || ret[0] == 'I') {
                            NSInteger idx = (NSInteger)((long long (*)(id, SEL))objc_msgSend)(r, sel);
                            if (idx >= 0 && (NSUInteger)idx < n) return idx;
                        }
                    }
                }
            }
        }
        r = r.nextResponder;
    }
    for (NSString *selName in @[@"selectedIndex", @"selectIndex", @"currentIndex", @"selectedTabIndex"]) {
        SEL sel = NSSelectorFromString(selName);
        Method m = sel ? class_getInstanceMethod(object_getClass(bar), sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 2) {
            char ret[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] == 'q' || ret[0] == 'Q' || ret[0] == 'l' || ret[0] == 'L' || ret[0] == 'i' || ret[0] == 'I') {
                NSInteger idx = (NSInteger)((long long (*)(id, SEL))objc_msgSend)(bar, sel);
                if (idx >= 0 && (NSUInteger)idx < n) return idx;
            }
        }
    }

    // 2. Explicit selected / accessibilityTraits / highlighted flag (must be unique 1-of-N).
    NSInteger uniqueFlag = -1;
    NSUInteger flagCount = 0;
    for (NSUInteger i = 0; i < n; ++i) {
        if (NGCustomViewHasSelectedFlag(controls[i])) {
            uniqueFlag = (NSInteger)i;
            flagCount++;
        }
    }
    if (flagCount == 1) return uniqueFlag;

    // Also check direct UIControl / UIImageView child highlight state.
    uniqueFlag = -1;
    flagCount = 0;
    for (NSUInteger i = 0; i < n; ++i) {
        BOOL hit = NO;
        for (UIView *sub in controls[i].subviews) {
            if ([sub isKindOfClass:UIControl.class] && ((UIControl *)sub).selected) { hit = YES; break; }
            if ([sub isKindOfClass:UIImageView.class] && ((UIImageView *)sub).highlighted) { hit = YES; break; }
            if ((sub.accessibilityTraits & UIAccessibilityTraitSelected) != 0) { hit = YES; break; }
        }
        if (hit) { uniqueFlag = (NSInteger)i; flagCount++; }
    }
    if (flagCount == 1) return uniqueFlag;

    // 3. Unique 1-of-N visual outlier on primary UILabel textColor (e.g. Taobao orange / JD red / NetEase red vs gray).
    if (n >= 3) {
        CGFloat rs[6] = {0}, gs[6] = {0}, bs[6] = {0};
        BOOL hasColor[6] = {NO};
        NSUInteger colorCount = 0;
        UITraitCollection *tc = bar.traitCollection;
        for (NSUInteger i = 0; i < n && i < 6; ++i) {
            UILabel *lbl = NGCustomPrimaryTitleLabel(controls[i], nil);
            UIColor *rawCol = nil;
            if (lbl.attributedText.length > 0) {
                id ac = [lbl.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
                if ([ac isKindOfClass:UIColor.class]) rawCol = (UIColor *)ac;
            }
            if (!rawCol) rawCol = lbl.textColor;
            UIColor *col = rawCol ? [rawCol resolvedColorWithTraitCollection:tc] : nil;
            CGFloat rr = 0, gg = 0, bb = 0, aa = 0;
            if (col && [col getRed:&rr green:&gg blue:&bb alpha:&aa] && aa > 0.1) {
                rs[i] = rr; gs[i] = gg; bs[i] = bb;
                hasColor[i] = YES;
                colorCount++;
            }
        }
        if (colorCount == n) {
            for (NSUInteger cand = 0; cand < n; ++cand) {
                BOOL othersMatch = YES;
                NSUInteger baseIdx = (cand == 0) ? 1 : 0;
                for (NSUInteger j = 0; j < n; ++j) {
                    if (j == cand) continue;
                    CGFloat d = fabs(rs[j] - rs[baseIdx]) + fabs(gs[j] - gs[baseIdx]) + fabs(bs[j] - bs[baseIdx]);
                    if (d > 0.10) { othersMatch = NO; break; }
                }
                if (othersMatch) {
                    CGFloat diff = fabs(rs[cand] - rs[baseIdx]) + fabs(gs[cand] - gs[baseIdx]) + fabs(bs[cand] - bs[baseIdx]);
                    if (diff > 0.14) return (NSInteger)cand;
                }
            }
        }
    }

    // 4. Last-activated fallback index cached on bar.
    NSNumber *cached = objc_getAssociatedObject(bar, &NGCustomLastIndexKey);
    if (cached && cached.integerValue >= 0 && (NSUInteger)cached.integerValue < n) {
        return cached.integerValue;
    }
    return 0;
}

static NSInteger NGCustomBarVisualIsDark(UIView *bar, NSArray<UIView *> *controls) {
    if (!bar) return -1;
    UITraitCollection *tc = bar.traitCollection;
    // 1. Inspect bar background & recursive wide background subviews (both view.backgroundColor and layer.backgroundColor).
    NSMutableArray<UIView *> *bgCandidates = [NSMutableArray arrayWithObject:bar];
    for (NSUInteger i = 0; i < bgCandidates.count && i < 24; ++i) {
        UIView *cur = bgCandidates[i];
        for (UIView *sub in cur.subviews) {
            if (sub.hidden || sub.alpha <= 0.3) continue;
            const char *sc = class_getName(object_getClass(sub));
            if (sc && (strstr(sc, "Theseus") != NULL || strstr(sc, "LGTabBar") != NULL ||
                       strstr(sc, "LGGlassSurface") != NULL || strstr(sc, "LGSearchGlassButton") != NULL ||
                       strstr(sc, "NGSystemTab") != NULL)) continue;
            if (sub.bounds.size.width >= bar.bounds.size.width * 0.80 && bgCandidates.count < 24) {
                [bgCandidates addObject:sub];
            }
        }
    }
    for (UIView *v in bgCandidates) {
        UIColor *bg = v.backgroundColor;
        if (!bg && v.layer.backgroundColor) bg = [UIColor colorWithCGColor:v.layer.backgroundColor];
        if (!bg) continue;
        UIColor *resolved = [bg resolvedColorWithTraitCollection:tc];
        CGFloat r = 0, g = 0, b = 0, a = 0;
        if ([resolved getRed:&r green:&g blue:&b alpha:&a] && a >= 0.45) {
            CGFloat luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            if (luma < 0.30) return 1;
            if (luma > 0.72) return 0;
        }
    }
    // 2. Inspect label textColor, attributedText foreground color, and button titleColor across slots.
    NSUInteger lightText = 0, darkText = 0;
    for (UIView *c in controls) {
        UIColor *col = nil;
        UILabel *lbl = NGCustomPrimaryTitleLabel(c, nil);
        if (lbl) {
            if (lbl.attributedText.length > 0) {
                id ac = [lbl.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL];
                if ([ac isKindOfClass:UIColor.class]) col = (UIColor *)ac;
            }
            if (!col) col = lbl.textColor;
        } else if ([c isKindOfClass:UIButton.class]) {
            UIButton *b = (UIButton *)c;
            col = b.currentTitleColor ?: [b titleColorForState:UIControlStateNormal];
        }
        if (!col) continue;
        CGFloat luma = 0;
        if (NGColorLuminance([col resolvedColorWithTraitCollection:tc], &luma)) {
            if (luma > 0.72) lightText++;
            else if (luma < 0.38) darkText++;
        }
    }
    if (lightText > 0 && darkText == 0) return 1;
    if (darkText > 0 && lightText == 0) return 0;
    if (darkText > lightText && darkText >= 2) return 0;
    if (lightText > darkText && lightText >= 2) return 1;
    return -1;
}

static UIUserInterfaceStyle NGCustomEffectiveStyle(UIView *bar, UIUserInterfaceStyle baseStyle) {
    if (!bar) return baseStyle;
    NSArray<UIView *> *controls = NGCustomTabControls(bar);
    NSInteger profile = NGCustomHostProfile();
    if (profile == NGCustomAppTikTok) {
        // Check TikTok active section BEFORE NGCustomBarVisualIsDark because TTKTabBar often keeps
        // a dark underlying chrome/trait override even on light Inbox (收件箱) and Profile (主页) pages.
        NSInteger selIdx = controls.count ? NGCustomSelectedIndex(bar, controls) : 0;
        BOOL isLightSection = NO;
        if (selIdx >= 0 && (NSUInteger)selIdx < controls.count) {
            NSString *t = NGCustomButtonTitle(controls[(NSUInteger)selIdx], nil);
            NSString *tl = t.lowercaseString ?: @"";
            if ([t containsString:@"收件箱"] || [t containsString:@"消息"] ||
                [t containsString:@"主页"] || [t containsString:@"我"] ||
                [t containsString:@"商城"] || [tl containsString:@"inbox"] ||
                [tl containsString:@"profile"] || [tl containsString:@"shop"] ||
                [tl isEqualToString:@"me"]) {
                isLightSection = YES;
            } else if (selIdx >= 2) {
                isLightSection = YES;
            }
        }
        if (isLightSection) {
            // Read system/screen interface style rather than bar.traitCollection (which TTKTabBar can force dark).
            UIUserInterfaceStyle sysStyle = bar.window.screen.traitCollection.userInterfaceStyle;
            if (sysStyle == UIUserInterfaceStyleUnspecified) {
                sysStyle = UIScreen.mainScreen.traitCollection.userInterfaceStyle;
            }
            return (sysStyle == UIUserInterfaceStyleDark) ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        }
        return UIUserInterfaceStyleDark;
    }
    NSInteger visDark = NGCustomBarVisualIsDark(bar, controls);
    if (visDark == 1) return UIUserInterfaceStyleDark;
    if (visDark == 0) return UIUserInterfaceStyleLight;
    if (baseStyle != UIUserInterfaceStyleUnspecified) return baseStyle;
    UIUserInterfaceStyle ts = bar.traitCollection.userInterfaceStyle;
    if (ts != UIUserInterfaceStyleUnspecified) return ts;
    if (profile == NGCustomAppSodaMusic) {
        return UIUserInterfaceStyleDark;
    }
    return UIUserInterfaceStyleLight;
}

static UIColor *NGCustomPreferredSelectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle, UIView *selectedControl) {
    BOOL isDark = (effectiveStyle == UIUserInterfaceStyleDark) ||
        (effectiveStyle == UIUserInterfaceStyleUnspecified && bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:
        (isDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight)];
    if (NGCustomHostProfile() == NGCustomAppX || NGCustomHostProfile() == NGCustomAppTikTok) {
        return isDark ? UIColor.whiteColor : UIColor.blackColor;
    }
    if (selectedControl) {
        UILabel *lbl = NGCustomPrimaryTitleLabel(selectedControl, nil);
        CGFloat chroma = 0, luma = 0;
        if (lbl.textColor && NGColorRelativeLuminance(lbl.textColor, traits, &chroma, &luma)) {
            BOOL ok = isDark ? ((chroma > 0.18 && luma >= 0.14) || luma >= 0.45) : (luma <= 0.78);
            if (ok) return [lbl.textColor resolvedColorWithTraitCollection:traits];
        }
    }
    return isDark ? UIColor.whiteColor : (bar.tintColor ?: UIColor.systemBlueColor);
}

static UIColor *NGCustomPreferredUnselectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle) {
    BOOL isDark = (effectiveStyle == UIUserInterfaceStyleDark) ||
        (effectiveStyle == UIUserInterfaceStyleUnspecified && bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    if (isDark) {
        return [UIColor colorWithWhite:1.0 alpha:0.62];
    }
    return [UIColor colorWithWhite:0.0 alpha:0.56];
}

void NGSystemTabStyleCustomGlass(UIView *glass, UIView *bar, BOOL dark) {
    if (!glass || !NGSystemTabIsCustomTargetHost()) return;
    (void)bar;
    // Reuse the verified 0.3.46 clear dark glass purifier so dark pages (TikTok, Hongguo,
    // Soda Music, X dark, Taobao/PDD video tabs) stay crystal-clear instead of muddy gray,
    // and light pages automatically restore crisp system light liquid glass.
    NGSystemTabStyleDouyinGlass(glass, dark);
}

void NGSystemTabAttachCustomGestures(UIView *glass, UIView *bar) {
    (void)bar;
    if (!glass || !NGSystemTabIsCustomTargetHost()) return;
    NGDouyinWrapGlassGestures(glass);
}

static BOOL NGCustomActivateControl(UIView *bar, UIView *control, NSInteger index) {
    if (!bar || !control || !control.window) return NO;
    BOOL fired = NO;
    NSInteger profile = NGCustomHostProfile();

    // 0a. TikTok TTKTabBarButton: drive native onTouchUpInside:, singleTapGesture targets, and updateSelectedButtonType:.
    if (profile == NGCustomAppTikTok) {
        NSArray<UIView *> *curControls = (index >= 0) ? NGCustomTabControls(bar) : nil;
        NSInteger prevSel = (curControls && index >= 0) ? NGCustomSelectedIndex(bar, curControls) : -1;
        SEL ttkTapSel = NSSelectorFromString(@"onTouchUpInside:");
        Method tm = ttkTapSel ? class_getInstanceMethod(object_getClass(control), ttkTapSel) : NULL;
        if (tm && method_getNumberOfArguments(tm) == 3) {
            char ret[16] = {0}, arg[16] = {0};
            method_getReturnType(tm, ret, sizeof(ret));
            method_getArgumentType(tm, 2, arg, sizeof(arg));
            if (ret[0] == 'v' && arg[0] == '@') {
                id sender = control;
                for (UIGestureRecognizer *gr in control.gestureRecognizers) {
                    if ([gr isKindOfClass:UITapGestureRecognizer.class] &&
                        ((UITapGestureRecognizer *)gr).numberOfTapsRequired == 1) {
                        sender = gr;
                        break;
                    }
                }
                ((void (*)(id, SEL, id))objc_msgSend)(control, ttkTapSel, sender);
                fired = YES;
            }
        }
        BOOL needMore = !fired || (index >= 0 && curControls && index != prevSel && NGCustomSelectedIndex(bar, curControls) != index);
        if (needMore && NGInvokeTapGestureTargets(control)) {
            fired = YES;
        }
        needMore = !fired || (index >= 0 && curControls && index != prevSel && NGCustomSelectedIndex(bar, curControls) != index);
        if (needMore) {
            SEL btnTypeSel = NSSelectorFromString(@"type");
            SEL updSel = NSSelectorFromString(@"updateSelectedButtonType:");
            Method btm = btnTypeSel ? class_getInstanceMethod(object_getClass(control), btnTypeSel) : NULL;
            if (btm && method_getNumberOfArguments(btm) == 2) {
                NSInteger btnType = (NSInteger)((long long (*)(id, SEL))objc_msgSend)(control, btnTypeSel);
                UIResponder *r = bar.nextResponder;
                for (int hop = 0; r && hop < 10; ++hop) {
                    Method um = updSel ? class_getInstanceMethod(object_getClass(r), updSel) : NULL;
                    if (um && method_getNumberOfArguments(um) == 3) {
                        char uret[16] = {0};
                        method_getReturnType(um, uret, sizeof(uret));
                        if (uret[0] == 'v') {
                            ((void (*)(id, SEL, NSInteger))objc_msgSend)(r, updSel, btnType);
                            fired = YES;
                            break;
                        }
                    }
                    r = r.nextResponder;
                }
            }
        }
    }

    // 0b. PDD AMNewTabBar: drive native didSelectedTabBarItem:idx: (handles touchesEnded internally).
    if (!fired && profile == NGCustomAppPinduoduo && index >= 0) {
        SEL pddSel = NSSelectorFromString(@"didSelectedTabBarItem:idx:");
        SEL itemsSel = NSSelectorFromString(@"items");
        Method pm = pddSel ? class_getInstanceMethod(object_getClass(bar), pddSel) : NULL;
        Method im = itemsSel ? class_getInstanceMethod(object_getClass(bar), itemsSel) : NULL;
        if (pm && im && method_getNumberOfArguments(pm) == 4 && method_getNumberOfArguments(im) == 2) {
            id arrObj = ((id (*)(id, SEL))objc_msgSend)(bar, itemsSel);
            if ([arrObj isKindOfClass:NSArray.class] && (NSUInteger)index < ((NSArray *)arrObj).count) {
                id itemObj = ((NSArray *)arrObj)[(NSUInteger)index];
                ((void (*)(id, SEL, id, NSInteger))objc_msgSend)(bar, pddSel, itemObj, index);
                fired = YES;
            }
        }
    }

    // 0c. Meituan PFBGroupBuyTabBarView: handleClickAtItemView:.
    if (!fired && profile == NGCustomAppMeituan) {
        SEL mtSel = NSSelectorFromString(@"handleClickAtItemView:");
        Method mm = mtSel ? class_getInstanceMethod(object_getClass(bar), mtSel) : NULL;
        if (mm && method_getNumberOfArguments(mm) == 3) {
            char ret[16] = {0}, arg[16] = {0};
            method_getReturnType(mm, ret, sizeof(ret));
            method_getArgumentType(mm, 2, arg, sizeof(arg));
            if (ret[0] == 'v' && arg[0] == '@') {
                ((void (*)(id, SEL, id))objc_msgSend)(bar, mtSel, control);
                fired = YES;
            }
        }
    }

    // JD: prefer the native button action; use the indexed tap entry only when it is unavailable.
    if (!fired && profile == NGCustomAppJD && index >= 0) {
        if ([control isKindOfClass:UIControl.class]) {
            UIControl *button = (UIControl *)control;
            if (!button.enabled) return NO;
            UIControlEvents ev = NGActivationEvent(button);
            if (ev) { [button sendActionsForControlEvents:ev]; fired = YES; }
        }
        if (!fired) {
            SEL sel = NSSelectorFromString(@"setSelectedIndex:isTap:");
            Method method = class_getInstanceMethod(object_getClass(bar), sel);
            if (method && method_getNumberOfArguments(method) == 4) {
                char ret[16] = {0}, idx[16] = {0}, tap[16] = {0};
                method_getReturnType(method, ret, sizeof(ret));
                method_getArgumentType(method, 2, idx, sizeof(idx));
                method_getArgumentType(method, 3, tap, sizeof(tap));
                if (ret[0] == 'v' && strchr("qQiIlL", idx[0]) && idx[0] && (tap[0] == 'B' || tap[0] == 'c')) {
                    ((void (*)(id, SEL, NSUInteger, BOOL))objc_msgSend)(bar, sel, (NSUInteger)index, YES);
                    fired = YES;
                }
            }
        }
        if (!fired) return NO; // Do not force the controller past the host's own selection gates.
    }

    // 0e. Hongguo SSTabBarButton tapped block or SSTabBar setSelectIndex:.
    if (!fired && profile == NGCustomAppHongguo) {
        SEL blkSel = NSSelectorFromString(@"tabBarButtonTappedBlock");
        Method bm = blkSel ? class_getInstanceMethod(object_getClass(control), blkSel) : NULL;
        if (bm && method_getNumberOfArguments(bm) == 2) {
            char ret[16] = {0};
            method_getReturnType(bm, ret, sizeof(ret));
            if (ret[0] == '@') {
                id blkObj = ((id (*)(id, SEL))objc_msgSend)(control, blkSel);
                if (blkObj) {
                    void (^tapBlock)(id) = (void (^)(id))blkObj;
                    tapBlock(control);
                    fired = YES;
                }
            }
        }
    }

    // 1. Direct UIControl target-action (strict TouchUpInside / Primary only; never mistake bare TouchDown press-animation for tab switch).
    if (!fired && [control isKindOfClass:UIControl.class]) {
        UIControl *ctrl = (UIControl *)control;
        UIControlEvents ev = NGActivationEvent(ctrl);
        if (ev) {
            [ctrl sendActionsForControlEvents:ev];
            fired = YES;
        }
    }

    // 2. Inner UIControl inside control (strict TouchUpInside / Primary).
    if (!fired) {
        NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
        for (NSUInteger i = 0; i < q.count && i < 32; ++i) {
            UIView *sub = q[i];
            if (sub.hidden || sub.alpha <= 0.01) continue;
            if ([sub isKindOfClass:UIControl.class]) {
                UIControl *ctrl = (UIControl *)sub;
                UIControlEvents ev = NGActivationEvent(ctrl);
                if (ev) {
                    [ctrl sendActionsForControlEvents:ev];
                    fired = YES;
                    break;
                }
            }
            if (q.count + sub.subviews.count <= 32) [q addObjectsFromArray:sub.subviews];
        }
    }

    // 3. UITapGestureRecognizer target-action on control or its subviews.
    if (!fired) {
        if (NGInvokeTapGestureTargets(control)) {
            fired = YES;
        }
    }

    // 4. UICollectionViewCell-based tab bar: drive selectItemAtIndexPath + delegate.
    if (!fired && [control isKindOfClass:UICollectionViewCell.class]) {
        UICollectionViewCell *cell = (UICollectionViewCell *)control;
        UIView *cur = cell.superview;
        UICollectionView *cv = nil;
        for (int hop = 0; cur && hop < 4; ++hop) {
            if ([cur isKindOfClass:UICollectionView.class]) { cv = (UICollectionView *)cur; break; }
            cur = cur.superview;
        }
        if (cv) {
            NSIndexPath *ip = [cv indexPathForCell:cell];
            if (ip) {
                [cv selectItemAtIndexPath:ip animated:NO scrollPosition:UICollectionViewScrollPositionNone];
                if ([cv.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) {
                    [cv.delegate collectionView:cv didSelectItemAtIndexPath:ip];
                }
                fired = YES;
            }
        }
    }

    // 5. Owning UITabBarController or custom tab controller / bar index switchers.
    if (!fired && index >= 0) {
        UIResponder *r = bar.nextResponder;
        for (int hop = 0; r && hop < 10; ++hop) {
            if ([r isKindOfClass:UITabBarController.class]) {
                UITabBarController *tbc = (UITabBarController *)r;
                if ((NSUInteger)index < tbc.viewControllers.count) {
                    tbc.selectedIndex = (NSUInteger)index;
                    if ([bar isKindOfClass:UITabBar.class]) {
                        UITabBar *tb = (UITabBar *)bar;
                        if ((NSUInteger)index < tb.items.count &&
                            [tbc respondsToSelector:@selector(tabBar:didSelectItem:)]) {
                            [tbc tabBar:tb didSelectItem:tb.items[(NSUInteger)index]];
                        }
                    }
                    fired = YES;
                    break;
                }
            }
            if ([r isKindOfClass:UIViewController.class]) {
                for (NSString *selName in @[@"selectTabAtIndex:", @"setSelectedTabIndex:", @"setSelectedIndex:", @"setSelectIndex:", @"switchToTabAtIndex:", @"selectItemAtIndex:"]) {
                    SEL sel = NSSelectorFromString(selName);
                    Method m = sel ? class_getInstanceMethod(object_getClass(r), sel) : NULL;
                    if (m && method_getNumberOfArguments(m) == 3) {
                        char ret[16] = {0}, arg[16] = {0};
                        method_getReturnType(m, ret, sizeof(ret));
                        method_getArgumentType(m, 2, arg, sizeof(arg));
                        if (ret[0] == 'v' && (arg[0] == 'q' || arg[0] == 'Q' || arg[0] == 'l' || arg[0] == 'L' || arg[0] == 'i' || arg[0] == 'I')) {
                            ((void (*)(id, SEL, NSUInteger))objc_msgSend)(r, sel, (NSUInteger)index);
                            fired = YES;
                            break;
                        }
                    }
                }
                if (fired) break;
            }
            r = r.nextResponder;
        }
    }

    // 5b. UITabBar delegate fallback when bar is not owned by a UITabBarController.
    if (!fired && index >= 0 && [bar isKindOfClass:UITabBar.class]) {
        UITabBar *tb = (UITabBar *)bar;
        if ((NSUInteger)index < tb.items.count) {
            UITabBarItem *item = tb.items[(NSUInteger)index];
            tb.selectedItem = item;
            if ([tb.delegate respondsToSelector:@selector(tabBar:didSelectItem:)]) {
                [tb.delegate tabBar:tb didSelectItem:item];
                fired = YES;
            }
        }
    }

    // 6. Bar-level selector fallback (selectTabAtIndex: / setSelectedIndex: / setSelectIndex: / selectIndex:).
    if (!fired && index >= 0) {
        for (NSString *selName in @[@"selectTabAtIndex:", @"setSelectedIndex:", @"setSelectIndex:", @"didSelectTabAtIndex:", @"selectIndex:"]) {
            SEL sel = NSSelectorFromString(selName);
            Method m = sel ? class_getInstanceMethod(object_getClass(bar), sel) : NULL;
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[16] = {0}, arg[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, arg, sizeof(arg));
                if (ret[0] == 'v' && (arg[0] == 'q' || arg[0] == 'Q' || arg[0] == 'l' || arg[0] == 'L' || arg[0] == 'i' || arg[0] == 'I')) {
                    ((void (*)(id, SEL, NSUInteger))objc_msgSend)(bar, sel, (NSUInteger)index);
                    fired = YES;
                    break;
                }
            }
        }
    }

    // 7. Last resort: bare UIControlEventTouchDown if nothing else existed.
    if (!fired && [control isKindOfClass:UIControl.class]) {
        UIControl *ctrl = (UIControl *)control;
        UIControlEvents ev = NGDouyinActivationEvents(ctrl);
        if (ev) {
            [ctrl sendActionsForControlEvents:ev];
            fired = YES;
        }
    }

    if (fired) {
        if (index >= 0) {
            objc_setAssociatedObject(bar, &NGCustomLastIndexKey, @(index), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NGCustomScheduleBarUpdate(bar);
        return YES;
    }
    NGSystemTabNote(@"custom-tab-no-action", bar);
    return NO;
}

static BOOL NGCustomUpdateQueued;

static void NGCustomScheduleBarUpdate(UIView *bar) {
    if (!bar || !pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing()) return;
    if (NGCustomUpdateQueued) return;
    NGCustomUpdateQueued = YES;
    __weak UIView *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        NGCustomUpdateQueued = NO;
        UIView *strongBar = weakBar;
        if (strongBar && I27TBIsEnabled() && !NGSystemTabIsCapturing()) {
            [NGSystemTabsBridge update:strongBar];
        }
    });
}

#define NG_MAX_CUSTOM_HOOK_ENTRIES 96
typedef struct {
    Class cls;
    SEL sel;
    IMP orig;
} NGCustomHookEntry;
static NGCustomHookEntry NGCustomHooks[NG_MAX_CUSTOM_HOOK_ENTRIES];
static NSUInteger NGCustomHookCount;
static Class NGCustomHookedClasses[8];
static NSUInteger NGCustomHookedClassCount;

static IMP NGCustomFindOrigIMP(Class cls, SEL sel) {
    for (Class cur = cls; cur && cur != NSObject.class; cur = class_getSuperclass(cur)) {
        for (NSUInteger i = 0; i < NGCustomHookCount; ++i) {
            if (NGCustomHooks[i].cls == cur && NGCustomHooks[i].sel == sel) {
                return NGCustomHooks[i].orig;
            }
        }
    }
    return NULL;
}

static void NGCustomBarLayout(UIView *bar, SEL cmd) {
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL))orig)(bar, cmd);
    if (NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar)) {
        NGSystemTabRegisterCustomBar(bar);
        [NGSystemTabsBridge update:bar];
    }
}

static void NGCustomBarDidMoveToWindow(UIView *bar, SEL cmd) {
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL))orig)(bar, cmd);
    if (NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar)) {
        if (!bar.window) [NGSystemTabsBridge suspend:bar];
        else {
            NGSystemTabRegisterCustomBar(bar);
            [NGSystemTabsBridge update:bar];
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) [NGSystemTabsBridge wakePresentation:bar];
        }
    }
}

static void NGCustomBarDidMoveToSuperview(UIView *bar, SEL cmd) {
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL))orig)(bar, cmd);
    if (NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar)) {
        if (!bar.superview || !bar.window) [NGSystemTabsBridge suspend:bar];
        else {
            NGSystemTabRegisterCustomBar(bar);
            [NGSystemTabsBridge update:bar];
            if ([NGSystemTabsBridge hasPresentedOverlay:bar]) [NGSystemTabsBridge wakePresentation:bar];
        }
    }
}

static void NGCustomBarSetHidden(UIView *bar, SEL cmd, BOOL hidden) {
    BOOL changed = (bar.hidden != hidden);
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, BOOL))orig)(bar, cmd, hidden);
    if (changed && NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakePresentation:bar];
        NGCustomScheduleBarUpdate(bar);
    }
}

static void NGCustomBarSetAlpha(UIView *bar, SEL cmd, CGFloat alpha) {
    BOOL changed = (fabs(bar.alpha - alpha) > 0.005);
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGFloat))orig)(bar, cmd, alpha);
    if (changed && NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakePresentation:bar];
    }
}

static void NGCustomBarSetFrame(UIView *bar, SEL cmd, CGRect frame) {
    CGRect before = bar.frame;
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGRect))orig)(bar, cmd, frame);
    if (!CGRectEqualToRect(before, bar.frame) && NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakePresentation:bar];
    }
}

static void NGCustomBarSetBounds(UIView *bar, SEL cmd, CGRect bounds) {
    CGRect before = bar.bounds;
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGRect))orig)(bar, cmd, bounds);
    if (!CGRectEqualToRect(before, bar.bounds) && NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakePresentation:bar];
    }
}

static void NGCustomBarSetCenter(UIView *bar, SEL cmd, CGPoint center) {
    CGPoint before = bar.center;
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGPoint))orig)(bar, cmd, center);
    if (!CGPointEqualToPoint(before, bar.center) && NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakePresentation:bar];
    }
}

static void NGCustomBarSetTransform(UIView *bar, SEL cmd, CGAffineTransform transform) {
    CGAffineTransform before = bar.transform;
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGAffineTransform))orig)(bar, cmd, transform);
    if (!CGAffineTransformEqualToTransform(before, bar.transform) && NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar) && [NGSystemTabsBridge hasPresentedOverlay:bar]) {
        [NGSystemTabsBridge wakePresentation:bar];
    }
}

static void NGCustomBarTraitChanged(UIView *bar, SEL cmd, UITraitCollection *prev) {
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, UITraitCollection *))orig)(bar, cmd, prev);
    if (!pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing()) return;
    if (NGIsBaseBar(bar) && NGSystemTabIsCustomBar(bar)) {
        BOOL appearanceChanged = NO;
        if (@available(iOS 13.0, *)) {
            appearanceChanged = [bar.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:prev];
        } else {
            appearanceChanged = (bar.traitCollection.userInterfaceStyle != prev.userInterfaceStyle);
        }
        if (appearanceChanged) {
            [NGSystemTabsBridge update:bar];
        } else {
            NGCustomScheduleBarUpdate(bar);
        }
    }
}

static UIView *NGCustomBarHit(UIView *bar, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && I27TBIsEnabled() && !NGSystemTabIsCapturing() &&
        NGSystemTabIsCustomBar(bar) && [NGSystemTabsBridge usesOverlay:bar]) {
        if (NGSystemTabUsesChildMasking(bar)) {
            IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
            UIView *origHit = orig ? ((UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))orig)(bar, cmd, pt, event) : nil;
            if (origHit && NGCustomHitIsPreservedAccessory(origHit, bar)) {
                return origHit;
            }
        }
        if (!bar.hidden && bar.alpha > 0.01 && bar.userInteractionEnabled &&
            !NGSystemTabSecondaryHidden(bar) &&
            CGRectContainsPoint(CGRectInset(bar.bounds, -4.0, -16.0), pt)) {
            UIView *searchOverlay = [NGSystemTabsBridge searchOverlayForHitTest:bar];
            if (searchOverlay && searchOverlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:searchOverlay];
                if ([searchOverlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [searchOverlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
            UIView *overlay = [NGSystemTabsBridge overlayForHitTest:bar];
            if (overlay && overlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:overlay];
                if ([overlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [overlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
        }
        if (NGSystemTabUsesChildMasking(bar)) {
            IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
            UIView *origHit = orig ? ((UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))orig)(bar, cmd, pt, event) : nil;
            if (origHit && NGCustomHitIsPreservedAccessory(origHit, bar)) {
                return origHit;
            }
        }
        return nil;
    }
    IMP orig = NGCustomFindOrigIMP(object_getClass(bar), cmd);
    return orig ? ((UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))orig)(bar, cmd, pt, event) : nil;
}

static BOOL NGCustomIsBaseUITabBarHookIMP(IMP imp) {
    return imp == (IMP)NGHit || imp == (IMP)NGLayout || imp == (IMP)NGWindow ||
           imp == (IMP)NGSuperview || imp == (IMP)NGHidden || imp == (IMP)NGAlpha ||
           imp == (IMP)NGFrame || imp == (IMP)NGBounds || imp == (IMP)NGCenter ||
           imp == (IMP)NGTransform || imp == (IMP)NGTabBarTraitCollectionDidChange;
}

static BOOL NGCustomIsForbiddenSystemBaseClass(Class cls) {
    if (!cls) return YES;
    const char *cname = class_getName(cls);
    if (!cname || !cname[0]) return YES;
    if (strncmp(cname, "NSKVONotifying_", 15) == 0) {
        cls = class_getSuperclass(cls);
        cname = cls ? class_getName(cls) : NULL;
        if (!cname || !cname[0]) return YES;
    }
    static const char *const kForbidden[] = {
        "UIView", "UITabBar", "UIScrollView", "UICollectionView", "UITableView",
        "UIStackView", "UIControl", "UIButton", "UILabel", "UIImageView",
        "UIVisualEffectView", "UICollectionViewCell", "UITableViewCell",
        "UINavigationBar", "UIToolbar", "UIWindow",
    };
    for (size_t i = 0; i < sizeof(kForbidden) / sizeof(kForbidden[0]); ++i) {
        if (strcmp(cname, kForbidden[i]) == 0) return YES;
    }
    return NO;
}

static void NGCustomHookConcreteBarClass(Class cls, UIView * _Nullable bar) {
    if (!cls || NGCustomIsForbiddenSystemBaseClass(cls)) return;
    const char *cname = class_getName(cls);
    if (cname && strncmp(cname, "NSKVONotifying_", 15) == 0) {
        cls = class_getSuperclass(cls);
        if (!cls || NGCustomIsForbiddenSystemBaseClass(cls)) return;
    }
    for (NSUInteger i = 0; i < NGCustomHookedClassCount; ++i) {
        Class existing = NGCustomHookedClasses[i];
        // Never hook both a superclass and its subclass with the same shared trampoline (prevents infinite super recursion).
        if (existing == cls) return;
        for (Class s = class_getSuperclass(cls); s; s = class_getSuperclass(s)) {
            if (s == existing) return;
        }
        for (Class s = class_getSuperclass(existing); s; s = class_getSuperclass(s)) {
            if (s == cls) return;
        }
    }
    if (NGCustomHookedClassCount >= 8) return;
    NGCustomHookedClasses[NGCustomHookedClassCount++] = cls;

    Class tabBarCls = objc_getClass("UITabBar");
    BOOL isUITabBarSub = NO;
    if (tabBarCls) {
        for (Class s = cls; s; s = class_getSuperclass(s)) {
            if (s == tabBarCls) { isUITabBarSub = YES; break; }
        }
    }
    struct {
        SEL sel;
        IMP repl;
        unsigned nargs;
    } specs[] = {
        { @selector(layoutSubviews), (IMP)NGCustomBarLayout, 2 },
        { @selector(didMoveToWindow), (IMP)NGCustomBarDidMoveToWindow, 2 },
        { @selector(didMoveToSuperview), (IMP)NGCustomBarDidMoveToSuperview, 2 },
        { @selector(setHidden:), (IMP)NGCustomBarSetHidden, 3 },
        { @selector(setAlpha:), (IMP)NGCustomBarSetAlpha, 3 },
        { @selector(setFrame:), (IMP)NGCustomBarSetFrame, 3 },
        { @selector(setBounds:), (IMP)NGCustomBarSetBounds, 3 },
        { @selector(setCenter:), (IMP)NGCustomBarSetCenter, 3 },
        { @selector(setTransform:), (IMP)NGCustomBarSetTransform, 3 },
        { @selector(traitCollectionDidChange:), (IMP)NGCustomBarTraitChanged, 3 },
        { @selector(hitTest:withEvent:), (IMP)NGCustomBarHit, 4 },
    };
    for (size_t i = 0; i < sizeof(specs) / sizeof(specs[0]); ++i) {
        if (NGCustomHookCount >= NG_MAX_CUSTOM_HOOK_ENTRIES) break;
        Method m = class_getInstanceMethod(cls, specs[i].sel);
        if (!m || method_getNumberOfArguments(m) != specs[i].nargs) continue;
        IMP cur = method_getImplementation(m);
        if (!cur || cur == specs[i].repl) continue;
        if (isUITabBarSub && NGCustomIsBaseUITabBarHookIMP(cur)) continue;
        IMP orig = cur;
        if (!class_addMethod(cls, specs[i].sel, specs[i].repl, method_getTypeEncoding(m))) {
            orig = method_setImplementation(m, specs[i].repl);
        }
        NGCustomHooks[NGCustomHookCount].cls = cls;
        NGCustomHooks[NGCustomHookCount].sel = specs[i].sel;
        NGCustomHooks[NGCustomHookCount].orig = orig;
        NGCustomHookCount++;
    }
    NGEnsureSubclassSnapshotHooks(cls);
    NGSystemTabNote([NSString stringWithFormat:@"custom-bar-class-hooked:%s", class_getName(cls)], bar);
}

void NGSystemTabEnsureCustomBarHooks(UIView *bar) {
    if (!pthread_main_np() || !bar || !NGSystemTabIsCustomTargetHost()) return;
    NGCustomHookConcreteBarClass(object_getClass(bar), bar);
}

static void NGInstallManagedWindowHitHook(void) {
    static BOOL gDoneWindowHit = NO;
    if (gDoneWindowHit) return;
    gDoneWindowHit = YES;
    // Use pure C objc_getClass to avoid firing +initialize during dyld constructors (fixes Tencent Video deadlock).
    Class winCls = objc_getClass("UIWindow");
    if (!winCls) return;
    Method winHitM = class_getInstanceMethod(winCls, @selector(hitTest:withEvent:));
    if (winHitM && method_getNumberOfArguments(winHitM) == 4 && !NGOrigDouyinWindowHit) {
        char ret[8] = {0}, ptEnc[64] = {0}, evEnc[8] = {0};
        method_getReturnType(winHitM, ret, sizeof(ret));
        method_getArgumentType(winHitM, 2, ptEnc, sizeof(ptEnc));
        method_getArgumentType(winHitM, 3, evEnc, sizeof(evEnc));
        if (ret[0] == '@' && strcmp(ptEnc, @encode(CGPoint)) == 0 && evEnc[0] == '@') {
            IMP cur = method_getImplementation(winHitM);
            if (cur && cur != (IMP)NGDouyinWindowHit) {
                NGOrigDouyinWindowHit = (UIView *(*)(UIWindow *, SEL, CGPoint, UIEvent *))cur;
                if (!class_addMethod(winCls, @selector(hitTest:withEvent:), (IMP)NGDouyinWindowHit, method_getTypeEncoding(winHitM))) {
                    NGOrigDouyinWindowHit = (UIView *(*)(UIWindow *, SEL, CGPoint, UIEvent *))method_setImplementation(winHitM, (IMP)NGDouyinWindowHit);
                }
            }
        }
    }
}

static void (*NGOrigCustomVCDidAppear)(UIViewController *, SEL, BOOL);
static CFTimeInterval NGCustomLastAppearScan;

static void NGCustomVCDidAppear(UIViewController *vc, SEL cmd, BOOL animated) {
    if (NGOrigCustomVCDidAppear) NGOrigCustomVCDidAppear(vc, cmd, animated);
    if (!pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing()) return;
    UIView *existing = NGDouyinActiveBar ?: NGCustomActiveBar;
    if (existing && existing.window && [NGSystemTabsBridge hasPresentedOverlay:existing]) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - NGCustomLastAppearScan < 0.35) return;
    NGCustomLastAppearScan = now;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!I27TBIsEnabled() || NGSystemTabIsCapturing()) return;
        UIView *cur = NGDouyinActiveBar ?: NGCustomActiveBar;
        if (cur && cur.window && [NGSystemTabsBridge hasPresentedOverlay:cur]) return;
        [NGSystemTabsBridge refreshVisible];
    });
}

static void NGInstallCustomVCDidAppearHook(void) {
    static BOOL gDoneVCDidAppear = NO;
    if (gDoneVCDidAppear) return;
    gDoneVCDidAppear = YES;
    Class vcCls = objc_getClass("UIViewController");
    if (!vcCls) return;
    Method m = class_getInstanceMethod(vcCls, @selector(viewDidAppear:));
    if (m && method_getNumberOfArguments(m) == 3 && !NGOrigCustomVCDidAppear) {
        IMP cur = method_getImplementation(m);
        if (cur && cur != (IMP)NGCustomVCDidAppear) {
            NGOrigCustomVCDidAppear = (void (*)(UIViewController *, SEL, BOOL))cur;
            if (!class_addMethod(vcCls, @selector(viewDidAppear:), (IMP)NGCustomVCDidAppear, method_getTypeEncoding(m))) {
                NGOrigCustomVCDidAppear = (void (*)(UIViewController *, SEL, BOOL))method_setImplementation(m, (IMP)NGCustomVCDidAppear);
            }
        }
    }
}

static void (*NGOrigCustomSlotDidMoveToWindow)(UIView *, SEL);
static void (*NGOrigCustomSlotLayout)(UIView *, SEL);

static void NGCustomSlotDidMoveToWindow(UIView *slot, SEL cmd) {
    NGOrigCustomSlotDidMoveToWindow(slot, cmd);
    NGCustomTryAttachFromSlot(slot);
}

static void NGCustomSlotLayout(UIView *slot, SEL cmd) {
    NGOrigCustomSlotLayout(slot, cmd);
    NGCustomTryAttachFromSlot(slot);
}

static void NGCustomTryAttachFromSlot(UIView *slot) {
    if (!pthread_main_np() || !I27TBIsEnabled() || NGSystemTabIsCapturing() || !slot.window) return;
    UIView *existing = NGCustomActiveBar;
    if (existing && existing.window == slot.window && [NGSystemTabsBridge hasPresentedOverlay:existing]) return;
    // Immediately attach China Telecom's bare UIView tab bar container on frame 0 (eliminates native bar flash).
    static BOOL attaching;
    if (attaching) return;
    UIView *cur = slot.superview;
    for (int hop = 0; cur && cur != slot.window && hop < 5; ++hop) {
        if (![cur isKindOfClass:UIScrollView.class] &&
            !NGCustomClassNameBlacklisted(class_getName(object_getClass(cur))) &&
            NGCustomViewHasBarGeometry(cur, slot.window) &&
            NGCustomTabControls(cur) != nil) {
            objc_setAssociatedObject(cur, &NGCustomBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            NGSystemTabRegisterCustomBar(cur);
            attaching = YES;
            [NGSystemTabsBridge update:cur];
            attaching = NO;
            return;
        }
        cur = cur.superview;
    }
}

static void NGCustomInstallSlotStartup(Class cls) {
    if (!cls || NGCustomIsForbiddenSystemBaseClass(cls) || NGOrigCustomSlotDidMoveToWindow) return;
    NGInstall(cls, @selector(didMoveToWindow), (IMP)NGCustomSlotDidMoveToWindow,
              (IMP *)&NGOrigCustomSlotDidMoveToWindow, 2);
    if (NGCustomHostProfile() == NGCustomAppTongcheng) {
        NGInstall(cls, @selector(layoutSubviews), (IMP)NGCustomSlotLayout,
                  (IMP *)&NGOrigCustomSlotLayout, 2);
    }
}

static void NGCustomPrehookKnownTargetClasses(void) {
    static BOOL gDonePrehook = NO;
    if (gDonePrehook) return;
    gDonePrehook = YES;
    NSInteger profile = NGCustomHostProfile();
    const char *candidates[6] = {NULL};
    if (profile == NGCustomAppJD) {
        candidates[0] = "JDTabBar";
        candidates[1] = "JDSystemTabBarView";
        candidates[2] = "JDTabBarFloatingView";
    } else if (profile == NGCustomAppMeituan) {
        candidates[0] = "PFBGroupTabBar";
        candidates[1] = "PFBGroupBuyTabBarView";
        candidates[2] = "PFBElderTabBar";
        candidates[3] = "MTTabBar";
    } else if (profile == NGCustomAppHongguo) {
        candidates[0] = "SSTabBar";
    } else if (profile == NGCustomAppPinduoduo) {
        candidates[0] = "AMNewTabBar";
        candidates[1] = "AMDuoNativeTabBarHost";
    } else if (profile == NGCustomAppX) {
        candidates[0] = "_TtC11XNavigation10TabBarView";
        candidates[1] = "TFNCustomTabBar";
    } else if (profile == NGCustomAppTongcheng) {
        candidates[0] = "TCTSlideTab";
    }
    for (size_t i = 0; i < 6; ++i) {
        if (!candidates[i]) continue;
        Class c = objc_getClass(candidates[i]);
        if (c) NGCustomHookConcreteBarClass(c, nil);
    }
    if (profile == NGCustomAppChinaTelecom) {
        NGCustomInstallSlotStartup(objc_getClass("ESTabbarButton"));
    } else if (profile == NGCustomAppTongcheng) {
        Class concrete = objc_getClass("IndexTabControl_1127");
        NGCustomInstallSlotStartup(concrete ?: objc_getClass("IndexTabControl"));
    }
}

static void NGInstallCustomTargetHooks(void) {
    static BOOL gDoneCustomTargetHooks = NO;
    if (gDoneCustomTargetHooks || !NGSystemTabIsCustomTargetHost()) return;
    gDoneCustomTargetHooks = YES;
    NGInstallManagedWindowHitHook();
    NGInstallCustomVCDidAppearHook();
    NGCustomPrehookKnownTargetClasses();
    NGSystemTabNote([NSString stringWithFormat:@"custom-target-hooks:profile=%ld", (long)NGCustomHostProfile()], nil);

    // Bounded self-cancelling bootstrap scans covering immediate cold-start & 3-5s splash ads.
    // Stops immediately once the root tab bar is mounted.
    static const double kDelays[] = { 0.05, 0.18, 0.45, 1.0, 1.8, 3.0, 4.5, 6.5, 9.0 };
    for (size_t i = 0; i < sizeof(kDelays) / sizeof(kDelays[0]); ++i) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kDelays[i] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (!I27TBIsEnabled() || NGSystemTabIsCapturing()) return;
            UIView *existing = NGDouyinActiveBar ?: NGCustomActiveBar;
            if (existing && [NGSystemTabsBridge hasPresentedOverlay:existing]) return;
            [NGSystemTabsBridge refreshVisible];
        });
    }
}

static void NGInstallAll(void) {
    NGSystemTabNote(@"loaded-own-replacement", nil);
    // Pure C objc_getClass avoids triggering +initialize on UIKit classes during dyld load (fixes Tencent Video launch deadlock).
    Class cls = objc_getClass("UITabBar");
    if (!cls) { NGSystemTabNote(@"hit-hook-rejected", nil); return; }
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
    NGInstall(cls, @selector(traitCollectionDidChange:), (IMP)NGTabBarTraitCollectionDidChange, (IMP *)&NGOrigTabBarTraitDidChange, 3);
    NGInstallSnapshotHooks(cls);
    NGInstallLayerHooks();
    NGInstallPortalHooks();
    if (NGSystemTabIsQQHost()) NGInstallQQHooks();
    if (NGSystemTabIsDouyinHost()) NGInstallDouyinHooks();
    if (NGSystemTabIsCustomTargetHost()) NGInstallCustomTargetHooks();
    NGInstallWeChatBadgeHooks();
    NGSystemTabNote(NGOrigLayout ? @"own-replacement-hooks-installed" : @"layout-hook-rejected", nil);
}

void I27TBInstallHostHooks(void) {
    if (!NSThread.isMainThread || !I27TBCanInstallHooks()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NGInstallAll();
    });
}
