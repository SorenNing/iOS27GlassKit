#import "I27TB_Host.h"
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
@interface I27TBSystemTabsBridge : NSObject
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
static BOOL I27TBIsSearchLabelString(NSString *text);
static BOOL I27TBImageLooksLikeSearch(UIImage *image);
static CGFloat I27TBSearchRimCoverage(CGFloat distance, CGFloat normalX, CGFloat normalY);
static CGFloat I27TBSearchGlowSample(const CGFloat *values, NSUInteger count, CGFloat depth);
static NSArray *I27TBSearchCircleEdgeImages(CGSize size, CGFloat scale, BOOL isDark);
static void I27TBRenderSearchOverlaySubtree(UIView *bar, UIView *wrap, CGRect rect, BOOL afterUpdates);
static UIView *I27TBHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event);
static BOOL I27TBInstallHit(Class cls);
static UIControlEvents I27TBActivationEvent(UIControl *control);
static Class I27TBTabBarButtonClass(void);
static BOOL I27TBTabClassNameIgnored(const char *cname);
static UIImage *I27TBTabImageFromLayer(CALayer *layer, CGFloat scale);
static UIImage *I27TBTabSnapshotIconView(UIView *view, CGFloat scale);
static UIImage *I27TBTabExtractImageFromSubtree(UIView *root, CGFloat maxSlotWidth, CGFloat scale, BOOL allowSnapshot);
static NSArray<UIView *> *I27TBValidatedControls(UIView *bar, NSMutableArray<UIView *> *controls, NSUInteger count);
static BOOL I27TBIsBaseBar(UIView *bar);
static NSInteger I27TBFindWatchedLayerIndex(CALayer *layer);
static BOOL I27TBIsWatchedLayerPtrFast(void *ptr);
static void I27TBRemoveWatchedSlot(NSUInteger idx);
static void I27TBRemovePortalSlot(NSUInteger idx);
static void I27TBTrackPortalOverlay(CALayer *portalLayer);
static BOOL I27TBHasTrackedPortalOverlay(CALayer *portalLayer);
static UIView *I27TBFindWatchedBarForLayer(CALayer *layer, BOOL *outIsExact);
static UIView *I27TBFindWatchedBarForView(UIView *view, BOOL *outIsExact);
static void I27TBRenderOverlayInContextUnlocked(UIView *overlay, CGRect frameInBar, CGContextRef ctx);
static void I27TBRenderOverlayInContext(UIView *overlay, CGRect frameInBar, CGContextRef ctx);
static UIImage *I27TBRenderOverlayImage(UIView *overlay, CGRect frameInBar, CGFloat pad, CGFloat scale);
static UIView *I27TBMakeOverlaySnapshotView(UIView *bar, CGRect rect, BOOL afterUpdates);
static void I27TBClearPortalOverlay(CALayer *portalLayer);
static void I27TBApplyPortalOverlay(CALayer *portalLayer, UIView *bar);
static void I27TBPortalSetSourceLayer(CALayer *portalLayer, SEL cmd, CALayer *sourceLayer);
static void I27TBPortalViewSetSourceView(UIView *portalView, SEL cmd, UIView *sourceView);
static id I27TBPortalViewInitWithSourceView(UIView *portalView, SEL cmd, UIView *sourceView);
static UIView *I27TBSnapshotView(UITabBar *bar, SEL cmd, BOOL afterUpdates);
static UIView *I27TBSnapshotViewZeroArg(UITabBar *bar, SEL cmd);
static UIView *I27TBPrivateSnapshotView(UITabBar *bar, SEL cmd, BOOL afterUpdates);
static UIView *I27TBResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static UIView *I27TBPrivateResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static UIView *I27TBLegacyResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, UIEdgeInsets capInsets);
static BOOL I27TBDrawHierarchy(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates);
static void I27TBSetMask(CALayer *layer, SEL cmd, CALayer *mask);
static void I27TBRenderInContext(CALayer *layer, SEL cmd, CGContextRef ctx);
static IMP I27TBFindSubclassOrigIMP(Class cls, SEL sel, IMP fallback);
static void I27TBEnsureSubclassSnapshotHooks(Class cls);
static void I27TBLayout(UITabBar *bar, SEL cmd);
static void I27TBWakeBarForHost(UIView *bar, double qqDuration);
static void I27TBWindow(UITabBar *bar, SEL cmd);
static void I27TBSelected(UITabBar *bar, SEL cmd, UITabBarItem *item);
static void I27TBSuperview(UITabBar *bar, SEL cmd);
static void I27TBFrame(UITabBar *bar, SEL cmd, CGRect frame);
static void I27TBCenter(UITabBar *bar, SEL cmd, CGPoint center);
static void I27TBBounds(UITabBar *bar, SEL cmd, CGRect bounds);
static void I27TBHidden(UITabBar *bar, SEL cmd, BOOL hidden);
static void I27TBAlpha(UITabBar *bar, SEL cmd, CGFloat alpha);
static void I27TBTransform(UITabBar *bar, SEL cmd, CGAffineTransform transform);
static void I27TBUserInteraction(UITabBar *bar, SEL cmd, BOOL enabled);
static void I27TBInstall(Class cls, SEL sel, IMP replacement, IMP *original, unsigned nargs);
static void I27TBInstallArg(Class cls, SEL sel, IMP replacement, IMP *original, const char *argEncoding);
static void I27TBInstallSnapshotHooks(Class cls);
static void I27TBInstallLayerHooks(void);
static void I27TBInstallPortalHooks(void);
static Class I27TBQQSkinTabBarClass(void);
static Class I27TBQQButtonClass(void);
static Class I27TBQQToolBarRootViewClass(void);
static Class I27TBQQTabBarControllerClass(void);
static Class I27TBQQNavigationControllerClass(void);
static UIView *I27TBFindQQSkinTabBar(UITabBar *bar);
static UITabBar *I27TBFindQQBarForSkin(UIView *skin);
static UITabBar *I27TBFindQQBarForView(UIView *view);
static UITabBar *I27TBFindQQBarForNav(UINavigationController *nav);
static UITabBarController *I27TBFindQQTabBarController(UITabBar *bar);
static BOOL I27TBQQNavIsActivelyTransitioning(UINavigationController *nav);
static UIView *I27TBFindQQToolBarRootView(UIView *control);
static UIView *I27TBFindQQButtonInRootView(UIView *root);
static NSArray<UIView *> *I27TBQQTabControls(UITabBar *bar, NSInteger expectedCount);
static UIImage *I27TBQQExtractButtonIcon(UIView *control, BOOL selected, CGFloat scale);
static BOOL I27TBQQActivateControl(UITabBar *bar, UIView *control, NSInteger index);
static void I27TBQQScheduleBarUpdate(UITabBar *bar, BOOL wake);
static void I27TBQQMaskSecondarySkin(UIView *skin, UITabBar *bar);
static void I27TBQQRestoreMaskedTransViews(void);
static BOOL I27TBQQViewLooksLikeTransitionTabBar(UIView *view, UIView *container, CGFloat winW, Class skinCls, Class rootCls, Class btnCls);
static void I27TBQQSuppressTransitionBars(UITabBar *bar);
static UIView *I27TBQQSkinHit(UIView *skin, SEL cmd, CGPoint pt, UIEvent *event);
static void I27TBQQSkinLayout(UIView *skin, SEL cmd);
static void I27TBQQSkinSetFrame(UIView *skin, SEL cmd, CGRect frame);
static void I27TBQQSkinSetCenter(UIView *skin, SEL cmd, CGPoint center);
static void I27TBQQSkinSetTransform(UIView *skin, SEL cmd, CGAffineTransform transform);
static void I27TBQQSkinSuperview(UIView *skin, SEL cmd);
static void I27TBQQSkinSetHidden(UIView *skin, SEL cmd, BOOL hidden);
static void I27TBQQSkinSetAlpha(UIView *skin, SEL cmd, CGFloat alpha);
static UIView *I27TBQQSkinSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates);
static UIView *I27TBQQSkinSnapshotViewZeroArg(UIView *skin, SEL cmd);
static UIView *I27TBQQSkinPrivateSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates);
static UIView *I27TBQQSkinResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static UIView *I27TBQQSkinPrivateResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets);
static UIView *I27TBQQSkinLegacyResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, UIEdgeInsets capInsets);
static BOOL I27TBQQSkinDrawHierarchy(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates);
static void I27TBQQSkinRefreshIcon(UIView *skin, SEL cmd, BOOL flag, BOOL fontChange);
static void I27TBQQSkinChangeStyle(UIView *skin, SEL cmd, BOOL isDark, id item);
static void I27TBQQSkinNotifyRefresh(UIView *skin, SEL cmd);
static void I27TBQQSkinNotifyHidden(UIView *skin, SEL cmd, id note);
static void I27TBQQRootDisplayUnread(UIView *root, SEL cmd, NSUInteger count);
static void I27TBQQRootDisplayUnreadTrace(UIView *root, SEL cmd, NSUInteger count, id trace);
static void I27TBQQRootRefreshUnread(UIView *root, SEL cmd);
static void I27TBQQRootClearUnread(UIView *root, SEL cmd);
static void I27TBQQRootDisplayNormalTag(UIView *root, SEL cmd);
static void I27TBQQTBCChangeTabs(UIViewController *tbc, SEL cmd, id tabs);
static void I27TBQQTBCSetToolBarHidden(UIViewController *tbc, SEL cmd, BOOL hidden);
static void I27TBQQTBCSetHiddenIOS18(UIViewController *tbc, SEL cmd, BOOL hidden, double duration);
static void I27TBQQTBCSetSelectedIndex(UITabBarController *tbc, SEL cmd, NSUInteger index);
static void I27TBQQTBCSetSelectedVC(UITabBarController *tbc, SEL cmd, UIViewController *vc);
static void I27TBQQTBCSetTabBarIndex(UITabBarController *tbc, SEL cmd, NSUInteger index);
static void I27TBQQNavWillShow(UINavigationController *nav, SEL cmd, UINavigationController *nc, UIViewController *vc, BOOL animated);
static void I27TBQQNavDidShow(UINavigationController *nav, SEL cmd, UINavigationController *nc, UIViewController *vc, BOOL animated);
static void I27TBQQNavBeginInteractive(UINavigationController *nav, SEL cmd);
static void I27TBQQNavWillPopArg(UINavigationController *nav, SEL cmd, id vc);
static UIViewController *I27TBQQNavPopAnimated(UINavigationController *nav, SEL cmd, BOOL animated);
static NSArray<UIViewController *> *I27TBQQNavPopToRootAnimated(UINavigationController *nav, SEL cmd, BOOL animated);
static NSArray<UIViewController *> *I27TBQQNavPopToVCAnimated(UINavigationController *nav, SEL cmd, UIViewController *vc, BOOL animated);
static void I27TBQQNavDismissDidEnd(UINavigationController *nav, SEL cmd, BOOL finished, BOOL cancelled);
static BOOL I27TBQQCallZeroArgBoolMethod(id obj, SEL sel, BOOL *outVal);
static id I27TBQQCallZeroArgObjectMethod(id obj, SEL sel);
static BOOL I27TBQQCallZeroArgULongMethod(id obj, SEL sel, unsigned long long *outVal);
static NSInteger I27TBQQQueryManagersDarkState(void);
static BOOL I27TBColorRelativeLuminance(UIColor *color, UITraitCollection *traits, CGFloat *outChroma, CGFloat *outLuma);
static NSInteger I27TBQQInspectVisualDarkState(UITabBar *bar, UIView * _Nullable skin);
static void I27TBQQClearSkinStyleCache(UIView * _Nullable skin, BOOL includeTabOverride);
static void I27TBScheduleQQThemeFollowUps(UITabBar *bar);
static void I27TBTabBarTraitCollectionDidChange(UITabBar *bar, SEL cmd, UITraitCollection *prev);
static void I27TBQQSkinTraitCollectionDidChange(UIView *skin, SEL cmd, UITraitCollection *prev);
static void I27TBQQSkinUpdateTitleColor(UIView *skin, SEL cmd, id button, BOOL isDarkTabBar);
static void I27TBQQSkinHandleBgEffect(UIView *skin, SEL cmd, BOOL isDark);
static void I27TBQQSkinChangeTabStyle(UIView *skin, SEL cmd);
static void I27TBQQSkinUpdateBgNeedChange(UIView *skin, SEL cmd, BOOL need);
static void I27TBQQToolBarHandleThemeChanged(UIView *root, SEL cmd, id note);
static void I27TBInstallQQHooks(void);
static Class I27TBDouyinTabBarClass(void);
static Class I27TBDouyinGeneralButtonClass(void);
static Class I27TBDouyinPlusButtonClass(void);
static Class I27TBDouyinPlusInnerButtonClass(void);
static Class I27TBDouyinTextViewClass(void);
static Class I27TBDouyinBadgeContainerClass(void);
static Class I27TBDouyinDUXBadgeClass(void);
static BOOL I27TBDouyinViewIsBackgroundChrome(UIView *view);
static BOOL I27TBDouyinViewIsPlusCandidate(UIView *view);
static BOOL I27TBDouyinViewHasInteractiveAction(UIView *view);
static UITabBar *I27TBFindDouyinBarForView(UIView *view);
static UITabBarController *I27TBDouyinTabBarController(UITabBar *bar);
static NSInteger I27TBDouyinButtonValidIndex(UIView *control);
static NSArray<UIView *> *I27TBDouyinTabControls(UITabBar *bar);
static NSInteger I27TBDouyinButtonStatus(UIView *control);
static NSString *I27TBDouyinButtonTitle(UIView *control, NSString *badgeValue);
static NSString *I27TBDouyinBadgeValue(UIView *control);
static UIUserInterfaceStyle I27TBDouyinEffectiveStyle(UITabBar *bar, UIUserInterfaceStyle baseStyle);
static BOOL I27TBColorLuminance(UIColor *color, CGFloat *outLuminance);
static void I27TBDouyinPurifyClearBackdrop(UIVisualEffectView *platter, BOOL clearDark);
static UIControlEvents I27TBDouyinActivationEvents(UIControl *control);
static BOOL I27TBInvokeTapGestureTargets(UIView *root);
static BOOL I27TBDouyinActivateControl(UITabBar *bar, UIView *control, NSInteger index);
static void I27TBDouyinAttachTouchShield(UIView *view);
static void I27TBDouyinWrapGlassGestures(UIView *glass);
static BOOL I27TBDouyinViewIsAboveBar(UIView *candidate, UIView *bar, UIView *overlay, UIView *searchOverlay);
static UIView *I27TBDouyinWindowHit(UIWindow *window, SEL cmd, CGPoint pt, UIEvent *event);
static void I27TBDouyinLogTreeOnce(UITabBar *bar, NSArray<UIView *> *controls, UIView *plus);
static void I27TBDouyinScheduleBarUpdate(UITabBar *bar);
static UIView *I27TBDouyinBarHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event);
static void I27TBDouyinBarLayout(UITabBar *bar, SEL cmd);
static void I27TBDouyinBarSetHidden(UITabBar *bar, SEL cmd, BOOL hidden);
static void I27TBDouyinButtonSetStatus(UIView *button, SEL cmd, NSInteger status);
static void I27TBDouyinBadgeLayout(UIView *badgeContainer, SEL cmd);
static void I27TBInstallDouyinHooks(void);
static NSInteger I27TBCustomHostProfile(void);
static BOOL I27TBCustomClassNameBlacklisted(const char *cname);
static BOOL I27TBCustomClassNameLooksLikeTabBar(const char *cname);
static BOOL I27TBCustomClassNameLooksLikeTabSlot(const char *cname);
static BOOL I27TBCustomViewHasDisqualifyingDescendant(UIView *view);
static BOOL I27TBCustomViewIsInPushedDetailController(UIView *view);
static BOOL I27TBCustomViewHasBarGeometry(UIView *view, UIWindow *win);
static BOOL I27TBCustomViewIsChrome(UIView *view);
static BOOL I27TBCustomViewIsPlusCandidate(UIView *view);
static BOOL I27TBCustomViewIsInteractiveSlot(UIView *view);
static NSArray<UIView *> *I27TBCustomValidatedControls(UIView *bar, NSMutableArray<UIView *> *controls, NSUInteger maxCount);
static NSArray<UIView *> *I27TBCustomTabControls(UIView *bar);
static UIView *I27TBCustomControllerTabBarCandidate(UIViewController *rootVC);
static void I27TBCustomLogOnce(UIView *bar, NSArray<UIView *> *controls, UIView *plus, BOOL dark);
static BOOL I27TBImageIsMulticolor(UIImage *image);
static UIImage *I27TBCustomRenderGlyphLabel(UILabel *label, CGFloat scale);
static UIImage *I27TBCustomApplyImageRenderingMode(UIImage *image, BOOL forceTemplate);
static NSString *I27TBCustomCleanA11yTitle(NSString *raw);
static NSString *I27TBCustomButtonTitle(UIView *control, NSString *badgeValue);
static NSString *I27TBCustomBadgeValue(UIView *control);
static NSString *I27TBExtractBadgeTextFromView(UIView *badgeView);
static NSString *I27TBWeChatBadgeValueInBar(UIView *bar, UIView *control);
static void I27TBWeChatNotifyBarForBadgeView(UIView *badgeView);
static void I27TBWeChatBadgeLayout(UIView *badge, SEL cmd);
static void I27TBWeChatBadgeDidMoveToWindow(UIView *badge, SEL cmd);
static void I27TBWeChatBadgeSetHidden(UIView *badge, SEL cmd, BOOL hidden);
static void I27TBWeChatBadgeSetAlpha(UIView *badge, SEL cmd, CGFloat alpha);
static UIColor *I27TBParseHexColorString(NSString *raw);
static id I27TBActiveThemeBoxTheme(void);
static id I27TBActiveThemeBoxInfo(void);
static UIImage *I27TBThemeBoxImageForSelector(id theme, const char *selName);
static void I27TBThemeBadgeLayout(UIView *badge, SEL cmd);
static void I27TBThemeBadgeDidMoveToWindow(UIView *badge, SEL cmd);
static void I27TBThemeBadgeSetHidden(UIView *badge, SEL cmd, BOOL hidden);
static void I27TBThemeBadgeSetAlpha(UIView *badge, SEL cmd, CGFloat alpha);
static UIImage *I27TBWeChatLiquidGlassIcon(NSInteger index, BOOL selected, CGFloat scale);
static id I27TBWeSVGCatalogAvailHook(id self, SEL _cmd, id image, BOOL preferRedesign);
static id I27TBWeSVGCatalogCandHook(id self, SEL _cmd, id image, BOOL preferRedesign);
static id I27TBWeSVGCatalogExpHook(id self, SEL _cmd, id image, BOOL preferRedesign);
static id I27TBWeSVGCatalogResHook(id self, SEL _cmd, id image, BOOL preferRedesign);
static void I27TBInstallWeChatRedesignIconHooks(void);
static void I27TBProbeWeChatTabBarOnce(void);
static void I27TBInstallWeChatBadgeHooks(void);
static UILabel *I27TBCustomPrimaryTitleLabel(UIView *control, NSString *badgeValue);
static BOOL I27TBCustomViewHasSelectedFlag(UIView *view);
static NSInteger I27TBCustomSelectedIndex(UIView *bar, NSArray<UIView *> *controls);
static NSInteger I27TBCustomBarVisualIsDark(UIView *bar, NSArray<UIView *> *controls);
static UIUserInterfaceStyle I27TBCustomEffectiveStyle(UIView *bar, UIUserInterfaceStyle baseStyle);
static UIColor *I27TBCustomPreferredSelectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle, UIView *selectedControl);
static UIColor *I27TBCustomPreferredUnselectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle);
static BOOL I27TBCustomActivateControl(UIView *bar, UIView *control, NSInteger index);
static void I27TBCustomScheduleBarUpdate(UIView *bar);
static IMP I27TBCustomFindOrigIMP(Class cls, SEL sel);
static void I27TBCustomBarLayout(UIView *bar, SEL cmd);
static void I27TBCustomBarDidMoveToWindow(UIView *bar, SEL cmd);
static void I27TBCustomBarDidMoveToSuperview(UIView *bar, SEL cmd);
static void I27TBCustomBarSetHidden(UIView *bar, SEL cmd, BOOL hidden);
static void I27TBCustomBarSetAlpha(UIView *bar, SEL cmd, CGFloat alpha);
static void I27TBCustomBarSetFrame(UIView *bar, SEL cmd, CGRect frame);
static void I27TBCustomBarSetBounds(UIView *bar, SEL cmd, CGRect bounds);
static void I27TBCustomBarSetCenter(UIView *bar, SEL cmd, CGPoint center);
static void I27TBCustomBarSetTransform(UIView *bar, SEL cmd, CGAffineTransform transform);
static void I27TBCustomBarTraitChanged(UIView *bar, SEL cmd, UITraitCollection *prev);
static UIView *I27TBCustomBarHit(UIView *bar, SEL cmd, CGPoint pt, UIEvent *event);
static void I27TBInstallManagedWindowHitHook(void);
static void I27TBInstallCustomTargetHooks(void);
static BOOL I27TBTabStringHasCJK(NSString * _Nullable s);
static UIImage *I27TBTabImageFromImageView(UIImageView *iv, BOOL selected);
static UIImage *I27TBTabImageFromButton(UIButton *btn, BOOL selected);
static UIImage *I27TBCustomExtractVendorIcon(UIView *control, BOOL selected);
static BOOL I27TBCustomIsKnownBarClass(Class cls);
static BOOL I27TBCustomIsKnownSlotClass(Class cls);
static BOOL I27TBCustomHasKnownSlotSubview(UIView *bar);
static BOOL I27TBCustomViewIsPreservedAccessory(UIView *sub, UIView *bar);
static BOOL I27TBCustomHitIsPreservedAccessory(UIView *hit, UIView *bar);
static BOOL I27TBCustomIsBaseUITabBarHookIMP(IMP imp);
static void I27TBCustomVCDidAppear(UIViewController *vc, SEL cmd, BOOL animated);
static void I27TBInstallCustomVCDidAppearHook(void);
static BOOL I27TBCustomIsForbiddenSystemBaseClass(Class cls);
static void I27TBCustomHookConcreteBarClass(Class cls, UIView * _Nullable bar);
static BOOL I27TBTabViewLooksLikeDotOrBadge(UIView *view);
static BOOL I27TBImageIsSolidDisc(UIImage *image);
static BOOL I27TBImageIsPlainSolidDisc(UIImage *image);
static BOOL I27TBTabLabelIsIconGlyph(UILabel *label);
static BOOL I27TBCustomTapGestureEligible(UIGestureRecognizer *gr);
static BOOL I27TBNetEaseIsBottomBlurView(UIView *view, UIView *bar);
static NSArray<NSString *> *I27TBCustomCollectSlotLabels(UIView *control, UITabBarItem * _Nullable item);
static UIImage *I27TBCustomNormalizeIconImage(UIImage *image);
static UIImage *I27TBCustomExtractXTabIcon(UIView *control, BOOL selected);
static void I27TBCustomSlotDidMoveToWindow(UIView *slot, SEL cmd);
static void I27TBCustomSlotLayout(UIView *slot, SEL cmd);
static void I27TBCustomTryAttachFromSlot(UIView *slot);
static void I27TBCustomInstallSlotStartup(Class cls);
static void I27TBCustomPrehookKnownTargetClasses(void);
static void I27TBInstallAll(void);

typedef UIView *(*I27TBHitIMP)(UITabBar *, SEL, CGPoint, UIEvent *);
static I27TBHitIMP I27TBOrigHit;

static UIView *I27TBHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && I27TBIsEnabled() && !I27TBSystemTabIsCapturing() &&
        [bar isKindOfClass:UITabBar.class] &&
        [I27TBSystemTabsBridge usesOverlay:bar]) {
        if (I27TBSystemTabUsesChildMasking(bar)) {
            UIView *origHit = I27TBOrigHit(bar, cmd, pt, event);
            if (origHit && I27TBCustomHitIsPreservedAccessory(origHit, bar)) {
                return origHit;
            }
        }
        if (!bar.hidden && bar.alpha > 0.01 && bar.userInteractionEnabled &&
            CGRectContainsPoint(CGRectInset(bar.bounds, -4.0, -16.0), pt)) {
            UIView *searchOverlay = [I27TBSystemTabsBridge searchOverlayForHitTest:bar];
            if (searchOverlay && searchOverlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:searchOverlay];
                if ([searchOverlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [searchOverlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
            UIView *overlay = [I27TBSystemTabsBridge overlayForHitTest:bar];
            if (overlay && overlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:overlay];
                if ([overlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [overlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
        }
        if (I27TBSystemTabUsesChildMasking(bar)) {
            UIView *origHit = I27TBOrigHit(bar, cmd, pt, event);
            if (origHit && I27TBCustomHitIsPreservedAccessory(origHit, bar)) {
                return origHit;
            }
        }
        return nil;
    }
    return I27TBOrigHit(bar, cmd, pt, event);
}

static BOOL I27TBInstallHit(Class cls) {
    if (I27TBOrigHit) return YES;
    SEL sel = @selector(hitTest:withEvent:);
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != 4) return NO;
    char ret[8] = {0}, point[64] = {0}, event[8] = {0};
    method_getReturnType(method, ret, sizeof(ret));
    method_getArgumentType(method, 2, point, sizeof(point));
    method_getArgumentType(method, 3, event, sizeof(event));
    if (ret[0] != '@' || strcmp(point, @encode(CGPoint)) || event[0] != '@') return NO;
    I27TBHitIMP orig = (I27TBHitIMP)method_getImplementation(method);
    if (!orig || orig == I27TBHit) return I27TBOrigHit != NULL;
    I27TBOrigHit = orig;
    if (!class_addMethod(cls, sel, (IMP)I27TBHit, method_getTypeEncoding(method))) {
        I27TBOrigHit = (I27TBHitIMP)method_setImplementation(method, (IMP)I27TBHit);
    }
    return YES;
}

static NSUInteger I27TBTabCaptureDepth;
void I27TBSystemTabCaptureBegin(void) { I27TBTabCaptureDepth++; }
void I27TBSystemTabCaptureEnd(void) {
    if (I27TBTabCaptureDepth) I27TBTabCaptureDepth--;
    if (!I27TBTabCaptureDepth) I27TBReconcileAfterCapture();
}
BOOL I27TBSystemTabIsCapturing(void) { return I27TBTabCaptureDepth != 0; }

static const UIControlEvents I27TBNGPrimary = UIControlEventPrimaryActionTriggered;
static UIControlEvents I27TBActivationEvent(UIControl *control) {
    UIControlEvents events = control.allControlEvents;
    if (events & I27TBNGPrimary) return I27TBNGPrimary;
    if (events & UIControlEventTouchUpInside) return UIControlEventTouchUpInside;
    return 0;
}

static Class I27TBTabBarButtonClass(void) {
    static Class cached;
    if (!cached) cached = NSClassFromString(@"UITabBarButton");
    return cached;
}

static Class I27TBQQSkinTabBarClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQSkinTabBar"); });
    return cached;
}

static Class I27TBQQButtonClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQButton"); });
    return cached;
}

static Class I27TBQQToolBarRootViewClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQToolBarRootView"); });
    return cached;
}

static Class I27TBQQTabBarControllerClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQTabBarController"); });
    return cached;
}

static Class I27TBQQNavigationControllerClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"QQNavigationController"); });
    return cached;
}

BOOL I27TBSystemTabIsQQHost(void) {
    static BOOL isQQ;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        isQQ = (I27TBQQSkinTabBarClass() != nil && I27TBQQButtonClass() != nil);
    });
    return isQQ;
}

static Class I27TBDouyinTabBarClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBar"); });
    return cached;
}

static Class I27TBDouyinGeneralButtonClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarGeneralButton"); });
    return cached;
}

static Class I27TBDouyinPlusButtonClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarGeneralPlusButton"); });
    return cached;
}

static Class I27TBDouyinPlusInnerButtonClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarGeneralPlusInnerButton"); });
    return cached;
}

static Class I27TBDouyinTextViewClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarTextView"); });
    return cached;
}

static Class I27TBDouyinBadgeContainerClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"AWENormalModeTabBarBadgeContainerView"); });
    return cached;
}

static Class I27TBDouyinDUXBadgeClass(void) {
    static Class cached;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cached = NSClassFromString(@"DUXBadge"); });
    return cached;
}

