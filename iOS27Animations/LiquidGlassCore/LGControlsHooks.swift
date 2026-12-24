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
/// the shared @glass-hq/liquid-glass Metal `LGGlassSurface` (exact upstream recipe + cross-window backdrop capture).
/// Strictly preserves UIKit / LAPane native spring present/dismiss animations without overriding `self.transform`.
@objc(LGLiquidAlertGlassHost)
@MainActor
final class LGLiquidAlertGlassHost: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var lastAppliedBounds: CGRect = .zero

    @objc var cornerRadiusPt: CGFloat = 20.0 {
        didSet {
            if abs(cornerRadiusPt - oldValue) > 0.1 {
                surface.cornerRadiusValue = cornerRadiusPt
                setNeedsLayout()
            }
        }
    }

    @objc var transparencyPct: CGFloat = 25.0 {
        didSet {
            // Keep surface.alpha strictly at 1.0 (upstream @glass-hq/liquid-glass invariant):
            // reducing view alpha leaks raw unblurred background pixels through the glass shader.
            surface.alpha = 1.0
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false

        surface.paddingPt = 24.0
        surface.autoLiveBackdrop = false
        surface.captureLowerWindows = true
        surface.cornerRadiusValue = cornerRadiusPt
        surface.alpha = 1.0
        addSubview(surface)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func resolveExcludedAlertContainer() -> UIView? {
        var cur = superview
        var best: UIView? = superview
        var steps = 0
        while let v = cur, steps < 6 {
            if v is UIWindow { break }
            let cname = NSStringFromClass(type(of: v))
            if cname.contains("LAPane") || cname.contains("UIAlertControllerView") || cname.contains("Alert") {
                best = v
                break
            }
            best = v
            cur = v.superview
            steps += 1
        }
        return best
    }

    @objc func setExcludedHost(_ host: UIView?) {
        surface.excludedBar = host ?? resolveExcludedAlertContainer()
    }

    @objc func playOpenIfNeeded() {
        // Native LAPane / UIAlertController drives the entrance/dismiss spring; keep backdrop aligned cleanly.
        if window != nil && !bounds.isEmpty {
            surface.invalidateBackdrop()
        }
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
            if surface.excludedBar == nil || surface.excludedBar === superview {
                surface.excludedBar = resolveExcludedAlertContainer()
            }
            surface.invalidateBackdrop()
        } else {
            surface.pauseRendering()
            lastAppliedBounds = .zero
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            surface.invalidateBackdrop()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        if surface.excludedBar == nil {
            surface.excludedBar = resolveExcludedAlertContainer()
        }
        let resized = (surface.frame != bounds)
        if resized {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.frame = bounds
            surface.cornerRadiusValue = cornerRadiusPt
            CATransaction.commit()
        }
        if resized || bounds != lastAppliedBounds {
            lastAppliedBounds = bounds
            surface.renderFrame(forceCapture: false)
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
    fileprivate static var lastScrollWakeTime: CFTimeInterval = 0

    @objc static func installIfEligible() {
        guard !didInstall else { return }
        didInstall = true

        _ = LUI27Config.shared

        // Lightweight O(1) scroll wake observer so LGGlobalBackdropLoop sleeps at 0Hz when idle
        // and wakes instantaneously on user scroll or inertial deceleration.
        lgSwizzle(UIScrollView.self, #selector(setter: UIScrollView.contentOffset), #selector(UIScrollView.i27lg_setContentOffset(_:)))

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

private extension UIScrollView {
    @objc func i27lg_setContentOffset(_ offset: CGPoint) {
        let old = contentOffset
        i27lg_setContentOffset(offset)
        if abs(offset.x - old.x) > 0.25 || abs(offset.y - old.y) > 0.25 {
            let now = CACurrentMediaTime()
            if (now - LGControlsBootstrap.lastScrollWakeTime) >= 0.08 {
                LGControlsBootstrap.lastScrollWakeTime = now
                if window != nil && LGGlassSurface.hasAutoLiveSurfaces {
                    LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.55)
                }
            }
        }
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
