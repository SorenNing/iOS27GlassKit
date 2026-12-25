import UIKit
import QuartzCore

/// 1:1 Swift port of @glass-hq/liquid-glass controls/slider.ts
@MainActor
final class LGSlider: UIView {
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

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0

    var value: Float {
        get { nearest(goal, step: stepValue) }
        set { setValue(newValue, animated: false) }
    }
    var tintColorOverride: UIColor = .systemBlue {
        didSet { updateColors() }
    }
    var onChange: ((Float) -> Void)?
    var onCommit: ((Float) -> Void)?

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
            displayLink?.isPaused = true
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

    func setValue(_ next: Float, animated: Bool) {
        let clamped = lgClamp(next)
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

    // MARK: - Touch Handling (1:1 slider.ts — supports direct UIControl tracking replacement)

    @discardableResult
    func handleTrackingBegan(at point: CGPoint) -> Bool {
        guard isUserInteractionEnabled, !bounds.isEmpty else { return false }
        let x = mirrorX(point.x)
        let near = abs(x - centreX(for: atSpring.value)) <= max(reach, thumbWidth * 0.5)
        if !near && !jumps { return false }

        isHeld = true
        pullScale = 1.0
        lastX = x
        beforeGoal = goal
        goal = near ? atSpring.value : valueAt(x)
        atSpring.to(heldValue(goal, step: stepValue), LGTiming(response: 0.4, damping: near ? 1.0 : 0.8))
        if !near {
            onChange?(nearest(goal, step: stepValue))
        }
        lensSizeSpring.to(1.0, LGTiming(response: 0.22, damping: 1.0))
        lensGlassSpring.to(1.0, LGTiming(response: 0.18, damping: 1.0))
        ensureAnimating()
        return true
    }

    func handleTrackingMoved(to point: CGPoint) {
        guard isHeld, bounds.width > 1 else { return }
        let x = mirrorX(point.x)
        goal += Float((x - lastX) / bounds.width)
        lastX = x
        atSpring.to(heldValue(goal, step: stepValue), LGTiming(response: 0.4, damping: 1.0))
        onChange?(nearest(goal, step: stepValue))
        ensureAnimating()
    }

    func handleTrackingEnded(cancelled: Bool) {
        finishTouch(cancelled: cancelled)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        _ = handleTrackingBegan(at: touch.location(in: self))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        handleTrackingMoved(to: touch.location(in: self))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouch(cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Never snap back when an outer gesture cancels mid-drag — commit current position gracefully
        finishTouch(cancelled: false)
    }

    private func finishTouch(cancelled: Bool) {
        guard isHeld else { return }
        isHeld = false
        let flicked = atSpring.value + coast * atSpring.velocity
        let goes = bounds.width > 1 && abs(flicked - atSpring.value) >= Float(10.0 / bounds.width)
        let finalVal = cancelled ? beforeGoal : nearest(goes ? flicked : goal, step: stepValue)
        goal = finalVal
        atSpring.to(finalVal, LGTiming(response: 0.4, damping: 1.0))
        lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
        lensGlassSpring.to(0.0, LGTiming(response: 0.4, damping: 1.0))
        onChange?(finalVal)
        onCommit?(finalVal)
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
        if !moving && !isHeld {
            displayLink?.isPaused = true
        }
    }

    @discardableResult
    private func stepPhysics(_ dt: Float) -> Bool {
        guard !bounds.isEmpty else { return false }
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

        return aMoving || lsMoving || lgMoving
    }
}