static BOOL I27TBDouyinViewIsBackgroundChrome(UIView *view) {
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

static BOOL I27TBDouyinViewIsPlusCandidate(UIView *view) {
    if (!view) return NO;
    Class plusCls = I27TBDouyinPlusButtonClass();
    if (plusCls && [view isKindOfClass:plusCls]) return YES;
    Class innerCls = I27TBDouyinPlusInnerButtonClass();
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

static BOOL I27TBDouyinViewHasInteractiveAction(UIView *view) {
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

static __weak UITabBar *I27TBDouyinActiveBar;

void I27TBSystemTabRegisterDouyinBar(UIView * _Nullable bar) {
    if (!NSThread.isMainThread) return;
    if (!bar) {
        I27TBDouyinActiveBar = nil;
        return;
    }
    if (I27TBSystemTabIsDouyinBar(bar) && [bar isKindOfClass:UITabBar.class]) {
        I27TBDouyinActiveBar = (UITabBar *)bar;
    }
}

BOOL I27TBSystemTabIsDouyinHost(void) {
    static BOOL isDouyin;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        isDouyin = (I27TBDouyinTabBarClass() != nil && I27TBDouyinGeneralButtonClass() != nil);
    });
    return isDouyin;
}

BOOL I27TBSystemTabIsDouyinBar(UIView *bar) {
    if (!I27TBSystemTabIsDouyinHost() || !bar) return NO;
    Class cls = I27TBDouyinTabBarClass();
    return cls != nil && [bar isKindOfClass:cls] && [bar isKindOfClass:UITabBar.class];
}

static UITabBar *I27TBFindDouyinBarForView(UIView *view) {
    if (!I27TBSystemTabIsDouyinHost() || !view) return nil;
    Class cls = I27TBDouyinTabBarClass();
    UIView *cur = view;
    for (int hop = 0; cur && hop < 8; ++hop) {
        if (cls && [cur isKindOfClass:cls] && [cur isKindOfClass:UITabBar.class]) {
            return (UITabBar *)cur;
        }
        cur = cur.superview;
    }
    return nil;
}

static UITabBarController *I27TBDouyinTabBarController(UITabBar *bar) {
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

static NSInteger I27TBDouyinButtonValidIndex(UIView *control) {
    if (!control || !I27TBSystemTabIsDouyinHost()) return -1;
    @try {
        id val = [control valueForKey:@"validIndex"];
        if ([val isKindOfClass:NSNumber.class]) return [(NSNumber *)val integerValue];
    } @catch (__unused NSException *exception) {
    }
    return -1;
}

static void I27TBDouyinLogTreeOnce(UITabBar *bar, NSArray<UIView *> *controls, UIView *plus) {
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
    I27TBSystemTabNote(note, bar);
}

static NSArray<UIView *> *I27TBDouyinTabControls(UITabBar *bar) {
    if (!I27TBSystemTabIsDouyinBar(bar) || !bar.window) return nil;
    Class btnCls = I27TBDouyinGeneralButtonClass();
    Class sysBtnCls = I27TBTabBarButtonClass();
    if (!btnCls) return nil;
    NSMutableArray<UIView *> *controls = [NSMutableArray arrayWithCapacity:5];
    NSMutableArray<UIView *> *queue = [bar.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 192; ++i) {
        UIView *sub = queue[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        if (I27TBDouyinViewIsBackgroundChrome(sub) || (sysBtnCls && [sub isKindOfClass:sysBtnCls])) {
            continue;
        }
        // Check plus candidate BEFORE general button class so a plus subclass is never misread as a tab.
        if (I27TBDouyinViewIsPlusCandidate(sub)) {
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
    NSArray<UIView *> *validated = I27TBValidatedControls(bar, controls, controls.count);
    if (validated) {
        I27TBDouyinLogTreeOnce(bar, validated, I27TBSystemTabDouyinPlusButton(bar));
    }
    return validated;
}

UIView *I27TBSystemTabDouyinPlusButton(UIView *barView) {
    if (!I27TBSystemTabIsDouyinBar(barView) || !barView.window) return nil;
    UITabBar *bar = (UITabBar *)barView;
    Class btnCls = I27TBDouyinGeneralButtonClass();
    Class sysBtnCls = I27TBTabBarButtonClass();
    // 1. Search inside AWENormalModeTabBar (skipping background/skin/blur chrome).
    NSMutableArray<UIView *> *queue = [bar.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 192; ++i) {
        UIView *sub = queue[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        if (I27TBDouyinViewIsBackgroundChrome(sub) || (sysBtnCls && [sub isKindOfClass:sysBtnCls])) {
            continue;
        }
        if (I27TBDouyinViewIsPlusCandidate(sub)) {
            if (!CGRectIsEmpty(sub.bounds) && I27TBDouyinViewHasInteractiveAction(sub)) {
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
            if (I27TBDouyinViewIsBackgroundChrome(sib)) continue;
            if (!CGRectIntersectsRect(barBand, sib.frame)) continue;
            if (I27TBDouyinViewIsPlusCandidate(sib) && !CGRectIsEmpty(sib.bounds) && I27TBDouyinViewHasInteractiveAction(sib)) {
                return sib;
            }
        }
    }
    return nil;
}

static NSInteger I27TBDouyinButtonStatus(UIView *control) {
    if (!control || !I27TBSystemTabIsDouyinHost()) return -1;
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

static NSString *I27TBDouyinButtonTitle(UIView *control, NSString *badgeValue) {
    if (!control) return nil;
    Class textViewCls = I27TBDouyinTextViewClass();
    Class badgeContainerCls = I27TBDouyinBadgeContainerClass();
    Class duxBadgeCls = I27TBDouyinDUXBadgeClass();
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

static NSString *I27TBDouyinBadgeValue(UIView *control) {
    if (!control) return nil;
    Class badgeContainerCls = I27TBDouyinBadgeContainerClass();
    Class duxBadgeCls = I27TBDouyinDUXBadgeClass();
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

static BOOL I27TBColorLuminance(UIColor *color, CGFloat *outLuminance) {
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

static UIUserInterfaceStyle I27TBDouyinEffectiveStyle(UITabBar *bar, UIUserInterfaceStyle baseStyle) {
    NSArray<UIView *> *controls = I27TBDouyinTabControls(bar);
    UIView *selected = nil;
    NSInteger selIdx = controls.count > 0 ? I27TBSystemTabSelectedIndex(bar, controls) : -1;
    if (selIdx >= 0 && (NSUInteger)selIdx < controls.count) {
        selected = controls[(NSUInteger)selIdx];
    }
    if (!selected) {
        for (UIView *c in controls) {
            if (I27TBDouyinButtonStatus(c) == 2 || I27TBSystemTabControlSelected(c)) {
                selected = c;
                break;
            }
        }
    }
    if (selected) {
        // 1. Inspect the native label's rendered text color first so dark video tabs
        //    (white selected text) vs light inbox/profile tabs (dark selected text)
        //    resolve accurately even when users rename tab titles via DYYY.
        Class badgeContainerCls = I27TBDouyinBadgeContainerClass();
        Class duxBadgeCls = I27TBDouyinDUXBadgeClass();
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
                    if (I27TBColorLuminance(resolved, &lum)) {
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

UIImage *I27TBSystemTabDouyinTextIcon(UIView *bar, NSString *title) {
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

UIImage *I27TBSystemTabDouyinPlusIcon(UIView *bar) {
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

UIColor *I27TBSystemTabDouyinTintColor(BOOL selected, BOOL dark) {
    if (dark) {
        return selected ? UIColor.whiteColor : [UIColor colorWithWhite:1.0 alpha:0.62];
    }
    return selected ? UIColor.blackColor : [UIColor colorWithWhite:0.0 alpha:0.54];
}

static char I27TBDouyinPlatterModeKey;

static void I27TBDouyinPurifyClearBackdrop(UIVisualEffectView *platter, BOOL clearDark) {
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

void I27TBSystemTabStyleDouyinGlass(UIView *glass, BOOL dark) {
    if (!glass || (!I27TBSystemTabIsDouyinHost() && !I27TBSystemTabIsCustomTargetHost())) return;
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
        NSNumber *prevMode = objc_getAssociatedObject(platter, &I27TBDouyinPlatterModeKey);
        if (dark) {
            BOOL effectChanged = (!prevMode || prevMode.integerValue != targetMode.integerValue);
            if (effectChanged) {
                platter.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
                platter.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
                objc_setAssociatedObject(platter, &I27TBDouyinPlatterModeKey, targetMode, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [platter setNeedsLayout];
                [platter layoutIfNeeded];
            }
            I27TBDouyinPurifyClearBackdrop(platter, !reduce);
            if (effectChanged && !reduce) {
                __weak UIVisualEffectView *weakPlatter = platter;
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIVisualEffectView *p = weakPlatter;
                    if (!p || UIAccessibilityIsReduceTransparencyEnabled()) return;
                    NSNumber *cur = objc_getAssociatedObject(p, &I27TBDouyinPlatterModeKey);
                    if (cur && cur.integerValue == 2) {
                        I27TBDouyinPurifyClearBackdrop(p, YES);
                    }
                });
            }
            UIColor *darkTint = [UIColor colorWithWhite:0.0 alpha:(reduce ? 0.88 : 0.04)];
            platter.contentView.layer.backgroundColor = darkTint.CGColor;
        } else {
            if (!prevMode || prevMode.integerValue != targetMode.integerValue) {
                platter.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
                platter.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterialLight];
                objc_setAssociatedObject(platter, &I27TBDouyinPlatterModeKey, targetMode, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [platter setNeedsLayout];
                [platter layoutIfNeeded];
            }
            I27TBDouyinPurifyClearBackdrop(platter, NO);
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

static UIControlEvents I27TBDouyinActivationEvents(UIControl *control) {
    if (!control) return 0;
    UIControlEvents events = control.allControlEvents;
    if (events & UIControlEventPrimaryActionTriggered) return UIControlEventPrimaryActionTriggered;
    if (events & UIControlEventTouchUpInside) return UIControlEventTouchUpInside;
    if (events & UIControlEventTouchDown) return UIControlEventTouchDown;
    UIControlEvents touchMask = (events & UIControlEventAllTouchEvents);
    if (touchMask != 0) return touchMask;
    return 0;
}

static BOOL I27TBCustomTapGestureEligible(UIGestureRecognizer *gr) {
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

static BOOL I27TBInvokeTapGestureTargets(UIView *root) {
    if (!root) return NO;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < queue.count && i < 32; ++i) {
        UIView *view = queue[i];
        for (UIGestureRecognizer *gr in view.gestureRecognizers) {
            if (!I27TBCustomTapGestureEligible(gr)) continue;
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

static BOOL I27TBDouyinActivateControl(UITabBar *bar, UIView *control, NSInteger index) {
    if (!I27TBSystemTabIsDouyinBar(bar) || !control) return NO;
    UITabBarController *tbc = I27TBDouyinTabBarController(bar);
    NSInteger validIdx = I27TBDouyinButtonValidIndex(control);
    BOOL wasSelected = (I27TBDouyinButtonStatus(control) == 2) ||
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
                I27TBSystemTabNote(@"douyin-act-native", bar);
            }
        }
    }
    // 2. Fallback: direct UIControl target-action on button itself.
    if (!fired && [control isKindOfClass:UIControl.class]) {
        UIControl *button = (UIControl *)control;
        if (button.enabled) {
            UIControlEvents nativeEvent = I27TBDouyinActivationEvents(button);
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
                    UIControlEvents ev = I27TBDouyinActivationEvents(btn);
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
    if (!fired && I27TBInvokeTapGestureTargets(control)) {
        fired = YES;
    }
    // 5. Final fallback: tabBarController selectedIndex (using validIndex when available).
    if (!fired && tbc) {
        NSInteger targetIdx = validIdx >= 0 ? validIdx : index;
        if (targetIdx >= 0 && (NSUInteger)targetIdx < tbc.viewControllers.count) {
            tbc.selectedIndex = (NSUInteger)targetIdx;
            fired = YES;
            I27TBSystemTabNote(@"douyin-act-fallback", bar);
        }
    }
    if (fired) {
        I27TBDouyinScheduleBarUpdate(bar);
        return YES;
    }
    return NO;
}

BOOL I27TBActivateDouyinPlusButton(UIView *barView) {
    if (!NSThread.isMainThread || I27TBSystemTabIsCapturing() || !I27TBSystemTabIsDouyinBar(barView)) return NO;
    UITabBar *bar = (UITabBar *)barView;
    UIView *plus = I27TBSystemTabDouyinPlusButton(bar);
    if (!plus || !plus.window) return NO;

    // 1. Direct UIControl target-action on plus container itself.
    if ([plus isKindOfClass:UIControl.class] && plus.userInteractionEnabled) {
        UIControl *ctrl = (UIControl *)plus;
        if (ctrl.enabled) {
            UIControlEvents ev = I27TBDouyinActivationEvents(ctrl);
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
                UIControlEvents ev = I27TBDouyinActivationEvents(ctrl);
                if (ev) {
                    [ctrl sendActionsForControlEvents:ev];
                    return YES;
                }
            }
        }
        if (queue.count + sub.subviews.count <= 48) [queue addObjectsFromArray:sub.subviews];
    }
    // 3. Single-tap gesture recognizer on plus button or its inner button.
    if (I27TBInvokeTapGestureTargets(plus)) return YES;
    // 4. Controller plus callback fallback: -[AWETabBarController plusTabBarButtonDidClick:]
    UITabBarController *tbc = I27TBDouyinTabBarController(bar);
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
    I27TBSystemTabNote(@"douyin-plus-no-action", bar);
    return NO;
}

@interface I27TBDouyinTouchShieldGesture : UIGestureRecognizer <UIGestureRecognizerDelegate>
@end

@implementation I27TBDouyinTouchShieldGesture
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

static char I27TBDouyinTouchShieldKey;

static void I27TBDouyinAttachTouchShield(UIView *view) {
    if (!view || (!I27TBSystemTabIsDouyinHost() && !I27TBSystemTabIsCustomTargetHost())) return;
    if (objc_getAssociatedObject(view, &I27TBDouyinTouchShieldKey) != nil) return;
    I27TBDouyinTouchShieldGesture *shield = [[I27TBDouyinTouchShieldGesture alloc] init];
    [view addGestureRecognizer:shield];
    objc_setAssociatedObject(view, &I27TBDouyinTouchShieldKey, shield, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@interface I27TBDouyinGlassGestureDelegate : NSObject <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIView *glass;
@property (nonatomic, weak) id<UIGestureRecognizerDelegate> originalDelegate;
@end

@implementation I27TBDouyinGlassGestureDelegate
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

static char I27TBDouyinGlassGestureProxiesKey;

static void I27TBDouyinWrapGlassGestures(UIView *glass) {
    if (!glass || (!I27TBSystemTabIsDouyinHost() && !I27TBSystemTabIsCustomTargetHost())) return;
    if (objc_getAssociatedObject(glass, &I27TBDouyinGlassGestureProxiesKey) != nil) return;
    NSMutableArray<I27TBDouyinGlassGestureDelegate *> *proxies = [NSMutableArray array];
    for (UIGestureRecognizer *gr in glass.gestureRecognizers) {
        if ([gr.delegate isKindOfClass:I27TBDouyinGlassGestureDelegate.class]) continue;
        I27TBDouyinGlassGestureDelegate *proxy = [[I27TBDouyinGlassGestureDelegate alloc] init];
        proxy.glass = glass;
        proxy.originalDelegate = gr.delegate;
        gr.delegate = proxy;
        [proxies addObject:proxy];
    }
    objc_setAssociatedObject(glass, &I27TBDouyinGlassGestureProxiesKey, proxies, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void I27TBSystemTabAttachDouyinSameTabTap(UIView *glass,
                                       UIView *bar,
                                       NSInteger (^selectedIndexProvider)(void),
                                       BOOL (^isDraggingProvider)(void)) {
    (void)selectedIndexProvider;
    (void)isDraggingProvider;
    if (!I27TBSystemTabIsDouyinBar(bar) || !glass) return;
    // Wrap TheseusTabBar's own press/pan/tap recognizers directly so Douyin's ancestor
    // feed/sidebar/window gestures yield to tap & drag without adding conflicting recognizers.
    // Same-tab taps already route through ngTap -> selectItem(at:) -> ngActivateNative.
    I27TBDouyinWrapGlassGestures(glass);
}

static char I27TBQQSkinBarAssocKey;
static char I27TBQQSkinDarkStyleAssocKey;
static char I27TBQQSkinEffectDarkAssocKey;
static char I27TBQQSkinTitleDarkAssocKey;
static _Atomic(NSUInteger) I27TBQQThemeRevisionAtomic = ATOMIC_VAR_INIT(0);
static NSUInteger I27TBQQThemeFollowUpGen = 0;
static _Atomic(void *) I27TBQQSkinLayerPtrAtomic = ATOMIC_VAR_INIT(NULL);
static __weak CALayer *I27TBQQSkinWatchedLayer;
static CALayer *I27TBQQSkinMaskLayer;

static UIView *I27TBFindQQSkinTabBar(UITabBar *bar) {
    if (!I27TBSystemTabIsQQHost() || !bar) return nil;
    Class skinCls = I27TBQQSkinTabBarClass();
    if (!skinCls) return nil;
    // 1. Inside UITabBar subviews (up to 2 levels deep).
    for (UIView *sub in bar.subviews) {
        if ([sub isKindOfClass:skinCls]) {
            objc_setAssociatedObject(sub, &I27TBQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
            return sub;
        }
        for (UIView *child in sub.subviews) {
            if ([child isKindOfClass:skinCls]) {
                objc_setAssociatedObject(child, &I27TBQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
                return child;
            }
        }
    }
    // 2. Sibling under bar.superview.
    UIView *parent = bar.superview;
    if (parent) {
        for (UIView *sib in parent.subviews) {
            if ([sib isKindOfClass:skinCls]) {
                objc_setAssociatedObject(sib, &I27TBQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
                return sib;
            }
        }
    }
    // 3. Fallback via QQTabBarController +appQQTabBarController / responder chain.
    Class tbcCls = I27TBQQTabBarControllerClass();
    if (tbcCls) {
        SEL tabBarViewSel = NSSelectorFromString(@"tabBarView");
        UIResponder *r = bar.nextResponder;
        for (int hop = 0; r && hop < 8; ++hop) {
            if ([r isKindOfClass:tbcCls] && tabBarViewSel && [r respondsToSelector:tabBarViewSel]) {
                id v = ((id (*)(id, SEL))objc_msgSend)(r, tabBarViewSel);
                if ([v isKindOfClass:skinCls]) {
                    objc_setAssociatedObject(v, &I27TBQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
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
                        objc_setAssociatedObject(v, &I27TBQQSkinBarAssocKey, bar, OBJC_ASSOCIATION_ASSIGN);
                        return (UIView *)v;
                    }
                }
            }
        }
    }
    return nil;
}

static UITabBar *I27TBFindQQBarForSkin(UIView *skin) {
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
    Class tbcCls = I27TBQQTabBarControllerClass();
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
    id assoc = objc_getAssociatedObject(skin, &I27TBQQSkinBarAssocKey);
    if ([assoc isKindOfClass:UITabBar.class]) return (UITabBar *)assoc;
    return nil;
}

static UITabBar *I27TBFindQQBarForView(UIView *view) {
    if (!view) return nil;
    Class skinCls = I27TBQQSkinTabBarClass();
    UIView *cur = view;
    for (int hop = 0; cur && hop < 6; ++hop) {
        if ([cur isKindOfClass:UITabBar.class]) return (UITabBar *)cur;
        if (skinCls && [cur isKindOfClass:skinCls]) return I27TBFindQQBarForSkin(cur);
        cur = cur.superview;
    }
    return nil;
}

static UITabBar *I27TBFindQQBarForNav(UINavigationController *nav) {
    if ([nav isKindOfClass:UIViewController.class]) {
        UITabBarController *tbc = nav.tabBarController;
        if (tbc && tbc.tabBar) return tbc.tabBar;
    }
    Class tbcCls = I27TBQQTabBarControllerClass();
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

static UITabBarController *I27TBFindQQTabBarController(UITabBar *bar) {
    if (!I27TBSystemTabIsQQHost() || !bar) return nil;
    UIResponder *r = bar.nextResponder;
    for (int hop = 0; r && hop < 6; ++hop) {
        if ([r isKindOfClass:UITabBarController.class] && ((UITabBarController *)r).tabBar == bar) {
            return (UITabBarController *)r;
        }
        r = r.nextResponder;
    }
    Class tbcCls = I27TBQQTabBarControllerClass();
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

static BOOL I27TBQQNavIsActivelyTransitioning(UINavigationController *nav) {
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

static UIView *I27TBFindQQToolBarRootView(UIView *control) {
    if (!I27TBSystemTabIsQQHost() || !control) return nil;
    Class rootCls = I27TBQQToolBarRootViewClass();
    if (!rootCls) return nil;
    if ([control isKindOfClass:rootCls]) return control;
    UIView *cur = control.superview;
    for (int hop = 0; cur && hop < 3; ++hop) {
        if ([cur isKindOfClass:rootCls]) return cur;
        cur = cur.superview;
    }
    return nil;
}

static UIView *I27TBFindQQButtonInRootView(UIView *root) {
    if (!root) return nil;
    Class btnCls = I27TBQQButtonClass();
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

static NSArray<UIView *> *I27TBQQTabControls(UITabBar *bar, NSInteger expectedCount) {
    if (!I27TBSystemTabIsQQHost() || expectedCount < 2 || expectedCount > 5 || !bar.window) return nil;
    UIView *skin = I27TBFindQQSkinTabBar(bar);
    if (!skin || !skin.window) return nil;
    Class rootCls = I27TBQQToolBarRootViewClass();
    Class btnCls = I27TBQQButtonClass();
    if (!btnCls) return nil;
    NSUInteger count = (NSUInteger)expectedCount;

    NSMutableArray<UIView *> *roots = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<UIView *> *buttons = [NSMutableArray arrayWithCapacity:count];
    NSMutableArray<UIView *> *queue = [skin.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 128; ++i) {
        UIView *view = queue[i];
        if (view.hidden || view.alpha <= 0.01) continue;
        if (rootCls && [view isKindOfClass:rootCls]) {
            UIView *btn = I27TBFindQQButtonInRootView(view);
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

    return I27TBValidatedControls(bar, buttons, count);
}

void I27TBSystemTabNote(NSString *reason, UIView *bar) {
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

static NSArray<UIView *> *I27TBValidatedControls(UIView *bar, NSMutableArray<UIView *> *controls, NSUInteger count) {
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

NSArray<UIView *> *I27TBSystemTabControls(UIView *bar, NSInteger expectedCount) {
    if (!bar || !bar.window) return nil;
    if (I27TBSystemTabIsDouyinBar(bar)) return I27TBDouyinTabControls((UITabBar *)bar);
    if (I27TBSystemTabIsCustomBar(bar)) return I27TBCustomTabControls(bar);
    if (![bar isKindOfClass:UITabBar.class]) {
        return I27TBSystemTabIsCustomTargetHost() ? I27TBCustomTabControls(bar) : nil;
    }
    UITabBar *tabBar = (UITabBar *)bar;
    if (expectedCount < 2 || expectedCount > 5) {
        if (I27TBSystemTabIsCustomTargetHost()) return I27TBCustomTabControls(bar);
        return nil;
    }
    NSUInteger count = (NSUInteger)expectedCount;

    // Only UIKit-generated tab buttons qualify; custom bars remain untouched.
    Class button = I27TBTabBarButtonClass();
    if (!button) return I27TBSystemTabIsCustomTargetHost() ? I27TBCustomTabControls(bar) : nil;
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
    NSArray<UIView *> *validated = I27TBValidatedControls(tabBar, controls, count);
    if (validated) return validated;
    if (I27TBSystemTabIsQQHost()) return I27TBQQTabControls(tabBar, expectedCount);
    if (I27TBSystemTabIsCustomTargetHost()) return I27TBCustomTabControls(bar);
    return nil;
}

NSString *I27TBSystemTabButtonTitle(UIView *control, NSString *badgeValue) {
    if (I27TBSystemTabIsDouyinHost() && [control isKindOfClass:I27TBDouyinGeneralButtonClass()]) {
        return I27TBDouyinButtonTitle(control, badgeValue);
    }
    if (I27TBSystemTabIsCustomTargetHost() &&
        !(I27TBTabBarButtonClass() && [control isKindOfClass:I27TBTabBarButtonClass()])) {
        return I27TBCustomButtonTitle(control, badgeValue);
    }
    if (I27TBSystemTabIsQQHost() && [control isKindOfClass:I27TBQQButtonClass()]) {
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

static char I27TBTabImageVisibleKey;

static BOOL I27TBTabClassNameIgnored(const char *cname) {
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

BOOL I27TBSystemTabImageIsVisible(UIImage *image) {
    if (!image) return NO;
    CGSize size = image.size;
    if (!isfinite(size.width) || !isfinite(size.height) || size.width < 1.0 || size.height < 1.0) return NO;
    if (@available(iOS 13.0, *)) {
        if (image.symbolImage) return YES;
    }
    NSNumber *cached = objc_getAssociatedObject(image, &I27TBTabImageVisibleKey);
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
    objc_setAssociatedObject(image, &I27TBTabImageVisibleKey, @(visible), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return visible;
}

static UIImage *I27TBTabImageFromLayer(CALayer *layer, CGFloat scale) {
    id contents = layer.contents;
    if (!contents || CFGetTypeID((__bridge CFTypeRef)contents) != CGImageGetTypeID()) return nil;
    CGImageRef cg = (__bridge CGImageRef)contents;
    CGFloat s = (isfinite(scale) && scale > 0) ? scale : 2.0;
    CGFloat w = (CGFloat)CGImageGetWidth(cg) / s;
    CGFloat h = (CGFloat)CGImageGetHeight(cg) / s;
    if (w < 4.0 || h < 4.0 || w > 128.0 || h > 128.0) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg scale:s orientation:UIImageOrientationUp];
    return I27TBSystemTabImageIsVisible(img) ? img : nil;
}

static BOOL I27TBTabViewLooksLikeDotOrBadge(UIView *view) {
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

static BOOL I27TBImageIsSolidDisc(UIImage *image) {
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

static char I27TBPlainDiscResultKey;

static BOOL I27TBImageIsPlainSolidDisc(UIImage *image) {
    if (!image || image.isSymbolImage) return NO;
    NSNumber *memo = objc_getAssociatedObject(image, &I27TBPlainDiscResultKey);
    if (memo) return memo.boolValue;
    UIImage *source = I27TBCustomNormalizeIconImage(image) ?: image;
    if (!I27TBImageIsSolidDisc(source)) {
        objc_setAssociatedObject(image, &I27TBPlainDiscResultKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
    objc_setAssociatedObject(image, &I27TBPlainDiscResultKey, @(blank), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return blank;
}

static BOOL I27TBTabLabelIsIconGlyph(UILabel *label) {
    if (!label) return NO;
    NSString *t = label.text.length > 0 ? label.text : label.attributedText.string;
    if (t.length == 0 || t.length > 2) return NO;
    UIFont *font = label.font;
    if (!font || font.pointSize < 16.0) return NO;
    unichar ch = [t characterAtIndex:0];
    return (ch >= 0xE000 && ch <= 0xF8FF);
}

static UIImage *I27TBTabSnapshotIconView(UIView *view, CGFloat scale) {
    if (!view || [view isKindOfClass:UILabel.class] || I27TBTabViewLooksLikeDotOrBadge(view)) return nil;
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
        if (([sub isKindOfClass:UILabel.class] && !I27TBTabLabelIsIconGlyph((UILabel *)sub)) ||
            I27TBTabViewLooksLikeDotOrBadge(sub)) {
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
    if (!I27TBSystemTabImageIsVisible(snap)) return nil;
    return [snap imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static BOOL I27TBTabStringHasCJK(NSString * _Nullable s) {
    if (!s.length) return NO;
    for (NSUInteger i = 0; i < s.length; ++i) {
        unichar ch = [s characterAtIndex:i];
        if ((ch >= 0x4E00 && ch <= 0x9FFF) || (ch >= 0x3400 && ch <= 0x4DBF)) return YES;
    }
    return NO;
}

static UIImage *I27TBTabImageFromImageView(UIImageView *iv, BOOL selected) {
    if (!iv) return nil;
    UIImage *image = ((selected || iv.highlighted) && iv.highlightedImage) ? iv.highlightedImage : (iv.image ?: iv.highlightedImage);
    if (image && image.size.width <= 128.0 && image.size.height <= 128.0 && I27TBSystemTabImageIsVisible(image)) {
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
                if ([obj isKindOfClass:UIImage.class] && I27TBSystemTabImageIsVisible((UIImage *)obj)) {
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
                                if ([pi isKindOfClass:UIImage.class] && I27TBSystemTabImageIsVisible((UIImage *)pi)) {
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
                                if ([li isKindOfClass:UIImage.class] && I27TBSystemTabImageIsVisible((UIImage *)li)) {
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
    if (firstAnim && firstAnim.size.width <= 128.0 && firstAnim.size.height <= 128.0 && I27TBSystemTabImageIsVisible(firstAnim)) {
        return firstAnim;
    }
    return nil;
}

static UIImage *I27TBTabImageFromButton(UIButton *btn, BOOL selected) {
    if (!btn) return nil;
    UIImage *img = selected
        ? ([btn imageForState:UIControlStateSelected] ?: [btn imageForState:UIControlStateHighlighted] ?: btn.currentImage ?: [btn imageForState:UIControlStateNormal])
        : ([btn imageForState:UIControlStateNormal] ?: btn.currentImage ?: [btn imageForState:UIControlStateSelected]);
    if (img && img.size.width <= 128.0 && img.size.height <= 128.0 && I27TBSystemTabImageIsVisible(img)) {
        return img;
    }
    UIImage *bg = selected
        ? ([btn backgroundImageForState:UIControlStateSelected] ?: [btn backgroundImageForState:UIControlStateHighlighted] ?: btn.currentBackgroundImage ?: [btn backgroundImageForState:UIControlStateNormal])
        : ([btn backgroundImageForState:UIControlStateNormal] ?: btn.currentBackgroundImage ?: [btn backgroundImageForState:UIControlStateSelected]);
    if (bg && bg.size.width <= 128.0 && bg.size.height <= 128.0 && I27TBSystemTabImageIsVisible(bg)) {
        return bg;
    }
    return nil;
}

static UIImage *I27TBTabExtractImageFromSubtree(UIView *root, CGFloat maxSlotWidth, CGFloat scale, BOOL allowSnapshot) {
    if (!root) return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    UIImage *hiddenImage = nil;
    UIImage *layerImage = nil;
    UIView *vectorCandidate = nil;
    for (NSUInteger i = 0; i < queue.count && i < 64; ++i) {
        UIView *view = queue[i];
        const char *cname = class_getName([view class]);
        if (view != root && (I27TBTabClassNameIgnored(cname) || I27TBTabViewLooksLikeDotOrBadge(view))) continue;
        BOOL visible = !view.hidden && view.alpha > 0.01;
        CGRect vb = view.bounds;
        BOOL reasonableSize = vb.size.width <= maxSlotWidth * 1.45 && vb.size.height <= 96.0;
        BOOL matchedDirect = NO;
        if ([view isKindOfClass:UIImageView.class]) {
            UIImageView *iv = (UIImageView *)view;
            UIImage *image = I27TBTabImageFromImageView(iv, iv.highlighted);
            if (image) {
                matchedDirect = YES;
                if (visible) return image;
                if (!hiddenImage) hiddenImage = image;
            }
        } else if ([view isKindOfClass:UIButton.class]) {
            UIButton *btn = (UIButton *)view;
            UIImage *image = I27TBTabImageFromButton(btn, btn.selected);
            if (image) {
                matchedDirect = YES;
                if (visible) return image;
                if (!hiddenImage) hiddenImage = image;
            }
        }
        if (!matchedDirect && visible && reasonableSize && ![view isKindOfClass:UILabel.class]) {
            if (!layerImage) {
                UIImage *cgImg = I27TBTabImageFromLayer(view.layer, scale);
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
        return I27TBTabSnapshotIconView(vectorCandidate, scale);
    }
    return nil;
}

UIImage *I27TBSystemTabButtonImage(UIView *control) {
    CGFloat scale = control.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0) scale = UIScreen.mainScreen.scale;
    CGFloat slotW = MAX(control.bounds.size.width, 64.0);
    return I27TBTabExtractImageFromSubtree(control, slotW, scale, NO);
}

UIImage *I27TBSystemTabBarIconForTab(UIView *bar, UIView *control, NSInteger index, NSInteger count) {
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
    CGRect slot = control ? [control convertRect:control.bounds toView:bar] : CGRectZero;
    if (CGRectIsEmpty(slot) && count > 0 && bar.bounds.size.width > 0) {
        CGFloat w = bar.bounds.size.width / (CGFloat)count;
        slot = CGRectMake((CGFloat)index * w, 0, w, bar.bounds.size.height);
    }
    CGFloat slotW = MAX(slot.size.width, 64.0);
    // 1. Standard UIKit UITabBarButton image / button / layer contents.
    UIImage *direct = control ? I27TBTabExtractImageFromSubtree(control, slotW, scale, NO) : nil;
    if (direct) return direct;
    // 2. Custom UITabBar subclasses (e.g. WeChat MMTabBar) place icon views as
    // siblings of UITabBarButton directly on bar or inside a wrapper subview.
    Class buttonCls = I27TBTabBarButtonClass();
    CGFloat minX = CGRectGetMinX(slot) - 8.0;
    CGFloat maxX = CGRectGetMaxX(slot) + 8.0;
    NSMutableArray<UIView *> *candidates = [NSMutableArray array];
    for (UIView *sub in bar.subviews) {
        if (sub == control || sub.hidden || sub.alpha <= 0.01) continue;
        if (buttonCls && [sub isKindOfClass:buttonCls]) continue;
        if (I27TBSystemTabIsCustomTargetHost() && I27TBCustomViewIsPreservedAccessory(sub, bar)) continue;
        const char *cname = class_getName([sub class]);
        if (I27TBTabClassNameIgnored(cname)) continue;
        CGRect f = [sub convertRect:sub.bounds toView:bar];
        if (CGRectIsEmpty(f)) continue;
        // Skip floating bars protruding above the tab row (e.g. NetEase MiniPlayer).
        if (I27TBSystemTabIsCustomTargetHost() && CGRectGetMaxY(f) <= 6.0) continue;
        if (f.size.width <= slotW * 1.45) {
            CGFloat cx = CGRectGetMidX(f);
            if (cx >= minX && cx <= maxX) [candidates addObject:sub];
        } else {
            // Full-width container inside custom tab bar holding per-tab item views.
            for (UIView *child in sub.subviews) {
                if (child == control || child.hidden || child.alpha <= 0.01) continue;
                if (buttonCls && [child isKindOfClass:buttonCls]) continue;
                const char *ccname = class_getName([child class]);
                if (I27TBTabClassNameIgnored(ccname)) continue;
                CGRect cf = [child convertRect:child.bounds toView:bar];
                if (CGRectIsEmpty(cf) || cf.size.width > slotW * 1.45) continue;
                CGFloat cx = CGRectGetMidX(cf);
                if (cx >= minX && cx <= maxX) [candidates addObject:child];
            }
        }
    }
    for (UIView *cand in candidates) {
        UIImage *img = I27TBTabExtractImageFromSubtree(cand, slotW, scale, NO);
        if (img) return img;
    }
    for (UIView *cand in candidates) {
        UIImage *img = I27TBTabExtractImageFromSubtree(cand, slotW, scale, YES);
        if (img) return img;
    }
    // 3. Fallback vector snapshot inside UITabBarButton itself.
    if (control) {
        return I27TBTabExtractImageFromSubtree(control, slotW, scale, YES);
    }
    return nil;
}

static UIImage *I27TBQQExtractButtonIcon(UIView *control, BOOL selected, CGFloat scale) {
    if (!control || ![control isKindOfClass:I27TBQQButtonClass()]) return nil;
    UIImage *img = nil;
    SEL ivSel = NSSelectorFromString(@"imageView");
    if (ivSel && [control respondsToSelector:ivSel]) {
        id ivObj = ((id (*)(id, SEL))objc_msgSend)(control, ivSel);
        if ([ivObj isKindOfClass:UIImageView.class]) {
            UIImageView *iv = (UIImageView *)ivObj;
            UIImage *primary = selected ? iv.highlightedImage : iv.image;
            UIImage *fallback = selected ? iv.image : iv.highlightedImage;
            if (I27TBSystemTabImageIsVisible(primary)) img = primary;
            else if (I27TBSystemTabImageIsVisible(fallback)) img = fallback;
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
                    img = I27TBTabSnapshotIconView(v, scale);
                }
            }
        }
        if (!img) {
            SEL apngSel = NSSelectorFromString(@"apngImageView");
            if (apngSel && [control respondsToSelector:apngSel]) {
                id av = ((id (*)(id, SEL))objc_msgSend)(control, apngSel);
                if ([av isKindOfClass:UIImageView.class]) {
                    UIImageView *aiv = (UIImageView *)av;
                    if (I27TBSystemTabImageIsVisible(aiv.image)) img = aiv.image;
                    else if (!CGRectIsEmpty(aiv.bounds) && !aiv.hidden && aiv.alpha > 0.01) {
                        img = I27TBTabSnapshotIconView(aiv, scale);
                    }
                }
            }
        }
    }
    if (!img) {
        UIView *root = I27TBFindQQToolBarRootView(control);
        SEL rootIconSel = NSSelectorFromString(@"iconImage");
        if (root && rootIconSel && [root respondsToSelector:rootIconSel]) {
            id riv = ((id (*)(id, SEL))objc_msgSend)(root, rootIconSel);
            if ([riv isKindOfClass:UIImageView.class]) {
                UIImage *cand = ((UIImageView *)riv).image;
                if (I27TBSystemTabImageIsVisible(cand)) img = cand;
            }
        }
    }
    if (!img) {
        CGFloat slotW = MAX(control.bounds.size.width, 64.0);
        img = I27TBTabExtractImageFromSubtree(control, slotW, scale, YES);
    }
    if (!img) return nil;
    if (@available(iOS 13.0, *)) {
        if (img.symbolImage) return img;
    }
    if (img.renderingMode == UIImageRenderingModeAlwaysTemplate) return img;
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static UIImage *I27TBWeChatLiquidGlassIcon(NSInteger index, BOOL selected, CGFloat scale) {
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

UIImage *I27TBSystemTabBarIconForState(UIView *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected) {
    if (NSClassFromString(@"MMTabBar") != nil && count == 4 && index >= 0 && index < 4 && !I27TBActiveThemeBoxTheme()) {
        CGFloat scale = bar.traitCollection.displayScale;
        if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
        UIImage *wcImg = I27TBWeChatLiquidGlassIcon(index, selected, scale);
        if (wcImg) return wcImg;
    }
    if (I27TBSystemTabIsQQHost() && control && [control isKindOfClass:I27TBQQButtonClass()]) {
        CGFloat scale = bar.traitCollection.displayScale;
        if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
        UIImage *qqImg = I27TBQQExtractButtonIcon(control, selected, scale);
        if (qqImg) return qqImg;
    }
    if (I27TBSystemTabIsCustomBar(bar)) {
        return I27TBSystemTabCustomIconForState(bar, control, index, count, selected);
    }
    return I27TBSystemTabBarIconForTab(bar, control, index, count);
}

static UIColor *I27TBParseHexColorString(NSString *raw) {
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

static id I27TBActiveThemeBoxTheme(void) {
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

static id I27TBActiveThemeBoxInfo(void) {
    if (!I27TBActiveThemeBoxTheme()) return nil;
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

static UIImage *I27TBThemeBoxImageForSelector(id theme, const char *selName) {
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

UIImage *I27TBSystemTabBadgeImage(UIView *bar, UIView *control, NSInteger index, NSString *badge) {
    (void)bar; (void)control; (void)index;
    if (badge.length == 0) return nil;
    id theme = I27TBActiveThemeBoxTheme();
    if (!theme) return nil;
    BOOL isRedDot = [badge isEqualToString:@"\u200B"];
    if (isRedDot) {
        UIImage *small = I27TBThemeBoxImageForSelector(theme, "badgeSmall");
        if (small) return small;
    }
    UIImage *tabBadge = I27TBThemeBoxImageForSelector(theme, "tabBarBadge");
    if (tabBadge) return tabBadge;
    return I27TBThemeBoxImageForSelector(theme, "badge");
}

UIColor *I27TBSystemTabBadgeColor(UIView *bar, UIView *control, NSInteger index, UIColor *fallbackColor, BOOL dark) {
    (void)bar; (void)control; (void)index;
    id info = I27TBActiveThemeBoxInfo();
    if (info) {
        SEL primarySel = NSSelectorFromString(dark ? @"badgeColorDark" : @"badgeColor");
        SEL secondarySel = NSSelectorFromString(dark ? @"badgeColor" : @"badgeColorDark");
        if (primarySel && [info respondsToSelector:primarySel]) {
            UIColor *c = I27TBParseHexColorString(((id (*)(id, SEL))objc_msgSend)(info, primarySel));
            if (c) return c;
        }
        if (secondarySel && [info respondsToSelector:secondarySel]) {
            UIColor *c = I27TBParseHexColorString(((id (*)(id, SEL))objc_msgSend)(info, secondarySel));
            if (c) return c;
        }
    }
    return fallbackColor;
}

UIColor *I27TBSystemTabBadgeTextColor(UIView *bar, UIView *control, NSInteger index, BOOL dark) {
    (void)bar; (void)control; (void)index;
    id info = I27TBActiveThemeBoxInfo();
    if (info) {
        SEL primarySel = NSSelectorFromString(dark ? @"badgeTextColorDark" : @"badgeTextColor");
        SEL secondarySel = NSSelectorFromString(dark ? @"badgeTextColor" : @"badgeTextColorDark");
        if (primarySel && [info respondsToSelector:primarySel]) {
            UIColor *c = I27TBParseHexColorString(((id (*)(id, SEL))objc_msgSend)(info, primarySel));
            if (c) return c;
        }
        if (secondarySel && [info respondsToSelector:secondarySel]) {
            UIColor *c = I27TBParseHexColorString(((id (*)(id, SEL))objc_msgSend)(info, secondarySel));
            if (c) return c;
        }
    }
    return nil;
}

NSString *I27TBSystemTabBadgeValue(UIView *bar, UIView *control, NSInteger index) {
    if (I27TBSystemTabIsDouyinBar(bar)) {
        return I27TBDouyinBadgeValue(control);
    }
    UITabBar *tabBar = [bar isKindOfClass:UITabBar.class] ? (UITabBar *)bar : nil;
    NSArray<UITabBarItem *> *items = tabBar.items;
    if (index >= 0 && (NSUInteger)index < items.count) {
        NSString *native = items[(NSUInteger)index].badgeValue;
        if (native.length > 0) return native;
    }
    if (I27TBSystemTabIsCustomBar(bar)) {
        return I27TBCustomBadgeValue(control);
    }
    if (NSClassFromString(@"MMTabBar") != nil && control) {
        NSString *wcBadge = I27TBCustomBadgeValue(control);
        if (wcBadge.length > 0) return wcBadge;
        wcBadge = I27TBWeChatBadgeValueInBar(bar, control);
        if (wcBadge.length > 0) return wcBadge;
    }
    if (!I27TBSystemTabIsQQHost() || !control) return nil;
    UIView *root = I27TBFindQQToolBarRootView(control);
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

UIView *I27TBSystemTabSecondaryHostView(UIView *bar) {
    if (!I27TBSystemTabIsQQHost() || ![bar isKindOfClass:UITabBar.class]) return nil;
    UIView *skin = I27TBFindQQSkinTabBar((UITabBar *)bar);
    if (!skin || [skin isDescendantOfView:bar]) return nil;
    return skin;
}

UIView *I27TBSystemTabPreferredHostView(UIView *bar) {
    if (!I27TBSystemTabIsQQHost() || ![bar isKindOfClass:UITabBar.class]) return nil;
    UITabBarController *tbc = I27TBFindQQTabBarController((UITabBar *)bar);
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

NSInteger I27TBSystemTabTransitionState(UIView *bar) {
    if (!I27TBSystemTabIsQQHost() || ![bar isKindOfClass:UITabBar.class]) return 0;
    UITabBarController *tbc = I27TBFindQQTabBarController((UITabBar *)bar);
    if (!tbc) return 0;
    BOOL inSecondary = NO;
    UIViewController *selVC = tbc.selectedViewController;
    if ([selVC isKindOfClass:UINavigationController.class]) {
        UINavigationController *innerNav = (UINavigationController *)selVC;
        if (I27TBQQNavIsActivelyTransitioning(innerNav)) return 1;
        if (innerNav.viewControllers.count > 1) inSecondary = YES;
    }
    UINavigationController *outerNav = tbc.navigationController;
    if (outerNav) {
        if (I27TBQQNavIsActivelyTransitioning(outerNav)) return 1;
        if (outerNav.viewControllers.count > 1) inSecondary = YES;
    }
    return inSecondary ? 2 : 0;
}

BOOL I27TBSystemTabSecondaryHidden(UIView *bar) {
    if (!bar) return NO;
    if (I27TBSystemTabIsQQHost() && [bar isKindOfClass:UITabBar.class]) {
        UIView *skin = I27TBFindQQSkinTabBar((UITabBar *)bar);
        if (!skin) return NO;
        if (skin.hidden) return YES;
        CGFloat opacity = skin.alpha;
        if (skin.layer.animationKeys.count > 0) {
            CALayer *pres = skin.layer.presentationLayer;
            if (pres) opacity = pres.opacity;
        }
        return opacity <= 0.01;
    }
    if (I27TBSystemTabIsCustomBar(bar)) {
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

static BOOL I27TBQQCallZeroArgBoolMethod(id obj, SEL sel, BOOL *outVal) {
    if (!obj || !sel || ![obj respondsToSelector:sel]) return NO;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m || method_getNumberOfArguments(m) != 2) return NO;
    char ret[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    if (ret[0] != 'B' && ret[0] != 'c') return NO;
    if (outVal) *outVal = ((BOOL (*)(id, SEL))objc_msgSend)(obj, sel);
    return YES;
}

static id I27TBQQCallZeroArgObjectMethod(id obj, SEL sel) {
    if (!obj || !sel || ![obj respondsToSelector:sel]) return nil;
    Method m = class_getInstanceMethod(object_getClass(obj), sel);
    if (!m || method_getNumberOfArguments(m) != 2) return nil;
    char ret[16] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    if (ret[0] != '@') return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static BOOL I27TBQQCallZeroArgULongMethod(id obj, SEL sel, unsigned long long *outVal) {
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

static NSInteger I27TBQQQueryManagersDarkState(void) {
    BOOL answered = NO;
    BOOL val = NO;

    Class tmCls = NSClassFromString(@"QQThemeManager");
    id tm = I27TBQQCallZeroArgObjectMethod(tmCls, NSSelectorFromString(@"getInstance"));
    if (tm) {
        static const char *const kDarkSelectors[] = {
            "isNightSwitchOn",
            "isNightModeThemeEnabled",
            "isCommonNightModeThemeEnabled",
            "isConciseNightModeThemeEnabled",
        };
        for (size_t i = 0; i < sizeof(kDarkSelectors) / sizeof(kDarkSelectors[0]); ++i) {
            SEL s = NSSelectorFromString([NSString stringWithUTF8String:kDarkSelectors[i]]);
            if (I27TBQQCallZeroArgBoolMethod(tm, s, &val)) {
                answered = YES;
                if (val) return 1;
            }
        }
        unsigned long long tid = 0;
        if (I27TBQQCallZeroArgULongMethod(tm, NSSelectorFromString(@"currThemeId"), &tid) && tid > 0) {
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
    id qui = I27TBQQCallZeroArgObjectMethod(quiCls, NSSelectorFromString(@"sharedInstance"));
    if (qui) {
        unsigned long long tid = 0;
        if (I27TBQQCallZeroArgULongMethod(qui, NSSelectorFromString(@"curThemeID"), &tid)) {
            SEL themeSel = NSSelectorFromString(@"themeWithThemeID:");
            if (themeSel && [qui respondsToSelector:themeSel]) {
                Method m = class_getInstanceMethod(object_getClass(qui), themeSel);
                if (m && method_getNumberOfArguments(m) == 3) {
                    char ret[16] = {0}, a0[16] = {0};
                    method_getReturnType(m, ret, sizeof(ret));
                    method_getArgumentType(m, 2, a0, sizeof(a0));
                    if (ret[0] == '@' && (a0[0] == 'Q' || a0[0] == 'L' || a0[0] == 'I' || a0[0] == 'q')) {
                        id theme = ((id (*)(id, SEL, unsigned long long))objc_msgSend)(qui, themeSel, tid);
                        if (theme && I27TBQQCallZeroArgBoolMethod(theme, NSSelectorFromString(@"isDarkTheme"), &val)) {
                            answered = YES;
                            if (val) return 1;
                        }
                    }
                }
            }
        }
    }

    Class procCls = NSClassFromString(@"QQThemeDayNightProcessor");
    id proc = I27TBQQCallZeroArgObjectMethod(procCls, NSSelectorFromString(@"sharedInstance"));
    if (proc && I27TBQQCallZeroArgBoolMethod(proc, NSSelectorFromString(@"isNightSwitchOn"), &val)) {
        answered = YES;
        if (val) return 1;
    }

    Class gproCls = NSClassFromString(@"QQGProNightModeUtil");
    if (gproCls && I27TBQQCallZeroArgBoolMethod(gproCls, NSSelectorFromString(@"isNightMode"), &val)) {
        answered = YES;
        if (val) return 1;
    }

    Class hippyCls = NSClassFromString(@"QQHippyNightModeThemeHelper");
    if (hippyCls && I27TBQQCallZeroArgBoolMethod(hippyCls, NSSelectorFromString(@"isNightModeThemeEnabled"), &val)) {
        answered = YES;
        if (val) return 1;
    }

    return answered ? 0 : -1;
}

static BOOL I27TBColorRelativeLuminance(UIColor *color, UITraitCollection *traits, CGFloat *outChroma, CGFloat *outLuma) {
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

static NSInteger I27TBQQInspectVisualDarkState(UITabBar *bar, UIView * _Nullable skin) {
    NSInteger darkVotes = 0;
    NSInteger lightVotes = 0;
    UITraitCollection *traits = skin ? skin.traitCollection : bar.traitCollection;
    NSArray<UIView *> *controls = I27TBQQTabControls(bar, (NSInteger)bar.items.count);
    SEL tlSel = NSSelectorFromString(@"titleLabel");
    for (UIView *ctrl in controls) {
        if (I27TBSystemTabControlSelected(ctrl)) continue;
        id tlObj = tlSel ? I27TBQQCallZeroArgObjectMethod(ctrl, tlSel) : nil;
        if (![tlObj isKindOfClass:UILabel.class]) continue;
        UILabel *tl = (UILabel *)tlObj;
        if (tl.hidden || tl.alpha <= 0.01 || tl.text.length == 0) continue;
        CGFloat luma = 0;
        if (I27TBColorRelativeLuminance(tl.textColor, traits, NULL, &luma)) {
            if (luma > 0.60) darkVotes++;
            else if (luma < 0.40) lightVotes++;
        }
    }
    if (darkVotes != lightVotes) return darkVotes > lightVotes ? 1 : 0;

    if (skin) {
        CGFloat luma = 0;
        if (I27TBColorRelativeLuminance(skin.backgroundColor, traits, NULL, &luma)) {
            if (luma < 0.35) return 1;
            if (luma > 0.65) return 0;
        }
        Ivar bgIv = class_getInstanceVariable(object_getClass(skin), "_bgImageEffectView");
        const char *enc = bgIv ? ivar_getTypeEncoding(bgIv) : NULL;
        if (enc && enc[0] == '@') {
            id bgEffect = object_getIvar(skin, bgIv);
            if ([bgEffect isKindOfClass:UIView.class]) {
                UIView *ev = (UIView *)bgEffect;
                if (!ev.hidden && ev.alpha > 0.25 && I27TBColorRelativeLuminance(ev.backgroundColor, traits, NULL, &luma)) {
                    if (luma < 0.35) return 1;
                    if (luma > 0.65) return 0;
                }
            }
        }
    }
    return -1;
}

static void I27TBQQClearSkinStyleCache(UIView * _Nullable skin, BOOL includeTabOverride) {
    if (!skin || !pthread_main_np()) return;
    if (includeTabOverride) {
        objc_setAssociatedObject(skin, &I27TBQQSkinDarkStyleAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    objc_setAssociatedObject(skin, &I27TBQQSkinEffectDarkAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(skin, &I27TBQQSkinTitleDarkAssocKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

NSUInteger I27TBSystemTabQQThemeRevision(void) {
    return atomic_load_explicit(&I27TBQQThemeRevisionAtomic, memory_order_acquire);
}

void I27TBSystemTabBumpQQThemeRevision(void) {
    atomic_fetch_add_explicit(&I27TBQQThemeRevisionAtomic, 1, memory_order_acq_rel);
}

NSArray<NSString *> *I27TBSystemTabHostThemeNotificationNames(void) {
    if (!I27TBSystemTabIsQQHost()) return @[];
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
                id val = I27TBQQCallZeroArgObjectMethod(dnCls, NSSelectorFromString([NSString stringWithUTF8String:kSelNames[s]]));
                if ([val isKindOfClass:NSString.class] && [val length] > 0) {
                    [names addObject:val];
                }
            }
        }
        cached = [names array];
    });
    return cached ?: @[];
}

UIUserInterfaceStyle I27TBSystemTabEffectiveStyle(UIView *bar, UIUserInterfaceStyle baseStyle) {
    if (I27TBSystemTabIsDouyinBar(bar)) return I27TBDouyinEffectiveStyle((UITabBar *)bar, baseStyle);
    if (I27TBSystemTabIsCustomBar(bar)) return I27TBCustomEffectiveStyle(bar, baseStyle);
    if (!I27TBSystemTabIsQQHost() || ![bar isKindOfClass:UITabBar.class]) return baseStyle;
    UITabBar *tabBar = (UITabBar *)bar;
    UIView *skin = I27TBFindQQSkinTabBar(tabBar);
    if (skin) {
        NSNumber *tabDark = objc_getAssociatedObject(skin, &I27TBQQSkinDarkStyleAssocKey);
        if (tabDark != nil && tabDark.boolValue) return UIUserInterfaceStyleDark;
    }

    NSInteger mgrDark = I27TBQQQueryManagersDarkState();
    if (mgrDark == 1) return UIUserInterfaceStyleDark;

    NSInteger skinDark = -1;
    if (skin) {
        NSNumber *effDark = objc_getAssociatedObject(skin, &I27TBQQSkinEffectDarkAssocKey);
        NSNumber *titleDark = objc_getAssociatedObject(skin, &I27TBQQSkinTitleDarkAssocKey);
        if ((effDark != nil && effDark.boolValue) || (titleDark != nil && titleDark.boolValue)) {
            skinDark = 1;
        } else if (effDark != nil || titleDark != nil) {
            skinDark = 0;
        }
    }

    NSInteger visDark = I27TBQQInspectVisualDarkState(tabBar, skin);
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

UIColor *I27TBSystemTabPreferredSelectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle, UIView * _Nullable selectedControl) {
    if (I27TBSystemTabIsCustomBar(bar)) {
        return I27TBCustomPreferredSelectedTint(bar, effectiveStyle, selectedControl);
    }
    UIColor *fallback = bar.tintColor ?: UIColor.systemBlueColor;
    if (!I27TBSystemTabIsQQHost() || !bar) return fallback;
    BOOL isDark = (effectiveStyle == UIUserInterfaceStyleDark) ||
        (effectiveStyle == UIUserInterfaceStyleUnspecified && bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:
        (isDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight)];

    if (selectedControl) {
        id tlObj = I27TBQQCallZeroArgObjectMethod(selectedControl, NSSelectorFromString(@"titleLabel"));
        if ([tlObj isKindOfClass:UILabel.class]) {
            UILabel *tl = (UILabel *)tlObj;
            CGFloat chroma = 0, luma = 0;
            if (!tl.hidden && tl.alpha > 0.01 && tl.textColor &&
                I27TBColorRelativeLuminance(tl.textColor, traits, &chroma, &luma)) {
                BOOL ok = isDark ? ((chroma > 0.18 && luma >= 0.15) || luma >= 0.45) : (luma <= 0.78);
                if (ok) return [tl.textColor resolvedColorWithTraitCollection:traits];
            }
        }
    }

    CGFloat chroma = 0, luma = 0;
    if (bar.tintColor && I27TBColorRelativeLuminance(bar.tintColor, traits, &chroma, &luma)) {
        BOOL ok = isDark ? ((chroma > 0.18 && luma >= 0.15) || luma >= 0.45) : (luma <= 0.78);
        if (ok) return [bar.tintColor resolvedColorWithTraitCollection:traits];
    }
    return isDark ? [UIColor.systemBlueColor resolvedColorWithTraitCollection:traits] : fallback;
}

UIColor * _Nullable I27TBSystemTabPreferredUnselectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle) {
    if (I27TBSystemTabIsCustomBar(bar)) {
        return I27TBCustomPreferredUnselectedTint(bar, effectiveStyle);
    }
    UITabBar *tabBar = [bar isKindOfClass:UITabBar.class] ? (UITabBar *)bar : nil;
    if (!I27TBSystemTabIsQQHost() || !tabBar) return tabBar.unselectedItemTintColor;
    UIColor *raw = tabBar.unselectedItemTintColor;
    if (!raw) return nil;
    BOOL isDark = (effectiveStyle == UIUserInterfaceStyleDark) ||
        (effectiveStyle == UIUserInterfaceStyleUnspecified && bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:
        (isDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight)];
    CGFloat luma = 0;
    if (!I27TBColorRelativeLuminance(raw, traits, NULL, &luma)) return nil;
    if (isDark && luma < 0.55) return nil;
    if (!isDark && luma > 0.55) return nil;
    return [raw resolvedColorWithTraitCollection:traits];
}

static char I27TBQQExtraSkinMaskKey;
static char I27TBQQTransBarMaskKey;
#define I27TB_MAX_QQ_MASKED_TRANS 16
static __weak UIView *I27TBQQMaskedTransViews[I27TB_MAX_QQ_MASKED_TRANS];
static __weak CALayer *I27TBQQMaskedTransMasks[I27TB_MAX_QQ_MASKED_TRANS];
static NSUInteger I27TBQQMaskedTransCount;

static void I27TBQQRestoreMaskedTransViews(void) {
    if (!pthread_main_np() || I27TBQQMaskedTransCount == 0) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < I27TBQQMaskedTransCount; ++i) {
        UIView *v = I27TBQQMaskedTransViews[i];
        CALayer *m = I27TBQQMaskedTransMasks[i];
        if (v && m && v.layer.mask == m) {
            v.layer.mask = nil;
        }
        I27TBQQMaskedTransViews[i] = nil;
        I27TBQQMaskedTransMasks[i] = nil;
    }
    I27TBQQMaskedTransCount = 0;
    [CATransaction commit];
}

static void I27TBQQMaskSecondarySkin(UIView *skin, UITabBar *bar) {
    if (!I27TBSystemTabIsQQHost() || !pthread_main_np() || !skin || !bar) return;
    if (![I27TBSystemTabsBridge hasPresentedOverlay:bar]) return;
    CALayer *layer = skin.layer;
    if (!layer) return;
    UIView *primary = I27TBFindQQSkinTabBar(bar);
    if (!primary || primary == skin) {
        I27TBSystemTabSyncSecondaryMask(bar, YES);
        return;
    }
    CALayer *extraMask = objc_getAssociatedObject(skin, &I27TBQQExtraSkinMaskKey);
    if (!extraMask) {
        extraMask = [CALayer layer];
        extraMask.backgroundColor = UIColor.clearColor.CGColor;
        objc_setAssociatedObject(skin, &I27TBQQExtraSkinMaskKey, extraMask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
    for (NSUInteger i = 0; i < I27TBQQMaskedTransCount; ) {
        UIView *ev = I27TBQQMaskedTransViews[i];
        if (!ev) {
            NSUInteger last = I27TBQQMaskedTransCount - 1;
            I27TBQQMaskedTransViews[i] = I27TBQQMaskedTransViews[last];
            I27TBQQMaskedTransMasks[i] = I27TBQQMaskedTransMasks[last];
            I27TBQQMaskedTransViews[last] = nil;
            I27TBQQMaskedTransMasks[last] = nil;
            I27TBQQMaskedTransCount = last;
            continue;
        }
        if (ev == skin) { tracked = YES; break; }
        ++i;
    }
    if (!tracked && I27TBQQMaskedTransCount < I27TB_MAX_QQ_MASKED_TRANS) {
        I27TBQQMaskedTransViews[I27TBQQMaskedTransCount] = skin;
        I27TBQQMaskedTransMasks[I27TBQQMaskedTransCount] = extraMask;
        I27TBQQMaskedTransCount++;
    }
}

static BOOL I27TBQQViewLooksLikeTransitionTabBar(UIView *view, UIView *container, CGFloat winW,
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

static void I27TBQQSuppressTransitionBars(UITabBar *bar) {
    if (!I27TBSystemTabIsQQHost() || !pthread_main_np() || !bar || I27TBSystemTabIsCapturing()) return;
    if (![I27TBSystemTabsBridge hasPresentedOverlay:bar]) return;
    if (!I27TBSystemTabPreferredHostView(bar)) return;
    UIView *overlay = [I27TBSystemTabsBridge overlayViewForBar:bar];
    UIWindow *win = bar.window ?: overlay.window;
    if (!win) return;
    CGFloat winW = win.bounds.size.width;
    if (!isfinite(winW) || winW < 260.0) return;

    Class skinCls = I27TBQQSkinTabBarClass();
    Class rootCls = I27TBQQToolBarRootViewClass();
    Class btnCls = I27TBQQButtonClass();
    UITabBarController *tbc = I27TBFindQQTabBarController(bar);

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
            if (!I27TBQQViewLooksLikeTransitionTabBar(sub, container, winW, skinCls, rootCls, btnCls)) continue;
            CALayer *layer = sub.layer;
            if (!layer) continue;
            if (I27TBQQSkinWatchedLayer == layer && I27TBQQSkinMaskLayer && layer.mask == I27TBQQSkinMaskLayer) continue;
            CALayer *tMask = objc_getAssociatedObject(sub, &I27TBQQTransBarMaskKey);
            if (!tMask) {
                tMask = [CALayer layer];
                tMask.backgroundColor = UIColor.clearColor.CGColor;
                objc_setAssociatedObject(sub, &I27TBQQTransBarMaskKey, tMask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (layer.mask != tMask || !CGRectEqualToRect(tMask.frame, sub.bounds)) {
                [CATransaction begin];
                [CATransaction setDisableActions:YES];
                tMask.frame = sub.bounds;
                if (layer.mask != tMask) layer.mask = tMask;
                [CATransaction commit];
                I27TBSystemTabNote([NSString stringWithFormat:@"qq-trans-bar-masked:%s", class_getName([sub class])], bar);
            }
            BOOL tracked = NO;
            for (NSUInteger i = 0; i < I27TBQQMaskedTransCount; ) {
                UIView *ev = I27TBQQMaskedTransViews[i];
                if (!ev) {
                    NSUInteger last = I27TBQQMaskedTransCount - 1;
                    I27TBQQMaskedTransViews[i] = I27TBQQMaskedTransViews[last];
                    I27TBQQMaskedTransMasks[i] = I27TBQQMaskedTransMasks[last];
                    I27TBQQMaskedTransViews[last] = nil;
                    I27TBQQMaskedTransMasks[last] = nil;
                    I27TBQQMaskedTransCount = last;
                    continue;
                }
                if (ev == sub) { tracked = YES; break; }
                ++i;
            }
            if (!tracked && I27TBQQMaskedTransCount < I27TB_MAX_QQ_MASKED_TRANS) {
                I27TBQQMaskedTransViews[I27TBQQMaskedTransCount] = sub;
                I27TBQQMaskedTransMasks[I27TBQQMaskedTransCount] = tMask;
                I27TBQQMaskedTransCount++;
            }
        }
    }
}

void I27TBSystemTabSyncSecondaryMask(UIView *bar, BOOL presented) {
    if (!I27TBSystemTabIsQQHost() || !pthread_main_np()) return;
    UIView *skin = [bar isKindOfClass:UITabBar.class] ? I27TBFindQQSkinTabBar((UITabBar *)bar) : nil;
    if (!presented || !skin) {
        CALayer *prev = I27TBQQSkinWatchedLayer;
        if (prev && I27TBQQSkinMaskLayer && prev.mask == I27TBQQSkinMaskLayer) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            prev.mask = nil;
            [CATransaction commit];
        }
        I27TBQQSkinWatchedLayer = nil;
        atomic_store_explicit(&I27TBQQSkinLayerPtrAtomic, NULL, memory_order_release);
        if (!presented) I27TBQQRestoreMaskedTransViews();
        return;
    }
    CALayer *layer = skin.layer;
    if (!layer) return;
    if (!I27TBQQSkinMaskLayer) {
        I27TBQQSkinMaskLayer = [CALayer layer];
        I27TBQQSkinMaskLayer.backgroundColor = UIColor.clearColor.CGColor;
    }
    if (I27TBQQSkinWatchedLayer != layer) {
        CALayer *old = I27TBQQSkinWatchedLayer;
        if (old && old.mask == I27TBQQSkinMaskLayer) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            old.mask = nil;
            [CATransaction commit];
        }
        I27TBQQSkinWatchedLayer = layer;
        atomic_store_explicit(&I27TBQQSkinLayerPtrAtomic, (__bridge void *)layer, memory_order_release);
    }
    if (layer.mask != I27TBQQSkinMaskLayer || !CGRectEqualToRect(I27TBQQSkinMaskLayer.frame, skin.bounds)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        I27TBQQSkinMaskLayer.frame = skin.bounds;
        if (layer.mask != I27TBQQSkinMaskLayer) layer.mask = I27TBQQSkinMaskLayer;
        [CATransaction commit];
    }
    if (I27TBSystemTabTransitionState(bar) == 1 && [bar isKindOfClass:UITabBar.class]) {
        I27TBQQSuppressTransitionBars((UITabBar *)bar);
    }
}

BOOL I27TBSystemTabControlSelected(UIView *control) {
    if (I27TBSystemTabIsDouyinHost() && [control isKindOfClass:I27TBDouyinGeneralButtonClass()]) {
        NSInteger st = I27TBDouyinButtonStatus(control);
        if (st >= 0) return st == 2;
    }
    if ([control respondsToSelector:@selector(isSelected)]) {
        if (((BOOL (*)(id, SEL))objc_msgSend)(control, @selector(isSelected))) return YES;
    }
    if (I27TBSystemTabIsQQHost()) {
        UIView *root = I27TBFindQQToolBarRootView(control);
        if (root && [root respondsToSelector:@selector(isSelected)]) {
            return ((BOOL (*)(id, SEL))objc_msgSend)(root, @selector(isSelected));
        }
    }
    return NO;
}

BOOL I27TBSystemTabControlEnabled(UIView *control) {
    if (I27TBSystemTabIsDouyinHost() && [control isKindOfClass:I27TBDouyinGeneralButtonClass()]) {
        return !control.hidden && control.alpha > 0.01;
    }
    if (I27TBSystemTabIsCustomTargetHost() &&
        !(I27TBTabBarButtonClass() && [control isKindOfClass:I27TBTabBarButtonClass()])) {
        return !control.hidden && control.alpha > 0.01;
    }
    if ([control isKindOfClass:UIControl.class]) return ((UIControl *)control).enabled;
    return YES;
}

NSInteger I27TBSystemTabSelectedIndex(UIView *bar, NSArray<UIView *> *controls) {
    if (I27TBSystemTabIsDouyinBar(bar)) {
        UITabBarController *tbc = I27TBDouyinTabBarController((UITabBar *)bar);
        if (tbc) {
            NSInteger curSel = (NSInteger)tbc.selectedIndex;
            for (NSUInteger i = 0; i < controls.count; i++) {
                NSInteger validIdx = I27TBDouyinButtonValidIndex(controls[i]);
                if (validIdx >= 0 && validIdx == curSel) return (NSInteger)i;
            }
        }
        for (NSUInteger i = 0; i < controls.count; i++) {
            if (I27TBSystemTabControlSelected(controls[i])) return (NSInteger)i;
        }
        return -1;
    }
    if (I27TBSystemTabIsCustomBar(bar)) {
        return I27TBCustomSelectedIndex(bar, controls);
    }
    UITabBar *tabBar = [bar isKindOfClass:UITabBar.class] ? (UITabBar *)bar : nil;
    if (tabBar.selectedItem && tabBar.items) {
        NSUInteger index = [tabBar.items indexOfObjectIdenticalTo:tabBar.selectedItem];
        if (index != NSNotFound && index < controls.count) return (NSInteger)index;
    }
    for (NSUInteger i = 0; i < controls.count; i++) {
        if (I27TBSystemTabControlSelected(controls[i])) return (NSInteger)i;
    }
    if (I27TBSystemTabIsQQHost() && tabBar) {
        Class tbcCls = I27TBQQTabBarControllerClass();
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

static BOOL I27TBQQActivateControl(UITabBar *bar, UIView *control, NSInteger index) {
    if (!I27TBSystemTabIsQQHost() || ![control isKindOfClass:I27TBQQButtonClass()] || ![control isKindOfClass:UIControl.class]) {
        return NO;
    }
    UIControl *button = (UIControl *)control;
    if (!button.enabled) return NO;
    UIView *skin = I27TBFindQQSkinTabBar(bar);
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
    UIControlEvents nativeEvent = I27TBActivationEvent(button);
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
        Class tbcCls = I27TBQQTabBarControllerClass();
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

BOOL I27TBActivateSystemTabControl(UIView *bar, UIView *control, NSInteger index) {
    if (!NSThread.isMainThread || I27TBSystemTabIsCapturing()) return NO;
    if (!bar || !control || !control.window || !bar.window || index < 0) return NO;
    if (I27TBSystemTabIsDouyinBar(bar) && [control isKindOfClass:I27TBDouyinGeneralButtonClass()]) {
        return I27TBDouyinActivateControl((UITabBar *)bar, control, index);
    }
    if (I27TBSystemTabIsQQHost() && [bar isKindOfClass:UITabBar.class] && [control isKindOfClass:I27TBQQButtonClass()]) {
        return I27TBQQActivateControl((UITabBar *)bar, control, index);
    }
    if (I27TBSystemTabIsCustomBar(bar)) {
        return I27TBCustomActivateControl(bar, control, index);
    }
    if (![bar isKindOfClass:UITabBar.class]) return NO;
    Class buttonClass = I27TBTabBarButtonClass();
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
    UIControlEvents nativeEvent = I27TBActivationEvent(button);
    if (nativeEvent) {
        [button sendActionsForControlEvents:nativeEvent];
        return YES;
    }
    I27TBSystemTabNote(@"no-button-action", bar);
    return NO;
}

static int I27TBResourceAnchor;

NSString *I27TBTabResourceBundlePath(void) {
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

static BOOL I27TBIsBaseBar(UIView *bar) {
    if (!pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing() || !bar) return NO;
    if ([bar isKindOfClass:UITabBar.class]) return YES;
    return I27TBSystemTabIsCustomBar(bar);
}

#define I27TB_MAX_WATCHED_BARS 16
static void *I27TBWatchedLayerPtrs[I27TB_MAX_WATCHED_BARS];
static void *I27TBWatchedMaskPtrs[I27TB_MAX_WATCHED_BARS];
static _Atomic(void *) I27TBWatchedLayerPtrsAtomic[I27TB_MAX_WATCHED_BARS];
static __weak UIView *I27TBWatchedBars[I27TB_MAX_WATCHED_BARS];
static __weak CALayer *I27TBWatchedMasks[I27TB_MAX_WATCHED_BARS];
static NSUInteger I27TBWatchedCount;
static atomic_uint I27TBWatchedCountAtomic = ATOMIC_VAR_INIT(0);

#define I27TB_MAX_PORTAL_OVERLAYS 16
static void *I27TBActivePortalPtrs[I27TB_MAX_PORTAL_OVERLAYS];
static __weak CALayer *I27TBActivePortalLayers[I27TB_MAX_PORTAL_OVERLAYS];
static NSUInteger I27TBActivePortalCount;
static atomic_uint I27TBActivePortalCountAtomic = ATOMIC_VAR_INIT(0);

static BOOL I27TBInOverlayRender;
static BOOL I27TBInOverlaySnapshot;

static NSInteger I27TBFindWatchedLayerIndex(CALayer *layer) {
    if (!layer || I27TBWatchedCount == 0) return -1;
    void *ptr = (__bridge void *)layer;
    for (NSUInteger i = 0; i < I27TBWatchedCount; ++i) {
        if (I27TBWatchedLayerPtrs[i] == ptr) return (NSInteger)i;
    }
    return -1;
}

static BOOL I27TBIsWatchedLayerPtrFast(void *ptr) {
    if (!ptr) return NO;
    if (__builtin_expect(atomic_load_explicit(&I27TBQQSkinLayerPtrAtomic, memory_order_relaxed) == ptr, 0)) {
        return YES;
    }
    unsigned int count = atomic_load_explicit(&I27TBWatchedCountAtomic, memory_order_relaxed);
    if (__builtin_expect(count == 0, 1)) return NO;
    if (count > I27TB_MAX_WATCHED_BARS) count = I27TB_MAX_WATCHED_BARS;
    for (unsigned int i = 0; i < count; ++i) {
        if (atomic_load_explicit(&I27TBWatchedLayerPtrsAtomic[i], memory_order_relaxed) == ptr) {
            return YES;
        }
    }
    return NO;
}

static void I27TBRemoveWatchedSlot(NSUInteger idx) {
    if (idx >= I27TBWatchedCount) return;
    NSUInteger last = I27TBWatchedCount - 1;
    if (idx != last) {
        I27TBWatchedLayerPtrs[idx] = I27TBWatchedLayerPtrs[last];
        I27TBWatchedMaskPtrs[idx] = I27TBWatchedMaskPtrs[last];
        atomic_store_explicit(&I27TBWatchedLayerPtrsAtomic[idx], I27TBWatchedLayerPtrs[last], memory_order_relaxed);
        I27TBWatchedBars[idx] = I27TBWatchedBars[last];
        I27TBWatchedMasks[idx] = I27TBWatchedMasks[last];
    }
    I27TBWatchedLayerPtrs[last] = NULL;
    I27TBWatchedMaskPtrs[last] = NULL;
    atomic_store_explicit(&I27TBWatchedLayerPtrsAtomic[last], NULL, memory_order_relaxed);
    I27TBWatchedBars[last] = nil;
    I27TBWatchedMasks[last] = nil;
    I27TBWatchedCount = last;
    atomic_store_explicit(&I27TBWatchedCountAtomic, (unsigned int)last, memory_order_release);
}

static void I27TBRemovePortalSlot(NSUInteger idx) {
    if (idx >= I27TBActivePortalCount) return;
    NSUInteger last = I27TBActivePortalCount - 1;
    if (idx != last) {
        I27TBActivePortalPtrs[idx] = I27TBActivePortalPtrs[last];
        I27TBActivePortalLayers[idx] = I27TBActivePortalLayers[last];
    }
    I27TBActivePortalPtrs[last] = NULL;
    I27TBActivePortalLayers[last] = nil;
    I27TBActivePortalCount = last;
    atomic_store_explicit(&I27TBActivePortalCountAtomic, (unsigned int)last, memory_order_release);
}

static void I27TBTrackPortalOverlay(CALayer *portalLayer) {
    if (!portalLayer) return;
    void *ptr = (__bridge void *)portalLayer;
    for (NSUInteger i = 0; i < I27TBActivePortalCount; ) {
        CALayer *existing = I27TBActivePortalLayers[i];
        if (!existing) {
            I27TBRemovePortalSlot(i);
            continue;
        }
        if (existing == portalLayer || I27TBActivePortalPtrs[i] == ptr) {
            I27TBActivePortalPtrs[i] = ptr;
            I27TBActivePortalLayers[i] = portalLayer;
            return;
        }
        ++i;
    }
    if (I27TBActivePortalCount < I27TB_MAX_PORTAL_OVERLAYS) {
        I27TBActivePortalPtrs[I27TBActivePortalCount] = ptr;
        I27TBActivePortalLayers[I27TBActivePortalCount] = portalLayer;
        I27TBActivePortalCount++;
        atomic_store_explicit(&I27TBActivePortalCountAtomic, (unsigned int)I27TBActivePortalCount, memory_order_release);
    }
}

static BOOL I27TBHasTrackedPortalOverlay(CALayer *portalLayer) {
    if (__builtin_expect(atomic_load_explicit(&I27TBActivePortalCountAtomic, memory_order_relaxed) == 0 || !portalLayer, 1)) {
        return NO;
    }
    void *ptr = (__bridge void *)portalLayer;
    for (NSUInteger i = 0; i < I27TBActivePortalCount; ++i) {
        if (I27TBActivePortalPtrs[i] == ptr) return YES;
    }
    return NO;
}

static char I27TBPortalOverlayLayerKey;
static Class I27TBPortalLayerClass;

static UIView *I27TBFindWatchedBarForLayer(CALayer *layer, BOOL *outIsExact) {
    if (outIsExact) *outIsExact = NO;
    if (!layer || I27TBWatchedCount == 0) return nil;
    void *qqSkinPtr = atomic_load_explicit(&I27TBQQSkinLayerPtrAtomic, memory_order_relaxed);
    CALayer *cur = layer;
    for (int hop = 0; cur && hop < 8; ++hop) {
        if (qqSkinPtr && (__bridge void *)cur == qqSkinPtr) {
            CALayer *watchedSkin = I27TBQQSkinWatchedLayer;
            if (watchedSkin == cur && [watchedSkin.delegate isKindOfClass:UIView.class]) {
                UITabBar *qqBar = I27TBFindQQBarForSkin((UIView *)watchedSkin.delegate);
                if (qqBar && I27TBFindWatchedLayerIndex(qqBar.layer) >= 0) {
                    if (outIsExact) *outIsExact = (hop == 0);
                    return qqBar;
                }
            }
        }
        NSInteger idx = I27TBFindWatchedLayerIndex(cur);
        if (idx >= 0) {
            UIView *bar = I27TBWatchedBars[idx];
            CALayer *expected = I27TBWatchedMasks[idx];
            if (!bar || !expected || bar.layer != cur) {
                I27TBRemoveWatchedSlot((NSUInteger)idx);
                return nil;
            }
            if (outIsExact) *outIsExact = (hop == 0);
            return bar;
        }
        cur = cur.superlayer;
    }
    return nil;
}

static UIView *I27TBFindWatchedBarForView(UIView *view, BOOL *outIsExact) {
    if (outIsExact) *outIsExact = NO;
    if (!view || I27TBWatchedCount == 0) return nil;
    Class qqSkinCls = I27TBSystemTabIsQQHost() ? I27TBQQSkinTabBarClass() : Nil;
    UIView *cur = view;
    for (int hop = 0; cur && hop < 8; ++hop) {
        if (qqSkinCls && [cur isKindOfClass:qqSkinCls]) {
            UITabBar *qqBar = I27TBFindQQBarForSkin(cur);
            if (qqBar && I27TBFindWatchedLayerIndex(qqBar.layer) >= 0) {
                if (outIsExact) *outIsExact = (hop == 0);
                return qqBar;
            }
        }
        NSInteger idx = I27TBFindWatchedLayerIndex(cur.layer);
        if (idx >= 0) {
            UIView *bar = I27TBWatchedBars[idx];
            CALayer *expected = I27TBWatchedMasks[idx];
            if (!bar || !expected || bar != cur) {
                I27TBRemoveWatchedSlot((NSUInteger)idx);
                return nil;
            }
            if (outIsExact) *outIsExact = (hop == 0);
            return bar;
        }
        cur = cur.superview;
    }
    return nil;
}

void I27TBSystemTabWatchBarLayer(UIView *bar, CALayer *mask) {
    if (!pthread_main_np() || !bar || !mask) return;
    CALayer *layer = bar.layer;
    if (!layer) return;
    void *ptr = (__bridge void *)layer;
    void *maskPtr = (__bridge void *)mask;
    // Steady-state O(1) fast return: avoids object_getClass and __weak lock
    // traffic on 120Hz presentation frames when the exact (layer, mask) is
    // already registered.
    for (NSUInteger i = 0; i < I27TBWatchedCount; ++i) {
        if (I27TBWatchedLayerPtrs[i] == ptr && I27TBWatchedMaskPtrs[i] == maskPtr) {
            return;
        }
    }
    Class barCls = object_getClass(bar);
    if (barCls && barCls != UITabBar.class && barCls != UIView.class) {
        I27TBEnsureSubclassSnapshotHooks(barCls);
    }
    for (NSUInteger i = 0; i < I27TBWatchedCount; ) {
        UIView *existingBar = I27TBWatchedBars[i];
        CALayer *existingMask = I27TBWatchedMasks[i];
        if (!existingBar || !existingMask) {
            I27TBRemoveWatchedSlot(i);
            continue;
        }
        if (existingBar == bar || I27TBWatchedLayerPtrs[i] == ptr) {
            I27TBWatchedLayerPtrs[i] = ptr;
            I27TBWatchedMaskPtrs[i] = maskPtr;
            atomic_store_explicit(&I27TBWatchedLayerPtrsAtomic[i], ptr, memory_order_release);
            I27TBWatchedBars[i] = bar;
            I27TBWatchedMasks[i] = mask;
            return;
        }
        ++i;
    }
    if (I27TBWatchedCount < I27TB_MAX_WATCHED_BARS) {
        I27TBWatchedLayerPtrs[I27TBWatchedCount] = ptr;
        I27TBWatchedMaskPtrs[I27TBWatchedCount] = maskPtr;
        atomic_store_explicit(&I27TBWatchedLayerPtrsAtomic[I27TBWatchedCount], ptr, memory_order_release);
        I27TBWatchedBars[I27TBWatchedCount] = bar;
        I27TBWatchedMasks[I27TBWatchedCount] = mask;
        I27TBWatchedCount++;
        atomic_store_explicit(&I27TBWatchedCountAtomic, (unsigned int)I27TBWatchedCount, memory_order_release);
    }
}

void I27TBSystemTabUnwatchBarLayer(UIView *bar) {
    if (!pthread_main_np() || !bar || I27TBWatchedCount == 0) return;
    void *ptr = (__bridge void *)bar.layer;
    for (NSUInteger i = 0; i < I27TBWatchedCount; ) {
        UIView *existingBar = I27TBWatchedBars[i];
        if (!existingBar || existingBar == bar || (ptr && I27TBWatchedLayerPtrs[i] == ptr)) {
            I27TBRemoveWatchedSlot(i);
            continue;
        }
        ++i;
    }
}

static void I27TBRenderOverlayInContextUnlocked(UIView *overlay, CGRect frameInBar, CGContextRef ctx) {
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

static void I27TBRenderOverlayInContext(UIView *overlay, CGRect frameInBar, CGContextRef ctx) {
    if (!overlay || !ctx || I27TBInOverlayRender || CGRectIsEmpty(frameInBar)) return;
    I27TBInOverlayRender = YES;
    I27TBRenderOverlayInContextUnlocked(overlay, frameInBar, ctx);
    I27TBInOverlayRender = NO;
}

static UIImage *I27TBRenderOverlayImage(UIView *overlay, CGRect frameInBar, CGFloat pad, CGFloat scale) {
    if (!overlay || CGRectIsEmpty(frameInBar)) return nil;
    CGSize canvas = CGSizeMake(frameInBar.size.width + pad * 2.0, frameInBar.size.height + pad * 2.0);
    if (canvas.width <= 0 || canvas.height <= 0) return nil;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.opaque = NO;
    fmt.scale = (isfinite(scale) && scale > 0) ? scale : UIScreen.mainScreen.scale;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:canvas format:fmt];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGRect target = CGRectMake(pad, pad, frameInBar.size.width, frameInBar.size.height);
        I27TBRenderOverlayInContext(overlay, target, ctx.CGContext);
    }];
}

static UIView *I27TBMakeOverlaySnapshotView(UIView *bar, CGRect rect, BOOL afterUpdates) {
    UIView *overlay = [I27TBSystemTabsBridge overlayViewForBar:bar];
    CGRect frameInBar = [I27TBSystemTabsBridge overlayFrameInBar:bar];
    if (!overlay || CGRectIsEmpty(frameInBar) || CGRectIsEmpty(rect)) return nil;
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, rect.size.width, rect.size.height)];
    wrap.backgroundColor = UIColor.clearColor;
    wrap.opaque = NO;
    wrap.clipsToBounds = NO;
    wrap.userInteractionEnabled = NO;
    if (I27TBSystemTabIsQQHost() && I27TBSystemTabPreferredHostView(bar) != nil) {
        I27TBSystemTabNote(@"qq-snapshot-suppressed", bar);
        I27TBWakeBarForHost(bar, 0.65);
        return wrap;
    }
    I27TBInOverlaySnapshot = YES;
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
        if ((I27TBSystemTabIsDouyinBar(bar) || I27TBSystemTabIsCustomBar(bar)) &&
            I27TBSystemTabEffectiveStyle(bar, bar.traitCollection.userInterfaceStyle) == UIUserInterfaceStyleDark) {
            I27TBSystemTabStyleDouyinGlass(snap, YES);
        }
        snap.frame = shifted;
        [wrap addSubview:snap];
    } else {
        CGFloat pad = 12.0;
        CGFloat scale = bar.traitCollection.displayScale;
        if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
        UIImage *img = I27TBRenderOverlayImage(overlay, shifted, pad, scale);
        if (img) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:img];
            iv.frame = CGRectInset(shifted, -pad, -pad);
            [wrap addSubview:iv];
        }
    }
    I27TBRenderSearchOverlaySubtree(bar, wrap, rect, afterUpdates);
    I27TBInOverlaySnapshot = NO;
    I27TBSystemTabNote(@"snapshot-bar-intercepted", bar);
    I27TBWakeBarForHost(bar, 0.65);
    return wrap;
}

static void I27TBClearPortalOverlay(CALayer *portalLayer) {
    if (__builtin_expect(!I27TBHasTrackedPortalOverlay(portalLayer), 1)) return;
    void *ptr = (__bridge void *)portalLayer;
    for (NSUInteger i = 0; i < I27TBActivePortalCount; ) {
        CALayer *existingLayer = I27TBActivePortalLayers[i];
        if (!existingLayer || existingLayer == portalLayer || I27TBActivePortalPtrs[i] == ptr) {
            I27TBRemovePortalSlot(i);
            continue;
        }
        ++i;
    }
    CALayer *existing = objc_getAssociatedObject(portalLayer, &I27TBPortalOverlayLayerKey);
    if (existing) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [existing removeFromSuperlayer];
        [CATransaction commit];
        objc_setAssociatedObject(portalLayer, &I27TBPortalOverlayLayerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void I27TBApplyPortalOverlay(CALayer *portalLayer, UIView *bar) {
    if (!portalLayer || !bar) return;
    if (I27TBSystemTabIsQQHost() && I27TBSystemTabPreferredHostView(bar) != nil) {
        I27TBClearPortalOverlay(portalLayer);
        I27TBSystemTabNote(@"qq-portal-suppressed", bar);
        return;
    }
    UIView *overlay = [I27TBSystemTabsBridge overlayViewForBar:bar];
    CGRect frameInBar = [I27TBSystemTabsBridge overlayFrameInBar:bar];
    if (!overlay || CGRectIsEmpty(frameInBar)) {
        I27TBClearPortalOverlay(portalLayer);
        return;
    }
    CGFloat pad = 12.0;
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
    UIImage *img = I27TBRenderOverlayImage(overlay, frameInBar, pad, scale);
    if (!img || !img.CGImage) {
        I27TBClearPortalOverlay(portalLayer);
        return;
    }
    CALayer *layer = objc_getAssociatedObject(portalLayer, &I27TBPortalOverlayLayerKey);
    if (!layer) {
        layer = [CALayer layer];
        layer.contentsGravity = kCAGravityResize;
        objc_setAssociatedObject(portalLayer, &I27TBPortalOverlayLayerKey, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    I27TBTrackPortalOverlay(portalLayer);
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

static UIView *(*I27TBOrigSnapshotView)(UITabBar *, SEL, BOOL);
static UIView *(*I27TBOrigSnapshotViewZeroArg)(UITabBar *, SEL);
static UIView *(*I27TBOrigPrivateSnapshotView)(UITabBar *, SEL, BOOL);
static UIView *(*I27TBOrigResizableSnapshotView)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets);
static UIView *(*I27TBOrigPrivateResizableSnapshotView)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets);
static UIView *(*I27TBOrigLegacyResizableSnapshotView)(UITabBar *, SEL, CGRect, UIEdgeInsets);
static BOOL (*I27TBOrigDrawHierarchy)(UITabBar *, SEL, CGRect, BOOL);
static void (*I27TBOrigSetMask)(CALayer *, SEL, CALayer *);
static void (*I27TBOrigRenderInContext)(CALayer *, SEL, CGContextRef);
static void (*I27TBOrigPortalSetSourceLayer)(CALayer *, SEL, CALayer *);
static void (*I27TBOrigPortalViewSetSourceView)(UIView *, SEL, UIView *);
static id (*I27TBOrigPortalViewInitWithSourceView)(UIView *, SEL, UIView *);

#define I27TB_MAX_SUBCLASS_SNAP_HOOKS 32
typedef struct {
    Class cls;
    SEL sel;
    IMP orig;
} I27TBSubclassSnapEntry;
static I27TBSubclassSnapEntry I27TBSubclassSnapHooks[I27TB_MAX_SUBCLASS_SNAP_HOOKS];
static NSUInteger I27TBSubclassSnapHookCount;
static Class I27TBCheckedSubclasses[8];
static NSUInteger I27TBCheckedSubclassCount;
static BOOL I27TBInSnapshotFallback;

static IMP I27TBFindSubclassOrigIMP(Class cls, SEL sel, IMP fallback) {
    if (I27TBInSnapshotFallback) return fallback;
    for (NSUInteger i = 0; i < I27TBSubclassSnapHookCount; ++i) {
        if (I27TBSubclassSnapHooks[i].cls == cls && I27TBSubclassSnapHooks[i].sel == sel) {
            return I27TBSubclassSnapHooks[i].orig;
        }
    }
    return fallback;
}

static void I27TBPortalSetSourceLayer(CALayer *portalLayer, SEL cmd, CALayer *sourceLayer) {
    if (sourceLayer &&
        atomic_load_explicit(&I27TBWatchedCountAtomic, memory_order_relaxed) > 0 &&
        pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        BOOL exact = NO;
        UIView *bar = I27TBFindWatchedBarForLayer(sourceLayer, &exact);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            I27TBOrigPortalSetSourceLayer(portalLayer, cmd, nil);
            if (exact) I27TBApplyPortalOverlay(portalLayer, bar);
            else I27TBClearPortalOverlay(portalLayer);
            I27TBSystemTabNote(@"portal-layer-intercepted", bar);
            return;
        }
    }
    if (__builtin_expect(atomic_load_explicit(&I27TBActivePortalCountAtomic, memory_order_relaxed) > 0, 0) &&
        pthread_main_np()) {
        I27TBClearPortalOverlay(portalLayer);
    }
    I27TBOrigPortalSetSourceLayer(portalLayer, cmd, sourceLayer);
}

static void I27TBPortalViewSetSourceView(UIView *portalView, SEL cmd, UIView *sourceView) {
    I27TBOrigPortalViewSetSourceView(portalView, cmd, sourceView);
    if (__builtin_expect(atomic_load_explicit(&I27TBWatchedCountAtomic, memory_order_relaxed) == 0, 1)) {
        if (__builtin_expect(atomic_load_explicit(&I27TBActivePortalCountAtomic, memory_order_relaxed) > 0, 0) &&
            !sourceView && pthread_main_np()) {
            I27TBClearPortalOverlay(portalView.layer);
        }
        return;
    }
    if (!pthread_main_np() || I27TBSystemTabIsCapturing()) return;
    if (!sourceView) {
        if (__builtin_expect(atomic_load_explicit(&I27TBActivePortalCountAtomic, memory_order_relaxed) > 0, 0)) {
            I27TBClearPortalOverlay(portalView.layer);
        }
        return;
    }
    BOOL exact = NO;
    UIView *bar = I27TBFindWatchedBarForView(sourceView, &exact);
    if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        CALayer *layer = portalView.layer;
        if (I27TBOrigPortalSetSourceLayer && I27TBPortalLayerClass && [layer isKindOfClass:I27TBPortalLayerClass]) {
            I27TBOrigPortalSetSourceLayer(layer, @selector(setSourceLayer:), nil);
        }
        if (exact) I27TBApplyPortalOverlay(layer, bar);
        else I27TBClearPortalOverlay(layer);
        I27TBSystemTabNote(@"portal-view-intercepted", bar);
    }
}

static id I27TBPortalViewInitWithSourceView(UIView *portalView, SEL cmd, UIView *sourceView) {
    UIView *res = I27TBOrigPortalViewInitWithSourceView(portalView, cmd, sourceView);
    if (res && sourceView &&
        atomic_load_explicit(&I27TBWatchedCountAtomic, memory_order_relaxed) > 0 &&
        pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        BOOL exact = NO;
        UIView *bar = I27TBFindWatchedBarForView(sourceView, &exact);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            CALayer *layer = res.layer;
            if (I27TBOrigPortalSetSourceLayer && I27TBPortalLayerClass && [layer isKindOfClass:I27TBPortalLayerClass]) {
                I27TBOrigPortalSetSourceLayer(layer, @selector(setSourceLayer:), nil);
            }
            if (exact) I27TBApplyPortalOverlay(layer, bar);
            else I27TBClearPortalOverlay(layer);
            I27TBSystemTabNote(@"portal-view-intercepted", bar);
        }
    }
    return res;
}

static UIView *I27TBSnapshotView(UITabBar *bar, SEL cmd, BOOL afterUpdates) {
    if (!I27TBInOverlaySnapshot && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = I27TBMakeOverlaySnapshotView(bar, bar.bounds, afterUpdates);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, BOOL) =
        (UIView *(*)(UITabBar *, SEL, BOOL))I27TBFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)I27TBOrigSnapshotView);
    BOOL prev = I27TBInSnapshotFallback;
    I27TBInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, afterUpdates);
    I27TBInSnapshotFallback = prev;
    return res;
}

static UIView *I27TBSnapshotViewZeroArg(UITabBar *bar, SEL cmd) {
    if (!I27TBInOverlaySnapshot && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = I27TBMakeOverlaySnapshotView(bar, bar.bounds, NO);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL) =
        (UIView *(*)(UITabBar *, SEL))I27TBFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)I27TBOrigSnapshotViewZeroArg);
    BOOL prev = I27TBInSnapshotFallback;
    I27TBInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd);
    I27TBInSnapshotFallback = prev;
    return res;
}

static UIView *I27TBPrivateSnapshotView(UITabBar *bar, SEL cmd, BOOL afterUpdates) {
    if (!I27TBInOverlaySnapshot && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = I27TBMakeOverlaySnapshotView(bar, bar.bounds, afterUpdates);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, BOOL) =
        (UIView *(*)(UITabBar *, SEL, BOOL))I27TBFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)I27TBOrigPrivateSnapshotView);
    BOOL prev = I27TBInSnapshotFallback;
    I27TBInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, afterUpdates);
    I27TBInSnapshotFallback = prev;
    return res;
}

static UIView *I27TBResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets) {
    if (!I27TBInOverlaySnapshot && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rect, afterUpdates);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets) =
        (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))I27TBFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)I27TBOrigResizableSnapshotView);
    BOOL prev = I27TBInSnapshotFallback;
    I27TBInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, rect, afterUpdates, capInsets);
    I27TBInSnapshotFallback = prev;
    return res;
}

static UIView *I27TBPrivateResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets) {
    if (!I27TBInOverlaySnapshot && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rect, afterUpdates);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets) =
        (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))I27TBFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)I27TBOrigPrivateResizableSnapshotView);
    BOOL prev = I27TBInSnapshotFallback;
    I27TBInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, rect, afterUpdates, capInsets);
    I27TBInSnapshotFallback = prev;
    return res;
}

static UIView *I27TBLegacyResizableSnapshotView(UITabBar *bar, SEL cmd, CGRect rect, UIEdgeInsets capInsets) {
    if (!I27TBInOverlaySnapshot && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rect, NO);
        if (wrap) return wrap;
    }
    UIView *(*orig)(UITabBar *, SEL, CGRect, UIEdgeInsets) =
        (UIView *(*)(UITabBar *, SEL, CGRect, UIEdgeInsets))I27TBFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)I27TBOrigLegacyResizableSnapshotView);
    BOOL prev = I27TBInSnapshotFallback;
    I27TBInSnapshotFallback = YES;
    UIView *res = orig(bar, cmd, rect, capInsets);
    I27TBInSnapshotFallback = prev;
    return res;
}

static BOOL I27TBDrawHierarchy(UITabBar *bar, SEL cmd, CGRect rect, BOOL afterUpdates) {
    if (!I27TBInOverlaySnapshot && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        if (I27TBSystemTabIsQQHost() && I27TBSystemTabPreferredHostView(bar) != nil) {
            I27TBSystemTabNote(@"qq-draw-suppressed", bar);
            return YES;
        }
        UIView *overlay = [I27TBSystemTabsBridge overlayViewForBar:bar];
        CGRect frameInBar = [I27TBSystemTabsBridge overlayFrameInBar:bar];
        CGRect bounds = bar.bounds;
        if (overlay && !CGRectIsEmpty(frameInBar) && !CGRectIsEmpty(bounds) &&
            bounds.size.width > 0 && bounds.size.height > 0) {
            I27TBInOverlaySnapshot = YES;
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
                    I27TBRenderOverlayInContext(overlay, mapped, ctx);
                    ok = YES;
                }
            }
            I27TBInOverlaySnapshot = NO;
            if (ok) {
                I27TBSystemTabNote(@"snapshot-bar-intercepted", bar);
                return YES;
            }
        }
    }
    BOOL (*orig)(UITabBar *, SEL, CGRect, BOOL) =
        (BOOL (*)(UITabBar *, SEL, CGRect, BOOL))I27TBFindSubclassOrigIMP(object_getClass(bar), cmd, (IMP)I27TBOrigDrawHierarchy);
    BOOL prev = I27TBInSnapshotFallback;
    I27TBInSnapshotFallback = YES;
    BOOL res = orig(bar, cmd, rect, afterUpdates);
    I27TBInSnapshotFallback = prev;
    return res;
}

static void I27TBSetMask(CALayer *layer, SEL cmd, CALayer *mask) {
    // Ultra-fast lock-free pointer filter: 99.999% of CALayer -setMask: calls
    // (e.g. cell/avatar corner tweaks like XHWYCellCorner / WCRefine) exit in
    // ~1ns with zero ObjC messaging and zero runtime locks.
    if (__builtin_expect(!I27TBIsWatchedLayerPtrFast((__bridge void *)layer), 1)) {
        I27TBOrigSetMask(layer, cmd, mask);
        return;
    }
    if (pthread_main_np()) {
        if (atomic_load_explicit(&I27TBQQSkinLayerPtrAtomic, memory_order_relaxed) == (__bridge void *)layer) {
            CALayer *watched = I27TBQQSkinWatchedLayer;
            CALayer *expected = I27TBQQSkinMaskLayer;
            if (!watched || !expected || watched != layer) {
                I27TBQQSkinWatchedLayer = nil;
                atomic_store_explicit(&I27TBQQSkinLayerPtrAtomic, NULL, memory_order_release);
            } else if (mask != expected) {
                I27TBOrigSetMask(layer, cmd, expected);
                return;
            }
        }
        NSInteger idx = I27TBFindWatchedLayerIndex(layer);
        if (idx >= 0) {
            UIView *bar = I27TBWatchedBars[idx];
            CALayer *expected = I27TBWatchedMasks[idx];
            if (!bar || !expected || bar.layer != layer) {
                I27TBRemoveWatchedSlot((NSUInteger)idx);
            } else if (mask != expected) {
                I27TBOrigSetMask(layer, cmd, expected);
                I27TBSystemTabNote(@"mask-reset-blocked", bar);
                return;
            }
        }
    }
    I27TBOrigSetMask(layer, cmd, mask);
}

static void I27TBRenderInContext(CALayer *layer, SEL cmd, CGContextRef ctx) {
    if (__builtin_expect(atomic_load_explicit(&I27TBWatchedCountAtomic, memory_order_relaxed) == 0 ||
                         I27TBInOverlayRender || I27TBSystemTabIsCapturing() ||
                         !pthread_main_np(), 1)) {
        I27TBOrigRenderInContext(layer, cmd, ctx);
        return;
    }
    {
        BOOL exact = NO;
        UIView *directBar = I27TBFindWatchedBarForLayer(layer, &exact);
        if (directBar && [I27TBSystemTabsBridge hasPresentedOverlay:directBar]) {
            if (!exact) return;
            if (I27TBSystemTabIsQQHost() && I27TBSystemTabPreferredHostView(directBar) != nil) {
                I27TBSystemTabNote(@"qq-render-suppressed", directBar);
                return;
            }
            UIView *overlay = [I27TBSystemTabsBridge overlayViewForBar:directBar];
            CGRect frameInBar = [I27TBSystemTabsBridge overlayFrameInBar:directBar];
            if (overlay && !CGRectIsEmpty(frameInBar)) {
                I27TBRenderOverlayInContext(overlay, frameInBar, ctx);
                I27TBSystemTabNote(@"render-bar-intercepted", directBar);
                return;
            }
        }

        UIView *matchedBars[I27TB_MAX_WATCHED_BARS];
        UIView *matchedOverlays[I27TB_MAX_WATCHED_BARS];
        BOOL savedBarHidden[I27TB_MAX_WATCHED_BARS];
        BOOL savedOverlayHidden[I27TB_MAX_WATCHED_BARS];
        NSUInteger matchCount = 0;

        for (NSUInteger i = 0; i < I27TBWatchedCount; ) {
            UIView *bar = I27TBWatchedBars[i];
            CALayer *expected = I27TBWatchedMasks[i];
            if (!bar || !expected || (__bridge void *)bar.layer != I27TBWatchedLayerPtrs[i]) {
                I27TBRemoveWatchedSlot(i);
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
            if (isAncestor && matchCount < I27TB_MAX_WATCHED_BARS &&
                [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
                matchedBars[matchCount] = bar;
                matchedOverlays[matchCount] = [I27TBSystemTabsBridge overlayViewForBar:bar];
                savedBarHidden[matchCount] = bar.layer.hidden;
                savedOverlayHidden[matchCount] = matchedOverlays[matchCount] ? matchedOverlays[matchCount].layer.hidden : YES;
                matchCount++;
            }
            ++i;
        }

        if (matchCount > 0) {
            I27TBInOverlayRender = YES;
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            for (NSUInteger k = 0; k < matchCount; ++k) {
                matchedBars[k].layer.hidden = YES;
                if (matchedOverlays[k]) matchedOverlays[k].layer.hidden = YES;
            }
            [CATransaction commit];

            I27TBOrigRenderInContext(layer, cmd, ctx);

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
                CGRect frameInBar = [I27TBSystemTabsBridge overlayFrameInBar:bar];
                if (CGRectIsEmpty(frameInBar)) continue;
                CGRect rectInLayer = [layer convertRect:frameInBar fromLayer:bar.layer];
                if (!CGRectIsEmpty(rectInLayer)) {
                    I27TBRenderOverlayInContextUnlocked(overlay, rectInLayer, ctx);
                    I27TBSystemTabNote(@"render-ancestor-intercepted", bar);
                }
            }
            I27TBInOverlayRender = NO;
            return;
        }
    }
    I27TBOrigRenderInContext(layer, cmd, ctx);
}

static void I27TBEnsureSubclassSnapshotHooks(Class cls) {
    if (!cls || cls == UITabBar.class || cls == UIView.class) return;
    for (NSUInteger i = 0; i < I27TBCheckedSubclassCount; ++i) {
        if (I27TBCheckedSubclasses[i] == cls) return;
    }
    if (I27TBCheckedSubclassCount < 8) {
        I27TBCheckedSubclasses[I27TBCheckedSubclassCount++] = cls;
    }
    struct {
        SEL sel;
        IMP repl;
        IMP baseOrig;
    } specs[] = {
        { @selector(snapshotViewAfterScreenUpdates:), (IMP)I27TBSnapshotView, (IMP)I27TBOrigSnapshotView },
        { NSSelectorFromString(@"snapshotView"), (IMP)I27TBSnapshotViewZeroArg, (IMP)I27TBOrigSnapshotViewZeroArg },
        { NSSelectorFromString(@"_snapshotViewAfterScreenUpdates:"), (IMP)I27TBPrivateSnapshotView, (IMP)I27TBOrigPrivateSnapshotView },
        { @selector(resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:), (IMP)I27TBResizableSnapshotView, (IMP)I27TBOrigResizableSnapshotView },
        { NSSelectorFromString(@"_resizableSnapshotViewFromRect:afterScreenUpdates:withCapInsets:"), (IMP)I27TBPrivateResizableSnapshotView, (IMP)I27TBOrigPrivateResizableSnapshotView },
        { NSSelectorFromString(@"resizableSnapshotFromRect:withCapInsets:"), (IMP)I27TBLegacyResizableSnapshotView, (IMP)I27TBOrigLegacyResizableSnapshotView },
        { @selector(drawViewHierarchyInRect:afterScreenUpdates:), (IMP)I27TBDrawHierarchy, (IMP)I27TBOrigDrawHierarchy },
    };
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    if (!methods) return;
    for (unsigned int mIdx = 0; mIdx < count; ++mIdx) {
        SEL mSel = method_getName(methods[mIdx]);
        for (size_t sIdx = 0; sIdx < sizeof(specs) / sizeof(specs[0]); ++sIdx) {
            if (specs[sIdx].sel && specs[sIdx].baseOrig && mSel == specs[sIdx].sel) {
                IMP cur = method_getImplementation(methods[mIdx]);
                if (cur && cur != specs[sIdx].repl && I27TBSubclassSnapHookCount < I27TB_MAX_SUBCLASS_SNAP_HOOKS) {
                    I27TBSubclassSnapHooks[I27TBSubclassSnapHookCount].cls = cls;
                    I27TBSubclassSnapHooks[I27TBSubclassSnapHookCount].sel = mSel;
                    I27TBSubclassSnapHooks[I27TBSubclassSnapHookCount].orig = method_setImplementation(methods[mIdx], specs[sIdx].repl);
                    I27TBSubclassSnapHookCount++;
                }
            }
        }
    }
    free(methods);
}

static void (*I27TBOrigLayout)(UITabBar *, SEL);
static void (*I27TBOrigWindow)(UITabBar *, SEL);
static void (*I27TBOrigSelected)(UITabBar *, SEL, UITabBarItem *);
static void (*I27TBOrigSuperview)(UITabBar *, SEL);
static void (*I27TBOrigFrame)(UITabBar *, SEL, CGRect);
static void (*I27TBOrigCenter)(UITabBar *, SEL, CGPoint);
static void (*I27TBOrigBounds)(UITabBar *, SEL, CGRect);
static void (*I27TBOrigHidden)(UITabBar *, SEL, BOOL);
static void (*I27TBOrigAlpha)(UITabBar *, SEL, CGFloat);
static void (*I27TBOrigTransform)(UITabBar *, SEL, CGAffineTransform);
static void (*I27TBOrigUserInteraction)(UITabBar *, SEL, BOOL);

static BOOL I27TBInLayout;

static void I27TBLayout(UITabBar *bar, SEL cmd) {
    I27TBOrigLayout(bar, cmd);
    if (I27TBInLayout) return;
    if (I27TBIsBaseBar(bar) && !I27TBSystemTabIsCapturing()) {
        I27TBInLayout = YES;
        I27TBSystemTabNote(@"layout", bar);
        [I27TBSystemTabsBridge update:bar];
        I27TBInLayout = NO;
    }
}

static void I27TBWakeBarForHost(UIView *bar, double qqDuration) {
    if (I27TBSystemTabIsQQHost()) [I27TBSystemTabsBridge wakeTransition:bar duration:qqDuration];
    else [I27TBSystemTabsBridge wakePresentation:bar];
}

static void I27TBWindow(UITabBar *bar, SEL cmd) {
    I27TBOrigWindow(bar, cmd);
    if (I27TBIsBaseBar(bar)) {
        if (!bar.window) [I27TBSystemTabsBridge suspend:bar];
        else {
            [I27TBSystemTabsBridge update:bar];
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) I27TBWakeBarForHost(bar, 0.65);
        }
    }
}

static void I27TBSelected(UITabBar *bar, SEL cmd, UITabBarItem *item) {
    I27TBOrigSelected(bar, cmd, item);
    if (I27TBIsBaseBar(bar) && bar.window) [bar setNeedsLayout];
}

static void I27TBSuperview(UITabBar *bar, SEL cmd) {
    I27TBOrigSuperview(bar, cmd);
    if (!I27TBIsBaseBar(bar)) return;
    if (!bar.superview || !bar.window) [I27TBSystemTabsBridge suspend:bar];
    else {
        [I27TBSystemTabsBridge update:bar];
        if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) I27TBWakeBarForHost(bar, 0.65);
    }
}

static void I27TBFrame(UITabBar *bar, SEL cmd, CGRect frame) {
    BOOL changed = !CGRectEqualToRect(bar.frame, frame);
    I27TBOrigFrame(bar, cmd, frame);
    if ((changed || bar.layer.animationKeys.count > 0) && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar])
        I27TBWakeBarForHost(bar, 0.65);
}

static void I27TBCenter(UITabBar *bar, SEL cmd, CGPoint center) {
    BOOL changed = !CGPointEqualToPoint(bar.center, center);
    I27TBOrigCenter(bar, cmd, center);
    if ((changed || bar.layer.animationKeys.count > 0) && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar])
        I27TBWakeBarForHost(bar, 0.65);
}

static void I27TBBounds(UITabBar *bar, SEL cmd, CGRect bounds) {
    BOOL changed = !CGRectEqualToRect(bar.bounds, bounds);
    I27TBOrigBounds(bar, cmd, bounds);
    if ((changed || bar.layer.animationKeys.count > 0) && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar])
        I27TBWakeBarForHost(bar, 0.65);
}

static void I27TBHidden(UITabBar *bar, SEL cmd, BOOL hidden) {
    BOOL changed = bar.hidden != hidden;
    I27TBOrigHidden(bar, cmd, hidden);
    if ((changed || bar.layer.animationKeys.count > 0) && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar])
        I27TBWakeBarForHost(bar, 0.65);
}

static void I27TBAlpha(UITabBar *bar, SEL cmd, CGFloat alpha) {
    BOOL changed = fabs(bar.alpha - alpha) > 0.001;
    I27TBOrigAlpha(bar, cmd, alpha);
    if ((changed || bar.layer.animationKeys.count > 0) && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar])
        I27TBWakeBarForHost(bar, 0.65);
}

static void I27TBTransform(UITabBar *bar, SEL cmd, CGAffineTransform transform) {
    BOOL changed = !CGAffineTransformEqualToTransform(bar.transform, transform);
    I27TBOrigTransform(bar, cmd, transform);
    if ((changed || bar.layer.animationKeys.count > 0) && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar])
        I27TBWakeBarForHost(bar, 0.65);
}

static void I27TBUserInteraction(UITabBar *bar, SEL cmd, BOOL enabled) {
    BOOL changed = bar.userInteractionEnabled != enabled;
    I27TBOrigUserInteraction(bar, cmd, enabled);
    if (changed && I27TBIsBaseBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar])
        [I27TBSystemTabsBridge wakePresentation:bar];
}

static void (*I27TBOrigTabBarTraitDidChange)(UITabBar *, SEL, UITraitCollection *);

static void I27TBTabBarTraitCollectionDidChange(UITabBar *bar, SEL cmd, UITraitCollection *prev) {
    if (I27TBSystemTabIsQQHost() && pthread_main_np()) {
        I27TBQQClearSkinStyleCache(I27TBFindQQSkinTabBar(bar), YES);
    }
    if (I27TBOrigTabBarTraitDidChange) I27TBOrigTabBarTraitDidChange(bar, cmd, prev);
    if (!pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing() || !I27TBIsBaseBar(bar)) return;
    BOOL appearanceChanged = NO;
    if (@available(iOS 13.0, *)) {
        appearanceChanged = [bar.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:prev];
    } else {
        appearanceChanged = (bar.traitCollection.userInterfaceStyle != prev.userInterfaceStyle);
    }
    if (appearanceChanged) {
        if (I27TBSystemTabIsQQHost()) {
            I27TBSystemTabBumpQQThemeRevision();
            I27TBScheduleQQThemeFollowUps(bar);
        }
        [I27TBSystemTabsBridge update:bar];
        if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            I27TBWakeBarForHost(bar, 0.35);
        }
    }
}

static void I27TBInstall(Class cls, SEL sel, IMP replacement, IMP *original, unsigned nargs) {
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

static void I27TBInstallArg(Class cls, SEL sel, IMP replacement, IMP *original, const char *argEncoding) {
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

static void I27TBInstallSnapshotHooks(Class cls) {
    if (!I27TBOrigSnapshotView) {
        SEL sel = @selector(snapshotViewAfterScreenUpdates:);
        Method m = class_getInstanceMethod(cls, sel);
        if (m && method_getNumberOfArguments(m) == 3) {
            char ret[8] = {0}, arg[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, arg, sizeof(arg));
            if (ret[0] == '@' && strcmp(arg, @encode(BOOL)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)I27TBSnapshotView) {
                    I27TBOrigSnapshotView = (UIView *(*)(UITabBar *, SEL, BOOL))orig;
                    if (!class_addMethod(cls, sel, (IMP)I27TBSnapshotView, method_getTypeEncoding(m))) {
                        I27TBOrigSnapshotView = (UIView *(*)(UITabBar *, SEL, BOOL))method_setImplementation(m, (IMP)I27TBSnapshotView);
                    }
                }
            }
        }
    }
    if (!I27TBOrigResizableSnapshotView) {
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
                if (orig && orig != (IMP)I27TBResizableSnapshotView) {
                    I27TBOrigResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))orig;
                    if (!class_addMethod(cls, sel, (IMP)I27TBResizableSnapshotView, method_getTypeEncoding(m))) {
                        I27TBOrigResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))method_setImplementation(m, (IMP)I27TBResizableSnapshotView);
                    }
                }
            }
        }
    }
    if (!I27TBOrigSnapshotViewZeroArg) {
        SEL sel = NSSelectorFromString(@"snapshotView");
        Method m = sel ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 2) {
            char ret[8] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            if (ret[0] == '@') {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)I27TBSnapshotViewZeroArg) {
                    I27TBOrigSnapshotViewZeroArg = (UIView *(*)(UITabBar *, SEL))orig;
                    if (!class_addMethod(cls, sel, (IMP)I27TBSnapshotViewZeroArg, method_getTypeEncoding(m))) {
                        I27TBOrigSnapshotViewZeroArg = (UIView *(*)(UITabBar *, SEL))method_setImplementation(m, (IMP)I27TBSnapshotViewZeroArg);
                    }
                }
            }
        }
    }
    if (!I27TBOrigPrivateSnapshotView) {
        SEL sel = NSSelectorFromString(@"_snapshotViewAfterScreenUpdates:");
        Method m = sel ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 3) {
            char ret[8] = {0}, arg[16] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, arg, sizeof(arg));
            if (ret[0] == '@' && strcmp(arg, @encode(BOOL)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)I27TBPrivateSnapshotView) {
                    I27TBOrigPrivateSnapshotView = (UIView *(*)(UITabBar *, SEL, BOOL))orig;
                    if (!class_addMethod(cls, sel, (IMP)I27TBPrivateSnapshotView, method_getTypeEncoding(m))) {
                        I27TBOrigPrivateSnapshotView = (UIView *(*)(UITabBar *, SEL, BOOL))method_setImplementation(m, (IMP)I27TBPrivateSnapshotView);
                    }
                }
            }
        }
    }
    if (!I27TBOrigPrivateResizableSnapshotView) {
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
                if (orig && orig != (IMP)I27TBPrivateResizableSnapshotView) {
                    I27TBOrigPrivateResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))orig;
                    if (!class_addMethod(cls, sel, (IMP)I27TBPrivateResizableSnapshotView, method_getTypeEncoding(m))) {
                        I27TBOrigPrivateResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, BOOL, UIEdgeInsets))method_setImplementation(m, (IMP)I27TBPrivateResizableSnapshotView);
                    }
                }
            }
        }
    }
    if (!I27TBOrigLegacyResizableSnapshotView) {
        SEL sel = NSSelectorFromString(@"resizableSnapshotFromRect:withCapInsets:");
        Method m = sel ? class_getInstanceMethod(cls, sel) : NULL;
        if (m && method_getNumberOfArguments(m) == 4) {
            char ret[8] = {0}, a0[64] = {0}, a1[64] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, a0, sizeof(a0));
            method_getArgumentType(m, 3, a1, sizeof(a1));
            if (ret[0] == '@' && strcmp(a0, @encode(CGRect)) == 0 && strcmp(a1, @encode(UIEdgeInsets)) == 0) {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)I27TBLegacyResizableSnapshotView) {
                    I27TBOrigLegacyResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, UIEdgeInsets))orig;
                    if (!class_addMethod(cls, sel, (IMP)I27TBLegacyResizableSnapshotView, method_getTypeEncoding(m))) {
                        I27TBOrigLegacyResizableSnapshotView = (UIView *(*)(UITabBar *, SEL, CGRect, UIEdgeInsets))method_setImplementation(m, (IMP)I27TBLegacyResizableSnapshotView);
                    }
                }
            }
        }
    }
    if (!I27TBOrigDrawHierarchy) {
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
                if (orig && orig != (IMP)I27TBDrawHierarchy) {
                    I27TBOrigDrawHierarchy = (BOOL (*)(UITabBar *, SEL, CGRect, BOOL))orig;
                    if (!class_addMethod(cls, sel, (IMP)I27TBDrawHierarchy, method_getTypeEncoding(m))) {
                        I27TBOrigDrawHierarchy = (BOOL (*)(UITabBar *, SEL, CGRect, BOOL))method_setImplementation(m, (IMP)I27TBDrawHierarchy);
                    }
                }
            }
        }
    }
}

static void I27TBInstallLayerHooks(void) {
    Class layerCls = objc_getClass("CALayer");
    if (!layerCls) return;
    I27TBInstall(layerCls, @selector(setMask:), (IMP)I27TBSetMask, (IMP *)&I27TBOrigSetMask, 3);
    if (!I27TBOrigRenderInContext) {
        SEL sel = @selector(renderInContext:);
        Method m = class_getInstanceMethod(layerCls, sel);
        if (m && method_getNumberOfArguments(m) == 3) {
            char ret[8] = {0}, arg[64] = {0};
            method_getReturnType(m, ret, sizeof(ret));
            method_getArgumentType(m, 2, arg, sizeof(arg));
            if (ret[0] == 'v' && arg[0] == '^') {
                IMP orig = method_getImplementation(m);
                if (orig && orig != (IMP)I27TBRenderInContext) {
                    I27TBOrigRenderInContext = (void (*)(CALayer *, SEL, CGContextRef))orig;
                    if (!class_addMethod(layerCls, sel, (IMP)I27TBRenderInContext, method_getTypeEncoding(m))) {
                        I27TBOrigRenderInContext = (void (*)(CALayer *, SEL, CGContextRef))method_setImplementation(m, (IMP)I27TBRenderInContext);
                    }
                }
            }
        }
    }
}

static void I27TBInstallPortalHooks(void) {
    Class portalLayerCls = NSClassFromString(@"CAPortalLayer");
    if (portalLayerCls) {
        I27TBPortalLayerClass = portalLayerCls;
        SEL sel = NSSelectorFromString(@"setSourceLayer:");
        if (sel) {
            I27TBInstall(portalLayerCls, sel, (IMP)I27TBPortalSetSourceLayer, (IMP *)&I27TBOrigPortalSetSourceLayer, 3);
        }
    }
    Class portalViewCls = NSClassFromString(@"_UIPortalView");
    if (portalViewCls) {
        SEL setSel = NSSelectorFromString(@"setSourceView:");
        if (setSel) {
            I27TBInstall(portalViewCls, setSel, (IMP)I27TBPortalViewSetSourceView, (IMP *)&I27TBOrigPortalViewSetSourceView, 3);
        }
        if (!I27TBOrigPortalViewInitWithSourceView) {
            SEL initSel = NSSelectorFromString(@"initWithSourceView:");
            Method m = initSel ? class_getInstanceMethod(portalViewCls, initSel) : NULL;
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, arg[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, arg, sizeof(arg));
                if (ret[0] == '@' && arg[0] == '@') {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBPortalViewInitWithSourceView) {
                        I27TBOrigPortalViewInitWithSourceView = (id (*)(UIView *, SEL, UIView *))orig;
                        if (!class_addMethod(portalViewCls, initSel, (IMP)I27TBPortalViewInitWithSourceView, method_getTypeEncoding(m))) {
                            I27TBOrigPortalViewInitWithSourceView = (id (*)(UIView *, SEL, UIView *))method_setImplementation(m, (IMP)I27TBPortalViewInitWithSourceView);
                        }
                    }
                }
            }
        }
    }
}

