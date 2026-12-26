import UIKit
import QuartzCore

extension Bundle {
    static let I27TBmodule: Bundle = {
        I27TBresourceBundle ?? .main
    }()
    static let I27TBresourceBundle: Bundle? = {
        guard let path = I27TBTabResourceBundlePath() else { return nil }
        return Bundle(path: path)
    }()
    static let I27TBhasTabMetalResources = (LGMetalContext.shared != nil)
}

private let I27TBngIsWeChatHost: Bool = {
    if Bundle.main.executableURL?.lastPathComponent == "WeChat" { return true }
    if NSClassFromString("MMTabBar") != nil { return true }
    guard let id = Bundle.main.bundleIdentifier else { return false }
    return id == "com.tencent.xin" || id.hasPrefix("com.tencent.xin.")
        || (id.hasPrefix("com.tencent.") && id.hasSuffix(".xin"))
}()

private struct I27TBTabBarAdaptiveLayout {
    static let barHeight: CGFloat = 63
    static let douyinBarHeight: CGFloat = 54
    static let searchGap: CGFloat = 12
    static let douyinSearchGap: CGFloat = 10
    static let edgeMargin: CGFloat = 14

    // Retain the 5pt home-indicator nudge, but never place glass below the window.
    static func bottomInset(_ safeBottom: CGFloat) -> CGFloat {
        max(4, safeBottom - 5)
    }

    static func compute(barWidth: CGFloat, mainCount: Int, hasSearch: Bool, adaptive: Bool, isRTL: Bool,
                        barHeight: CGFloat = I27TBTabBarAdaptiveLayout.barHeight,
                        searchGap: CGFloat = I27TBTabBarAdaptiveLayout.searchGap) -> (mainX: CGFloat, mainWidth: CGFloat, searchX: CGFloat?, searchSize: CGFloat) {
        let maxWidth = max(barWidth - edgeMargin * 2, 0)
        guard maxWidth > 0 else { return (edgeMargin, 0, nil, barHeight) }
        if !hasSearch {
            let mainW: CGFloat
            if !adaptive || mainCount >= 5 {
                mainW = maxWidth
            } else if mainCount == 4 {
                mainW = min(maxWidth, max(308, (barWidth * 0.80).rounded()))
            } else if mainCount == 3 {
                mainW = min(maxWidth, max(264, (barWidth * 0.69).rounded()))
            } else {
                mainW = min(maxWidth, max(214, (barWidth * 0.56).rounded()))
            }
            let mainX = mainW >= maxWidth - 0.5 ? edgeMargin : ((barWidth - mainW) * 0.5).rounded()
            return (mainX, mainW, nil, barHeight)
        }
        let searchSize = barHeight
        // Slim/custom hosts can be only 200pt wide. Never manufacture space
        // for a minimum-width capsule at the expense of the trailing margin.
        let maxMain = maxWidth - searchGap - searchSize
        guard maxMain >= barHeight else { return (edgeMargin, 0, nil, searchSize) }
        let mainW: CGFloat
        if !adaptive || mainCount >= 4 {
            mainW = maxMain
        } else if mainCount == 3 {
            mainW = min(maxMain, max(246, (barWidth * 0.64).rounded()))
        } else {
            mainW = min(maxMain, max(196, (barWidth * 0.50).rounded()))
        }
        let totalW = mainW + searchGap + searchSize
        let startX = totalW >= maxWidth - 0.5 ? edgeMargin : ((barWidth - totalW) * 0.5).rounded()
        if isRTL {
            let searchX = startX
            let mainX = searchX + searchSize + searchGap
            return (mainX, mainW, searchX, searchSize)
        }
        let mainX = startX
        let searchX = mainX + mainW + searchGap
        return (mainX, mainW, searchX, searchSize)
    }
}

@MainActor private func I27TBngEffectiveIsDark(for bar: UIView) -> Bool {
    let resolved = I27TBSystemTabEffectiveStyle(bar, bar.overrideUserInterfaceStyle)
    if resolved != .unspecified { return resolved == .dark }
    return bar.traitCollection.userInterfaceStyle == .dark
}

@MainActor private func I27TBngBarIsCustomizing(_ bar: UIView) -> Bool {
    (bar as? UITabBar)?.isCustomizing ?? false
}

@MainActor private func I27TBngBarUnselectedTint(_ bar: UIView) -> UIColor? {
    (bar as? UITabBar)?.unselectedItemTintColor
}

private struct I27TBTabData: Equatable {
    let identity: ObjectIdentifier
    let nativeIndex: Int
    let title: String?
    let icon: UIImage?
    let selectedIcon: UIImage?
    let accessibility: String?
    let badge: String?
    let badgeColor: UIColor?
    let badgeImage: UIImage?
    let badgeTextColor: UIColor?
    let enabled: Bool
    let isDark: Bool
    let isSearch: Bool
    let usedTextFallback: Bool

    @MainActor init(_ item: UITabBarItem, _ control: UIView, in bar: UIView, index: Int, count: Int, selected: Bool, dark: Bool, previous: I27TBTabData?) {
        identity = ObjectIdentifier(item)
        nativeIndex = index
        isDark = dark
        let prev = previous?.isDark == dark ? previous : nil
        // Keep only metadata from this exact item if UIKit is rebuilding its button.
        let itemTitle = I27TBTabPresentation.title(item.title)
        let labelTitle = I27TBTabPresentation.title(I27TBSystemTabButtonTitle(control, item.badgeValue))
        let preferLabelForCJK: Bool = {
            guard I27TBSystemTabIsCustomTargetHost(), let lt = labelTitle, let it = itemTitle else { return false }
            let ltHasCJK = lt.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
            let itHasCJK = it.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
            return ltHasCJK && !itHasCJK
        }()
        let native = preferLabelForCJK ? labelTitle : (itemTitle ?? labelTitle)
        title = native ?? previous?.title ?? I27TBTabPresentation.shortLabel(item.accessibilityLabel)
            ?? I27TBTabPresentation.shortLabel((control as? UIControl)?.accessibilityLabel)
        let itemImage = I27TBSystemTabImageIsVisible(item.image) ? item.image : nil
        let itemSelectedImage = I27TBSystemTabImageIsVisible(item.selectedImage) ? item.selectedImage : nil
        if I27TBSystemTabIsQQHost() {
            let qqNormal = itemImage ?? I27TBSystemTabBarIconForState(bar, control, index, count, false) ?? prev?.icon
            let qqSelected = itemSelectedImage ?? I27TBSystemTabBarIconForState(bar, control, index, count, true) ?? prev?.selectedIcon ?? qqNormal
            icon = qqNormal
            selectedIcon = qqSelected
        } else {
            let needsRendered = (selected && itemSelectedImage == nil) || (!selected && itemImage == nil)
            let rendered = needsRendered ? I27TBSystemTabBarIconForTab(bar, control, index, count) : nil
            let rawIconBase = itemImage ?? (selected ? nil : rendered) ?? prev?.icon
                ?? (rendered ?? itemSelectedImage)?.withRenderingMode(.alwaysTemplate)
            let rawIcon = I27TBSystemTabIsCustomTargetHost()
                ? I27TBSystemTabSanitizeIconImage(bar, control, rawIconBase, nil, index, count, false)
                : rawIconBase
            let rawSelectedBase = itemSelectedImage ?? (selected ? rendered : nil) ?? prev?.selectedIcon
            let rawSelectedIcon = I27TBSystemTabIsCustomTargetHost()
                ? (I27TBSystemTabSanitizeIconImage(bar, control, rawSelectedBase, rawIcon, index, count, true) ?? rawIcon)
                : rawSelectedBase
            icon = I27TBngIsWeChatHost ? rawIcon?.withRenderingMode(.alwaysTemplate) : rawIcon
            selectedIcon = I27TBngIsWeChatHost ? rawSelectedIcon?.withRenderingMode(.alwaysTemplate) : rawSelectedIcon
        }
        accessibility = item.accessibilityLabel ?? (control as? UIControl)?.accessibilityLabel
        badge = I27TBSystemTabBadgeValue(bar, control, index)
        let themed = badge?.isEmpty == false && I27TBngIsWeChatHost
        badgeColor = themed ? I27TBSystemTabBadgeColor(bar, control, index, item.badgeColor, dark) : item.badgeColor
        badgeImage = themed ? I27TBSystemTabBadgeImage(bar, control, index, badge) : nil
        badgeTextColor = themed ? I27TBSystemTabBadgeTextColor(bar, control, index, dark) : nil
        enabled = item.isEnabled && I27TBSystemTabControlEnabled(control)
        isSearch = I27TBSystemTabItemIsSearch(item, control, title)
        usedTextFallback = false
    }

    @MainActor init(douyinControl control: UIView, in bar: UIView, index: Int, previous: I27TBTabData?) {
        identity = ObjectIdentifier(control)
        nativeIndex = index
        let effStyle = I27TBSystemTabEffectiveStyle(bar, bar.overrideUserInterfaceStyle)
        isDark = effStyle == .dark || (effStyle == .unspecified && bar.traitCollection.userInterfaceStyle == .dark)
        let liveBadge = I27TBSystemTabBadgeValue(bar, control, index)
        let rawTitle = I27TBTabPresentation.title(I27TBSystemTabButtonTitle(control, liveBadge))
            ?? previous?.accessibility
            ?? I27TBTabPresentation.shortLabel((control as? UIControl)?.accessibilityLabel)
        title = nil
        let textIcon = I27TBSystemTabDouyinTextIcon(bar, rawTitle) ?? previous?.icon
        icon = textIcon
        selectedIcon = textIcon
        accessibility = rawTitle
        badge = liveBadge
        badgeColor = nil
        badgeImage = nil
        badgeTextColor = nil
        enabled = I27TBSystemTabControlEnabled(control)
        isSearch = false
        usedTextFallback = false
    }

    @MainActor init(customControl control: UIView, in bar: UIView, index: Int, count: Int, selected: Bool, dark: Bool, wantsTextOnly: Bool, previous: I27TBTabData?) {
        identity = ObjectIdentifier(control)
        nativeIndex = index
        isDark = dark
        let prev = previous?.isDark == dark ? previous : nil
        let liveBadge = I27TBSystemTabBadgeValue(bar, control, index)
        let rawTitle = I27TBTabPresentation.title(I27TBSystemTabButtonTitle(control, liveBadge))
            ?? prev?.title
        if wantsTextOnly {
            title = nil
            let textIcon = I27TBSystemTabDouyinTextIcon(bar, rawTitle) ?? prev?.icon
            icon = textIcon
            selectedIcon = textIcon
            usedTextFallback = false
        } else {
            let liveIcon = I27TBSystemTabCustomIconForState(bar, control, index, count, selected)
            let otherIcon = I27TBSystemTabCustomIconForState(bar, control, index, count, !selected)
            let prevHadRealIcon = (prev != nil && prev!.usedTextFallback == false)
            let prevNormal = prevHadRealIcon ? prev?.icon : nil
            let prevSelected = prevHadRealIcon ? prev?.selectedIcon : nil
            let distinctOther = (otherIcon != nil && otherIcon !== liveIcon) ? otherIcon : nil
            var resolvedNormal: UIImage?
            var resolvedSelected: UIImage?
            if selected {
                resolvedSelected = liveIcon ?? prevSelected ?? otherIcon ?? prevNormal
                resolvedNormal = distinctOther ?? prevNormal ?? otherIcon ?? resolvedSelected
            } else {
                resolvedNormal = liveIcon ?? prevNormal ?? otherIcon ?? prevSelected
                resolvedSelected = distinctOther ?? prevSelected ?? otherIcon ?? resolvedNormal
            }
            if resolvedNormal == nil && resolvedSelected == nil, let t = rawTitle,
               let textFallback = I27TBSystemTabDouyinTextIcon(bar, t) {
                title = nil
                icon = textFallback
                selectedIcon = textFallback
                usedTextFallback = true
            } else {
                title = rawTitle
                icon = resolvedNormal
                selectedIcon = resolvedSelected
                usedTextFallback = (resolvedNormal == nil && resolvedSelected == nil)
            }
        }
        accessibility = rawTitle ?? I27TBTabPresentation.shortLabel((control as? UIControl)?.accessibilityLabel)
        badge = liveBadge
        let themed = badge?.isEmpty == false && I27TBngIsWeChatHost
        badgeColor = themed ? I27TBSystemTabBadgeColor(bar, control, index, nil, dark) : nil
        badgeImage = themed ? I27TBSystemTabBadgeImage(bar, control, index, badge) : nil
        badgeTextColor = themed ? I27TBSystemTabBadgeTextColor(bar, control, index, dark) : nil
        enabled = I27TBSystemTabControlEnabled(control)
        isSearch = false
    }

    func makeItem() -> LGTabBarItem {
        var item = LGTabBarItem(icon: icon, selectedIcon: selectedIcon, title: title)
        item.ngLabel = accessibility
        item.ngBadge = badge
        item.ngBadgeColor = badgeColor
        item.ngBadgeImage = badgeImage
        item.ngBadgeTextColor = badgeTextColor
        item.ngEnabled = enabled
        return item
    }
}

@MainActor private final class I27TBSystemTabsPresentationTicker: NSObject {
    weak var state: I27TBSystemTabsState?
    @objc func step() { state?.syncPresentation() }
}

