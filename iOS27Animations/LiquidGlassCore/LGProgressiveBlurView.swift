import UIKit
import QuartzCore

/// 1:1 Swift/UIKit port of @glass-hq/liquid-glass `<GlassProgressiveBlur>`
/// Renders a borderless multi-band progressive blur with smooth cosine alpha falloff
/// aligned strictly to the system `_UIBarBackground` frame and lifecycle.
@objc(LGProgressiveBlurView)
@MainActor
final class LGProgressiveBlurView: UIView {
    private static let viewTag = 7392811

    // 5 stacked blur bands matching glassapp.dev/liquid-glass progressive blur falloff
    private struct BandSpec {
        let stopRatio: CGFloat
        let alpha: CGFloat
        let style: UIBlurEffect.Style
    }

    private let specs: [BandSpec] = [
        BandSpec(stopRatio: 1.00, alpha: 0.42, style: .systemUltraThinMaterial),
        BandSpec(stopRatio: 0.82, alpha: 0.56, style: .systemThinMaterial),
        BandSpec(stopRatio: 0.66, alpha: 0.72, style: .systemMaterial),
        BandSpec(stopRatio: 0.50, alpha: 0.86, style: .systemMaterial),
        BandSpec(stopRatio: 0.36, alpha: 0.96, style: .systemThickMaterial),
    ]

    private var bandViews: [UIVisualEffectView] = []
    private var bandMasks: [CAGradientLayer] = []
    private var lastLayoutSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        tag = Self.viewTag
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        clipsToBounds = false
        autoresizingMask = [.flexibleWidth, .flexibleHeight]

        for spec in specs {
            let vev = UIVisualEffectView(effect: UIBlurEffect(style: spec.style))
            vev.isUserInteractionEnabled = false
            vev.alpha = spec.alpha
            vev.backgroundColor = .clear
            let mask = CAGradientLayer()
            mask.startPoint = CGPoint(x: 0.5, y: 0.0)
            mask.endPoint = CGPoint(x: 0.5, y: 1.0)
            // Cosine-like smooth fade from opaque at top to 0 at bottom (zero hard border line)
            mask.colors = [
                UIColor.white.withAlphaComponent(1.0).cgColor,
                UIColor.white.withAlphaComponent(0.85).cgColor,
                UIColor.white.withAlphaComponent(0.45).cgColor,
                UIColor.white.withAlphaComponent(0.12).cgColor,
                UIColor.white.withAlphaComponent(0.0).cgColor,
            ]
            mask.locations = [0.0, 0.35, 0.68, 0.88, 1.0]
            vev.layer.mask = mask
            addSubview(vev)
            bandViews.append(vev)
            bandMasks.append(mask)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastLayoutSize, !bounds.isEmpty else { return }
        lastLayoutSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<bandViews.count {
            let h = max(1.0, bounds.height * specs[i].stopRatio)
            let rect = CGRect(x: 0, y: 0, width: bounds.width, height: h)
            bandViews[i].frame = rect
            bandMasks[i].frame = CGRect(origin: .zero, size: rect.size)
        }
        CATransaction.commit()
    }

    /// Synchronizes progressive blur on a navigation bar's `_UIBarBackground`.
    /// When the user's independent switch `LGTopProgressiveBlurEnabled` is OFF, removes it cleanly.
    static func syncNavigation(_ bar: UINavigationBar) {
        guard bar.window != nil else { return }
        for bg in bar.subviews where NSStringFromClass(type(of: bg)).hasSuffix("_UIBarBackground") {
            syncOnBarBackground(bg)
        }
    }

    static func refreshBars() {
        // Only on an explicit settings change, not a display-link scan.
        var todo: [UIView] = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }
        while let view = todo.popLast() {
            if let bar = view as? UINavigationBar { syncNavigation(bar); continue }
            todo.append(contentsOf: view.subviews)
        }
    }

    @objc static func syncOnBarBackground(_ barBg: UIView) {
        let enabled = LUI27Config.shared.topProgressiveBlurEnabled
        let existing = barBg.viewWithTag(Self.viewTag) as? LGProgressiveBlurView
        if !enabled || barBg.bounds.isEmpty || barBg.isHidden {
            existing?.removeFromSuperview()
            return
        }
        let blurView: LGProgressiveBlurView
        if let ex = existing {
            blurView = ex
        } else {
            blurView = LGProgressiveBlurView(frame: barBg.bounds)
            barBg.insertSubview(blurView, at: 0)
        }
        if blurView.frame != barBg.bounds {
            blurView.frame = barBg.bounds
            blurView.setNeedsLayout()
        }
        if blurView.isHidden { blurView.isHidden = false }
        if barBg.subviews.first !== blurView {
            barBg.sendSubviewToBack(blurView)
        }
    }

    @objc static func removeFromBarBackground(_ barBg: UIView) {
        barBg.viewWithTag(Self.viewTag)?.removeFromSuperview()
    }
}