static UIView *(*I27TBOrigQQSkinHit)(UIView *, SEL, CGPoint, UIEvent *);
static void (*I27TBOrigQQSkinLayout)(UIView *, SEL);
static void (*I27TBOrigQQSkinSetHidden)(UIView *, SEL, BOOL);
static void (*I27TBOrigQQSkinSetAlpha)(UIView *, SEL, CGFloat);
static void (*I27TBOrigQQSkinRefreshIcon)(UIView *, SEL, BOOL, BOOL);
static void (*I27TBOrigQQSkinChangeStyle)(UIView *, SEL, BOOL, id);
static void (*I27TBOrigQQSkinNotifyRefresh)(UIView *, SEL);
static void (*I27TBOrigQQSkinNotifyTheme)(UIView *, SEL);
static void (*I27TBOrigQQSkinNotifyHidden)(UIView *, SEL, id);
static void (*I27TBOrigQQSkinNotifyHiddenPrivate)(UIView *, SEL, id);
static void (*I27TBOrigQQSkinTraitDidChange)(UIView *, SEL, UITraitCollection *);
static void (*I27TBOrigQQSkinUpdateTitleColor)(UIView *, SEL, id, BOOL);
static void (*I27TBOrigQQSkinHandleBgEffect)(UIView *, SEL, BOOL);
static void (*I27TBOrigQQSkinChangeTabStyle)(UIView *, SEL);
static void (*I27TBOrigQQSkinUpdateBgNeedChange)(UIView *, SEL, BOOL);
static void (*I27TBOrigQQToolBarHandleTheme)(UIView *, SEL, id);
static void (*I27TBOrigQQSkinSetFrame)(UIView *, SEL, CGRect);
static void (*I27TBOrigQQSkinSetCenter)(UIView *, SEL, CGPoint);
static void (*I27TBOrigQQSkinSetTransform)(UIView *, SEL, CGAffineTransform);
static void (*I27TBOrigQQSkinSuperview)(UIView *, SEL);
static UIView *(*I27TBOrigQQSkinSnapshotView)(UIView *, SEL, BOOL);
static UIView *(*I27TBOrigQQSkinSnapshotViewZeroArg)(UIView *, SEL);
static UIView *(*I27TBOrigQQSkinPrivateSnapshotView)(UIView *, SEL, BOOL);
static UIView *(*I27TBOrigQQSkinResizableSnapshotView)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets);
static UIView *(*I27TBOrigQQSkinPrivateResizableSnapshotView)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets);
static UIView *(*I27TBOrigQQSkinLegacyResizableSnapshotView)(UIView *, SEL, CGRect, UIEdgeInsets);
static BOOL (*I27TBOrigQQSkinDrawHierarchy)(UIView *, SEL, CGRect, BOOL);
static void (*I27TBOrigQQRootDisplayUnread)(UIView *, SEL, NSUInteger);
static void (*I27TBOrigQQRootDisplayUnreadTrace)(UIView *, SEL, NSUInteger, id);
static void (*I27TBOrigQQRootRefreshUnread)(UIView *, SEL);
static void (*I27TBOrigQQRootClearUnread)(UIView *, SEL);
static void (*I27TBOrigQQRootDisplayNormalTag)(UIView *, SEL);
static void (*I27TBOrigQQTBCChangeTabs)(UIViewController *, SEL, id);
static void (*I27TBOrigQQTBCSetToolBarHidden)(UIViewController *, SEL, BOOL);
static void (*I27TBOrigQQTBCSetHiddenIOS18)(UIViewController *, SEL, BOOL, double);
static void (*I27TBOrigQQTBCSetSelectedIndex)(UITabBarController *, SEL, NSUInteger);
static void (*I27TBOrigQQTBCSetSelectedVC)(UITabBarController *, SEL, UIViewController *);
static void (*I27TBOrigQQTBCSetTabBarIndex)(UITabBarController *, SEL, NSUInteger);
static void (*I27TBOrigQQNavWillShow)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL);
static void (*I27TBOrigQQNavDidShow)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL);
static void (*I27TBOrigQQNavWillPop)(UINavigationController *, SEL, id);
static void (*I27TBOrigQQNavWillPopToRoot)(UINavigationController *, SEL, id);
static UIViewController *(*I27TBOrigQQNavPopAnimated)(UINavigationController *, SEL, BOOL);
static NSArray<UIViewController *> *(*I27TBOrigQQNavPopToRootAnimated)(UINavigationController *, SEL, BOOL);
static NSArray<UIViewController *> *(*I27TBOrigQQNavPopToVCAnimated)(UINavigationController *, SEL, UIViewController *, BOOL);
static void (*I27TBOrigQQNavDidPop)(UINavigationController *, SEL);
static void (*I27TBOrigQQNavBeginInteractive)(UINavigationController *, SEL);
static void (*I27TBOrigQQNavDismissDidEnd)(UINavigationController *, SEL, BOOL, BOOL);