@MainActor private final class I27TBSystemTabsState {
    weak var native: UIView?
    let glass = LGTabBar(frame: .zero)
    let nativeMask = CALayer()
    private var isDetached = false
    private var fallbackWork: DispatchWorkItem?
    private var activationWork: DispatchWorkItem?
    var data: [I27TBTabData] = []
    var mainData: [I27TBTabData] = []
    var searchButton: LGSearchGlassButton?
    var searchNativeIndex: Int?
    var isDouyinPlusAction = false
    var searchHostFrame: CGRect = .zero
    private var searchHostOffset: CGPoint = .zero
    private var hasSearchHostOffset = false
    private var lastSearchSyncFrame: CGRect = .null
    private var lastStandaloneSearchSetting = false
    private var lastAdaptiveWidthSetting = false
    private var lastHiddenMask: UInt32 = 0
    private var nextTextFallbackRetry: TimeInterval = 0
    private var lastIsSearchSelected = false
    private var lastPeriodicDouyinPlus = false
    private var lastPeriodicDouyinSelected: ObjectIdentifier?
    private var lastPeriodicDouyinSnapshot: [(id: ObjectIdentifier, title: String?, badge: String?, enabled: Bool)] = []
    var timer: Timer?
    var scrollSample: [ObjectIdentifier: CGPoint] = [:]
    var activationPending = false
    var refreshTick = 0
    private(set) var isPresented = false
    private var metalPresented = false
    private var generation: UInt64 = 0
    private var presentationLink: CADisplayLink?
    private var presentationTicker: I27TBSystemTabsPresentationTicker?
    private var lastSyncFrame: CGRect = .null
    private var hostOffset: CGPoint = .zero
    private var hasHostOffset = false
    private var idlePresentationFrames = 0
    private var transitionTrackUntil: TimeInterval = 0
    private var isBackgrounded = false
    private var pendingDeferredUpdate = false
    private var inTabActivation = false
    private var lastSafeBottom: CGFloat = -1
    private var lastRTL = false
    private var lastPeriodicBounds: CGRect = .null
    private var lastPeriodicFrame: CGRect = .null
    private var lastPeriodicTransform: CGAffineTransform = .identity
    private var lastPeriodicHidden = false
    private var lastPeriodicAlpha: CGFloat = -1
    private var lastPeriodicCustomizing = false
    private var lastPeriodicUserInteraction = true
    private var lastPeriodicSelected: ObjectIdentifier?
    private var lastPeriodicTint: UIColor?
    private var lastPeriodicUnselectedTint: UIColor?
    private var lastPeriodicDark = false
    private var lastPeriodicQQThemeRevision: UInt = 0
    private var lastPeriodicItemSnapshot: [(id: ObjectIdentifier, title: String?, badge: String?, badgeColor: UIColor?, accessibility: String?, enabled: Bool, image: ObjectIdentifier?, selectedImage: ObjectIdentifier?)] = []

    init(_ bar: UIView) {
        native = bar
        nativeMask.backgroundColor = UIColor.clear.cgColor
        glass.autoresizingMask = []
        let isDouyin = I27TBSystemTabIsDouyinBar(bar)
        let isCustom = I27TBSystemTabIsCustomBar(bar)
        let isSlim = isDouyin || (isCustom && I27TBSystemTabCustomBarIsSlim(bar))
        glass.barHeight = isSlim ? I27TBTabBarAdaptiveLayout.douyinBarHeight : I27TBTabBarAdaptiveLayout.barHeight
        glass.ngUseHostPosition = true
        glass.ngDeferDragActivation = I27TBngIsWeChatHost || I27TBSystemTabIsQQHost() || isDouyin || isCustom
        glass.ngActivateNative = { [weak self] index in self?.activate(index) }
        glass.ngOnInteractionEnded = { [weak self] in
            guard let self, self.pendingDeferredUpdate else { return }
            self.pendingDeferredUpdate = false
            guard self.canUpdate(), let bar = self.native else { return }
            DispatchQueue.main.async { [weak self, weak bar] in
                guard let self, let bar, self.canUpdate(), !self.glass.ngHostIsInteracting else { return }
                I27TBSystemTabsBridge.update(bar)
            }
        }
        if isDouyin {
            I27TBSystemTabAttachDouyinSameTabTap(
                glass,
                bar,
                { [weak self] in self?.glass.selectedIndex ?? -1 },
                { [weak self] in self?.glass.ngHostIsInteracting ?? false }
            )
        } else if isCustom {
            I27TBSystemTabAttachCustomGestures(glass, bar)
        }
    }

    func markDeferredUpdate() {
        pendingDeferredUpdate = true
    }

    func reparentGlass(to parent: UIView, above anchor: UIView?) {
        let preserve = (glass.window != nil && glass.window === parent.window)
            || ((glass.ngHostIsInteracting || inTabActivation) && parent.window != nil)
        if preserve { glass.ngBeginReparenting() }
        defer { if preserve { glass.ngEndReparenting() } }
        glass.removeFromSuperview()
        if let anchor {
            parent.insertSubview(glass, aboveSubview: anchor)
        } else {
            parent.addSubview(glass)
        }
        if let search = searchButton {
            search.removeFromSuperview()
            parent.insertSubview(search, aboveSubview: glass)
        }
    }

    private func setMainSelectionPillHidden(_ hidden: Bool) {
        glass.ngSetSelectionPillHidden(hidden)
    }

    // Display-link updates, reattachment and hit-test repair all use the same
    // composition: the bar may further restrict, never override, native state.
    @discardableResult
    private func syncSearchState(opacity: CGFloat, interactive: Bool) -> Bool {
        guard let button = searchButton else { return false }
        let target = opacity * (button.isEnabledState ? 1 : 0.45)
        let wasInteractive = button.isUserInteractionEnabled
        button.syncHostInteraction(interactive)
        let changed = abs(button.alpha - target) > 0.001
        if changed { UIView.performWithoutAnimation { button.alpha = target } }
        return changed || wasInteractive != button.isUserInteractionEnabled
    }

    private func teardownSearchButton() {
        glass.ngSetMergedSearchRect(nil)
        if let search = searchButton {
            search.onFlexChanged = nil
            search.onActivate = nil
            search.removeFromSuperview()
            searchButton = nil
        }
        searchNativeIndex = nil
        isDouyinPlusAction = false
        searchHostFrame = .zero
        searchHostOffset = .zero
        hasSearchHostOffset = false
        lastSearchSyncFrame = .null
        if lastIsSearchSelected {
            lastIsSearchSelected = false
            setMainSelectionPillHidden(false)
        }
    }

