import UIKit
import QuartzCore
import Metal
import ObjectiveC.runtime

/// Lightweight O(1) global touch & trigger-button anchor tracker.
/// Records the exact tapped button/icon frame & control view so 1:1 `morph.ts` menu open/close animations
/// grow visibly out of the real "..." button or 3D Touch icon and collapse cleanly back into it with ZERO ghosts.
@MainActor
final class LGTouchAnchorTracker {
    static let shared = LGTouchAnchorTracker()

    private(set) var lastPointInWindow: CGPoint = .zero
    private(set) var lastSourceRectInWindow: CGRect = .zero
    private(set) weak var lastWindow: UIWindow?
    private(set) weak var lastTriggerButton: UIView?
    private(set) var lastTimestamp: CFTimeInterval = 0

    func record(touch: UITouch, in window: UIWindow) {
        let pt = touch.location(in: window)
        guard pt.x.isFinite, pt.y.isFinite else { return }
        lastPointInWindow = pt
        lastWindow = window
        lastTimestamp = CACurrentMediaTime()

        var bestRect = CGRect(x: pt.x - 20, y: pt.y - 20, width: 40, height: 40)
        var bestButton: UIView? = nil
        var cur = touch.view
        var steps = 0
        while let v = cur, steps < 6 {
            if v is UIWindow { break }
            let r = v.convert(v.bounds, to: window)
            if !r.isEmpty && r.width >= 20 && r.width <= 130 && r.height >= 20 && r.height <= 130 {
                let cname = NSStringFromClass(type(of: v))
                let isHomeIcon = cname.contains("SBIcon") || cname.contains("IconView")
                if v is UIControl
                    || cname.contains("Button")
                    || cname.contains("BarButton")
                    || cname.contains("OverlayButton") {
                    bestRect = r
                    if !isHomeIcon && r.width <= 76 && r.height <= 64 {
                        bestButton = v
                    }
                    break
                }
                if isHomeIcon {
                    bestRect = r
                    break
                }
                bestRect = r
            }
            cur = v.superview
            steps += 1
        }
        lastSourceRectInWindow = bestRect
        lastTriggerButton = bestButton
    }

    func recentSourceInfo(convertedTo targetView: UIView, maxAge: CFTimeInterval = 1.8) -> (rect: CGRect, button: UIView?)? {
        guard let targetWin = targetView.window else { return nil }
        let now = CACurrentMediaTime()
        guard lastTimestamp > 0, (now - lastTimestamp) <= maxAge else { return nil }

        let srcWin = lastWindow ?? targetWin
        let rectInTargetWin: CGRect = (srcWin === targetWin)
            ? lastSourceRectInWindow
            : srcWin.convert(lastSourceRectInWindow, to: targetWin)
        guard !rectInTargetWin.isEmpty else { return nil }
        let local = targetView.convert(rectInTargetWin, from: targetWin)
        guard local.origin.x.isFinite, local.origin.y.isFinite,
              local.width.isFinite, local.height.isFinite else { return nil }
        let btn = (lastTriggerButton?.window != nil) ? lastTriggerButton : nil
        return (local, btn)
    }
}

/// Exact 1:1 @glass-hq/liquid-glass `controls/morph.ts` 120Hz container-level liquid droplet animator.
/// Animates the REAL menu container (both live backboardd glass AND menu items together — zero clipping, zero ghosts):
/// - Open: `opens = [0.35, 0.75]`, vertical `kick` overshoot (+80/-80pt for 70ms then spring back),
///         dynamic droplet corner-radius settle at 70ms, content `zoom` (1.45->1.0 at 84ms), and source button melt.
/// - Close: `closes = [0.49, 0.8]` native 120Hz CASpringAnimation directly on the real menu container back into the trigger button.
@MainActor
final class LGMenuMorphAnimator: NSObject {
    private weak var platterHost: UIView?
    private weak var menuContainer: UIView?
    private weak var contentView: UIView?
    private weak var surface: LGGlassSurface?
    private weak var triggerButton: UIView?

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var elapsed: CFTimeInterval = 0
    private var kickedBack = false
    private var clearedZoom = false
    private var radiusSettled = false

