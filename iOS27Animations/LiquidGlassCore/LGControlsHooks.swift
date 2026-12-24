import UIKit
import QuartzCore
import Metal
import ObjectiveC.runtime

/// Lightweight O(1) global touch & trigger-button anchor tracker.
/// 1. Wakes LGGlobalBackdropLoop at 120Hz on every touch/drag/swipe so no glass surface ever lags or leaves residue.
/// 2. Records the exact tapped button/icon frame in window coordinates so 1:1 `morph.ts` menu open/close animations
///    grow smoothly out of the real "..." button or 3D Touch icon and collapse cleanly back into it.
@MainActor
final class LGTouchAnchorTracker {
    static let shared = LGTouchAnchorTracker()

    private(set) var lastPointInWindow: CGPoint = .zero
    private(set) var lastSourceRectInWindow: CGRect = .zero
    private(set) weak var lastWindow: UIWindow?
    private(set) var lastTimestamp: CFTimeInterval = 0

    func record(touch: UITouch, in window: UIWindow) {
        let pt = touch.location(in: window)
        guard pt.x.isFinite, pt.y.isFinite else { return }
        lastPointInWindow = pt
        lastWindow = window
        lastTimestamp = CACurrentMediaTime()

        // Find the most specific compact button / icon / bar-button control under the finger
        var bestRect = CGRect(x: pt.x - 20, y: pt.y - 20, width: 40, height: 40)
        var cur = touch.view
        var steps = 0
        while let v = cur, steps < 6 {
            if v is UIWindow { break }
            let r = v.convert(v.bounds, to: window)
            if !r.isEmpty && r.width >= 20 && r.width <= 130 && r.height >= 20 && r.height <= 130 {
                let cname = NSStringFromClass(type(of: v))
                if v is UIControl
                    || cname.contains("Button")
                    || cname.contains("IconView")
                    || cname.contains("BarButton")
                    || cname.contains("OverlayButton") {
                    bestRect = r
                    break
                }
                bestRect = r
            }
            cur = v.superview
            steps += 1
        }
        lastSourceRectInWindow = bestRect
    }

    func recentSourceRect(convertedTo targetView: UIView, maxAge: CFTimeInterval = 1.6) -> CGRect? {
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
        return local
    }
}

/// Exact 1:1 @glass-hq/liquid-glass `controls/morph.ts` + `controls/panel.ts` 120Hz liquid morph animator.
/// Drives dual-shape metaball melting (`mergeShapes` + `softEdgePt`) with upstream spring timings:
/// - Open: `opens = [0.35, 0.75]`, `soft = 18 -> 0 ([0.07, 1] -> [0.42, 1])`, vertical `kick`
/// - Close: `closes = [0.49, 0.8]` via lightweight self-cleaning window overlay back into the source trigger!
@MainActor
final class LGMenuMorphAnimator: NSObject {
    private struct BlobState {
        var cx: Float
        var cy: Float
        var w: Float
        var h: Float
        var scale: Float
        var rad: Float
    }

    private final class MorphBlob {
        let x = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
        let y = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
        let w = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
        let h = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
        let scale = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
        let rad = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
        let kick = LGSpring(0, LGTiming(response: 0.14, damping: 1.0))

        func jump(_ s: BlobState) {
            x.jump(s.cx); y.jump(s.cy); w.jump(s.w); h.jump(s.h)
            scale.jump(s.scale); rad.jump(s.rad); kick.jump(0)
        }

        func to(_ s: BlobState, _ t: LGTiming) {
            x.to(s.cx, t); y.to(s.cy, t); w.to(s.w, t); h.to(s.h, t)
            scale.to(s.scale, t); rad.to(s.rad, t)
        }

        func step(_ dt: Float) -> Bool {
            let m0 = x.step(dt, rest: 0.1)
            let m1 = y.step(dt, rest: 0.1)
            let m2 = w.step(dt, rest: 0.1)
            let m3 = h.step(dt, rest: 0.1)
            let m4 = rad.step(dt, rest: 0.1)
            let m5 = kick.step(dt, rest: 0.1)
            let m6 = scale.step(dt, rest: 1e-3)
            return m0 || m1 || m2 || m3 || m4 || m5 || m6
        }

