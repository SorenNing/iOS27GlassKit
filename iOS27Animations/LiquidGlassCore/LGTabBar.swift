import UIKit
import QuartzCore

struct LGTabBarItem {
    var icon: UIImage?
    var selectedIcon: UIImage?
    var title: String?
    var ngBadge: String?
    var ngBadgeColor: UIColor?
    var ngBadgeImage: UIImage?
    var ngBadgeTextColor: UIColor?
    var ngLabel: String?
    var ngEnabled: Bool = true

    init(icon: UIImage? = nil, selectedIcon: UIImage? = nil, title: String? = nil) {
        self.icon = icon
        self.selectedIcon = selectedIcon
        self.title = title
    }
}

@MainActor
private final class LGTabItemCellView: UIView {
    let iconView = UIImageView()
    let titleLabel = UILabel()
    let badgeLabel = UILabel()
    private let badgeImageView = UIImageView()
    private let badgeDot = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false

        iconView.contentMode = .scaleAspectFit
        addSubview(iconView)

        titleLabel.font = UIFont.systemFont(ofSize: 10, weight: .medium)
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        badgeImageView.contentMode = .scaleToFill
        badgeImageView.isHidden = true
        addSubview(badgeImageView)

        badgeLabel.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        badgeLabel.textColor = .white
        badgeLabel.textAlignment = .center
        badgeLabel.backgroundColor = .systemRed
        badgeLabel.clipsToBounds = true
        badgeLabel.isHidden = true
        addSubview(badgeLabel)