    private func ensureSearchButtonMounted(in parent: UIView) -> LGSearchGlassButton {
        if let existing = searchButton {
            if existing.superview !== parent {
                existing.removeFromSuperview()
                if glass.superview === parent {
                    parent.insertSubview(existing, aboveSubview: glass)
                } else {
                    parent.addSubview(existing)
                }
            }
            return existing
        }
        let created = LGSearchGlassButton(frame: .zero)
        created.onActivate = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isPresented, self.canUpdate(),
                      self.searchButton?.isEnabledState == true,
                      self.searchButton?.isUserInteractionEnabled == true else { return }
                if self.isDouyinPlusAction {
                    if let bar = self.native {
                        if I27TBSystemTabIsDouyinBar(bar) {
                            _ = I27TBActivateDouyinPlusButton(bar)
                        } else if I27TBSystemTabIsCustomBar(bar) {
                            _ = I27TBActivateCustomPlusButton(bar)
                        }
                    }
                    return
                }
                guard let idx = self.searchNativeIndex else { return }
                _ = self.activate(idx)
            }
        }
        created.onFlexChanged = { [weak self, weak created] localRect, light in
            MainActor.assumeIsolated {
                guard let self, let btn = created else { return }
                let sFrame = btn.frame
                let gFrame = self.glass.frame
                let searchInGlass = CGRect(
                    x: (sFrame.minX - gFrame.minX) + localRect.minX,
                    y: (sFrame.minY - gFrame.minY) + localRect.minY,
                    width: localRect.width,
                    height: localRect.height
                )
                self.glass.ngSetMergedSearchRect(searchInGlass, light: light, searchView: btn)
            }
        }
        searchButton = created
        if glass.superview === parent {
            parent.insertSubview(created, aboveSubview: glass)
        } else {
            parent.addSubview(created)
        }
        return created
    }

    deinit {
        timer?.invalidate()
        presentationLink?.invalidate()
        fallbackWork?.cancel()
        activationWork?.cancel()
    }

    private func canUpdate() -> Bool {
        !isDetached && Thread.isMainThread && !I27TBSystemTabIsCapturing()
    }

    private func hasActiveAnimation(on bar: UIView, upTo win: UIWindow) -> Bool {
        let maxDepth = I27TBSystemTabIsQQHost() ? 12 : 6
        var layer: CALayer? = bar.layer
        var depth = 0
        while let current = layer, depth < maxDepth {
            if let keys = current.animationKeys(), !keys.isEmpty { return true }
            if current === win.layer { break }
            layer = current.superlayer
            depth += 1
        }
        return false
    }

    private func hasAncestorPresentationOffset(for parent: UIView, upTo win: UIWindow) -> Bool {
        let maxDepth = I27TBSystemTabIsQQHost() ? 12 : 6
        var view: UIView? = parent
        var depth = 0
        while let current = view, depth < maxDepth {
            if current === win { break }
            let model = current.layer
            if let pres = model.presentation(),
               pres.frame.origin != model.frame.origin || abs(pres.opacity - model.opacity) > 0.001 {
                return true
            }
            if let keys = model.animationKeys(), !keys.isEmpty { return true }
            view = current.superview
            depth += 1
        }
        return false
    }

    private func resolvedHostParent(for bar: UIView) -> (parent: UIView, qqPinned: Bool)? {
        if I27TBSystemTabIsQQHost(), let preferred = I27TBSystemTabPreferredHostView(bar) {
            return (preferred, true)
        }
        guard let parent = bar.superview else { return nil }
        return (parent, false)
    }

    private func qqPinnedFrames(in host: UIView, window win: UIWindow, bar: UIView) -> (main: CGRect, search: CGRect?) {
        let safeBottom = (host.window ?? win).safeAreaInsets.bottom
        let hasSearch = searchNativeIndex != nil
        let tabItemsCount = (bar as? UITabBar)?.items?.count ?? 2
        let mainCount = mainData.isEmpty ? max(tabItemsCount - (hasSearch ? 1 : 0), 2) : mainData.count
        let isRTL = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let layout = I27TBTabBarAdaptiveLayout.compute(
            barWidth: host.bounds.width,
            mainCount: mainCount,
            hasSearch: hasSearch,
            adaptive: I27TBAdaptiveWidthEnabled(),
            isRTL: isRTL
        )
        guard layout.mainWidth > 0, host.bounds.height > 0 else {
            return (glass.ngHostFrame, hasSearch && !searchHostFrame.isEmpty ? searchHostFrame : nil)
        }
        let y = host.bounds.maxY - I27TBTabBarAdaptiveLayout.bottomInset(safeBottom) - I27TBTabBarAdaptiveLayout.barHeight
        let mainRect = CGRect(x: layout.mainX, y: y, width: layout.mainWidth, height: I27TBTabBarAdaptiveLayout.barHeight)
        let searchRect = layout.searchX.map { CGRect(x: $0, y: y, width: layout.searchSize, height: I27TBTabBarAdaptiveLayout.barHeight) }
        return (mainRect, searchRect)
    }

    private func qqPinnedFrame(in host: UIView, window win: UIWindow) -> CGRect {
        guard let bar = native else {
            let safeBottom = (host.window ?? win).safeAreaInsets.bottom
            let width = max(host.bounds.width - 28, 0)
            guard width > 0, host.bounds.height > 0 else { return glass.ngHostFrame }
            let y = host.bounds.maxY - I27TBTabBarAdaptiveLayout.bottomInset(safeBottom) - 63
            return CGRect(x: 14, y: y, width: width, height: 63)
        }
        return qqPinnedFrames(in: host, window: win, bar: bar).main
    }

    func barRelativeSearchFrame(for bar: UIView) -> CGRect {
        guard let search = searchButton else { return .zero }
        if I27TBSystemTabIsQQHost(), let sp = search.superview, sp !== bar.superview,
           let sWin = search.window, sWin === bar.window, !search.frame.isEmpty {
            let mapped = bar.convert(search.frame, from: sp)
            if mapped.width > 0, mapped.height > 0, abs(mapped.minX) <= max(bar.bounds.width, 1) {
                return mapped
            }
        }
        if hasSearchHostOffset, !searchHostFrame.isEmpty {
            return CGRect(origin: searchHostOffset, size: searchHostFrame.size)
        }
        if let parent = bar.superview, search.superview === parent, !search.frame.isEmpty {
            let f = search.frame
            let dx = f.minX - bar.frame.minX
            let dy = f.minY - bar.frame.minY
            if abs(dx) <= max(bar.bounds.width, 1) {
                return CGRect(x: dx, y: dy, width: f.width, height: f.height)
            }
        }
        if !searchHostFrame.isEmpty {
            return CGRect(x: searchHostFrame.minX - bar.frame.minX,
                          y: searchHostFrame.minY - bar.frame.minY,
                          width: searchHostFrame.width, height: searchHostFrame.height)
        }
        return .zero
    }

    private func searchPresentationTarget(for bar: UIView) -> CGRect? {
        guard searchButton != nil, !searchHostFrame.isEmpty else { return nil }
        let model = bar.layer
        let presentation = model.presentation()
        if presentation == nil, let keys = model.animationKeys(), !keys.isEmpty {
            let held = (!lastSearchSyncFrame.isNull && !lastSearchSyncFrame.isEmpty) ? lastSearchSyncFrame : searchButton?.frame ?? searchHostFrame
            if !held.isEmpty { return held }
        }
        let origin = presentation?.frame.origin ?? model.frame.origin
        let dx = origin.x - model.frame.minX
        let dy = origin.y - model.frame.minY
        let baseOrigin = hasSearchHostOffset
            ? CGPoint(x: bar.frame.minX + searchHostOffset.x, y: bar.frame.minY + searchHostOffset.y)
            : searchHostFrame.origin
        var target = CGRect(x: baseOrigin.x + dx, y: baseOrigin.y + dy,
                            width: searchHostFrame.width, height: searchHostFrame.height)
        if I27TBSystemTabIsQQHost(), target.minY < searchHostFrame.minY - 40 {
            target.origin.y = searchHostFrame.minY
        }
        return target
    }

    private func isOffscreen(_ target: CGRect, parent: UIView, in win: UIWindow) -> Bool {
        guard !target.isEmpty else { return false }
        if win.bounds.intersects(parent.convert(target, to: win)) { return false }
        if hasAncestorPresentationOffset(for: parent, upTo: win) { return false }
        return true
    }

    func barRelativeOverlayFrame(for bar: UIView) -> CGRect {
        if I27TBSystemTabIsQQHost(), let sp = glass.superview, sp !== bar.superview,
           let gWin = glass.window, gWin === bar.window, !glass.frame.isEmpty {
            let mapped = bar.convert(glass.frame, from: sp)
            if mapped.width > 0, mapped.height > 0, abs(mapped.minX) <= max(bar.bounds.width, 1) {
                return mapped
            }
        }
        if hasHostOffset, !glass.ngHostFrame.isEmpty {
            return CGRect(origin: hostOffset, size: glass.ngHostFrame.size)
        }
        if let parent = bar.superview, glass.superview === parent, !glass.frame.isEmpty {
            let f = glass.frame
            let dx = f.minX - bar.frame.minX
            let dy = f.minY - bar.frame.minY
            if abs(dx) <= max(bar.bounds.width, 1) {
                return CGRect(x: dx, y: dy, width: f.width, height: f.height)
            }
        }
        if !glass.ngHostFrame.isEmpty {
            let dx = glass.ngHostFrame.minX - bar.frame.minX
            let dy = glass.ngHostFrame.minY - bar.frame.minY
            if abs(dx) <= max(bar.bounds.width, 1) {
                return CGRect(x: dx, y: dy, width: glass.ngHostFrame.width, height: glass.ngHostFrame.height)
            }
        }
        return CGRect(x: 14, y: 0, width: max(bar.bounds.width - 28, 0), height: 63)
    }

    @discardableResult
    private func ensureMountedAbove(_ bar: UIView) -> Bool {
        guard let resolved = resolvedHostParent(for: bar) else { return false }
        let parent = resolved.parent
        let secondary = I27TBSystemTabSecondaryHostView(bar)
        let secondaryInParent = secondary?.superview === parent ? secondary : nil
        let barInParent = bar.superview === parent
        var moved = false
        if glass.superview !== parent {
            reparentGlass(to: parent, above: secondaryInParent ?? (barInParent ? bar : nil))
            return true
        }
        if !barInParent && secondaryInParent == nil {
            if parent.subviews.last !== glass && (searchButton == nil || parent.subviews.last !== searchButton) {
                parent.bringSubviewToFront(glass)
                moved = true
            }
        } else {
            let siblings = parent.subviews
            let barIndex = barInParent ? (siblings.firstIndex(where: { $0 === bar }) ?? -1) : -1
            let secIndex = secondaryInParent.flatMap { s in siblings.firstIndex(where: { $0 === s }) } ?? -1
            let topNativeIndex = max(barIndex, secIndex)
            if topNativeIndex >= 0,
               let replacementIndex = siblings.firstIndex(where: { $0 === glass }),
               replacementIndex <= topNativeIndex {
                let anchor = (secIndex > barIndex ? secondaryInParent : nil) ?? bar
                parent.insertSubview(glass, aboveSubview: anchor)
                moved = true
            }
        }
        if let search = searchButton {
            if search.superview !== parent {
                search.removeFromSuperview()
                parent.insertSubview(search, aboveSubview: glass)
                moved = true
            } else {
                let siblings = parent.subviews
                let glassIdx = siblings.firstIndex(where: { $0 === glass }) ?? -1
                let searchIdx = siblings.firstIndex(where: { $0 === search }) ?? -1
                if glassIdx >= 0 && searchIdx <= glassIdx {
                    parent.insertSubview(search, aboveSubview: glass)
                    moved = true
                }
            }
        }
        return moved
    }

    private func presentationFrame(for bar: UIView) -> (target: CGRect, opacity: CGFloat, matchesModel: Bool) {
        let model = bar.layer
        let presentation = model.presentation()
        if presentation == nil, let keys = model.animationKeys(), !keys.isEmpty {
            let held = (!lastSyncFrame.isNull && !lastSyncFrame.isEmpty) ? lastSyncFrame : glass.frame
            if !held.isEmpty {
                let heldOpacity = glass.isHidden ? CGFloat(model.opacity) : max(glass.alpha, CGFloat(model.opacity))
                return (held, heldOpacity, false)
            }
        }
        let origin = presentation?.frame.origin ?? model.frame.origin
        let opacity = CGFloat(presentation?.opacity ?? model.opacity)
        let dx = origin.x - model.frame.minX
        let dy = origin.y - model.frame.minY
        let baseOrigin = hasHostOffset
            ? CGPoint(x: bar.frame.minX + hostOffset.x, y: bar.frame.minY + hostOffset.y)
            : glass.ngHostFrame.origin
        var target = CGRect(x: baseOrigin.x + dx, y: baseOrigin.y + dy,
                            width: glass.ngHostFrame.width, height: glass.ngHostFrame.height)
        if I27TBSystemTabIsQQHost(), !glass.ngHostFrame.isEmpty,
           target.minY < glass.ngHostFrame.minY - 40 {
            target.origin.y = glass.ngHostFrame.minY
        }
        let matchesModel = origin == model.frame.origin && abs(opacity - CGFloat(model.opacity)) <= 0.001
        return (target, opacity, matchesModel)
    }

    /// UIKit animates pushes and pops on the bar's presentation layer while the
    /// model frame is already final. Following it per frame keeps the replacement
    /// bar glued to the real bar instead of hanging behind or flashing into view.
    /// Automatically pauses once settled so idle pages and backgrounded apps do
    /// not run a 60 Hz display link.
    private func startPresentationTracking() {
        guard canUpdate(), !isBackgrounded, UIApplication.shared.applicationState != .background else { return }
        idlePresentationFrames = 0
        guard presentationLink == nil else { return }
        let ticker = I27TBSystemTabsPresentationTicker()
        ticker.state = self
        let link = CADisplayLink(target: ticker, selector: Selector("step"))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        } else {
            link.preferredFramesPerSecond = 60
        }
        link.add(to: .main, forMode: .common)
        presentationTicker = ticker
        presentationLink = link
    }

    private func stopPresentationTracking() {
        presentationLink?.invalidate()
        presentationLink = nil
        presentationTicker = nil
        lastSyncFrame = .null
        lastSearchSyncFrame = .null
        idlePresentationFrames = 0
    }

    func wakePresentation(forDuration duration: TimeInterval = 0) {
        guard canUpdate(), isPresented, !isBackgrounded,
              UIApplication.shared.applicationState != .background else { return }
        if duration > 0 {
            let until = ProcessInfo.processInfo.systemUptime + duration
            if until > transitionTrackUntil { transitionTrackUntil = until }
        }
        syncPresentation()
        startPresentationTracking()
    }

    var isPresentationTrackingActive: Bool { presentationLink != nil }

    fileprivate func syncPresentation() {
        if isBackgrounded && UIApplication.shared.applicationState != .background {
            isBackgrounded = false
        }
        guard canUpdate(), !isBackgrounded, UIApplication.shared.applicationState != .background else {
            stopPresentationTracking()
            return
        }
        guard let bar = native else {
            stopPresentationTracking()
            glass.isHidden = true
            glass.isUserInteractionEnabled = false
            searchButton?.isHidden = true
            searchButton?.syncHostInteraction(false)
            return
        }
        if (!I27TBSystemTabIsQQHost() || (glass.window != nil && I27TBSystemTabTransitionState(bar) == 0)),
           glass.ngHostIsInteracting {
            if I27TBSystemTabUsesChildMasking(bar) {
                if bar.layer.mask === nativeMask {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    bar.layer.mask = nil
                    CATransaction.commit()
                }
                I27TBSystemTabSyncChildMasks(bar, true)
            } else if bar.layer.mask !== nativeMask || nativeMask.frame != bar.bounds {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                if bar.layer.mask !== nativeMask { bar.layer.mask = nativeMask }
                if nativeMask.frame != bar.bounds { nativeMask.frame = bar.bounds }
                CATransaction.commit()
            }
            I27TBSystemTabSyncSecondaryMask(bar, true)
            idlePresentationFrames += 1
            if idlePresentationFrames >= 2 {
                stopPresentationTracking()
            }
            return
        }
        guard let resolved = resolvedHostParent(for: bar), let win = bar.window else {
            if I27TBSystemTabIsQQHost(),
               let preferred = I27TBSystemTabPreferredHostView(bar),
               glass.superview === preferred,
               I27TBSystemTabTransitionState(bar) != 0 {
                stopPresentationTracking()
                glass.isUserInteractionEnabled = false
                searchButton?.syncHostInteraction(false)
                return
            }
            stopPresentationTracking()
            glass.isHidden = true
            glass.isUserInteractionEnabled = false
            searchButton?.isHidden = true
            searchButton?.syncHostInteraction(false)
            return
        }
        let parent = resolved.parent
        var changed = ensureMountedAbove(bar)
        guard glass.superview === parent else {
            stopPresentationTracking()
            glass.isHidden = true
            glass.isUserInteractionEnabled = false
            searchButton?.isHidden = true
            searchButton?.syncHostInteraction(false)
            return
        }
        let targetFrame: CGRect
        let targetSearchFrame: CGRect?
        let targetOpacity: CGFloat
        let hidden: Bool
        let interactive: Bool
        let matchesModel: Bool
        let keepTracking: Bool
        if resolved.qqPinned {
            let tState = I27TBSystemTabTransitionState(bar)
            let pinned = qqPinnedFrames(in: parent, window: win, bar: bar)
            targetFrame = pinned.main
            targetSearchFrame = pinned.search
            if tState != 0 {
                hidden = false
                targetOpacity = 1
                interactive = false
            } else {
                let barOpacity = CGFloat(bar.layer.presentation()?.opacity ?? bar.layer.opacity)
                hidden = bar.isHidden || I27TBngBarIsCustomizing(bar) || I27TBSystemTabSecondaryHidden(bar) || barOpacity <= 0.005
                targetOpacity = barOpacity
                interactive = !hidden && bar.isUserInteractionEnabled
            }
            matchesModel = tState != 1
            keepTracking = tState == 1 || ProcessInfo.processInfo.systemUptime < transitionTrackUntil
        } else {
            let info = presentationFrame(for: bar)
            let offscreen = isOffscreen(info.target, parent: parent, in: win)
            hidden = bar.isHidden || I27TBngBarIsCustomizing(bar) || I27TBSystemTabSecondaryHidden(bar) || info.opacity <= 0.005 || offscreen
            targetFrame = info.target
            targetSearchFrame = searchPresentationTarget(for: bar)
            targetOpacity = info.opacity
            interactive = !hidden && bar.isUserInteractionEnabled
            matchesModel = info.matchesModel
            keepTracking = ProcessInfo.processInfo.systemUptime < transitionTrackUntil || hasActiveAnimation(on: bar, upTo: win)
        }
        let childMasked = I27TBSystemTabUsesChildMasking(bar)
        let needHidden = glass.isHidden != hidden
        let needAlpha = !hidden && abs(glass.alpha - targetOpacity) > 0.001
        let needFrame = !hidden && !glass.ngHostIsInteracting && !targetFrame.isEmpty && (lastSyncFrame != targetFrame || glass.frame != targetFrame)
        let needMask = childMasked ? (bar.layer.mask === nativeMask) : (bar.layer.mask !== nativeMask)
        let needMaskFrame = !childMasked && nativeMask.frame != bar.bounds
        let search = searchButton
        let needSearchHidden = search != nil && search!.isHidden != hidden
        let needSearchFrame = search != nil && !hidden && targetSearchFrame != nil && !targetSearchFrame!.isEmpty &&
            (lastSearchSyncFrame != targetSearchFrame! || search!.frame != targetSearchFrame!)
        if needHidden || needAlpha || needFrame || needMask || needMaskFrame ||
           needSearchHidden || needSearchFrame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if needFrame {
                if resolved.qqPinned && glass.ngHostFrame != targetFrame {
                    glass.ngHostFrame = targetFrame
                }
                glass.frame = targetFrame
                lastSyncFrame = targetFrame
            }
            if needAlpha { glass.alpha = targetOpacity }
            if needHidden { glass.isHidden = hidden }
            if let search {
                if needSearchFrame, let sf = targetSearchFrame {
                    if resolved.qqPinned && searchHostFrame != sf { searchHostFrame = sf }
                    search.frame = sf
                    lastSearchSyncFrame = sf
                }
                if needSearchHidden { search.isHidden = hidden }
            }
            if needMask { bar.layer.mask = childMasked ? nil : nativeMask }
            if needMaskFrame { nativeMask.frame = bar.bounds }
            CATransaction.commit()
            changed = true
        }
        if hidden && !inTabActivation && glass.ngHostIsInteracting {
            glass.ngCancelInteractionIfNeeded()
        }
        if glass.isUserInteractionEnabled != interactive {
            glass.isUserInteractionEnabled = interactive
            changed = true
        }
        if syncSearchState(opacity: targetOpacity, interactive: interactive) { changed = true }
        if timer == nil {
            startMetadataTimer(mount: generation)
        }
        if childMasked {
            I27TBSystemTabUnwatchBarLayer(bar)
            I27TBSystemTabSyncChildMasks(bar, true)
        } else {
            I27TBSystemTabWatchBarLayer(bar, nativeMask)
        }
        I27TBSystemTabSyncSecondaryMask(bar, true)

        if changed || !matchesModel || keepTracking {
            idlePresentationFrames = 0
        } else {
            idlePresentationFrames += 1
            if idlePresentationFrames >= 6 {
                stopPresentationTracking()
            }
        }
    }

    func repairForTouch(_ bar: UIView) {
        guard canUpdate(), isPresented, let resolved = resolvedHostParent(for: bar), let win = bar.window else { return }
        let parent = resolved.parent
        if isBackgrounded && UIApplication.shared.applicationState != .background {
            isBackgrounded = false
        }
        if activationWork == nil { activationPending = false }
        syncPresentation()
        // If presentation layer lags a non-animated opacity/frame restore by 1 commit,
        // trust the live visible model on touch so the first tap never drops.
        if resolved.qqPinned {
            if glass.superview === parent, I27TBSystemTabTransitionState(bar) == 0,
               !bar.isHidden, !I27TBngBarIsCustomizing(bar), !I27TBSystemTabSecondaryHidden(bar),
               bar.alpha > 0.01, bar.isUserInteractionEnabled {
                let pinned = qqPinnedFrames(in: parent, window: win, bar: bar)
                let target = pinned.main
                if !target.isEmpty {
                    if glass.isHidden { glass.isHidden = false }
                    if glass.alpha != bar.alpha { glass.alpha = bar.alpha }
                    if !glass.ngHostIsInteracting && glass.frame != target {
                        glass.ngHostFrame = target
                        glass.frame = target
                        lastSyncFrame = target
                    }
                    if !glass.isUserInteractionEnabled { glass.isUserInteractionEnabled = true }
                }
                if let search = searchButton, let sf = pinned.search, !sf.isEmpty {
                    if search.isHidden { search.isHidden = false }
                    syncSearchState(opacity: bar.alpha, interactive: bar.isUserInteractionEnabled)
                    if search.frame != sf {
                        searchHostFrame = sf
                        search.frame = sf
                        lastSearchSyncFrame = sf
                    }
                }
            }
        } else if glass.superview === parent, !bar.isHidden, !I27TBngBarIsCustomizing(bar),
                  bar.alpha > 0.01, bar.isUserInteractionEnabled,
                  (bar.layer.animationKeys()?.isEmpty ?? true) {
            let baseOrigin = hasHostOffset
                ? CGPoint(x: bar.frame.minX + hostOffset.x, y: bar.frame.minY + hostOffset.y)
                : glass.ngHostFrame.origin
            let modelTarget = CGRect(origin: baseOrigin, size: glass.ngHostFrame.size)
            if !modelTarget.isEmpty && win.bounds.intersects(parent.convert(modelTarget, to: win)) {
                if glass.isHidden { glass.isHidden = false }
                if glass.alpha != bar.alpha { glass.alpha = bar.alpha }
                if !glass.ngHostIsInteracting && glass.frame != modelTarget {
                    glass.frame = modelTarget
                    lastSyncFrame = modelTarget
                }
                if !glass.isUserInteractionEnabled { glass.isUserInteractionEnabled = true }
                if let search = searchButton, !searchHostFrame.isEmpty {
                    let sOrigin = hasSearchHostOffset
                        ? CGPoint(x: bar.frame.minX + searchHostOffset.x, y: bar.frame.minY + searchHostOffset.y)
                        : searchHostFrame.origin
                    let sTarget = CGRect(origin: sOrigin, size: searchHostFrame.size)
                    if search.isHidden { search.isHidden = false }
                    syncSearchState(opacity: bar.alpha, interactive: bar.isUserInteractionEnabled)
                    if search.frame != sTarget {
                        search.frame = sTarget
                        lastSearchSyncFrame = sTarget
                    }
                }
            }
        }
        glass.ngHealStuckInteraction()
    }

    func recordOffscreenPosition(for bar: UIView) {
        lastPeriodicBounds = bar.bounds
        lastPeriodicFrame = bar.frame
        lastPeriodicHidden = bar.isHidden
        lastPeriodicAlpha = bar.alpha
        lastPeriodicUserInteraction = bar.isUserInteractionEnabled
    }

    private func startMetadataTimer(mount: UInt64) {
        guard timer == nil, canUpdate(), isPresented, !isBackgrounded,
              UIApplication.shared.applicationState != .background else { return }
        let hosted = glass.ngUseHostPosition
        let interval: TimeInterval = hosted ? 1.0 : (1.0 / 12)
        let next = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.canUpdate(), !self.isBackgrounded, self.generation == mount,
                      let bar = self.native, !self.glass.ngHostIsInteracting else { return }
                if hosted && !self.needsPeriodicUpdate(for: bar) { return }
                I27TBSystemTabsBridge.update(bar)
            }
        }
        next.tolerance = hosted ? 0.25 : 0.02
        // Use .default mode in hosted apps so idle metadata polling never fires
        // mid-scroll (UITrackingRunLoopMode) while other tweaks hook UIView/CALayer;
        // live tab/transition changes are still tracked immediately via hooks + presentationLink.
        RunLoop.main.add(next, forMode: hosted ? .default : .common)
        timer = next
    }

    private func recordPeriodicSnapshot(for bar: UIView) {
        let tabBar = bar as? UITabBar
        lastPeriodicBounds = bar.bounds
        lastPeriodicFrame = bar.frame
        lastSafeBottom = bar.window?.safeAreaInsets.bottom ?? 0
        lastRTL = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        lastPeriodicTransform = bar.transform
        lastPeriodicHidden = bar.isHidden
        lastPeriodicAlpha = bar.alpha
        lastPeriodicCustomizing = I27TBngBarIsCustomizing(bar)
        lastPeriodicUserInteraction = bar.isUserInteractionEnabled
        lastPeriodicSelected = tabBar?.selectedItem.map(ObjectIdentifier.init)
        lastPeriodicTint = bar.tintColor
        lastPeriodicUnselectedTint = I27TBngBarUnselectedTint(bar)
        lastPeriodicDark = I27TBngEffectiveIsDark(for: bar)
        lastPeriodicQQThemeRevision = I27TBSystemTabQQThemeRevision()
        let isDouyin = I27TBSystemTabIsDouyinBar(bar)
        let isCustom = I27TBSystemTabIsCustomBar(bar)
        if isDouyin || isCustom {
            let buttons = I27TBSystemTabControls(bar, 0) ?? []
            let selIdx = I27TBSystemTabSelectedIndex(bar, buttons)
            lastPeriodicDouyinPlus = isDouyin ? (I27TBSystemTabDouyinPlusButton(bar) != nil) : (I27TBSystemTabCustomPlusButton(bar) != nil)
            lastPeriodicDouyinSelected = (selIdx >= 0 && selIdx < buttons.count) ? ObjectIdentifier(buttons[selIdx]) : nil
            lastPeriodicDouyinSnapshot = buttons.enumerated().map { idx, btn in
                let b = I27TBSystemTabBadgeValue(bar, btn, idx)
                let t = I27TBTabPresentation.title(I27TBSystemTabButtonTitle(btn, b))
                return (ObjectIdentifier(btn), t, b, I27TBSystemTabControlEnabled(btn))
            }
            lastPeriodicItemSnapshot.removeAll()
        } else {
            lastPeriodicDouyinPlus = false
            lastPeriodicDouyinSelected = nil
            lastPeriodicDouyinSnapshot.removeAll()
            lastPeriodicItemSnapshot = (tabBar?.items ?? []).map {
                (ObjectIdentifier($0), $0.title, $0.badgeValue, $0.badgeColor, $0.accessibilityLabel, $0.isEnabled,
                 $0.image.map(ObjectIdentifier.init), $0.selectedImage.map(ObjectIdentifier.init))
            }
        }
    }

    func needsPeriodicUpdate(for bar: UIView) -> Bool {
        if I27TBStandaloneSearchEnabled() != lastStandaloneSearchSetting ||
           I27TBAdaptiveWidthEnabled() != lastAdaptiveWidthSetting ||
           I27TBHiddenTabMask() != lastHiddenMask { return true }
        guard let win = bar.window, let resolved = resolvedHostParent(for: bar) else { return true }
        if win.safeAreaInsets.bottom != lastSafeBottom || lastRTL != (bar.effectiveUserInterfaceLayoutDirection == .rightToLeft) { return true }
        let parent = resolved.parent
        guard glass.superview === parent else { return true }
        if let search = searchButton, search.superview !== parent { return true }
        if parent.subviews.last !== glass && (searchButton == nil || parent.subviews.last !== searchButton) {
            let barInParent = bar.superview === parent
            let secView = I27TBSystemTabSecondaryHostView(bar)
            let secInParent = secView?.superview === parent ? secView : nil
            if !barInParent && secInParent == nil { return true }
            let siblings = parent.subviews
            let barIndex = barInParent ? (siblings.firstIndex(where: { $0 === bar }) ?? -1) : -1
            let secIndex = secInParent.flatMap { s in siblings.firstIndex(where: { $0 === s }) } ?? -1
            let topNativeIndex = max(barIndex, secIndex)
            if topNativeIndex >= 0,
               let replacementIndex = siblings.firstIndex(where: { $0 === glass }),
               replacementIndex <= topNativeIndex { return true }
        }
        if !I27TBSystemTabUsesChildMasking(bar),
           (bar.layer.mask !== nativeMask || nativeMask.frame != bar.bounds) { return true }
        if resolved.qqPinned {
            let tState = I27TBSystemTabTransitionState(bar)
            let target = qqPinnedFrame(in: parent, window: win)
            if tState != 0 {
                if glass.isHidden || glass.isUserInteractionEnabled || abs(glass.alpha - 1) > 0.005 { return true }
                if !target.isEmpty && glass.frame != target { return true }
                if tState == 1 { startPresentationTracking() }
                return false
            }
            let barOpacity = CGFloat(bar.layer.presentation()?.opacity ?? bar.layer.opacity)
            let expectedHidden = bar.isHidden || I27TBngBarIsCustomizing(bar) || I27TBSystemTabSecondaryHidden(bar) || barOpacity <= 0.005
            let expectedInteractive = !expectedHidden && bar.isUserInteractionEnabled
            if glass.isHidden != expectedHidden || glass.isUserInteractionEnabled != expectedInteractive { return true }
            if !expectedHidden {
                if abs(glass.alpha - barOpacity) > 0.005 { return true }
                if !target.isEmpty && glass.frame != target { return true }
            }
        } else {
            let info = presentationFrame(for: bar)
            let offscreen = isOffscreen(info.target, parent: parent, in: win)
            let expectedHidden = bar.isHidden || I27TBngBarIsCustomizing(bar) || I27TBSystemTabSecondaryHidden(bar) || info.opacity <= 0.005 || offscreen
            let expectedInteractive = !expectedHidden && bar.isUserInteractionEnabled
            if glass.isHidden != expectedHidden || glass.isUserInteractionEnabled != expectedInteractive { return true }
            if !expectedHidden {
                if abs(glass.alpha - info.opacity) > 0.005 { return true }
                if !info.target.isEmpty && glass.frame != info.target { return true }
            } else if offscreen && bar.bounds == lastPeriodicBounds && bar.frame == lastPeriodicFrame &&
                      bar.isHidden == lastPeriodicHidden && abs(bar.alpha - lastPeriodicAlpha) <= 0.001 &&
                      bar.isUserInteractionEnabled == lastPeriodicUserInteraction {
                if !info.matchesModel || hasActiveAnimation(on: bar, upTo: win) { startPresentationTracking() }
                return false
            }
            if !info.matchesModel {
                startPresentationTracking()
            }
        }
        if bar.bounds != lastPeriodicBounds || bar.frame != lastPeriodicFrame ||
           bar.transform != lastPeriodicTransform ||
           bar.isHidden != lastPeriodicHidden || bar.alpha != lastPeriodicAlpha ||
           I27TBngBarIsCustomizing(bar) != lastPeriodicCustomizing ||
           bar.isUserInteractionEnabled != lastPeriodicUserInteraction { return true }
        if bar.tintColor !== lastPeriodicTint || I27TBngBarUnselectedTint(bar) !== lastPeriodicUnselectedTint { return true }
        if I27TBngEffectiveIsDark(for: bar) != lastPeriodicDark { return true }
        if I27TBSystemTabQQThemeRevision() != lastPeriodicQQThemeRevision { return true }
        if glass.overrideUserInterfaceStyle != I27TBSystemTabEffectiveStyle(bar, bar.overrideUserInterfaceStyle) { return true }
        if glass.effectiveUserInterfaceLayoutDirection != bar.effectiveUserInterfaceLayoutDirection { return true }
        let isDouyin = I27TBSystemTabIsDouyinBar(bar)
        let isCustom = I27TBSystemTabIsCustomBar(bar)
        if isDouyin || isCustom {
            if isCustom && data.contains(where: { $0.usedTextFallback }) {
                let now = ProcessInfo.processInfo.systemUptime
                if now >= nextTextFallbackRetry {
                    nextTextFallbackRetry = now + 2
                    return true
                }
            }
            let curPlus = isDouyin ? (I27TBSystemTabDouyinPlusButton(bar) != nil) : (I27TBSystemTabCustomPlusButton(bar) != nil)
            if curPlus != lastPeriodicDouyinPlus { return true }
            guard let buttons = I27TBSystemTabControls(bar, 0), buttons.count == lastPeriodicDouyinSnapshot.count else { return true }
            let selIdx = I27TBSystemTabSelectedIndex(bar, buttons)
            let curSel = (selIdx >= 0 && selIdx < buttons.count) ? ObjectIdentifier(buttons[selIdx]) : nil
            if curSel != lastPeriodicDouyinSelected { return true }
            for (i, btn) in buttons.enumerated() {
                let snap = lastPeriodicDouyinSnapshot[i]
                let b = I27TBSystemTabBadgeValue(bar, btn, i)
                let t = I27TBTabPresentation.title(I27TBSystemTabButtonTitle(btn, b))
                if snap.id != ObjectIdentifier(btn) || snap.title != t ||
                   snap.badge != b || snap.enabled != I27TBSystemTabControlEnabled(btn) { return true }
                if isCustom, !isDouyin, I27TBngIsWeChatHost, i < data.count, b?.isEmpty == false {
                    let dark = data[i].isDark
                    if I27TBSystemTabBadgeImage(bar, btn, i, b) != data[i].badgeImage ||
                       I27TBSystemTabBadgeColor(bar, btn, i, nil, dark) != data[i].badgeColor ||
                       I27TBSystemTabBadgeTextColor(bar, btn, i, dark) != data[i].badgeTextColor { return true }
                }
            }
            if hasActiveAnimation(on: bar, upTo: win) { startPresentationTracking() }
            return false
        }
        let tabBar = bar as? UITabBar
        if tabBar?.selectedItem.map(ObjectIdentifier.init) != lastPeriodicSelected { return true }
        let items = tabBar?.items ?? []
        if items.count != lastPeriodicItemSnapshot.count { return true }
        let watchBadges = I27TBSystemTabIsQQHost() || I27TBngIsWeChatHost
        let controls = (watchBadges || searchNativeIndex != nil) ? I27TBSystemTabControls(bar, items.count) : nil
        if let search = searchNativeIndex, data.indices.contains(search) {
            let nativeIndex = data[search].nativeIndex
            guard let controls, controls.indices.contains(nativeIndex), items.indices.contains(nativeIndex) else { return true }
            let enabled = items[nativeIndex].isEnabled && I27TBSystemTabControlEnabled(controls[nativeIndex])
            if enabled != data[search].enabled { return true }
        }
        let badgeControls = watchBadges ? controls : nil
        for (i, item) in items.enumerated() {
            let snap = lastPeriodicItemSnapshot[i]
            if snap.id != ObjectIdentifier(item) || snap.title != item.title ||
               snap.badge != item.badgeValue || snap.badgeColor !== item.badgeColor ||
               snap.accessibility != item.accessibilityLabel || snap.enabled != item.isEnabled ||
               snap.image != item.image.map(ObjectIdentifier.init) ||
               snap.selectedImage != item.selectedImage.map(ObjectIdentifier.init) { return true }
            if let badgeControls, i < badgeControls.count, i < data.count {
                let liveB = I27TBSystemTabBadgeValue(bar, badgeControls[i], i)
                if liveB != data[i].badge { return true }
                if I27TBngIsWeChatHost, liveB?.isEmpty == false {
                    let dark = data[i].isDark
                    if I27TBSystemTabBadgeImage(bar, badgeControls[i], i, liveB) != data[i].badgeImage ||
                       I27TBSystemTabBadgeColor(bar, badgeControls[i], i, item.badgeColor, dark) != data[i].badgeColor ||
                       I27TBSystemTabBadgeTextColor(bar, badgeControls[i], i, dark) != data[i].badgeTextColor { return true }
                }
            }
        }
        if hasActiveAnimation(on: bar, upTo: win) { startPresentationTracking() }
        return false
    }

    func attach(to bar: UIView, in parent: UIView, at frame: CGRect) {
        guard canUpdate(), !isPresented else { return }
        generation &+= 1
        let mount = generation
        isBackgrounded = UIApplication.shared.applicationState == .background
        glass.ngExcludedBar = bar
        glass.ngApplyHostFrame(frame)
        glass.ngPrepareReplacement()
        guard canUpdate() else { return }
        glass.ngGlassDidPresent = { [weak self] in
            guard let self, self.canUpdate(), self.generation == mount else { return }
            self.metalPresented = true
            self.glass.ngGlassDidPresent = nil
            I27TBSystemTabNote("replacement-metal-ready", self.native)
        }
        UIView.performWithoutAnimation {
            guard canUpdate() else { return }
            if bar.superview === parent {
                parent.insertSubview(glass, aboveSubview: bar)
            } else {
                parent.addSubview(glass)
            }
            reveal(in: bar)
        }
        guard canUpdate(), isPresented, glass.superview === parent else {
            if !I27TBSystemTabIsCapturing() { glass.removeFromSuperview() }
            return
        }
        startMetadataTimer(mount: mount)
        startPresentationTracking()
        let fallback = DispatchWorkItem { [weak self] in
            guard let self, self.canUpdate(), self.generation == mount, !self.metalPresented else { return }
            I27TBSystemTabNote("replacement-using-own-material", self.native)
            // Keep our own bar and its library fallback. A slow GPU frame must
            // never remove the replacement and reveal the system bar.
            self.fallbackWork = nil
        }
        fallbackWork = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: fallback)
    }

    func reveal(in bar: UIView) {
        guard canUpdate(), !isPresented else { return }
        isPresented = true
        let childMasked = I27TBSystemTabUsesChildMasking(bar)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if childMasked {
            if bar.layer.mask === nativeMask { bar.layer.mask = nil }
        } else {
            nativeMask.frame = bar.bounds
            bar.layer.mask = nativeMask
        }
        glass.alpha = 1
        CATransaction.commit()
        if childMasked {
            I27TBSystemTabUnwatchBarLayer(bar)
            I27TBSystemTabSyncChildMasks(bar, true)
        } else {
            I27TBSystemTabWatchBarLayer(bar, nativeMask)
        }
        I27TBSystemTabSyncSecondaryMask(bar, true)
        if I27TBSystemTabIsDouyinBar(bar) {
            I27TBSystemTabRegisterDouyinBar(bar)
            let eff = I27TBSystemTabEffectiveStyle(bar, bar.overrideUserInterfaceStyle)
            let dark = eff == .dark || (eff == .unspecified && bar.traitCollection.userInterfaceStyle == .dark)
            I27TBSystemTabStyleDouyinGlass(glass, dark)
        } else if I27TBSystemTabIsCustomBar(bar) {
            I27TBSystemTabRegisterCustomBar(bar)
            I27TBSystemTabEnsureCustomBarHooks(bar)
            let eff = I27TBSystemTabEffectiveStyle(bar, bar.overrideUserInterfaceStyle)
            let dark = eff == .dark || (eff == .unspecified && bar.traitCollection.userInterfaceStyle == .dark)
            I27TBSystemTabStyleCustomGlass(glass, bar, dark)
        }
        glass.isUserInteractionEnabled = true
        glass.accessibilityElementsHidden = false
    }

    private func syncAppearance(from bar: UIView) {
        guard canUpdate() else { return }
        // A transient mismatch of inherited traits is not a native override.
        let style = bar.overrideUserInterfaceStyle
        let resolved = I27TBSystemTabEffectiveStyle(bar, style)
        if glass.overrideUserInterfaceStyle != resolved { glass.overrideUserInterfaceStyle = resolved }
        if let btn = searchButton, btn.overrideUserInterfaceStyle != resolved {
            btn.overrideUserInterfaceStyle = resolved
        }
        if I27TBSystemTabIsDouyinBar(bar) {
            let dark = resolved == .dark || (resolved == .unspecified && bar.traitCollection.userInterfaceStyle == .dark)
            I27TBSystemTabStyleDouyinGlass(glass, dark)
        } else if I27TBSystemTabIsCustomBar(bar) {
            let dark = resolved == .dark || (resolved == .unspecified && bar.traitCollection.userInterfaceStyle == .dark)
            I27TBSystemTabStyleCustomGlass(glass, bar, dark)
        }
    }

    func preserveReplacement(_ bar: UIView) {
        guard canUpdate(), isPresented, (glass.superview != nil || bar.superview != nil) else { return }
        if isBackgrounded && UIApplication.shared.applicationState != .background {
            isBackgrounded = false
        }
        syncAppearance(from: bar)
        ensureMountedAbove(bar)
        let resolved = resolvedHostParent(for: bar)
        let targetFrame: CGRect
        let targetSearchFrame: CGRect?
        let targetOpacity: CGFloat
        let hidden: Bool
        let interactive: Bool
        let animating: Bool
        if let resolved, resolved.qqPinned, let win = bar.window ?? resolved.parent.window {
            let tState = I27TBSystemTabTransitionState(bar)
            let pinned = qqPinnedFrames(in: resolved.parent, window: win, bar: bar)
            targetFrame = pinned.main
            targetSearchFrame = pinned.search
            if tState != 0 {
                hidden = false
                targetOpacity = 1
                interactive = false
            } else {
                let barOpacity = CGFloat(bar.layer.presentation()?.opacity ?? bar.layer.opacity)
                hidden = bar.isHidden || I27TBngBarIsCustomizing(bar) || I27TBSystemTabSecondaryHidden(bar) || barOpacity <= 0.005
                targetOpacity = barOpacity
                interactive = !hidden && bar.isUserInteractionEnabled
            }
            animating = tState == 1 || ProcessInfo.processInfo.systemUptime < transitionTrackUntil
        } else {
            let info = presentationFrame(for: bar)
            let offscreen: Bool
            if let win = bar.window, let parent = bar.superview {
                offscreen = isOffscreen(info.target, parent: parent, in: win)
            } else {
                offscreen = false
            }
            hidden = bar.isHidden || I27TBngBarIsCustomizing(bar) || I27TBSystemTabSecondaryHidden(bar) || info.opacity <= 0.005 || offscreen
            targetFrame = info.target
            targetSearchFrame = searchPresentationTarget(for: bar)
            targetOpacity = info.opacity
            interactive = !hidden && bar.isUserInteractionEnabled
            if let win = bar.window {
                animating = hasActiveAnimation(on: bar, upTo: win) || !info.matchesModel || offscreen
                    || ProcessInfo.processInfo.systemUptime < transitionTrackUntil
            } else {
                animating = false
            }
        }
        let childMasked = I27TBSystemTabUsesChildMasking(bar)
        let needMaskFrame = !childMasked && nativeMask.frame != bar.bounds
        let needMaskReassert = childMasked ? (bar.layer.mask === nativeMask) : (bar.layer.mask !== nativeMask)
        let needHidden = glass.isHidden != hidden
        let needAlpha = abs(glass.alpha - targetOpacity) > 0.001
        let needFrame = !hidden && !glass.ngHostIsInteracting && !targetFrame.isEmpty && glass.frame != targetFrame
        let search = searchButton
        let needSearchHidden = search != nil && search!.isHidden != hidden
        let needSearchFrame = search != nil && !hidden && targetSearchFrame != nil && !targetSearchFrame!.isEmpty && search!.frame != targetSearchFrame!
        if needMaskFrame || needMaskReassert || needHidden || needAlpha || needFrame ||
           needSearchHidden || needSearchFrame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if needMaskFrame { nativeMask.frame = bar.bounds }
            // Match standalone 27TabBar 0.5: restore nativeMask if UIKit clears it during layout.
            if needMaskReassert { bar.layer.mask = childMasked ? nil : nativeMask }
            if needHidden { glass.isHidden = hidden }
            if needAlpha { glass.alpha = targetOpacity }
            if needFrame {
                if resolved?.qqPinned == true && glass.ngHostFrame != targetFrame {
                    glass.ngHostFrame = targetFrame
                }
                glass.frame = targetFrame
                lastSyncFrame = targetFrame
            }
            if let search {
                if needSearchHidden { search.isHidden = hidden }
                if needSearchFrame, let sf = targetSearchFrame {
                    if resolved?.qqPinned == true && searchHostFrame != sf { searchHostFrame = sf }
                    search.frame = sf
                    lastSearchSyncFrame = sf
                }
            }
            CATransaction.commit()
        }
        if childMasked {
            I27TBSystemTabUnwatchBarLayer(bar)
            I27TBSystemTabSyncChildMasks(bar, true)
        } else {
            I27TBSystemTabWatchBarLayer(bar, nativeMask)
        }
        I27TBSystemTabSyncSecondaryMask(bar, true)
        if hidden && !inTabActivation && glass.ngHostIsInteracting {
            glass.ngCancelInteractionIfNeeded()
        }
        if glass.isUserInteractionEnabled != interactive {
            glass.isUserInteractionEnabled = interactive
        }
        syncSearchState(opacity: targetOpacity, interactive: interactive)
        if bar.window != nil, !isBackgrounded, UIApplication.shared.applicationState != .background {
            startMetadataTimer(mount: generation)
            if animating {
                startPresentationTracking()
            }
        } else {
            timer?.invalidate()
            timer = nil
            stopPresentationTracking()
        }
    }

    func suspend() {
        guard !I27TBSystemTabIsCapturing(), !inTabActivation else { return }
        timer?.invalidate()
        timer = nil
        stopPresentationTracking()
        glass.ngCancelInteractionIfNeeded()
        if let bar = native, I27TBSystemTabIsQQHost(),
           let preferred = I27TBSystemTabPreferredHostView(bar),
           glass.superview === preferred,
           I27TBSystemTabTransitionState(bar) != 0 {
            glass.isUserInteractionEnabled = false
            searchButton?.syncHostInteraction(false)
            return
        }
        glass.isHidden = true
        glass.isUserInteractionEnabled = false
        searchButton?.isHidden = true
        searchButton?.syncHostInteraction(false)
    }

    func pauseForBackground() {
        guard !isDetached else { return }
        isBackgrounded = true
        timer?.invalidate()
        timer = nil
        stopPresentationTracking()
        glass.ngCancelInteractionIfNeeded()
        var queue: [UIView] = [glass]
        var cursor = 0
        while cursor < queue.count, cursor < 4096 {
            let view = queue[cursor]
            cursor += 1
            if let surface = view as? LGGlassSurface {
                surface.continuousUpdate = false
                surface.pauseRendering()
            }
            for child in view.subviews.prefix(128) {
                guard queue.count < 4096 else { break }
                queue.append(child)
            }
        }
    }

    func resumeFromBackground() {
        guard !isDetached else { return }
        isBackgrounded = false
        if isPresented, native?.window != nil {
            startMetadataTimer(mount: generation)
            startPresentationTracking()
        }
    }

    private func stopOwnedRendering() {
        var queue: [UIView] = [glass]
        var cursor = 0
        while cursor < queue.count, cursor < 4096 {
            let view = queue[cursor]
            cursor += 1
            view.layer.removeAllAnimations()
            for gesture in view.gestureRecognizers ?? [] { gesture.isEnabled = false }
            if let surface = view as? LGGlassSurface {
                surface.continuousUpdate = false
                surface.pauseRendering()
            }
            for child in view.subviews.prefix(128) {
                guard queue.count < 4096 else { break }
                queue.append(child)
            }
        }
    }

    func detach() {
        guard !I27TBSystemTabIsCapturing() else { return }
        guard !isDetached else { return }
        isDetached = true
        generation &+= 1
        isPresented = false
        metalPresented = false
        activationPending = false
        fallbackWork?.cancel()
        fallbackWork = nil
        activationWork?.cancel()
        activationWork = nil
        timer?.invalidate()
        timer = nil
        stopPresentationTracking()
        glass.ngGlassDidPresent = nil
        glass.ngActivateNative = nil
        glass.isUserInteractionEnabled = false
        glass.accessibilityElementsHidden = true
        glass.isHidden = true
        stopOwnedRendering()
        if let bar = native {
            I27TBSystemTabUnwatchBarLayer(bar)
            I27TBSystemTabSyncChildMasks(bar, false)
            I27TBSystemTabSyncSecondaryMask(bar, false)
            if I27TBSystemTabIsDouyinBar(bar) {
                I27TBSystemTabRegisterDouyinBar(nil)
            } else if I27TBSystemTabIsCustomBar(bar) {
                I27TBSystemTabRegisterCustomBar(nil)
            }
            if bar.layer.mask === nativeMask {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                bar.layer.mask = nil
                CATransaction.commit()
            }
        }
        glass.removeFromSuperview()
        glass.ngExcludedBar = nil
        teardownSearchButton()
        data.removeAll()
        mainData.removeAll()
        scrollSample.removeAll()
        lastPeriodicItemSnapshot.removeAll()
        lastPeriodicDouyinSnapshot.removeAll()
        lastPeriodicDouyinSelected = nil
        lastPeriodicDouyinPlus = false
        isBackgrounded = false
    }

    func apply(_ tabs: [I27TBTabData], index: Int, bar: UIView, frame: CGRect, searchIndex: Int?, searchFrame: CGRect?, hostParent: UIView, hasDouyinPlus: Bool = false) {
        guard canUpdate() else { return }
        lastStandaloneSearchSetting = I27TBStandaloneSearchEnabled()
        lastAdaptiveWidthSetting = I27TBAdaptiveWidthEnabled()
        lastHiddenMask = I27TBHiddenTabMask()
        let isDouyin = I27TBSystemTabIsDouyinBar(bar)
        let isCustom = I27TBSystemTabIsCustomBar(bar)
        if isDouyin { I27TBSystemTabRegisterDouyinBar(bar) }
        else if isCustom { I27TBSystemTabRegisterCustomBar(bar) }
        let isSlim = isDouyin || (isCustom && I27TBSystemTabCustomBarIsSlim(bar))
        let targetHeight = isSlim ? I27TBTabBarAdaptiveLayout.douyinBarHeight : I27TBTabBarAdaptiveLayout.barHeight
        if glass.barHeight != targetHeight { glass.barHeight = targetHeight }
        if glass.superview == nil || glass.superview === bar.superview {
            hostOffset = CGPoint(x: frame.minX - bar.frame.minX, y: frame.minY - bar.frame.minY)
            hasHostOffset = true
        }
        // Do not write geometry during Theseus's press / stretch transform.
        if glass.ngHostFrame != frame {
            glass.ngApplyHostFrame(frame)
            lastSyncFrame = frame
        }
        if nativeMask.frame != bar.bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            nativeMask.frame = bar.bounds
            CATransaction.commit()
        }
        let rtl = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        if lastRTL != rtl || glass.effectiveUserInterfaceLayoutDirection != bar.effectiveUserInterfaceLayoutDirection {
            glass.semanticContentAttribute = rtl ? .forceRightToLeft : .forceLeftToRight
            glass.ngApplyHostFrame(frame) // also invalidate slot centres if width is unchanged
        }
        syncAppearance(from: bar)
        let effectiveStyle = I27TBSystemTabEffectiveStyle(bar, bar.overrideUserInterfaceStyle)
        let isDark = I27TBngEffectiveIsDark(for: bar)
        let selectedNativeIdx = (index >= 0 && index < tabs.count) ? tabs[index].nativeIndex : index
        let selectedControl: UIView? = {
            if isCustom {
                guard let controls = I27TBSystemTabControls(bar, 0), selectedNativeIdx >= 0, selectedNativeIdx < controls.count else { return nil }
                return controls[selectedNativeIdx]
            }
            guard I27TBSystemTabIsQQHost(), let tabBar = bar as? UITabBar,
                  let controls = I27TBSystemTabControls(bar, tabBar.items?.count ?? 0),
                  selectedNativeIdx >= 0, selectedNativeIdx < controls.count else { return nil }
            return controls[selectedNativeIdx]
        }()
        let selectedTint: UIColor
        let unselected: UIColor
        if isDouyin {
            selectedTint = I27TBSystemTabDouyinTintColor(true, isDark)
            unselected = I27TBSystemTabDouyinTintColor(false, isDark)
        } else if isCustom {
            selectedTint = I27TBSystemTabPreferredSelectedTint(bar, effectiveStyle, selectedControl)
            unselected = I27TBSystemTabPreferredUnselectedTint(bar, effectiveStyle) ?? LGTabBar.nativeUnselectedTint
        } else if I27TBngIsWeChatHost {
            selectedTint = bar.traitCollection.userInterfaceStyle == .dark ? .white : .black
            unselected = I27TBngBarUnselectedTint(bar) ?? LGTabBar.nativeUnselectedTint
        } else if I27TBSystemTabIsQQHost() {
            selectedTint = I27TBSystemTabPreferredSelectedTint(bar, effectiveStyle, selectedControl)
            unselected = I27TBSystemTabPreferredUnselectedTint(bar, effectiveStyle) ?? LGTabBar.nativeUnselectedTint
        } else {
            selectedTint = bar.tintColor
            unselected = I27TBngBarUnselectedTint(bar) ?? LGTabBar.nativeUnselectedTint
        }
        if glass.selectedTintColor != selectedTint { glass.selectedTintColor = selectedTint }
        if glass.unselectedTintColor != unselected { glass.unselectedTintColor = unselected }

        let mainTabs: [I27TBTabData]
        let searchTab: I27TBTabData?
        let douyinPlusActive = (isDouyin || isCustom) && hasDouyinPlus && searchFrame != nil && !searchFrame!.isEmpty
        if douyinPlusActive, let sFrame = searchFrame {
            mainTabs = tabs
            searchTab = nil
            searchNativeIndex = nil
            isDouyinPlusAction = true
            if searchButton?.superview == nil || searchButton?.superview === bar.superview {
                searchHostOffset = CGPoint(x: sFrame.minX - bar.frame.minX, y: sFrame.minY - bar.frame.minY)
                hasSearchHostOffset = true
            }
            searchHostFrame = sFrame
        } else if let sIdx = searchIndex, sIdx == tabs.count - 1, tabs.count >= 3, let sFrame = searchFrame, !sFrame.isEmpty {
            mainTabs = Array(tabs[0..<sIdx])
            searchTab = tabs[sIdx]
            searchNativeIndex = sIdx
            isDouyinPlusAction = false
            if searchButton?.superview == nil || searchButton?.superview === bar.superview {
                searchHostOffset = CGPoint(x: sFrame.minX - bar.frame.minX, y: sFrame.minY - bar.frame.minY)
                hasSearchHostOffset = true
            }
            searchHostFrame = sFrame
        } else {
            mainTabs = tabs
            searchTab = nil
            teardownSearchButton()
        }

        if mainTabs != mainData {
            if mainData.map(\.identity) == mainTabs.map(\.identity) {
                glass.ngRefreshItems(mainTabs.map { $0.makeItem() }, changed: mainTabs.indices.filter { mainTabs[$0] != mainData[$0] })
            } else {
                glass.items = mainTabs.map { $0.makeItem() }
            }
            mainData = mainTabs
        }
        data = tabs

        let searchSelected = (!douyinPlusActive && searchNativeIndex != nil && index == searchNativeIndex!)
        if douyinPlusActive, let sFrame = searchFrame {
            let btn = ensureSearchButtonMounted(in: hostParent)
            if btn.overrideUserInterfaceStyle != effectiveStyle {
                btn.overrideUserInterfaceStyle = effectiveStyle
            }
            let plusIcon = I27TBSystemTabDouyinPlusIcon(bar)
            btn.configure(
                icon: plusIcon,
                selectedIcon: plusIcon,
                accessibility: "拍摄",
                badge: nil,
                badgeColor: nil,
                selectedTint: selectedTint,
                unselectedTint: selectedTint,
                isSelected: false,
                isEnabled: true
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if btn.frame != sFrame {
                btn.frame = sFrame
                lastSearchSyncFrame = sFrame
            }
            btn.isHidden = !isPresented || glass.isHidden
            syncSearchState(opacity: glass.alpha, interactive: isPresented && glass.isUserInteractionEnabled)
            let baseInGlass = CGRect(x: sFrame.minX - frame.minX, y: sFrame.minY - frame.minY, width: sFrame.width, height: sFrame.height)
            glass.ngSetMergedSearchRect(btn.currentDeformedRect(restingFrame: baseInGlass), light: nil, searchView: btn)
            CATransaction.commit()
        } else if let searchTab, let sFrame = searchFrame, !sFrame.isEmpty {
            let btn = ensureSearchButtonMounted(in: hostParent)
            if btn.overrideUserInterfaceStyle != effectiveStyle {
                btn.overrideUserInterfaceStyle = effectiveStyle
            }
            btn.configure(
                icon: searchTab.icon,
                selectedIcon: searchTab.selectedIcon,
                accessibility: searchTab.accessibility,
                badge: searchTab.badge,
                badgeColor: searchTab.badgeColor,
                selectedTint: selectedTint,
                unselectedTint: unselected,
                isSelected: searchSelected,
                isEnabled: searchTab.enabled
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if btn.frame != sFrame {
                btn.frame = sFrame
                lastSearchSyncFrame = sFrame
            }
            btn.isHidden = !isPresented || glass.isHidden
            syncSearchState(opacity: glass.alpha, interactive: isPresented && glass.isUserInteractionEnabled)
            let baseInGlass = CGRect(x: sFrame.minX - frame.minX, y: sFrame.minY - frame.minY, width: sFrame.width, height: sFrame.height)
            glass.ngSetMergedSearchRect(btn.currentDeformedRect(restingFrame: baseInGlass), light: nil, searchView: btn)
            CATransaction.commit()
        }

        if !activationPending {
            if searchSelected || index < 0 {
                glass.ngApplySelection(-1)
                setMainSelectionPillHidden(true)
                lastIsSearchSelected = true
            } else {
                if lastIsSearchSelected {
                    setMainSelectionPillHidden(false)
                    lastIsSearchSelected = false
                }
                if index >= 0 && index < mainTabs.count {
                    glass.ngApplySelection(index)
                }
            }
        }
        recordPeriodicSnapshot(for: bar)
        // Hosted platter uses native UIVisualEffectView blur and ignores
        // invalidateBackground(); skip the 128-view scroll-tree BFS in hosted mode.
        guard !glass.ngHostIsInteracting, !glass.ngUseHostPosition else { return }
        refreshTick = (refreshTick + 1) % 8
        let scroll = sampleScroll(in: bar)
        if scroll != scrollSample || refreshTick == 0 {
            scrollSample = scroll
            glass.invalidateBackground()
        }
    }

    private func sampleScroll(in bar: UIView) -> [ObjectIdentifier: CGPoint] {
        guard let win = bar.window, let root = win.rootViewController?.viewIfLoaded else { return [:] }
        let box = glass.convert(glass.bounds, to: win).insetBy(dx: -20, dy: -60)
        var queue: [UIView] = [root]
        var visited = 0
        var result: [ObjectIdentifier: CGPoint] = [:]
        while let view = queue.popLast(), visited < 128 {
            visited += 1
            guard view !== bar, view !== glass, !view.isHidden, view.alpha > 0.02,
                  view.convert(view.bounds, to: win).intersects(box) else { continue }
            if let scroll = view as? UIScrollView { result[ObjectIdentifier(scroll)] = scroll.contentOffset }
            queue.append(contentsOf: view.subviews.prefix(32))
        }
        return result
    }

    private func activate(_ index: Int) -> Int? {
        guard canUpdate(), let bar = native, !activationPending, data.indices.contains(index) else { return nil }
        let isDouyin = I27TBSystemTabIsDouyinBar(bar)
        let isCustom = I27TBSystemTabIsCustomBar(bar)
        let expectedNative = data[index].nativeIndex
        let expectedIdentity = data[index].identity
        let buttons: [UIView]
        let targetNative: Int
        if isDouyin || isCustom {
            guard let customButtons = I27TBSystemTabControls(bar, 0) else { return nil }
            if let byId = customButtons.firstIndex(where: { ObjectIdentifier($0) == expectedIdentity }) {
                targetNative = byId
            } else if isCustom && customButtons.indices.contains(expectedNative) {
                // Allow activation even if host (e.g. JD) swapped a button instance between layout frames.
                targetNative = expectedNative
            } else {
                return nil
            }
            buttons = customButtons
        } else {
            guard let tabBar = bar as? UITabBar, let items = tabBar.items, items.indices.contains(expectedNative),
                  let sysButtons = I27TBSystemTabControls(bar, items.count), sysButtons.indices.contains(expectedNative),
                  ObjectIdentifier(items[expectedNative]) == expectedIdentity,
                  items[expectedNative].isEnabled else { return nil }
            buttons = sysButtons
            targetNative = expectedNative
        }
        let mount = generation
        activationPending = true
        defer {
            activationWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == mount else { return }
                self.activationWork = nil
                self.activationPending = false
                guard self.canUpdate(), let bar = self.native else { return }
                I27TBSystemTabsBridge.update(bar)
            }
            activationWork = work
            DispatchQueue.main.async(execute: work)
        }
        guard I27TBSystemTabControlEnabled(buttons[targetNative]) else { return nil }
        let protectHost = (I27TBSystemTabIsQQHost() || I27TBngIsWeChatHost || isDouyin || isCustom) && glass.window != nil
        inTabActivation = true
        if protectHost { glass.ngBeginReparenting() }
        defer {
            if protectHost {
                ensureMountedAbove(bar)
                if let resolved = resolvedHostParent(for: bar), resolved.qqPinned,
                   let win = bar.window ?? resolved.parent.window {
                    let target = qqPinnedFrame(in: resolved.parent, window: win)
                    if !target.isEmpty && glass.frame != target {
                        CATransaction.begin()
                        CATransaction.setDisableActions(true)
                        glass.ngHostFrame = target
                        glass.frame = target
                        lastSyncFrame = target
                        CATransaction.commit()
                    }
                }
                glass.ngEndReparenting()
            }
            inTabActivation = false
        }
        guard I27TBActivateSystemTabControl(bar, buttons[targetNative], targetNative) else {
            I27TBSystemTabNote("native-action-rejected", bar)
            return nil
        }
        let selectedNative = I27TBSystemTabSelectedIndex(bar, buttons)
        let resolvedDisplay: Int
        if selectedNative >= 0, let mapped = data.firstIndex(where: { $0.nativeIndex == selectedNative }) {
            resolvedDisplay = mapped
        } else {
            resolvedDisplay = index
        }
        if let sIdx = searchNativeIndex, resolvedDisplay == sIdx {
            glass.ngApplySelection(-1)
            setMainSelectionPillHidden(true)
            lastIsSearchSelected = true
        } else if lastIsSearchSelected {
            setMainSelectionPillHidden(false)
            lastIsSearchSelected = false
        }
        return resolvedDisplay
    }
}