        var rect: CGRect {
            let sc = max(0.01, CGFloat(scale.value))
            let bw = max(2.0, CGFloat(max(0, w.value)) * sc)
            let bh = max(2.0, CGFloat(max(0, h.value)) * sc)
            let cx = CGFloat(x.value)
            let cy = CGFloat(y.value) + sc * CGFloat(kick.value)
            return CGRect(x: cx - bw * 0.5, y: cy - bh * 0.5, width: bw, height: bh)
        }

        var corner: CGFloat {
            let most = min(CGFloat(max(1, w.value)), CGFloat(max(1, h.value))) * 0.5
            return min(most, max(0, CGFloat(rad.value))) * max(0.01, CGFloat(scale.value))
        }
    }

    private weak var hostView: UIView?
    private weak var surface: LGGlassSurface?
    private weak var contentView: UIView?
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var elapsed: CFTimeInterval = 0
    private var kickedBack = false
    private var radiusSettled = false
    private var softCleared = false

    private let menuBlob = MorphBlob()
    private let sourceBlob = MorphBlob()
    private let shownSpring = LGSpring(0, LGTiming(response: 0.35, damping: 0.75))
    private let softSpring = LGSpring(0, LGTiming(response: 0.07, damping: 1.0))

    private var targetBounds: CGRect = .zero
    private var targetCornerRadius: CGFloat = 20.0
    private(set) var lastSourceLocalRect: CGRect = .zero
    private(set) var lastSourceWindowRect: CGRect = .zero
    private var isOpenPhase = true
    private var onComplete: (() -> Void)?

    init(host: UIView, surface: LGGlassSurface, contentView: UIView? = nil) {
        self.hostView = host
        self.surface = surface
        self.contentView = contentView
        super.init()
    }

    deinit {
        displayLink?.invalidate()
    }

    var isRunning: Bool {
        displayLink != nil && displayLink?.isPaused == false
    }

    func playOpen(bounds: CGRect, cornerRadius: CGFloat, sourceLocalRect: CGRect?) {
        guard let host = hostView, let surf = surface, !bounds.isEmpty else { return }
        stop()

        targetBounds = bounds
        targetCornerRadius = cornerRadius
        isOpenPhase = true

        // Resolve source anchor in local coordinates (clamped sensibly near the menu's real edge)
        let src: CGRect
        if let rawSrc = sourceLocalRect, !rawSrc.isEmpty {
            let clampedCX = min(bounds.maxX + 44, max(bounds.minX - 44, rawSrc.midX))
            let clampedCY = min(bounds.maxY + 44, max(bounds.minY - 44, rawSrc.midY))
            let sw = min(64, max(28, rawSrc.width))
            let sh = min(64, max(28, rawSrc.height))
            src = CGRect(x: clampedCX - sw * 0.5, y: clampedCY - sh * 0.5, width: sw, height: sh)
        } else {
            // Default to top-right trigger corner for dropdown menus (never top-left (0,0)!)
            src = CGRect(x: bounds.maxX - 44, y: bounds.minY, width: 40, height: 40)
        }
        lastSourceLocalRect = src
        if let win = host.window {
            lastSourceWindowRect = host.convert(src, to: win)
        }

        if UIAccessibility.isReduceMotionEnabled {
            surf.mergeShapes = []
            surf.softEdgePt = 0
            surf.syncPresentNextFrame = true
            surf.renderFrame(forceCapture: true)
            return
        }

        let opens = LGTiming(response: 0.35, damping: 0.75)
        let collapsedScale = Float((min(src.width, src.height) * 0.65) / max(bounds.width, bounds.height))
        let startMenu = BlobState(
            cx: Float(src.midX),
            cy: Float(src.midY),
            w: Float(bounds.width),
            h: Float(min(bounds.height, max(bounds.width * 0.72, 108.0))),
            scale: max(0.42, collapsedScale),
            rad: Float(bounds.width * 0.48)
        )
        let endMenu = BlobState(
            cx: Float(bounds.midX),
            cy: Float(bounds.midY),
            w: Float(bounds.width),
            h: Float(bounds.height),
            scale: 1.0,
            rad: Float(bounds.width * 0.45) // Morphs to targetCornerRadius at t=0.07s (exact morph.ts!)
        )
        let startSrc = BlobState(
            cx: Float(src.midX),
            cy: Float(src.midY),
            w: Float(src.width),
            h: Float(src.height),
            scale: 1.0,
            rad: Float(min(src.width, src.height) * 0.5)
        )
        let side = Float(min(src.width, src.height))
        let endSrc = BlobState(
            cx: lgMix(Float(src.midX), Float(bounds.midX), 0.25),
            cy: lgMix(Float(src.midY), Float(bounds.midY), 0.25),
            w: side,
            h: side,
            scale: 0.20,
            rad: side * 0.5
        )

        menuBlob.jump(startMenu)
        sourceBlob.jump(startSrc)
        menuBlob.to(endMenu, opens)
        sourceBlob.to(endSrc, opens)

        // Exact morph.ts vertical kick: menu drops slightly away from its button then springs back
        let down = bounds.midY >= src.midY
        let kickMag = (down ? 1.0 : -1.0) * 32.0 * Float(lgClamp(Float((bounds.height - 60) / 140), 0.45, 1.0))
        menuBlob.kick.to(kickMag, LGTiming(response: 0.14, damping: 1.0))

        shownSpring.jump(0.0)
        shownSpring.to(1.0, opens)

        let softPeak = 18.0 * Float(lgClamp(Float(bounds.height / 64.0), 0.25, 1.0))
        softSpring.jump(0.0)
        softSpring.to(softPeak, LGTiming(response: 0.07, damping: 1.0))

        elapsed = 0
        kickedBack = false
        radiusSettled = false
        softCleared = false

        surf.allowZeroAlphaPrewarm = true
        surf.syncPresentNextFrame = true
        applyCurrentFrame(forceCapture: true)
        startDisplayLink()
    }