static BOOL I27TBQQUpdateQueued;

static void I27TBQQScheduleBarUpdate(UITabBar *bar, BOOL wake) {
    if (!I27TBIsEnabled() || !bar || I27TBSystemTabIsCapturing()) return;
    if (wake && pthread_main_np() && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        [I27TBSystemTabsBridge wakeTransition:bar duration:0.65];
    }
    if (I27TBQQUpdateQueued) return;
    I27TBQQUpdateQueued = YES;
    __weak UITabBar *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        I27TBQQUpdateQueued = NO;
        UITabBar *strongBar = weakBar;
        if (!I27TBIsEnabled() || !strongBar || I27TBSystemTabIsCapturing()) return;
        [I27TBSystemTabsBridge update:strongBar];
        if ([I27TBSystemTabsBridge hasPresentedOverlay:strongBar]) {
            [I27TBSystemTabsBridge wakeTransition:strongBar duration:wake ? 0.45 : 0.15];
        }
    });
}

static UIView *I27TBQQSkinHit(UIView *skin, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && I27TBIsEnabled() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge usesOverlay:bar]) {
            if (!bar.hidden && !skin.hidden && skin.alpha > 0.01 && bar.alpha > 0.01 &&
                bar.userInteractionEnabled &&
                CGRectContainsPoint(CGRectInset(skin.bounds, -4.0, -16.0), pt)) {
                UIView *overlay = [I27TBSystemTabsBridge overlayForHitTest:bar];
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
    return I27TBOrigQQSkinHit(skin, cmd, pt, event);
}

static void I27TBQQSkinLayout(UIView *skin, SEL cmd) {
    I27TBOrigQQSkinLayout(skin, cmd);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) {
            I27TBQQMaskSecondarySkin(skin, bar);
            I27TBQQScheduleBarUpdate(bar, NO);
        }
    }
}