        badgeDot.backgroundColor = .systemRed
        badgeDot.isHidden = true
        addSubview(badgeDot)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(with item: LGTabBarItem, isSelected: Bool, tint: UIColor) {
        let img = isSelected ? (item.selectedIcon ?? item.icon) : item.icon
        iconView.image = img
        iconView.tintColor = tint

        titleLabel.text = item.title
        titleLabel.textColor = tint
        titleLabel.isHidden = (item.title == nil || item.title?.isEmpty == true)

        alpha = item.ngEnabled ? 1.0 : 0.4
        accessibilityLabel = item.ngLabel ?? item.title

        let badgeColor = item.ngBadgeColor ?? .systemRed
        let badgeTextColor = item.ngBadgeTextColor ?? .white
        if let b = item.ngBadge, !b.isEmpty {
            if b == "\u{200B}" || b == "•" {
                badgeLabel.isHidden = true
                badgeImageView.isHidden = true
                badgeDot.isHidden = false
                badgeDot.backgroundColor = badgeColor
            } else {
                badgeDot.isHidden = true
                badgeLabel.isHidden = false
                badgeLabel.text = b
                badgeLabel.textColor = badgeTextColor
                if let bImg = item.ngBadgeImage {
                    badgeImageView.image = bImg
                    badgeImageView.isHidden = false
                    badgeLabel.backgroundColor = .clear
                } else {
                    badgeImageView.isHidden = true
                    badgeLabel.backgroundColor = badgeColor
                }
            }
        } else {
            badgeLabel.isHidden = true
            badgeImageView.isHidden = true
            badgeDot.isHidden = true
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        let hasTitle = !titleLabel.isHidden
        let iconSize: CGFloat = hasTitle ? 24 : 26
        let iconY: CGFloat = hasTitle ? max(6, (h - 38) * 0.5) : (h - iconSize) * 0.5
        iconView.frame = CGRect(x: (w - iconSize) * 0.5, y: iconY, width: iconSize, height: iconSize)

        if hasTitle {
            titleLabel.frame = CGRect(x: 4, y: iconView.frame.maxY + 2, width: max(0, w - 8), height: 13)
        }

        if !badgeDot.isHidden {
            let dotSize: CGFloat = 8
            badgeDot.frame = CGRect(x: iconView.frame.maxX - 2, y: iconView.frame.minY - 2, width: dotSize, height: dotSize)
            badgeDot.layer.cornerRadius = dotSize * 0.5
        } else if !badgeLabel.isHidden {
            let textW = badgeLabel.intrinsicContentSize.width
            let bw = max(16, textW + 8)
            let bh: CGFloat = 16
            let bf = CGRect(x: iconView.frame.maxX - 6, y: iconView.frame.minY - 4, width: bw, height: bh)
            badgeLabel.frame = bf
            badgeLabel.layer.cornerRadius = bh * 0.5
            badgeImageView.frame = bf
        }
    }
}

/// 1:1 Swift port of @glass-hq/liquid-glass GlassTabBar + TabsMotion + Lens.
@MainActor
final class LGTabBar: UIView {
    static let nativeUnselectedTint: UIColor = UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 0.92, alpha: 0.92)
            : UIColor(white: 0.08, alpha: 0.92)
    }

    // MARK: - Host / Bridge API
    weak var ngExcludedBar: UIView? {
        didSet {
            backgroundGlassView.excludedBar = ngExcludedBar
            lensSurface.excludedBar = ngExcludedBar
        }
    }
    var ngActivateNative: ((Int) -> Int?)?
    var ngOnInteractionEnded: (() -> Void)?
    var ngUseHostPosition: Bool = false
    var ngDeferDragActivation: Bool = false
    var ngHostFrame: CGRect = .zero
    var barHeight: CGFloat = 62
    var preferredItemWidth: CGFloat = 66
    var ngGlassDidPresent: (() -> Void)? {
        didSet { backgroundGlassView.onPresent = ngGlassDidPresent }
    }

    var selectedTintColor: UIColor = .systemBlue {
        didSet { applyItemColors() }
    }
    var unselectedTintColor: UIColor = LGTabBar.nativeUnselectedTint {
        didSet { applyItemColors() }
    }

    var items: [LGTabBarItem] = [] {
        didSet {
            guard !isRefreshingItems else { return }
            rebuildItemViews()
            setNeedsLayout()
        }
    }

    var selectedIndex: Int = 0 {
        didSet {
            if selectedIndex >= 0 && selectedIndex < items.count {
                if !isHeld {
                    let cx = centerX(for: selectedIndex)
                    xSpring.to(cx, LGTiming(response: 0.4, damping: 0.85))
                    if oldValue < 0 { xSpring.jump(cx) }
                    ensureAnimating()
                }
            }
            applyItemColors()
            updateStaticSelectionVisibility()
        }
    }

    var ngHostIsInteracting: Bool { isHeld || isLanding || lensGlassSpring.value > 0.005 }
    private var ngReparentDepth: Int = 0
    var ngIsReparenting: Bool { ngReparentDepth > 0 }

    // MARK: - Subviews (1:1 tabs.ts structure: background glass, pill, row, tinted row, lens)
    private let backgroundGlassView = LGGlassSurface(frame: .zero)
    private let selectionPillView = UIView(frame: .zero)
    private let itemsRow = UIView(frame: .zero)
    private let tintedRow = UIView(frame: .zero)
    private let lensSurface = LGGlassSurface(frame: .zero)

    private var itemViews: [LGTabItemCellView] = []
    private var tintedItemViews: [LGTabItemCellView] = []
    private var isRefreshingItems = false

    // MARK: - Motion State (1:1 tabs.ts + lens.ts + flex.ts)
    private let insetPt: CGFloat = 4.0
    private let growsRatio: CGFloat = 16.0 / 62.0
    private let magnifiedScale: CGFloat = 0.16
    private let hangSeconds: Float = 0.22

    private let xSpring = LGSpring(0, LGTiming(response: 0.4, damping: 0.85))
    private let lensSizeSpring = LGSpring(0, LGTiming(response: 0.25, damping: 1.0))
    private let lensGlassSpring = LGSpring(0, LGTiming(response: 0.25, damping: 1.0))
    private let flex = LGFlex()
    private let drift = LGDrift()

    private var isHeld = false
    private var isDragged = false
    private var isLanding = false
    private var upTime: Float = 0
    private var dragAnchorX: CGFloat = 0
    private var dragStartX: CGFloat = 0
    private var hoveredIndex: Int = 0
    private var pendingDeferredIndex: Int?
    private var selectionPillForcedHidden = false
    private var mergedSearchRect: CGRect?
    private var mergedSearchLight: LGFingerLight?
    private weak var mergedSearchView: UIView?
    private var autoDetectedDark: Bool?

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var lastIdleRefresh: CFTimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        backgroundGlassView.featureModule = .tabBar
        backgroundGlassView.cornerRadiusValue = -1
        backgroundGlassView.keepOutputTexture = false
        backgroundGlassView.useSharedWindowBackdrop = false
        backgroundGlassView.autoLiveBackdrop = false
        addSubview(backgroundGlassView)

        // Resting selection pill: slightly darker than the glass in both light and dark (measured.md)
        selectionPillView.isUserInteractionEnabled = false
        selectionPillView.layer.cornerCurve = .continuous
        addSubview(selectionPillView)

        itemsRow.isUserInteractionEnabled = false
        addSubview(itemsRow)

        tintedRow.isUserInteractionEnabled = false
        tintedRow.alpha = 0.0 // Only rendered inside lens uContent texture
        addSubview(tintedRow)

        lensSurface.featureModule = .tabBar
        lensSurface.isLens = true
        lensSurface.skipWindowBackdropForLens = true
        lensSurface.cornerRadiusValue = -1
        lensSurface.contentSourceView = tintedRow
        lensSurface.extraExcludedViews = [itemsRow, selectionPillView]
        lensSurface.isHidden = true
        addSubview(lensSurface)

        backgroundGlassView.onToneChanged = { [weak self] dark in
            guard let self else { return }
            self.autoDetectedDark = dark
            self.updateSelectionPillColor()
            self.applyItemColors()
        }

        updateSelectionPillColor()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        displayLink?.invalidate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            invalidateBackground()
            ensureAnimating()
        } else if !ngIsReparenting {
            stopDisplayLink()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateSelectionPillColor()
        applyItemColors()
        updateLayoutFromPhysics()
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { [weak self] in
            guard let self, self.window != nil else { return }
            self.invalidateBackground()
            self.updateLayoutFromPhysics()
        }
    }

    private func effectiveIsDark() -> Bool {
        let appRaw = LUI27Config.shared.appearanceMode(for: .tabBar)
        if appRaw == LGAppearanceMode.light.rawValue { return false }
        if appRaw == LGAppearanceMode.dark.rawValue { return true }
        if let win = window { return win.traitCollection.userInterfaceStyle == .dark }
        return traitCollection.userInterfaceStyle == .dark
    }

    func ngSetMergedSearchRect(_ rectInSelf: CGRect?, light: LGFingerLight? = nil, searchView: UIView? = nil) {
        if let sv = searchView, mergedSearchView !== sv {
            mergedSearchView = sv
            backgroundGlassView.extraExcludedViews = [sv]
            lensSurface.extraExcludedViews = [itemsRow, selectionPillView, sv]
        } else if rectInSelf == nil && mergedSearchView != nil {
            mergedSearchView = nil
            backgroundGlassView.extraExcludedViews = []
            lensSurface.extraExcludedViews = [itemsRow, selectionPillView]
        }
        if mergedSearchRect == rectInSelf && mergedSearchLight?.amount == light?.amount && mergedSearchLight?.x == light?.x {
            if rectInSelf == nil || !backgroundGlassView.mergeShapes.isEmpty {
                return
            }
        }
        mergedSearchRect = rectInSelf
        mergedSearchLight = light
        updateLayoutFromPhysics()
    }

    private func updateSelectionPillColor() {
        let dark = effectiveIsDark()
        // Matches glassapp.dev screenshot: subtle darker capsule over the glass surface
        selectionPillView.backgroundColor = dark
            ? UIColor(white: 1.0, alpha: 0.14)
            : UIColor(white: 0.0, alpha: 0.09)
    }

    // MARK: - Bridge Lifecycle Helpers

    func ngBeginReparenting() { ngReparentDepth += 1 }
    func ngEndReparenting() {
        if ngReparentDepth > 0 { ngReparentDepth -= 1 }
        if ngReparentDepth == 0 && window == nil { stopDisplayLink() }
    }

    func ngPrepareReplacement() {
        invalidateBackground()
    }

    func invalidateBackground() {
        updateSelectionPillColor()
        backgroundGlassView.invalidateBackdrop()
        if !lensSurface.isHidden {
            lensSurface.invalidateBackdrop()
        }
    }

    func ngRefreshItems(_ refreshed: [LGTabBarItem], changed: [Int]) {
        guard itemViews.count == refreshed.count else {
            items = refreshed
            return
        }
        isRefreshingItems = true
        items = refreshed
        isRefreshingItems = false
        for i in changed where itemViews.indices.contains(i) {
            let selected = (i == selectedIndex)
            itemViews[i].configure(with: items[i], isSelected: selected, tint: selected ? selectedTintColor : unselectedTintColor)
            tintedItemViews[i].configure(with: items[i], isSelected: true, tint: selectedTintColor)
        }
    }

    func ngSetSelectionPillHidden(_ hidden: Bool) {
        selectionPillForcedHidden = hidden
        updateStaticSelectionVisibility()
    }

    func ngApplySelection(_ index: Int) {
        if index < 0 {
            selectionPillForcedHidden = true
            selectedIndex = -1
            updateStaticSelectionVisibility()
            return
        }
        selectionPillForcedHidden = false
        guard index != selectedIndex else { return }
        selectedIndex = index
    }

    func ngApplyHostFrame(_ next: CGRect) {
        if ngHostIsInteracting { ngCancelInteractionIfNeeded() }
        ngHostFrame = next
        frame = next
        setNeedsLayout()
        invalidateBackground()
    }

    func ngCancelInteractionIfNeeded() {
        guard isHeld || isLanding || lensGlassSpring.value > 0 else { return }
        isHeld = false
        isDragged = false
        isLanding = false
        pendingDeferredIndex = nil
        flex.release()
        lensSizeSpring.jump(0)
        lensGlassSpring.jump(0)
        drift.reset()
        lensSurface.isHidden = true
        updateStaticSelectionVisibility()
        updateLayoutFromPhysics()
        stopDisplayLink()
        ngOnInteractionEnded?()
    }

    func ngHealStuckInteraction() {
        if !isHeld && !isLanding && lensGlassSpring.value <= 0.002 && !lensSurface.isHidden {
            lensSurface.isHidden = true
            updateStaticSelectionVisibility()
        }
    }

    // MARK: - Layout

    private func rebuildItemViews() {
        itemViews.forEach { $0.removeFromSuperview() }
        tintedItemViews.forEach { $0.removeFromSuperview() }
        itemViews.removeAll()
        tintedItemViews.removeAll()

        for item in items {
            let v = LGTabItemCellView(frame: .zero)
            itemsRow.addSubview(v)
            itemViews.append(v)

            let tv = LGTabItemCellView(frame: .zero)
            tintedRow.addSubview(tv)
            tintedItemViews.append(tv)
        }
        applyItemColors()
    }

    private func applyItemColors() {
        let autoUnselected: UIColor = effectiveIsDark()
            ? UIColor(white: 0.92, alpha: 0.92)
            : UIColor(white: 0.08, alpha: 0.92)
        let effectiveUnselected = (LUI27Config.shared.appearanceMode(for: .tabBar) == LGAppearanceMode.auto.rawValue && autoDetectedDark != nil)
            ? autoUnselected
            : unselectedTintColor
        for i in items.indices {
            guard itemViews.indices.contains(i), tintedItemViews.indices.contains(i) else { continue }
            let selected = (i == selectedIndex)
            itemViews[i].configure(with: items[i], isSelected: selected, tint: selected ? selectedTintColor : effectiveUnselected)
            tintedItemViews[i].configure(with: items[i], isSelected: true, tint: selectedTintColor)
        }
    }

    private func updateStaticSelectionVisibility() {
        let showStatic = !selectionPillForcedHidden && selectedIndex >= 0 && selectedIndex < items.count
        selectionPillView.isHidden = !showStatic
        selectionPillView.alpha = showStatic ? CGFloat(1.0 - lgClamp(lensGlassSpring.value)) : 0.0
    }

    private func slotRect(for index: Int) -> CGRect {
        let count = max(1, items.count)
        let w = bounds.width / CGFloat(count)
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let visualIdx = isRTL ? (count - 1 - index) : index
        return CGRect(x: CGFloat(visualIdx) * w, y: 0, width: w, height: bounds.height)
    }

    private func centerX(for index: Int) -> Float {
        guard items.indices.contains(index) else { return Float(bounds.midX) }
        return Float(slotRect(for: index).midX)
    }

    private func tabIndex(at x: CGFloat) -> Int {
        guard !items.isEmpty else { return 0 }
        if items.indices.contains(selectedIndex), slotRect(for: selectedIndex).contains(CGPoint(x: x, y: bounds.midY)) {
            return selectedIndex
        }
        var best = 0
        var bestDist = CGFloat.greatestFiniteMagnitude
        for i in items.indices {
            let d = abs(slotRect(for: i).midX - x)
            if d < bestDist {
                bestDist = d
                best = i
            }
        }
        return best
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }

        let bgFrame = mergedSearchRect.map { bounds.union($0) } ?? bounds
        backgroundGlassView.frame = bgFrame
        itemsRow.frame = bounds
        tintedRow.frame = bounds

        for i in itemViews.indices {
            let r = slotRect(for: i)
            itemViews[i].frame = r
            tintedItemViews[i].frame = r
        }

        if !ngHostIsInteracting && items.indices.contains(selectedIndex) {
            xSpring.jump(centerX(for: selectedIndex))
        }
        let tabW = items.indices.contains(max(0, selectedIndex)) ? slotRect(for: max(0, selectedIndex)).width : bounds.width
        let restW = Float(max(20, tabW - 2 * insetPt))
        let restH = Float(max(20, bounds.height - 2 * insetPt))
        let box = CGRect(x: CGFloat(xSpring.value) - CGFloat(restW) * 0.5,
                         y: bounds.midY - CGFloat(restH) * 0.5,
                         width: max(1, CGFloat(restW)),
                         height: max(1, CGFloat(restH)))
        if !ngHostIsInteracting {
            selectionPillView.frame = box
            selectionPillView.layer.cornerRadius = box.height * 0.5
            updateStaticSelectionVisibility()
        }
        // Synchronously update lightweight backboardd glass geometry (0 CPU capture, never re-enters layoutSubviews)
        if backgroundGlassView.isUsingNativeBackboard || LGBackboardUIBridge.shared.isAvailable {
            updateBackgroundGlassGeometryOnly()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.updateLayoutFromPhysics()
            }
        }
    }

    // The native single-filter path reconstructs a *right*-hand orb. A left
    // orb must use the existing two-shape path, never a negative bogus gap.
    // Keep actual coordinates (including deformation) for both renderers.
    private func applySearchPair(main: CGRect, orb: CGRect) {
        backgroundGlassView.stretchScale = CGPoint(x: 1, y: 1)
        backgroundGlassView.shapeOffset = .zero
        backgroundGlassView.mergeSmoothing = 12
        backgroundGlassView.mergeShapes = [
            (main, main.height * 0.5),
            (orb, orb.height * 0.5),
        ]
    }

    private func updateBackgroundGlassGeometryOnly() {
        guard !bounds.isEmpty else { return }
        if let sr = mergedSearchRect, !sr.isEmpty {
            let unionRect = bounds.union(sr)
            backgroundGlassView.frame = unionRect
            let sx = CGFloat(flex.scaleX.value)
            let sy = CGFloat(flex.scaleY.value)
            let dx = CGFloat(flex.x.value)
            let dy = CGFloat(flex.y.value)
            let mainW = bounds.width * sx
            let mainH = bounds.height * sy
            let mainRect = CGRect(
                x: (bounds.midX + dx - mainW * 0.5) - unionRect.minX,
                y: (bounds.midY + dy - mainH * 0.5) - unionRect.minY,
                width: mainW,
                height: mainH
            )
            let searchInUnion = CGRect(
                x: sr.minX - unionRect.minX,
                y: sr.minY - unionRect.minY,
                width: sr.width,
                height: sr.height
            )
            applySearchPair(main: mainRect, orb: searchInUnion)
        } else {
            backgroundGlassView.frame = bounds
            backgroundGlassView.mergeShapes = []
            backgroundGlassView.stretchScale = CGPoint(x: CGFloat(flex.scaleX.value), y: CGFloat(flex.scaleY.value))
            backgroundGlassView.shapeOffset = CGPoint(x: CGFloat(flex.x.value), y: CGFloat(flex.y.value))
        }
        backgroundGlassView.renderFrame(forceCapture: false)
    }

    // MARK: - Touch Handling (1:1 tabs.ts)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, !items.isEmpty else { return }
        let pt = touch.location(in: self)
        hoveredIndex = tabIndex(at: pt.x)
        dragAnchorX = pt.x - CGFloat(centerX(for: hoveredIndex))
        dragStartX = pt.x
        isHeld = true
        isDragged = false
        isLanding = false
        upTime = 0

        lensSizeSpring.to(1.0, LGTiming(response: 0.25, damping: 1.0))
        lensGlassSpring.to(1.0, LGTiming(response: 0.25, damping: 1.0))
        xSpring.to(centerX(for: hoveredIndex), LGTiming(response: 0.4, damping: 0.85))
        flex.press(at: pt, width: Float(bounds.width), height: Float(bounds.height),
                   reducedMotion: UIAccessibility.isReduceMotionEnabled)

        ensureAnimating()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isHeld, let touch = touches.first, !items.isEmpty else { return }
        let pt = touch.location(in: self)
        flex.move(at: pt, reducedMotion: UIAccessibility.isReduceMotionEnabled)
        if abs(pt.x - dragStartX) >= insetPt {
            isDragged = true
        }
        if isDragged {
            let half = slotRect(for: hoveredIndex).width * 0.5
            let raw = pt.x - dragAnchorX
            let minX = half
            let maxX = bounds.width - half
            let clampedX: CGFloat
            if raw < minX {
                clampedX = minX - CGFloat(lgBand(Float(minX - raw)))
            } else if raw > maxX {
                clampedX = maxX + CGFloat(lgBand(Float(raw - maxX)))
            } else {
                clampedX = raw
            }
            xSpring.to(Float(clampedX), LGTiming(response: 0.2, damping: 0.85))
            hoveredIndex = tabIndex(at: pt.x)
        }
        ensureAnimating()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch(cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch(cancelled: true)
    }

    private func finishTouch(cancelled: Bool) {
        guard isHeld else { return }
        isHeld = false
        flex.release()

        let next = cancelled ? selectedIndex : hoveredIndex
        let same = (next == selectedIndex)

        if abs(xSpring.value - xSpring.target) < 8.0 {
            // Will lower once hangSeconds >= 0.22
        } else {
            isLanding = true
        }

        if !cancelled && items.indices.contains(next) && items[next].ngEnabled {
            selectedIndex = next
            xSpring.to(centerX(for: next), LGTiming(response: 0.4, damping: 0.85))
            if !same || !isDragged {
                if ngDeferDragActivation && isDragged {
                    pendingDeferredIndex = next
                } else {
                    _ = ngActivateNative?(next)
                }
            }
        } else if items.indices.contains(selectedIndex) {
            xSpring.to(centerX(for: selectedIndex), LGTiming(response: 0.4, damping: 0.85))
        }
        ensureAnimating()
    }

    // MARK: - 120Hz Physics Loop (1:1 tabs.ts + lens.ts)

    private func ensureAnimating() {
        guard window != nil else { return }
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(stepFrame(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
            lastTimestamp = 0
        }
        displayLink?.isPaused = false
    }

    private func stopDisplayLink() {
        displayLink?.invalidate(); displayLink = nil
    }

    @objc private func stepFrame(_ link: CADisplayLink) {
        guard window != nil, !bounds.isEmpty else {
            stopDisplayLink()
            return
        }
        let now = link.timestamp
        let dt: Float = lastTimestamp > 0 ? Float(min(0.05, max(1.0 / 240.0, now - lastTimestamp))) : (1.0 / 60.0)
        lastTimestamp = now

        let xMoving = xSpring.step(dt, rest: 0.01)
        let flexMoving = flex.step(dt)

        if isLanding && abs(xSpring.value - xSpring.target) < 8.0 {
            isLanding = false
        }

        upTime += dt
        if !isHeld && !isLanding && lensSizeSpring.target == 1.0 && upTime >= hangSeconds {
            lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
            lensGlassSpring.to(0.0, LGTiming(response: 0.4, damping: 1.0))
        }

        let wasUp = lensGlassSpring.value > 0 || lensGlassSpring.target > 0
        let sMoving = lensSizeSpring.step(dt, rest: 1e-3)
        let gMoving = lensGlassSpring.step(dt, rest: 0.002)
        var driftMoving = false

        let tabW = items.indices.contains(max(0, selectedIndex)) ? slotRect(for: max(0, selectedIndex)).width : bounds.width
        let restW = Float(max(20, tabW - 2 * insetPt))
        let restH = Float(max(20, bounds.height - 2 * insetPt))
        let growDelta = Float(growsRatio * bounds.height)
        let liftedW = Float(tabW) + growDelta
        let liftedH = restH + growDelta

        if wasUp {
            driftMoving = drift.step(dt)
            let tw = (lensSizeSpring.target == 1.0) ? liftedW : restW
            let th = (lensSizeSpring.target == 1.0) ? liftedH : restH
            let drawn = CGPoint(x: CGFloat(xSpring.value + drift.x.value), y: bounds.midY + CGFloat(drift.y.value))
            drift.follow(at: drawn, width: tw, height: th, held: isHeld, dt: dt,
                         reducedMotion: UIAccessibility.isReduceMotionEnabled)
        }

        let stillMoving = xMoving || flexMoving || sMoving || gMoving || driftMoving || isHeld || isLanding || lensSizeSpring.target == 1.0
        if stillMoving {
            displayLink?.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            updateLayoutFromPhysics()
        } else {
            if let deferred = pendingDeferredIndex {
                pendingDeferredIndex = nil
                _ = ngActivateNative?(deferred)
            }
            ngOnInteractionEnded?()
            // Physics settled; global 120Hz LGGlobalBackdropLoop keeps backgroundGlassView live with zero residue
            updateLayoutFromPhysics()
            stopDisplayLink()
        }
    }

    private func updateLayoutFromPhysics() {
        guard !bounds.isEmpty else { return }

        // Apply Flex stretch & finger light + GlassGroup (spacing=6) merge with standalone search button
        var activeLight = flex.light
        if let sr = mergedSearchRect, !sr.isEmpty {
            let unionRect = bounds.union(sr)
            backgroundGlassView.frame = unionRect
            let sx = CGFloat(flex.scaleX.value)
            let sy = CGFloat(flex.scaleY.value)
            let dx = CGFloat(flex.x.value)
            let dy = CGFloat(flex.y.value)
            let mainW = bounds.width * sx
            let mainH = bounds.height * sy
            let mainRect = CGRect(
                x: (bounds.midX + dx - mainW * 0.5) - unionRect.minX,
                y: (bounds.midY + dy - mainH * 0.5) - unionRect.minY,
                width: mainW,
                height: mainH
            )
            let searchInUnion = CGRect(
                x: sr.minX - unionRect.minX,
                y: sr.minY - unionRect.minY,
                width: sr.width,
                height: sr.height
            )
            applySearchPair(main: mainRect, orb: searchInUnion)
            if let cur = activeLight, cur.amount > 0.001 {
                activeLight = LGFingerLight(
                    amount: cur.amount,
                    fill: cur.fill,
                    x: cur.x - Float(unionRect.minX),
                    y: cur.y - Float(unionRect.minY),
                    radius: cur.radius
                )
            } else if let sLight = mergedSearchLight, sLight.amount > 0.001 {
                activeLight = LGFingerLight(
                    amount: sLight.amount,
                    fill: sLight.fill,
                    x: sLight.x + Float(sr.minX - unionRect.minX),
                    y: sLight.y + Float(sr.minY - unionRect.minY),
                    radius: sLight.radius
                )
            }
        } else {
            backgroundGlassView.frame = bounds
            backgroundGlassView.mergeShapes = []
            backgroundGlassView.stretchScale = CGPoint(x: CGFloat(flex.scaleX.value), y: CGFloat(flex.scaleY.value))
            backgroundGlassView.shapeOffset = CGPoint(x: CGFloat(flex.x.value), y: CGFloat(flex.y.value))
        }
        backgroundGlassView.fingerLight = activeLight
        backgroundGlassView.renderFrame(forceCapture: false)

        let tabW = items.indices.contains(max(0, selectedIndex)) ? slotRect(for: max(0, selectedIndex)).width : bounds.width
        let restW = Float(max(20, tabW - 2 * insetPt))
        let restH = Float(max(20, bounds.height - 2 * insetPt))
        let growDelta = Float(growsRatio * bounds.height)
        let liftedW = Float(tabW) + growDelta
        let liftedH = restH + growDelta

        let amount = lensSizeSpring.value
        let w = CGFloat(lgMix(restW, liftedW, amount) * drift.scaleX.value)
        let h = CGFloat(lgMix(restH, liftedH, amount) * drift.scaleY.value)
        let flexSx = CGFloat(flex.scaleX.value)
        let flexDx = CGFloat(flex.x.value)
        let flexDy = CGFloat(flex.y.value)
        let rawCx = CGFloat(xSpring.value + drift.x.value * drift.scaleX.value)
        let cx = bounds.midX + (rawCx - bounds.midX) * flexSx + flexDx
        let cy = bounds.midY + flexDy + CGFloat(drift.y.value * drift.scaleY.value)

        let box = CGRect(x: cx - w * 0.5, y: cy - h * 0.5, width: max(1, w), height: max(1, h))
        selectionPillView.frame = box
        selectionPillView.layer.cornerRadius = box.height * 0.5
        updateStaticSelectionVisibility()

        // Scale tinted copy inside lens (1.0 -> 1.16)
        let mag = 1.0 + magnifiedScale * CGFloat(lgClamp(lensSizeSpring.value))
        for copy in tintedItemViews {
            copy.transform = CGAffineTransform(scaleX: mag, y: mag)
        }

        let glassVal = lgClamp(lensGlassSpring.value)
        if glassVal > 0.002 {
            lensSurface.frame = bounds
            lensSurface.mergeShapes = [(box, box.height * 0.5)]
            lensSurface.lensLift = glassVal
            lensSurface.isHidden = false
            lensSurface.renderFrame(forceCapture: false)
        } else {
            lensSurface.isHidden = true
        }
    }
}

