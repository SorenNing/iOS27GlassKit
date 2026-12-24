import UIKit
import QuartzCore
import ObjectiveC.runtime

/// 1:1 @glass-hq/liquid-glass `controls/panel.ts` spring open/close animator (`[0.32, 0.8]`, `scale(0.35 -> 1.0)` + opacity).
/// Drives smooth elastic popup/menu expansion when tapping "..." triggers, 3D context menus, edit menus, or alerts.
@MainActor
final class LGPanelSpringAnimator: NSObject {
    private let openSpring = LGSpring(0, LGTiming(response: 0.32, damping: 0.8))
    private weak var targetView: UIView?
    private weak var glassSurface: LGGlassSurface?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0

    init(target: UIView, surface: LGGlassSurface) {
        self.targetView = target
        self.glassSurface = surface
        super.init()
    }

    func playOpen() {
        guard !UIAccessibility.isReduceMotionEnabled else {
            targetView?.transform = .identity
            targetView?.alpha = 1.0
            return
        }
        openSpring.jump(0.0)
        openSpring.to(1.0, LGTiming(response: 0.32, damping: 0.8))
        apply(0.0)
        start()
    }

    func cancel() {
        displayLink?.invalidate()
        displayLink = nil
        targetView?.transform = .identity
    }

    private func start() {
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(onTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        lastTimestamp = 0
        displayLink?.isPaused = false
    }

    @objc private func onTick(_ link: CADisplayLink) {
        guard targetView != nil else {
            displayLink?.invalidate()
            displayLink = nil
            return
        }
        let now = link.timestamp
        let dt: Float = lastTimestamp > 0 ? Float(min(0.05, max(1.0 / 240.0, now - lastTimestamp))) : (1.0 / 120.0)
        lastTimestamp = now
        let moving = openSpring.step(dt, rest: 0.002)
        apply(openSpring.value)
        glassSurface?.renderFrame(forceCapture: false)
        if !moving {
            targetView?.transform = .identity
            targetView?.alpha = 1.0
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    private func apply(_ v: Float) {
        guard let target = targetView else { return }
        let s = CGFloat(max(0.25, 0.35 + 0.65 * v))
        target.transform = CGAffineTransform(scaleX: s, y: s)
        target.alpha = CGFloat(min(1.0, max(0.0, v * 1.45)))
    }
}

/// Objective-C bridge host allowing PopupGlass (`LiquidAlertGlassView.m`) to render directly with
/// the shared @glass-hq/liquid-glass Metal `LGGlassSurface` + `[0.32, 0.8]` spring open animation.
@objc(LGLiquidAlertGlassHost)
@MainActor
final class LGLiquidAlertGlassHost: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var animator: LGPanelSpringAnimator?
    private var hasAnimated = false

    @objc var cornerRadiusPt: CGFloat = 20.0 {
        didSet {
            surface.cornerRadiusValue = cornerRadiusPt
            setNeedsLayout()
        }
    }

    @objc var transparencyPct: CGFloat = 25.0 {
        didSet {
            let clamped = max(0.0, min(100.0, transparencyPct))
            surface.alpha = max(0.35, 1.0 - clamped * 0.0035)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false
        surface.cornerRadiusValue = cornerRadiusPt
        addSubview(surface)
        animator = LGPanelSpringAnimator(target: self, surface: surface)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc func setExcludedHost(_ host: UIView?) {
        surface.excludedBar = host
    }

    @objc func playOpenIfNeeded() {
        guard !hasAnimated else { return }
        hasAnimated = true
        animator?.playOpen()
    }

    @objc func setGlassVisible(_ visible: Bool) {
        surface.isHidden = !visible
        if visible {
            surface.invalidateBackdrop()
        } else {
            surface.pauseRendering()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            surface.invalidateBackdrop()
            playOpenIfNeeded()
        } else {
            animator?.cancel()
            surface.pauseRendering()
            hasAnimated = false
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        surface.frame = bounds
        surface.cornerRadiusValue = cornerRadiusPt
        DispatchQueue.main.async { [weak self] in
            self?.surface.renderFrame(forceCapture: false)
        }
    }
}

// MARK: - Opt-in 1:1 @glass-hq/liquid-glass Switch, Slider & SegmentedControl Hooks

private enum LGControlAssoc {
    static var switchKey: UInt8 = 0
    static var sliderKey: UInt8 = 0
    static var segKey: UInt8 = 0
}

private func lgSwizzle(_ cls: AnyClass, _ orig: Selector, _ repl: Selector) {
    guard let m1 = class_getInstanceMethod(cls, orig),
          let m2 = class_getInstanceMethod(cls, repl) else { return }
    if class_addMethod(cls, orig, method_getImplementation(m2), method_getTypeEncoding(m2)) {
        class_replaceMethod(cls, repl, method_getImplementation(m1), method_getTypeEncoding(m1))
    } else {
        method_exchangeImplementations(m1, m2)
    }
}

@objc(LGControlsBootstrap)
final class LGControlsBootstrap: NSObject {
    private static var didInstall = false

    @objc static func installIfEligible() {
        guard !didInstall else { return }
        didInstall = true

        _ = LUI27Config.shared

        lgSwizzle(UISwitch.self, #selector(UISwitch.layoutSubviews), #selector(UISwitch.i27lg_layoutSubviews))
        lgSwizzle(UISwitch.self, #selector(UISwitch.didMoveToWindow), #selector(UISwitch.i27lg_didMoveToWindow))
        lgSwizzle(UISwitch.self, #selector(UISwitch.setOn(_:animated:)), #selector(UISwitch.i27lg_setOn(_:animated:)))

        lgSwizzle(UISlider.self, #selector(UISlider.layoutSubviews), #selector(UISlider.i27lg_layoutSubviews))
        lgSwizzle(UISlider.self, #selector(UISlider.didMoveToWindow), #selector(UISlider.i27lg_didMoveToWindow))
        lgSwizzle(UISlider.self, #selector(UISlider.setValue(_:animated:)), #selector(UISlider.i27lg_setValue(_:animated:)))

        lgSwizzle(UISegmentedControl.self, #selector(UISegmentedControl.layoutSubviews), #selector(UISegmentedControl.i27lg_layoutSubviews))
        lgSwizzle(UISegmentedControl.self, #selector(UISegmentedControl.didMoveToWindow), #selector(UISegmentedControl.i27lg_didMoveToWindow))
        lgSwizzle(UISegmentedControl.self, NSSelectorFromString("setSelectedSegmentIndex:"), #selector(UISegmentedControl.i27lg_setSelectedSegmentIndex(_:)))
    }
}

private extension UISwitch {
    @objc func i27lg_didMoveToWindow() {
        i27lg_didMoveToWindow()
        i27lg_syncSwitch()
    }

    @objc func i27lg_layoutSubviews() {
        i27lg_layoutSubviews()
        i27lg_syncSwitch()
    }

    @objc func i27lg_setOn(_ on: Bool, animated: Bool) {
        i27lg_setOn(on, animated: animated)
        if let lg = objc_getAssociatedObject(self, &LGControlAssoc.switchKey) as? LGSwitch {
            lg.setOn(on, animated: animated)
        }
    }

    func i27lg_syncSwitch() {
        guard LUI27Config.shared.switchEnabled, window != nil, !bounds.isEmpty else {
            if let existing = objc_getAssociatedObject(self, &LGControlAssoc.switchKey) as? LGSwitch {
                existing.isHidden = true
            }
            for sub in subviews where !(sub is LGSwitch) {
                sub.alpha = 1.0
                sub.isUserInteractionEnabled = true
            }
            return
        }
        let lg: LGSwitch
        if let existing = objc_getAssociatedObject(self, &LGControlAssoc.switchKey) as? LGSwitch {
            lg = existing
        } else {
            lg = LGSwitch(frame: bounds)
            lg.setOn(isOn, animated: false)
            lg.onValueChanged = { [weak self] newOn in
                guard let self else { return }
                self.i27lg_setOn(newOn, animated: false)
                self.sendActions(for: .valueChanged)
            }
            addSubview(lg)
            objc_setAssociatedObject(self, &LGControlAssoc.switchKey, lg, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        for sub in subviews where sub !== lg {
            sub.alpha = 0.0
            sub.isUserInteractionEnabled = false
        }
        lg.isHidden = false
        lg.isUserInteractionEnabled = isEnabled
        lg.onTintColor = onTintColor ?? .systemGreen
        lg.frame = bounds
        bringSubviewToFront(lg)
    }
}

private extension UISlider {
    @objc func i27lg_didMoveToWindow() {
        i27lg_didMoveToWindow()
        i27lg_syncSlider()
    }

    @objc func i27lg_layoutSubviews() {
        i27lg_layoutSubviews()
        i27lg_syncSlider()
    }

    @objc func i27lg_setValue(_ val: Float, animated: Bool) {
        i27lg_setValue(val, animated: animated)
        if let lg = objc_getAssociatedObject(self, &LGControlAssoc.sliderKey) as? LGSlider {
            let span = max(1e-5, maximumValue - minimumValue)
            lg.setValue((val - minimumValue) / span, animated: animated)
        }
    }

    func i27lg_syncSlider() {
        guard LUI27Config.shared.sliderEnabled, window != nil, !bounds.isEmpty else {
            if let existing = objc_getAssociatedObject(self, &LGControlAssoc.sliderKey) as? LGSlider {
                existing.isHidden = true
            }
            for sub in subviews where !(sub is LGSlider) {
                sub.alpha = 1.0
                sub.isUserInteractionEnabled = true
            }
            return
        }
        let lg: LGSlider
        if let existing = objc_getAssociatedObject(self, &LGControlAssoc.sliderKey) as? LGSlider {
            lg = existing
        } else {
            lg = LGSlider(frame: bounds)
            let span = max(1e-5, maximumValue - minimumValue)
            lg.setValue((value - minimumValue) / span, animated: false)
            lg.onChange = { [weak self] norm in
                guard let self else { return }
                let real = self.minimumValue + norm * (self.maximumValue - self.minimumValue)
                self.i27lg_setValue(real, animated: false)
                if self.isContinuous { self.sendActions(for: .valueChanged) }
            }
            lg.onCommit = { [weak self] norm in
                guard let self else { return }
                let real = self.minimumValue + norm * (self.maximumValue - self.minimumValue)
                self.i27lg_setValue(real, animated: false)
                self.sendActions(for: .valueChanged)
            }
            addSubview(lg)
            objc_setAssociatedObject(self, &LGControlAssoc.sliderKey, lg, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        for sub in subviews where sub !== lg {
            sub.alpha = 0.0
            sub.isUserInteractionEnabled = false
        }
        lg.isHidden = false
        lg.isUserInteractionEnabled = isEnabled
        lg.tintColorOverride = minimumTrackTintColor ?? tintColor ?? .systemBlue
        lg.frame = bounds
        bringSubviewToFront(lg)
    }
}

private extension UISegmentedControl {
    @objc func i27lg_didMoveToWindow() {
        i27lg_didMoveToWindow()
        i27lg_syncSegmented()
    }

    @objc func i27lg_layoutSubviews() {
        i27lg_layoutSubviews()
        i27lg_syncSegmented()
    }

    @objc func i27lg_setSelectedSegmentIndex(_ idx: Int) {
        i27lg_setSelectedSegmentIndex(idx)
        if let lg = objc_getAssociatedObject(self, &LGControlAssoc.segKey) as? LGSegmentedControl,
           idx >= 0, idx < numberOfSegments {
            lg.selectedIndex = idx
        }
    }

    func i27lg_syncSegmented() {
        guard LUI27Config.shared.segmentedEnabled, window != nil, !bounds.isEmpty, numberOfSegments > 0 else {
            if let existing = objc_getAssociatedObject(self, &LGControlAssoc.segKey) as? LGSegmentedControl {
                existing.isHidden = true
            }
            for sub in subviews where !(sub is LGSegmentedControl) {
                sub.alpha = 1.0
                sub.isUserInteractionEnabled = true
            }
            return
        }
        let lg: LGSegmentedControl
        if let existing = objc_getAssociatedObject(self, &LGControlAssoc.segKey) as? LGSegmentedControl {
            lg = existing
        } else {
            lg = LGSegmentedControl(frame: bounds)
            lg.onSelect = { [weak self] idx in
                guard let self else { return }
                self.i27lg_setSelectedSegmentIndex(idx)
                self.sendActions(for: .valueChanged)
            }
            addSubview(lg)
            objc_setAssociatedObject(self, &LGControlAssoc.segKey, lg, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        let curTitles = (0..<numberOfSegments).map { titleForSegment(at: $0) ?? "" }
        if lg.titles != curTitles {
            lg.titles = curTitles
        }
        if selectedSegmentIndex >= 0 && selectedSegmentIndex < curTitles.count {
            lg.selectedIndex = selectedSegmentIndex
        }
        for sub in subviews where sub !== lg {
            sub.alpha = 0.0
            sub.isUserInteractionEnabled = false
        }
        lg.isHidden = false
        lg.isUserInteractionEnabled = isEnabled
        lg.frame = bounds
        bringSubviewToFront(lg)
    }
}