static void I27TBQQSkinSetFrame(UIView *skin, SEL cmd, CGRect frame) {
    BOOL changed = !CGRectEqualToRect(skin.frame, frame);
    I27TBOrigQQSkinSetFrame(skin, cmd, frame);
    if ((changed || skin.layer.animationKeys.count > 0) && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            I27TBQQMaskSecondarySkin(skin, bar);
            [I27TBSystemTabsBridge wakeTransition:bar duration:0.65];
        }
    }
}

static void I27TBQQSkinSetCenter(UIView *skin, SEL cmd, CGPoint center) {
    BOOL changed = !CGPointEqualToPoint(skin.center, center);
    I27TBOrigQQSkinSetCenter(skin, cmd, center);
    if ((changed || skin.layer.animationKeys.count > 0) && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            I27TBQQMaskSecondarySkin(skin, bar);
            [I27TBSystemTabsBridge wakeTransition:bar duration:0.65];
        }
    }
}

static void I27TBQQSkinSetTransform(UIView *skin, SEL cmd, CGAffineTransform transform) {
    BOOL changed = !CGAffineTransformEqualToTransform(skin.transform, transform);
    I27TBOrigQQSkinSetTransform(skin, cmd, transform);
    if ((changed || skin.layer.animationKeys.count > 0) && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            I27TBQQMaskSecondarySkin(skin, bar);
            [I27TBSystemTabsBridge wakeTransition:bar duration:0.65];
        }
    }
}

static void I27TBQQSkinSuperview(UIView *skin, SEL cmd) {
    I27TBOrigQQSkinSuperview(skin, cmd);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) {
            I27TBQQMaskSecondarySkin(skin, bar);
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static UIView *I27TBQQSkinSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates) {
    if (!I27TBInOverlaySnapshot && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:skin.bounds toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rectInBar, afterUpdates);
            if (wrap) return wrap;
        }
    }
    return I27TBOrigQQSkinSnapshotView(skin, cmd, afterUpdates);
}

static UIView *I27TBQQSkinSnapshotViewZeroArg(UIView *skin, SEL cmd) {
    if (!I27TBInOverlaySnapshot && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:skin.bounds toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rectInBar, NO);
            if (wrap) return wrap;
        }
    }
    return I27TBOrigQQSkinSnapshotViewZeroArg(skin, cmd);
}

static UIView *I27TBQQSkinPrivateSnapshotView(UIView *skin, SEL cmd, BOOL afterUpdates) {
    if (!I27TBInOverlaySnapshot && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:skin.bounds toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rectInBar, afterUpdates);
            if (wrap) return wrap;
        }
    }
    return I27TBOrigQQSkinPrivateSnapshotView(skin, cmd, afterUpdates);
}

static UIView *I27TBQQSkinResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets) {
    if (!I27TBInOverlaySnapshot && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:rect toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rectInBar, afterUpdates);
            if (wrap) return wrap;
        }
    }
    return I27TBOrigQQSkinResizableSnapshotView(skin, cmd, rect, afterUpdates, capInsets);
}

static UIView *I27TBQQSkinPrivateResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates, UIEdgeInsets capInsets) {
    if (!I27TBInOverlaySnapshot && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:rect toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rectInBar, afterUpdates);
            if (wrap) return wrap;
        }
    }
    return I27TBOrigQQSkinPrivateResizableSnapshotView(skin, cmd, rect, afterUpdates, capInsets);
}

static UIView *I27TBQQSkinLegacyResizableSnapshotView(UIView *skin, SEL cmd, CGRect rect, UIEdgeInsets capInsets) {
    if (!I27TBInOverlaySnapshot && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            CGRect rectInBar = [skin convertRect:rect toView:bar];
            if (CGRectIsEmpty(rectInBar)) rectInBar = bar.bounds;
            UIView *wrap = I27TBMakeOverlaySnapshotView(bar, rectInBar, NO);
            if (wrap) return wrap;
        }
    }
    return I27TBOrigQQSkinLegacyResizableSnapshotView(skin, cmd, rect, capInsets);
}

static BOOL I27TBQQSkinDrawHierarchy(UIView *skin, SEL cmd, CGRect rect, BOOL afterUpdates) {
    if (!I27TBInOverlaySnapshot && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            return I27TBDrawHierarchy(bar, cmd, rect, afterUpdates);
        }
    }
    return I27TBOrigQQSkinDrawHierarchy(skin, cmd, rect, afterUpdates);
}

static void I27TBQQSkinSetHidden(UIView *skin, SEL cmd, BOOL hidden) {
    BOOL changed = skin.hidden != hidden;
    I27TBOrigQQSkinSetHidden(skin, cmd, hidden);
    if (changed && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) {
            I27TBQQMaskSecondarySkin(skin, bar);
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQSkinSetAlpha(UIView *skin, SEL cmd, CGFloat alpha) {
    BOOL changed = fabs(skin.alpha - alpha) > 0.001;
    I27TBOrigQQSkinSetAlpha(skin, cmd, alpha);
    if (changed && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) {
            I27TBQQMaskSecondarySkin(skin, bar);
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBScheduleQQThemeFollowUps(UITabBar *bar) {
    if (!pthread_main_np() || !I27TBSystemTabIsQQHost() || !bar || !I27TBIsEnabled()) return;
    NSUInteger gen = ++I27TBQQThemeFollowUpGen;
    __weak UITabBar *weakBar = bar;
    static const double kDelays[] = {0.05, 0.25, 0.60};
    for (size_t i = 0; i < sizeof(kDelays) / sizeof(kDelays[0]); ++i) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kDelays[i] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (gen != I27TBQQThemeFollowUpGen) return;
            UITabBar *strongBar = weakBar;
            if (!I27TBIsEnabled() || !strongBar || I27TBSystemTabIsCapturing()) return;
            I27TBSystemTabBumpQQThemeRevision();
            [I27TBSystemTabsBridge update:strongBar];
            if ([I27TBSystemTabsBridge hasPresentedOverlay:strongBar]) {
                [I27TBSystemTabsBridge wakeTransition:strongBar duration:0.35];
            }
        });
    }
}

static void I27TBQQSkinRefreshIcon(UIView *skin, SEL cmd, BOOL flag, BOOL fontChange) {
    I27TBOrigQQSkinRefreshIcon(skin, cmd, flag, fontChange);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        I27TBSystemTabBumpQQThemeRevision();
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            I27TBScheduleQQThemeFollowUps(bar);
        }
    }
}

static void I27TBQQSkinChangeStyle(UIView *skin, SEL cmd, BOOL isDark, id item) {
    I27TBOrigQQSkinChangeStyle(skin, cmd, isDark, item);
    if (pthread_main_np()) {
        objc_setAssociatedObject(skin, &I27TBQQSkinDarkStyleAssocKey, @(isDark), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        I27TBSystemTabBumpQQThemeRevision();
        if (!I27TBSystemTabIsCapturing()) {
            UITabBar *bar = I27TBFindQQBarForSkin(skin);
            if (bar) {
                [I27TBSystemTabsBridge update:bar];
                I27TBQQScheduleBarUpdate(bar, YES);
            }
        }
    }
}

static void I27TBQQSkinNotifyRefresh(UIView *skin, SEL cmd) {
    BOOL isTheme = (cmd == NSSelectorFromString(@"handleThemeChangeNotification"));
    if (isTheme && pthread_main_np()) {
        I27TBQQClearSkinStyleCache(skin, YES);
    }
    if (isTheme) {
        if (I27TBOrigQQSkinNotifyTheme) I27TBOrigQQSkinNotifyTheme(skin, cmd);
    } else if (I27TBOrigQQSkinNotifyRefresh) {
        I27TBOrigQQSkinNotifyRefresh(skin, cmd);
    }
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        I27TBSystemTabBumpQQThemeRevision();
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            I27TBScheduleQQThemeFollowUps(bar);
        }
    }
}

static void I27TBQQSkinTraitCollectionDidChange(UIView *skin, SEL cmd, UITraitCollection *prev) {
    if (pthread_main_np()) {
        I27TBQQClearSkinStyleCache(skin, YES);
    }
    if (I27TBOrigQQSkinTraitDidChange) I27TBOrigQQSkinTraitDidChange(skin, cmd, prev);
    if (!pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing()) return;
    BOOL appearanceChanged = NO;
    if (@available(iOS 13.0, *)) {
        appearanceChanged = [skin.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:prev];
    } else {
        appearanceChanged = (skin.traitCollection.userInterfaceStyle != prev.userInterfaceStyle);
    }
    if (appearanceChanged) {
        I27TBSystemTabBumpQQThemeRevision();
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            I27TBScheduleQQThemeFollowUps(bar);
        }
    }
}

static void I27TBQQSkinUpdateTitleColor(UIView *skin, SEL cmd, id button, BOOL isDarkTabBar) {
    if (I27TBOrigQQSkinUpdateTitleColor) I27TBOrigQQSkinUpdateTitleColor(skin, cmd, button, isDarkTabBar);
    if (pthread_main_np()) {
        NSNumber *prev = objc_getAssociatedObject(skin, &I27TBQQSkinTitleDarkAssocKey);
        objc_setAssociatedObject(skin, &I27TBQQSkinTitleDarkAssocKey, @(isDarkTabBar), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (prev == nil || prev.boolValue != isDarkTabBar) {
            I27TBSystemTabBumpQQThemeRevision();
            if (!I27TBSystemTabIsCapturing()) {
                UITabBar *bar = I27TBFindQQBarForSkin(skin);
                if (bar) I27TBQQScheduleBarUpdate(bar, YES);
            }
        }
    }
}

static void I27TBQQSkinHandleBgEffect(UIView *skin, SEL cmd, BOOL isDark) {
    if (I27TBOrigQQSkinHandleBgEffect) I27TBOrigQQSkinHandleBgEffect(skin, cmd, isDark);
    if (pthread_main_np()) {
        NSNumber *prev = objc_getAssociatedObject(skin, &I27TBQQSkinEffectDarkAssocKey);
        objc_setAssociatedObject(skin, &I27TBQQSkinEffectDarkAssocKey, @(isDark), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (prev == nil || prev.boolValue != isDark) {
            I27TBSystemTabBumpQQThemeRevision();
            if (!I27TBSystemTabIsCapturing()) {
                UITabBar *bar = I27TBFindQQBarForSkin(skin);
                if (bar) I27TBQQScheduleBarUpdate(bar, YES);
            }
        }
    }
}

static void I27TBQQSkinChangeTabStyle(UIView *skin, SEL cmd) {
    if (pthread_main_np()) {
        I27TBQQClearSkinStyleCache(skin, NO);
    }
    if (I27TBOrigQQSkinChangeTabStyle) I27TBOrigQQSkinChangeTabStyle(skin, cmd);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        I27TBSystemTabBumpQQThemeRevision();
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            I27TBScheduleQQThemeFollowUps(bar);
        }
    }
}

static void I27TBQQSkinUpdateBgNeedChange(UIView *skin, SEL cmd, BOOL need) {
    if (I27TBOrigQQSkinUpdateBgNeedChange) I27TBOrigQQSkinUpdateBgNeedChange(skin, cmd, need);
    if (need && pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        I27TBSystemTabBumpQQThemeRevision();
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) I27TBQQScheduleBarUpdate(bar, YES);
    }
}

static void I27TBQQToolBarHandleThemeChanged(UIView *root, SEL cmd, id note) {
    UITabBar *preBar = pthread_main_np() ? I27TBFindQQBarForView(root) : nil;
    if (preBar) {
        I27TBQQClearSkinStyleCache(I27TBFindQQSkinTabBar(preBar), YES);
    }
    if (I27TBOrigQQToolBarHandleTheme) I27TBOrigQQToolBarHandleTheme(root, cmd, note);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        I27TBSystemTabBumpQQThemeRevision();
        UITabBar *bar = preBar ?: I27TBFindQQBarForView(root);
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            I27TBScheduleQQThemeFollowUps(bar);
        }
    }
}

static void I27TBQQSkinNotifyHidden(UIView *skin, SEL cmd, id note) {
    if (cmd == NSSelectorFromString(@"p_handleQQTabBarControllerHidden:")) {
        if (I27TBOrigQQSkinNotifyHiddenPrivate) I27TBOrigQQSkinNotifyHiddenPrivate(skin, cmd, note);
    } else if (I27TBOrigQQSkinNotifyHidden) {
        I27TBOrigQQSkinNotifyHidden(skin, cmd, note);
    }
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForSkin(skin);
        if (bar) I27TBQQScheduleBarUpdate(bar, YES);
    }
}

static void I27TBQQRootDisplayUnread(UIView *root, SEL cmd, NSUInteger count) {
    I27TBOrigQQRootDisplayUnread(root, cmd, count);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForView(root);
        if (bar) I27TBQQScheduleBarUpdate(bar, NO);
    }
}

static void I27TBQQRootDisplayUnreadTrace(UIView *root, SEL cmd, NSUInteger count, id trace) {
    I27TBOrigQQRootDisplayUnreadTrace(root, cmd, count, trace);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForView(root);
        if (bar) I27TBQQScheduleBarUpdate(bar, NO);
    }
}

static void I27TBQQRootRefreshUnread(UIView *root, SEL cmd) {
    I27TBOrigQQRootRefreshUnread(root, cmd);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForView(root);
        if (bar) I27TBQQScheduleBarUpdate(bar, NO);
    }
}

static void I27TBQQRootClearUnread(UIView *root, SEL cmd) {
    I27TBOrigQQRootClearUnread(root, cmd);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForView(root);
        if (bar) I27TBQQScheduleBarUpdate(bar, NO);
    }
}

static void I27TBQQRootDisplayNormalTag(UIView *root, SEL cmd) {
    I27TBOrigQQRootDisplayNormalTag(root, cmd);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForView(root);
        if (bar) I27TBQQScheduleBarUpdate(bar, NO);
    }
}

static void I27TBQQTBCChangeTabs(UIViewController *tbc, SEL cmd, id tabs) {
    I27TBOrigQQTBCChangeTabs(tbc, cmd, tabs);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing() && [tbc isKindOfClass:UITabBarController.class]) {
        I27TBQQScheduleBarUpdate(((UITabBarController *)tbc).tabBar, YES);
    }
}

static void I27TBQQTBCSetToolBarHidden(UIViewController *tbc, SEL cmd, BOOL hidden) {
    I27TBOrigQQTBCSetToolBarHidden(tbc, cmd, hidden);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing() && [tbc isKindOfClass:UITabBarController.class]) {
        UITabBar *bar = ((UITabBarController *)tbc).tabBar;
        if (bar) {
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) [I27TBSystemTabsBridge wakeTransition:bar duration:0.65];
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQTBCSetHiddenIOS18(UIViewController *tbc, SEL cmd, BOOL hidden, double duration) {
    I27TBOrigQQTBCSetHiddenIOS18(tbc, cmd, hidden, duration);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing() && [tbc isKindOfClass:UITabBarController.class]) {
        UITabBar *bar = ((UITabBarController *)tbc).tabBar;
        if (bar) {
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) [I27TBSystemTabsBridge wakeTransition:bar duration:MAX(duration + 0.25, 0.65)];
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQTBCSetSelectedIndex(UITabBarController *tbc, SEL cmd, NSUInteger index) {
    I27TBOrigQQTBCSetSelectedIndex(tbc, cmd, index);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = tbc.tabBar;
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQTBCSetSelectedVC(UITabBarController *tbc, SEL cmd, UIViewController *vc) {
    I27TBOrigQQTBCSetSelectedVC(tbc, cmd, vc);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = tbc.tabBar;
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQTBCSetTabBarIndex(UITabBarController *tbc, SEL cmd, NSUInteger index) {
    I27TBOrigQQTBCSetTabBarIndex(tbc, cmd, index);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = tbc.tabBar;
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQNavWillShow(UINavigationController *nav, SEL cmd, UINavigationController *nc, UIViewController *vc, BOOL animated) {
    I27TBOrigQQNavWillShow(nav, cmd, nc, vc, animated);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForNav(nc ?: nav);
        if (bar) {
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
                I27TBSystemTabSyncSecondaryMask(bar, YES);
                I27TBQQSuppressTransitionBars(bar);
                [I27TBSystemTabsBridge wakeTransition:bar duration:animated ? 0.85 : 0.30];
            }
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQNavDidShow(UINavigationController *nav, SEL cmd, UINavigationController *nc, UIViewController *vc, BOOL animated) {
    I27TBOrigQQNavDidShow(nav, cmd, nc, vc, animated);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForNav(nc ?: nav);
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
                I27TBSystemTabSyncSecondaryMask(bar, YES);
                [I27TBSystemTabsBridge wakeTransition:bar duration:0.35];
            }
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQNavBeginInteractive(UINavigationController *nav, SEL cmd) {
    if (cmd == NSSelectorFromString(@"didPopViewControllers")) {
        if (I27TBOrigQQNavDidPop) I27TBOrigQQNavDidPop(nav, cmd);
    } else if (cmd == NSSelectorFromString(@"beginInteractiveTransition")) {
        if (I27TBOrigQQNavBeginInteractive) I27TBOrigQQNavBeginInteractive(nav, cmd);
    }
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForNav(nav);
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
                I27TBSystemTabSyncSecondaryMask(bar, YES);
                I27TBQQSuppressTransitionBars(bar);
                [I27TBSystemTabsBridge wakeTransition:bar duration:0.85];
            }
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBQQNavWillPopArg(UINavigationController *nav, SEL cmd, id vc) {
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *preBar = I27TBFindQQBarForNav(nav);
        if (preBar && [I27TBSystemTabsBridge hasPresentedOverlay:preBar]) {
            I27TBSystemTabSyncSecondaryMask(preBar, YES);
        }
    }
    if (cmd == NSSelectorFromString(@"willPopToRootViewController:")) {
        if (I27TBOrigQQNavWillPopToRoot) I27TBOrigQQNavWillPopToRoot(nav, cmd, vc);
    } else if (I27TBOrigQQNavWillPop) {
        I27TBOrigQQNavWillPop(nav, cmd, vc);
    }
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForNav(nav);
        if (bar) {
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
                I27TBSystemTabSyncSecondaryMask(bar, YES);
                I27TBQQSuppressTransitionBars(bar);
                [I27TBSystemTabsBridge wakeTransition:bar duration:0.85];
            }
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static UIViewController *I27TBQQNavPopAnimated(UINavigationController *nav, SEL cmd, BOOL animated) {
    UITabBar *preBar = (pthread_main_np() && !I27TBSystemTabIsCapturing()) ? I27TBFindQQBarForNav(nav) : nil;
    if (preBar && [I27TBSystemTabsBridge hasPresentedOverlay:preBar]) {
        I27TBSystemTabSyncSecondaryMask(preBar, YES);
    }
    UIViewController *popped = I27TBOrigQQNavPopAnimated(nav, cmd, animated);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = preBar ?: I27TBFindQQBarForNav(nav);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            I27TBSystemTabSyncSecondaryMask(bar, YES);
            I27TBQQSuppressTransitionBars(bar);
            [I27TBSystemTabsBridge wakeTransition:bar duration:animated ? 0.85 : 0.30];
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
    return popped;
}

static NSArray<UIViewController *> *I27TBQQNavPopToRootAnimated(UINavigationController *nav, SEL cmd, BOOL animated) {
    UITabBar *preBar = (pthread_main_np() && !I27TBSystemTabIsCapturing()) ? I27TBFindQQBarForNav(nav) : nil;
    if (preBar && [I27TBSystemTabsBridge hasPresentedOverlay:preBar]) {
        I27TBSystemTabSyncSecondaryMask(preBar, YES);
    }
    NSArray<UIViewController *> *popped = I27TBOrigQQNavPopToRootAnimated(nav, cmd, animated);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = preBar ?: I27TBFindQQBarForNav(nav);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            I27TBSystemTabSyncSecondaryMask(bar, YES);
            I27TBQQSuppressTransitionBars(bar);
            [I27TBSystemTabsBridge wakeTransition:bar duration:animated ? 0.85 : 0.30];
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
    return popped;
}

static NSArray<UIViewController *> *I27TBQQNavPopToVCAnimated(UINavigationController *nav, SEL cmd, UIViewController *vc, BOOL animated) {
    UITabBar *preBar = (pthread_main_np() && !I27TBSystemTabIsCapturing()) ? I27TBFindQQBarForNav(nav) : nil;
    if (preBar && [I27TBSystemTabsBridge hasPresentedOverlay:preBar]) {
        I27TBSystemTabSyncSecondaryMask(preBar, YES);
    }
    NSArray<UIViewController *> *popped = I27TBOrigQQNavPopToVCAnimated(nav, cmd, vc, animated);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = preBar ?: I27TBFindQQBarForNav(nav);
        if (bar && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
            I27TBSystemTabSyncSecondaryMask(bar, YES);
            I27TBQQSuppressTransitionBars(bar);
            [I27TBSystemTabsBridge wakeTransition:bar duration:animated ? 0.85 : 0.30];
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
    return popped;
}

static void I27TBQQNavDismissDidEnd(UINavigationController *nav, SEL cmd, BOOL finished, BOOL cancelled) {
    I27TBOrigQQNavDismissDidEnd(nav, cmd, finished, cancelled);
    if (pthread_main_np() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindQQBarForNav(nav);
        if (bar) {
            [I27TBSystemTabsBridge update:bar];
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
                [I27TBSystemTabsBridge wakeTransition:bar duration:0.35];
            }
            I27TBQQScheduleBarUpdate(bar, YES);
        }
    }
}

static void I27TBInstallQQHooks(void) {
    static BOOL gQQHooksInstalled = NO;
    if (gQQHooksInstalled || !I27TBSystemTabIsQQHost()) return;
    gQQHooksInstalled = YES;

    Class skinCls = I27TBQQSkinTabBarClass();
    if (skinCls) {
        if (!I27TBOrigQQSkinHit) {
            SEL hitSel = @selector(hitTest:withEvent:);
            Method hm = class_getInstanceMethod(skinCls, hitSel);
            if (hm && method_getNumberOfArguments(hm) == 4) {
                char ret[8] = {0}, pt[64] = {0}, ev[8] = {0};
                method_getReturnType(hm, ret, sizeof(ret));
                method_getArgumentType(hm, 2, pt, sizeof(pt));
                method_getArgumentType(hm, 3, ev, sizeof(ev));
                if (ret[0] == '@' && strcmp(pt, @encode(CGPoint)) == 0 && ev[0] == '@') {
                    IMP orig = method_getImplementation(hm);
                    if (orig && orig != (IMP)I27TBQQSkinHit) {
                        I27TBOrigQQSkinHit = (UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))orig;
                        if (!class_addMethod(skinCls, hitSel, (IMP)I27TBQQSkinHit, method_getTypeEncoding(hm))) {
                            I27TBOrigQQSkinHit = (UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))method_setImplementation(hm, (IMP)I27TBQQSkinHit);
                        }
                    }
                }
            }
        }
        I27TBInstall(skinCls, @selector(layoutSubviews), (IMP)I27TBQQSkinLayout, (IMP *)&I27TBOrigQQSkinLayout, 2);
        I27TBInstall(skinCls, @selector(didMoveToSuperview), (IMP)I27TBQQSkinSuperview, (IMP *)&I27TBOrigQQSkinSuperview, 2);
        I27TBInstallArg(skinCls, @selector(setFrame:), (IMP)I27TBQQSkinSetFrame, (IMP *)&I27TBOrigQQSkinSetFrame, @encode(CGRect));
        I27TBInstallArg(skinCls, @selector(setCenter:), (IMP)I27TBQQSkinSetCenter, (IMP *)&I27TBOrigQQSkinSetCenter, @encode(CGPoint));
        I27TBInstallArg(skinCls, @selector(setTransform:), (IMP)I27TBQQSkinSetTransform, (IMP *)&I27TBOrigQQSkinSetTransform, @encode(CGAffineTransform));
        I27TBInstallArg(skinCls, @selector(setHidden:), (IMP)I27TBQQSkinSetHidden, (IMP *)&I27TBOrigQQSkinSetHidden, @encode(BOOL));
        I27TBInstallArg(skinCls, @selector(setAlpha:), (IMP)I27TBQQSkinSetAlpha, (IMP *)&I27TBOrigQQSkinSetAlpha, @encode(CGFloat));

        if (!I27TBOrigQQSkinSnapshotView) {
            SEL sel = @selector(snapshotViewAfterScreenUpdates:);
            Method m = class_getInstanceMethod(skinCls, sel);
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, a0[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                if (ret[0] == '@' && strcmp(a0, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQSkinSnapshotView) {
                        I27TBOrigQQSkinSnapshotView = (UIView *(*)(UIView *, SEL, BOOL))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)I27TBQQSkinSnapshotView, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinSnapshotView = (UIView *(*)(UIView *, SEL, BOOL))method_setImplementation(m, (IMP)I27TBQQSkinSnapshotView);
                        }
                    }
                }
            }
        }
        if (!I27TBOrigQQSkinSnapshotViewZeroArg) {
            SEL sel = NSSelectorFromString(@"snapshotView");
            Method m = sel ? class_getInstanceMethod(skinCls, sel) : NULL;
            if (m && method_getNumberOfArguments(m) == 2) {
                char ret[8] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                if (ret[0] == '@') {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQSkinSnapshotViewZeroArg) {
                        I27TBOrigQQSkinSnapshotViewZeroArg = (UIView *(*)(UIView *, SEL))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)I27TBQQSkinSnapshotViewZeroArg, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinSnapshotViewZeroArg = (UIView *(*)(UIView *, SEL))method_setImplementation(m, (IMP)I27TBQQSkinSnapshotViewZeroArg);
                        }
                    }
                }
            }
        }
        if (!I27TBOrigQQSkinPrivateSnapshotView) {
            SEL sel = NSSelectorFromString(@"_snapshotViewAfterScreenUpdates:");
            Method m = sel ? class_getInstanceMethod(skinCls, sel) : NULL;
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, a0[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                if (ret[0] == '@' && strcmp(a0, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQSkinPrivateSnapshotView) {
                        I27TBOrigQQSkinPrivateSnapshotView = (UIView *(*)(UIView *, SEL, BOOL))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)I27TBQQSkinPrivateSnapshotView, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinPrivateSnapshotView = (UIView *(*)(UIView *, SEL, BOOL))method_setImplementation(m, (IMP)I27TBQQSkinPrivateSnapshotView);
                        }
                    }
                }
            }
        }
        if (!I27TBOrigQQSkinResizableSnapshotView) {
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
                    if (orig && orig != (IMP)I27TBQQSkinResizableSnapshotView) {
                        I27TBOrigQQSkinResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)I27TBQQSkinResizableSnapshotView, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets))method_setImplementation(m, (IMP)I27TBQQSkinResizableSnapshotView);
                        }
                    }
                }
            }
        }
        if (!I27TBOrigQQSkinPrivateResizableSnapshotView) {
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
                    if (orig && orig != (IMP)I27TBQQSkinPrivateResizableSnapshotView) {
                        I27TBOrigQQSkinPrivateResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)I27TBQQSkinPrivateResizableSnapshotView, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinPrivateResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, BOOL, UIEdgeInsets))method_setImplementation(m, (IMP)I27TBQQSkinPrivateResizableSnapshotView);
                        }
                    }
                }
            }
        }
        if (!I27TBOrigQQSkinLegacyResizableSnapshotView) {
            SEL sel = NSSelectorFromString(@"resizableSnapshotFromRect:withCapInsets:");
            Method m = sel ? class_getInstanceMethod(skinCls, sel) : NULL;
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[64] = {0}, a1[64] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == '@' && strcmp(a0, @encode(CGRect)) == 0 && strcmp(a1, @encode(UIEdgeInsets)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQSkinLegacyResizableSnapshotView) {
                        I27TBOrigQQSkinLegacyResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, UIEdgeInsets))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)I27TBQQSkinLegacyResizableSnapshotView, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinLegacyResizableSnapshotView = (UIView *(*)(UIView *, SEL, CGRect, UIEdgeInsets))method_setImplementation(m, (IMP)I27TBQQSkinLegacyResizableSnapshotView);
                        }
                    }
                }
            }
        }
        if (!I27TBOrigQQSkinDrawHierarchy) {
            SEL sel = @selector(drawViewHierarchyInRect:afterScreenUpdates:);
            Method m = class_getInstanceMethod(skinCls, sel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[16] = {0}, a0[64] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (strcmp(ret, @encode(BOOL)) == 0 && strcmp(a0, @encode(CGRect)) == 0 && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQSkinDrawHierarchy) {
                        I27TBOrigQQSkinDrawHierarchy = (BOOL (*)(UIView *, SEL, CGRect, BOOL))orig;
                        if (!class_addMethod(skinCls, sel, (IMP)I27TBQQSkinDrawHierarchy, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinDrawHierarchy = (BOOL (*)(UIView *, SEL, CGRect, BOOL))method_setImplementation(m, (IMP)I27TBQQSkinDrawHierarchy);
                        }
                    }
                }
            }
        }

        SEL refSel = NSSelectorFromString(@"refreshIconStyle:fontChange:");
        if (refSel && !I27TBOrigQQSkinRefreshIcon) {
            Method m = class_getInstanceMethod(skinCls, refSel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(BOOL)) == 0 && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQSkinRefreshIcon) {
                        I27TBOrigQQSkinRefreshIcon = (void (*)(UIView *, SEL, BOOL, BOOL))orig;
                        if (!class_addMethod(skinCls, refSel, (IMP)I27TBQQSkinRefreshIcon, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinRefreshIcon = (void (*)(UIView *, SEL, BOOL, BOOL))method_setImplementation(m, (IMP)I27TBQQSkinRefreshIcon);
                        }
                    }
                }
            }
        }
        SEL styleSel = NSSelectorFromString(@"changeStyleOfTabBar:tabbarItem:");
        if (styleSel && !I27TBOrigQQSkinChangeStyle) {
            Method m = class_getInstanceMethod(skinCls, styleSel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(BOOL)) == 0 && a1[0] == '@') {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQSkinChangeStyle) {
                        I27TBOrigQQSkinChangeStyle = (void (*)(UIView *, SEL, BOOL, id))orig;
                        if (!class_addMethod(skinCls, styleSel, (IMP)I27TBQQSkinChangeStyle, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinChangeStyle = (void (*)(UIView *, SEL, BOOL, id))method_setImplementation(m, (IMP)I27TBQQSkinChangeStyle);
                        }
                    }
                }
            }
        }
        SEL notifRef = NSSelectorFromString(@"handleSkinTabBarRefreshNoitification");
        if (notifRef) I27TBInstall(skinCls, notifRef, (IMP)I27TBQQSkinNotifyRefresh, (IMP *)&I27TBOrigQQSkinNotifyRefresh, 2);
        SEL themeRef = NSSelectorFromString(@"handleThemeChangeNotification");
        if (themeRef) I27TBInstall(skinCls, themeRef, (IMP)I27TBQQSkinNotifyRefresh, (IMP *)&I27TBOrigQQSkinNotifyTheme, 2);
        SEL hidNoti = NSSelectorFromString(@"handleQQTabBarControllerHiddenNoti:");
        if (hidNoti) I27TBInstall(skinCls, hidNoti, (IMP)I27TBQQSkinNotifyHidden, (IMP *)&I27TBOrigQQSkinNotifyHidden, 3);
        SEL hidPriv = NSSelectorFromString(@"p_handleQQTabBarControllerHidden:");
        if (hidPriv) I27TBInstall(skinCls, hidPriv, (IMP)I27TBQQSkinNotifyHidden, (IMP *)&I27TBOrigQQSkinNotifyHiddenPrivate, 3);
        I27TBInstall(skinCls, @selector(traitCollectionDidChange:), (IMP)I27TBQQSkinTraitCollectionDidChange, (IMP *)&I27TBOrigQQSkinTraitDidChange, 3);
        SEL titleColSel = NSSelectorFromString(@"updateTitleColorWithButton:isDarkTabBar:");
        if (titleColSel && !I27TBOrigQQSkinUpdateTitleColor) {
            Method m = class_getInstanceMethod(skinCls, titleColSel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && a0[0] == '@' && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQSkinUpdateTitleColor) {
                        I27TBOrigQQSkinUpdateTitleColor = (void (*)(UIView *, SEL, id, BOOL))orig;
                        if (!class_addMethod(skinCls, titleColSel, (IMP)I27TBQQSkinUpdateTitleColor, method_getTypeEncoding(m))) {
                            I27TBOrigQQSkinUpdateTitleColor = (void (*)(UIView *, SEL, id, BOOL))method_setImplementation(m, (IMP)I27TBQQSkinUpdateTitleColor);
                        }
                    }
                }
            }
        }
        SEL bgEffSel = NSSelectorFromString(@"handleBgEffectViewWhileChangeTabStyle:");
        if (bgEffSel) I27TBInstallArg(skinCls, bgEffSel, (IMP)I27TBQQSkinHandleBgEffect, (IMP *)&I27TBOrigQQSkinHandleBgEffect, @encode(BOOL));
        SEL chStyleSel = NSSelectorFromString(@"changeTabStyle");
        if (chStyleSel) I27TBInstall(skinCls, chStyleSel, (IMP)I27TBQQSkinChangeTabStyle, (IMP *)&I27TBOrigQQSkinChangeTabStyle, 2);
        SEL updBgSel = NSSelectorFromString(@"updateBackgroundViewNeedChangeStyle:");
        if (updBgSel) I27TBInstallArg(skinCls, updBgSel, (IMP)I27TBQQSkinUpdateBgNeedChange, (IMP *)&I27TBOrigQQSkinUpdateBgNeedChange, @encode(BOOL));
    }

    Class rootCls = I27TBQQToolBarRootViewClass();
    if (rootCls) {
        SEL themeChangedSel = NSSelectorFromString(@"handleQQThemeChangedNotification:");
        if (themeChangedSel) I27TBInstall(rootCls, themeChangedSel, (IMP)I27TBQQToolBarHandleThemeChanged, (IMP *)&I27TBOrigQQToolBarHandleTheme, 3);
        SEL u1 = NSSelectorFromString(@"displayWithUnreadCount:");
        if (u1) I27TBInstallArg(rootCls, u1, (IMP)I27TBQQRootDisplayUnread, (IMP *)&I27TBOrigQQRootDisplayUnread, @encode(NSUInteger));
        SEL u2 = NSSelectorFromString(@"displayWithUnreadCount:traceInfo:");
        if (u2 && !I27TBOrigQQRootDisplayUnreadTrace) {
            Method m = class_getInstanceMethod(rootCls, u2);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(NSUInteger)) == 0 && a1[0] == '@') {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQRootDisplayUnreadTrace) {
                        I27TBOrigQQRootDisplayUnreadTrace = (void (*)(UIView *, SEL, NSUInteger, id))orig;
                        if (!class_addMethod(rootCls, u2, (IMP)I27TBQQRootDisplayUnreadTrace, method_getTypeEncoding(m))) {
                            I27TBOrigQQRootDisplayUnreadTrace = (void (*)(UIView *, SEL, NSUInteger, id))method_setImplementation(m, (IMP)I27TBQQRootDisplayUnreadTrace);
                        }
                    }
                }
            }
        }
        SEL refU = NSSelectorFromString(@"refreshUnreadTagView");
        if (refU) I27TBInstall(rootCls, refU, (IMP)I27TBQQRootRefreshUnread, (IMP *)&I27TBOrigQQRootRefreshUnread, 2);
        SEL clrU = NSSelectorFromString(@"clearUnread");
        if (clrU) I27TBInstall(rootCls, clrU, (IMP)I27TBQQRootClearUnread, (IMP *)&I27TBOrigQQRootClearUnread, 2);
        SEL normU = NSSelectorFromString(@"displayNormalTagHint");
        if (normU) I27TBInstall(rootCls, normU, (IMP)I27TBQQRootDisplayNormalTag, (IMP *)&I27TBOrigQQRootDisplayNormalTag, 2);
    }

    Class tbcCls = I27TBQQTabBarControllerClass();
    if (tbcCls) {
        SEL chTabs = NSSelectorFromString(@"changeDisplayTabs:");
        if (chTabs) I27TBInstall(tbcCls, chTabs, (IMP)I27TBQQTBCChangeTabs, (IMP *)&I27TBOrigQQTBCChangeTabs, 3);
        SEL toolHid = NSSelectorFromString(@"setToolBarHidden:");
        if (toolHid) I27TBInstallArg(tbcCls, toolHid, (IMP)I27TBQQTBCSetToolBarHidden, (IMP *)&I27TBOrigQQTBCSetToolBarHidden, @encode(BOOL));
        I27TBInstallArg(tbcCls, @selector(setSelectedIndex:), (IMP)I27TBQQTBCSetSelectedIndex, (IMP *)&I27TBOrigQQTBCSetSelectedIndex, @encode(NSUInteger));
        I27TBInstall(tbcCls, @selector(setSelectedViewController:), (IMP)I27TBQQTBCSetSelectedVC, (IMP *)&I27TBOrigQQTBCSetSelectedVC, 3);
        SEL setIdxSel = NSSelectorFromString(@"setTabBarIndex:");
        if (setIdxSel) I27TBInstallArg(tbcCls, setIdxSel, (IMP)I27TBQQTBCSetTabBarIndex, (IMP *)&I27TBOrigQQTBCSetTabBarIndex, @encode(NSUInteger));
        SEL hid18 = NSSelectorFromString(@"setTabBarHiddenForIOS18:withAnimationIn:");
        if (hid18 && !I27TBOrigQQTBCSetHiddenIOS18) {
            Method m = class_getInstanceMethod(tbcCls, hid18);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(BOOL)) == 0 && strcmp(a1, @encode(double)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQTBCSetHiddenIOS18) {
                        I27TBOrigQQTBCSetHiddenIOS18 = (void (*)(UIViewController *, SEL, BOOL, double))orig;
                        if (!class_addMethod(tbcCls, hid18, (IMP)I27TBQQTBCSetHiddenIOS18, method_getTypeEncoding(m))) {
                            I27TBOrigQQTBCSetHiddenIOS18 = (void (*)(UIViewController *, SEL, BOOL, double))method_setImplementation(m, (IMP)I27TBQQTBCSetHiddenIOS18);
                        }
                    }
                }
            }
        }
    }

    Class navCls = I27TBQQNavigationControllerClass();
    if (navCls) {
        SEL willShowSel = @selector(navigationController:willShowViewController:animated:);
        if (!I27TBOrigQQNavWillShow) {
            Method m = class_getInstanceMethod(navCls, willShowSel);
            if (m && method_getNumberOfArguments(m) == 5) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0}, a2[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                method_getArgumentType(m, 4, a2, sizeof(a2));
                if (ret[0] == 'v' && a0[0] == '@' && a1[0] == '@' && strcmp(a2, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQNavWillShow) {
                        I27TBOrigQQNavWillShow = (void (*)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL))orig;
                        if (!class_addMethod(navCls, willShowSel, (IMP)I27TBQQNavWillShow, method_getTypeEncoding(m))) {
                            I27TBOrigQQNavWillShow = (void (*)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL))method_setImplementation(m, (IMP)I27TBQQNavWillShow);
                        }
                    }
                }
            }
        }
        SEL didShowSel = @selector(navigationController:didShowViewController:animated:);
        if (!I27TBOrigQQNavDidShow) {
            Method m = class_getInstanceMethod(navCls, didShowSel);
            if (m && method_getNumberOfArguments(m) == 5) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0}, a2[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                method_getArgumentType(m, 4, a2, sizeof(a2));
                if (ret[0] == 'v' && a0[0] == '@' && a1[0] == '@' && strcmp(a2, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQNavDidShow) {
                        I27TBOrigQQNavDidShow = (void (*)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL))orig;
                        if (!class_addMethod(navCls, didShowSel, (IMP)I27TBQQNavDidShow, method_getTypeEncoding(m))) {
                            I27TBOrigQQNavDidShow = (void (*)(UINavigationController *, SEL, UINavigationController *, UIViewController *, BOOL))method_setImplementation(m, (IMP)I27TBQQNavDidShow);
                        }
                    }
                }
            }
        }
        SEL willPopSel = NSSelectorFromString(@"willPopViewController:");
        if (willPopSel) I27TBInstall(navCls, willPopSel, (IMP)I27TBQQNavWillPopArg, (IMP *)&I27TBOrigQQNavWillPop, 3);
        SEL willPopRootSel = NSSelectorFromString(@"willPopToRootViewController:");
        if (willPopRootSel) I27TBInstall(navCls, willPopRootSel, (IMP)I27TBQQNavWillPopArg, (IMP *)&I27TBOrigQQNavWillPopToRoot, 3);
        if (!I27TBOrigQQNavPopAnimated) {
            SEL sel = @selector(popViewControllerAnimated:);
            Method m = class_getInstanceMethod(navCls, sel);
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, a0[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                if (ret[0] == '@' && strcmp(a0, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQNavPopAnimated) {
                        I27TBOrigQQNavPopAnimated = (UIViewController *(*)(UINavigationController *, SEL, BOOL))orig;
                        if (!class_addMethod(navCls, sel, (IMP)I27TBQQNavPopAnimated, method_getTypeEncoding(m))) {
                            I27TBOrigQQNavPopAnimated = (UIViewController *(*)(UINavigationController *, SEL, BOOL))method_setImplementation(m, (IMP)I27TBQQNavPopAnimated);
                        }
                    }
                }
            }
        }
        if (!I27TBOrigQQNavPopToRootAnimated) {
            SEL sel = @selector(popToRootViewControllerAnimated:);
            Method m = class_getInstanceMethod(navCls, sel);
            if (m && method_getNumberOfArguments(m) == 3) {
                char ret[8] = {0}, a0[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                if (ret[0] == '@' && strcmp(a0, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQNavPopToRootAnimated) {
                        I27TBOrigQQNavPopToRootAnimated = (NSArray<UIViewController *> *(*)(UINavigationController *, SEL, BOOL))orig;
                        if (!class_addMethod(navCls, sel, (IMP)I27TBQQNavPopToRootAnimated, method_getTypeEncoding(m))) {
                            I27TBOrigQQNavPopToRootAnimated = (NSArray<UIViewController *> *(*)(UINavigationController *, SEL, BOOL))method_setImplementation(m, (IMP)I27TBQQNavPopToRootAnimated);
                        }
                    }
                }
            }
        }
        if (!I27TBOrigQQNavPopToVCAnimated) {
            SEL sel = @selector(popToViewController:animated:);
            Method m = class_getInstanceMethod(navCls, sel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == '@' && a0[0] == '@' && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQNavPopToVCAnimated) {
                        I27TBOrigQQNavPopToVCAnimated = (NSArray<UIViewController *> *(*)(UINavigationController *, SEL, UIViewController *, BOOL))orig;
                        if (!class_addMethod(navCls, sel, (IMP)I27TBQQNavPopToVCAnimated, method_getTypeEncoding(m))) {
                            I27TBOrigQQNavPopToVCAnimated = (NSArray<UIViewController *> *(*)(UINavigationController *, SEL, UIViewController *, BOOL))method_setImplementation(m, (IMP)I27TBQQNavPopToVCAnimated);
                        }
                    }
                }
            }
        }
        SEL didPopSel = NSSelectorFromString(@"didPopViewControllers");
        if (didPopSel) I27TBInstall(navCls, didPopSel, (IMP)I27TBQQNavBeginInteractive, (IMP *)&I27TBOrigQQNavDidPop, 2);
        SEL beginInterSel = NSSelectorFromString(@"beginInteractiveTransition");
        if (beginInterSel) I27TBInstall(navCls, beginInterSel, (IMP)I27TBQQNavBeginInteractive, (IMP *)&I27TBOrigQQNavBeginInteractive, 2);
        SEL dismissEndSel = NSSelectorFromString(@"dismissAnimationDidEnd:cancelled:");
        if (dismissEndSel && !I27TBOrigQQNavDismissDidEnd) {
            Method m = class_getInstanceMethod(navCls, dismissEndSel);
            if (m && method_getNumberOfArguments(m) == 4) {
                char ret[8] = {0}, a0[16] = {0}, a1[16] = {0};
                method_getReturnType(m, ret, sizeof(ret));
                method_getArgumentType(m, 2, a0, sizeof(a0));
                method_getArgumentType(m, 3, a1, sizeof(a1));
                if (ret[0] == 'v' && strcmp(a0, @encode(BOOL)) == 0 && strcmp(a1, @encode(BOOL)) == 0) {
                    IMP orig = method_getImplementation(m);
                    if (orig && orig != (IMP)I27TBQQNavDismissDidEnd) {
                        I27TBOrigQQNavDismissDidEnd = (void (*)(UINavigationController *, SEL, BOOL, BOOL))orig;
                        if (!class_addMethod(navCls, dismissEndSel, (IMP)I27TBQQNavDismissDidEnd, method_getTypeEncoding(m))) {
                            I27TBOrigQQNavDismissDidEnd = (void (*)(UINavigationController *, SEL, BOOL, BOOL))method_setImplementation(m, (IMP)I27TBQQNavDismissDidEnd);
                        }
                    }
                }
            }
        }
    }
    I27TBSystemTabNote(@"qq-hooks-installed", nil);
}