/// 1:1 @glass-hq/liquid-glass GlassButton for standalone Search button inside GlassGroup.
@MainActor
final class LGSearchGlassButton: UIView {
    private let iconView = UIImageView()
    private let badgeLabel = UILabel()
    private let badgeDot = UIView()
    private let flex = LGFlex()
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var isPressedState = false
    private(set) var isEnabledState = true

    // Host visibility is transient (transitions, foregrounding, mask repair).
    // Keep the native item's availability independent of that presentation.
    func syncHostInteraction(_ interactive: Bool) {
        let enabled = interactive && isEnabledState
        if !enabled && isPressedState {
            setPressedAppearance(false)
            flex.release()
            ensureAnimating()
        }
        if isUserInteractionEnabled != enabled { isUserInteractionEnabled = enabled }
    }

    var onActivate: (() -> Void)?
    var onFlexChanged: ((CGRect, LGFingerLight?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        addSubview(iconView)

        badgeLabel.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        badgeLabel.textColor = .white
        badgeLabel.textAlignment = .center
        badgeLabel.backgroundColor = .systemRed
        badgeLabel.clipsToBounds = true
        badgeLabel.isHidden = true
        badgeLabel.isUserInteractionEnabled = false
        addSubview(badgeLabel)

        badgeDot.backgroundColor = .systemRed
        badgeDot.isHidden = true
        badgeDot.isUserInteractionEnabled = false
        addSubview(badgeDot)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        displayLink?.invalidate()
    }

    func configure(
        icon: UIImage?,
        selectedIcon: UIImage?,
        accessibility: String?,
        badge: String?,
        badgeColor: UIColor?,
        selectedTint: UIColor,
        unselectedTint: UIColor,
        isSelected: Bool,
        isEnabled: Bool
    ) {
        let fallback = UIImage(systemName: "magnifyingglass")
        let img = (isSelected ? (selectedIcon ?? icon) : icon) ?? fallback
        iconView.image = img?.withRenderingMode(.alwaysTemplate)
        iconView.tintColor = isSelected ? selectedTint : unselectedTint
        accessibilityLabel = accessibility ?? "Search"
        isEnabledState = isEnabled
        if !isEnabled { syncHostInteraction(false) }
        accessibilityTraits = isEnabled ? [.button] : [.button, .notEnabled]

        let bColor = badgeColor ?? .systemRed
        if let b = badge, !b.isEmpty {
            if b == "\u{200B}" || b == "•" {
                badgeLabel.isHidden = true
                badgeDot.isHidden = false
                badgeDot.backgroundColor = bColor
            } else {
                badgeDot.isHidden = true
                badgeLabel.isHidden = false
                badgeLabel.text = b
                badgeLabel.backgroundColor = bColor
            }
        } else {
            badgeLabel.isHidden = true
            badgeDot.isHidden = true
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        let iconSize = min(24.0, min(w, h) * 0.42)
        iconView.frame = CGRect(x: (w - iconSize) * 0.5, y: (h - iconSize) * 0.5, width: iconSize, height: iconSize)
        if !badgeDot.isHidden {
            let dot: CGFloat = 8
            badgeDot.frame = CGRect(x: iconView.frame.maxX - 2, y: iconView.frame.minY - 2, width: dot, height: dot)
            badgeDot.layer.cornerRadius = dot * 0.5
        } else if !badgeLabel.isHidden {
            let tw = badgeLabel.intrinsicContentSize.width
            let bw = max(16, tw + 8)
            let bh: CGFloat = 16
            badgeLabel.frame = CGRect(x: iconView.frame.maxX - 6, y: iconView.frame.minY - 4, width: bw, height: bh)
            badgeLabel.layer.cornerRadius = bh * 0.5
        }
    }

    func currentDeformedRect(restingFrame: CGRect) -> CGRect {
        let w = restingFrame.width * CGFloat(flex.scaleX.value)
        let h = restingFrame.height * CGFloat(flex.scaleY.value)
        return CGRect(
            x: restingFrame.midX + CGFloat(flex.x.value) - w * 0.5,
            y: restingFrame.midY + CGFloat(flex.y.value) - h * 0.5,
            width: w,
            height: h
        )
    }

    private func setPressedAppearance(_ pressed: Bool) {
        if isPressedState == pressed { return }
        isPressedState = pressed
        UIView.animate(withDuration: pressed ? 0.1 : 0.4, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.iconView.alpha = pressed ? 0.6 : 1.0
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isEnabledState, isUserInteractionEnabled, let touch = touches.first else { return }
        let pt = touch.location(in: self)
        setPressedAppearance(true)
        flex.press(at: pt, width: Float(bounds.width), height: Float(bounds.height),
                   reducedMotion: UIAccessibility.isReduceMotionEnabled)
        ensureAnimating()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isPressedState, isEnabledState, isUserInteractionEnabled, let touch = touches.first else { return }
        let pt = touch.location(in: self)
        flex.move(at: pt, reducedMotion: UIAccessibility.isReduceMotionEnabled)
        ensureAnimating()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let mayActivate = isPressedState && isEnabledState && isUserInteractionEnabled && !isHidden && alpha > 0.01
        setPressedAppearance(false)
        flex.release()
        ensureAnimating()
        if mayActivate, let pt = touches.first?.location(in: self), bounds.insetBy(dx: -12, dy: -12).contains(pt) {
            onActivate?()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        setPressedAppearance(false)
        flex.release()
        ensureAnimating()
    }

    private func ensureAnimating() {
        guard window != nil else { return }
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(stepFlex(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
            lastTimestamp = 0
        }
        displayLink?.isPaused = false
    }

    @objc private func stepFlex(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt: Float = lastTimestamp > 0 ? Float(min(0.05, max(1.0 / 240.0, now - lastTimestamp))) : (1.0 / 60.0)
        lastTimestamp = now

        let moving = flex.step(dt)
        let localRect = currentDeformedRect(restingFrame: CGRect(origin: .zero, size: bounds.size))
        onFlexChanged?(localRect, flex.light)
        if !moving {
            displayLink?.invalidate(); displayLink = nil
        }
    }
}
