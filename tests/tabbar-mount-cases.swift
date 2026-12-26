// Real production Bridge.swift parity checks against standalone 27TabBar 0.5 behavior.
var parityChecks = 0
func require(_ value: @autoclosure () -> Bool, _ label: String) {
    parityChecks += 1
    if !value() { print("FAIL \(label)"); fflush(stdout); exit(21) }
}
func drain(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

final class BarFixture {
    let win = UIWindow(), parent = UIView(), bar = UITabBar()
    let items = (0..<3).map { _ in UITabBarItem() }
    init(windowSelfRef: Bool = true) {
        win.window = windowSelfRef ? win : nil
        win.bounds = CGRect(x: 0, y: 0, width: 430, height: 932)
        parent.window = win; parent.superview = win; win.subviews = [parent]
        bar.window = win; bar.superview = parent; parent.subviews = [bar]
        bar.frame = CGRect(x: 0, y: 849, width: 430, height: 83)
        bar.bounds = CGRect(x: 0, y: 0, width: 430, height: 83)
        for (i, item) in items.enumerated() { item.title = "Tab\(i)" }
        bar.items = items; bar.selectedItem = items[1]
        bar.controls = (0..<3).map { _ in UIControl() }
    }
    var mounted: Bool { SystemTabsBridge.usesOverlay(bar) }
}

func resetAll() {
    testEnabled = true; testStandaloneSearch = false; testAdaptiveWidth = false
    testDouyinHost = false; testDouyinBar = false; testDouyinPlusView = nil
    testDouyinPlusActivations = 0; testDouyinSameTabAttached = 0
    testDouyinGlassDark = nil; testDouyinRegisteredBar = nil
    testCustomTargetHost = false; testCustomBarView = nil; testCustomControls = []
    testCustomPlusView = nil; testCustomPlusActivations = 0
    testCustomSlim = false; testCustomTextOnly = false
    testCustomHooksEnsured = 0; testCustomGesturesAttached = 0
    testCustomGlassDark = nil; testCustomRegisteredBar = nil
    qqHostMode = false
    qqEffectiveStyleOverride = nil
    testQQThemeRevision = 0
    testQQHostThemeNotificationNames = []
    testQQSelectedTintOverride = nil
    testQQUnselectedTintOverride = nil
    testCapturing = false; testDeferred = 0; testNotes.removeAll()
    UIApplication.shared.applicationState = .active
    UIApplication.shared.connectedScenes = []
    UIApplication.shared.windows = []
    SystemTabsBridge.detachAll()
}

// 1. First layout immediately mounts and masks native bar (standalone 0.5 parity).
resetAll()
do {
    let f = BarFixture()
    SystemTabsBridge.update(f.bar)
    require(f.mounted && f.bar.layer.mask != nil, "immediate mount on first ready layout")
    let ownMask = f.bar.layer.mask
    // 2. UIKit resets bar.layer.mask = nil during layout: MUST reassert, NOT relinquish!
    f.bar.layer.mask = nil
    SystemTabsBridge.update(f.bar)
    require(f.mounted && f.bar.layer.mask === ownMask, "mask auto-reasserted after UIKit nil reset")
    // 3. Replacement survives repeated resets and selection taps.
    let glass = f.parent.subviews.compactMap({ $0 as? TheseusTabBar }).first!
    require(glass.ngActivateNative?(2) == 2, "tap activates native tab 2")
    drain(0.01)
    require(glass.selectedIndex == 2 && f.bar.layer.mask === ownMask, "selection syncs and preserves mask")
}

// 4. Hot toggle OFF -> detach restores native mask=nil -> hot toggle ON via refreshVisible remounts
//    even when UIWindow.window is nil on the root window stand-in.
resetAll()
do {
    let f = BarFixture(windowSelfRef: false)
    let scene = UIWindowScene()
    scene.windows = [f.win]
    UIApplication.shared.connectedScenes = [scene]
    SystemTabsBridge.refreshVisible()
    require(f.mounted && f.bar.layer.mask != nil, "refreshVisible finds UITabBar under root UIWindow")
    testEnabled = false
    SystemTabsBridge.detachAll()
    require(!f.mounted && f.bar.layer.mask == nil, "toggle OFF cleanly restores native bar")
    require(f.parent.subviews.compactMap({ $0 as? TheseusTabBar }).isEmpty, "glass removed on toggle OFF")
    testEnabled = true
    SystemTabsBridge.refreshVisible()
    require(f.mounted && f.bar.layer.mask != nil, "toggle ON immediately remounts without user tap")
}

// 5. Capture safety: defer detach during capture, restore after capture ends.
resetAll()
do {
    let f = BarFixture()
    SystemTabsBridge.update(f.bar)
    require(f.mounted, "mounted before capture")
    testCapturing = true
    testEnabled = false
    SystemTabsBridge.detachAll()
    require(testDeferred > 0 && f.bar.layer.mask != nil, "capture defers detach cleanly")
    testCapturing = false
    SystemTabsBridge.detachAll()
    require(!f.mounted && f.bar.layer.mask == nil, "post-capture detach restores native")
}

// 6. Demand-driven presentation CADisplayLink settles to 0Hz when idle and wakes on transition.
resetAll()
do {
    let f = BarFixture()
    SystemTabsBridge.update(f.bar)
    require(f.mounted && !CADisplayLink.activeLinks.isEmpty, "displayLink active right after mount")
    for _ in 0..<15 {
        for link in CADisplayLink.activeLinks { link.fire() }
    }
    require(CADisplayLink.activeLinks.isEmpty, "displayLink auto-pauses to 0Hz once settled")
    SystemTabsBridge.wakePresentation(f.bar)
    require(!CADisplayLink.activeLinks.isEmpty, "wakePresentation immediately resumes tracking")
    // Backgrounding pauses active displayLink cleanly.
    UIApplication.shared.applicationState = .background
    NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    drain(0.01)
    require(CADisplayLink.activeLinks.isEmpty, "backgrounding stops presentation displayLink")
    UIApplication.shared.applicationState = .active
    NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
    drain(0.01)
    require(!CADisplayLink.activeLinks.isEmpty, "foregrounding resumes presentation tracking")
}

// 7. WeChat MMTabBar pattern: empty/transparent placeholder item.image must NOT block custom column icon extraction.
resetAll()
do {
    testBarColumnIcons.removeAll()
    let f = BarFixture()
    let emptyPlaceholder = UIImage(); emptyPlaceholder.isVisiblyEmpty = true
    let customIcon0 = UIImage(), customIcon1 = UIImage(), customIcon2 = UIImage()
    testBarColumnIcons = [0: customIcon0, 1: customIcon1, 2: customIcon2]
    for item in f.items {
        item.image = emptyPlaceholder
        item.selectedImage = emptyPlaceholder
    }
    SystemTabsBridge.update(f.bar)
    let glass = f.parent.subviews.compactMap({ $0 as? TheseusTabBar }).first!
    require(glass.items.count == 3, "custom bar mounted with 3 items")
    require(glass.items[0].icon === customIcon0 && glass.items[2].icon === customIcon2, "unselected tabs extracted real column icons instead of transparent placeholder")
    require(glass.items[1].selectedIcon === customIcon1, "selected tab extracted real column icon instead of transparent placeholder")
    testBarColumnIcons.removeAll()
}

// 8. Push/pop transition interaction recovery (Sileo & all apps):
//    If bar becomes non-interactive/hidden/suspended during a push transition and
//    returns without firing layoutSubviews, wakePresentation / needsPeriodicUpdate /
//    overlayForHitTest MUST immediately restore glass.isUserInteractionEnabled = true.
resetAll()
do {
    let f = BarFixture()
    SystemTabsBridge.update(f.bar)
    let glass = f.parent.subviews.compactMap({ $0 as? TheseusTabBar }).first!
    require(glass.isUserInteractionEnabled && !glass.isHidden, "mounted bar starts interactive")
    // Case A: UIKit disables bar.isUserInteractionEnabled during push, then re-enables on completion.
    f.bar.isUserInteractionEnabled = false
    SystemTabsBridge.update(f.bar)
    require(!glass.isUserInteractionEnabled, "glass mirrors disabled bar during push")
    f.bar.isUserInteractionEnabled = true
    SystemTabsBridge.wakePresentation(f.bar)
    require(glass.isUserInteractionEnabled && !glass.isHidden, "wakePresentation restores glass.isUserInteractionEnabled immediately")
    // Case B: suspend() disables interaction and kills timer; returning to window + wake must recover.
    SystemTabsBridge.suspend(f.bar)
    require(glass.isHidden && !glass.isUserInteractionEnabled, "suspend hides and disables glass")
    SystemTabsBridge.wakePresentation(f.bar)
    require(!glass.isHidden && glass.isUserInteractionEnabled, "wakePresentation restores both visibility and interaction after suspend")
    // Case C: Z-order inversion (UIKit brings bar above glass): overlayForHitTest repairs z-order & interaction.
    f.parent.subviews = [glass, f.bar]
    glass.isUserInteractionEnabled = false
    let hit = SystemTabsBridge.overlayForHitTest(f.bar)
    require(hit === glass && glass.isUserInteractionEnabled, "overlayForHitTest heals interaction and returns glass")
    let barIdx = f.parent.subviews.firstIndex(where: { $0 === f.bar })!
    let glassIdx = f.parent.subviews.firstIndex(where: { $0 === glass })!
    require(glassIdx > barIdx, "overlayForHitTest restores glass above native bar")
}

// 9. hidesBottomBarWhenPushed off-screen slide: glass follows bar off-screen instead of teleporting back,
//    hides cleanly, and recovers visibility + interaction when bar slides back on-screen.
resetAll()
do {
    let f = BarFixture()
    SystemTabsBridge.update(f.bar)
    let glass = f.parent.subviews.compactMap({ $0 as? TheseusTabBar }).first!
    f.bar.frame = CGRect(x: -430, y: 849, width: 430, height: 83)
    f.bar.layer.frame = f.bar.frame
    SystemTabsBridge.wakePresentation(f.bar)
    require(glass.isHidden && !glass.isUserInteractionEnabled, "offscreen bar hides glass instead of teleporting back")
    // Slide back on-screen (pop back).
    f.bar.frame = CGRect(x: 0, y: 849, width: 430, height: 83)
    f.bar.layer.frame = f.bar.frame
    SystemTabsBridge.wakePresentation(f.bar)
    require(!glass.isHidden && glass.isUserInteractionEnabled && abs(glass.frame.minX - 14) < 0.5,
            "returning bar immediately restores on-screen position and interaction")
}

// 10. Transition snapshot & mask-protection parity (WeChat / hidesBottomBarWhenPushed pop):
//     Watched layer is registered on reveal, unregistered before unmasking on detach,
//     hasPresentedOverlay/overlayViewForBar/overlayFrameInBar remain valid during suspend
//     or mask tamper, and ancestor presentation animation keeps glass visible during pop.
resetAll()
do {
    let f = BarFixture()
    SystemTabsBridge.update(f.bar)
    let glass = f.parent.subviews.compactMap({ $0 as? TheseusTabBar }).first!
    let expectedMask = f.bar.layer.mask
    require(testWatchedBarLayers[ObjectIdentifier(f.bar.layer)] === expectedMask,
            "reveal registers bar.layer with nativeMask guard")
    // Even if native mask is tampered externally, hasPresentedOverlay remains true and wake restores mask.
    f.bar.layer.mask = nil
    require(SystemTabsBridge.hasPresentedOverlay(f.bar), "hasPresentedOverlay stays true on mask reset")
    SystemTabsBridge.wakePresentation(f.bar)
    require(f.bar.layer.mask === expectedMask, "wakePresentation immediately restores nativeMask")
    // Suspended bar still exposes overlay + exact bar-relative frame for snapshot/portal hooks,
    // even if bar has already slid offscreen (-430) while glass stayed at its last on-screen x=14.
    SystemTabsBridge.suspend(f.bar)
    f.bar.frame = CGRect(x: -430, y: 849, width: 430, height: 83)
    f.bar.layer.frame = f.bar.frame
    require(SystemTabsBridge.overlayViewForBar(f.bar) === glass, "overlayViewForBar returns glass even while suspended")
    let rel = SystemTabsBridge.overlayFrameInBar(f.bar)
    require(abs(rel.minX - 14) < 0.5 && abs(rel.width - 402) < 0.5 && abs(rel.height - 63) < 0.5,
            "overlayFrameInBar preserves exact capsule offset relative to bar even when bar is offscreen")
    // Ancestor animation on parent prevents false offscreen hiding during interactive pop.
    f.bar.frame = CGRect(x: -430, y: 849, width: 430, height: 83)
    f.bar.layer.frame = f.bar.frame
    f.parent.layer.testAnimationKeys = ["position"]
    SystemTabsBridge.wakePresentation(f.bar)
    require(!glass.isHidden, "ancestor pop animation keeps glass visible instead of falsely hiding as offscreen")
    f.parent.layer.testAnimationKeys = nil
    // Detach unregisters watched layer before clearing bar.layer.mask.
    SystemTabsBridge.detach(f.bar)
    require(testWatchedBarLayers[ObjectIdentifier(f.bar.layer)] == nil && f.bar.layer.mask == nil,
            "detach unregisters bar.layer guard and cleanly restores mask")
}

// 11. Adaptive width + standalone search circle + hot toggle tests.
resetAll()
do {
    let f = BarFixture()
    f.bar.frame = CGRect(x: 0, y: 849, width: 393, height: 83)
    f.bar.bounds = CGRect(x: 0, y: 0, width: 393, height: 83)
    f.win.bounds = CGRect(x: 0, y: 0, width: 393, height: 932)
    let four = (0..<4).map { _ in UITabBarItem() }
    four[0].title = "Today"; four[1].title = "Games"; four[2].title = "Apps"; four[3].title = "搜索"
    f.bar.items = four; f.bar.selectedItem = four[0]
    f.bar.controls = (0..<4).map { _ in UIControl() }
    SystemTabsBridge.update(f.bar)
    let glass = f.parent.subviews.compactMap({ $0 as? TheseusTabBar }).first!
    require(glass.items.count == 4 && abs(glass.frame.width - 365) < 0.5 && SystemTabsBridge.searchOverlayViewForBar(f.bar) == nil,
            "both switches OFF keeps full-width 4-item bar with no standalone search")

    // Turn standalone search ON live: 3+1 split, right search circle 63x63, full width without adaptive.
    testStandaloneSearch = true
    SystemTabsBridge.update(f.bar)
    let searchBtn = SystemTabsBridge.searchOverlayViewForBar(f.bar) as? TestSearchButton
    require(searchBtn != nil && glass.items.count == 3, "standalone search splits rightmost Search tab into 3+1")
    require(abs(searchBtn!.frame.width - 63) < 0.5 && abs(searchBtn!.frame.height - 63) < 0.5, "search button is 63x63")
    require(abs(glass.frame.width - (365 - 12 - 63)) < 0.5, "3+1 non-adaptive fills full bar width")
    require(SystemTabsBridge.searchOverlayForHitTest(f.bar) === searchBtn, "searchOverlayForHitTest returns search button")

    // Item and control availability must both survive presentation/first-touch repair.
    four[3].isEnabled = false
    SystemTabsBridge.update(f.bar)
    for link in CADisplayLink.activeLinks { link.fire() }
    require(SystemTabsBridge.searchOverlayForHitTest(f.bar) == nil && !searchBtn!.isUserInteractionEnabled && abs(searchBtn!.alpha - 0.45) < 0.005,
            "disabled search remains dim and inert during touch repair")
    searchBtn!.onTap?()
    require(f.bar.selectedItem === four[0], "disabled search never activates")
    four[3].isEnabled = true
    f.bar.controls![3].isEnabled = false
    SystemTabsBridge.update(f.bar)
    require(SystemTabsBridge.searchOverlayForHitTest(f.bar) == nil, "disabled native search control also blocks taps")
    f.bar.controls![3].isEnabled = true
    SystemTabsBridge.update(f.bar)
    require(SystemTabsBridge.searchOverlayForHitTest(f.bar) === searchBtn && searchBtn!.alpha == 1,
            "search re-enables when its native control does")

    // Tap search button -> activates native tab 3, highlights search circle, clears main selection (-1).
    searchBtn!.onTap?()
    drain(0.01)
    require(f.bar.selectedItem === four[3] && glass.selectedIndex == -1 && searchBtn!.isSelectedState,
            "tapping standalone search activates native Search tab and clears main capsule selection")

    // Enable adaptive width on 3+1, 2+1, 2-tab, 4-tab (WeChat), and 5-tab pure capsules.
    testAdaptiveWidth = true
    SystemTabsBridge.update(f.bar)
    require(abs(glass.frame.width - 252) < 1.0, "3+1 adaptive uses ~64% width for main capsule")
    let three = [four[0], four[1], four[3]]
    f.bar.items = three; f.bar.selectedItem = three[0]
    f.bar.controls = (0..<3).map { _ in UIControl() }
    SystemTabsBridge.update(f.bar)
    require(glass.items.count == 2 && abs(glass.frame.width - 197) < 1.0, "2+1 adaptive uses ~50% width for main capsule")

    // Turn standalone search OFF while adaptive ON: verify 2-tab, 4-tab (WeChat), and 5-tab widths.
    testStandaloneSearch = false
    let two = [four[0], four[1]]
    f.bar.items = two; f.bar.selectedItem = two[0]
    f.bar.controls = (0..<2).map { _ in UIControl() }
    SystemTabsBridge.update(f.bar)
    require(SystemTabsBridge.searchOverlayViewForBar(f.bar) == nil && abs(glass.frame.width - 220) < 1.0,
            "2-tab pure adaptive capsule uses ~56% centered width and tears down search button")

    f.bar.items = four; f.bar.selectedItem = four[0]
    f.bar.controls = (0..<4).map { _ in UIControl() }
    SystemTabsBridge.update(f.bar)
    require(glass.items.count == 4 && abs(glass.frame.width - 314) < 1.0 && abs(glass.frame.minX - 40) < 1.0,
            "4-tab pure adaptive capsule (e.g. WeChat) narrows to ~80% centered width")

    let fiveItem = UITabBarItem(); fiveItem.title = "More"
    let five = [four[0], four[1], four[2], four[3], fiveItem]
    f.bar.items = five; f.bar.selectedItem = five[0]
    f.bar.controls = (0..<5).map { _ in UIControl() }
    SystemTabsBridge.update(f.bar)
    require(glass.items.count == 5 && abs(glass.frame.width - 365) < 1.0 && abs(glass.frame.minX - 14) < 1.0,
            "5-tab pure adaptive capsule stays full width")
}

// 10. Douyin adaptation (Scheme A: standalone right + circle button; Height B: 54pt slim bar; dark/light follow; DYYY + hiding).
do {
    resetAll()
    testDouyinHost = true
    testDouyinBar = true
    testDouyinPlusView = UIView()
    testDouyinPlusActivations = 0
    testDouyinSameTabAttached = 0
    testStandaloneSearch = false
    testAdaptiveWidth = false
    qqEffectiveStyleOverride = Style.dark
    let f = BarFixture()
    f.win.bounds = CGRect(x: 0, y: 0, width: 393, height: 852)
    f.bar.frame = CGRect(x: 0, y: 769, width: 393, height: 83)
    f.bar.bounds = CGRect(x: 0, y: 0, width: 393, height: 83)
    f.bar.items = nil
    f.bar.selectedItem = nil
    let labels = ["首页", "朋友", "消息", "我"]
    let dyControls: [UIControl] = labels.enumerated().map { idx, t in
        let c = UIControl()
        c.nativeTitle = t
        c.accessibilityLabel = t
        c.isSelected = (idx == 0)
        return c
    }
    f.bar.controls = dyControls
    SystemTabsBridge.update(f.bar)

    guard let glass = SystemTabsBridge.overlayViewForBar(f.bar) as? TheseusTabBar,
          let plusBtn = SystemTabsBridge.searchOverlayViewForBar(f.bar) as? TestSearchButton else {
        fatalError("FAIL douyin 4-tab + standalone plus button should mount")
    }
    require(glass.items.count == 4 && glass.items.allSatisfy { $0.title == nil && $0.icon != nil },
            "douyin main capsule carries 4 text-icon tabs without bottom 10pt subtitle")
    require(abs(glass.barHeight - 54) < 0.5 && abs(glass.frame.height - 54) < 0.5,
            "douyin uses Height B (54pt slim capsule)")
    require(abs(glass.frame.width - 301) < 1.0 && abs(plusBtn.frame.width - 54) < 0.5 && abs(plusBtn.frame.height - 54) < 0.5,
            "douyin 393pt screen splits into 301pt main capsule + 10pt gap + 54x54 plus circle button")
    require(glass.overrideUserInterfaceStyle == Style.dark && plusBtn.configuredDark && plusBtn.configuredAccessibility == "拍摄",
            "douyin video feed defaults to dark glass style on both main capsule and + button")
    require(testDouyinGlassDark == true && testDouyinRegisteredBar === f.bar,
            "douyin dark glass styling and active bar registration applied on mount")
    require(testDouyinSameTabAttached == 1, "douyin same-tab tap handler attached once")

    // Tap standalone + button -> invokes Douyin plus action without hiding or changing main pill selection.
    plusBtn.onTap?()
    require(testDouyinPlusActivations == 1 && glass.selectedIndex == 0 && !plusBtn.isSelectedState,
            "tapping douyin + button triggers camera action without altering main selectedIndex")

    // Switch to light inbox tab ("消息") -> style updates to light and selection advances.
    qqEffectiveStyleOverride = Style.light
    require(glass.ngActivateNative?(2) == 2, "douyin tab 2 activation returns index 2")
    drain(0.01)
    SystemTabsBridge.update(f.bar)
    require(glass.selectedIndex == 2 && glass.overrideUserInterfaceStyle == Style.light && !plusBtn.configuredDark && testDouyinGlassDark == false,
            "switching to light inbox tab updates Douyin glass and + button to light style")

    // Hide + button (e.g. DYYYHidePlusButton) with adaptive width ON -> tears down + button and narrows 4-tab capsule.
    testDouyinPlusView = nil
    testAdaptiveWidth = true
    SystemTabsBridge.update(f.bar)
    require(SystemTabsBridge.searchOverlayViewForBar(f.bar) == nil &&
            abs(glass.frame.width - 314) < 1.0 && abs(glass.frame.height - 54) < 0.5,
            "hiding douyin + button removes standalone circle and keeps 54pt adaptive centered capsule")
}

// 11. QQ dark/light mode tracking in both directions (system vs in-app QQ theme) and tint contrast calibration.
do {
    resetAll()
    qqHostMode = true
    let f = BarFixture()
    // System Dark + QQ Light -> capsule explicitly follows QQ Light.
    f.bar.traitCollection.userInterfaceStyle = .dark
    qqEffectiveStyleOverride = .light
    SystemTabsBridge.update(f.bar)
    guard let glass = SystemTabsBridge.overlayViewForBar(f.bar) as? TheseusTabBar else {
        fatalError("FAIL qq bar should mount")
    }
    require(glass.overrideUserInterfaceStyle == .light, "QQ light mode overrides system dark trait")

    // System Light + QQ Dark -> capsule explicitly follows QQ Dark and filters black unselected tint.
    f.bar.traitCollection.userInterfaceStyle = .light
    qqEffectiveStyleOverride = .dark
    let customQQSelected = UIColor()
    testQQSelectedTintOverride = customQQSelected
    f.bar.unselectedItemTintColor = UIColor.black
    NGSystemTabBumpQQThemeRevision()
    SystemTabsBridge.update(f.bar)
    require(glass.overrideUserInterfaceStyle == .dark, "QQ dark mode overrides system light trait")
    require(glass.selectedTintColor === customQQSelected &&
            glass.unselectedTintColor === TheseusTabBar.nativeUnselectedTint,
            "QQ dark mode calibrates selected tint and drops conflicting black unselected tint")

    // Switch back to QQ Light -> capsule returns to Light immediately without sticking in Dark.
    qqEffectiveStyleOverride = .light
    testQQSelectedTintOverride = nil
    f.bar.unselectedItemTintColor = nil
    NGSystemTabBumpQQThemeRevision()
    SystemTabsBridge.update(f.bar)
    require(glass.overrideUserInterfaceStyle == .light, "switching QQ back to light returns capsule to light")
}

// 12. 12-app unified custom UIView tab bar discovery, 6-slot slim X bar, TikTok + button, dark/light & secondary hiding.
do {
    resetAll()
    testCustomTargetHost = true
    testCustomSlim = true
    testCustomTextOnly = false
    testCustomHooksEnsured = 0
    testCustomGesturesAttached = 0
    testCustomPlusActivations = 0
    testCustomGlassDark = nil
    testCustomRegisteredBar = nil
    defer {
        testCustomTargetHost = false
        testCustomBarView = nil
        testCustomControls = []
        testCustomPlusView = nil
        testCustomSlim = false
        testCustomTextOnly = false
        testCustomGlassDark = nil
        testCustomRegisteredBar = nil
    }

    let win = UIWindow()
    win.window = win
    win.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
    win.bounds = win.frame
    win.safeAreaInsets = (bottom: 34, top: 59)
    let parent = UIView()
    parent.frame = win.bounds
    parent.bounds = win.bounds
    win.addSubview(parent)
    parent.window = win
    let customBar = UIView()
    customBar.frame = CGRect(x: 0, y: 769, width: 393, height: 83)
    customBar.bounds = CGRect(x: 0, y: 0, width: 393, height: 83)
    parent.addSubview(customBar)
    customBar.window = win

    let slots: [UIControl] = (0..<6).map { i in
        let c = UIControl()
        c.frame = CGRect(x: CGFloat(i) * 65, y: 0, width: 65, height: 49)
        c.bounds = CGRect(x: 0, y: 0, width: 65, height: 49)
        c.nativeImage = UIImage()
        c.isSelected = (i == 0)
        customBar.addSubview(c)
        return c
    }
    testCustomBarView = customBar
    testCustomControls = slots
    qqEffectiveStyleOverride = .dark
    UIApplication.shared.windows = [win]

    SystemTabsBridge.refreshVisible()
    guard let glass = SystemTabsBridge.overlayViewForBar(customBar) as? TheseusTabBar else {
        fatalError("FAIL custom UIView tab bar should mount via refreshVisible")
    }
    require(glass.items.count == 6 && abs(glass.frame.height - 54) < 0.5 &&
            testCustomHooksEnsured >= 1 && testCustomGesturesAttached == 1 &&
            testCustomGlassDark == true && testCustomRegisteredBar === customBar,
            "6-slot slim custom UIView bar mounts with dynamic hooks, gesture proxy, and clear dark glass")

    require(glass.ngActivateNative?(3) == 3, "custom UIView bar switches to slot 3")
    drain(0.01)
    SystemTabsBridge.update(customBar)
    require(glass.selectedIndex == 3, "custom UIView bar tracks updated selection index")

    // Standalone + button (e.g. TikTok) and light mode transition.
    testCustomPlusView = UIView()
    qqEffectiveStyleOverride = .light
    SystemTabsBridge.update(customBar)
    guard let plusBtn = SystemTabsBridge.searchOverlayViewForBar(customBar) as? TestSearchButton else {
        fatalError("FAIL custom bar standalone + button should mount")
    }
    plusBtn.onTap?()
    require(testCustomPlusActivations == 1 && testCustomGlassDark == false,
            "custom bar standalone + button fires and glass switches back to light")

    // Secondary page hiding hides both capsule and + button cleanly.
    qqSecondaryHidden = true
    SystemTabsBridge.update(customBar)
    require(glass.isHidden && plusBtn.isHidden, "custom bar hides cleanly on secondary pages")
    qqSecondaryHidden = false
}

resetAll()
print("PASS standalone-0.5 parity Swift checks=\(parityChecks) (Foundation stand-ins, not real UIKit/Metal)")
