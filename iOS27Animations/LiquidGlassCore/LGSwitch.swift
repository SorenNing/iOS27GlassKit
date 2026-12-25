import UIKit
import QuartzCore

/// 1:1 Swift port of @glass-hq/liquid-glass controls/switch.ts
@MainActor
final class LGSwitch: UIView {
    private let baseWidth: CGFloat = 63.0
    private let baseHeight: CGFloat = 28.0
    private let offX: Float = 20.5
    private let onX: Float = 42.5
    private let restSize = CGSize(width: 37.0, height: 24.0)
    private let liftedSize = CGSize(width: 58.0, height: 38.33)
    private let turnAt: Float = 25.0
    private let stripLen: Float = 567.0

    private let trackClipView = UIView(frame: .zero)
    private let fillView = UIView(frame: .zero)
    private let restingKnob = UIView(frame: .zero)
    private let lensSurface = LGGlassSurface(frame: .zero)

    private let xSpring = LGSpring(20.5, LGTiming(response: 0.3, damping: 1.0))
    private let stripSpring = LGSpring(-567.0, LGTiming(response: 0.68, damping: 1.0))
    private let lensSizeSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))
    private let lensGlassSpring = LGSpring(0.0, LGTiming(response: 0.25, damping: 1.0))

    private var pull: Float = 0.0
    private var give: Float = 1.0
    private var fromX: Float = 0.0
    private var turnedAt: Float = 0.0
    private var isHeld: Bool = false
    private var isTap: Bool = false
    private var beforeOn: Bool = false
    private var tapPulseRemaining: Float = 0.0
    private(set) var isOn: Bool = false

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0

    var onTintColor: UIColor = .systemGreen {
        didSet { updateColors() }
    }
    var onValueChanged: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        trackClipView.isUserInteractionEnabled = false
        trackClipView.clipsToBounds = true
        trackClipView.layer.cornerCurve = .continuous
        addSubview(trackClipView)

        fillView.isUserInteractionEnabled = false
        fillView.layer.cornerCurve = .continuous
        trackClipView.addSubview(fillView)

        restingKnob.isUserInteractionEnabled = false
        restingKnob.backgroundColor = .white
        restingKnob.layer.cornerCurve = .continuous
        restingKnob.layer.shadowColor = UIColor.black.cgColor
        restingKnob.layer.shadowOpacity = 0.16
        restingKnob.layer.shadowRadius = 4.0
        restingKnob.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(restingKnob)

        lensSurface.isLens = true
        lensSurface.liftedMaterial = .knob
        lensSurface.cornerRadiusValue = -1
        lensSurface.extraExcludedViews = [restingKnob]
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
        trackClipView.backgroundColor = dark
            ? UIColor(white: 1.0, alpha: 0.22)
            : UIColor(white: 0.47, alpha: 0.18)
        fillView.backgroundColor = onTintColor
    }

    private var scaleFactor: CGFloat {
        // Keep exact upstream 63x28pt proportions instead of shrinking to UISwitch's narrow 51x31 box
        return 1.0
    }

    private var isMirrored: Bool {
        effectiveUserInterfaceLayoutDirection == .rightToLeft
    }

    private var isInteracting: Bool { isHeld || tapPulseRemaining > 0.001 || lensGlassSpring.value > 0.005 }

    func setOn(_ on: Bool, animated: Bool) {
        if on == isOn || isInteracting { return }
        if !animated {
            isOn = on
            beforeOn = on
            xSpring.jump(on ? onX : offX)
            stripSpring.jump(on ? 0.0 : -stripLen)
            stepPhysics(0)
            return
        }
        turn(on)
        ensureAnimating()
    }

    private func turn(_ on: Bool) {
        if on == isOn { return }
        isOn = on
        stripSpring.velocity = 0
        stripSpring.to(on ? 0.0 : -stripLen, LGTiming(response: on ? 0.68 : 0.4, damping: 1.0))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        let k = scaleFactor
        let trackW = baseWidth * k
        let trackH = baseHeight * k
        let trackFrame = CGRect(
            x: bounds.width - trackW,
            y: (bounds.height - trackH) * 0.5,
            width: trackW,
            height: trackH
        )
        trackClipView.frame = trackFrame
        trackClipView.layer.cornerRadius = trackH * 0.5
        lensSurface.frame = trackFrame.insetBy(dx: -20, dy: -16)

        DispatchQueue.main.async { [weak self] in
            self?.stepPhysics(0)
        }
    }

    // MARK: - Touch Handling (1:1 switch.ts — supports direct UIControl tracking replacement)

    func handleTrackingBegan(at point: CGPoint) {
        guard isUserInteractionEnabled else { return }
        isHeld = true
        isTap = true
        tapPulseRemaining = 0.0
        fromX = Float(point.x)
        give = 1.0
        beforeOn = isOn
        turnedAt = 0
        pull = 0
        lensSizeSpring.to(1.0, LGTiming(response: 0.22, damping: 1.0))
        lensGlassSpring.to(1.0, LGTiming(response: 0.18, damping: 1.0))
        ensureAnimating()
    }

    func handleTrackingMoved(to point: CGPoint) {
        guard isHeld else { return }
        let x = Float(point.x)
        let k = Float(scaleFactor)
        let side: Float = isMirrored ? -1.0 : 1.0
        pull = ((x - fromX) / max(0.1, k)) * side
        let needed: Float = isOn ? -turnAt : turnAt
        let since = pull - turnedAt
        if (since > 0) == (needed > 0) && abs(since) > turnAt {
            isTap = false
            turnedAt = pull
            turn(!isOn)
        }
        ensureAnimating()
    }

    func handleTrackingEnded(cancelled: Bool) {
        finishTouch(cancelled: cancelled)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        handleTrackingBegan(at: touch.location(in: self))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        handleTrackingMoved(to: touch.location(in: self))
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
        if cancelled {
            turn(beforeOn)
            tapPulseRemaining = 0.0
            lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
            lensGlassSpring.to(0.0, LGTiming(response: 0.4, damping: 1.0))
        } else if isTap {
            turn(!isOn)
            // Keep lifted liquid lens visible during a quick tap so normal tap shows the full water-droplet glide!
            tapPulseRemaining = 0.22
            lensSizeSpring.to(1.0, LGTiming(response: 0.18, damping: 1.0))
            lensGlassSpring.to(1.0, LGTiming(response: 0.16, damping: 1.0))
        } else {
            tapPulseRemaining = 0.0
            lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
            lensGlassSpring.to(0.0, LGTiming(response: 0.4, damping: 1.0))
        }
        if isOn != beforeOn {
            onValueChanged?(isOn)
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
        if !moving && !isHeld {
            displayLink?.isPaused = true
        }
    }

    @discardableResult
    private func stepPhysics(_ dt: Float) -> Bool {
        guard !bounds.isEmpty else { return false }
        if !isHeld && tapPulseRemaining > 0.0 && dt > 0 {
            tapPulseRemaining -= dt
            if tapPulseRemaining <= 0.0 {
                tapPulseRemaining = 0.0
                lensSizeSpring.to(0.0, LGTiming(response: 0.25, damping: 1.0))
                lensGlassSpring.to(0.0, LGTiming(response: 0.35, damping: 1.0))
            }
        }
        let atBase: (Bool) -> Float = { $0 ? self.onX : self.offX }
        let wanted = atBase(isHeld ? beforeOn : isOn) + (isHeld ? pull : 0.0)
        let inside = lgClamp(wanted, offX, onX)
        xSpring.to(inside + lgBand(wanted - inside, pull: give))

        let xMoving = dt > 0 ? xSpring.step(dt, rest: 0.01) : false
        let sMoving = dt > 0 ? stripSpring.step(dt, rest: 0.5) : false
        let lsMoving = dt > 0 ? lensSizeSpring.step(dt, rest: 1e-3) : false
        let lgMoving = dt > 0 ? lensGlassSpring.step(dt, rest: 0.002) : false

        let k = scaleFactor
        let side: CGFloat = isMirrored ? -1.0 : 1.0
        let trackFrame = trackClipView.frame
        let middle = trackFrame.width * 0.5

        // Fill strip (1:1 switch.ts: width = stripLen * k, translated by -stripLen when OFF so maxX == 0)
        let stripW = CGFloat(stripLen) * k
        let fillOffset = CGFloat(stripSpring.value) * k
        let fillX: CGFloat = isMirrored
            ? (trackFrame.width - stripW - fillOffset)
            : fillOffset
        fillView.frame = CGRect(
            x: fillX,
            y: 0,
            width: stripW,
            height: trackFrame.height
        )
        fillView.layer.cornerRadius = trackFrame.height * 0.5

        // Thumb center & size
        let cx = trackFrame.minX + middle + (CGFloat(xSpring.value) * k - middle) * side
        let cy = trackFrame.midY
        let t = lgClamp(lensSizeSpring.value)
        let w = CGFloat(lgMix(Float(restSize.width * k), Float(liftedSize.width * k), t))
        let h = CGFloat(lgMix(Float(restSize.height * k), Float(liftedSize.height * k), t))
        let thumbBox = CGRect(x: cx - w * 0.5, y: cy - h * 0.5, width: w, height: h)

        restingKnob.frame = thumbBox
        restingKnob.layer.cornerRadius = h * 0.5
        let glassVal = lgClamp(lensGlassSpring.value)
        restingKnob.alpha = CGFloat(1.0 - glassVal)

        if glassVal > 0.002 {
            let localInLens = CGRect(
                x: thumbBox.minX - lensSurface.frame.minX,
                y: thumbBox.minY - lensSurface.frame.minY,
                width: thumbBox.width,
                height: thumbBox.height
            )
            lensSurface.mergeShapes = [(localInLens, localInLens.height * 0.5)]
            lensSurface.lensLift = glassVal
            lensSurface.isHidden = false
            lensSurface.renderFrame(forceCapture: false)
        } else {
            lensSurface.isHidden = true
        }

        return xMoving || sMoving || lsMoving || lgMoving || tapPulseRemaining > 0.001
    }
}