    private let dxSpring = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
    private let dySpring = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
    private let scaleXSpring = LGSpring(1, LGTiming(response: 0.35, damping: 0.75))
    private let scaleYSpring = LGSpring(1, LGTiming(response: 0.35, damping: 0.75))
    private let kickSpring = LGSpring(0, LGTiming(response: 0.14, damping: 1.0))
    private let radiusSpring = LGSpring(20, LGTiming(response: 0.35, damping: 0.75))
    private let zoomSpring = LGSpring(1, LGTiming(response: 0.21, damping: 1.0))
    private let shownSpring = LGSpring(1, LGTiming(response: 0.35, damping: 0.75))
    private let btnScaleSpring = LGSpring(1, LGTiming(response: 0.35, damping: 0.75))
    private let btnAlphaSpring = LGSpring(1, LGTiming(response: 0.35, damping: 0.75))

    private var targetBounds: CGRect = .zero
    private var targetCornerRadius: CGFloat = 20.0
    private var lastDxStart: CGFloat = 0
    private var lastDyStart: CGFloat = 0
    private var lastCollapsedScale: CGFloat = 0.28
    private var lastKickSign: Float = 1.0
    private(set) var isRunning = false

    init(platterHost: UIView, surface: LGGlassSurface) {
        self.platterHost = platterHost
        self.surface = surface
        super.init()
    }

    deinit {
        displayLink?.invalidate()
        if let btn = triggerButton {
            DispatchQueue.main.async {
                btn.transform = .identity
                btn.alpha = 1.0
            }
        }
    }

    private func findContentListView(in container: UIView) -> UIView? {
        for sub in container.subviews {
            if sub === platterHost { continue }
            if sub is UICollectionView || sub is UIScrollView { return sub }
            let cname = NSStringFromClass(type(of: sub))
            if cname.contains("CollectionView") || cname.contains("ContentView") { return sub }
        }
        return nil
    }

