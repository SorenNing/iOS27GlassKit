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
        if let leaf = touch.view, let (bar, pill) = LGButtonFlexBehavior.source(for: leaf) {
            lastSourceRectInWindow = pill.convert(pill.bounds, to: window)
            lastTriggerButton = bar
        } else {
            lastTriggerButton = bestButton
        }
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

// Two independently integrated shapes share a timebase and one soft glass field.
// No cloned menu, delayed screenshot, or second overlay window.
private final class LGDropSprings {
    private static let timing = LGTiming(response: 0.35, damping: 0.75)
    let x = LGSpring(0, LGDropSprings.timing), y = LGSpring(0, LGDropSprings.timing)
    let w = LGSpring(0, LGDropSprings.timing), h = LGSpring(0, LGDropSprings.timing)
    let scale = LGSpring(1, LGDropSprings.timing), radius = LGSpring(0, LGDropSprings.timing)
    let kick = LGSpring(0, LGDropSprings.timing)

    func aim(at centre: CGPoint, size: CGSize, factor: CGFloat, corner: CGFloat, timing: LGTiming, jump: Bool = false) {
        func set(_ spring: LGSpring, _ value: CGFloat) {
            if jump { spring.jump(Float(value)) } else { spring.to(Float(value), timing) }
        }
        set(x, centre.x); set(y, centre.y); set(w, size.width); set(h, size.height)
        set(scale, factor); set(radius, corner)
        if jump { kick.jump(0) }
    }

    func advance(_ dt: Float) -> Bool {
        var moving = scale.step(dt, rest: 0.001)
        for channel in [x, y, w, h, radius, kick] {
            if channel.step(dt, rest: 0.1) { moving = true }
        }
        return moving
    }

    var box: CGRect {
        let s = max(0.001, CGFloat(scale.value))
        let width = max(0.01, CGFloat(w.value) * s)
        let height = max(0.01, CGFloat(h.value) * s)
        return CGRect(x: CGFloat(x.value) - width / 2, y: CGFloat(y.value) + s * CGFloat(kick.value) - height / 2,
                      width: width, height: height)
    }
    var corner: CGFloat { min(min(box.width, box.height) / 2, max(0, CGFloat(radius.value * scale.value))) }
}

@MainActor
final class LGMenuMorphAnimator: NSObject {
    private static weak var current: LGMenuMorphAnimator?
    private weak var platterHost: UIView?
    private weak var menuContainer: UIView?
    private weak var contentView: UIView?
    private weak var surface: LGGlassSurface?
    private weak var sourceFace: UIView?
    private weak var sourcePill: UIView?
    private var originalFaceTransform = CGAffineTransform.identity
    private var originalFaceAlpha: CGFloat = 1
    private var originalPillOpacity: Float = 1
    private var originalContentTransform = CGAffineTransform.identity
    private var originalContentAlpha: CGFloat = 1
    private var originalContentMask: CALayer?
    private let clip = CAShapeLayer()
    private let openingTiming = LGTiming(response: 0.35, damping: 0.75)
    private let close = LGTiming(response: 0.49, damping: 0.8)
    private let menu = LGDropSprings(), face = LGDropSprings()
    private let shown = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
    private let faceShown = LGSpring(1, LGTiming(response: 0.35, damping: 0.75))
    private let zoom = LGSpring(1, LGTiming(response: 0.21, damping: 1))
    private let soft = LGSpring(0, LGTiming(response: 0.07, damping: 1))
    private let blur = LGSpring(0, LGTiming(response: 0.21, damping: 1))
    private let blend = LGSpring(0, LGTiming(response: 0.35, damping: 0.85))
    private var origin = CGRect.zero, target = CGRect.zero
    private var corner: CGFloat = 0
    private var link: CADisplayLink?
    private var elapsed: Double = 0, previous: Double = 0
    private var closing = false, captured = false
    private var savedPadding: CGFloat = 0
    private var usingField = false
    private var standIn: UIView? { sourcePill?.window == nil ? nil : sourcePill }
    private(set) var isRunning = false