    func playClose(bounds: CGRect, cornerRadius: CGFloat, sourceLocalRect: CGRect, completion: @escaping () -> Void) {
        guard let surf = surface, !bounds.isEmpty else {
            completion()
            return
        }
        stop()

        targetBounds = bounds
        targetCornerRadius = cornerRadius
        isOpenPhase = false
        onComplete = completion

        let closes = LGTiming(response: 0.49, damping: 0.80)
        let collapsedScale = Float((min(sourceLocalRect.width, sourceLocalRect.height) * 0.50) / max(bounds.width, bounds.height))

        let startMenu = BlobState(
            cx: Float(bounds.midX),
            cy: Float(bounds.midY),
            w: Float(bounds.width),
            h: Float(bounds.height),
            scale: 1.0,
            rad: Float(cornerRadius)
        )
        let endMenu = BlobState(
            cx: Float(sourceLocalRect.midX),
            cy: Float(sourceLocalRect.midY),
            w: Float(bounds.width),
            h: Float(min(bounds.height, bounds.width)),
            scale: max(0.10, collapsedScale),
            rad: Float(bounds.width * 0.5)
        )
        let side = Float(min(sourceLocalRect.width, sourceLocalRect.height))
        let startSrc = BlobState(
            cx: lgMix(Float(sourceLocalRect.midX), Float(bounds.midX), 0.25),
            cy: lgMix(Float(sourceLocalRect.midY), Float(bounds.midY), 0.25),
            w: side,
            h: side,
            scale: 0.20,
            rad: side * 0.5
        )
        let endSrc = BlobState(
            cx: Float(sourceLocalRect.midX),
            cy: Float(sourceLocalRect.midY),
            w: Float(sourceLocalRect.width),
            h: Float(sourceLocalRect.height),
            scale: 0.85,
            rad: Float(min(sourceLocalRect.width, sourceLocalRect.height) * 0.5)
        )

        menuBlob.jump(startMenu)
        sourceBlob.jump(startSrc)
        menuBlob.to(endMenu, closes)
        sourceBlob.to(endSrc, closes)

        shownSpring.jump(1.0)
        shownSpring.to(0.0, closes)

        let softPeak = 16.0 * Float(lgClamp(Float(bounds.height / 64.0), 0.25, 1.0))
        softSpring.jump(0.0)
        softSpring.to(softPeak, LGTiming(response: 0.07, damping: 1.0))

        elapsed = 0
        kickedBack = false
        radiusSettled = true
        softCleared = false

        surf.allowZeroAlphaPrewarm = true
        applyCurrentFrame(forceCapture: false)
        startDisplayLink()
    }

