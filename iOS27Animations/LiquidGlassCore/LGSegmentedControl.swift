import UIKit
import QuartzCore

/// 1:1 Swift port of @glass-hq/liquid-glass controls/segmented.ts
@MainActor
final class LGSegmentedControl: UIView {
    private let grows = CGSize(width: 24.0, height: 16.0)
    private let slop: CGFloat = 4.0

    private let trackView = UIView(frame: .zero)
    private let glassTrackView = LGGlassSurface(frame: .zero)
    private let restingPill = UIView(frame: .zero)
    private let labelsRow = UIView(frame: .zero)
    private let tintedRow = UIView(frame: .zero)
    private let lensSurface = LGGlassSurface(frame: .zero)

    private var labels: [UILabel] = []
    private var tintedLabels: [UILabel] = []

    private let xSpring = LGSpring(0.0, LGTiming(response: 0.4, damping: 0.85))
    private let widthSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))
    private let lensSizeSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))
    private let lensGlassSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))

    private var startX: CGFloat = 0
    private var pressedIndex: Int = -1
    private var overIndex: Int?
    private var moved: Bool = false
    private var upTime: Float = 0
    private let hangSeconds: Float = 0.22

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0

    var floatsOnGlass: Bool = false {
        didSet {
            trackView.isHidden = floatsOnGlass
            glassTrackView.isHidden = !floatsOnGlass
            setNeedsLayout()
        }
    }

    var titles: [String] = [] {
        didSet {
            rebuildLabels()
            setNeedsLayout()
        }
    }

    var selectedIndex: Int = 0 {
        didSet {
            if selectedIndex >= 0 && selectedIndex < titles.count {
                if overIndex == nil {
                    xSpring.to(Float(centerX(for: selectedIndex)), LGTiming(response: 0.4, damping: 0.85))
                    widthSpring.to(Float(pillWidth(for: selectedIndex)), LGTiming(response: 0.25, damping: 1.0))
                    if oldValue < 0 {
                        xSpring.jump(xSpring.target)
                        widthSpring.jump(widthSpring.target)
                    }
                    ensureAnimating()
                }
            }
            updateColors()
        }
    }

    var onSelect: ((Int) -> Void)?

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
            displayLink?.isPaused = true
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateColors()
    }

    private func rebuildLabels() {
        labels.forEach { $0.removeFromSuperview() }
        tintedLabels.forEach { $0.removeFromSuperview() }
        labels.removeAll()
        tintedLabels.removeAll()

        for title in titles {
            let l = UILabel()
            l.text = title
            l.textAlignment = .center
            l.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
            l.lineBreakMode = .byTruncatingTail
            labelsRow.addSubview(l)
            labels.append(l)

            let tl = UILabel()
            tl.text = title
            tl.textAlignment = .center
            tl.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
            tl.lineBreakMode = .byTruncatingTail
            tintedRow.addSubview(tl)
            tintedLabels.append(tl)
        }
        updateColors()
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
            let sel = (i == selectedIndex)
            labels[i].textColor = dark ? .white : .label
            labels[i].font = UIFont.systemFont(ofSize: 13, weight: sel ? .semibold : .medium)
            tintedLabels[i].textColor = dark ? .white : .label
        }
    }

    private var trackRect: CGRect {
        // Ensure segmented control feels full & comfortable (>= 36pt tall) without clipping
        let minH: CGFloat = floatsOnGlass ? 40.0 : 36.0
        let targetH = max(bounds.height, minH)
        let dy = (bounds.height - targetH) * 0.5
        return CGRect(x: bounds.minX, y: bounds.minY + dy, width: bounds.width, height: targetH)
    }

    private var insetPt: CGFloat {
        let h = trackRect.height > 1 ? trackRect.height : 32.0
        return h / (floatsOnGlass ? 12.0 : 16.0)
    }

    private func segmentRect(for index: Int) -> CGRect {
        let count = max(1, titles.count)
        let tr = trackRect
        let w = tr.width / CGFloat(count)
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let visual = isRTL ? (count - 1 - index) : index
        return CGRect(x: tr.minX + CGFloat(visual) * w, y: tr.minY, width: w, height: tr.height)
    }

    private func centerX(for index: Int) -> CGFloat {
        guard titles.indices.contains(index) else { return bounds.midX }
        return segmentRect(for: index).midX
    }

    private func pillWidth(for index: Int) -> CGFloat {
        guard titles.indices.contains(index) else { return bounds.width }
        return max(0, segmentRect(for: index).width - 2.0 * insetPt)
    }

    private func indexAt(_ x: CGFloat) -> Int {
        guard !titles.isEmpty else { return 0 }
        for i in titles.indices {
            let r = segmentRect(for: i)
            if x >= r.minX && x < r.maxX { return i }
        }
        return x < 0 ? 0 : (titles.count - 1)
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

        for i in labels.indices {
            let r = segmentRect(for: i)
            let insetR = CGRect(x: r.minX - tr.minX + 6, y: 0, width: max(0, r.width - 12), height: tr.height)
            labels[i].frame = insetR
            tintedLabels[i].frame = insetR
        }
        if overIndex == nil && titles.indices.contains(selectedIndex) {
            xSpring.jump(Float(centerX(for: selectedIndex)))
            widthSpring.jump(Float(pillWidth(for: selectedIndex)))
        }
        stepPhysics(0)
    }

    // MARK: - Touch Handling (1:1 segmented.ts)

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isUserInteractionEnabled, let touch = touches.first, !titles.isEmpty else { return }
        let pt = touch.location(in: self)
        pressedIndex = indexAt(pt.x)
        startX = pt.x
        upTime = 0
        if pressedIndex == selectedIndex {
            overIndex = pressedIndex
            moved = false
            lensSizeSpring.to(1.0, LGTiming(response: 0.25, damping: 1.0))
            lensGlassSpring.to(1.0, LGTiming(response: 0.25, damping: 1.0))
            ensureAnimating()
        } else if labels.indices.contains(pressedIndex) {
            labels[pressedIndex].alpha = 0.55
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, !titles.isEmpty else { return }
        let pt = touch.location(in: self)
        if overIndex == nil {
            let away = max(-pt.x, pt.x - bounds.width, -pt.y, pt.y - bounds.height) > 70.0
            let nextPressed = away ? -1 : indexAt(pt.x)
            if nextPressed != pressedIndex {
                if labels.indices.contains(pressedIndex) { labels[pressedIndex].alpha = 1.0 }
                pressedIndex = nextPressed
                if labels.indices.contains(pressedIndex) { labels[pressedIndex].alpha = 0.55 }
            }
            return
        }
        if abs(pt.x - startX) >= slop { moved = true }
        let baseCenter = centerX(for: selectedIndex)
        let wanted = Float(baseCenter + (pt.x - startX))
        let over = indexAt(CGFloat(wanted))
        overIndex = over
        let segCenter = Float(centerX(for: over))
        let low: Float = (over == 0) ? segCenter : -Float.greatestFiniteMagnitude
        let high: Float = (over == titles.count - 1) ? segCenter : Float.greatestFiniteMagnitude
        let inside = min(high, max(low, wanted))
        xSpring.to(inside + lgBand(wanted - inside, pull: 1.0), LGTiming(response: 0.2, damping: 0.85))
        widthSpring.to(Float(pillWidth(for: over)), LGTiming(response: 0.25, damping: 1.0))
        ensureAnimating()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch(cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch(cancelled: true)
    }

    private func finishTouch(cancelled: Bool) {
        let dragged = (overIndex != nil)
        let next = cancelled ? selectedIndex : (overIndex ?? pressedIndex)
        overIndex = nil
        for l in labels { l.alpha = 1.0 }
        pressedIndex = -1
        guard next >= 0, next < titles.count else { return }
        let changed = (next != selectedIndex)
        if !dragged && changed {
            upTime = 0
            lensSizeSpring.to(1.0, LGTiming(response: 0.25, damping: 1.0))
            lensGlassSpring.to(1.0, LGTiming(response: 0.25, damping: 1.0))
        }
        selectedIndex = next
        if dragged || !changed {
            lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
            lensGlassSpring.to(0.0, LGTiming(response: 0.4, damping: 1.0))
        }
        if changed || !(cancelled || moved) {
            onSelect?(next)
        }
        ensureAnimating()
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
            displayLink?.isPaused = true
        }
    }

    @discardableResult
    private func stepPhysics(_ dt: Float) -> Bool {
        guard !bounds.isEmpty else { return false }
        let xMoving = dt > 0 ? xSpring.step(dt, rest: 0.01) : false
        let wMoving = dt > 0 ? widthSpring.step(dt, rest: 0.01) : false

        upTime += dt
        if overIndex == nil && lensSizeSpring.target == 1.0 && upTime >= hangSeconds {
            lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
            lensGlassSpring.to(0.0, LGTiming(response: 0.4, damping: 1.0))
        }
        let lsMoving = dt > 0 ? lensSizeSpring.step(dt, rest: 1e-3) : false
        let lgMoving = dt > 0 ? lensGlassSpring.step(dt, rest: 0.002) : false

        if floatsOnGlass {
            glassTrackView.renderFrame(forceCapture: false)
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