    func playOpen(container: UIView, bounds: CGRect, cornerRadius: CGFloat) {
        guard !bounds.isEmpty, container.window != nil else { return }
        stop(resetTransforms: true)

        menuContainer = container
        contentView = findContentListView(in: container)
        targetBounds = bounds
        targetCornerRadius = cornerRadius

        let srcInfo = LGTouchAnchorTracker.shared.recentSourceInfo(convertedTo: container)
        let srcRect: CGRect
        if let raw = srcInfo?.rect, !raw.isEmpty {
            let cx = min(bounds.maxX + 48, max(bounds.minX - 48, raw.midX))
            let cy = min(bounds.maxY + 48, max(bounds.minY - 48, raw.midY))
            let sw = min(64, max(28, raw.width))
            let sh = min(64, max(28, raw.height))
            srcRect = CGRect(x: cx - sw * 0.5, y: cy - sh * 0.5, width: sw, height: sh)
        } else {
            srcRect = CGRect(x: bounds.maxX - 40, y: bounds.minY - 4, width: 38, height: 38)
        }

        // Only melt compact bar buttons (e.g. "..." button), never home screen icons or menu cells
        if let btn = srcInfo?.button, !btn.isDescendant(of: container), !container.isDescendant(of: btn) {
            triggerButton = btn
        } else {
            triggerButton = nil
        }

        // Exact morph.ts displacement from source button center to menu resting center
        let rawDx = srcRect.midX - bounds.midX
        let rawDy = srcRect.midY - bounds.midY
        let maxDx = bounds.width * 0.55 + 24.0
        let maxDy = bounds.height * 0.55 + 24.0
        lastDxStart = min(maxDx, max(-maxDx, rawDx))
        lastDyStart = min(maxDy, max(-maxDy, rawDy))

        let minFrom = min(srcRect.width, srcRect.height)
        let maxTo = max(bounds.width, bounds.height)
        lastCollapsedScale = min(0.42, max(0.18, (minFrom * 0.65) / max(1, maxTo)))
        let openingDown = bounds.midY >= srcRect.midY
        lastKickSign = openingDown ? 1.0 : -1.0

        guard !UIAccessibility.isReduceMotionEnabled else {
            container.transform = .identity
            surface?.cornerRadiusValue = cornerRadius
            surface?.renderFrame(forceCapture: false)
            return
        }

        // Strip UIKit's stiff stock transform animation so our 120Hz morph.ts spring owns the motion cleanly
        container.layer.removeAnimation(forKey: "transform")
        container.layer.removeAnimation(forKey: "bounds")
        container.layer.removeAnimation(forKey: "position")
        container.superview?.layer.removeAnimation(forKey: "transform")

        let opens = LGTiming(response: 0.35, damping: 0.75)
        let heightFactor = lgClamp(Float((bounds.height - 60.0) / 140.0), 0.5, 1.0)
        // Upstream morph.ts kick magnitude scaled cleanly for native menu containers
        let kickMag = lastKickSign * 34.0 * heightFactor

        dxSpring.jump(Float(lastDxStart))
        dySpring.jump(Float(lastDyStart))
        scaleXSpring.jump(Float(lastCollapsedScale))
        scaleYSpring.jump(Float(lastCollapsedScale * 0.85))
        kickSpring.jump(0.0)
        let startRad = Float(min(bounds.width, bounds.height) * 0.42)
        radiusSpring.jump(startRad)
        zoomSpring.jump(1.0)
        shownSpring.jump(0.0)
        btnScaleSpring.jump(1.0)
        btnAlphaSpring.jump(1.0)

        dxSpring.to(0.0, opens)
        dySpring.to(0.0, opens)
        scaleXSpring.to(1.0, opens)
        scaleYSpring.to(1.0, opens)
        kickSpring.to(kickMag, LGTiming(response: 0.14, damping: 1.0))
        // Keep droplet rounded during first 70ms like morph.ts, then settle to targetCornerRadius
        radiusSpring.to(startRad, opens)
        let zoomPeak = lgMix(1.38, 1.14, lgClamp(Float((bounds.height - 215.0) / 305.0)))
        zoomSpring.to(zoomPeak, LGTiming(response: 0.21, damping: 1.0))
        shownSpring.to(1.0, opens)

        if triggerButton != nil {
            btnScaleSpring.to(0.32, opens)
            btnAlphaSpring.to(0.0, opens)
        }

        elapsed = 0
        kickedBack = false
        clearedZoom = false
        radiusSettled = false
        isRunning = true

        applyCurrentFrame()
        startDisplayLink()
    }