    func updateResizedBounds(_ newBounds: CGRect, cornerRadius: CGFloat) {
        targetBounds = newBounds
        targetCornerRadius = cornerRadius
        guard isRunning, isOpenPhase else { return }
        let timing = LGTiming(response: 0.40, damping: 0.85) // panel.ts `pushes` for submenu unfold!
        menuBlob.x.to(Float(newBounds.midX), timing)
        menuBlob.y.to(Float(newBounds.midY), timing)
        menuBlob.w.to(Float(newBounds.width), timing)
        menuBlob.h.to(Float(newBounds.height), timing)
        menuBlob.rad.to(Float(cornerRadius), timing)
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        if let content = contentView {
            content.transform = .identity
            content.alpha = 1.0
        }
        surface?.mergeShapes = []
        surface?.softEdgePt = 0.0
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
        guard hostView != nil, surface != nil else {
            stop()
            return
        }
        let now = link.timestamp
        let dt: Float = lastTimestamp > 0 ? Float(min(0.04, max(1.0 / 240.0, now - lastTimestamp))) : (1.0 / 120.0)
        lastTimestamp = now
        elapsed += CFTimeInterval(dt)

        let opens = LGTiming(response: 0.35, damping: 0.75)
        if isOpenPhase {
            if !kickedBack && elapsed >= 0.07 {
                kickedBack = true
                menuBlob.kick.to(0.0, opens)
            }
            if !radiusSettled && elapsed >= 0.07 {
                radiusSettled = true
                menuBlob.rad.to(Float(targetCornerRadius), opens)
            }
            if !softCleared && elapsed >= 0.18 {
                softCleared = true
                softSpring.to(0.0, LGTiming(response: 0.42, damping: 1.0))
            }
        } else {
            if !softCleared && elapsed >= 0.07 {
                softCleared = true
                softSpring.to(0.0, LGTiming(response: 0.42, damping: 1.0))
            }
        }

        let mMenu = menuBlob.step(dt)
        let mSrc = sourceBlob.step(dt)
        let mShown = shownSpring.step(dt, rest: 0.005)
        let mSoft = softSpring.step(dt, rest: 0.05)

        applyCurrentFrame(forceCapture: false)

        let timedDone = (!isOpenPhase && elapsed >= 0.38) || (isOpenPhase && elapsed >= 0.65)
        if (!mMenu && !mSrc && !mShown && !mSoft && softCleared) || timedDone {
            let cb = onComplete
            onComplete = nil
            stop()
            if isOpenPhase {
                surface?.allowZeroAlphaPrewarm = false
                surface?.renderFrame(forceCapture: false)
            }
            cb?()
        }
    }

    private func applyCurrentFrame(forceCapture: Bool) {
        guard let surf = surface else { return }
        let mRect = menuBlob.rect
        let mRad = menuBlob.corner
        let sRect = sourceBlob.rect
        let sRad = sourceBlob.corner

        var shapes: [(frame: CGRect, cornerRadius: CGFloat)] = [(mRect, mRad)]
        if sourceBlob.scale.value > 0.24 && softSpring.value > 0.4 {
            shapes.append((sRect, sRad))
        }
        surf.mergeShapes = shapes
        surf.softEdgePt = max(0.0, softSpring.value)
        if !isOpenPhase {
            surf.alpha = CGFloat(lgClamp(shownSpring.value * 1.4))
        } else {
            surf.alpha = 1.0
        }
        surf.renderFrame(forceCapture: forceCapture)

        if let content = contentView {
            let sc = max(0.20, CGFloat(menuBlob.scale.value))
            let dx = mRect.midX - targetBounds.midX
            let dy = mRect.midY - targetBounds.midY
            content.transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: sc, y: sc)
            content.alpha = CGFloat(lgClamp(shownSpring.value))
        }
    }
}