    init(platterHost: UIView, surface: LGGlassSurface) {
        self.platterHost = platterHost
        self.surface = surface
        super.init()
        clip.fillColor = UIColor.black.cgColor
    }
    deinit { link?.invalidate() }
    private func middle(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
    private var side: CGFloat { min(origin.width, origin.height) }
    private var collapsed: CGFloat { 0.5 * side / max(1, max(target.width, target.height)) }
    private var impulse: Float {
        (target.midY >= origin.midY ? 80.0 : -80.0) * lgClamp(Float((target.height - 60) / 140), 0.5, 1)
    }

    private func positionMenu(collapsing: Bool, jump: Bool) {
        let size = collapsing ? CGSize(width: target.width, height: target.width) : target.size
        menu.aim(at: middle(collapsing ? origin : target), size: size,
                 factor: collapsing ? collapsed : 1, corner: collapsing ? target.width / 2 : target.width,
                 timing: closing ? close : openingTiming, jump: jump)
    }

    private func sourceRect(_ view: UIView, in host: UIView) -> CGRect? {
        guard let win = view.window, let dest = host.window, win.screen === dest.screen,
              win.windowScene === dest.windowScene, let parent = view.superview else { return nil }
        let home = CGRect(x: view.center.x - view.bounds.width / 2, y: view.center.y - view.bounds.height / 2,
                          width: view.bounds.width, height: view.bounds.height)
        let frame = win.convert(parent.convert(home, to: win), to: dest)
        let local = host.convert(frame, from: dest)
        guard !local.isEmpty, local.minX.isFinite, local.minY.isFinite,
              local.width <= 480, local.height <= 140 else { return nil }
        return local
    }

    func playOpen(container: UIView, bounds: CGRect, cornerRadius: CGFloat) {
        guard let host = platterHost, let surface, !bounds.isEmpty, container.window != nil,
              !UIAccessibility.isReduceMotionEnabled, LGSurfaceFilter.menusEnabled() else { return }
        if Self.current !== self {
            if let old = Self.current, old.closing { old.stop(resetTransforms: true) }
            Self.current = self
        }
        if captured && !closing { return }
        menuContainer = container
        target = bounds
        corner = cornerRadius
        if !captured {
            let info = LGTouchAnchorTracker.shared.recentSourceInfo(convertedTo: host)
            origin = info?.rect ?? CGRect(x: bounds.maxX - 40, y: bounds.minY - 4, width: 38, height: 38)
            if let trigger = info?.button, !trigger.isDescendant(of: container), !container.isDescendant(of: trigger),
               let (button, pill) = LGButtonFlexBehavior.source(for: trigger),
               let frame = sourceRect(pill, in: host), frame.intersects(bounds.insetBy(dx: -140, dy: -180)) {
                origin = frame
                sourceFace = button
                sourcePill = pill
                originalFaceAlpha = button.alpha
                originalFaceTransform = button.transform
                originalPillOpacity = pill.layer.opacity
            }
            if !origin.intersects(bounds.insetBy(dx: -200, dy: -240)) {
                origin = CGRect(x: bounds.midX - 20, y: bounds.minY - 20, width: 40, height: 40)
            }
            // Use only the real list's immediate content, never move an entire window.
            contentView = container.subviews.first { $0 is UIScrollView } ?? container.subviews.first {
                $0 !== host && !$0.isHidden && NSStringFromClass(type(of: $0)).contains("ContentView") && !host.isDescendant(of: $0)
            }
            if let content = contentView {
                originalContentTransform = content.transform
                originalContentAlpha = content.alpha
                originalContentMask = content.layer.mask
            }
            savedPadding = surface.paddingPt
            // UIKit inserts an intermediate _UIContextMenuContentView between
            // the liquid platter and the nearest stable list/popup container.
            // The old identity check silently disabled the shared source/menu
            // field on that hierarchy, leaving two unrelated fades instead of
            // the required elastic droplet merge.
            usingField = LGMetalContext.shared != nil && contentView != nil &&
                         host.isDescendant(of: container)
            if usingField {
                let offset = max(max(0, -origin.minX), max(0, origin.maxX - target.maxX))
                let vertical = max(max(0, -origin.minY), max(0, origin.maxY - target.maxY))
                let pad = LGBackboardUIBridge.outsetFor(side: min(bounds.width,bounds.height), isRegular: LUI27Config.shared.glass3DMaterialMode == 0)
                surface.paddingPt = ceil(max(offset, vertical)) + pad + 24
                surface.excludedBar = container
                surface.extraExcludedViews = [sourceFace, sourcePill].compactMap { $0 }
            }
            positionMenu(collapsing: true, jump: true)
            face.aim(at: middle(origin), size: origin.size, factor: 1, corner: side / 2, timing: openingTiming, jump: true)
            shown.jump(0); faceShown.jump(1); zoom.jump(1); blur.jump(0); soft.jump(0); blend.jump(0)
            captured = true
        }
        closing = false
        positionMenu(collapsing: false, jump: false)
        let x = origin.midX + (target.midX - origin.midX) / 4
        let y = origin.midY + (target.midY - origin.midY) / 4
        face.aim(at: CGPoint(x: x, y: y), size: CGSize(width: side, height: side), factor: 0.25, corner: side / 2, timing: openingTiming)
        face.w.to(Float(side), LGTiming(response: 0.21, damping: 1))
        face.h.to(Float(side), LGTiming(response: 0.21, damping: 1))
        face.kick.to(0, openingTiming)
        drive()
    }

    func playClose(container: UIView?) {
        guard captured, !closing, let host = platterHost, host.window != nil,
              !UIAccessibility.isReduceMotionEnabled else {
            if !closing { stop(resetTransforms: true) }; return
        }
        closing = true
        if let pill = standIn, let updated = sourceRect(pill, in: host) { origin = updated }
        if let surface, usingField {
            surface.extraExcludedViews = [sourceFace, sourcePill].compactMap { $0 }
            surface.paddingPt = max(surface.paddingPt, max(max(0, -origin.minY), max(0, origin.maxY - target.maxY)) + 73)
        }
        positionMenu(collapsing: true, jump: false)
        face.aim(at: middle(origin), size: origin.size, factor: 1, corner: side / 2, timing: close)
        face.kick.to(-impulse / 2, close)
        drive()
    }

    private func drive() {
        let timing = closing ? close : openingTiming
        elapsed = 0; previous = 0
        shown.to(closing ? 0 : 1, timing)
        faceShown.to(closing ? 1 : 0, timing)
        blend.to(closing ? 1 : 0)
        soft.to(20 * lgClamp(Float(target.height / 64)), LGTiming(response: 0.07, damping: 1))
        blur.to(4, LGTiming(response: 0.21, damping: 1))
        zoom.to(lgMix(1.65, 1.2, lgClamp(Float((target.height - 215) / 305))), LGTiming(response: 0.21, damping: 1))
        menu.kick.to(impulse, LGTiming(response: 0.14, damping: 1))
        isRunning = true
        draw()
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    @objc private func tick(_ l: CADisplayLink) {
        guard platterHost?.window != nil, menuContainer?.window != nil, LGSurfaceFilter.menusEnabled(),
              !UIAccessibility.isReduceMotionEnabled else { stop(resetTransforms: true); return }
        let minimumStep = 1.0 / 240.0
        let dtValue: Double
        if previous > 0 {
            let frameDelta = l.timestamp - previous
            dtValue = min(0.05, max(minimumStep, frameDelta))
        } else {
            let targetDelta = l.targetTimestamp - l.timestamp
            dtValue = max(minimumStep, targetDelta)
        }
        let dt = Float(dtValue)
        previous = l.timestamp
        let before = elapsed
        elapsed += Double(dt)
        func crossed(_ mark: Double) -> Bool { before < mark && elapsed >= mark }
        var moving = menu.advance(dt)
        if face.advance(dt) { moving = true }
        for spring in [shown, faceShown, soft, blur, zoom, blend] {
            if spring.step(dt) { moving = true }
        }
        if crossed(0.070) {
            menu.kick.to(0, closing ? close : openingTiming)
            if !closing { menu.radius.to(Float(corner), openingTiming) }
        }
        if crossed(closing ? 0.070 : 0.084) {
            blur.to(0, LGTiming(response: 0.315, damping: 0.8))
            zoom.to(1, LGTiming(response: 0.315, damping: 0.8))
        }
        if crossed(closing ? 0.070 : 0.210) { soft.to(0, LGTiming(response: 0.42, damping: 1)) }
        if closing && crossed(0.105) { face.kick.to(0, close) }
        draw()
        if !moving && elapsed > 0.22 {
            if closing { stop(resetTransforms: true) } else { settle() }
        }
    }

    private func draw() {
        guard let surface, let container = menuContainer else { return }
        let box = menu.box
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tx = box.midX - target.midX, ty = box.midY - target.midY
        let transform = CGAffineTransform(translationX: tx, y: ty)
        if usingField {
            surface.morphSides = SIMD3<Float>(Float(min(target.width, target.height)), Float(side), standIn == nil ? 0 : lgClamp(blend.value))
            surface.softEdgePt = max(0, soft.value)
            surface.mergeSmoothing = 0
            surface.mergeShapes = [(box, menu.corner)]
        }
        if let pill = standIn, let button = sourceFace {
            let buttonScale = CGFloat(max(0.001, face.scale.value))
            let fx = face.box.midX - origin.midX, fy = face.box.midY - origin.midY
            let flex = pill.transform
            let sx = max(0.01, hypot(flex.a, flex.b)), sy = max(0.01, hypot(flex.c, flex.d))
            let translation = CGAffineTransform(translationX: fx + flex.tx, y: fy + flex.ty)
            button.transform = originalFaceTransform.concatenating(translation.scaledBy(x: buttonScale * sx, y: buttonScale * sy))
            button.alpha = originalFaceAlpha * CGFloat(lgClamp(faceShown.value))
            LGSurfaceFilter.blur(CGFloat(4 * (1 - lgClamp(faceShown.value))) / buttonScale, on: button.layer)
            if usingField {
                let r = face.box
                let drop = CGRect(x: r.midX + flex.tx - r.width * sx / 2, y: r.midY + flex.ty - r.height * sy / 2,
                                  width: r.width * sx, height: r.height * sy)
                surface.mergeShapes.append((drop, face.corner * min(sx, sy)))
                // Keep measuring the source during its own press/release spring.
                pill.layer.opacity = 0
            } else {
                pill.layer.opacity = originalPillOpacity * lgClamp(faceShown.value)
            }
        }
        if usingField {
            if let list = contentView {
                let magnitude = CGFloat(max(0.001, menu.scale.value * zoom.value))
                let y = box.midY - box.height * CGFloat(zoom.value) / 2 + target.height * magnitude / 2 - target.midY
                let move = CGAffineTransform(translationX: tx, y: y)
                list.transform = originalContentTransform.concatenating(move.scaledBy(x: magnitude, y: magnitude))
                list.alpha = originalContentAlpha * CGFloat(lgClamp(shown.value))
                let local = list.convert(box, from: container)
                if originalContentMask == nil {
                    clip.frame = list.bounds
                    let cut = local.offsetBy(dx: -list.bounds.minX, dy: -list.bounds.minY)
                    clip.path = UIBezierPath(roundedRect: cut, cornerRadius: menu.corner / magnitude).cgPath
                    if list.layer.mask !== clip { list.layer.mask = clip }
                }
                let amount = blur.value + 4 * max(0, 1 - shown.value)
                LGSurfaceFilter.blur(CGFloat(amount) / magnitude, on: list.layer)
            }
            surface.renderFrame(forceCapture: true)
            if !surface.lastLocalPassSucceeded {
                // Large menus or an unavailable drawable must not leave a bare list.
                // Recover the real/native surface without holding a stale snapshot.
                if let list = contentView {
                    list.transform = originalContentTransform
                    list.alpha = originalContentAlpha
                    if list.layer.mask === clip { list.layer.mask = originalContentMask }
                    LGSurfaceFilter.blur(0, on: list.layer)
                }
                surface.mergeShapes = []; surface.morphSides = nil; surface.softEdgePt = 0
                surface.extraExcludedViews = []; surface.paddingPt = savedPadding
                usingField = false
            }
        }
        if !usingField {
            container.transform = transform.scaledBy(x: box.width / target.width, y: box.height / target.height)
            surface.cornerRadiusValue = menu.corner / max(0.01, CGFloat(menu.scale.value))
            surface.renderFrame(forceCapture: false)
        }
    }

    private func settle() {
        link?.invalidate(); link = nil; isRunning = false
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if !usingField { menuContainer?.transform = .identity }
        if let list = contentView {
            list.transform = originalContentTransform
            list.alpha = originalContentAlpha
            if list.layer.mask === clip { list.layer.mask = originalContentMask }
            LGSurfaceFilter.blur(0, on: list.layer)
        }
        if let surface {
            surface.mergeShapes = []; surface.softEdgePt = 0; surface.morphSides = nil
            surface.extraExcludedViews = []; surface.paddingPt = savedPadding
            surface.cornerRadiusValue = corner
            if surface.window != nil { surface.renderFrame(forceCapture: true) }
        }
        CATransaction.commit()
    }

    func stop(resetTransforms: Bool = true) {
        guard captured else { return }
        settle()
        if let button = sourceFace {
            LGSurfaceFilter.blur(0, on: button.layer)
            button.transform = originalFaceTransform
            button.alpha = originalFaceAlpha
        }
        sourcePill?.layer.opacity = originalPillOpacity
        sourceFace = nil; sourcePill = nil; contentView = nil; menuContainer = nil
        if Self.current === self { Self.current = nil }
        captured = false; closing = false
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

    @objc var transparencyPct: CGFloat = 0 {
        didSet { surface.alpha = max(0, min(1, 1 - transparencyPct / 100)) }
    }

    @objc(applyGlow:shade:shadow:)
    func applyGlow(_ glow: CGFloat, shade: CGFloat, shadow: CGFloat) {
        let gains = SIMD3<Float>(Float(glow), Float(shade), Float(shadow))
        if surface.opticalGains == gains { return }
        surface.opticalGains = gains
        surface.paddingPt = gains == SIMD3<Float>(repeating: 1) ? 20 : 49
        surface.autoLiveBackdrop = gains != SIMD3<Float>(repeating: 1)
        surface.invalidateBackdrop()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false

        surface.featureModule = .popupGlass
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

@objc(LGControlsBootstrap)
final class LGControlsBootstrap: NSObject {
    private static var didInstall = false
    fileprivate static var lastScrollWakeTime: CFTimeInterval = 0

    @objc static func installIfEligible() {
        guard !didInstall else { return }
        didInstall = true

        _ = LUI27Config.shared
        lgInstallControlStateHooks()
        lgSwizzle(UINavigationBar.self, #selector(UINavigationBar.layoutSubviews), #selector(UINavigationBar.i27lg_topLayout))

        // O(1) touch anchor tracker for 1:1 morph.ts menu open/close origin
        lgSwizzle(UIWindow.self, #selector(UIWindow.sendEvent(_:)), #selector(UIWindow.i27lg_sendEvent(_:)))
        lgSwizzle(UIScrollView.self, #selector(setter: UIScrollView.contentOffset), #selector(UIScrollView.i27lg_setContentOffset(_:)))
        lgSwizzle(UIViewController.self, #selector(UIViewController.viewDidAppear(_:)), #selector(UIViewController.i27lg_viewDidAppear(_:)))

        // Exact UIKit context menu presentation & dismissal hooks (directly replace stock stiff animations with morph.ts!)
        if let ctxUICls = NSClassFromString("_UIContextMenuUIController") {
            let presSel = NSSelectorFromString("presentationTransitionWillBegin")
            if let method = class_getInstanceMethod(ctxUICls, presSel) {
                let origIMP = method_getImplementation(method)
                typealias OrigFn = @convention(c) (AnyObject, Selector) -> Void
                let orig = unsafeBitCast(origIMP, to: OrigFn.self)
                let block: @convention(block) (AnyObject) -> Void = { obj in
                    orig(obj, presSel)
                    if Thread.isMainThread {
                        Self.triggerContextMenuOpenMorph(controller: obj)
                    }
                }
                class_replaceMethod(ctxUICls, presSel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
            }
            let sel = NSSelectorFromString("dismissalTransitionWillBegin")
            if let method = class_getInstanceMethod(ctxUICls, sel) {
                let origIMP = method_getImplementation(method)
                typealias OrigFn = @convention(c) (AnyObject, Selector) -> Void
                let orig = unsafeBitCast(origIMP, to: OrigFn.self)
                let block: @convention(block) (AnyObject) -> Void = { obj in
                    orig(obj, sel)
                    if Thread.isMainThread {
                        Self.triggerContextMenuCloseMorph(controller: obj)
                    }
                }
                class_replaceMethod(ctxUICls, sel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
            }
        }

        // Single hit target for UISwitch
        lgSwizzle(UISwitch.self, #selector(UISwitch.layoutSubviews), #selector(UISwitch.i27lg_layoutSubviews))
        lgSwizzle(UISwitch.self, #selector(UISwitch.didMoveToWindow), #selector(UISwitch.i27lg_didMoveToWindow))
        lgSwizzle(UISwitch.self, #selector(UISwitch.setOn(_:animated:)), #selector(UISwitch.i27lg_setOn(_:animated:)))
        lgSwizzle(UISwitch.self, #selector(UISwitch.hitTest(_:with:)), #selector(UISwitch.i27lg_hitTest(_:with:)))

        // Single hit target for UISlider
        lgSwizzle(UISlider.self, #selector(UISlider.layoutSubviews), #selector(UISlider.i27lg_layoutSubviews))
        lgSwizzle(UISlider.self, #selector(UISlider.didMoveToWindow), #selector(UISlider.i27lg_didMoveToWindow))
        lgSwizzle(UISlider.self, #selector(UISlider.setValue(_:animated:)), #selector(UISlider.i27lg_setValue(_:animated:)))
        lgSwizzle(UISlider.self, #selector(UISlider.hitTest(_:with:)), #selector(UISlider.i27lg_hitTest(_:with:)))

        // Direct replacement + self-unclipping for UISegmentedControl
        lgSwizzle(UISegmentedControl.self, #selector(UISegmentedControl.layoutSubviews), #selector(UISegmentedControl.i27lg_layoutSubviews))
        lgSwizzle(UISegmentedControl.self, #selector(UISegmentedControl.didMoveToWindow), #selector(UISegmentedControl.i27lg_didMoveToWindow))
        lgSwizzle(UISegmentedControl.self, NSSelectorFromString("setSelectedSegmentIndex:"), #selector(UISegmentedControl.i27lg_setSelectedSegmentIndex(_:)))
    }

    private static func triggerContextMenuOpenMorph(controller: AnyObject) {
        let menuSel = NSSelectorFromString("menuView")
        guard controller.responds(to: menuSel),
              let menuView = controller.perform(menuSel)?.takeUnretainedValue() as? UIView else {
            return
        }
        guard LGSurfaceFilter.menusEnabled() else { return }
        Task { @MainActor [weak menuView] in
            guard let view = menuView, LGSurfaceFilter.menusEnabled() else { return }
            var stack = [view]
            while let v = stack.popLast() {
                if let glass = v as? L3GlassPlatterView {
                    glass.presentMorph(in: view)
                    return
                }
                stack.append(contentsOf: v.subviews)
            }
            // No eligible platter: do not remove UIKit's native animations.
        }
    }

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

private extension UINavigationBar {
    @objc dynamic func i27lg_topLayout() {
        i27lg_topLayout()
        if LUI27Config.shared.topProgressiveBlurEnabled { LGProgressiveBlurView.syncNavigation(self) }
    }
}

private extension UIWindow {
    @objc dynamic func i27lg_sendEvent(_ event: UIEvent) {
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
    @objc dynamic func i27lg_viewDidAppear(_ animated: Bool) {
        i27lg_viewDidAppear(animated)
        LGColorPadLoupe.attachIfColorPicker(self)
        if LGGlassSurface.hasAutoLiveSurfaces, let win = viewIfLoaded?.window {
            LGWindowBackdropPool.shared.invalidate(window: win)
            LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.60)
        }
    }
}

private extension UIScrollView {
    @objc dynamic func i27lg_setContentOffset(_ offset: CGPoint) {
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

@MainActor
private func lgUnclipControlAndSafeAncestors(_ control: UIView, owner: LGInputControl) {
    var views = [control]
    var cur = control.superview
    for _ in 0..<3 {
        guard let sv = cur, !(sv is UIWindow), !(sv is UIScrollView) else { break }
        let cname = NSStringFromClass(type(of: sv))
        if cname.contains("Adaptor") || cname.contains("TitleControl") || cname.contains("TitleView")
            || cname.contains("CellContentView") || cname.contains("PSTableCell")
            || sv is UITableViewCell || sv is UIStackView {
            views.append(sv)
        }
        cur = sv.superview
    }
    owner.updateClipping(views)
}

// Multiple controls can share a clipping wrapper. Only the last release restores it.
@MainActor
private final class LGClipState: NSObject {
    static let leases = NSMapTable<UIView, LGClipState>.weakToStrongObjects()
    let owners = NSHashTable<LGInputControl>.weakObjects()
    var clipped = false
    var masked = false
}

@MainActor
private let lgControlHosts = NSHashTable<UIControl>.weakObjects()

@MainActor
private func lgRegisterControl(_ host: UIControl) {
    if host.window != nil { lgControlHosts.add(host) }
    else { lgControlHosts.remove(host) }
}

// Includes native-only controls, so enabling a feature on a static screen works too.
@MainActor
func lgRefreshMountedControls() {
    for host in lgControlHosts.allObjects {
        if let control = host as? UISwitch { control.i27lg_syncSwitch() }
        else if let control = host as? UISlider { control.i27lg_syncSlider() }
        else if let control = host as? UISegmentedControl { control.i27lg_syncSegmented() }
    }
}

// One hit target for switches/sliders. Segments remain fully native, including
// per-segment UIActions, momentary reset, accessibility and original hit testing.
@MainActor
class LGInputControl: UIControl {
    private let stockMasks = NSMapTable<UIView, CALayer>.weakToStrongObjects()
    private let replacedMasks = NSMapTable<UIView, CALayer>.weakToStrongObjects()
    private let wrappers = NSHashTable<UIView>.weakObjects()
    private var activeInput = false
    private var wasInside = false
    private var changingMount = false
    private(set) weak var controlHost: UIControl?

    fileprivate func updateClipping(_ views: [UIView]) {
        let leases = LGClipState.leases
        for view in wrappers.allObjects where !views.contains(where: { $0 === view }) {
            wrappers.remove(view)
            guard let state = leases.object(forKey: view) else { continue }
            state.owners.remove(self)
            if state.owners.allObjects.isEmpty {
                if state.clipped { view.clipsToBounds = true }
                if state.masked { view.layer.masksToBounds = true }
                leases.removeObject(forKey: view)
            }
        }
        for view in views {
            let state = leases.object(forKey: view) ?? LGClipState()
            if !wrappers.contains(view) {
                wrappers.add(view)
                state.owners.add(self)
                leases.setObject(state, forKey: view)
            }
            state.clipped = state.clipped || view.clipsToBounds
            state.masked = state.masked || view.layer.masksToBounds
            if view.clipsToBounds { view.clipsToBounds = false }
            if view.layer.masksToBounds { view.layer.masksToBounds = false }
        }
    }

    // A transparent layer mask hides only the artwork, not the UIKit views
    // backing native hit tests or VoiceOver. Never change host gesture settings.
    private func updateStock(in host: UIControl?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tracked = stockMasks.keyEnumerator().allObjects.compactMap { $0 as? UIView }
        for view in tracked where host == nil || view.superview !== host {
            if view.layer.mask === stockMasks.object(forKey: view) {
                view.layer.mask = replacedMasks.object(forKey: view)
            }
            replacedMasks.removeObject(forKey: view)
            stockMasks.removeObject(forKey: view)
        }
        guard let host else { return }
        for view in host.subviews where view !== self {
            if let mask = stockMasks.object(forKey: view), view.layer.mask === mask { continue }
            if let original = view.layer.mask { replacedMasks.setObject(original, forKey: view) }
            else { replacedMasks.removeObject(forKey: view) }
            let mask = CALayer()
            mask.backgroundColor = UIColor.clear.cgColor
            mask.frame = view.bounds
            stockMasks.setObject(mask, forKey: view)
            view.layer.mask = mask
        }
    }

    func mount(in host: UIControl) {
        guard !changingMount else { return }
        changingMount = true
        defer { changingMount = false }
        controlHost = host
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        isUserInteractionEnabled = !(host is UISegmentedControl) && host.isEnabled
        isEnabled = host.isEnabled
        alpha = host.isEnabled ? 1 : 0.45
        if !host.isEnabled { cancelInput() }
        isHidden = false
        if frame != host.bounds { frame = host.bounds }
        if superview !== host { host.addSubview(self) }
        if host.subviews.last !== self { host.bringSubviewToFront(self) }
        lgUnclipControlAndSafeAncestors(host, owner: self)
        updateStock(in: host)
    }

    func unmount(from host: UIControl) {
        guard controlHost === host, !changingMount else { return }
        changingMount = true
        defer { changingMount = false }
        cancelInput()
        controlHost = nil
        isHidden = true
        isUserInteractionEnabled = false
        updateStock(in: nil)
        updateClipping([])
        removeFromSuperview()
    }

    // Let UIControl manage tracking and scroll cancellation. A child control's
    // targets aren't the host's: forward each touch phase exactly once, with
    // the actual host as sender, without also calling its touches* methods.
    func startInput(at point: CGPoint) -> Bool { false }
    func moveInput(to point: CGPoint) {}
    func sampleRelease(at point: CGPoint) { moveInput(to: point) }
    func finishInput(cancelled: Bool) {}

    private var canTrackHost: Bool {
        guard let host = controlHost, host === superview, host.window != nil,
              host.isEnabled, host.isUserInteractionEnabled, !host.isHidden, host.alpha > 0.01,
              isUserInteractionEnabled, isEnabled, !isHidden else { return false }
        return host is UISwitch ? LUI27Config.shared.switchEnabled : LUI27Config.shared.sliderEnabled
    }

    private func cancelInput() {
        guard activeInput else { return }
        activeInput = false
        let host = controlHost
        finishInput(cancelled: true)
        host?.sendActions(for: .touchCancel)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard !activeInput, canTrackHost, startInput(at: touch.location(in: self)) else { return false }
        activeInput = true
        wasInside = true
        controlHost?.sendActions(for: .touchDown)
        if touch.tapCount > 1 && activeInput { controlHost?.sendActions(for: .touchDownRepeat) }
        if !canTrackHost { cancelInput() }
        return activeInput
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard activeInput, canTrackHost else { cancelInput(); return false }
        let location = touch.location(in: self)
        moveInput(to: location)
        guard activeInput, canTrackHost else { cancelInput(); return false }
        let inside = point(inside: location, with: event)
        if inside != wasInside {
            wasInside = inside
            controlHost?.sendActions(for: inside ? .touchDragEnter : .touchDragExit)
        }
        guard activeInput, canTrackHost else { cancelInput(); return false }
        controlHost?.sendActions(for: inside ? .touchDragInside : .touchDragOutside)
        return activeInput
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        guard activeInput, canTrackHost, let touch, let host = controlHost else { cancelInput(); return }
        let location = touch.location(in: self)
        let inside = point(inside: location, with: event)
        activeInput = false
        sampleRelease(at: location)
        finishInput(cancelled: false)
        host.sendActions(for: inside ? .touchUpInside : .touchUpOutside)
    }

    override func cancelTracking(with event: UIEvent?) { cancelInput() }
}

// Called once alongside the existing control swizzles. Keep setter hooks local
// to the three classes; do not intercept unrelated UIControl instances.
private func lgInstallControlStateHooks() {
    lgSwizzle(UISwitch.self, #selector(setter: UISwitch.isEnabled), #selector(UISwitch.i27lg_setEnabled(_:)))
    lgSwizzle(UISlider.self, #selector(setter: UISlider.isEnabled), #selector(UISlider.i27lg_setEnabled(_:)))
    lgSwizzle(UISegmentedControl.self, #selector(setter: UISegmentedControl.isEnabled), #selector(UISegmentedControl.i27lg_setEnabled(_:)))
    lgSwizzle(UISwitch.self, #selector(setter: UISwitch.isOn), #selector(UISwitch.i27lg_setOnFlag(_:)))
    // Xcode 26.6 also resolves UISlider.value to NSObject.value(forKey:).
    // The single-float property setter is distinct from setValue:animated:.
    lgSwizzle(UISlider.self, NSSelectorFromString("setValue:"), #selector(UISlider.i27lg_setRawValue(_:)))
    lgSwizzle(UISegmentedControl.self, #selector(UISegmentedControl.setEnabled(_:forSegmentAt:)), #selector(UISegmentedControl.i27lg_setSegmentEnabled(_:forSegmentAt:)))
}

private extension UISwitch {
    @objc dynamic func i27lg_didMoveToWindow() {
        i27lg_didMoveToWindow()
        lgRegisterControl(self)
        i27lg_syncSwitch()
    }

    @objc dynamic func i27lg_layoutSubviews() {
        i27lg_layoutSubviews()
        i27lg_syncSwitch()
    }

    var i27lg_switch: LGSwitch? {
        objc_getAssociatedObject(self, &LGControlAssoc.switchKey) as? LGSwitch
    }

    @objc dynamic func i27lg_setEnabled(_ enabled: Bool) {
        i27lg_setEnabled(enabled)
        if i27lg_switch != nil { i27lg_syncSwitch() }
    }

    @objc dynamic func i27lg_setOnFlag(_ on: Bool) {
        i27lg_setOnFlag(on)
        i27lg_switch?.setOn(isOn, animated: false)
    }

    @objc dynamic func i27lg_setOn(_ on: Bool, animated: Bool) {
        i27lg_setOn(on, animated: animated)
        i27lg_switch?.setOn(isOn, animated: animated)
    }

    @objc dynamic func i27lg_hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let lg = i27lg_switch, lg.superview === self, !lg.isHidden else { return i27lg_hitTest(point, with: event) }
        guard LUI27Config.shared.switchEnabled else {
            i27lg_syncSwitch()
            return i27lg_hitTest(point, with: event)
        }
        guard isEnabled, isUserInteractionEnabled, !isHidden, alpha > 0.01,
              self.point(inside: point, with: event) || lg.visibleTrack.contains(convert(point, to: lg)) else { return nil }
        if !lg.isEnabled { i27lg_syncSwitch() }
        return lg
    }

    func i27lg_syncSwitch() {
        guard LUI27Config.shared.switchEnabled, window != nil, !bounds.isEmpty else {
            if let existing = i27lg_switch {
                existing.unmount(from: self)
                objc_setAssociatedObject(self, &LGControlAssoc.switchKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
            return
        }
        let lg: LGSwitch
        if let existing = i27lg_switch {
            lg = existing
        } else {
            lg = LGSwitch(frame: bounds)
            lg.onValueChanged = { [weak self] newOn in
                guard let self, self.isEnabled, self.isOn != newOn else { return }
                self.setOn(newOn, animated: false)
                if self.isOn == newOn { self.sendActions(for: .valueChanged) }
            }
            objc_setAssociatedObject(self, &LGControlAssoc.switchKey, lg, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        lg.mount(in: self)
        lg.onTintColor = onTintColor ?? .systemGreen
        lg.setOn(isOn, animated: false)
    }
}

private extension UISlider {
    @objc dynamic func i27lg_didMoveToWindow() {
        i27lg_didMoveToWindow()
        lgRegisterControl(self)
        i27lg_syncSlider()
    }

    @objc dynamic func i27lg_layoutSubviews() {
        i27lg_layoutSubviews()
        i27lg_syncSlider()
    }

    var i27lg_slider: LGSlider? {
        objc_getAssociatedObject(self, &LGControlAssoc.sliderKey) as? LGSlider
    }

    @objc dynamic func i27lg_setEnabled(_ enabled: Bool) {
        i27lg_setEnabled(enabled)
        if i27lg_slider != nil { i27lg_syncSlider() }
    }

    @objc dynamic func i27lg_setRawValue(_ val: Float) {
        i27lg_setRawValue(val)
        i27lg_slider?.syncValue(from: self, animated: false)
    }

    @objc dynamic func i27lg_setValue(_ val: Float, animated: Bool) {
        i27lg_setValue(val, animated: animated)
        i27lg_slider?.syncValue(from: self, animated: animated)
    }

    @objc dynamic func i27lg_hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let lg = i27lg_slider, lg.superview === self, !lg.isHidden else { return i27lg_hitTest(point, with: event) }
        guard LUI27Config.shared.sliderEnabled else {
            i27lg_syncSlider()
            return i27lg_hitTest(point, with: event)
        }
        guard isEnabled, isUserInteractionEnabled, !isHidden, alpha > 0.01,
              self.point(inside: point, with: event) else { return nil }
        if !lg.isEnabled { i27lg_syncSlider() }
        return lg
    }

    func i27lg_syncSlider() {
        guard LUI27Config.shared.sliderEnabled, window != nil, !bounds.isEmpty else {
            if let existing = i27lg_slider {
                existing.unmount(from: self)
                objc_setAssociatedObject(self, &LGControlAssoc.sliderKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
            return
        }
        let lg: LGSlider
        if let existing = i27lg_slider {
            lg = existing
        } else {
            lg = LGSlider(frame: bounds)
            objc_setAssociatedObject(self, &LGControlAssoc.sliderKey, lg, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        lg.mount(in: self)
        lg.tintColorOverride = minimumTrackTintColor ?? tintColor ?? .systemBlue
        lg.syncValue(from: self, animated: false)
    }
}

private extension UISegmentedControl {
    var i27lg_segments: LGSegmentedControl? {
        objc_getAssociatedObject(self, &LGControlAssoc.segKey) as? LGSegmentedControl
    }

    @objc dynamic func i27lg_didMoveToWindow() {
        i27lg_didMoveToWindow()
        lgRegisterControl(self)
        i27lg_syncSegmented()
    }

    @objc dynamic func i27lg_layoutSubviews() {
        i27lg_layoutSubviews()
        i27lg_syncSegmented()
    }

    @objc dynamic func i27lg_setEnabled(_ enabled: Bool) {
        i27lg_setEnabled(enabled)
        if i27lg_segments != nil { i27lg_syncSegmented() }
    }

    @objc dynamic func i27lg_setSegmentEnabled(_ flag: Bool, forSegmentAt index: Int) {
        i27lg_setSegmentEnabled(flag, forSegmentAt: index)
        i27lg_segments?.syncSegments(from: self)
    }

    @objc dynamic func i27lg_setSelectedSegmentIndex(_ idx: Int) {
        i27lg_setSelectedSegmentIndex(idx)
        i27lg_segments?.syncSelection(from: self)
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
            if let existing = i27lg_segments {
                removeTarget(existing, action: nil, for: .allEvents)
                existing.unmount(from: self)
                objc_setAssociatedObject(self, &LGControlAssoc.segKey, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            }
            return
        }
        let lg: LGSegmentedControl
        if let existing = i27lg_segments {
            lg = existing
        } else {
            lg = LGSegmentedControl(frame: bounds)
            objc_setAssociatedObject(self, &LGControlAssoc.segKey, lg, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            addTarget(lg, action: #selector(LGSegmentedControl.observePress(_:event:)), for: .touchDown)
            addTarget(lg, action: #selector(LGSegmentedControl.observeDrag(_:event:)), for: [.touchDragInside, .touchDragOutside])
            addTarget(lg, action: #selector(LGSegmentedControl.observeEnd(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
            addTarget(lg, action: #selector(LGSegmentedControl.observeSelection(_:)), for: .valueChanged)
        }
        lg.mount(in: self)
        lg.floatsOnGlass = i27lg_isInsideChromeBar()
        lg.syncSegments(from: self)
    }
}

// MARK: - <GlassHighlight> Sliding Elastic Highlight for 3D / "..." Context Menus

@MainActor
final class LGMenuHighlightTracker: NSObject, UIGestureRecognizerDelegate {
    private static var assocKey: UInt8 = 0
    private weak var hostView: UIView?
    private let highlightPill = UIView(frame: .zero)
    private let ySpring = LGSpring(0, LGTiming(response: 0.22, damping: 0.85))
    private let hSpring = LGSpring(44, LGTiming(response: 0.22, damping: 0.85))
    private let alphaSpring = LGSpring(0, LGTiming(response: 0.16, damping: 1.0))
    private var displayLink: CADisplayLink?
    private var lastTS: CFTimeInterval = 0

    static func attach(to menuView: UIView) {
        if objc_getAssociatedObject(menuView, &assocKey) != nil { return }
        let tracker = LGMenuHighlightTracker(host: menuView)
        objc_setAssociatedObject(menuView, &assocKey, tracker, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    init(host: UIView) {
        self.hostView = host
        super.init()
        highlightPill.isUserInteractionEnabled = false
        highlightPill.layer.cornerCurve = .continuous
        highlightPill.layer.cornerRadius = 11.0
        highlightPill.alpha = 0.0
        let dark = host.traitCollection.userInterfaceStyle == .dark
        highlightPill.backgroundColor = dark
            ? UIColor(white: 1.0, alpha: 0.14)
            : UIColor(white: 0.0, alpha: 0.075)
        host.insertSubview(highlightPill, at: 0)

        let pan = UILongPressGestureRecognizer(target: self, action: #selector(handleTouch(_:)))
        pan.minimumPressDuration = 0.0
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delegate = self
        host.addGestureRecognizer(pan)
    }

    deinit {
        displayLink?.invalidate()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    @objc private func handleTouch(_ gr: UILongPressGestureRecognizer) {
        guard let host = hostView, LGSurfaceFilter.menusEnabled() else { return }
        let pt = gr.location(in: host)
        switch gr.state {
        case .began, .changed:
            if let cellFrame = findCellFrame(in: host, at: pt) {
                let inset = cellFrame.insetBy(dx: 6, dy: 2)
                if alphaSpring.value < 0.05 {
                    ySpring.jump(Float(inset.minY))
                    hSpring.jump(Float(inset.height))
                } else {
                    ySpring.to(Float(inset.minY), LGTiming(response: 0.22, damping: 0.85))
                    hSpring.to(Float(inset.height), LGTiming(response: 0.22, damping: 0.85))
                }
                highlightPill.frame = CGRect(x: inset.minX, y: CGFloat(ySpring.value), width: inset.width, height: CGFloat(hSpring.value))
                alphaSpring.to(1.0, LGTiming(response: 0.14, damping: 1.0))
                startLink()
            }
        default:
            alphaSpring.to(0.0, LGTiming(response: 0.18, damping: 1.0))
            startLink()
        }
    }

    private func findCellFrame(in host: UIView, at pt: CGPoint) -> CGRect? {
        var stack: [UIView] = [host]
        while let v = stack.popLast() {
            if let cv = v as? UICollectionView {
                let localPt = cv.convert(pt, from: host)
                if let ip = cv.indexPathForItem(at: localPt), let cell = cv.cellForItem(at: ip) {
                    return host.convert(cell.bounds, from: cell)
                }
            }
            for sub in v.subviews { stack.append(sub) }
        }
        return nil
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
        guard hostView?.window != nil else { displayLink?.invalidate(); displayLink = nil; return }
        let dt = lastTS > 0 ? Float(min(0.05, max(1.0 / 240.0, link.timestamp - lastTS))) : (1.0 / 60.0)
        lastTS = link.timestamp
        let m1 = ySpring.step(dt, rest: 0.1)
        let m2 = hSpring.step(dt, rest: 0.1)
        let m3 = alphaSpring.step(dt, rest: 0.01)
        var f = highlightPill.frame
        f.origin.y = CGFloat(ySpring.value)
        f.size.height = max(16, CGFloat(hSpring.value))
        highlightPill.frame = f
        highlightPill.alpha = CGFloat(lgClamp(alphaSpring.value))
        if !m1 && !m2 && !m3 {
            displayLink?.invalidate(); displayLink = nil
        }
    }
}

// MARK: - <GlassPad> Liquid Water-Droplet Loupe for UIColorPickerViewController

@MainActor
final class LGColorPadLoupe: NSObject, UIGestureRecognizerDelegate {
    private static var assocKey: UInt8 = 0
    private weak var hostView: UIView?
    private let loupeSurface = LGGlassSurface(frame: .zero)
    private let liftSpring = LGSpring(0, LGTiming(response: 0.22, damping: 0.85))
    private var displayLink: CADisplayLink?
    private var lastTS: CFTimeInterval = 0
    private var activePoint: CGPoint = .zero
    private static let mounted = NSHashTable<LGColorPadLoupe>.weakObjects()
    static func dismissAll() {
        for item in mounted.allObjects {
            item.liftSpring.jump(0)
            item.loupeSurface.isHidden = true
            item.displayLink?.invalidate(); item.displayLink = nil
        }
    }

    static func attachIfColorPicker(_ vc: UIViewController) {
        guard #available(iOS 14.0, *), vc is UIColorPickerViewController, let v = vc.view else { return }
        if objc_getAssociatedObject(v, &assocKey) != nil { return }
        let loupe = LGColorPadLoupe(host: v)
        mounted.add(loupe)
        objc_setAssociatedObject(v, &assocKey, loupe, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    init(host: UIView) {
        self.hostView = host
        super.init()
        loupeSurface.featureModule = .controls
        loupeSurface.isLens = true
        loupeSurface.liftedMaterial = .knob
        loupeSurface.cornerRadiusValue = -1
        loupeSurface.isUserInteractionEnabled = false
        loupeSurface.isHidden = true
        host.addSubview(loupeSurface)

        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        lp.minimumPressDuration = 0.05
        lp.cancelsTouchesInView = false
        lp.delaysTouchesBegan = false
        lp.delegate = self
        host.addGestureRecognizer(lp)
    }

    deinit {
        displayLink?.invalidate()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    @objc private func handleDrag(_ gr: UILongPressGestureRecognizer) {
        guard let host = hostView else { return }
        guard LUI27Config.shared.loupeEnabled else { return }
        let pt = gr.location(in: host)
        // Only show loupe in the main color pad / spectrum area (middle 65% of the sheet)
        let inPadBand = pt.y > 90.0 && pt.y < host.bounds.height - 90.0
        switch gr.state {
        case .began, .changed:
            if inPadBand && host.bounds.contains(pt) && LUI27Config.shared.loupeEnabled {
                activePoint = pt
                host.bringSubviewToFront(loupeSurface)
                liftSpring.to(1.0, LGTiming(response: 0.20, damping: 0.85))
                startLink()
            } else if liftSpring.target > 0 {
                liftSpring.to(0, LGTiming(response: 0.24, damping: 1))
                startLink()
            }
        default:
            liftSpring.to(0.0, LGTiming(response: 0.24, damping: 1.0))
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
        guard hostView?.window != nil else { displayLink?.invalidate(); displayLink = nil; return }
        let dt = lastTS > 0 ? Float(min(0.05, max(1.0 / 240.0, link.timestamp - lastTS))) : (1.0 / 60.0)
        lastTS = link.timestamp
        let moving = liftSpring.step(dt, rest: 0.005)
        let lift = lgClamp(liftSpring.value)
        if lift > 0.005 {
            let diam = CGFloat(lgMix(30.0, 62.0, lift))
            let box = CGRect(x: activePoint.x - diam * 0.5, y: activePoint.y - diam * 0.5 - 12.0 * CGFloat(lift), width: diam, height: diam)
            loupeSurface.frame = box
            loupeSurface.mergeShapes = []
            loupeSurface.lensLift = lift
            loupeSurface.isHidden = false
            loupeSurface.renderFrame(forceCapture: false)
        } else {
            loupeSurface.isHidden = true
        }
        if !moving {
            displayLink?.invalidate(); displayLink = nil
        }
    }
}
