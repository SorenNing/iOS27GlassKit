#!/usr/bin/env python3
"""Read-only source/namespace checks, NOT an iOS runtime or Swift typecheck."""
import hashlib
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
FEATURE = HERE.parent
host = (HERE / "Host.m").read_text()
bridge = (HERE / "Bridge.swift").read_text()
integration = (HERE / "TabBarIntegration.m").read_text()
header = (HERE / "TabBarIntegration.h").read_text()
checks = 0


def check(condition, label):
    global checks
    if not condition:
        raise SystemExit("FAIL: " + label)
    checks += 1
    print("PASS: " + label)


manifest = json.loads((FEATURE / "source-manifest.json").read_text())["files"]
actual = {
    str(p.relative_to(FEATURE / "Upstream")): hashlib.sha256(p.read_bytes()).hexdigest()
    for p in (FEATURE / "Upstream").rglob("*") if p.is_file()
}
check(actual == manifest and len(actual) == 61, "61 upstream files match exact SHA-256 manifest")
for name in ["NativeGeometry.h", "TabPresentation.swift"]:
    check((HERE / name).read_bytes() == (FEATURE / "Upstream" / "Sources" / name).read_bytes(),
          name + " remains byte-identical to 0.6.7")
check(sum(p.read_text().count("__attribute__((constructor))") for p in HERE.glob("*.m")) == 1,
      "exactly one runtime constructor")
check("NGStart" not in host and "dispatch_once(&once" in host,
      "old constructor removed; hook installer is dispatch_once")
check("if (NSThread.isMainThread) I27TBInstallHostHooks();" in integration,
      "constructor installs UITabBar hooks synchronously on main thread like standalone 0.5")
check("I27TBCanInstallHooks()" in host.split("void I27TBInstallHostHooks", 1)[1],
      "hook installation gated on process eligibility/conflict, not delayed snapshot read")
check("if (NGOrigHit) return YES;" in host and "if (*original ||" in host,
      "hit and void hook original IMPs are idempotent")
check("objc_lookUpClass(\"NGSystemTabsBridge\")" in integration,
      "standalone conflict literal remains unprefixed")
check("_dyld_register_func_for_add_image(I27TBImageAdded)" in integration and
      "I27TBRestoreOwnedUI();" in integration, "late image conflict detection restores owned UI")
check("I27TBEnabled = ATOMIC_VAR_INIT(false)" in integration,
      "independent default OFF")
read = integration.split("static BOOL I27TBLoadConfig(CG27TBConfig *outConfig) {", 1)[1].split("\n}", 1)[0]
check("CG27TBConfig config = CG27TBDefaultConfig();" in read and "CG27TBAcquireReadAccess();" in read and
      "CG27TBReadSnapshotConfig(&config)" in read and "CFPreferencesCopyAppValue(" not in read,
      "runtime reads only exact-file snapshot after acquiring access")
check("CFPreferencesCopyAppValue(" not in integration and
      '#import "../../../shared/TabBarConfiguration.h"' in integration,
      "shared snapshot header imported; no runtime preferences fallback")
check("CG27TBChanged" in integration and "CG27TBKey" not in host,
      "shared Darwin notification; no general Enabled dependency")
check("UIWindowDidBecomeVisibleNotification" not in integration and
      "UISceneDidActivateNotification" not in integration,
      "no noisy window/scene notifications resetting or detaching live bars")
check("com.tencent.wetype" in integration and 'isEqualToString:@"app"' in integration and
      "NSExtension" in integration and "iOS 16.0" in integration and
      "com.apple.springboard" in integration,
      "iOS16 main-app filter excludes keyboards/extensions/SpringBoard")
check('static func detachAll()' in bridge and 'static func refreshVisible()' in bridge,
      "ObjC-callable immediate detach and finite discovery entry points")
check("maxNodes = 4096" in bridge and "maxDepth = 48" in bridge and
      "maxWindows = 32" in bridge and "maxScenes = 16" in bridge and
      "(view is UIWindow || view.window != nil)" in bridge,
      "bounded window scan includes root UIWindow")
update = bridge.split("@objc(update:) static func update", 1)[1]
check(update.index("I27TBIsEnabled()") < update.index("ngHostIsInteracting"),
      "update gates before interaction preservation")