static BOOL I27TBIsSearchLabelString(NSString *text) {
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

static BOOL I27TBImageLooksLikeSearch(UIImage *image) {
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

BOOL I27TBSystemTabItemIsSearch(UITabBarItem *item, UIView *control, NSString * _Nullable title) {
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
    if (I27TBIsSearchLabelString(title) ||
        I27TBIsSearchLabelString(item.title) ||
        I27TBIsSearchLabelString(item.accessibilityLabel) ||
        I27TBIsSearchLabelString(control.accessibilityLabel)) {
        return YES;
    }
    if (I27TBImageLooksLikeSearch(item.image) || I27TBImageLooksLikeSearch(item.selectedImage)) {
        return YES;
    }
    return NO;
}

static CGFloat I27TBSearchRimCoverage(CGFloat distance, CGFloat normalX, CGFloat normalY) {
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

static CGFloat I27TBSearchGlowSample(const CGFloat *values, NSUInteger count, CGFloat depth) {
    CGFloat position = depth - 0.5;
    if (position >= (CGFloat)(count - 1)) return 0.0;
    if (position <= 0.0) return values[0];
    NSUInteger idx = (NSUInteger)position;
    CGFloat frac = position - (CGFloat)idx;
    return values[idx] + (values[idx + 1] - values[idx]) * frac;
}

static NSArray *I27TBSearchCircleEdgeImages(CGSize size, CGFloat scale, BOOL isDark) {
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
            CGFloat inside = I27TBSearchRimCoverage(dist, nx, ny);
            CGFloat near = I27TBSearchRimCoverage(dist - 1.0, nx, ny);
            CGFloat far = I27TBSearchRimCoverage(dist - 2.0, nx, ny);
            CGFloat shadeAlpha = (near - inside) * (isDark ? 0.70 * side : (0.12 + 0.23 * side))
                + (far - near) * (isDark ? 0.34 * side : (0.06 + 0.11 * side));
            CGFloat glowLevel = 0.0;
            if (inside > 0.0) {
                CGFloat depth = fmax(-dist, 0.0);
                glowLevel = I27TBSearchGlowSample(profile, profileCount, depth) * vertical * inside;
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

@interface I27TBSystemTabSearchButton : UIView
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

@implementation I27TBSystemTabSearchButton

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
    BOOL clearGlassHost = (I27TBSystemTabIsDouyinHost() || I27TBSystemTabIsCustomTargetHost());
    BOOL clearDark = (dark && clearGlassHost);
    if (clearDark) {
        BOOL effectChanged = (_platterView.overrideUserInterfaceStyle != UIUserInterfaceStyleDark);
        if (effectChanged) {
            _platterView.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            _platterView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
            [_platterView setNeedsLayout];
            [_platterView layoutIfNeeded];
        }
        I27TBDouyinPurifyClearBackdrop(_platterView, !reduce);
        if (effectChanged && !reduce) {
            __weak I27TBSystemTabSearchButton *weakSelf = self;
            dispatch_async(dispatch_get_main_queue(), ^{
                I27TBSystemTabSearchButton *s = weakSelf;
                if (!s || !s->_ngDark || UIAccessibilityIsReduceTransparencyEnabled()) return;
                I27TBDouyinPurifyClearBackdrop(s->_platterView, YES);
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
            I27TBDouyinPurifyClearBackdrop(_platterView, NO);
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
            NSArray *pair = I27TBSearchCircleEdgeImages(bounds.size, scale, dark);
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

    BOOL clearDark = (_ngDark && (I27TBSystemTabIsDouyinHost() || I27TBSystemTabIsCustomTargetHost()));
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
        I27TBDouyinPurifyClearBackdrop(platter, YES);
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

UIView *I27TBSystemTabCreateSearchButton(void (^onTap)(void)) {
    I27TBSystemTabSearchButton *btn = [[I27TBSystemTabSearchButton alloc] initWithFrame:CGRectZero];
    btn.onTap = onTap;
    if (I27TBSystemTabIsDouyinHost() || I27TBSystemTabIsCustomTargetHost()) I27TBDouyinAttachTouchShield(btn);
    return btn;
}

void I27TBSystemTabConfigureSearchButton(UIView *button,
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
    if (![button isKindOfClass:I27TBSystemTabSearchButton.class]) return;
    I27TBSystemTabSearchButton *btn = (I27TBSystemTabSearchButton *)button;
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

void I27TBSystemTabTeardownSearchButton(UIView *button) {
    if (![button isKindOfClass:I27TBSystemTabSearchButton.class]) return;
    I27TBSystemTabSearchButton *btn = (I27TBSystemTabSearchButton *)button;
    btn.onTap = nil;
    [btn.layer removeAllAnimations];
    [btn.contentContainer.layer removeAllAnimations];
    btn.hidden = YES;
    btn.userInteractionEnabled = NO;
    [btn removeFromSuperview];
}

static void I27TBRenderSearchOverlaySubtree(UIView *bar, UIView *wrap, CGRect rect, BOOL afterUpdates) {
    UIView *searchOverlay = [I27TBSystemTabsBridge searchOverlayViewForBar:bar];
    CGRect searchFrame = [I27TBSystemTabsBridge searchOverlayFrameInBar:bar];
    if (!searchOverlay || CGRectIsEmpty(searchFrame)) return;
    CGRect shifted = CGRectOffset(searchFrame, -rect.origin.x, -rect.origin.y);
    UIView *snap = nil;
    if ([searchOverlay isKindOfClass:I27TBSystemTabSearchButton.class]) {
        snap = [(I27TBSystemTabSearchButton *)searchOverlay ngMakeLiveSnapshotView];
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
        UIImage *img = I27TBRenderOverlayImage(searchOverlay, shifted, pad, scale);
        if (img) {
            UIImageView *iv = [[UIImageView alloc] initWithImage:img];
            iv.frame = CGRectInset(shifted, -pad, -pad);
            [wrap addSubview:iv];
        }
    }
}

static BOOL I27TBDouyinUpdateQueued;

static void I27TBDouyinScheduleBarUpdate(UITabBar *bar) {
    if (!I27TBSystemTabIsDouyinBar(bar) || !pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing()) return;
    if (I27TBDouyinUpdateQueued) return;
    I27TBDouyinUpdateQueued = YES;
    __weak UITabBar *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        I27TBDouyinUpdateQueued = NO;
        UITabBar *strongBar = weakBar;
        if (strongBar && I27TBIsEnabled() && !I27TBSystemTabIsCapturing()) {
            [I27TBSystemTabsBridge update:strongBar];
        }
    });
}

static I27TBHitIMP I27TBOrigDouyinBarHit;
static UIView *(*I27TBOrigDouyinWindowHit)(UIWindow *, SEL, CGPoint, UIEvent *);
static BOOL I27TBDouyinInWindowHit;
static void (*I27TBOrigDouyinBarLayout)(UITabBar *, SEL);
static void (*I27TBOrigDouyinBarSetHidden)(UITabBar *, SEL, BOOL);
static void (*I27TBOrigDouyinButtonSetStatus)(UIView *, SEL, NSInteger);
static void (*I27TBOrigDouyinBadgeLayout)(UIView *, SEL);

static __weak UIView *I27TBCustomActiveBar;

static BOOL I27TBDouyinViewIsAboveBar(UIView *candidate, UIView *bar, UIView *overlay, UIView *searchOverlay) {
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

static UIView *I27TBDouyinWindowHit(UIWindow *window, SEL cmd, CGPoint pt, UIEvent *event) {
    UIView *origHit = I27TBOrigDouyinWindowHit(window, cmd, pt, event);
    if (I27TBDouyinInWindowHit || !pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing()) {
        return origHit;
    }
    UIView *bar = I27TBDouyinActiveBar ?: I27TBCustomActiveBar;
    if (!bar || bar.window != window || bar.hidden || bar.alpha <= 0.01 ||
        !bar.userInteractionEnabled || I27TBSystemTabSecondaryHidden(bar)) {
        return origHit;
    }
    if (![I27TBSystemTabsBridge usesOverlay:bar]) return origHit;

    UIView *searchOverlay = [I27TBSystemTabsBridge searchOverlayForHitTest:bar];
    UIView *overlay = [I27TBSystemTabsBridge overlayForHitTest:bar];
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
    if (origHit && origHit != window && !isJDDecoration && I27TBDouyinViewIsAboveBar(origHit, bar, overlay, searchOverlay)) {
        return origHit;
    }
    if (origHit && I27TBSystemTabUsesChildMasking(bar) && I27TBCustomHitIsPreservedAccessory(origHit, bar)) {
        return origHit;
    }

    I27TBDouyinInWindowHit = YES;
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
    I27TBDouyinInWindowHit = NO;
    return routed ?: origHit;
}

static UIView *I27TBDouyinBarHit(UITabBar *bar, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && I27TBIsEnabled() && !I27TBSystemTabIsCapturing() &&
        I27TBSystemTabIsDouyinBar(bar) && [I27TBSystemTabsBridge usesOverlay:bar]) {
        if (!bar.hidden && bar.alpha > 0.01 && bar.userInteractionEnabled &&
            CGRectContainsPoint(CGRectInset(bar.bounds, -4.0, -16.0), pt)) {
            UIView *searchOverlay = [I27TBSystemTabsBridge searchOverlayForHitTest:bar];
            if (searchOverlay && searchOverlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:searchOverlay];
                if ([searchOverlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [searchOverlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
            UIView *overlay = [I27TBSystemTabsBridge overlayForHitTest:bar];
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
    return I27TBOrigDouyinBarHit(bar, cmd, pt, event);
}

static void I27TBDouyinBarLayout(UITabBar *bar, SEL cmd) {
    I27TBOrigDouyinBarLayout(bar, cmd);
    if (I27TBIsBaseBar(bar) && I27TBSystemTabIsDouyinBar(bar)) {
        I27TBSystemTabRegisterDouyinBar(bar);
        [I27TBSystemTabsBridge update:bar];
    }
}

static void I27TBDouyinBarSetHidden(UITabBar *bar, SEL cmd, BOOL hidden) {
    BOOL changed = (bar.hidden != hidden);
    I27TBOrigDouyinBarSetHidden(bar, cmd, hidden);
    if (changed && I27TBIsBaseBar(bar) && I27TBSystemTabIsDouyinBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        [I27TBSystemTabsBridge wakePresentation:bar];
        I27TBDouyinScheduleBarUpdate(bar);
    }
}

static void I27TBDouyinButtonSetStatus(UIView *button, SEL cmd, NSInteger status) {
    I27TBOrigDouyinButtonSetStatus(button, cmd, status);
    if (pthread_main_np() && I27TBIsEnabled() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindDouyinBarForView(button);
        if (bar) I27TBDouyinScheduleBarUpdate(bar);
    }
}

static void I27TBDouyinBadgeLayout(UIView *badgeContainer, SEL cmd) {
    I27TBOrigDouyinBadgeLayout(badgeContainer, cmd);
    if (pthread_main_np() && I27TBIsEnabled() && !I27TBSystemTabIsCapturing()) {
        UITabBar *bar = I27TBFindDouyinBarForView(badgeContainer);
        if (bar) I27TBDouyinScheduleBarUpdate(bar);
    }
}

static void I27TBInstallDouyinHooks(void) {
    static BOOL gDoneDouyinHooks = NO;
    if (gDoneDouyinHooks) return;
    gDoneDouyinHooks = YES;

    Class barCls = I27TBDouyinTabBarClass();
    if (barCls && [barCls isSubclassOfClass:UITabBar.class]) {
        // Only hook subclass overrides on AWENormalModeTabBar; if a selector is
        // inherited directly from UITabBar, the base UITabBar hook already handles it.
        Method hitM = class_getInstanceMethod(barCls, @selector(hitTest:withEvent:));
        if (hitM && method_getNumberOfArguments(hitM) == 4) {
            IMP curHit = method_getImplementation(hitM);
            if (curHit && curHit != (IMP)I27TBHit && curHit != (IMP)I27TBDouyinBarHit && !I27TBOrigDouyinBarHit) {
                char ret[8] = {0}, ptEnc[64] = {0}, evEnc[8] = {0};
                method_getReturnType(hitM, ret, sizeof(ret));
                method_getArgumentType(hitM, 2, ptEnc, sizeof(ptEnc));
                method_getArgumentType(hitM, 3, evEnc, sizeof(evEnc));
                if (ret[0] == '@' && strcmp(ptEnc, @encode(CGPoint)) == 0 && evEnc[0] == '@') {
                    I27TBOrigDouyinBarHit = (I27TBHitIMP)curHit;
                    if (!class_addMethod(barCls, @selector(hitTest:withEvent:), (IMP)I27TBDouyinBarHit, method_getTypeEncoding(hitM))) {
                        I27TBOrigDouyinBarHit = (I27TBHitIMP)method_setImplementation(hitM, (IMP)I27TBDouyinBarHit);
                    }
                }
            }
        }
        Method layM = class_getInstanceMethod(barCls, @selector(layoutSubviews));
        if (layM && method_getNumberOfArguments(layM) == 2) {
            IMP curLay = method_getImplementation(layM);
            if (curLay && curLay != (IMP)I27TBLayout && curLay != (IMP)I27TBDouyinBarLayout && !I27TBOrigDouyinBarLayout) {
                I27TBOrigDouyinBarLayout = (void (*)(UITabBar *, SEL))curLay;
                if (!class_addMethod(barCls, @selector(layoutSubviews), (IMP)I27TBDouyinBarLayout, method_getTypeEncoding(layM))) {
                    I27TBOrigDouyinBarLayout = (void (*)(UITabBar *, SEL))method_setImplementation(layM, (IMP)I27TBDouyinBarLayout);
                }
            }
        }
        Method hidM = class_getInstanceMethod(barCls, @selector(setHidden:));
        if (hidM && method_getNumberOfArguments(hidM) == 3) {
            IMP curHid = method_getImplementation(hidM);
            if (curHid && curHid != (IMP)I27TBHidden && curHid != (IMP)I27TBDouyinBarSetHidden && !I27TBOrigDouyinBarSetHidden) {
                char arg[16] = {0};
                method_getArgumentType(hidM, 2, arg, sizeof(arg));
                if (strcmp(arg, @encode(BOOL)) == 0) {
                    I27TBOrigDouyinBarSetHidden = (void (*)(UITabBar *, SEL, BOOL))curHid;
                    if (!class_addMethod(barCls, @selector(setHidden:), (IMP)I27TBDouyinBarSetHidden, method_getTypeEncoding(hidM))) {
                        I27TBOrigDouyinBarSetHidden = (void (*)(UITabBar *, SEL, BOOL))method_setImplementation(hidM, (IMP)I27TBDouyinBarSetHidden);
                    }
                }
            }
        }
    }

    Class btnCls = I27TBDouyinGeneralButtonClass();
    if (btnCls) {
        SEL setStatusSel = NSSelectorFromString(@"setStatus:");
        Method stM = setStatusSel ? class_getInstanceMethod(btnCls, setStatusSel) : NULL;
        if (stM && method_getNumberOfArguments(stM) == 3 && !I27TBOrigDouyinButtonSetStatus) {
            char ret[16] = {0}, arg[16] = {0};
            method_getReturnType(stM, ret, sizeof(ret));
            method_getArgumentType(stM, 2, arg, sizeof(arg));
            if (ret[0] == 'v' && (arg[0] == 'q' || arg[0] == 'Q' || arg[0] == 'l' || arg[0] == 'L' || arg[0] == 'i' || arg[0] == 'I')) {
                IMP cur = method_getImplementation(stM);
                if (cur && cur != (IMP)I27TBDouyinButtonSetStatus) {
                    I27TBOrigDouyinButtonSetStatus = (void (*)(UIView *, SEL, NSInteger))cur;
                    if (!class_addMethod(btnCls, setStatusSel, (IMP)I27TBDouyinButtonSetStatus, method_getTypeEncoding(stM))) {
                        I27TBOrigDouyinButtonSetStatus = (void (*)(UIView *, SEL, NSInteger))method_setImplementation(stM, (IMP)I27TBDouyinButtonSetStatus);
                    }
                }
            }
        }
    }

    Class badgeCls = I27TBDouyinBadgeContainerClass();
    if (badgeCls) {
        Method bm = class_getInstanceMethod(badgeCls, @selector(layoutSubviews));
        if (bm && method_getNumberOfArguments(bm) == 2 && !I27TBOrigDouyinBadgeLayout) {
            IMP cur = method_getImplementation(bm);
            if (cur && cur != (IMP)I27TBDouyinBadgeLayout) {
                I27TBOrigDouyinBadgeLayout = (void (*)(UIView *, SEL))cur;
                if (!class_addMethod(badgeCls, @selector(layoutSubviews), (IMP)I27TBDouyinBadgeLayout, method_getTypeEncoding(bm))) {
                    I27TBOrigDouyinBadgeLayout = (void (*)(UIView *, SEL))method_setImplementation(bm, (IMP)I27TBDouyinBadgeLayout);
                }
            }
        }
    }

    I27TBInstallManagedWindowHitHook();
    I27TBSystemTabNote(@"douyin-hooks-installed", nil);
}

#pragma mark - 12-App Unified Custom TabBar Engine

typedef NS_ENUM(NSInteger, I27TBCustomAppID) {
    I27TBCustomAppNone = 0,
    I27TBCustomAppNetEase = 1,
    I27TBCustomAppTaobao = 2,
    I27TBCustomAppJD = 3,
    I27TBCustomAppMeituan = 4,
    I27TBCustomAppPinduoduo = 5,
    I27TBCustomAppTencentVideo = 6,
    I27TBCustomAppHongguo = 7,
    I27TBCustomAppSodaMusic = 8,
    I27TBCustomAppX = 9,
    I27TBCustomAppTikTok = 10,
    I27TBCustomAppTongcheng = 11,
    I27TBCustomAppChinaTelecom = 12,
};

static NSInteger I27TBCustomHostProfile(void) {
    static NSInteger cached = -1;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *bid = bundle.bundleIdentifier ?: @"";
        NSString *exe = bundle.executableURL.lastPathComponent ?: @"";
        if ([bid isEqualToString:@"com.netease.cloudmusic"] || [bid hasPrefix:@"com.netease.cloudmusic."] ||
            [exe isEqualToString:@"neteasemusic"]) {
            cached = I27TBCustomAppNetEase;
        } else if ([bid isEqualToString:@"com.taobao.taobao4iphone"] || [bid hasPrefix:@"com.taobao.taobao4iphone."] ||
                   [exe isEqualToString:@"Taobao4iPhone"]) {
            cached = I27TBCustomAppTaobao;
        } else if ([bid isEqualToString:@"com.360buy.jdmobile"] || [bid hasPrefix:@"com.360buy.jdmobile."] ||
                   [exe isEqualToString:@"JD4iPhone"]) {
            cached = I27TBCustomAppJD;
        } else if ([bid isEqualToString:@"com.meituan.imeituan"] || [bid hasPrefix:@"com.meituan.imeituan."] ||
                   [exe isEqualToString:@"imeituan"]) {
            cached = I27TBCustomAppMeituan;
        } else if ([bid isEqualToString:@"com.xunmeng.pinduoduo"] || [bid hasPrefix:@"com.xunmeng.pinduoduo."] ||
                   [exe isEqualToString:@"pinduoduo"]) {
            cached = I27TBCustomAppPinduoduo;
        } else if ([bid isEqualToString:@"com.tencent.live4iphone"] || [bid hasPrefix:@"com.tencent.live4iphone."] ||
                   [exe isEqualToString:@"live4iphoneRel"]) {
            cached = I27TBCustomAppTencentVideo;
        } else if ([bid isEqualToString:@"com.phoenix.video"] || [bid hasPrefix:@"com.phoenix.video."] ||
                   [exe isEqualToString:@"Eggplant"]) {
            cached = I27TBCustomAppHongguo;
        } else if ([bid isEqualToString:@"com.soda.music"] || [bid hasPrefix:@"com.soda.music."] ||
                   [exe isEqualToString:@"SchubertAppStore"]) {
            cached = I27TBCustomAppSodaMusic;
        } else if ([bid isEqualToString:@"com.atebits.Tweetie2"] || [bid hasPrefix:@"com.atebits.Tweetie2."] ||
                   [exe isEqualToString:@"Twitter"] ||
                   NSClassFromString(@"_TtC11XNavigation10TabBarView") != Nil ||
                   NSClassFromString(@"T1TabBarViewController") != Nil) {
            cached = I27TBCustomAppX;
        } else if ([bid isEqualToString:@"com.zhiliaoapp.musically"] || [bid hasPrefix:@"com.zhiliaoapp.musically."] ||
                   [exe isEqualToString:@"TikTok"]) {
            cached = I27TBCustomAppTikTok;
        } else if ([bid isEqualToString:@"com.tongcheng.iphone"] || [bid hasPrefix:@"com.tongcheng.iphone."] ||
                   [exe isEqualToString:@"TCTravel_IPhone_release"]) {
            cached = I27TBCustomAppTongcheng;
        } else if ([bid isEqualToString:@"CtClient"] || [bid hasPrefix:@"CtClient."] ||
                   [exe isEqualToString:@"CTPocket"]) {
            cached = I27TBCustomAppChinaTelecom;
        } else {
            cached = I27TBCustomAppNone;
        }
    });
    return cached;
}

BOOL I27TBSystemTabIsCustomTargetHost(void) {
    return I27TBCustomHostProfile() != I27TBCustomAppNone;
}

static Class I27TBCustomVerifiedBarClass;
static char I27TBCustomBarTagKey;
static char I27TBCustomLastIndexKey;

void I27TBSystemTabRegisterCustomBar(UIView * _Nullable bar) {
    if (!NSThread.isMainThread) return;
    if (!bar) {
        I27TBCustomActiveBar = nil;
        return;
    }
    if (I27TBSystemTabIsCustomBar(bar)) {
        I27TBCustomActiveBar = bar;
        Class cls = object_getClass(bar);
        if (cls && cls != UIView.class && cls != UITabBar.class && !I27TBCustomVerifiedBarClass) {
            I27TBCustomVerifiedBarClass = cls;
        }
        static BOOL gCustomLoggedOnce = NO;
        if (!gCustomLoggedOnce) {
            NSArray<UIView *> *controls = I27TBCustomTabControls(bar);
            if (controls.count >= 2) {
                gCustomLoggedOnce = YES;
                BOOL dark = (I27TBCustomEffectiveStyle(bar, bar.traitCollection.userInterfaceStyle) == UIUserInterfaceStyleDark);
                I27TBCustomLogOnce(bar, controls, I27TBSystemTabCustomPlusButton(bar), dark);
            }
        }
    }
}

static BOOL I27TBCustomIsKnownBarClass(Class cls) {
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

static BOOL I27TBCustomIsKnownSlotClass(Class cls) {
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

static BOOL I27TBCustomHasKnownSlotSubview(UIView *bar) {
    if (!bar) return NO;
    NSMutableArray<UIView *> *q = [bar.subviews mutableCopy];
    NSUInteger hits = 0;
    for (NSUInteger i = 0; i < q.count && i < 64; ++i) {
        UIView *v = q[i];
        if (v.hidden || v.alpha <= 0.01) continue;
        if (I27TBCustomIsKnownSlotClass(object_getClass(v))) {
            hits++;
            if (hits >= 2) return YES;
            continue;
        }
        if (q.count + v.subviews.count <= 64) [q addObjectsFromArray:v.subviews];
    }
    return NO;
}

static BOOL I27TBCustomViewIsPreservedAccessory(UIView *sub, UIView *bar) {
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
    Class sysBtn = I27TBTabBarButtonClass();
    if (sysBtn && [sub isKindOfClass:sysBtn]) return NO;
    if (I27TBCustomIsKnownSlotClass(object_getClass(sub))) return NO;
    if (I27TBCustomViewIsChrome(sub)) return NO;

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
    if (I27TBCustomHostProfile() == I27TBCustomAppNetEase &&
        bar.bounds.size.height >= 96.0 && !sub.hidden && sub.alpha > 0.01 &&
        sub.bounds.size.height >= 30.0 &&
        sub.bounds.size.width >= bar.bounds.size.width * 0.45 &&
        CGRectGetMaxY(sub.frame) <= bar.bounds.size.height - 46.0) {
        return YES;
    }
    return NO;
}

static BOOL I27TBCustomHitIsPreservedAccessory(UIView *hit, UIView *bar) {
    if (!hit || !bar || ![hit isDescendantOfView:bar]) return NO;
    UIView *cur = hit;
    for (int hop = 0; cur && cur != bar && hop < 12; ++hop) {
        if (cur.superview == bar) {
            return I27TBCustomViewIsPreservedAccessory(cur, bar);
        }
        cur = cur.superview;
    }
    return NO;
}

BOOL I27TBSystemTabUsesChildMasking(UIView *bar) {
    if (!bar || !I27TBSystemTabIsCustomTargetHost()) return NO;
    if (I27TBCustomHostProfile() == I27TBCustomAppNetEase) return YES;
    for (UIView *sub in bar.subviews) {
        if (I27TBCustomViewIsPreservedAccessory(sub, bar)) return YES;
    }
    return NO;
}

static char I27TBCustomChildMaskKey;
static char I27TBCustomSavedBgKey;

static BOOL I27TBNetEaseIsBottomBlurView(UIView *view, UIView *bar) {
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

void I27TBSystemTabSyncChildMasks(UIView *bar, BOOL hide) {
    if (!bar || !NSThread.isMainThread) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL isNetEase = (I27TBCustomHostProfile() == I27TBCustomAppNetEase);
    if (hide) {
        if (!objc_getAssociatedObject(bar, &I27TBCustomSavedBgKey)) {
            UIColor *origBg = bar.backgroundColor;
            objc_setAssociatedObject(bar, &I27TBCustomSavedBgKey, origBg ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (origBg && origBg != UIColor.clearColor) {
                bar.backgroundColor = UIColor.clearColor;
            }
        }
        for (UIView *sub in bar.subviews) {
            const char *cname = class_getName(object_getClass(sub));
            if (cname && (strstr(cname, "Theseus") != NULL || strstr(cname, "LGTabBar") != NULL ||
                          strstr(cname, "LGGlassSurface") != NULL || strstr(cname, "LGSearchGlassButton") != NULL ||
                          strstr(cname, "NGSystemTab") != NULL)) continue;
            if (I27TBCustomViewIsPreservedAccessory(sub, bar)) {
                CALayer *prevMask = objc_getAssociatedObject(sub, &I27TBCustomChildMaskKey);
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
                                CALayer *mm = objc_getAssociatedObject(mv, &I27TBCustomChildMaskKey);
                                if (!mm) {
                                    mm = [CALayer layer];
                                    mm.backgroundColor = UIColor.clearColor.CGColor;
                                    objc_setAssociatedObject(mv, &I27TBCustomChildMaskKey, mm, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                                }
                                if (!CGRectEqualToRect(mm.frame, mv.bounds)) mm.frame = mv.bounds;
                                if (mv.layer.mask != mm) mv.layer.mask = mm;
                            }
                        }
                    }
                    for (UIView *child in sub.subviews) {
                        if (I27TBNetEaseIsBottomBlurView(child, bar)) {
                            CALayer *cm = objc_getAssociatedObject(child, &I27TBCustomChildMaskKey);
                            if (!cm) {
                                cm = [CALayer layer];
                                cm.backgroundColor = UIColor.clearColor.CGColor;
                                objc_setAssociatedObject(child, &I27TBCustomChildMaskKey, cm, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                            }
                            if (!CGRectEqualToRect(cm.frame, child.bounds)) cm.frame = child.bounds;
                            if (child.layer.mask != cm) child.layer.mask = cm;
                        }
                    }
                }
                continue;
            }
            CALayer *cmask = objc_getAssociatedObject(sub, &I27TBCustomChildMaskKey);
            if (!cmask) {
                cmask = [CALayer layer];
                cmask.backgroundColor = UIColor.clearColor.CGColor;
                objc_setAssociatedObject(sub, &I27TBCustomChildMaskKey, cmask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (!CGRectEqualToRect(cmask.frame, sub.bounds)) cmask.frame = sub.bounds;
            if (sub.layer.mask != cmask) sub.layer.mask = cmask;
        }
        // Mask NetEase NMTabBarPlayingMediaBackgroundView (sibling in NMTabBarController.view / mediaBgView).
        if (isNetEase) {
            NSMutableArray<UIView *> *blurViews = [NSMutableArray array];
            for (UIView *sib in bar.superview.subviews) {
                if (I27TBNetEaseIsBottomBlurView(sib, bar)) [blurViews addObject:sib];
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
                CALayer *bm = objc_getAssociatedObject(bv, &I27TBCustomChildMaskKey);
                if (!bm) {
                    bm = [CALayer layer];
                    bm.backgroundColor = UIColor.clearColor.CGColor;
                    objc_setAssociatedObject(bv, &I27TBCustomChildMaskKey, bm, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                if (!CGRectEqualToRect(bm.frame, bv.bounds)) bm.frame = bv.bounds;
                if (bv.layer.mask != bm) bv.layer.mask = bm;
            }
        }
    } else {
        id savedBg = objc_getAssociatedObject(bar, &I27TBCustomSavedBgKey);
        if (savedBg) {
            bar.backgroundColor = [savedBg isKindOfClass:UIColor.class] ? (UIColor *)savedBg : nil;
            objc_setAssociatedObject(bar, &I27TBCustomSavedBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        for (UIView *sub in bar.subviews) {
            CALayer *cmask = objc_getAssociatedObject(sub, &I27TBCustomChildMaskKey);
            if (cmask && sub.layer.mask == cmask) {
                sub.layer.mask = nil;
            }
            if (isNetEase) {
                for (UIView *child in sub.subviews) {
                    CALayer *cm = objc_getAssociatedObject(child, &I27TBCustomChildMaskKey);
                    if (cm && child.layer.mask == cm) child.layer.mask = nil;
                }
            }
        }
        if (isNetEase) {
            for (UIView *sib in bar.superview.subviews) {
                CALayer *bm = objc_getAssociatedObject(sib, &I27TBCustomChildMaskKey);
                if (bm && sib.layer.mask == bm) sib.layer.mask = nil;
            }
        }
    }
    [CATransaction commit];
}

BOOL I27TBSystemTabIsCustomBar(UIView *bar) {
    if (!bar || !I27TBSystemTabIsCustomTargetHost()) return NO;
    if (I27TBSystemTabIsDouyinBar(bar)) return NO;
    if (I27TBSystemTabIsQQHost() && [bar isKindOfClass:UITabBar.class]) return NO;
    if (objc_getAssociatedObject(bar, &I27TBCustomBarTagKey) != nil) return YES;
    Class cls = object_getClass(bar);
    if (I27TBCustomIsKnownBarClass(cls)) return YES;
    if (![bar isKindOfClass:UITabBar.class]) {
        if (I27TBCustomVerifiedBarClass && [bar isKindOfClass:I27TBCustomVerifiedBarClass]) return YES;
        const char *cname = class_getName(cls);
        if (I27TBCustomClassNameLooksLikeTabBar(cname) && !I27TBCustomClassNameBlacklisted(cname)) return YES;
        return NO;
    }
    // Even if a UITabBar subclass keeps native UITabBarButtons unhidden behind its own
    // custom buttons (e.g. TikTok TTKTabBar, Soda Music ESTabBar, China Telecom), force custom path.
    NSInteger profile = I27TBCustomHostProfile();
    if (profile == I27TBCustomAppTikTok || profile == I27TBCustomAppSodaMusic ||
        profile == I27TBCustomAppChinaTelecom || profile == I27TBCustomAppHongguo ||
        profile == I27TBCustomAppJD || profile == I27TBCustomAppMeituan ||
        profile == I27TBCustomAppTongcheng) {
        if (I27TBCustomHasKnownSlotSubview(bar)) return YES;
    }
    // For a UITabBar inside one of the 12 target apps: if UIKit's native UITabBarButton
    // children are absent or hidden (or bar.items is empty), treat it as a custom bar.
    UITabBar *tabBar = (UITabBar *)bar;
    Class sysBtn = I27TBTabBarButtonClass();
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

static BOOL I27TBCustomClassNameBlacklisted(const char *cname) {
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
        if (!I27TBCustomClassNameLooksLikeTabBar(cname)) return YES;
    }
    return NO;
}

static BOOL I27TBCustomClassNameLooksLikeTabBar(const char *cname) {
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

static BOOL I27TBCustomClassNameLooksLikeTabSlot(const char *cname) {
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

static BOOL I27TBCustomViewHasDisqualifyingDescendant(UIView *view) {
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

static BOOL I27TBCustomViewIsInPushedDetailController(UIView *view) {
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

BOOL I27TBSystemTabShouldIgnoreBar(UIView *bar) {
    if (!bar || !I27TBSystemTabIsCustomTargetHost()) return NO;
    const char *cname = class_getName(object_getClass(bar));
    if (cname && strstr(cname, "TTKFakeTabBar") != NULL) return YES;
    return NO;
}

static BOOL I27TBCustomViewHasBarGeometry(UIView *view, UIWindow *win) {
    if (!view || !win || view.hidden || view.alpha <= 0.01) return NO;
    CGRect box = [view convertRect:view.bounds toView:win];
    CGFloat winW = win.bounds.size.width;
    CGFloat winH = win.bounds.size.height;
    CGFloat safeBottom = win.safeAreaInsets.bottom;
    if (!isfinite(box.origin.x) || !isfinite(box.origin.y) ||
        !isfinite(box.size.width) || !isfinite(box.size.height)) return NO;
    if (winW < 260.0 || winH < 400.0) return NO;
    NSInteger profile = I27TBCustomHostProfile();
    CGFloat minW = (profile == I27TBCustomAppTencentVideo)
        ? MAX(200.0, winW * 0.56)
        : ((I27TBCustomIsKnownBarClass(object_getClass(view)) || profile == I27TBCustomAppJD)
            ? MAX(230.0, winW * 0.68) : (winW * 0.80));
    if (box.size.width < minW) return NO;
    CGFloat maxH = (profile == I27TBCustomAppNetEase) ? 164.0 : ((profile == I27TBCustomAppTencentVideo) ? 148.0 : 138.0);
    if (box.size.height < 38.0 || box.size.height > maxH || box.size.height >= winH * 0.24) return NO;
    CGFloat maxY = CGRectGetMaxY(box);
    CGFloat bottomSlack = (profile == I27TBCustomAppTencentVideo) ? 44.0 : 28.0;
    if (maxY > winH + 16.0 || maxY < winH - safeBottom - bottomSlack) return NO;
    if (!CGRectIntersectsRect(box, win.bounds)) return NO;
    return YES;
}

static BOOL I27TBCustomViewIsChrome(UIView *view) {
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

static BOOL I27TBCustomViewIsPlusCandidate(UIView *view) {
    if (!view) return NO;
    NSInteger profile = I27TBCustomHostProfile();
    if (profile != I27TBCustomAppTikTok && profile != I27TBCustomAppHongguo) return NO;
    return I27TBDouyinViewIsPlusCandidate(view);
}

static BOOL I27TBCustomViewIsInteractiveSlot(UIView *view) {
    if (!view || view.hidden || view.alpha <= 0.01) return NO;
    if ([view isKindOfClass:UIControl.class]) return YES;
    if ([view isKindOfClass:UICollectionViewCell.class]) return YES;
    const char *cname = class_getName(object_getClass(view));
    if (I27TBCustomClassNameLooksLikeTabSlot(cname)) return YES;
    for (UIGestureRecognizer *gr in view.gestureRecognizers) {
        if (gr.enabled && [gr isKindOfClass:UITapGestureRecognizer.class]) return YES;
    }
    return NO;
}

static NSArray<UIView *> *I27TBCustomValidatedControls(UIView *bar, NSMutableArray<UIView *> *controls, NSUInteger maxCount) {
    if (!bar || controls.count < 2 || controls.count > maxCount) return nil;
    CGFloat barW = bar.bounds.size.width;
    CGFloat minBarW = (I27TBCustomHostProfile() == I27TBCustomAppTencentVideo) ? 196.0 : 240.0;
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

static NSArray<UIView *> *I27TBCustomTabControls(UIView *bar) {
    if (!bar || !bar.window || !I27TBSystemTabIsCustomTargetHost()) return nil;
    NSInteger profile = I27TBCustomHostProfile();
    NSUInteger maxSlots = (profile == I27TBCustomAppX || profile == I27TBCustomAppTencentVideo) ? 6 : 5;
    Class sysBtn = I27TBTabBarButtonClass();

    // 0a. JDTabBar explicit itemAtIndex: / getItemBtnsCount API.
    if (I27TBCustomHostProfile() == I27TBCustomAppJD) {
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
                NSArray<UIView *> *validJD = I27TBCustomValidatedControls(bar, jdBtns, maxSlots);
                if (validJD) return validJD;
            }
        }
    }

    if (profile == I27TBCustomAppMeituan) {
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
                    NSArray<UIView *> *checked = I27TBCustomValidatedControls(bar, [views mutableCopy], maxSlots);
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
            if (I27TBCustomViewIsChrome(sub) || I27TBCustomViewIsPreservedAccessory(sub, bar)) continue;
            if (I27TBCustomViewIsPlusCandidate(sub)) continue;
            if (I27TBCustomIsKnownSlotClass(object_getClass(sub))) {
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
                    if (I27TBCustomViewIsChrome(sib) || I27TBCustomViewIsPreservedAccessory(sib, bar) || I27TBCustomViewIsPlusCandidate(sib)) continue;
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
                    if (!overlaps && (I27TBCustomViewIsInteractiveSlot(sib) || sib.subviews.count > 0)) {
                        [known addObject:sib];
                    }
                }
            }
        }
        NSArray<UIView *> *validKnown = I27TBCustomValidatedControls(bar, known, maxSlots);
        if (validKnown) {
            CGFloat totalW = 0.0;
            for (UIView *v in validKnown) totalW += [v convertRect:v.bounds toView:bar].size.width;
            // Only short-circuit if known slots cover >= 78% of bar width (or TikTok/Hongguo with + button excluded).
            BOOL hasPlus = (I27TBCustomHostProfile() == I27TBCustomAppTikTok || I27TBCustomHostProfile() == I27TBCustomAppHongguo);
            if (hasPlus || totalW >= bar.bounds.size.width * (profile == I27TBCustomAppMeituan ? 0.90 : 0.78)) {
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
                if (I27TBCustomViewIsPlusCandidate(v)) continue;
                [found addObject:v];
            }
            NSArray<UIView *> *valid = I27TBCustomValidatedControls(bar, found, maxSlots);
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
        if (I27TBCustomViewIsChrome(sub)) continue;
        if (sysBtn && [sub isKindOfClass:sysBtn]) continue;
        if (I27TBCustomViewIsPlusCandidate(sub)) continue;
        if (I27TBCustomViewIsInteractiveSlot(sub)) {
            CGRect f = [sub convertRect:sub.bounds toView:bar];
            // Skip full-bar wrapper views (e.g. a container spanning >= 85% width with a tap gesture).
            if (f.size.width >= 26.0 && f.size.width < bar.bounds.size.width * 0.65 && f.size.height >= 22.0) {
                [slots addObject:sub];
                continue;
            }
        }
        NSInteger maxSlotDepth = (profile == I27TBCustomAppTencentVideo) ? 7 : 4;
        if (depth < maxSlotDepth && queue.count + sub.subviews.count <= 192) {
            for (UIView *child in sub.subviews) {
                [queue addObject:child];
                [depths addObject:@(depth + 1)];
            }
        }
    }
    NSArray<UIView *> *validSlots = I27TBCustomValidatedControls(bar, slots, maxSlots);
    if (validSlots) return validSlots;

    // 3. Uniform side-by-side non-chrome children (for bars using a single bar-level tap gesture / touchesEnded
    // or KMM/Kuikly nested flex-row containers like Tencent Video).
    NSMutableArray<UIView *> *containers = [NSMutableArray arrayWithObject:bar];
    NSMutableArray<NSNumber *> *cDepths = [NSMutableArray arrayWithObject:@(0)];
    NSInteger maxRowDepth = (profile == I27TBCustomAppTencentVideo) ? 6 : 2;
    CGFloat minContainerW = (profile == I27TBCustomAppTencentVideo) ? (bar.bounds.size.width * 0.65) : (bar.bounds.size.width * 0.85);
    for (NSUInteger ci = 0; ci < containers.count && containers.count < 48; ++ci) {
        UIView *cur = containers[ci];
        NSInteger cd = cDepths[ci].integerValue;
        if (cd >= maxRowDepth) continue;
        for (UIView *sub in cur.subviews) {
            if (sub.hidden || sub.alpha <= 0.01 || I27TBCustomViewIsChrome(sub)) continue;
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
            if (sub.hidden || sub.alpha <= 0.01 || I27TBCustomViewIsChrome(sub)) continue;
            if (sysBtn && [sub isKindOfClass:sysBtn]) continue;
            if (I27TBCustomViewIsPlusCandidate(sub)) continue;
            if ([sub isKindOfClass:UILabel.class] || [sub isKindOfClass:UIImageView.class]) continue;
            CGRect f = [sub convertRect:sub.bounds toView:bar];
            if (f.size.width >= 28.0 && f.size.width < bar.bounds.size.width * 0.60 && f.size.height >= 24.0) {
                [row addObject:sub];
            }
        }
        NSArray<UIView *> *validRow = I27TBCustomValidatedControls(bar, row, maxSlots);
        if (validRow) return validRow;
    }
    return nil;
}

static UIView *I27TBCustomControllerTabBarCandidate(UIViewController *rootVC) {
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
                if (!I27TBCustomClassNameBlacklisted(cname) &&
                    I27TBCustomViewHasBarGeometry(cand, cand.window) &&
                    I27TBCustomTabControls(cand) != nil) {
                    return cand;
                }
            }
        }
        if ([vc isKindOfClass:UITabBarController.class]) {
            UITabBar *tb = ((UITabBarController *)vc).tabBar;
            if (tb.window && !tb.hidden && tb.alpha > 0.01 &&
                I27TBCustomViewHasBarGeometry(tb, tb.window) &&
                I27TBCustomTabControls(tb) != nil) {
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

static void I27TBCustomLogOnce(UIView *bar, NSArray<UIView *> *controls, UIView *plus, BOOL dark) {
    static BOOL gLogged = NO;
    if (gLogged || !bar) return;
    gLogged = YES;
    NSString *barCls = NSStringFromClass(object_getClass(bar));
    NSString *slotCls = controls.firstObject ? NSStringFromClass(object_getClass(controls.firstObject)) : @"none";
    NSString *superCls = bar.superview ? NSStringFromClass(object_getClass(bar.superview)) : @"nil";
    NSString *note = [NSString stringWithFormat:@"custom-bar:profile=%ld,cls=%@,slot=%@,n=%lu,plus=%d,dark=%d,super=%@",
                      (long)I27TBCustomHostProfile(), barCls, slotCls,
                      (unsigned long)controls.count, plus != nil ? 1 : 0, dark ? 1 : 0, superCls];
    I27TBSystemTabNote(note, bar);
}

UIView * _Nullable I27TBSystemTabFindCustomBarInWindow(UIWindow *window) {
    if (!window || !I27TBSystemTabIsCustomTargetHost()) return nil;
    if (I27TBSystemTabIsDouyinHost() && I27TBDouyinActiveBar && I27TBDouyinActiveBar.window == window) {
        return nil;
    }

    // Fast path 1: already verified active bar in this window.
    UIView *active = I27TBCustomActiveBar;
    if (active && active.window == window && !active.hidden && active.alpha > 0.01 &&
        I27TBCustomViewHasBarGeometry(active, window)) {
        return active;
    }

    // Fast path 2: root view controller's exposed tabBar / customTabBar / tabBarView.
    UIView *vcCand = I27TBCustomControllerTabBarCandidate(window.rootViewController);
    if (vcCand && vcCand.window == window && !I27TBSystemTabIsDouyinBar(vcCand)) {
        objc_setAssociatedObject(vcCand, &I27TBCustomBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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

    NSInteger maxWinDepth = (I27TBCustomHostProfile() == I27TBCustomAppTencentVideo) ? 28 : 20;
    NSUInteger maxWinQueue = (I27TBCustomHostProfile() == I27TBCustomAppTencentVideo) ? 2560 : 1536;
    for (NSUInteger i = 0; i < queue.count && i < maxWinQueue; ++i) {
        UIView *view = queue[i];
        NSInteger depth = depths[i].integerValue;
        if (view != window) {
            if (view.hidden || view.alpha <= 0.01) continue;
            const char *cname = class_getName(object_getClass(view));
            if (I27TBCustomClassNameBlacklisted(cname)) continue;
            if (I27TBSystemTabIsDouyinBar(view)) continue;

            if (I27TBCustomViewHasBarGeometry(view, window) &&
                !I27TBCustomViewHasDisqualifyingDescendant(view) &&
                !I27TBCustomViewIsInPushedDetailController(view)) {
                BOOL isExactKnown = I27TBCustomIsKnownBarClass(object_getClass(view)) ||
                                    (I27TBCustomVerifiedBarClass && [view isKindOfClass:I27TBCustomVerifiedBarClass]);
                BOOL namedLikeTabBar = isExactKnown || [view isKindOfClass:UITabBar.class] ||
                                       I27TBCustomClassNameLooksLikeTabBar(cname);
                NSArray<UIView *> *slots = I27TBCustomTabControls(view);
                if (slots) {
                    BOOL slotNamed = NO;
                    for (UIView *sl in slots) {
                        Class slCls = object_getClass(sl);
                        if (I27TBCustomIsKnownSlotClass(slCls) || I27TBCustomClassNameLooksLikeTabSlot(class_getName(slCls))) {
                            slotNamed = YES;
                            break;
                        }
                    }
                    if (isExactKnown) {
                        objc_setAssociatedObject(view, &I27TBCustomBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                        return view;
                    }
                    if (namedLikeTabBar || slotNamed) {
                        if (depth >= bestNamedDepth) {
                            bestNamed = view;
                            bestNamedDepth = depth;
                        }
                    } else if (!I27TBCustomVerifiedBarClass && slots.count >= 3 && depth >= bestGenericDepth) {
                        bestGeneric = view;
                        bestGenericDepth = depth;
                    }
                }
            }
            // Do not descend into massive scrollable feed lists (JD/Meituan/Taobao/Hongguo home feeds).
            if ([view isKindOfClass:UIScrollView.class] && !I27TBCustomClassNameLooksLikeTabBar(cname)) {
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
    if (winner && I27TBCustomIsForbiddenSystemBaseClass(object_getClass(winner))) {
        UIView *parent = winner.superview;
        if (parent && parent != window &&
            !I27TBCustomIsForbiddenSystemBaseClass(object_getClass(parent)) &&
            !I27TBCustomClassNameBlacklisted(class_getName(object_getClass(parent))) &&
            I27TBCustomViewHasBarGeometry(parent, window) &&
            I27TBCustomTabControls(parent) != nil) {
            winner = parent;
        }
    }
    if (winner) {
        objc_setAssociatedObject(winner, &I27TBCustomBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return winner;
}

UIView * _Nullable I27TBSystemTabCustomPlusButton(UIView *bar) {
    if (!bar || !bar.window || !I27TBSystemTabIsCustomBar(bar)) return nil;
    NSInteger profile = I27TBCustomHostProfile();
    if (profile != I27TBCustomAppTikTok && profile != I27TBCustomAppHongguo) return nil;
    NSMutableArray<UIView *> *queue = [bar.subviews mutableCopy];
    for (NSUInteger i = 0; i < queue.count && i < 128; ++i) {
        UIView *sub = queue[i];
        if (sub.hidden || sub.alpha <= 0.01 || I27TBCustomViewIsChrome(sub)) continue;
        if (I27TBCustomViewIsPlusCandidate(sub) && !CGRectIsEmpty(sub.bounds) && I27TBDouyinViewHasInteractiveAction(sub)) {
            return sub;
        }
        if (queue.count + sub.subviews.count <= 128) [queue addObjectsFromArray:sub.subviews];
    }
    return nil;
}

BOOL I27TBActivateCustomPlusButton(UIView *bar) {
    if (!NSThread.isMainThread || I27TBSystemTabIsCapturing() || !I27TBSystemTabIsCustomBar(bar)) return NO;
    UIView *plus = I27TBSystemTabCustomPlusButton(bar);
    if (!plus || !plus.window) return NO;

    // 1. Direct UIControl target-action on plus container itself (matches proven Douyin + path).
    if ([plus isKindOfClass:UIControl.class] && plus.userInteractionEnabled) {
        UIControl *ctrl = (UIControl *)plus;
        if (ctrl.enabled && ctrl.allTargets.count > 0) {
            UIControlEvents ev = I27TBDouyinActivationEvents(ctrl);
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
                UIControlEvents ev = I27TBDouyinActivationEvents(ctrl);
                if (ev) {
                    [ctrl sendActionsForControlEvents:ev];
                    return YES;
                }
            }
        }
        if (q.count + sub.subviews.count <= 48) [q addObjectsFromArray:sub.subviews];
    }
    // 3. Single-tap gesture recognizer targets on plus or its subviews.
    if (I27TBInvokeTapGestureTargets(plus)) return YES;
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
    return I27TBCustomActivateControl(bar, plus, -1);
}

BOOL I27TBSystemTabCustomBarIsSlim(UIView *bar) {
    if (!bar) return NO;
    if (I27TBSystemTabIsDouyinBar(bar)) return YES;
    NSInteger profile = I27TBCustomHostProfile();
    if (profile == I27TBCustomAppX || profile == I27TBCustomAppTikTok || profile == I27TBCustomAppNetEase) return YES;
    if (profile == I27TBCustomAppHongguo || profile == I27TBCustomAppSodaMusic) {
        return I27TBSystemTabCustomBarWantsTextOnly(bar);
    }
    return NO;
}

BOOL I27TBSystemTabCustomBarWantsTextOnly(UIView *bar) {
    if (!bar || !I27TBSystemTabIsCustomBar(bar)) return NO;
    NSInteger profile = I27TBCustomHostProfile();
    if (profile != I27TBCustomAppTikTok && profile != I27TBCustomAppHongguo && profile != I27TBCustomAppSodaMusic) {
        return NO;
    }
    NSArray<UIView *> *controls = I27TBCustomTabControls(bar);
    if (controls.count < 2) return NO;
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = 3.0;
    NSUInteger withTitle = 0, withImage = 0;
    for (UIView *c in controls) {
        if (I27TBCustomButtonTitle(c, nil).length > 0) withTitle++;
        if (I27TBTabExtractImageFromSubtree(c, MAX(c.bounds.size.width, 64.0), scale, NO) != nil) withImage++;
    }
    return withTitle >= controls.count && withImage == 0;
}

static BOOL I27TBImageIsMulticolor(UIImage *image) {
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

static char I27TBCustomNormIconCacheKey;

static UIImage *I27TBCustomNormalizeIconImage(UIImage *image) {
    if (!image || image.isSymbolImage) return image;
    UIImage *cached = objc_getAssociatedObject(image, &I27TBCustomNormIconCacheKey);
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
        objc_setAssociatedObject(image, &I27TBCustomNormIconCacheKey, image, OBJC_ASSOCIATION_ASSIGN);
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
        objc_setAssociatedObject(image, &I27TBCustomNormIconCacheKey, outImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return outImg;
    }
    return image;
}

static UIImage *I27TBCustomExtractXTabIcon(UIView *control, BOOL selected) {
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
            if (I27TBTabViewLooksLikeDotOrBadge(iv)) continue;
            UIImage *img = I27TBTabImageFromImageView(iv, selected);
            if (img && !I27TBImageIsSolidDisc(img)) return img;
        }
    }
    // 2. Pick the largest visible non-badge, non-solid-disc UIImageView inside the slot.
    UIImage *bestImg = nil;
    CGFloat bestArea = 0.0;
    NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
        UIView *v = q[i];
        if (v.hidden || v.alpha <= 0.01 || I27TBTabViewLooksLikeDotOrBadge(v)) continue;
        if ([v isKindOfClass:UIImageView.class]) {
            UIImageView *iv = (UIImageView *)v;
            CGFloat area = iv.bounds.size.width * iv.bounds.size.height;
            if (iv.bounds.size.width >= 16.0 && iv.bounds.size.height >= 16.0 && area > bestArea) {
                UIImage *img = I27TBTabImageFromImageView(iv, selected);
                if (img && !I27TBImageIsSolidDisc(img)) {
                    bestImg = img;
                    bestArea = area;
                }
            }
        }
        if (q.count + v.subviews.count <= 48) [q addObjectsFromArray:v.subviews];
    }
    return bestImg;
}

static UIImage *I27TBCustomRenderGlyphLabel(UILabel *label, CGFloat scale) {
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
    return I27TBSystemTabImageIsVisible(img) ? [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] : nil;
}

static UIImage *I27TBCustomApplyImageRenderingMode(UIImage *image, BOOL forceTemplate) {
    if (!image) return nil;
    UIImage *norm = I27TBCustomNormalizeIconImage(image) ?: image;
    if (forceTemplate) return [norm imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    if (I27TBImageIsMulticolor(norm)) {
        return [norm imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    return [norm imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

UIImage * _Nullable I27TBSystemTabSanitizeIconImage(UIView *bar,
                                                 UIView *control,
                                                 UIImage * _Nullable image,
                                                 UIImage * _Nullable fallbackImage,
                                                 NSInteger index,
                                                 NSInteger count,
                                                 BOOL selected) {
    if (!image && !fallbackImage) return nil;
    image = image ?: fallbackImage;
    NSInteger profile = I27TBCustomHostProfile();
    if (profile != I27TBCustomAppTaobao && profile != I27TBCustomAppX) return image;
    if (!I27TBImageIsPlainSolidDisc(image)) return image;

    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;

    // 1. Try compositing control's icon container WITH PUA icon-font UILabels preserved (captures Taobao orange circle + white "淘").
    if (control) {
        NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
        UIImage *glyphFallback = nil;
        for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
            UIView *v = q[i];
            if (v.hidden || v.alpha <= 0.01 || I27TBTabViewLooksLikeDotOrBadge(v)) continue;
            if ([v isKindOfClass:UILabel.class]) {
                if (!glyphFallback && I27TBTabLabelIsIconGlyph((UILabel *)v)) {
                    glyphFallback = I27TBCustomRenderGlyphLabel((UILabel *)v, scale);
                }
                continue;
            }
            if ([v isKindOfClass:UIImageView.class]) {
                UIImage *ivImg = I27TBTabImageFromImageView((UIImageView *)v, selected);
                if (ivImg && !I27TBImageIsPlainSolidDisc(ivImg)) {
                    return I27TBCustomApplyImageRenderingMode(ivImg, profile == I27TBCustomAppX);
                }
            }
            if (v.bounds.size.width >= 18.0 && v.bounds.size.width <= 56.0 &&
                v.bounds.size.height >= 18.0 && v.bounds.size.height <= 56.0 &&
                v.subviews.count > 0) {
                UIImage *comp = I27TBTabSnapshotIconView(v, scale);
                if (comp && !I27TBImageIsPlainSolidDisc(comp)) {
                    return I27TBCustomApplyImageRenderingMode(comp, profile == I27TBCustomAppX);
                }
            }
            if (q.count + v.subviews.count <= 48) [q addObjectsFromArray:v.subviews];
        }
        // Try compositing the upper icon portion of control itself (hiding title text labels, preserving PUA glyphs + layered views).
        if (control.bounds.size.width >= 20.0 && control.bounds.size.width <= 96.0 &&
            control.bounds.size.height >= 20.0 && control.bounds.size.height <= 80.0) {
            UIImage *snapped = I27TBSystemTabBarIconForTab(bar, control, index, count);
            if (snapped && !I27TBImageIsPlainSolidDisc(snapped)) {
                return I27TBCustomApplyImageRenderingMode(snapped, profile == I27TBCustomAppX);
            }
        }
        if (glyphFallback) return glyphFallback;
    }

    // 2. Fall back to non-disc normal icon (e.g. crisp unselected Home house icon rendered as template).
    if (fallbackImage && !I27TBImageIsPlainSolidDisc(fallbackImage)) {
        return [fallbackImage imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    if (profile == I27TBCustomAppTaobao && index == 0) {
        return [[UIImage systemImageNamed:(selected ? @"house.fill" : @"house")] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    return nil;
}

static char I27TBCustomDataImgCacheKey;

static UIImage *I27TBCustomExtractVendorIcon(UIView *control, BOOL selected) {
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
            UIImage *bi = I27TBTabImageFromButton((UIButton *)subObj, selected);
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
                        UIImage *gi = I27TBTabImageFromImageView((UIImageView *)giv, selected);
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
                    UIImage *cached = objc_getAssociatedObject(dobj, &I27TBCustomDataImgCacheKey);
                    if (!cached) {
                        cached = [UIImage imageWithData:(NSData *)dobj scale:UIScreen.mainScreen.scale];
                        if (cached) objc_setAssociatedObject(dobj, &I27TBCustomDataImgCacheKey, cached, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    if (I27TBSystemTabImageIsVisible(cached)) return cached;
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
            UIImage *img = I27TBTabImageFromImageView((UIImageView *)obj, selected);
            if (img) return img;
        } else if ([obj isKindOfClass:UIButton.class]) {
            UIImage *img = I27TBTabImageFromButton((UIButton *)obj, selected);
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
        if ([obj isKindOfClass:UIImage.class] && I27TBSystemTabImageIsVisible((UIImage *)obj)) {
            UIImage *img = (UIImage *)obj;
            if (img.size.width <= 128.0 && img.size.height <= 128.0) return img;
        }
    }
    return nil;
}

UIImage * _Nullable I27TBSystemTabCustomIconForState(UIView *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected) {
    if (!bar || !control) return nil;
    CGFloat scale = bar.traitCollection.displayScale;
    if (!isfinite(scale) || scale <= 0.0) scale = bar.window.screen.scale ?: UIScreen.mainScreen.scale;
    CGFloat slotW = MAX(control.bounds.size.width, 64.0);
    NSInteger profile = I27TBCustomHostProfile();
    BOOL forceTemplate = (profile == I27TBCustomAppX || profile == I27TBCustomAppTikTok);

    // 0. X (Twitter) T1TabView / XNavigation: avoid unread dot / solid-circle subviews.
    if (profile == I27TBCustomAppX) {
        UIImage *xImg = I27TBCustomExtractXTabIcon(control, selected);
        if (xImg) return I27TBCustomApplyImageRenderingMode(xImg, YES);
    }

    // 1. UIButton explicit state images & background images.
    if ([control isKindOfClass:UIButton.class]) {
        UIImage *img = I27TBTabImageFromButton((UIButton *)control, selected);
        if (img) {
            UIImage *styled = I27TBCustomApplyImageRenderingMode(img, forceTemplate);
            UIImage *alt = selected ? I27TBTabImageFromButton((UIButton *)control, NO) : nil;
            UIImage *san = I27TBSystemTabSanitizeIconImage(bar, control, styled, alt, index, count, selected);
            if (san) return san;
        }
    }

    // 1b. Binary-verified vendor icon properties (China Telecom ESTabbarButton/GifBtn,
    // Meituan PFBGroupBuyTabBarItemView, Hongguo SSTabBarButton, Tongcheng IndexTabControl, PDD).
    UIImage *vendorImg = I27TBCustomExtractVendorIcon(control, selected);
    if (vendorImg) {
        UIImage *styled = I27TBCustomApplyImageRenderingMode(vendorImg, forceTemplate);
        UIImage *alt = selected ? I27TBCustomExtractVendorIcon(control, NO) : nil;
        UIImage *san = I27TBSystemTabSanitizeIconImage(bar, control, styled, alt, index, count, selected);
        if (san) return san;
    }

    // 2. Direct UIImageView / UIButton / AnimatedImage / CALayer.contents inside slot.
    UIImage *direct = I27TBTabExtractImageFromSubtree(control, slotW, scale, NO);
    if (I27TBSystemTabImageIsVisible(direct)) {
        UIImage *styled = I27TBCustomApplyImageRenderingMode(direct, forceTemplate);
        UIImage *san = I27TBSystemTabSanitizeIconImage(bar, control, styled, nil, index, count, selected);
        if (san) return san;
    }

    // 3. Icon-font UILabel (e.g. Taobao omni.ttf, Meituan RooIconFont, Soda Music iconfont.ttf).
    NSMutableArray<UIView *> *q = [control.subviews mutableCopy];
    for (NSUInteger i = 0; i < q.count && i < 48; ++i) {
        UIView *v = q[i];
        if (v.hidden || v.alpha <= 0.01) continue;
        if ([v isKindOfClass:UILabel.class]) {
            UIImage *glyph = I27TBCustomRenderGlyphLabel((UILabel *)v, scale);
            if (glyph) return glyph;
        }
        if (q.count + v.subviews.count <= 48) [q addObjectsFromArray:v.subviews];
    }

    // 4. Snapshot vector/Lottie/PAG/GIF/custom icon subview cleanly (excluding text labels & badges).
    UIImage *snapped = I27TBSystemTabBarIconForTab(bar, control, index, count);
    if (I27TBSystemTabImageIsVisible(snapped)) {
        UIImage *clean = I27TBSystemTabSanitizeIconImage(bar, control, snapped, nil, index, count, selected);
        if (clean) return I27TBCustomApplyImageRenderingMode(clean, forceTemplate);
    }

    // 5. Fallback to owning UITabBar.items[index] if the custom slot uses SwiftUI/Metal drawing.
    if ([bar isKindOfClass:UITabBar.class] && index >= 0) {
        UITabBar *tb = (UITabBar *)bar;
        if ((NSUInteger)index < tb.items.count) {
            UITabBarItem *item = tb.items[(NSUInteger)index];
            UIImage *itemImg = selected
                ? (item.selectedImage ?: item.image)
                : (item.image ?: item.selectedImage);
            if (I27TBSystemTabImageIsVisible(itemImg)) {
                UIImage *clean = I27TBSystemTabSanitizeIconImage(bar, control, itemImg, item.image, index, count, selected);
                if (clean) return I27TBCustomApplyImageRenderingMode(clean, forceTemplate);
            }
        }
    }
    return nil;
}

static NSString *I27TBCustomCleanA11yTitle(NSString *raw) {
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

static UILabel *I27TBCustomPrimaryTitleLabel(UIView *control, NSString *badgeValue) {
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
            BOOL curCJK = I27TBTabStringHasCJK(t);
            BOOL bestCJK = best ? I27TBTabStringHasCJK(best.text.length > 0 ? best.text : best.attributedText.string) : NO;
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

static NSString *I27TBCustomButtonTitle(UIView *control, NSString *badgeValue) {
    if (!control) return nil;
    NSInteger profile = I27TBCustomHostProfile();
    if (profile == I27TBCustomAppX || profile == I27TBCustomAppSodaMusic) return nil;
    UILabel *lbl = I27TBCustomPrimaryTitleLabel(control, badgeValue);
    NSString *lblRaw = lbl ? (lbl.text.length > 0 ? lbl.text : lbl.attributedText.string) : nil;
    NSString *lblTrim = [lblRaw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (lblTrim.length > 0) return lblTrim;
    if ([control isKindOfClass:UIButton.class]) {
        NSString *bt = [((UIButton *)control).currentTitle stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (bt.length > 0 && bt.length <= 10 && ![bt isEqualToString:badgeValue]) return bt;
    }
    NSString *a11y = I27TBCustomCleanA11yTitle(control.accessibilityLabel);
    if (a11y.length > 0 && ![a11y isEqualToString:badgeValue]) return a11y;
    // Scan visible descendants' accessibilityLabel (covers SwiftUI hosting views like Soda Music tab 0).
    NSMutableArray<UIView *> *aq = [control.subviews mutableCopy];
    NSString *asciiA11y = nil;
    for (NSUInteger i = 0; i < aq.count && i < 32; ++i) {
        UIView *sub = aq[i];
        if (sub.hidden || sub.alpha <= 0.01) continue;
        NSString *sa = I27TBCustomCleanA11yTitle(sub.accessibilityLabel);
        if (sa.length > 0 && ![sa isEqualToString:badgeValue]) {
            if (I27TBTabStringHasCJK(sa)) return sa;
            if (!asciiA11y) asciiA11y = sa;
        }
        if (aq.count + sub.subviews.count <= 32) [aq addObjectsFromArray:sub.subviews];
    }
    return asciiA11y;
}

static NSArray<NSString *> *I27TBCustomCollectSlotLabels(UIView *control, UITabBarItem * _Nullable item) {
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
            if (!I27TBTabLabelIsIconGlyph(lbl)) {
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

BOOL I27TBSystemTabShouldHideSlot(UIView *bar, UIView *control, UITabBarItem * _Nullable item, NSInteger index) {
    (void)bar;
    (void)index;
    NSInteger profile = I27TBCustomHostProfile();
    if (!control) return NO;
    uint32_t mask = I27TBHiddenTabMask();
    switch (profile) {
        case I27TBCustomAppPinduoduo: mask &= (I27TBHideBitPDDVideo); break;
        case I27TBCustomAppTaobao: mask &= (I27TBHideBitTaobaoVideo); break;
        case I27TBCustomAppJD: mask &= (I27TBHideBitJDGuang); break;
        case I27TBCustomAppMeituan: mask &= (I27TBHideBitMeituanVideo | I27TBHideBitMeituanXiaotuan); break;
        case I27TBCustomAppChinaTelecom: mask &= (I27TBHideBitCTXingboke); break;
        case I27TBCustomAppSodaMusic: mask &= (I27TBHideBitSodaDouyin); break;
        case I27TBCustomAppX: mask &= (I27TBHideBitXGrok); break;
        case I27TBCustomAppTencentVideo: mask &= (I27TBHideBitTencentShort | I27TBHideBitTencentShop); break;
        case I27TBCustomAppHongguo: mask &= (I27TBHideBitHongguoMall); break;
        case I27TBCustomAppTongcheng: mask &= (I27TBHideBitTongchengWelfare); break;
        default: return NO;
    }
    if (!mask) return NO;

    const char *cname = class_getName(object_getClass(control));
    if (profile == I27TBCustomAppMeituan) {
        // Prefer the user-facing label, not the message in a promo badge.
        UILabel *label = I27TBCustomPrimaryTitleLabel(control, nil);
        NSString *title = item.title.length ? item.title : (label.text.length ? label.text : label.attributedText.string);
        title = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
        if (title.length) {
            if ([@[@"视频", @"短视频", @"video", @"shortvideo", @"ugcvideo"] containsObject:title])
                return (mask & I27TBHideBitMeituanVideo) != 0;
            if ([@[@"小团", @"ai团", @"aituan", @"xiaotuan"] containsObject:title])
                return (mask & I27TBHideBitMeituanXiaotuan) != 0;
            if (I27TBTabStringHasCJK(title)) return NO;
        }
    }
    NSArray<NSString *> *labels = I27TBCustomCollectSlotLabels(control, item);

    switch (profile) {
        case I27TBCustomAppPinduoduo:
            for (NSString *s in labels) {
                if ([s containsString:@"多多视频"] || [s isEqualToString:@"视频"]) return YES;
            }
            return NO;
        case I27TBCustomAppTaobao:
            for (NSString *s in labels) {
                if ([s isEqualToString:@"视频"] || [s isEqualToString:@"短视频"] ||
                    [s containsString:@"淘视频"] || [s containsString:@"逛逛"]) return YES;
            }
            return NO;
        case I27TBCustomAppJD:
            for (NSString *s in labels) {
                if ([s isEqualToString:@"逛"] || [s isEqualToString:@"逛逛"] ||
                    [s containsString:@"逛逛"]) return YES;
            }
            return NO;
        case I27TBCustomAppMeituan:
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
        case I27TBCustomAppChinaTelecom:
            for (NSString *s in labels) {
                if ([s containsString:@"星播客"]) return YES;
            }
            return NO;
        case I27TBCustomAppSodaMusic:
            for (NSString *s in labels) {
                NSString *sl = s.lowercaseString;
                if ([s containsString:@"听抖音"] || [sl containsString:@"tingdouyin"] ||
                    [sl containsString:@"listen_douyin"] || [sl isEqualToString:@"douyin"]) {
                    return YES;
                }
            }
            return NO;
        case I27TBCustomAppX:
            if (cname && strcasestr(cname, "Grok") != NULL) return YES;
            for (NSString *s in labels) {
                if ([s.lowercaseString containsString:@"grok"]) return YES;
            }
            return NO;
        case I27TBCustomAppTencentVideo:
            for (NSString *s in labels) {
                NSString *sl = s.lowercaseString;
                if ((mask & I27TBHideBitTencentShort) &&
                    ([s containsString:@"短剧"] || [@[@"duanju", @"short_video", @"shortvideo", @"short"] containsObject:sl])) return YES;
                if ((mask & I27TBHideBitTencentShop) &&
                    ([s containsString:@"购物"] || [@[@"shopping", @"shop", @"mall"] containsObject:sl])) return YES;
            }
            return NO;
        case I27TBCustomAppHongguo:
            for (NSString *s in labels) {
                NSString *sl = s.lowercaseString;
                if ([s containsString:@"商城"] || [sl isEqualToString:@"mall"] ||
                    [sl isEqualToString:@"shop"] || [sl isEqualToString:@"shopping"]) {
                    return YES;
                }
            }
            return NO;
        case I27TBCustomAppTongcheng:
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

static NSString *I27TBExtractBadgeTextFromView(UIView *badgeView) {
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

static NSString *I27TBWeChatBadgeValueInBar(UIView *bar, UIView *control) {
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
                NSString *txt = I27TBExtractBadgeTextFromView(v);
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

static BOOL I27TBWeChatBadgeUpdateQueued = NO;
static void (*I27TBOrigWeChatBadgeLayout)(UIView *, SEL);
static void (*I27TBOrigWeChatBadgeWindow)(UIView *, SEL);
static void (*I27TBOrigWeChatBadgeSetHidden)(UIView *, SEL, BOOL);
static void (*I27TBOrigWeChatBadgeSetAlpha)(UIView *, SEL, CGFloat);

static void I27TBWeChatNotifyBarForBadgeView(UIView *badgeView) {
    if (!badgeView || !pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing()) return;
    UIView *cur = badgeView.superview;
    UITabBar *tabBar = nil;
    for (int depth = 0; cur && depth < 10; ++depth, cur = cur.superview) {
        if ([cur isKindOfClass:UITabBar.class]) {
            tabBar = (UITabBar *)cur;
            break;
        }
    }
    if (!tabBar || ![I27TBSystemTabsBridge usesOverlay:tabBar]) return;
    if (I27TBWeChatBadgeUpdateQueued) return;
    I27TBWeChatBadgeUpdateQueued = YES;
    __weak UITabBar *weakBar = tabBar;
    dispatch_async(dispatch_get_main_queue(), ^{
        I27TBWeChatBadgeUpdateQueued = NO;
        UITabBar *strongBar = weakBar;
        if (strongBar && I27TBIsEnabled() && !I27TBSystemTabIsCapturing()) {
            [I27TBSystemTabsBridge update:strongBar];
        }
    });
}

static void I27TBWeChatBadgeLayout(UIView *badge, SEL cmd) {
    if (I27TBOrigWeChatBadgeLayout) I27TBOrigWeChatBadgeLayout(badge, cmd);
    I27TBWeChatNotifyBarForBadgeView(badge);
}

static void I27TBWeChatBadgeDidMoveToWindow(UIView *badge, SEL cmd) {
    if (I27TBOrigWeChatBadgeWindow) I27TBOrigWeChatBadgeWindow(badge, cmd);
    I27TBWeChatNotifyBarForBadgeView(badge);
}

static void I27TBWeChatBadgeSetHidden(UIView *badge, SEL cmd, BOOL hidden) {
    BOOL changed = (badge.hidden != hidden);
    if (I27TBOrigWeChatBadgeSetHidden) I27TBOrigWeChatBadgeSetHidden(badge, cmd, hidden);
    if (changed) I27TBWeChatNotifyBarForBadgeView(badge);
}

static void I27TBWeChatBadgeSetAlpha(UIView *badge, SEL cmd, CGFloat alpha) {
    BOOL changed = (fabs(badge.alpha - alpha) > 0.01);
    if (I27TBOrigWeChatBadgeSetAlpha) I27TBOrigWeChatBadgeSetAlpha(badge, cmd, alpha);
    if (changed) I27TBWeChatNotifyBarForBadgeView(badge);
}

static void (*I27TBOrigThemeBadgeLayout)(UIView *, SEL);
static void (*I27TBOrigThemeBadgeWindow)(UIView *, SEL);
static void (*I27TBOrigThemeBadgeSetHidden)(UIView *, SEL, BOOL);
static void (*I27TBOrigThemeBadgeSetAlpha)(UIView *, SEL, CGFloat);

static void I27TBThemeBadgeLayout(UIView *badge, SEL cmd) {
    if (I27TBOrigThemeBadgeLayout) I27TBOrigThemeBadgeLayout(badge, cmd);
    I27TBWeChatNotifyBarForBadgeView(badge);
}

static void I27TBThemeBadgeDidMoveToWindow(UIView *badge, SEL cmd) {
    if (I27TBOrigThemeBadgeWindow) I27TBOrigThemeBadgeWindow(badge, cmd);
    I27TBWeChatNotifyBarForBadgeView(badge);
}

static void I27TBThemeBadgeSetHidden(UIView *badge, SEL cmd, BOOL hidden) {
    BOOL changed = (badge.hidden != hidden);
    if (I27TBOrigThemeBadgeSetHidden) I27TBOrigThemeBadgeSetHidden(badge, cmd, hidden);
    if (changed) I27TBWeChatNotifyBarForBadgeView(badge);
}

static void I27TBThemeBadgeSetAlpha(UIView *badge, SEL cmd, CGFloat alpha) {
    BOOL changed = (fabs(badge.alpha - alpha) > 0.01);
    if (I27TBOrigThemeBadgeSetAlpha) I27TBOrigThemeBadgeSetAlpha(badge, cmd, alpha);
    if (changed) I27TBWeChatNotifyBarForBadgeView(badge);
}

static void I27TBProbeWeChatTabBarOnce(void) {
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

typedef id (*I27TBWeSVGCatalogPreferIMP)(id, SEL, id, BOOL);
static I27TBWeSVGCatalogPreferIMP gNGOrigWeSVGAvail = NULL;
static I27TBWeSVGCatalogPreferIMP gNGOrigWeSVGCand = NULL;
static I27TBWeSVGCatalogPreferIMP gNGOrigWeSVGExp = NULL;
static I27TBWeSVGCatalogPreferIMP gNGOrigWeSVGRes = NULL;

static id I27TBWeSVGCatalogAvailHook(id self, SEL _cmd, id image, BOOL preferRedesign) {
    (void)preferRedesign;
    return gNGOrigWeSVGAvail ? gNGOrigWeSVGAvail(self, _cmd, image, YES) : nil;
}
static id I27TBWeSVGCatalogCandHook(id self, SEL _cmd, id image, BOOL preferRedesign) {
    (void)preferRedesign;
    return gNGOrigWeSVGCand ? gNGOrigWeSVGCand(self, _cmd, image, YES) : nil;
}
static id I27TBWeSVGCatalogExpHook(id self, SEL _cmd, id image, BOOL preferRedesign) {
    (void)preferRedesign;
    return gNGOrigWeSVGExp ? gNGOrigWeSVGExp(self, _cmd, image, YES) : nil;
}
static id I27TBWeSVGCatalogResHook(id self, SEL _cmd, id image, BOOL preferRedesign) {
    (void)preferRedesign;
    return gNGOrigWeSVGRes ? gNGOrigWeSVGRes(self, _cmd, image, YES) : nil;
}

static void I27TBInstallWeChatRedesignIconHooks(void) {
    static BOOL installed = NO;
    if (installed) return;
    NSString *bid = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if (![bid isEqualToString:@"com.tencent.xin"] && !objc_getClass("MMTabBar")) return;
    Class catalogCls = objc_getClass("WeSVGImageCatalog");
    if (!catalogCls) return;
    installed = YES;
    struct { const char *name; IMP hook; I27TBWeSVGCatalogPreferIMP *orig; } entries[] = {
        { "availableVariantsForImage:preferRedesign:", (IMP)I27TBWeSVGCatalogAvailHook, &gNGOrigWeSVGAvail },
        { "candidateNamesForImage:preferRedesign:",    (IMP)I27TBWeSVGCatalogCandHook,  &gNGOrigWeSVGCand  },
        { "expectedNameForImage:preferRedesign:",      (IMP)I27TBWeSVGCatalogExpHook,   &gNGOrigWeSVGExp   },
        { "resolvedNameForImage:preferRedesign:",      (IMP)I27TBWeSVGCatalogResHook,   &gNGOrigWeSVGRes   },
    };
    for (size_t i = 0; i < sizeof(entries) / sizeof(entries[0]); ++i) {
        SEL sel = sel_registerName(entries[i].name);
        Method m = class_getClassMethod(catalogCls, sel);
        if (!m) continue;
        IMP prev = method_setImplementation(m, entries[i].hook);
        if (prev && prev != entries[i].hook) {
            *(entries[i].orig) = (I27TBWeSVGCatalogPreferIMP)prev;
        }
    }
}

static void I27TBInstallWeChatBadgeHooks(void) {
    I27TBInstallWeChatRedesignIconHooks();
    I27TBProbeWeChatTabBarOnce();
    static BOOL installed = NO;
    if (installed) return;
    Class cls = objc_getClass("MMBadgeView");
    Class tbCls = (cls || objc_getClass("MMTabBar")) ? objc_getClass("ThemeBadgeView") : Nil;
    if (!cls && !tbCls) return;
    installed = YES;
    if (cls) {
        I27TBInstall(cls, @selector(layoutSubviews), (IMP)I27TBWeChatBadgeLayout, (IMP *)&I27TBOrigWeChatBadgeLayout, 2);
        I27TBInstall(cls, @selector(didMoveToWindow), (IMP)I27TBWeChatBadgeDidMoveToWindow, (IMP *)&I27TBOrigWeChatBadgeWindow, 2);
        I27TBInstallArg(cls, @selector(setHidden:), (IMP)I27TBWeChatBadgeSetHidden, (IMP *)&I27TBOrigWeChatBadgeSetHidden, @encode(BOOL));
        I27TBInstallArg(cls, @selector(setAlpha:), (IMP)I27TBWeChatBadgeSetAlpha, (IMP *)&I27TBOrigWeChatBadgeSetAlpha, @encode(CGFloat));
    }
    if (tbCls) {
        I27TBInstall(tbCls, @selector(layoutSubviews), (IMP)I27TBThemeBadgeLayout, (IMP *)&I27TBOrigThemeBadgeLayout, 2);
        I27TBInstall(tbCls, @selector(didMoveToWindow), (IMP)I27TBThemeBadgeDidMoveToWindow, (IMP *)&I27TBOrigThemeBadgeWindow, 2);
        I27TBInstallArg(tbCls, @selector(setHidden:), (IMP)I27TBThemeBadgeSetHidden, (IMP *)&I27TBOrigThemeBadgeSetHidden, @encode(BOOL));
        I27TBInstallArg(tbCls, @selector(setAlpha:), (IMP)I27TBThemeBadgeSetAlpha, (IMP *)&I27TBOrigThemeBadgeSetAlpha, @encode(CGFloat));
    }
}

static NSString *I27TBCustomBadgeValue(UIView *control) {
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
            NSString *txt = I27TBExtractBadgeTextFromView(v);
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

static BOOL I27TBCustomViewHasSelectedFlag(UIView *view) {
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

static NSInteger I27TBCustomSelectedIndex(UIView *bar, NSArray<UIView *> *controls) {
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
            if (I27TBCustomHostProfile() == I27TBCustomAppTikTok) {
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
                    NSInteger vIdx = I27TBDouyinButtonValidIndex(controls[ci]);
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
        if (I27TBCustomViewHasSelectedFlag(controls[i])) {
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
            UILabel *lbl = I27TBCustomPrimaryTitleLabel(controls[i], nil);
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
    NSNumber *cached = objc_getAssociatedObject(bar, &I27TBCustomLastIndexKey);
    if (cached && cached.integerValue >= 0 && (NSUInteger)cached.integerValue < n) {
        return cached.integerValue;
    }
    return 0;
}

static NSInteger I27TBCustomBarVisualIsDark(UIView *bar, NSArray<UIView *> *controls) {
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
        UILabel *lbl = I27TBCustomPrimaryTitleLabel(c, nil);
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
        if (I27TBColorLuminance([col resolvedColorWithTraitCollection:tc], &luma)) {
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

static UIUserInterfaceStyle I27TBCustomEffectiveStyle(UIView *bar, UIUserInterfaceStyle baseStyle) {
    if (!bar) return baseStyle;
    NSArray<UIView *> *controls = I27TBCustomTabControls(bar);
    NSInteger profile = I27TBCustomHostProfile();
    if (profile == I27TBCustomAppTikTok) {
        // Check TikTok active section BEFORE NGCustomBarVisualIsDark because TTKTabBar often keeps
        // a dark underlying chrome/trait override even on light Inbox (收件箱) and Profile (主页) pages.
        NSInteger selIdx = controls.count ? I27TBCustomSelectedIndex(bar, controls) : 0;
        BOOL isLightSection = NO;
        if (selIdx >= 0 && (NSUInteger)selIdx < controls.count) {
            NSString *t = I27TBCustomButtonTitle(controls[(NSUInteger)selIdx], nil);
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
    NSInteger visDark = I27TBCustomBarVisualIsDark(bar, controls);
    if (visDark == 1) return UIUserInterfaceStyleDark;
    if (visDark == 0) return UIUserInterfaceStyleLight;
    if (baseStyle != UIUserInterfaceStyleUnspecified) return baseStyle;
    UIUserInterfaceStyle ts = bar.traitCollection.userInterfaceStyle;
    if (ts != UIUserInterfaceStyleUnspecified) return ts;
    if (profile == I27TBCustomAppSodaMusic) {
        return UIUserInterfaceStyleDark;
    }
    return UIUserInterfaceStyleLight;
}

static UIColor *I27TBCustomPreferredSelectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle, UIView *selectedControl) {
    BOOL isDark = (effectiveStyle == UIUserInterfaceStyleDark) ||
        (effectiveStyle == UIUserInterfaceStyleUnspecified && bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    UITraitCollection *traits = [UITraitCollection traitCollectionWithUserInterfaceStyle:
        (isDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight)];
    if (I27TBCustomHostProfile() == I27TBCustomAppX || I27TBCustomHostProfile() == I27TBCustomAppTikTok) {
        return isDark ? UIColor.whiteColor : UIColor.blackColor;
    }
    if (selectedControl) {
        UILabel *lbl = I27TBCustomPrimaryTitleLabel(selectedControl, nil);
        CGFloat chroma = 0, luma = 0;
        if (lbl.textColor && I27TBColorRelativeLuminance(lbl.textColor, traits, &chroma, &luma)) {
            BOOL ok = isDark ? ((chroma > 0.18 && luma >= 0.14) || luma >= 0.45) : (luma <= 0.78);
            if (ok) return [lbl.textColor resolvedColorWithTraitCollection:traits];
        }
    }
    return isDark ? UIColor.whiteColor : (bar.tintColor ?: UIColor.systemBlueColor);
}

static UIColor *I27TBCustomPreferredUnselectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle) {
    BOOL isDark = (effectiveStyle == UIUserInterfaceStyleDark) ||
        (effectiveStyle == UIUserInterfaceStyleUnspecified && bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    if (isDark) {
        return [UIColor colorWithWhite:1.0 alpha:0.62];
    }
    return [UIColor colorWithWhite:0.0 alpha:0.56];
}

void I27TBSystemTabStyleCustomGlass(UIView *glass, UIView *bar, BOOL dark) {
    if (!glass || !I27TBSystemTabIsCustomTargetHost()) return;
    (void)bar;
    // Reuse the verified 0.3.46 clear dark glass purifier so dark pages (TikTok, Hongguo,
    // Soda Music, X dark, Taobao/PDD video tabs) stay crystal-clear instead of muddy gray,
    // and light pages automatically restore crisp system light liquid glass.
    I27TBSystemTabStyleDouyinGlass(glass, dark);
}

void I27TBSystemTabAttachCustomGestures(UIView *glass, UIView *bar) {
    (void)bar;
    if (!glass || !I27TBSystemTabIsCustomTargetHost()) return;
    I27TBDouyinWrapGlassGestures(glass);
}

static BOOL I27TBCustomActivateControl(UIView *bar, UIView *control, NSInteger index) {
    if (!bar || !control || !control.window) return NO;
    BOOL fired = NO;
    NSInteger profile = I27TBCustomHostProfile();

    // 0a. TikTok TTKTabBarButton: drive native onTouchUpInside:, singleTapGesture targets, and updateSelectedButtonType:.
    if (profile == I27TBCustomAppTikTok) {
        NSArray<UIView *> *curControls = (index >= 0) ? I27TBCustomTabControls(bar) : nil;
        NSInteger prevSel = (curControls && index >= 0) ? I27TBCustomSelectedIndex(bar, curControls) : -1;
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
        BOOL needMore = !fired || (index >= 0 && curControls && index != prevSel && I27TBCustomSelectedIndex(bar, curControls) != index);
        if (needMore && I27TBInvokeTapGestureTargets(control)) {
            fired = YES;
        }
        needMore = !fired || (index >= 0 && curControls && index != prevSel && I27TBCustomSelectedIndex(bar, curControls) != index);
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
    if (!fired && profile == I27TBCustomAppPinduoduo && index >= 0) {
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
    if (!fired && profile == I27TBCustomAppMeituan) {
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
    if (!fired && profile == I27TBCustomAppJD && index >= 0) {
        if ([control isKindOfClass:UIControl.class]) {
            UIControl *button = (UIControl *)control;
            if (!button.enabled) return NO;
            UIControlEvents ev = I27TBActivationEvent(button);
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
    if (!fired && profile == I27TBCustomAppHongguo) {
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
        UIControlEvents ev = I27TBActivationEvent(ctrl);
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
                UIControlEvents ev = I27TBActivationEvent(ctrl);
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
        if (I27TBInvokeTapGestureTargets(control)) {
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
        UIControlEvents ev = I27TBDouyinActivationEvents(ctrl);
        if (ev) {
            [ctrl sendActionsForControlEvents:ev];
            fired = YES;
        }
    }

    if (fired) {
        if (index >= 0) {
            objc_setAssociatedObject(bar, &I27TBCustomLastIndexKey, @(index), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        I27TBCustomScheduleBarUpdate(bar);
        return YES;
    }
    I27TBSystemTabNote(@"custom-tab-no-action", bar);
    return NO;
}

static BOOL I27TBCustomUpdateQueued;

static void I27TBCustomScheduleBarUpdate(UIView *bar) {
    if (!bar || !pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing()) return;
    if (I27TBCustomUpdateQueued) return;
    I27TBCustomUpdateQueued = YES;
    __weak UIView *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        I27TBCustomUpdateQueued = NO;
        UIView *strongBar = weakBar;
        if (strongBar && I27TBIsEnabled() && !I27TBSystemTabIsCapturing()) {
            [I27TBSystemTabsBridge update:strongBar];
        }
    });
}

#define I27TB_MAX_CUSTOM_HOOK_ENTRIES 96
typedef struct {
    Class cls;
    SEL sel;
    IMP orig;
} I27TBCustomHookEntry;
static I27TBCustomHookEntry I27TBCustomHooks[I27TB_MAX_CUSTOM_HOOK_ENTRIES];
static NSUInteger I27TBCustomHookCount;
static Class I27TBCustomHookedClasses[8];
static NSUInteger I27TBCustomHookedClassCount;

static IMP I27TBCustomFindOrigIMP(Class cls, SEL sel) {
    for (Class cur = cls; cur && cur != NSObject.class; cur = class_getSuperclass(cur)) {
        for (NSUInteger i = 0; i < I27TBCustomHookCount; ++i) {
            if (I27TBCustomHooks[i].cls == cur && I27TBCustomHooks[i].sel == sel) {
                return I27TBCustomHooks[i].orig;
            }
        }
    }
    return NULL;
}

static void I27TBCustomBarLayout(UIView *bar, SEL cmd) {
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL))orig)(bar, cmd);
    if (I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar)) {
        I27TBSystemTabRegisterCustomBar(bar);
        [I27TBSystemTabsBridge update:bar];
    }
}

static void I27TBCustomBarDidMoveToWindow(UIView *bar, SEL cmd) {
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL))orig)(bar, cmd);
    if (I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar)) {
        if (!bar.window) [I27TBSystemTabsBridge suspend:bar];
        else {
            I27TBSystemTabRegisterCustomBar(bar);
            [I27TBSystemTabsBridge update:bar];
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) [I27TBSystemTabsBridge wakePresentation:bar];
        }
    }
}

static void I27TBCustomBarDidMoveToSuperview(UIView *bar, SEL cmd) {
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL))orig)(bar, cmd);
    if (I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar)) {
        if (!bar.superview || !bar.window) [I27TBSystemTabsBridge suspend:bar];
        else {
            I27TBSystemTabRegisterCustomBar(bar);
            [I27TBSystemTabsBridge update:bar];
            if ([I27TBSystemTabsBridge hasPresentedOverlay:bar]) [I27TBSystemTabsBridge wakePresentation:bar];
        }
    }
}

static void I27TBCustomBarSetHidden(UIView *bar, SEL cmd, BOOL hidden) {
    BOOL changed = (bar.hidden != hidden);
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, BOOL))orig)(bar, cmd, hidden);
    if (changed && I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        [I27TBSystemTabsBridge wakePresentation:bar];
        I27TBCustomScheduleBarUpdate(bar);
    }
}

static void I27TBCustomBarSetAlpha(UIView *bar, SEL cmd, CGFloat alpha) {
    BOOL changed = (fabs(bar.alpha - alpha) > 0.005);
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGFloat))orig)(bar, cmd, alpha);
    if (changed && I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        [I27TBSystemTabsBridge wakePresentation:bar];
    }
}

static void I27TBCustomBarSetFrame(UIView *bar, SEL cmd, CGRect frame) {
    CGRect before = bar.frame;
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGRect))orig)(bar, cmd, frame);
    if (!CGRectEqualToRect(before, bar.frame) && I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        [I27TBSystemTabsBridge wakePresentation:bar];
    }
}

static void I27TBCustomBarSetBounds(UIView *bar, SEL cmd, CGRect bounds) {
    CGRect before = bar.bounds;
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGRect))orig)(bar, cmd, bounds);
    if (!CGRectEqualToRect(before, bar.bounds) && I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        [I27TBSystemTabsBridge wakePresentation:bar];
    }
}

static void I27TBCustomBarSetCenter(UIView *bar, SEL cmd, CGPoint center) {
    CGPoint before = bar.center;
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGPoint))orig)(bar, cmd, center);
    if (!CGPointEqualToPoint(before, bar.center) && I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        [I27TBSystemTabsBridge wakePresentation:bar];
    }
}

static void I27TBCustomBarSetTransform(UIView *bar, SEL cmd, CGAffineTransform transform) {
    CGAffineTransform before = bar.transform;
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, CGAffineTransform))orig)(bar, cmd, transform);
    if (!CGAffineTransformEqualToTransform(before, bar.transform) && I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar) && [I27TBSystemTabsBridge hasPresentedOverlay:bar]) {
        [I27TBSystemTabsBridge wakePresentation:bar];
    }
}

static void I27TBCustomBarTraitChanged(UIView *bar, SEL cmd, UITraitCollection *prev) {
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    if (orig) ((void (*)(UIView *, SEL, UITraitCollection *))orig)(bar, cmd, prev);
    if (!pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing()) return;
    if (I27TBIsBaseBar(bar) && I27TBSystemTabIsCustomBar(bar)) {
        BOOL appearanceChanged = NO;
        if (@available(iOS 13.0, *)) {
            appearanceChanged = [bar.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:prev];
        } else {
            appearanceChanged = (bar.traitCollection.userInterfaceStyle != prev.userInterfaceStyle);
        }
        if (appearanceChanged) {
            [I27TBSystemTabsBridge update:bar];
        } else {
            I27TBCustomScheduleBarUpdate(bar);
        }
    }
}

static UIView *I27TBCustomBarHit(UIView *bar, SEL cmd, CGPoint pt, UIEvent *event) {
    if (pthread_main_np() && I27TBIsEnabled() && !I27TBSystemTabIsCapturing() &&
        I27TBSystemTabIsCustomBar(bar) && [I27TBSystemTabsBridge usesOverlay:bar]) {
        if (I27TBSystemTabUsesChildMasking(bar)) {
            IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
            UIView *origHit = orig ? ((UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))orig)(bar, cmd, pt, event) : nil;
            if (origHit && I27TBCustomHitIsPreservedAccessory(origHit, bar)) {
                return origHit;
            }
        }
        if (!bar.hidden && bar.alpha > 0.01 && bar.userInteractionEnabled &&
            !I27TBSystemTabSecondaryHidden(bar) &&
            CGRectContainsPoint(CGRectInset(bar.bounds, -4.0, -16.0), pt)) {
            UIView *searchOverlay = [I27TBSystemTabsBridge searchOverlayForHitTest:bar];
            if (searchOverlay && searchOverlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:searchOverlay];
                if ([searchOverlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [searchOverlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
            UIView *overlay = [I27TBSystemTabsBridge overlayForHitTest:bar];
            if (overlay && overlay.window == bar.window) {
                CGPoint mapped = [bar convertPoint:pt toView:overlay];
                if ([overlay pointInside:mapped withEvent:event]) {
                    UIView *hit = [overlay hitTest:mapped withEvent:event];
                    if (hit) return hit;
                }
            }
        }
        if (I27TBSystemTabUsesChildMasking(bar)) {
            IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
            UIView *origHit = orig ? ((UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))orig)(bar, cmd, pt, event) : nil;
            if (origHit && I27TBCustomHitIsPreservedAccessory(origHit, bar)) {
                return origHit;
            }
        }
        return nil;
    }
    IMP orig = I27TBCustomFindOrigIMP(object_getClass(bar), cmd);
    return orig ? ((UIView *(*)(UIView *, SEL, CGPoint, UIEvent *))orig)(bar, cmd, pt, event) : nil;
}

static BOOL I27TBCustomIsBaseUITabBarHookIMP(IMP imp) {
    return imp == (IMP)I27TBHit || imp == (IMP)I27TBLayout || imp == (IMP)I27TBWindow ||
           imp == (IMP)I27TBSuperview || imp == (IMP)I27TBHidden || imp == (IMP)I27TBAlpha ||
           imp == (IMP)I27TBFrame || imp == (IMP)I27TBBounds || imp == (IMP)I27TBCenter ||
           imp == (IMP)I27TBTransform || imp == (IMP)I27TBTabBarTraitCollectionDidChange;
}

static BOOL I27TBCustomIsForbiddenSystemBaseClass(Class cls) {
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

static void I27TBCustomHookConcreteBarClass(Class cls, UIView * _Nullable bar) {
    if (!cls || I27TBCustomIsForbiddenSystemBaseClass(cls)) return;
    const char *cname = class_getName(cls);
    if (cname && strncmp(cname, "NSKVONotifying_", 15) == 0) {
        cls = class_getSuperclass(cls);
        if (!cls || I27TBCustomIsForbiddenSystemBaseClass(cls)) return;
    }
    for (NSUInteger i = 0; i < I27TBCustomHookedClassCount; ++i) {
        Class existing = I27TBCustomHookedClasses[i];
        // Never hook both a superclass and its subclass with the same shared trampoline (prevents infinite super recursion).
        if (existing == cls) return;
        for (Class s = class_getSuperclass(cls); s; s = class_getSuperclass(s)) {
            if (s == existing) return;
        }
        for (Class s = class_getSuperclass(existing); s; s = class_getSuperclass(s)) {
            if (s == cls) return;
        }
    }
    if (I27TBCustomHookedClassCount >= 8) return;
    I27TBCustomHookedClasses[I27TBCustomHookedClassCount++] = cls;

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
        { @selector(layoutSubviews), (IMP)I27TBCustomBarLayout, 2 },
        { @selector(didMoveToWindow), (IMP)I27TBCustomBarDidMoveToWindow, 2 },
        { @selector(didMoveToSuperview), (IMP)I27TBCustomBarDidMoveToSuperview, 2 },
        { @selector(setHidden:), (IMP)I27TBCustomBarSetHidden, 3 },
        { @selector(setAlpha:), (IMP)I27TBCustomBarSetAlpha, 3 },
        { @selector(setFrame:), (IMP)I27TBCustomBarSetFrame, 3 },
        { @selector(setBounds:), (IMP)I27TBCustomBarSetBounds, 3 },
        { @selector(setCenter:), (IMP)I27TBCustomBarSetCenter, 3 },
        { @selector(setTransform:), (IMP)I27TBCustomBarSetTransform, 3 },
        { @selector(traitCollectionDidChange:), (IMP)I27TBCustomBarTraitChanged, 3 },
        { @selector(hitTest:withEvent:), (IMP)I27TBCustomBarHit, 4 },
    };
    for (size_t i = 0; i < sizeof(specs) / sizeof(specs[0]); ++i) {
        if (I27TBCustomHookCount >= I27TB_MAX_CUSTOM_HOOK_ENTRIES) break;
        Method m = class_getInstanceMethod(cls, specs[i].sel);
        if (!m || method_getNumberOfArguments(m) != specs[i].nargs) continue;
        IMP cur = method_getImplementation(m);
        if (!cur || cur == specs[i].repl) continue;
        if (isUITabBarSub && I27TBCustomIsBaseUITabBarHookIMP(cur)) continue;
        IMP orig = cur;
        if (!class_addMethod(cls, specs[i].sel, specs[i].repl, method_getTypeEncoding(m))) {
            orig = method_setImplementation(m, specs[i].repl);
        }
        I27TBCustomHooks[I27TBCustomHookCount].cls = cls;
        I27TBCustomHooks[I27TBCustomHookCount].sel = specs[i].sel;
        I27TBCustomHooks[I27TBCustomHookCount].orig = orig;
        I27TBCustomHookCount++;
    }
    I27TBEnsureSubclassSnapshotHooks(cls);
    I27TBSystemTabNote([NSString stringWithFormat:@"custom-bar-class-hooked:%s", class_getName(cls)], bar);
}

void I27TBSystemTabEnsureCustomBarHooks(UIView *bar) {
    if (!pthread_main_np() || !bar || !I27TBSystemTabIsCustomTargetHost()) return;
    I27TBCustomHookConcreteBarClass(object_getClass(bar), bar);
}

static void I27TBInstallManagedWindowHitHook(void) {
    static BOOL gDoneWindowHit = NO;
    if (gDoneWindowHit) return;
    gDoneWindowHit = YES;
    // Use pure C objc_getClass to avoid firing +initialize during dyld constructors (fixes Tencent Video deadlock).
    Class winCls = objc_getClass("UIWindow");
    if (!winCls) return;
    Method winHitM = class_getInstanceMethod(winCls, @selector(hitTest:withEvent:));
    if (winHitM && method_getNumberOfArguments(winHitM) == 4 && !I27TBOrigDouyinWindowHit) {
        char ret[8] = {0}, ptEnc[64] = {0}, evEnc[8] = {0};
        method_getReturnType(winHitM, ret, sizeof(ret));
        method_getArgumentType(winHitM, 2, ptEnc, sizeof(ptEnc));
        method_getArgumentType(winHitM, 3, evEnc, sizeof(evEnc));
        if (ret[0] == '@' && strcmp(ptEnc, @encode(CGPoint)) == 0 && evEnc[0] == '@') {
            IMP cur = method_getImplementation(winHitM);
            if (cur && cur != (IMP)I27TBDouyinWindowHit) {
                I27TBOrigDouyinWindowHit = (UIView *(*)(UIWindow *, SEL, CGPoint, UIEvent *))cur;
                if (!class_addMethod(winCls, @selector(hitTest:withEvent:), (IMP)I27TBDouyinWindowHit, method_getTypeEncoding(winHitM))) {
                    I27TBOrigDouyinWindowHit = (UIView *(*)(UIWindow *, SEL, CGPoint, UIEvent *))method_setImplementation(winHitM, (IMP)I27TBDouyinWindowHit);
                }
            }
        }
    }
}

static void (*I27TBOrigCustomVCDidAppear)(UIViewController *, SEL, BOOL);
static CFTimeInterval I27TBCustomLastAppearScan;

static void I27TBCustomVCDidAppear(UIViewController *vc, SEL cmd, BOOL animated) {
    if (I27TBOrigCustomVCDidAppear) I27TBOrigCustomVCDidAppear(vc, cmd, animated);
    if (!pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing()) return;
    UIView *existing = I27TBDouyinActiveBar ?: I27TBCustomActiveBar;
    if (existing && existing.window && [I27TBSystemTabsBridge hasPresentedOverlay:existing]) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (now - I27TBCustomLastAppearScan < 0.35) return;
    I27TBCustomLastAppearScan = now;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!I27TBIsEnabled() || I27TBSystemTabIsCapturing()) return;
        UIView *cur = I27TBDouyinActiveBar ?: I27TBCustomActiveBar;
        if (cur && cur.window && [I27TBSystemTabsBridge hasPresentedOverlay:cur]) return;
        [I27TBSystemTabsBridge refreshVisible];
    });
}

static void I27TBInstallCustomVCDidAppearHook(void) {
    static BOOL gDoneVCDidAppear = NO;
    if (gDoneVCDidAppear) return;
    gDoneVCDidAppear = YES;
    Class vcCls = objc_getClass("UIViewController");
    if (!vcCls) return;
    Method m = class_getInstanceMethod(vcCls, @selector(viewDidAppear:));
    if (m && method_getNumberOfArguments(m) == 3 && !I27TBOrigCustomVCDidAppear) {
        IMP cur = method_getImplementation(m);
        if (cur && cur != (IMP)I27TBCustomVCDidAppear) {
            I27TBOrigCustomVCDidAppear = (void (*)(UIViewController *, SEL, BOOL))cur;
            if (!class_addMethod(vcCls, @selector(viewDidAppear:), (IMP)I27TBCustomVCDidAppear, method_getTypeEncoding(m))) {
                I27TBOrigCustomVCDidAppear = (void (*)(UIViewController *, SEL, BOOL))method_setImplementation(m, (IMP)I27TBCustomVCDidAppear);
            }
        }
    }
}

static void (*I27TBOrigCustomSlotDidMoveToWindow)(UIView *, SEL);
static void (*I27TBOrigCustomSlotLayout)(UIView *, SEL);

static void I27TBCustomSlotDidMoveToWindow(UIView *slot, SEL cmd) {
    I27TBOrigCustomSlotDidMoveToWindow(slot, cmd);
    I27TBCustomTryAttachFromSlot(slot);
}

static void I27TBCustomSlotLayout(UIView *slot, SEL cmd) {
    I27TBOrigCustomSlotLayout(slot, cmd);
    I27TBCustomTryAttachFromSlot(slot);
}

static void I27TBCustomTryAttachFromSlot(UIView *slot) {
    if (!pthread_main_np() || !I27TBIsEnabled() || I27TBSystemTabIsCapturing() || !slot.window) return;
    UIView *existing = I27TBCustomActiveBar;
    if (existing && existing.window == slot.window && [I27TBSystemTabsBridge hasPresentedOverlay:existing]) return;
    // Immediately attach China Telecom's bare UIView tab bar container on frame 0 (eliminates native bar flash).
    static BOOL attaching;
    if (attaching) return;
    UIView *cur = slot.superview;
    for (int hop = 0; cur && cur != slot.window && hop < 5; ++hop) {
        if (![cur isKindOfClass:UIScrollView.class] &&
            !I27TBCustomClassNameBlacklisted(class_getName(object_getClass(cur))) &&
            I27TBCustomViewHasBarGeometry(cur, slot.window) &&
            I27TBCustomTabControls(cur) != nil) {
            objc_setAssociatedObject(cur, &I27TBCustomBarTagKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            I27TBSystemTabRegisterCustomBar(cur);
            attaching = YES;
            [I27TBSystemTabsBridge update:cur];
            attaching = NO;
            return;
        }
        cur = cur.superview;
    }
}

static void I27TBCustomInstallSlotStartup(Class cls) {
    if (!cls || I27TBCustomIsForbiddenSystemBaseClass(cls) || I27TBOrigCustomSlotDidMoveToWindow) return;
    I27TBInstall(cls, @selector(didMoveToWindow), (IMP)I27TBCustomSlotDidMoveToWindow,
              (IMP *)&I27TBOrigCustomSlotDidMoveToWindow, 2);
    if (I27TBCustomHostProfile() == I27TBCustomAppTongcheng) {
        I27TBInstall(cls, @selector(layoutSubviews), (IMP)I27TBCustomSlotLayout,
                  (IMP *)&I27TBOrigCustomSlotLayout, 2);
    }
}

static void I27TBCustomPrehookKnownTargetClasses(void) {
    static BOOL gDonePrehook = NO;
    if (gDonePrehook) return;
    gDonePrehook = YES;
    NSInteger profile = I27TBCustomHostProfile();
    const char *candidates[6] = {NULL};
    if (profile == I27TBCustomAppJD) {
        candidates[0] = "JDTabBar";
        candidates[1] = "JDSystemTabBarView";
        candidates[2] = "JDTabBarFloatingView";
    } else if (profile == I27TBCustomAppMeituan) {
        candidates[0] = "PFBGroupTabBar";
        candidates[1] = "PFBGroupBuyTabBarView";
        candidates[2] = "PFBElderTabBar";
        candidates[3] = "MTTabBar";
    } else if (profile == I27TBCustomAppHongguo) {
        candidates[0] = "SSTabBar";
    } else if (profile == I27TBCustomAppPinduoduo) {
        candidates[0] = "AMNewTabBar";
        candidates[1] = "AMDuoNativeTabBarHost";
    } else if (profile == I27TBCustomAppX) {
        candidates[0] = "_TtC11XNavigation10TabBarView";
        candidates[1] = "TFNCustomTabBar";
    } else if (profile == I27TBCustomAppTongcheng) {
        candidates[0] = "TCTSlideTab";
    }
    for (size_t i = 0; i < 6; ++i) {
        if (!candidates[i]) continue;
        Class c = objc_getClass(candidates[i]);
        if (c) I27TBCustomHookConcreteBarClass(c, nil);
    }
    if (profile == I27TBCustomAppChinaTelecom) {
        I27TBCustomInstallSlotStartup(objc_getClass("ESTabbarButton"));
    } else if (profile == I27TBCustomAppTongcheng) {
        Class concrete = objc_getClass("IndexTabControl_1127");
        I27TBCustomInstallSlotStartup(concrete ?: objc_getClass("IndexTabControl"));
    }
}

static void I27TBInstallCustomTargetHooks(void) {
    static BOOL gDoneCustomTargetHooks = NO;
    if (gDoneCustomTargetHooks || !I27TBSystemTabIsCustomTargetHost()) return;
    gDoneCustomTargetHooks = YES;
    I27TBInstallManagedWindowHitHook();
    I27TBInstallCustomVCDidAppearHook();
    I27TBCustomPrehookKnownTargetClasses();
    I27TBSystemTabNote([NSString stringWithFormat:@"custom-target-hooks:profile=%ld", (long)I27TBCustomHostProfile()], nil);

    // Bounded self-cancelling bootstrap scans covering immediate cold-start & 3-5s splash ads.
    // Stops immediately once the root tab bar is mounted.
    static const double kDelays[] = { 0.05, 0.18, 0.45, 1.0, 1.8, 3.0, 4.5, 6.5, 9.0 };
    for (size_t i = 0; i < sizeof(kDelays) / sizeof(kDelays[0]); ++i) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kDelays[i] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            if (!I27TBIsEnabled() || I27TBSystemTabIsCapturing()) return;
            UIView *existing = I27TBDouyinActiveBar ?: I27TBCustomActiveBar;
            if (existing && [I27TBSystemTabsBridge hasPresentedOverlay:existing]) return;
            [I27TBSystemTabsBridge refreshVisible];
        });
    }
}

static void I27TBInstallAll(void) {
    I27TBSystemTabNote(@"loaded-own-replacement", nil);
    // Pure C objc_getClass avoids triggering +initialize on UIKit classes during dyld load (fixes Tencent Video launch deadlock).
    Class cls = objc_getClass("UITabBar");
    if (!cls) { I27TBSystemTabNote(@"hit-hook-rejected", nil); return; }
    if (!I27TBInstallHit(cls)) { I27TBSystemTabNote(@"hit-hook-rejected", nil); return; }
    I27TBInstall(cls, @selector(layoutSubviews), (IMP)I27TBLayout, (IMP *)&I27TBOrigLayout, 2);
    I27TBInstall(cls, @selector(didMoveToWindow), (IMP)I27TBWindow, (IMP *)&I27TBOrigWindow, 2);
    I27TBInstall(cls, @selector(setSelectedItem:), (IMP)I27TBSelected, (IMP *)&I27TBOrigSelected, 3);
    I27TBInstall(cls, @selector(didMoveToSuperview), (IMP)I27TBSuperview, (IMP *)&I27TBOrigSuperview, 2);
    if (I27TBSystemTabIsQQHost()) {
        I27TBInstallArg(cls, @selector(setFrame:), (IMP)I27TBFrame, (IMP *)&I27TBOrigFrame, @encode(CGRect));
    }
    I27TBInstallArg(cls, @selector(setCenter:), (IMP)I27TBCenter, (IMP *)&I27TBOrigCenter, @encode(CGPoint));
    I27TBInstallArg(cls, @selector(setBounds:), (IMP)I27TBBounds, (IMP *)&I27TBOrigBounds, @encode(CGRect));
    I27TBInstallArg(cls, @selector(setHidden:), (IMP)I27TBHidden, (IMP *)&I27TBOrigHidden, @encode(BOOL));
    I27TBInstallArg(cls, @selector(setAlpha:), (IMP)I27TBAlpha, (IMP *)&I27TBOrigAlpha, @encode(CGFloat));
    I27TBInstallArg(cls, @selector(setTransform:), (IMP)I27TBTransform, (IMP *)&I27TBOrigTransform, @encode(CGAffineTransform));
    I27TBInstallArg(cls, @selector(setUserInteractionEnabled:), (IMP)I27TBUserInteraction, (IMP *)&I27TBOrigUserInteraction, @encode(BOOL));
    I27TBInstall(cls, @selector(traitCollectionDidChange:), (IMP)I27TBTabBarTraitCollectionDidChange, (IMP *)&I27TBOrigTabBarTraitDidChange, 3);
    I27TBInstallSnapshotHooks(cls);
    I27TBInstallLayerHooks();
    I27TBInstallPortalHooks();
    if (I27TBSystemTabIsQQHost()) I27TBInstallQQHooks();
    if (I27TBSystemTabIsDouyinHost()) I27TBInstallDouyinHooks();
    if (I27TBSystemTabIsCustomTargetHost()) I27TBInstallCustomTargetHooks();
    I27TBInstallWeChatBadgeHooks();
    I27TBSystemTabNote(I27TBOrigLayout ? @"own-replacement-hooks-installed" : @"layout-hook-rejected", nil);
}

void I27TBInstallHostHooks(void) {
    if (!NSThread.isMainThread || !I27TBCanInstallHooks()) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        I27TBInstallAll();
    });
}
