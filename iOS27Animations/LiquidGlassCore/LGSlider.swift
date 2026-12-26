import UIKit
import QuartzCore

/// 1:1 Swift port of @glass-hq/liquid-glass controls/slider.ts
@MainActor
final class LGSlider: LGInputControl {
    private let restSize = CGSize(width: 37.0, height: 24.0)
    private let liftedSize = CGSize(width: 57.35, height: 37.2)
    private let reach: CGFloat = 24.0
    private let coast: Float = 0.099

    private let trackView = UIView(frame: .zero)
    private let fillView = UIView(frame: .zero)
    private let restingThumb = UIView(frame: .zero)
    private let lensSurface = LGGlassSurface(frame: .zero)

    private let atSpring = LGSpring(0.0, LGTiming(response: 0.4, damping: 1.0))
    private let lensSizeSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))
    private let lensGlassSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))

    private var goal: Float = 0.0
    private var stepValue: Float = 0.0
    private var jumps: Bool = true
    private var isHeld: Bool = false
    private var pullScale: Float = 1.0
    private var lastX: CGFloat = 0.0
    private var beforeGoal: Float = 0.0
    private var startValue: Float = 0.0
    private var lastSentValue: Float = 0.0
    private var hasDragged = false
    private var startedOnTrack = false
    private var tapPulseRemaining: Float = 0.0

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0

    var tintColorOverride: UIColor = .systemBlue {
        didSet { updateColors() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        trackView.isUserInteractionEnabled = false
        trackView.layer.cornerCurve = .continuous
        trackView.clipsToBounds = true
        addSubview(trackView)

        fillView.isUserInteractionEnabled = false
        fillView.layer.cornerCurve = .continuous
        trackView.addSubview(fillView)

        restingThumb.isUserInteractionEnabled = false
        restingThumb.backgroundColor = .white
        restingThumb.layer.cornerCurve = .continuous
        restingThumb.layer.shadowColor = UIColor.black.cgColor
        restingThumb.layer.shadowOpacity = 0.16
        restingThumb.layer.shadowRadius = 4.0
        restingThumb.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(restingThumb)

        lensSurface.isLens = true
        lensSurface.liftedMaterial = .thumb
        lensSurface.cornerRadiusValue = -1
        lensSurface.extraExcludedViews = [restingThumb]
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

    private func updateColors() {
        let dark = traitCollection.userInterfaceStyle == .dark
        trackView.backgroundColor = dark
            ? UIColor(white: 1.0, alpha: 0.20)
            : UIColor(white: 0.47, alpha: 0.16)
        fillView.backgroundColor = tintColorOverride
    }

    private func normalizedValue(of host: UISlider) -> Float {
        let low = Double(host.minimumValue)
        let span = Double(host.maximumValue) - low
        guard span.isFinite, span > 0 else { return 0 }
        return lgClamp(Float((Double(host.value) - low) / span))
    }

    func syncValue(from host: UISlider, animated: Bool) {
        let clamped = normalizedValue(of: host)
        if isHeld || clamped == goal { return }
        goal = clamped
        if animated {
            atSpring.to(clamped, LGTiming(response: 0.4, damping: 0.8))
            ensureAnimating()
        } else {
            atSpring.jump(clamped)
            stepPhysics(0)
        }
    }

    private func nearest(_ v: Float, step: Float) -> Float {
        step > 0 ? min(1.0, (lgClamp(v) / step).rounded() * step) : lgClamp(v)
    }

    private func heldValue(_ v: Float, step: Float) -> Float {
        if step <= 0 || v <= 0 || v >= 1 { return v }
        let from = floor(v / step)
        let over = 1.0 / (1.0 + exp(-16.0 * (v / step - from - 0.5)))
        return lgMix(from * step, min(1.0, (from + 1.0) * step), over)
    }

    private var scaleFactor: CGFloat {
        let h = bounds.height > 1 ? bounds.height : 34.0
        return h / 34.0
    }

    private var isMirrored: Bool {
        effectiveUserInterfaceLayoutDirection == .rightToLeft
    }

    private func mirrorX(_ x: CGFloat) -> CGFloat {
        isMirrored ? (bounds.width - x) : x
    }

    private var thumbWidth: CGFloat { restSize.width * scaleFactor }

    private func centreX(for val: Float) -> CGFloat {
        let tw = thumbWidth
        return (bounds.width - tw) * CGFloat(lgClamp(val)) + tw * 0.5
    }

    private func valueAt(_ x: CGFloat) -> Float {
        let tw = thumbWidth
        let denom = max(1.0, bounds.width - tw)
        return lgClamp(Float((x - tw * 0.5) / denom))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        lensSurface.frame = bounds.insetBy(dx: -24, dy: -20)
        DispatchQueue.main.async { [weak self] in
            self?.stepPhysics(0)
        }
    }

    // MARK: - Tracking

    override func startInput(at point: CGPoint) -> Bool {
        guard !isHeld, !bounds.isEmpty, let host = controlHost as? UISlider else { return false }
        syncValue(from: host, animated: false)
        let x = mirrorX(point.x)
        let near = abs(x - centreX(for: atSpring.value)) <= max(reach, thumbWidth * 0.5)
        if !near && !jumps { return false }

        isHeld = true
        hasDragged = false
        startedOnTrack = !near
        tapPulseRemaining = 0.0
        pullScale = 1.0
        lastX = x
        startValue = host.value
        lastSentValue = startValue
        beforeGoal = goal
        if !near { goal = valueAt(x) }
        atSpring.to(heldValue(goal, step: stepValue), LGTiming(response: 0.4, damping: near ? 1.0 : 0.8))
        lensSizeSpring.to(1.0, LGTiming(response: 0.22, damping: 1.0))
        lensGlassSpring.to(1.0, LGTiming(response: 0.18, damping: 1.0))
        ensureAnimating()
        return true
    }

    // Preserve the host's value during preview on a bare track. A scroll
    // cancellation before the first drag must not commit a jump. Once moving,
    // expose the real value immediately (also for a non-continuous slider).
    override func moveInput(to point: CGPoint) {
        guard let host = controlHost as? UISlider, sampleDrag(at: point) else { return }
        publish(to: host, final: false)
    }

    override func sampleRelease(at point: CGPoint) {
        _ = sampleDrag(at: point)
    }

    private func sampleDrag(at point: CGPoint) -> Bool {
        guard isHeld, bounds.width > 1 else { return false }
        let x = mirrorX(point.x)
        guard x != lastX, hasDragged || abs(x - lastX) >= 1 else { return false }
        hasDragged = true
        goal += Float((x - lastX) / max(1.0, bounds.width - thumbWidth))
        lastX = x
        atSpring.to(heldValue(goal, step: stepValue), LGTiming(response: 0.4, damping: 1.0))
        ensureAnimating()
        return true
    }

    private func publish(to host: UISlider, final: Bool) {
        let norm = nearest(goal, step: stepValue)
        let low = Double(host.minimumValue)
        let span = Double(host.maximumValue) - low
        guard host.isEnabled, span.isFinite, span > 0 else { return }
        let real = norm == beforeGoal ? startValue : Float(low + Double(norm) * span)
        if real != host.value { host.setValue(real, animated: false) }
        guard controlHost === host, host.isEnabled, host.isContinuous || final,
              host.value != lastSentValue else { return }
        lastSentValue = host.value
        host.sendActions(for: .valueChanged)
    }

    override func finishInput(cancelled: Bool) {
        guard isHeld else { return }
        let host = controlHost as? UISlider
        if cancelled {
            // Keep only the last published continuous value. A non-continuous
            // preview is reversible; never project velocity or send on cancel.
            if let host, !host.isContinuous, host.value != lastSentValue {
                host.setValue(lastSentValue, animated: false)
            }
        } else if let host, hasDragged || startedOnTrack {
            let flicked = atSpring.value + coast * atSpring.velocity
            let goes = hasDragged && bounds.width > 1 && abs(flicked - atSpring.value) >= Float(10.0 / bounds.width)
            goal = nearest(goes ? flicked : goal, step: stepValue)
            publish(to: host, final: true)
        }
        isHeld = false
        if let host { goal = normalizedValue(of: host) } else { goal = beforeGoal }
        atSpring.to(goal, LGTiming(response: 0.4, damping: 1.0))
        // An up inside one frame still needs a full droplet, even on the thumb.
        tapPulseRemaining = !cancelled && !hasDragged ? 0.22 : 0.0
        if tapPulseRemaining == 0.0 { lowerLens() }
        ensureAnimating()
    }

    private func lowerLens() {
        lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
        lensGlassSpring.to(0.0, LGTiming(response: 0.4, damping: 1.0))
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
        if !moving && !isHeld {
            displayLink?.invalidate()
            displayLink = nil
            lastTimestamp = 0
        }
    }

    @discardableResult
    private func stepPhysics(_ dt: Float) -> Bool {
        guard !bounds.isEmpty else { return false }
        if !isHeld && tapPulseRemaining > 0 && dt > 0 {
            tapPulseRemaining = max(0, tapPulseRemaining - dt)
            if tapPulseRemaining == 0 { lowerLens() }
        }
        let aMoving = dt > 0 ? atSpring.step(dt, rest: 1e-4) : false
        let lsMoving = dt > 0 ? lensSizeSpring.step(dt, rest: 1e-3) : false
        let lgMoving = dt > 0 ? lensGlassSpring.step(dt, rest: 0.002) : false

        let val = atSpring.value
        let inside = lgClamp(val)
        let over = lgBand((val - inside) * Float(bounds.width), pull: pullScale)
        let pulled = abs(over)
        let tw = thumbWidth
        let k = scaleFactor

        let w = bounds.width + 0.73 * CGFloat(pulled)
        let h = CGFloat(lgMix(6.0, 2.0, lgClamp(pulled / 12.0))) * k
        let left = (bounds.width - w) * 0.5 + 0.77 * CGFloat(over)
        let start = left + (w - tw) * CGFloat(inside)

        trackView.frame = CGRect(x: left, y: (bounds.height - h) * 0.5, width: w, height: h)
        trackView.layer.cornerRadius = h * 0.5

        let under: Float = inside <= 0.02 ? inside / 0.02 : (inside >= 0.98 ? 2.0 - (1.0 - inside) / 0.02 : 1.0)
        let fillW = (w - tw) * CGFloat(inside) + (tw * 0.5) * CGFloat(under)
        fillView.frame = CGRect(x: isMirrored ? (w - fillW) : 0, y: 0, width: max(0, fillW), height: h)

        let cx = mirrorX(start + tw * 0.5)
        let cy = bounds.height * 0.5
        let t = lgClamp(lensSizeSpring.value)
        let boxW = CGFloat(lgMix(Float(tw), Float(liftedSize.width * k), t))
        let boxH = CGFloat(lgMix(Float(restSize.height * k), Float(liftedSize.height * k), t))
        let box = CGRect(x: cx - boxW * 0.5, y: cy - boxH * 0.5, width: boxW, height: boxH)

        restingThumb.frame = box
        restingThumb.layer.cornerRadius = boxH * 0.5
        let glassVal = lgClamp(lensGlassSpring.value)
        restingThumb.alpha = CGFloat(1.0 - glassVal)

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

        return aMoving || lsMoving || lgMoving || tapPulseRemaining > 0
    }
}