    func playClose(container: UIView?) {
        stop(resetTransforms: false)
        restoreTriggerButton(animated: true)

        guard !UIAccessibility.isReduceMotionEnabled,
              let target = container ?? menuContainer,
              target.window != nil,
              !target.bounds.isEmpty else {
            return
        }

        // Exact upstream morph.ts `closes = [0.49, 0.8]` -> native 120Hz CASpringAnimation directly on real menu container!
        let omega = (2.0 * CGFloat.pi) / 0.49
        let stiffness = omega * omega
        let damping = 2.0 * 0.80 * omega

        let endTransform = CGAffineTransform(
            translationX: lastDxStart,
            y: lastDyStart - CGFloat(lastKickSign) * 14.0
        ).scaledBy(x: lastCollapsedScale, y: lastCollapsedScale)

        let tAnim = CASpringAnimation(keyPath: "transform")
        tAnim.mass = 1.0
        tAnim.stiffness = stiffness
        tAnim.damping = damping
        tAnim.initialVelocity = 0.0
        tAnim.fromValue = NSValue(caTransform3D: target.layer.presentation()?.transform ?? target.layer.transform)
        tAnim.toValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(endTransform))
        tAnim.duration = min(0.36, tAnim.settlingDuration)
        tAnim.fillMode = .forwards
        tAnim.isRemovedOnCompletion = false
        tAnim.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)

        let oAnim = CABasicAnimation(keyPath: "opacity")
        oAnim.fromValue = target.layer.presentation()?.opacity ?? target.layer.opacity
        oAnim.toValue = 0.0
        oAnim.duration = 0.22
        oAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        oAnim.fillMode = .forwards
        oAnim.isRemovedOnCompletion = false

        target.layer.removeAnimation(forKey: "transform")
        target.layer.removeAnimation(forKey: "opacity")
        target.layer.add(tAnim, forKey: "i27lg.morphCloseTransform")
        target.layer.add(oAnim, forKey: "i27lg.morphCloseOpacity")
    }

    private func restoreTriggerButton(animated: Bool) {
        guard let btn = triggerButton else { return }
        triggerButton = nil
        if animated && !UIAccessibility.isReduceMotionEnabled && btn.window != nil {
            UIView.animate(
                withDuration: 0.34,
                delay: 0.0,
                usingSpringWithDamping: 0.80,
                initialSpringVelocity: 0.0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                btn.transform = .identity
                btn.alpha = 1.0
            }
        } else {
            btn.transform = .identity
            btn.alpha = 1.0
        }
    }

    func stop(resetTransforms: Bool = true) {
        displayLink?.invalidate()
        displayLink = nil
        isRunning = false
        if resetTransforms {
            menuContainer?.transform = .identity
            contentView?.transform = .identity
            contentView?.alpha = 1.0
            if let surf = surface {
                surf.cornerRadiusValue = targetCornerRadius
                surf.renderFrame(forceCapture: false)
            }
        }
    }

    private func startDisplayLink() {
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
        guard let container = menuContainer, container.window != nil else {
            stop(resetTransforms: true)
            restoreTriggerButton(animated: false)
            return
        }
        let now = link.timestamp
        let dt: Float = lastTimestamp > 0 ? Float(min(0.04, max(1.0 / 240.0, now - lastTimestamp))) : (1.0 / 120.0)
        lastTimestamp = now
        elapsed += CFTimeInterval(dt)

        let opens = LGTiming(response: 0.35, damping: 0.75)
        // Exact morph.ts timeline triggers: 0.07s kick-back & radius settle, 0.084s zoom clear
        if !kickedBack && elapsed >= 0.07 {
            kickedBack = true
            kickSpring.to(0.0, opens)
        }
        if !radiusSettled && elapsed >= 0.07 {
            radiusSettled = true
            radiusSpring.to(Float(targetCornerRadius), opens)
        }
        if !clearedZoom && elapsed >= 0.084 {
            clearedZoom = true
            zoomSpring.to(1.0, LGTiming(response: 0.315, damping: 0.80))
        }

        let m0 = dxSpring.step(dt, rest: 0.1)
        let m1 = dySpring.step(dt, rest: 0.1)
        let m2 = scaleXSpring.step(dt, rest: 1e-3)
        let m3 = scaleYSpring.step(dt, rest: 1e-3)
        let m4 = kickSpring.step(dt, rest: 0.1)
        let m5 = radiusSpring.step(dt, rest: 0.2)
        let m6 = zoomSpring.step(dt, rest: 1e-3)
        let m7 = shownSpring.step(dt, rest: 0.005)
        let m8 = (triggerButton != nil) ? (btnScaleSpring.step(dt, rest: 1e-3) || btnAlphaSpring.step(dt, rest: 0.005)) : false

        applyCurrentFrame()

        let moving = m0 || m1 || m2 || m3 || m4 || m5 || m6 || m7 || m8
        if (!moving && kickedBack && clearedZoom && radiusSettled) || elapsed >= 0.58 {
            stop(resetTransforms: true)
        }
    }

    private func applyCurrentFrame() {
        guard let container = menuContainer else { return }
        let sx = max(0.10, CGFloat(scaleXSpring.value))
        let sy = max(0.10, CGFloat(scaleYSpring.value))
        let tx = CGFloat(dxSpring.value)
        let ty = CGFloat(dySpring.value) + sy * CGFloat(kickSpring.value)

        container.transform = CGAffineTransform(translationX: tx, y: ty).scaledBy(x: sx, y: sy)

        let curRad = max(0.0, CGFloat(radiusSpring.value))
        if let surf = surface {
            surf.cornerRadiusValue = curRad
            surf.renderFrame(forceCapture: false)
        }
        container.layer.cornerRadius = curRad

        if let content = contentView {
            let z = max(0.85, min(1.50, CGFloat(zoomSpring.value)))
            content.transform = CGAffineTransform(scaleX: z, y: z)
            content.alpha = CGFloat(lgClamp(shownSpring.value))
        }

        if let btn = triggerButton {
            let bs = max(0.15, CGFloat(btnScaleSpring.value))
            btn.transform = CGAffineTransform(scaleX: bs, y: bs)
            btn.alpha = CGFloat(lgClamp(btnAlphaSpring.value))
        }
    }
}