@MainActor @objc(I27TBSystemTabsBridge) final class I27TBSystemTabsBridge: NSObject {
    private static let states = NSMapTable<UIView, I27TBSystemTabsState>.weakToStrongObjects()
    private static let observed = NSHashTable<UIView>.weakObjects()
    private static var refreshGeneration: UInt64 = 0
    private static let hostThemeNotifications: [Notification.Name] = I27TBSystemTabHostThemeNotificationNames().map { Notification.Name($0) }
    private static let lifecycle: [NSObjectProtocol] = {
        let hostThemeSet = Set(hostThemeNotifications)
        let names = [UIApplication.didBecomeActiveNotification,
            UIApplication.didEnterBackgroundNotification, UIApplication.protectedDataDidBecomeAvailableNotification,
            UIAccessibility.voiceOverStatusDidChangeNotification,
            UIAccessibility.reduceTransparencyStatusDidChangeNotification] + Array(hostThemeSet)
        return names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                let isBackground = note.name == UIApplication.didEnterBackgroundNotification
                let isForeground = note.name == UIApplication.didBecomeActiveNotification
                    || note.name == UIApplication.protectedDataDidBecomeAvailableNotification
                let isHostTheme = hostThemeSet.contains(note.name)
                MainActor.assumeIsolated {
                    let generation = refreshGeneration
                    if isHostTheme { I27TBSystemTabBumpQQThemeRevision() }
                    DispatchQueue.main.async {
                        guard generation == refreshGeneration else { return }
                        guard I27TBIsEnabled() else { return }
                        guard !I27TBSystemTabIsCapturing() else { I27TBDeferUntilCaptureEnds(); return }
                        if isBackground {
                            let owned = states.objectEnumerator()?.allObjects as? [I27TBSystemTabsState] ?? []
                            for state in owned { state.pauseForBackground() }
                            return
                        }
                        if isForeground {
                            let owned = states.objectEnumerator()?.allObjects as? [I27TBSystemTabsState] ?? []
                            for state in owned { state.resumeFromBackground() }
                        }
                        for bar in observed.allObjects.prefix(128) { update(bar) }
                    }
                }
            }
        }
    }()

    @objc(wakePresentation:) static func wakePresentation(_ bar: UIView) {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing() else { return }
        states.object(forKey: bar)?.wakePresentation()
    }

    @objc(wakeTransition:duration:) static func wakeTransition(_ bar: UIView, duration: Double) {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing() else { return }
        states.object(forKey: bar)?.wakePresentation(forDuration: max(duration, 0))
    }

    @objc(suspend:) static func suspend(_ bar: UIView) {
        guard Thread.isMainThread, I27TBIsEnabled() else { return }
        guard !I27TBSystemTabIsCapturing() else { I27TBDeferUntilCaptureEnds(); return }
        states.object(forKey: bar)?.suspend()
    }

    @objc(detach:) static func detach(_ bar: UIView) {
        guard Thread.isMainThread else { return }
        guard !I27TBSystemTabIsCapturing() else { I27TBDeferUntilCaptureEnds(); return }
        let state = states.object(forKey: bar)
        states.removeObject(forKey: bar)
        state?.detach()
    }

    @objc static func detachAll() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { detachAll() }
            return
        }
        guard !I27TBSystemTabIsCapturing() else { I27TBDeferUntilCaptureEnds(); return }
        refreshGeneration &+= 1
        let owned = states.objectEnumerator()?.allObjects as? [I27TBSystemTabsState] ?? []
        states.removeAllObjects()
        observed.removeAllObjects()
        for state in owned { state.detach() }
    }

    // Called directly when the switch turns ON while an app is already open.
    @objc static func refreshVisible() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { refreshVisible() }
            return
        }
        guard I27TBIsEnabled() else { return }
        guard !I27TBSystemTabIsCapturing() else { I27TBDeferUntilCaptureEnds(); return }
        let generation = refreshGeneration
        let app = UIApplication.shared
        guard app.applicationState != .background else { return }
        let maxScenes = 16, maxCandidates = 128, maxWindows = 32
        let maxNodes = 4096, maxDepth = 48, maxChildren = 128
        var windows: [UIWindow] = []
        var seen = Set<ObjectIdentifier>()
        var candidates = 0
        func append(_ window: UIWindow) {
            guard windows.count < maxWindows, !window.isHidden, window.alpha > 0.01,
                  window.traitCollection.userInterfaceIdiom == .phone,
                  seen.insert(ObjectIdentifier(window)).inserted else { return }
            windows.append(window)
        }
        for scene in app.connectedScenes.prefix(maxScenes) {
            guard let scene = scene as? UIWindowScene,
                  scene.activationState == .foregroundActive || scene.activationState == .foregroundInactive else { continue }
            for window in scene.windows.prefix(maxCandidates) {
                guard candidates < maxCandidates, windows.count < maxWindows else { break }
                candidates += 1
                append(window)
            }
        }
        for window in app.windows.prefix(maxCandidates) {
            guard windows.count < maxWindows else { break }
            append(window)
        }
        var queue = windows.map { ($0 as UIView, 0) }
        var cursor = 0
        while cursor < queue.count, cursor < maxNodes {
            guard generation == refreshGeneration, I27TBIsEnabled() else { return }
            guard !I27TBSystemTabIsCapturing() else { I27TBDeferUntilCaptureEnds(); return }
            let (view, depth) = queue[cursor]
            cursor += 1
            guard (view is UIWindow || view.window != nil), !view.isHidden, !view.layer.isHidden, view.alpha > 0.01,
                  !(view is LGTabBar) else { continue }
            if let bar = view as? UITabBar {
                update(bar)
                continue
            }
            guard depth < maxDepth else { continue }
            for child in view.subviews.prefix(maxChildren) {
                guard queue.count < maxNodes else { break }
                queue.append((child, depth + 1))
            }
        }
        if I27TBSystemTabIsCustomTargetHost() {
            for win in windows {
                guard generation == refreshGeneration, I27TBIsEnabled() else { return }
                guard !I27TBSystemTabIsCapturing() else { I27TBDeferUntilCaptureEnds(); return }
                if let customBar = I27TBSystemTabFindCustomBarInWindow(win) {
                    update(customBar)
                }
            }
        }
    }

    private static func visibleNativeIndices(controls: [UIView], items: [UITabBarItem]?, in bar: UIView) -> [Int] {
        let all = Array(controls.indices)
        guard I27TBHiddenTabMask() != 0, I27TBSystemTabIsCustomTargetHost(), all.count >= 3 else { return all }
        // Keep the two-item safety floor without undoing every other hide.
        // Native order is stable across selection changes and RTL mirroring.
        var remaining = all.count - 2
        return all.filter { i in
            guard remaining > 0 else { return true }
            let item = items.flatMap { $0.indices.contains(i) ? $0[i] : nil }
            guard I27TBSystemTabShouldHideSlot(bar, controls[i], item, i) else { return true }
            remaining -= 1
            return false
        }
    }

    private static func standaloneSearchIndex(in tabs: [I27TBTabData]) -> Int? {
        guard I27TBStandaloneSearchEnabled(), tabs.count >= 3 else { return nil }
        let last = tabs.count - 1
        return tabs[last].isSearch ? last : nil
    }

    private static func layoutFrames(for bar: UIView, in win: UIWindow, parent: UIView, mainCount: Int, hasSearch: Bool) -> (main: CGRect, search: CGRect?)? {
        let isDouyin = I27TBSystemTabIsDouyinBar(bar)
        let isCustom = I27TBSystemTabIsCustomBar(bar)
        let isSlim = isDouyin || (isCustom && I27TBSystemTabCustomBarIsSlim(bar))
        let barHeight = isSlim ? I27TBTabBarAdaptiveLayout.douyinBarHeight : I27TBTabBarAdaptiveLayout.barHeight
        let gap = isSlim ? I27TBTabBarAdaptiveLayout.douyinSearchGap : I27TBTabBarAdaptiveLayout.searchGap
        let minBarHeight: CGFloat = (isDouyin || isCustom) ? 36 : 40
        let box = bar.convert(bar.bounds, to: win)
        let visibleBottom = win.bounds.maxY
        let isChildMasked = I27TBSystemTabUsesChildMasking(bar)
        let maxAllowedHeight: CGFloat = isChildMasked ? 164 : (isCustom ? 148 : 116)
        let minAllowedWidth: CGFloat = isCustom ? max(200, win.bounds.width * 0.56) : max(260, win.bounds.width * 0.88)
        let bottomOK: Bool
        if isCustom || isChildMasked {
            bottomOK = box.maxY <= visibleBottom + 16 && box.maxY >= visibleBottom - win.safeAreaInsets.bottom - 44
        } else {
            bottomOK = abs(box.maxY - visibleBottom) <= 16
        }
        guard win.traitCollection.userInterfaceIdiom == .phone,
              box.width.isFinite, box.height.isFinite, box.minX.isFinite, box.minY.isFinite,
              box.width >= minAllowedWidth,
              box.height >= minBarHeight, box.height <= maxAllowedHeight,
              box.intersects(win.bounds), bottomOK else { return nil }
        let anchorBottom = (isCustom || isChildMasked) ? visibleBottom : min(box.maxY, visibleBottom)
        let y: CGFloat
        if isSlim {
            if win.safeAreaInsets.bottom >= 20 {
                let bottomNudge: CGFloat = isChildMasked ? 8 : 4
                y = anchorBottom - win.safeAreaInsets.bottom + bottomNudge - barHeight
            } else {
                y = anchorBottom - 4 - barHeight
            }
        } else {
            y = anchorBottom - I27TBTabBarAdaptiveLayout.bottomInset(win.safeAreaInsets.bottom) - barHeight
        }
        let isRTL = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let layout = I27TBTabBarAdaptiveLayout.compute(
            barWidth: box.width,
            mainCount: mainCount,
            hasSearch: hasSearch,
            adaptive: I27TBAdaptiveWidthEnabled(),
            isRTL: isRTL,
            barHeight: barHeight,
            searchGap: gap
        )
        let mainWin = CGRect(x: box.minX + layout.mainX, y: y, width: layout.mainWidth, height: barHeight)
        let mainResult = parent.convert(mainWin, from: win)
        guard mainResult.width > 0 && mainResult.height > 0 else { return nil }
        var searchResult: CGRect? = nil
        if let sx = layout.searchX {
            let searchWin = CGRect(x: box.minX + sx, y: y, width: layout.searchSize, height: barHeight)
            let converted = parent.convert(searchWin, from: win)
            if converted.width > 0 && converted.height > 0 { searchResult = converted }
        }
        return (mainResult, searchResult)
    }

    @objc(update:) static func update(_ bar: UIView) {
        guard Thread.isMainThread else { return }
        guard I27TBIsEnabled() else {
            if I27TBSystemTabIsCapturing() { I27TBDeferUntilCaptureEnds(); return }
            detach(bar)
            return
        }
        guard !I27TBSystemTabIsCapturing() else { I27TBDeferUntilCaptureEnds(); return }
        guard !I27TBSystemTabShouldIgnoreBar(bar) else { return }
        observed.add(bar)
        _ = lifecycle
        let previous = states.object(forKey: bar)
        if previous?.glass.ngHostIsInteracting == true {
            previous?.markDeferredUpdate()
            previous?.preserveReplacement(bar)
            return
        }
        guard let win = bar.window, let parent = bar.superview else { previous?.suspend(); return }
        let qqPreferred = I27TBSystemTabIsQQHost() ? I27TBSystemTabPreferredHostView(bar) : nil
        let hostParent = qqPreferred ?? parent
        if let previous, previous.isPresented, previous.glass.superview !== hostParent {
            previous.reparentGlass(to: hostParent, above: bar.superview === hostParent ? bar : nil)
        }
        previous?.preserveReplacement(bar)
        // Native selection can synchronously trigger layout. Reassert the mask,
        // but leave content/selection work to the already queued readback.
        if previous?.activationPending == true { return }
        // These conditions suppress updates, not the claimed replacement. Model
        // or presentation alpha during a tab transition never restores native UI.
        guard UIApplication.shared.applicationState != .background,
              !bar.isHidden, !I27TBngBarIsCustomizing(bar),
              bar.isUserInteractionEnabled else { return }
        if let previous, previous.isPresented,
           !previous.data.isEmpty,
           previous.data.allSatisfy({ $0.icon != nil || $0.selectedIcon != nil }),
           !previous.needsPeriodicUpdate(for: bar) {
            return
        }
        guard previous?.isPresented == true || (!UIAccessibility.isVoiceOverRunning && !UIAccessibility.isReduceTransparencyEnabled) else { return }
        let isDouyin = I27TBSystemTabIsDouyinBar(bar)
        let isCustom = I27TBSystemTabIsCustomBar(bar)
        let oldData = previous?.data ?? []
        let dark = I27TBngEffectiveIsDark(for: bar)
        let tabs: [I27TBTabData]
        var index: Int
        let searchIndex: Int?
        let hasDouyinPlus: Bool
        let mainCount: Int
        let hasStandaloneCircle: Bool

        if isDouyin {
            guard let buttons = I27TBSystemTabControls(bar, 0), buttons.count >= 2 else {
                I27TBSystemTabNote("native-buttons-update-deferred", bar); return
            }
            index = I27TBSystemTabSelectedIndex(bar, buttons)
            if index < 0 || index >= buttons.count {
                I27TBSystemTabNote("selected-item-update-deferred", bar); return
            }
            guard previous?.isPresented == true || Bundle.I27TBhasTabMetalResources else {
                I27TBSystemTabNote("resources-unavailable", bar); return
            }
            tabs = buttons.indices.map { i in
                let btn = buttons[i]
                return I27TBTabData(douyinControl: btn, in: bar, index: i,
                               previous: oldData.first { $0.identity == ObjectIdentifier(btn) }
                                   ?? (oldData.indices.contains(i) ? oldData[i] : nil))
            }
            guard tabs.allSatisfy({ $0.icon != nil || $0.title != nil }) else {
                I27TBSystemTabNote("tab-content-update-deferred", bar); return
            }
            searchIndex = nil
            hasDouyinPlus = I27TBSystemTabDouyinPlusButton(bar) != nil
            mainCount = tabs.count
            hasStandaloneCircle = hasDouyinPlus
        } else if isCustom {
            I27TBSystemTabEnsureCustomBarHooks(bar)
            guard let buttons = I27TBSystemTabControls(bar, 0), buttons.count >= 2 else {
                I27TBSystemTabNote("native-buttons-update-deferred", bar); return
            }
            var nativeIndex = I27TBSystemTabSelectedIndex(bar, buttons)
            if nativeIndex < 0 || nativeIndex >= buttons.count { nativeIndex = 0 }
            guard previous?.isPresented == true || Bundle.I27TBhasTabMetalResources else {
                I27TBSystemTabNote("resources-unavailable", bar); return
            }
            let wantsTextOnly = I27TBSystemTabCustomBarWantsTextOnly(bar)
            let keptIndices = visibleNativeIndices(controls: buttons, items: nil, in: bar)
            tabs = keptIndices.map { i in
                let btn = buttons[i]
                return I27TBTabData(customControl: btn, in: bar, index: i, count: buttons.count, selected: i == nativeIndex, dark: dark, wantsTextOnly: wantsTextOnly,
                               previous: oldData.first { $0.identity == ObjectIdentifier(btn) }
                                   ?? oldData.first { $0.nativeIndex == i })
            }
            index = tabs.firstIndex(where: { $0.nativeIndex == nativeIndex }) ?? -1
            guard tabs.allSatisfy({ $0.icon != nil || $0.selectedIcon != nil || $0.title != nil }) else {
                I27TBSystemTabNote("tab-content-update-deferred", bar); return
            }
            searchIndex = nil
            hasDouyinPlus = I27TBSystemTabCustomPlusButton(bar) != nil
            mainCount = tabs.count
            hasStandaloneCircle = hasDouyinPlus
        } else {
            guard let tabBar = bar as? UITabBar, let items = tabBar.items, let buttons = I27TBSystemTabControls(bar, items.count) else {
                I27TBSystemTabNote("native-buttons-update-deferred", bar); return
            }
            var nativeIndex = I27TBSystemTabSelectedIndex(bar, buttons)
            if nativeIndex < 0 || nativeIndex >= items.count, let selected = tabBar.selectedItem,
               let found = items.firstIndex(where: { $0 === selected }) {
                nativeIndex = found
            }
            if nativeIndex < 0 || nativeIndex >= items.count {
                I27TBSystemTabNote("selected-item-update-deferred", bar); return
            }
            guard previous?.isPresented == true || Bundle.I27TBhasTabMetalResources else {
                I27TBSystemTabNote("resources-unavailable", bar); return
            }
            let keptIndices = visibleNativeIndices(controls: buttons, items: items, in: bar)
            tabs = keptIndices.map { i in
                let item = items[i]
                return I27TBTabData(item, buttons[i], in: bar, index: i, count: items.count, selected: i == nativeIndex, dark: dark,
                               previous: oldData.first { $0.identity == ObjectIdentifier(item) }
                                   ?? oldData.first { $0.nativeIndex == i })
            }
            index = tabs.firstIndex(where: { $0.nativeIndex == nativeIndex }) ?? -1
            guard tabs.allSatisfy({ $0.title != nil || $0.icon != nil || $0.selectedIcon != nil }) else {
                I27TBSystemTabNote("tab-content-update-deferred", bar); return
            }
            searchIndex = standaloneSearchIndex(in: tabs)
            hasDouyinPlus = false
            mainCount = searchIndex != nil ? (tabs.count - 1) : tabs.count
            hasStandaloneCircle = searchIndex != nil
        }

        guard let frames = layoutFrames(for: bar, in: win, parent: hostParent, mainCount: mainCount, hasSearch: hasStandaloneCircle) else {
            previous?.recordOffscreenPosition(for: bar)
            I27TBSystemTabNote("geometry-update-deferred", bar); return
        }
        let state: I27TBSystemTabsState
        if let previous, previous.isPresented, previous.glass.superview === hostParent {
            state = previous
        } else {
            detach(bar)
            state = I27TBSystemTabsState(bar)
            guard !I27TBSystemTabIsCapturing() else { return }
            states.setObject(state, forKey: bar)
            state.glass.selectedIndex = (searchIndex != nil && index == searchIndex!) ? -1 : index
            state.glass.preferredItemWidth = isDouyin ? 60 : 66
            state.glass.ngHostFrame = frames.main
            state.apply(tabs, index: index, bar: bar, frame: frames.main, searchIndex: searchIndex, searchFrame: frames.search, hostParent: hostParent, hasDouyinPlus: hasDouyinPlus)
            state.attach(to: bar, in: hostParent, at: frames.main)
            if state.searchButton != nil {
                state.preserveReplacement(bar)
            }
            if searchIndex != nil && index == searchIndex! {
                state.apply(tabs, index: index, bar: bar, frame: frames.main, searchIndex: searchIndex, searchFrame: frames.search, hostParent: hostParent, hasDouyinPlus: hasDouyinPlus)
            }
            return
        }
        state.apply(tabs, index: index, bar: bar, frame: frames.main, searchIndex: searchIndex, searchFrame: frames.search, hostParent: hostParent, hasDouyinPlus: hasDouyinPlus)
    }

    @objc(usesOverlay:) static func usesOverlay(_ bar: UIView) -> Bool {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing(),
              let state = states.object(forKey: bar), state.isPresented else { return false }
        return state.glass.superview != nil && (I27TBSystemTabUsesChildMasking(bar) || bar.layer.mask === state.nativeMask)
    }

    @objc(hasPresentedOverlay:) static func hasPresentedOverlay(_ bar: UIView) -> Bool {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing(),
              let state = states.object(forKey: bar), state.isPresented else { return false }
        return true
    }

    @objc(overlayViewForBar:) static func overlayViewForBar(_ bar: UIView) -> UIView? {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing(),
              let state = states.object(forKey: bar), state.isPresented else { return nil }
        return state.glass
    }

    @objc(overlayFrameInBar:) static func overlayFrameInBar(_ bar: UIView) -> CGRect {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing(),
              let state = states.object(forKey: bar), state.isPresented else { return .zero }
        return state.barRelativeOverlayFrame(for: bar)
    }

    @objc(overlayForHitTest:) static func overlayForHitTest(_ bar: UIView) -> UIView? {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing(),
              let state = states.object(forKey: bar), state.isPresented else { return nil }
        guard I27TBSystemTabUsesChildMasking(bar) || bar.layer.mask === state.nativeMask else { return nil }
        if bar.window != nil, bar.superview != nil {
            state.repairForTouch(bar)
        }
        guard state.glass.superview != nil,
              !state.glass.isHidden, state.glass.alpha > 0.01,
              state.glass.isUserInteractionEnabled else { return nil }
        return state.glass
    }

    @objc(searchOverlayViewForBar:) static func searchOverlayViewForBar(_ bar: UIView) -> UIView? {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing(),
              let state = states.object(forKey: bar), state.isPresented else { return nil }
        return state.searchButton
    }

    @objc(searchOverlayFrameInBar:) static func searchOverlayFrameInBar(_ bar: UIView) -> CGRect {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing(),
              let state = states.object(forKey: bar), state.isPresented else { return .zero }
        return state.barRelativeSearchFrame(for: bar)
    }

    @objc(searchOverlayForHitTest:) static func searchOverlayForHitTest(_ bar: UIView) -> UIView? {
        guard Thread.isMainThread, I27TBIsEnabled(), !I27TBSystemTabIsCapturing(),
              let state = states.object(forKey: bar), state.isPresented else { return nil }
        guard I27TBSystemTabUsesChildMasking(bar) || bar.layer.mask === state.nativeMask else { return nil }
        if bar.window != nil, bar.superview != nil {
            state.repairForTouch(bar)
        }
        guard let search = state.searchButton,
              search.superview != nil,
              !search.isHidden, search.alpha > 0.01,
              search.isUserInteractionEnabled else { return nil }
        return search
    }
}