/// Lightweight, self-cleaning close-morph overlay spawned in the host window when a "..." or 3D Touch menu dismisses.
/// Reuses the menu's live liquid glass surface to smoothly melt & retract back into the trigger button at 120Hz.
@MainActor
final class LGMenuCloseMorphOverlay: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var snapshotView: UIView?
    private var animator: LGMenuMorphAnimator?

    static func launch(
        from platter: UIView,
        menuContainer: UIView?,
        cornerRadius: CGFloat,
        sourceWindowRect: CGRect
    ) {
        guard !UIAccessibility.isReduceMotionEnabled,
              let win = platter.window,
              !platter.bounds.isEmpty else { return }

        let platterAlpha = CGFloat(platter.layer.presentation()?.opacity ?? platter.layer.opacity)
        let containerAlpha = CGFloat(menuContainer?.layer.presentation()?.opacity ?? menuContainer?.layer.opacity ?? 1.0)
        guard platterAlpha >= 0.25, containerAlpha >= 0.25 else { return }

        let frameInWin = platter.convert(platter.bounds, to: win)
        guard frameInWin.width >= 40, frameInWin.height >= 40,
              frameInWin.origin.x.isFinite, frameInWin.origin.y.isFinite else { return }

        // Attach to the top-most visible non-keyboard window so the close animation survives overlay window teardown
        let hostWin: UIWindow
        if let sceneWins = win.windowScene?.windows {
            hostWin = sceneWins.first(where: { !$0.isHidden && $0.windowLevel == .normal }) ?? win
        } else {
            hostWin = win
        }
        let frameInHost = (hostWin === win) ? frameInWin : win.convert(frameInWin, to: hostWin)
        guard frameInHost.width >= 40, frameInHost.height >= 40 else { return }

        let overlay = LGMenuCloseMorphOverlay(frame: frameInHost)
        overlay.isUserInteractionEnabled = false
        overlay.backgroundColor = .clear
        overlay.clipsToBounds = false
        overlay.overrideUserInterfaceStyle = platter.traitCollection.userInterfaceStyle

        overlay.surface.frame = overlay.bounds
        overlay.surface.paddingPt = 24.0
        overlay.surface.autoLiveBackdrop = false
        overlay.surface.captureLowerWindows = true
        overlay.surface.cornerRadiusValue = cornerRadius
        overlay.surface.alpha = 1.0
        overlay.surface.overrideUserInterfaceStyle = platter.traitCollection.userInterfaceStyle
        overlay.addSubview(overlay.surface)

        if let container = menuContainer, let snap = container.snapshotView(afterScreenUpdates: false) {
            snap.frame = overlay.bounds
            snap.isUserInteractionEnabled = false
            snap.layer.cornerRadius = cornerRadius
            snap.layer.cornerCurve = .continuous
            snap.clipsToBounds = true
            overlay.addSubview(snap)
            overlay.snapshotView = snap
        }

        hostWin.addSubview(overlay)
        overlay.surface.invalidateBackdrop()

        let srcLocal: CGRect
        if !sourceWindowRect.isEmpty {
            let srcInHost = (hostWin === win) ? sourceWindowRect : win.convert(sourceWindowRect, to: hostWin)
            let conv = overlay.convert(srcInHost, from: hostWin)
            let cx = min(overlay.bounds.maxX + 44, max(overlay.bounds.minX - 44, conv.midX))
            let cy = min(overlay.bounds.maxY + 44, max(overlay.bounds.minY - 44, conv.midY))
            srcLocal = CGRect(x: cx - 20, y: cy - 20, width: 40, height: 40)
        } else {
            srcLocal = CGRect(x: overlay.bounds.maxX - 44, y: overlay.bounds.minY, width: 40, height: 40)
        }

        let anim = LGMenuMorphAnimator(host: overlay, surface: overlay.surface, contentView: overlay.snapshotView)
        overlay.animator = anim
        anim.playClose(bounds: overlay.bounds, cornerRadius: cornerRadius, sourceLocalRect: srcLocal) { [weak overlay] in
            overlay?.removeFromSuperview()
        }
    }
}