/// Objective-C bridge host allowing PopupGlass (`LiquidAlertGlassView.m`) to render directly with
/// native backboardd 120Hz zero-copy Liquid Glass (`LGGlassSurface`) — zero white-slab, zero 1-frame flash!
@objc(LGLiquidAlertGlassHost)
@MainActor
final class LGLiquidAlertGlassHost: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var lastAppliedBounds: CGRect = .zero

    @objc var cornerRadiusPt: CGFloat = 22.0 {
        didSet {
            if abs(cornerRadiusPt - oldValue) > 0.1 {
                surface.cornerRadiusValue = cornerRadiusPt
                setNeedsLayout()
            }
        }
    }

    @objc var transparencyPct: CGFloat = 25.0 {
        didSet {
            surface.alpha = 1.0
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false

        surface.paddingPt = 20.0
        surface.autoLiveBackdrop = false
        surface.captureLowerWindows = true
        surface.allowZeroAlphaPrewarm = true
        surface.cornerRadiusValue = cornerRadiusPt
        surface.alpha = 1.0
        addSubview(surface)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc func setExcludedHost(_ host: UIView?) {
        surface.excludedBar = host
    }

    @objc func playOpenIfNeeded() {
        if window != nil && !bounds.isEmpty {
            surface.renderFrame(forceCapture: false)
        }
    }

    @objc func setGlassVisible(_ visible: Bool) {
        surface.isHidden = !visible
        if visible {
            surface.renderFrame(forceCapture: false)
        } else {
            surface.pauseRendering()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            if !bounds.isEmpty {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                surface.frame = bounds
                surface.cornerRadiusValue = cornerRadiusPt
                CATransaction.commit()
                surface.renderFrame(forceCapture: true)
            }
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

// MARK: - Opt-in 1:1 @glass-hq/liquid-glass Switch, Slider, SegmentedControl & Menu Close Hooks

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

private func lgHookVoidMethod(_ cls: AnyClass, _ sel: Selector, after: @escaping (AnyObject) -> Void) {
    guard let method = class_getInstanceMethod(cls, sel) else { return }
    let origIMP = method_getImplementation(method)
    typealias OrigFn = @convention(c) (AnyObject, Selector) -> Void
    let orig = unsafeBitCast(origIMP, to: OrigFn.self)
    let block: @convention(block) (AnyObject) -> Void = { obj in
        orig(obj, sel)
        after(obj)
    }
    let newIMP = imp_implementationWithBlock(block)
    let types = method_getTypeEncoding(method)
    if !class_addMethod(cls, sel, newIMP, types) {
        method_setImplementation(method, newIMP)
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

        // O(1) touch anchor tracker for 1:1 morph.ts menu open/close origin
        lgSwizzle(UIWindow.self, #selector(UIWindow.sendEvent(_:)), #selector(UIWindow.i27lg_sendEvent(_:)))
        lgSwizzle(UIScrollView.self, #selector(setter: UIScrollView.contentOffset), #selector(UIScrollView.i27lg_setContentOffset(_:)))
        lgSwizzle(UIViewController.self, #selector(UIViewController.viewDidAppear(_:)), #selector(UIViewController.i27lg_viewDidAppear(_:)))

        // Exact UIKit context menu dismissal start hook (drives 1:1 morph.ts close animation on the real menu container!)
        if let ctxUICls = NSClassFromString("_UIContextMenuUIController") {
            lgHookVoidMethod(ctxUICls, NSSelectorFromString("dismissalTransitionWillBegin")) { obj in
                if Thread.isMainThread {
                    Self.triggerContextMenuCloseMorph(controller: obj)
                }
            }
        }

        // M07 Alert separator polish: soften harsh stock divider bars inside liquid glass alerts
        if let sepCls = NSClassFromString("_UIInterfaceActionVibrantSeparatorView") {
            lgHookVoidMethod(sepCls, #selector(UIView.layoutSubviews)) { obj in
                if let v = obj as? UIView {
                    var cur = v.superview
                    var steps = 0
                    while let p = cur, steps < 8 {
                        if p.subviews.contains(where: { $0 is LGLiquidAlertGlassHost }) {
                            v.alpha = 0.22
                            break
                        }
                        cur = p.superview
                        steps += 1
                    }
                }
            }
        }

        // M07 Popover liquid glass backing (`_UIPopoverView` layoutSubviews + didMoveToWindow, sync zero-flash)
        if let popCls = NSClassFromString("_UIPopoverView") {
            for sel in [#selector(UIView.layoutSubviews), #selector(UIView.didMoveToWindow)] {
                lgHookVoidMethod(popCls, sel) { obj in
                    guard Thread.isMainThread, let pop = obj as? UIView else { return }
                    _ = pop.perform(#selector(UIView.i27lg_syncPopoverGlass))
                }
            }
        }

        // M07 Suppress muddy stock `_UIDimmingKnockoutBackdropView` / `_UICutoutShadowView` when hosted alongside our liquid glass
        for clsName in ["_UIDimmingKnockoutBackdropView", "_UICutoutShadowView"] {
            if let cls = NSClassFromString(clsName) {
                lgHookVoidMethod(cls, #selector(UIView.layoutSubviews)) { obj in
                    guard Thread.isMainThread, let v = obj as? UIView else { return }
                    var cur = v.superview
                    var steps = 0
                    while let p = cur, steps < 4 {
                        let hasGlass = p.subviews.contains { sub in
                            if sub is LGLiquidAlertGlassHost || sub is LGGlassSurface { return true }
                            let cn = NSStringFromClass(type(of: sub))
                            return cn.contains("L3GlassPlatterView") || cn.contains("I27EMMenuGlassPlatterView")
                        }
                        if hasGlass {
                            if v.alpha > 0.001 { v.alpha = 0.0 }
                            break
                        }
                        cur = p.superview
                        steps += 1
                    }
                }
            }
        }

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

    fileprivate static var popoverGlassKey: UInt8 = 0

    private static func triggerContextMenuCloseMorph(controller: AnyObject) {
        let menuSel = NSSelectorFromString("menuView")
        guard controller.responds(to: menuSel),
              let menuObj = controller.perform(menuSel)?.takeUnretainedValue() as? NSObject else {
            return
        }
        let closeSel = NSSelectorFromString("i27lg_triggerCloseMorph")
        let subSel = NSSelectorFromString("subviews")
        var stack: [NSObject] = [menuObj]
        while let v = stack.popLast() {
            if v.responds(to: closeSel) {
                _ = v.perform(closeSel)
                return
            }
            if v.responds(to: subSel),
               let subs = v.perform(subSel)?.takeUnretainedValue() as? [NSObject] {
                for sub in subs { stack.append(sub) }
            }
        }
    }
}

private extension UIView {
    @objc func i27lg_syncPopoverGlass() {
        guard LGBackboardUIBridge.shared.isAvailable,
              window != nil,
              !isHidden,
              bounds.width >= 60,
              bounds.height >= 44 else {
            return
        }
        let existing = objc_getAssociatedObject(self, &LGControlsBootstrap.popoverGlassKey) as? LGGlassSurface
        // Skip popovers that already carry a dedicated alert/menu glass host created by another module
        if subviews.contains(where: { $0 is LGLiquidAlertGlassHost || ($0 is LGGlassSurface && $0 !== existing) }) {
            return
        }
        // Locate content frame (excluding arrow) if `contentView` exists
        var targetRect = bounds
        let contentSel = NSSelectorFromString("contentView")
        if responds(to: contentSel),
           let cv = perform(contentSel)?.takeUnretainedValue() as? UIView,
           !cv.bounds.isEmpty {
            let converted = convert(cv.bounds, from: cv)
            if converted.width >= 44 && converted.height >= 44 {
                targetRect = converted
            }
        }

        for sub in subviews {
            let cname = NSStringFromClass(type(of: sub))
            if cname.contains("PopoverStandardChromeView") || cname.contains("PopoverShapeLayerChromeView") {
                if sub.alpha > 0.001 { sub.alpha = 0.0 }
            }
        }

        let surface: LGGlassSurface
        if let existing {
            surface = existing
        } else {
            surface = LGGlassSurface(frame: targetRect)
            surface.cornerRadiusValue = 22.0
            surface.autoLiveBackdrop = false
            surface.captureLowerWindows = true
            surface.alpha = 1.0
            insertSubview(surface, at: 0)
            objc_setAssociatedObject(self, &LGControlsBootstrap.popoverGlassKey, surface, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        if surface.frame != targetRect {
            surface.frame = targetRect
        }
        surface.cornerRadiusValue = 22.0
        if subviews.first !== surface {
            sendSubviewToBack(surface)
        }
        surface.renderFrame(forceCapture: false)
    }
}

private extension UIWindow {
    @objc func i27lg_sendEvent(_ event: UIEvent) {
        if event.type == .touches, let touches = event.allTouches {
            for t in touches {
                if t.phase == .began || t.phase == .ended {
                    LGTouchAnchorTracker.shared.record(touch: t, in: self)
                }
                if LGGlassSurface.hasAutoLiveSurfaces {
                    let now = CACurrentMediaTime()
                    if (now - LGControlsBootstrap.lastScrollWakeTime) >= 0.08 {
                        LGControlsBootstrap.lastScrollWakeTime = now
                        LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.60)
                    }
                }
                break
            }
        }
        i27lg_sendEvent(event)
    }
}

private extension UIViewController {
    @objc func i27lg_viewDidAppear(_ animated: Bool) {
        i27lg_viewDidAppear(animated)
        if LGGlassSurface.hasAutoLiveSurfaces, let win = viewIfLoaded?.window {
            LGWindowBackdropPool.shared.invalidate(window: win)
            LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.60)
        }
    }
}

private extension UIScrollView {
    @objc func i27lg_setContentOffset(_ offset: CGPoint) {
        let old = contentOffset
        i27lg_setContentOffset(offset)
        if LGGlassSurface.hasAutoLiveSurfaces && (abs(offset.x - old.x) > 0.5 || abs(offset.y - old.y) > 0.5) {
            let now = CACurrentMediaTime()
            if (now - LGControlsBootstrap.lastScrollWakeTime) >= 0.08 {
                LGControlsBootstrap.lastScrollWakeTime = now
                if window != nil {
                    LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.60)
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

    private func i27lg_isInsideChromeBar() -> Bool {
        var cur = superview
        var steps = 0
        while let v = cur, steps < 8 {
            if v is UINavigationBar || v is UIToolbar { return true }
            if v is UIWindow { break }
            cur = v.superview
            steps += 1
        }
        return false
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
        lg.isHidden = false
        lg.isUserInteractionEnabled = isEnabled
        lg.selectedIndex = max(0, min(numberOfSegments - 1, selectedSegmentIndex))
        lg.frame = bounds
        bringSubviewToFront(lg)
        for sub in subviews where sub !== lg {
            if sub.tag == 7391499 {
                sub.isHidden = true
            } else {
                sub.alpha = 0.0
                sub.isUserInteractionEnabled = false
            }
        }
    }
}
