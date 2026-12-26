import UIKit
import QuartzCore

/// 1:1 Swift port of @glass-hq/liquid-glass controls/segmented.ts
@MainActor
final class LGSegmentedControl: LGInputControl {
    private let grows = CGSize(width: 24.0, height: 16.0)
    private let slop: CGFloat = 4.0

    private let trackView = UIView(frame: .zero)
    private let glassTrackView = LGGlassSurface(frame: .zero)
    private let restingPill = UIView(frame: .zero)
    private let labelsRow = UIView(frame: .zero)
    private let tintedRow = UIView(frame: .zero)
    private let lensSurface = LGGlassSurface(frame: .zero)

    private struct Item: Equatable {
        let title: String?
        let image: UIImage?
        let enabled: Bool
        let width: CGFloat
        let offset: CGSize
    }
    private var items: [Item] = []
    private var labels: [UILabel] = []
    private var tintedLabels: [UILabel] = []
    private var icons: [UIImageView] = []
    private var tintedIcons: [UIImageView] = []
    private var nativeFrames: [CGRect] = []
    private var segmentFrames: [CGRect] = []
    private var prefersContentWidths = false
    private let xSpring = LGSpring(0.0, LGTiming(response: 0.4, damping: 0.85))
    private let widthSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))
    private let lensSizeSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))
    private let lensGlassSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))

    private var startX: CGFloat = 0
    private var pressedIndex: Int = UISegmentedControl.noSegment
    private var overIndex: Int?
    private var upTime: Float = 0
    private let hangSeconds: Float = 0.22
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var selectedIndex = UISegmentedControl.noSegment
    private var momentaryPulse: Int?

    var floatsOnGlass: Bool = false {
        didSet {
            guard oldValue != floatsOnGlass else { return }
            trackView.isHidden = floatsOnGlass
            glassTrackView.isHidden = !floatsOnGlass
            setNeedsLayout()
        }
    }

    func syncSegments(from host: UISegmentedControl) {
        let next = (0..<host.numberOfSegments).map { i -> Item in
            let action = host.actionForSegment(at: i)
            return Item(title: host.titleForSegment(at: i) ?? action?.title,
                        image: host.imageForSegment(at: i) ?? action?.image,
                        enabled: host.isEnabledForSegment(at: i) && action?.attributes.contains(.disabled) != true,
                        width: host.widthForSegment(at: i), offset: host.contentOffsetForSegment(at: i))
        }
        // Match native hit rects for uneven widths when UIKit exposes them.
        // Fall back to the public width/content policy on other hierarchies.
        var rects = host.subviews.filter {
            $0 !== self && NSStringFromClass(type(of: $0)).hasSuffix("UISegment")
        }.map { $0.frame }.sorted { $0.minX < $1.minX }
        if rects.count != next.count || rects.contains(where: { $0.isEmpty }) { rects = [] }
        if host.effectiveUserInterfaceLayoutDirection == .rightToLeft { rects.reverse() }
        if items != next || nativeFrames != rects || prefersContentWidths != host.apportionsSegmentWidthsByContent {
            if items != next {
                items = next
                rebuildLabels()
            }
            nativeFrames = rects
            prefersContentWidths = host.apportionsSegmentWidthsByContent
            setNeedsLayout()
        }
        if !host.isEnabled || (pressedIndex >= 0 && !canPress(pressedIndex)) {
            clearPress()
            momentaryPulse = nil
        }
        syncSelection(from: host)
    }

    func syncSelection(from host: UISegmentedControl) {
        let index = host.selectedSegmentIndex
        let next = !host.isMomentary && items.indices.contains(index) ? index : UISegmentedControl.noSegment
        if !host.isMomentary { momentaryPulse = nil }
        guard next != selectedIndex else { return }
        let first = selectedIndex == UISegmentedControl.noSegment
        selectedIndex = next
        if overIndex == nil {
            if items.indices.contains(next) { target(next, jump: first) }
            else { lowerLens() }
        }
        updateColors()
        stepPhysics(0)
        ensureAnimating()
    }

    private func canPress(_ index: Int) -> Bool {
        items.indices.contains(index) && items[index].enabled && isEnabled
    }

    private func target(_ index: Int, jump: Bool = false) {
        guard items.indices.contains(index) else { return }
        xSpring.to(Float(centerX(for: index)), LGTiming(response: 0.4, damping: 0.85))
        widthSpring.to(Float(pillWidth(for: index)), LGTiming(response: 0.25, damping: 1.0))
        if jump {
            xSpring.jump(xSpring.target)
            widthSpring.jump(widthSpring.target)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        tag = 7391499
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        trackView.isUserInteractionEnabled = false
        trackView.layer.cornerCurve = .continuous
        addSubview(trackView)

        glassTrackView.isUserInteractionEnabled = false
        glassTrackView.cornerRadiusValue = -1
        glassTrackView.paddingPt = 12.0
        glassTrackView.useSharedWindowBackdrop = true
        glassTrackView.autoLiveBackdrop = true
        glassTrackView.isHidden = true
        addSubview(glassTrackView)

        restingPill.isUserInteractionEnabled = false
        restingPill.layer.cornerCurve = .continuous
        restingPill.layer.shadowColor = UIColor.black.cgColor
        restingPill.layer.shadowOpacity = 0.12
        restingPill.layer.shadowRadius = 3.0
        restingPill.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(restingPill)

        labelsRow.isUserInteractionEnabled = false
        addSubview(labelsRow)

        tintedRow.isUserInteractionEnabled = false
        tintedRow.alpha = 0.0
        addSubview(tintedRow)

        lensSurface.isLens = true
        lensSurface.liftedMaterial = .lens
        lensSurface.cornerRadiusValue = -1
        lensSurface.contentSourceView = tintedRow
        lensSurface.extraExcludedViews = [labelsRow, restingPill]
        lensSurface.isHidden = true
        addSubview(lensSurface)

        updateColors()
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
            if floatsOnGlass { glassTrackView.invalidateBackdrop() }
            lensSurface.invalidateBackdrop()
            stepPhysics(0)
        } else {
            displayLink?.invalidate()
            displayLink = nil
            lastTimestamp = 0
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateColors()
    }

    private func rebuildLabels() {
        labelsRow.subviews.forEach { $0.removeFromSuperview() }
        tintedRow.subviews.forEach { $0.removeFromSuperview() }
        labels.removeAll()
        tintedLabels.removeAll()
        icons.removeAll()
        tintedIcons.removeAll()
        for item in items {
            for row in [labelsRow, tintedRow] {
                let label = UILabel()
                label.text = item.title
                label.isHidden = item.image != nil
                label.textAlignment = .center
                label.lineBreakMode = .byTruncatingTail
                label.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
                label.alpha = item.enabled ? 1 : 0.35
                let icon = UIImageView(image: item.image)
                icon.contentMode = .scaleAspectFit
                icon.isHidden = item.image == nil
                icon.alpha = label.alpha
                row.addSubview(label)
                row.addSubview(icon)
                if row === labelsRow { labels.append(label); icons.append(icon) }
                else { tintedLabels.append(label); tintedIcons.append(icon) }
            }
        }
        updateColors()
        lensSurface.invalidateBackdrop()
    }

    private func updateColors() {
        let dark = traitCollection.userInterfaceStyle == .dark
        trackView.backgroundColor = dark
            ? UIColor(white: 1.0, alpha: 0.14)
            : UIColor(white: 0.47, alpha: 0.14)
        restingPill.backgroundColor = dark
            ? UIColor(white: 1.0, alpha: 0.22)
            : .white
        for i in labels.indices {
            let sel = i == selectedIndex
            labels[i].textColor = dark ? .white : .label
            labels[i].font = UIFont.systemFont(ofSize: 13, weight: sel ? .semibold : .medium)
            tintedLabels[i].textColor = dark ? .white : .label
            icons[i].tintColor = labels[i].textColor
            tintedIcons[i].tintColor = tintedLabels[i].textColor
        }
    }

    private var trackRect: CGRect {
        let minH: CGFloat = floatsOnGlass ? 40.0 : 36.0
        let targetH = max(bounds.height, minH)
        let dy = (bounds.height - targetH) * 0.5
        return CGRect(x: bounds.minX, y: bounds.minY + dy, width: bounds.width, height: targetH)
    }

    private var insetPt: CGFloat {
        let h = trackRect.height > 1 ? trackRect.height : 32.0
        return h / (floatsOnGlass ? 12.0 : 16.0)
    }

    private func frames(in tr: CGRect) -> [CGRect] {
        if nativeFrames.count == items.count {
            return nativeFrames.map {
                CGRect(x: $0.minX - (controlHost?.bounds.minX ?? 0), y: tr.minY, width: $0.width, height: tr.height)
            }
        }
        let fixed = items.reduce(CGFloat(0)) { $0 + max(0, $1.width) }
        let weights: [CGFloat] = items.indices.map { i in
            if items[i].width > 0 { return 0 }
            if !prefersContentWidths { return 1 }
            return (items[i].image?.size.width ?? labels[i].intrinsicContentSize.width) + 12
        }
        let total = max(1, weights.reduce(0, +))
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        var x = rtl ? tr.maxX : tr.minX
        return items.indices.map { i in
            let w = items[i].width > 0 ? items[i].width : max(0, tr.width - fixed) * weights[i] / total
            let r = CGRect(x: rtl ? x - w : x, y: tr.minY, width: w, height: tr.height)
            x += rtl ? -w : w
            return r
        }
    }

    private func centerX(for index: Int) -> CGFloat {
        segmentFrames.indices.contains(index) ? segmentFrames[index].midX : bounds.midX
    }

    private func pillWidth(for index: Int) -> CGFloat {
        guard segmentFrames.indices.contains(index) else { return bounds.width }
        return max(0, segmentFrames[index].width - 2.0 * insetPt)
    }

    private func indexAt(_ x: CGFloat) -> Int {
        let clamped = min(bounds.maxX - 0.01, max(bounds.minX, x))
        return segmentFrames.firstIndex { clamped >= $0.minX && clamped < $0.maxX } ?? UISegmentedControl.noSegment
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        let tr = trackRect
        trackView.frame = tr
        trackView.layer.cornerRadius = tr.height * 0.5
        glassTrackView.frame = tr
        labelsRow.frame = tr
        tintedRow.frame = tr
        lensSurface.frame = tr.insetBy(dx: -16, dy: -12)
        let previous = segmentFrames
        segmentFrames = frames(in: tr)
        for i in labels.indices {
            let r = segmentFrames[i]
            let offset = items[i].offset
            let insetR = CGRect(x: r.minX - tr.minX + 6 + offset.width, y: offset.height, width: max(0, r.width - 12), height: tr.height)
            labels[i].frame = insetR
            tintedLabels[i].frame = insetR
            let size = items[i].image?.size ?? .zero
            let width = min(insetR.width, size.width)
            let height = min(max(0, insetR.height - 8), size.height)
            let iconRect = CGRect(x: insetR.midX - width * 0.5, y: insetR.midY - height * 0.5, width: width, height: height)
            icons[i].frame = iconRect
            tintedIcons[i].frame = iconRect
        }
        // Don't snap the spring on a selection-only native layout pass.
        if previous != segmentFrames && overIndex == nil { target(momentaryPulse ?? selectedIndex, jump: true) }
        stepPhysics(0)
    }

    // Observe UIKit. Never assign a host index or synthesize a segment action.
    private func location(_ host: UISegmentedControl, _ event: UIEvent?) -> CGPoint? {
        event?.allTouches?.first(where: { $0.view?.isDescendant(of: host) == true })?.location(in: self)
    }

    private func raiseLens() {
        upTime = 0
        lensSizeSpring.to(1.0, LGTiming(response: 0.25, damping: 1.0))
        lensGlassSpring.to(1.0, LGTiming(response: 0.25, damping: 1.0))
        ensureAnimating()
    }

    private func lowerLens() {
        lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
        lensGlassSpring.to(0.0, LGTiming(response: 0.4, damping: 1.0))
    }

    private func clearPress() {
        guard pressedIndex != UISegmentedControl.noSegment || overIndex != nil else { return }
        pressedIndex = UISegmentedControl.noSegment
        overIndex = nil
        target(selectedIndex)
        lowerLens()
        ensureAnimating()
    }

    @objc func observePress(_ host: UISegmentedControl, event: UIEvent?) {
        guard host === controlHost, host.isEnabled, let pt = location(host, event) else { return }
        syncSegments(from: host)
        layoutIfNeeded()
        let index = indexAt(pt.x)
        guard canPress(index) else { return }
        pressedIndex = index
        overIndex = index
        startX = pt.x
        momentaryPulse = nil
        target(index, jump: selectedIndex == UISegmentedControl.noSegment)
        raiseLens()
    }

    @objc func observeDrag(_ host: UISegmentedControl, event: UIEvent?) {
        guard host === controlHost, host.isEnabled, canPress(pressedIndex),
              let pt = location(host, event), let first = segmentFrames.first, let last = segmentFrames.last else { return }
        let delta = pt.x - startX
        let wanted = centerX(for: pressedIndex) + (abs(delta) < slop ? 0 : delta)
        let index = indexAt(wanted)
        guard bounds.insetBy(dx: -70, dy: -70).contains(pt), canPress(index) else {
            overIndex = nil
            target(selectedIndex)
            lowerLens()
            ensureAnimating()
            return
        }
        if overIndex == nil { raiseLens() }
        overIndex = index
        let low = min(first.midX, last.midX)
        let high = max(first.midX, last.midX)
        let inside = min(high, max(low, wanted))
        xSpring.to(Float(inside) + lgBand(Float(wanted - inside), pull: 1.0), LGTiming(response: 0.2, damping: 0.85))
        widthSpring.to(Float(pillWidth(for: index)), LGTiming(response: 0.25, damping: 1.0))
        ensureAnimating()
    }

    @objc func observeEnd(_ host: UISegmentedControl) {
        guard host === controlHost else { return }
        clearPress()
        syncSelection(from: host)
    }

    @objc func observeSelection(_ host: UISegmentedControl) {
        guard host === controlHost else { return }
        let index = host.selectedSegmentIndex
        syncSelection(from: host)
        guard canPress(index) else { clearPress(); return }
        pressedIndex = UISegmentedControl.noSegment
        overIndex = nil
        momentaryPulse = host.isMomentary ? index : nil
        target(index, jump: host.isMomentary)
        raiseLens()
    }

    private func ensureAnimating() {
        guard window != nil else { return }
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(onTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
            lastTimestamp = 0
        }
        displayLink?.isPaused = false
    }

    @objc private func onTick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt: Float = lastTimestamp > 0 ? Float(min(0.05, max(1.0 / 240.0, now - lastTimestamp))) : (1.0 / 60.0)
        lastTimestamp = now
        let moving = stepPhysics(dt)
        if !moving && overIndex == nil && lensSizeSpring.target == 0 {
            displayLink?.invalidate()
            displayLink = nil
            lastTimestamp = 0
        }
    }

    @discardableResult
    private func stepPhysics(_ dt: Float) -> Bool {
        guard !bounds.isEmpty else { return false }
        let xMoving = dt > 0 ? xSpring.step(dt, rest: 0.01) : false
        let wMoving = dt > 0 ? widthSpring.step(dt, rest: 0.01) : false

        upTime += dt
        if overIndex == nil && lensSizeSpring.target == 1.0 && upTime >= hangSeconds {
            lowerLens()
            momentaryPulse = nil
        }
        let lsMoving = dt > 0 ? lensSizeSpring.step(dt, rest: 1e-3) : false
        let lgMoving = dt > 0 ? lensGlassSpring.step(dt, rest: 0.002) : false

        if floatsOnGlass {
            glassTrackView.renderFrame(forceCapture: false)
        }

        let hasSelection = items.indices.contains(selectedIndex)
        let hasPreview = overIndex != nil || momentaryPulse != nil
        restingPill.isHidden = !hasSelection
        if !hasSelection && !hasPreview {
            lensSurface.isHidden = true
            return lsMoving || lgMoving
        }

        let tr = trackRect
        let restW = max(12.0, CGFloat(widthSpring.value))
        let restH = max(12.0, tr.height - 2.0 * insetPt)
        let k = tr.height / (floatsOnGlass ? 48.0 : 32.0)
        let t = lgClamp(lensSizeSpring.value)
        let boxW = CGFloat(lgMix(Float(restW), Float(restW + grows.width * k), t))
        let boxH = CGFloat(lgMix(Float(restH), Float(restH + grows.height * k), t))
        let box = CGRect(x: CGFloat(xSpring.value) - boxW * 0.5, y: tr.midY - boxH * 0.5, width: max(1, boxW), height: max(1, boxH))

        restingPill.frame = box
        restingPill.layer.cornerRadius = boxH * 0.5
        let glassVal = lgClamp(lensGlassSpring.value)
        restingPill.alpha = CGFloat(1.0 - glassVal)

        if glassVal > 0.002 {
            let localInLens = CGRect(
                x: box.minX - lensSurface.frame.minX,
                y: box.minY - lensSurface.frame.minY,
                width: box.width,
                height: box.height
            )
            lensSurface.mergeShapes = [(localInLens, localInLens.height * 0.5)]
            lensSurface.lensLift = glassVal
            lensSurface.isHidden = false
            lensSurface.renderFrame(forceCapture: false)
        } else {
            lensSurface.isHidden = true
        }

        return xMoving || wMoving || lsMoving || lgMoving || lensSizeSpring.target == 1.0
    }
}