/// Objective-C bridge host allowing PopupGlass (`LiquidAlertGlassView.m`) to render directly with
/// the shared @glass-hq/liquid-glass Metal `LGGlassSurface` (exact upstream recipe + cross-window backdrop capture).
/// Pre-warms and synchronously presents frame 0 before UIKit reveals the alert, eliminating the 1-frame flash.
@objc(LGLiquidAlertGlassHost)
@MainActor
final class LGLiquidAlertGlassHost: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var lastAppliedBounds: CGRect = .zero
    private var hasPlayedOpen = false
    private var openDisplayLink: CADisplayLink?
    private let openSpring = LGSpring(1.0, LGTiming(response: 0.32, damping: 0.80))
    private var lastOpenTick: CFTimeInterval = 0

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
            // Keep surface.alpha strictly at 1.0 (upstream @glass-hq/liquid-glass invariant)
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
        surface.allowZeroAlphaPrewarm = true
        surface.syncPresentNextFrame = true
        surface.cornerRadiusValue = cornerRadiusPt
        surface.alpha = 1.0
        addSubview(surface)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        openDisplayLink?.invalidate()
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
        guard !hasPlayedOpen, window != nil, !bounds.isEmpty else { return }
        hasPlayedOpen = true
        surface.allowZeroAlphaPrewarm = true
        surface.syncPresentNextFrame = true
        surface.invalidateBackdrop()

        guard !UIAccessibility.isReduceMotionEnabled else { return }
        openSpring.jump(0.86)
        openSpring.to(1.0, LGTiming(response: 0.32, damping: 0.80))
        if openDisplayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(onOpenTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            openDisplayLink = link
        }
        lastOpenTick = 0
        openDisplayLink?.isPaused = false
    }

    @objc private func onOpenTick(_ link: CADisplayLink) {
        guard window != nil, !bounds.isEmpty else {
            openDisplayLink?.invalidate()
            openDisplayLink = nil
            surface.mergeShapes = []
            return
        }
        let now = link.timestamp
        let dt: Float = lastOpenTick > 0 ? Float(min(0.04, max(1.0 / 240.0, now - lastOpenTick))) : (1.0 / 120.0)
        lastOpenTick = now
        let moving = openSpring.step(dt, rest: 0.002)
        let sc = CGFloat(max(0.75, min(1.06, openSpring.value)))
        let bw = bounds.width * sc
        let bh = bounds.height * sc
        let r = CGRect(x: bounds.midX - bw * 0.5, y: bounds.midY - bh * 0.5, width: bw, height: bh)
        surface.mergeShapes = [(r, cornerRadiusPt * sc)]
        surface.renderFrame(forceCapture: false)
        if !moving {
            surface.mergeShapes = []
            surface.allowZeroAlphaPrewarm = false
            surface.renderFrame(forceCapture: false)
            openDisplayLink?.invalidate()
            openDisplayLink = nil
        }
    }

    @objc func setGlassVisible(_ visible: Bool) {
        surface.isHidden = !visible
        if visible {
            surface.syncPresentNextFrame = true
            surface.invalidateBackdrop()
        } else {
            openDisplayLink?.invalidate()
            openDisplayLink = nil
            surface.pauseRendering()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            if surface.excludedBar == nil || surface.excludedBar === superview {
                surface.excludedBar = resolveExcludedAlertContainer()
            }
            surface.allowZeroAlphaPrewarm = true
            surface.syncPresentNextFrame = true
            if !bounds.isEmpty {
                surface.frame = bounds
                surface.cornerRadiusValue = cornerRadiusPt
                surface.invalidateBackdrop()
                playOpenIfNeeded()
            }
        } else {
            openDisplayLink?.invalidate()
            openDisplayLink = nil
            surface.mergeShapes = []
            surface.pauseRendering()
            lastAppliedBounds = .zero
            hasPlayedOpen = false
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            surface.syncPresentNextFrame = true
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
        if !hasPlayedOpen && window != nil {
            lastAppliedBounds = bounds
            playOpenIfNeeded()
        } else if resized || bounds != lastAppliedBounds {
            lastAppliedBounds = bounds
            surface.syncPresentNextFrame = true
            surface.renderFrame(forceCapture: true)
        }
    }
}