check("if bar.layer.mask !== nativeMask { bar.layer.mask = nativeMask }" in bridge and
      "relinquished" not in bridge and "pendingMounts" not in bridge,
      "matches standalone 0.5: reasserts nativeMask on UIKit reset without relinquishing or retry workaround")
check("fallbackWork?.cancel()" in bridge and "activationWork?.cancel()" in bridge and
      "timer?.invalidate()" in bridge and "presentationLink?.invalidate()" in bridge and
      "glass.ngActivateNative = nil" in bridge,
      "state teardown cancels timers, display link and pending activation/fallback callbacks")
check("I27TBReconcileAfterCapture();" in host and
      "I27TBDeferUntilCaptureEnds()" in bridge and "I27TBNeedsCaptureReconcile" in integration,
      "capture defers native restoration/new attachment until capture unwinds")
check("LiquidGlassResources.bundle" in host and "TheseusSystemTabsResources.bundle" not in host and
      "Library/Application Support/iOS27Animations/" in host and
      'dlsym(RTLD_DEFAULT, "jbroot")' in host and '@"/var/jb"' in host,
      "integrated resource path with rootless/roothide/own-image candidates")
for filename, source in [("Host.m", host), ("TabBarIntegration.m", integration)]:
    definitions = list(re.finditer(r"^static [^\n=;]+?\b(\w+)\([^;{}]*\)\s*\{", source, re.M))
    for match in definitions:
        declaration = re.search(r"\b" + re.escape(match.group(1)) + r"\([^;{}]*\)\s*;", source[:match.start()])
        check(declaration is not None, filename + " forward declaration: " + match.group(1))
check(all("I27TB" + name in header for name in ["IsEnabled", "CanInstallHooks", "InstallHostHooks"]),
      "public integration functions use private I27TB prefix")
check("if (!presented || !skin) {" in host and "[skin isDescendantOfView:bar]" in host.split("NGSystemTabSecondaryHostView", 1)[1].split("NGSystemTabPreferredHostView", 1)[0],
      "QQSkinTabBar always receives permanent mask even when nested inside UITabBar")
check(all(tok in host for tok in [
    "NGQQMaskSecondarySkin", "NGQQSuppressTransitionBars", "NGQQRestoreMaskedTransViews",
    "NGQQSkinSnapshotViewZeroArg", "NGQQSkinPrivateSnapshotView",
    "NGQQSkinPrivateResizableSnapshotView", "NGQQSkinLegacyResizableSnapshotView",
    "NGQQNavPopAnimated", "NGQQNavPopToRootAnimated", "NGQQNavPopToVCAnimated",
    "qq-snapshot-suppressed",
]), "QQ secondary-page return native tabbar suppression and all 7 QQSkinTabBar snapshot hooks present")
check(all(tok in host for tok in [
    "NGSystemTabItemIsSearch", "NGSystemTabCreateSearchButton",
    "NGSystemTabConfigureSearchButton", "NGSystemTabTeardownSearchButton",
    "NGSystemTabSearchButton", "searchOverlayForHitTest:",
]), "standalone search button implementation and hitTest/snapshot bridge present in Host.m")
check(all(tok in bridge for tok in [
    "NGTabBarAdaptiveLayout", "I27TBStandaloneSearchEnabled()", "I27TBAdaptiveWidthEnabled()",
    "searchOverlayViewForBar:", "searchOverlayFrameInBar:", "searchOverlayForHitTest:",
]), "adaptive width and standalone search split logic present in Bridge.swift")
check("if !adaptive || mainCount >= 5 {" in bridge and "else if mainCount == 4 {" in bridge,
      "adaptive width narrows 4-tab bars (e.g. WeChat) and only fills full width at 5+ tabs")