/// 1:1 `<GlassButton>` physical press elasticity (`LGFlex`) + fingertip specular glow
/// attached non-invasively to navigation bar & toolbar liquid glass buttons.
@objc(LGButtonFlexBehavior)
@MainActor
final class LGButtonFlexBehavior: NSObject, UIGestureRecognizerDelegate {
    private static var assocKey: UInt8 = 0
    private weak var button: UIView?
    private weak var pillView: UIView?
    private let flex = LGFlex()
    private let glowLayer = CAGradientLayer()
    private var displayLink: CADisplayLink?
    private var lastTS: CFTimeInterval = 0
    private var isPressed = false
    private var pressStart: CGPoint = .zero
    private var lastTouchPt: CGPoint = .zero

    // A bar segment has one source even when a nested icon receives the touch.
    static func source(for leaf: UIView) -> (UIView, UIView)? {
        var current: UIView? = leaf
        var candidate: (UIView, UIView)?
        for _ in 0..<10 {
            guard let view = current, !(view is UIWindow) else { break }
            if let link = objc_getAssociatedObject(view, &assocKey) as? LGButtonFlexBehavior,
               let pill = link.pillView, pill.window != nil, !pill.isHidden, pill.superview != nil {
                candidate = (view, pill)
            }
            current = view.superview
        }
        return candidate
    }

    @objc(attachIfNeededTo:pill:) static func attachIfNeeded(to button: UIView, pill: UIView?) {
        if let existing = objc_getAssociatedObject(button, &assocKey) as? LGButtonFlexBehavior {
            existing.updatePill(pill)
            return
        }
        let behavior = LGButtonFlexBehavior(button: button, pill: pill)
        objc_setAssociatedObject(button, &assocKey, behavior, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    init(button: UIView, pill: UIView?) {
        self.button = button
        super.init()

        glowLayer.type = .radial
        glowLayer.colors = [
            UIColor.white.withAlphaComponent(0.36).cgColor,
            UIColor.white.withAlphaComponent(0.12).cgColor,
            UIColor.white.withAlphaComponent(0.0).cgColor,
        ]
        glowLayer.locations = [0.0, 0.55, 1.0]
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        glowLayer.opacity = 0.0
        glowLayer.masksToBounds = true

        let gr = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        gr.minimumPressDuration = 0.0
        gr.cancelsTouchesInView = false
        gr.delaysTouchesBegan = false
        gr.delaysTouchesEnded = false
        gr.delegate = self
        button.addGestureRecognizer(gr)
        updatePill(pill)
    }

    deinit {
        displayLink?.invalidate()
        glowLayer.removeFromSuperlayer()
    }

    func updatePill(_ pill: UIView?) {
        guard pillView !== pill else { return }
        pillView = pill
        glowLayer.removeFromSuperlayer()
        if let p = pill {
            p.layer.addSublayer(glowLayer)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    @objc private func handlePress(_ gr: UILongPressGestureRecognizer) {
        guard let btn = button, pillView?.window != nil else { return }
        let pt = gr.location(in: btn)
        switch gr.state {
        case .began:
            isPressed = true
            pressStart = pt
            lastTouchPt = pt
            flex.press(
                at: pt,
                width: Float(max(24, btn.bounds.width)),
                height: Float(max(24, btn.bounds.height))
            )
            startLink()
        case .changed:
            lastTouchPt = pt
            flex.move(at: pt)
            startLink()
        default:
            isPressed = false
            flex.release()
            startLink()
        }
    }

    private func startLink() {
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
            lastTS = 0
        }
        displayLink?.isPaused = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = lastTS > 0 ? Float(min(0.05, max(1.0 / 240.0, link.timestamp - lastTS))) : (1.0 / 60.0)
        lastTS = link.timestamp
        guard button?.window != nil, pillView?.window != nil else {
            isPressed = false; flex.release(); glowLayer.opacity = 0
            pillView?.transform = .identity
            displayLink?.invalidate(); displayLink = nil
            return
        }
        let moving = flex.step(dt)
        let sx = CGFloat(flex.scaleX.value)
        let sy = CGFloat(flex.scaleY.value)
        let tx = CGFloat(flex.x.value)
        let ty = CGFloat(flex.y.value)

        let transform = CGAffineTransform(translationX: tx, y: ty).scaledBy(x: sx, y: sy)
        if let pill = pillView {
            pill.transform = transform
            if LUI27Config.shared.fingerGlowEnabled {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                if glowLayer.superlayer !== pill.layer {
                    pill.layer.addSublayer(glowLayer)
                }
                let ptInPill = button.map { pill.convert(lastTouchPt, from: $0) } ?? CGPoint(x: pill.bounds.midX, y: pill.bounds.midY)
                let glowR = max(pill.bounds.width, pill.bounds.height) * 0.65
                glowLayer.frame = CGRect(x: ptInPill.x - glowR, y: ptInPill.y - glowR, width: glowR * 2, height: glowR * 2)
                glowLayer.cornerRadius = glowR
                glowLayer.opacity = isPressed ? 1.0 : max(0.0, Float((sx - 1.0) * 10.0))
                CATransaction.commit()
            } else {
                glowLayer.opacity = 0.0
            }
        }
        if !moving && !isPressed {
            pillView?.transform = .identity
            glowLayer.opacity = 0.0
            displayLink?.invalidate(); displayLink = nil
        }
    }
}