// MARK: - Opt-in 1:1 @glass-hq/liquid-glass Switch, Slider, SegmentedControl & Global 120Hz Wake Hooks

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

        // Global lightweight O(1) motion/touch/transition hooks so EVERY glass surface stays live at 120Hz
        // during scrolling, swiping, navigation pushes, tab switches, and menu taps — with ZERO stale residue!
        lgSwizzle(UIWindow.self, #selector(UIWindow.sendEvent(_:)), #selector(UIWindow.i27lg_sendEvent(_:)))
        lgSwizzle(UIScrollView.self, #selector(setter: UIScrollView.contentOffset), #selector(UIScrollView.i27lg_setContentOffset(_:)))
        lgSwizzle(UIScrollView.self, #selector(setter: UIView.bounds), #selector(UIScrollView.i27lg_setBounds(_:)))
        lgSwizzle(UIViewController.self, #selector(UIViewController.viewDidAppear(_:)), #selector(UIViewController.i27lg_viewDidAppear(_:)))

        // Exact UIKit context menu dismissal start hook (fires at alpha=1.0 for 1:1 morph.ts close animation!)
        if let ctxUICls = NSClassFromString("_UIContextMenuUIController") {
            let sel = NSSelectorFromString("dismissalTransitionWillBegin")
            if let method = class_getInstanceMethod(ctxUICls, sel) {
                let origIMP = method_getImplementation(method)
                typealias OrigFn = @convention(c) (AnyObject, Selector) -> Void
                let orig = unsafeBitCast(origIMP, to: OrigFn.self)
                let block: @convention(block) (AnyObject) -> Void = { obj in
                    if Thread.isMainThread {
                        Self.triggerContextMenuCloseMorph(controller: obj)
                    }
                    orig(obj, sel)
                }
                method_setImplementation(method, imp_implementationWithBlock(block))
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

    private static func triggerContextMenuCloseMorph(controller: AnyObject) {
        let menuSel = NSSelectorFromString("menuView")
        guard controller.responds(to: menuSel),
              let menuObj = controller.perform(menuSel)?.takeUnretainedValue() as? NSObject else {
            return
        }
        let closeSel = NSSelectorFromString("i27lg_triggerCloseMorph")
        let subSel = NSSelectorFromString("subviews")
        var stack: [NSObject] = [menuObj]
        var triggered = false
        while let v = stack.popLast() {
            if v.responds(to: closeSel) {
                _ = v.perform(closeSel)
                triggered = true
                break
            }
            if v.responds(to: subSel),
               let subs = v.perform(subSel)?.takeUnretainedValue() as? [NSObject] {
                for sub in subs { stack.append(sub) }
            }
        }
        if triggered {
            menuObj.setValue(NSNumber(value: 0.0), forKey: "alpha")
        }
    }
}

private extension UIWindow {
    @objc func i27lg_sendEvent(_ event: UIEvent) {
        if event.type == .touches, let touches = event.allTouches {
            for t in touches {
                if t.phase == .began || t.phase == .ended {
                    LGTouchAnchorTracker.shared.record(touch: t, in: self)
                }
                if t.phase == .began || t.phase == .moved || t.phase == .ended {
                    let now = CACurrentMediaTime()
                    if (now - LGControlsBootstrap.lastScrollWakeTime) >= 0.05 {
                        LGControlsBootstrap.lastScrollWakeTime = now
                        if LGGlassSurface.hasAutoLiveSurfaces {
                            LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.90)
                        }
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
        if let win = viewIfLoaded?.window, LGGlassSurface.hasAutoLiveSurfaces {
            LGWindowBackdropPool.shared.invalidate(window: win)
            LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.95)
            // Catch async content/search page hydration right after transition settles
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) { [weak win] in
                guard let w = win else { return }
                LGWindowBackdropPool.shared.invalidate(window: w)
                LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.45)
            }
        }
    }
}

private extension UIScrollView {
    @objc func i27lg_setContentOffset(_ offset: CGPoint) {
        let old = contentOffset
        i27lg_setContentOffset(offset)
        if abs(offset.x - old.x) > 0.25 || abs(offset.y - old.y) > 0.25 {
            let now = CACurrentMediaTime()
            if (now - LGControlsBootstrap.lastScrollWakeTime) >= 0.04 {
                LGControlsBootstrap.lastScrollWakeTime = now
                if window != nil && LGGlassSurface.hasAutoLiveSurfaces {
                    LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.90)
                }
            }
        }
    }

    @objc func i27lg_setBounds(_ newBounds: CGRect) {
        let oldOrigin = bounds.origin
        i27lg_setBounds(newBounds)
        if abs(newBounds.origin.x - oldOrigin.x) > 0.25 || abs(newBounds.origin.y - oldOrigin.y) > 0.25 {
            let now = CACurrentMediaTime()
            if (now - LGControlsBootstrap.lastScrollWakeTime) >= 0.04 {
                LGControlsBootstrap.lastScrollWakeTime = now
                if window != nil && LGGlassSurface.hasAutoLiveSurfaces {
                    LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.90)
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
        if selectedSegmentIndex >= 0 && selectedSegmentIndex < curTitles.count {
            lg.selectedIndex = selectedSegmentIndex
        }
        lg.floatsOnGlass = i27lg_isInsideChromeBar()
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