check(all(tok in host for tok in [
    "AWENormalModeTabBar", "AWENormalModeTabBarGeneralButton",
    "AWENormalModeTabBarGeneralPlusButton", "AWENormalModeTabBarTextView",
    "AWENormalModeTabBarBadgeContainerView", "NGSystemTabIsDouyinHost",
    "NGSystemTabIsDouyinBar", "NGSystemTabDouyinPlusButton",
    "NGActivateDouyinPlusButton", "NGSystemTabDouyinTextIcon",
    "NGSystemTabDouyinPlusIcon", "NGSystemTabDouyinTintColor",
    "NGSystemTabAttachDouyinSameTabTap", "NGInstallDouyinHooks",
    "NGSystemTabStyleDouyinGlass", "NGSystemTabRegisterDouyinBar",
    "NGDouyinTouchShieldGesture", "NGDouyinGlassGestureDelegate",
    "NGDouyinWrapGlassGestures", "NGDouyinTabBarController", "NGDouyinPurifyClearBackdrop",
    "NGDouyinButtonValidIndex", "tabBarButtonDidTouchUpInside:gestureRecognizer:",
    "plusTabBarButtonDidClick:", "singleTapGes", "NGDouyinWindowHit",
    "NGDouyinViewIsPlusCandidate", "NGDouyinViewIsAboveBar",
    "UIBlurEffectStyleSystemUltraThinMaterialDark", "AWENormalModeTabBarGeneralPlusInnerButton",
]), "Douyin host adaptation (Scheme A standalone + button, dark translucent glass, native controller click, gesture proxy, window hitTest, hooks) present in Host.m")
check(all(tok in bridge for tok in [
    "douyinBarHeight: CGFloat = 54", "douyinSearchGap: CGFloat = 10",
    "NGSystemTabIsDouyinBar", "NGSystemTabDouyinPlusButton",
    "NGActivateDouyinPlusButton", "NGSystemTabDouyinTextIcon",
    "NGSystemTabDouyinPlusIcon", "NGSystemTabDouyinTintColor",
    "NGSystemTabAttachDouyinSameTabTap", "isDouyinPlusAction",
    "NGSystemTabStyleDouyinGlass", "NGSystemTabRegisterDouyinBar",
]), "Douyin 54pt height B, standalone + circle button, dark glass styling and bar registration bridge logic present in Bridge.swift")
check(all(tok in host for tok in [
    "NGSystemTabQQThemeRevision", "NGSystemTabBumpQQThemeRevision",
    "NGSystemTabHostThemeNotificationNames", "NGSystemTabPreferredSelectedTint",
    "NGSystemTabPreferredUnselectedTint", "NGQQQueryManagersDarkState",
    "NGQQInspectVisualDarkState", "NGQQClearSkinStyleCache",
    "NGTabBarTraitCollectionDidChange", "NGQQSkinTraitCollectionDidChange",
    "NGQQSkinUpdateTitleColor", "NGQQSkinHandleBgEffect",
    "NGQQSkinChangeTabStyle", "NGQQSkinUpdateBgNeedChange",
    "NGQQToolBarHandleThemeChanged", "QQThemeManager", "QUIThemeManager",
]), "QQ multi-source dark/light mode detection, theme hooks, and tint calibration present in Host.m")
check(all(tok in bridge for tok in [
    "ngEffectiveIsDark", "NGSystemTabQQThemeRevision",
    "NGSystemTabBumpQQThemeRevision", "hostThemeNotifications",
    "NGSystemTabHostThemeNotificationNames", "NGSystemTabPreferredSelectedTint",
    "NGSystemTabPreferredUnselectedTint",
]), "QQ dark/light mode sync, revision tracking, notification subscription, and tint calibration present in Bridge.swift")
check(all(tok in host for tok in [
    "NGCustomHostProfile", "NGSystemTabIsCustomTargetHost", "NGSystemTabIsCustomBar",
    "NGSystemTabFindCustomBarInWindow", "NGSystemTabRegisterCustomBar",
    "NGSystemTabEnsureCustomBarHooks", "NGSystemTabStyleCustomGlass",
    "NGSystemTabAttachCustomGestures", "NGSystemTabCustomPlusButton",
    "NGActivateCustomPlusButton", "NGSystemTabCustomBarIsSlim",
    "NGSystemTabCustomBarWantsTextOnly", "NGSystemTabCustomIconForState",
    "NGCustomTabControls", "NGCustomSelectedIndex", "NGCustomActivateControl",
    "NGImageIsMulticolor", "NGCustomRenderGlyphLabel", "NGInstallCustomTargetHooks",
    "com.netease.cloudmusic", "com.taobao.taobao4iphone", "com.360buy.jdmobile",
    "com.meituan.imeituan", "com.xunmeng.pinduoduo", "com.tencent.live4iphone",
    "com.phoenix.video", "com.soda.music", "com.atebits.Tweetie2",
    "com.zhiliaoapp.musically", "com.tongcheng.iphone", "CtClient",
    "_TtC11XNavigation10TabBarView", "T1TabBarViewController",
]), "12-app unified custom tabbar engine (all 12 bundle IDs, XNavigation/T1 classes, multicolor/glyph icons, 6-tier activation, dynamic subclass hooks) present in Host.m")
check(all(tok in bridge for tok in [
    "NGSystemTabIsCustomTargetHost", "NGSystemTabIsCustomBar",
    "NGSystemTabFindCustomBarInWindow", "NGSystemTabRegisterCustomBar",
    "NGSystemTabEnsureCustomBarHooks", "NGSystemTabStyleCustomGlass",
    "NGSystemTabAttachCustomGestures", "NGSystemTabCustomPlusButton",
    "NGActivateCustomPlusButton", "NGSystemTabCustomBarIsSlim",
    "NGSystemTabCustomBarWantsTextOnly", "NGSystemTabCustomIconForState",
    "init(customControl",
]), "12-app unified custom UIView tabbar bridge support present in Bridge.swift")
check(all(tok in host for tok in [
    "NGSystemTabUsesChildMasking", "NGSystemTabSyncChildMasks", "NGSystemTabShouldIgnoreBar",
    "NGCustomExtractVendorIcon", "NGTabImageFromImageView", "NGTabImageFromButton",
    "NGTabStringHasCJK", "NGCustomVCDidAppear", "NGCustomIsKnownBarClass", "NGCustomIsKnownSlotClass",
    "PlayingMedia", "MediaBaseFloating", "TTKFakeTabBar", "onTouchUpInside:", "updateSelectedButtonType:",
    "smallImgData", "gifIV", "handleClickAtItemView:", "setSelectedIndex:isTap:",
    "tabBarButtonTappedBlock", "SSTabBarTextButton", "didSelectedTabBarItem:idx:",
    "XNavigation14TabBarItemView", "IndexTabControl",
]), "0.3.48 12-app audit fixes present in Host.m")
check(all(tok in bridge for tok in [
    "NGSystemTabUsesChildMasking", "NGSystemTabSyncChildMasks", "NGSystemTabShouldIgnoreBar",
    "preferLabelForCJK",
]), "0.3.48 child masking, ignore-bar guard, and CJK title preference present in Bridge.swift")
check(all(tok in host for tok in [
    "NGCustomIsForbiddenSystemBaseClass", "NGTabViewLooksLikeDotOrBadge", "NGImageIsSolidDisc",
    "NGCustomNormalizeIconImage", "NGCustomExtractXTabIcon", "NGCustomSlotDidMoveToWindow",
    "NGCustomPrehookKnownTargetClasses", "TCTSlideTab", "JDTabBarFloatingView",
    'objc_getClass("UITabBar")', 'objc_getClass("UIWindow")', 'objc_getClass("UIViewController")',
]), "0.3.49 fixes (Tongcheng anti-recursion, TencentVideo dyld-safe hooks, prehooks, icon trim, X filter, TikTok+/light) present in Host.m")
check(all(tok in bridge for tok in [
    "usedTextFallback", "bottomNudge",
]), "0.3.49 Taobao async icon refresh & NetEase slim clearance present in Bridge.swift")
check(all(tok in host for tok in [
    "NGSystemTabShouldHideSlot", "NGSystemTabSanitizeIconImage",
    "NGImageIsPlainSolidDisc", "NGTabLabelIsIconGlyph",
    "NGCustomTapGestureEligible", "NGNetEaseIsBottomBlurView",
    "NGCustomCollectSlotLabels", "PlayingMediaBackground", "mediaBgView",
    "setSelectedIndex:isTap:", "IndexTabControl_1127", "qlTabBar", "kmmTabBar",
    "多多视频", "星播客", "听抖音", "grok", "短剧", "购物", "商城", "领福利", "小团",
]), "0.3.50 10-app hidden tabs + TikTok glass/light + NetEase blur removal + Taobao disc fix + JD tap + TencentVideo KMM present in Host.m")
check(all(tok in bridge for tok in [
    "NGSystemTabShouldHideSlot", "NGSystemTabSanitizeIconImage",
    "visibleNativeIndices", "nativeIndex", "I27TBHiddenTabMask",
]), "0.3.50 hidden-tab nativeIndex mapping & icon sanitization present in Bridge.swift")
print("\n%d source checks passed. No linking/build/injection/runtime execution performed." % checks)
