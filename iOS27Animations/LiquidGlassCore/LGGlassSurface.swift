import UIKit
import QuartzCore
import Metal

/// Global 120Hz display loop driving live, zero-residue backdrop updates for ALL active LGGlassSurface instances.
/// - During scroll, drag, touch, or view-controller transitions: runs at full 120Hz so glass flows with zero residue.
/// - At rest: drops to a lightweight 5Hz content-hash probe that skips 100% of GPU blur/commit work when pixels
///   are unchanged (zero heat) while catching async image loads / page transitions within 200ms (zero residue).
@MainActor
final class LGGlobalBackdropLoop: NSObject {
    static let shared = LGGlobalBackdropLoop()
    private var displayLink: CADisplayLink?
    private var scrollFlowUntil: CFTimeInterval = 0
    private var lastIdleProbeTime: CFTimeInterval = 0
    private var lifecycleObserved = false

    private func installLifecycleObserverIfNeeded() {
        guard !lifecycleObserved else { return }
        lifecycleObserved = true
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                LGWindowBackdropPool.shared.clearAll()
                self?.notifyScrollOrMotion(duration: 0.90)
            }
        }
    }

    func ensureRunning() {
        installLifecycleObserverIfNeeded()
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(onTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        displayLink?.isPaused = false
    }

    func notifyScrollOrMotion(duration: CFTimeInterval = 0.85) {
        guard LGGlassSurface.hasAutoLiveSurfaces else { return }
        let target = CACurrentMediaTime() + duration
        if target > scrollFlowUntil { scrollFlowUntil = target }
        ensureRunning()
    }

    var isInScrollFlow: Bool {
        RunLoop.current.currentMode == .tracking || CACurrentMediaTime() < scrollFlowUntil
    }

    @objc private func onTick(_ link: CADisplayLink) {
        if UIApplication.shared.applicationState != .active {
            displayLink?.isPaused = true
            return
        }
        let now = CACurrentMediaTime()
        if RunLoop.current.currentMode == .tracking {
            scrollFlowUntil = now + 0.85
        }
        let activeFlow = (now < scrollFlowUntil)
        if !activeFlow && (now - lastIdleProbeTime) < 0.20 {
            return
        }
        if !activeFlow {
            lastIdleProbeTime = now
        }

        let surfaces = LGGlassSurface.allActiveSurfaces()
        var anyAutoVisible = false
        for s in surfaces {
            if s.isLens || !s.autoLiveBackdrop { continue }
            guard s.isEffectivelyVisible else { continue }
            anyAutoVisible = true
            s.renderFrame(forceCapture: false, inScrollFlow: activeFlow)
        }
        if !anyAutoVisible {
            displayLink?.isPaused = true
        }
    }
}

/// Pure 1:1 @glass-hq/liquid-glass surface & GlassGroup Metal view.
/// Strict invariants:
/// - Exact upstream `recipe.ts` optical values and `surface.alpha = 1.0`
/// - Zero-redundant-commit render signature (skips GPU blur/drawable when backdrop version & geometry unchanged)
/// - Supports `allowZeroAlphaPrewarm` + `syncPresentNextFrame` for zero-flash alert/menu first frames
/// - Supports `softEdgePt` for 1:1 `morph.ts` liquid metaball open/close transitions
@MainActor
final class LGGlassSurface: UIView {
    private static let activeSurfaces = NSHashTable<LGGlassSurface>.weakObjects()

    static func allActiveSurfaces() -> [LGGlassSurface] {
        activeSurfaces.allObjects
    }

    static var hasAutoLiveSurfaces: Bool {
        for s in activeSurfaces.allObjects {
            if !s.isLens && s.autoLiveBackdrop && s.window != nil && !s.isHidden && s.alpha > 0.005 {
                return true
            }
        }
        return false
    }

    static func refreshAllActive() {
        LGWindowBackdropPool.shared.clearAll()
        for s in activeSurfaces.allObjects {
            if s.window != nil && !s.isHidden {
                s.invalidateBackdrop()
            }
        }
    }

    static func collectExcludedViews(in window: UIWindow) -> [UIView] {
        var out: [UIView] = []
        var seen = Set<ObjectIdentifier>()
        func add(_ v: UIView) {
            let id = ObjectIdentifier(v)
            if seen.insert(id).inserted { out.append(v) }
        }
        for s in activeSurfaces.allObjects {
            guard s.window === window else { continue }
            add(s)
            if !s.isLens, let sv = s.superview { add(sv) }
            if let bar = s.excludedBar { add(bar) }
            for extra in s.extraExcludedViews { add(extra) }
        }
        return out
    }

    private let metalLayer = CAMetalLayer()
    private let bridge = LGRendererBridge()
    private let backdropCapturer = LGTextureCapturer()
    private let contentCapturer = LGTextureCapturer()

    private var cachedBackdrop: MTLTexture?
    private var cachedContent: MTLTexture?
    private var lastCaptureTime: CFTimeInterval = 0
    private(set) var lastRenderTimestamp: CFTimeInterval = 0
    private var themeTransitionUntil: CFTimeInterval = 0
    private(set) var lastCapturedWinRect: CGRect = .zero
    private(set) var lastResolvedDark: Bool = false
    private var lastUsedSharedGPU: Bool = false
    private var localBackdropVersion: UInt64 = 0
    private var lastRenderedSignature: UInt64 = 0
    private var hasPresentedOnce: Bool = false

    /// Enables 120Hz live backdrop flow during scroll/motion + 5Hz zero-GPU hash probe at rest
    var autoLiveBackdrop: Bool = true
    /// Uses per-window horizontal band pool (ideal for multi-button SystemGlass bars)
    var useSharedWindowBackdrop: Bool = false
    /// Captures visible lower UIWindows (ideal for floating 3D ContextMenu / "..." / Alert / EditMenu windows)
    var captureLowerWindows: Bool = false
    /// Allows pre-rendering the first frame even while an ancestor alert/menu container starts at alpha == 0
    var allowZeroAlphaPrewarm: Bool = false
    /// Synchronously presents the next rendered frame with UIKit's CATransaction (eliminates 1-frame popup flash)
    var syncPresentNextFrame: Bool = false

    // 1:1 renderer.ts `surface.output`: rendered glass output kept for a lens lying over this surface
    var keepOutputTexture: Bool = false
    private(set) var outputTexture: MTLTexture?
    private(set) var lastOutputWinRect: CGRect = .zero

    /// Legacy shared raw backdrop (not used by TabBar lens)
    weak var sharedBackdropSurface: LGGlassSurface?
    /// True 1:1 compositor chain: lens samples this underlying glass surface's rendered `outputTexture`
    weak var compositeBackdropSurface: LGGlassSurface?

    weak var excludedBar: UIView?
    var extraExcludedViews: [UIView] = []
    weak var contentSourceView: UIView?
    var onPresent: (() -> Void)?
    var onToneChanged: ((Bool) -> Void)?
    private(set) var detectedDarkness: Float = 0.0
    private var lastReportedDark: Bool?

    // Surface optical parameters
    var isLens: Bool = false
    var liftedMaterial: LGMaterial = .lens
    var lensLift: Float = 0.0
    var cornerRadiusValue: CGFloat = -1.0 // -1 = capsule
    var stretchScale: CGPoint = CGPoint(x: 1, y: 1)
    var shapeOffset: CGPoint = .zero
    var fingerLight: LGFingerLight?
    var glassTint: UIColor?
    var mergeShapes: [(frame: CGRect, cornerRadius: CGFloat)] = []
    var mergeSmoothing: CGFloat = 6.0
    var softEdgePt: Float = 0.0

    /// Exposes the most recently captured backdrop texture + window rect for morph close overlays
    var currentBackdropTexture: MTLTexture? { cachedBackdrop }

    // Padding for drop shadow & hairline outset
    var paddingPt: CGFloat = 24.0 {
        didSet {
            if abs(paddingPt - oldValue) > 0.1 {
                lastRenderedSignature = 0
                setNeedsLayout()
            }
        }
    }

    var isEffectivelyVisible: Bool {
        guard window != nil, !isHidden, !bounds.isEmpty else {
            return false
        }
        if !allowZeroAlphaPrewarm {
            guard alpha > 0.005, layer.opacity > 0.005 else { return false }
        }
        var cur = superview
        var steps = 0
        while let v = cur, steps < 12 {
            if v.isHidden { return false }
            if !allowZeroAlphaPrewarm && (v.alpha <= 0.005 || v.layer.opacity <= 0.005) {
                return false
            }
            if v is UIWindow { break }
            cur = v.superview
            steps += 1
        }
        return true
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false

        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = false
        metalLayer.isOpaque = false
        metalLayer.presentsWithTransaction = false
        if let device = LGMetalContext.shared?.device {
            metalLayer.device = device
        }
        layer.addSublayer(metalLayer)
        Self.activeSurfaces.add(self)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let scale = window?.screen.scale {
            metalLayer.contentsScale = scale
            if autoLiveBackdrop {
                LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.55)
            }
            invalidateBackdrop()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            themeTransitionUntil = CACurrentMediaTime() + 0.30
            cachedBackdrop = nil
            lastCaptureTime = 0
            lastRenderedSignature = 0
            LGWindowBackdropPool.shared.invalidate(window: window)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            renderFrame(forceCapture: false)
            CATransaction.commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.33) { [weak self] in
                guard let self, self.window != nil, !self.isHidden else { return }
                self.themeTransitionUntil = 0
                LGWindowBackdropPool.shared.invalidate(window: self.window)
                self.invalidateBackdrop()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let layerFrame = bounds.insetBy(dx: -paddingPt, dy: -paddingPt)
        let scale = window?.screen.scale ?? UIScreen.main.scale
        metalLayer.contentsScale = scale
        if metalLayer.frame != layerFrame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            metalLayer.frame = layerFrame
            metalLayer.drawableSize = CGSize(
                width: max(1, ceil(layerFrame.width * scale)),
                height: max(1, ceil(layerFrame.height * scale))
            )
            CATransaction.commit()
            lastRenderedSignature = 0
        }
    }

    var continuousUpdate: Bool = false
    var usedHeavyCapture: Bool {
        useSharedWindowBackdrop ? lastUsedSharedGPU : backdropCapturer.lastUsedGPUHierarchy
    }

    func pauseRendering() {
        cachedBackdrop = nil
        cachedContent = nil
        outputTexture = nil
        lastRenderedSignature = 0
        hasPresentedOnce = false
    }

    func invalidateBackdrop() {
        lastCaptureTime = 0
        lastRenderedSignature = 0
        if useSharedWindowBackdrop {
            LGWindowBackdropPool.shared.invalidate(window: window)
        }
        renderFrame(forceCapture: true)
    }

    private func resolveLocalDark(window: UIWindow) -> Bool {
        if overrideUserInterfaceStyle == .dark { return true }
        if overrideUserInterfaceStyle == .light { return false }
        let localStyle = traitCollection.userInterfaceStyle
        if localStyle == .dark { return true }
        if localStyle == .light { return false }
        return window.traitCollection.userInterfaceStyle == .dark
    }

    private func stableWindowRect(for layerFrame: CGRect, in win: UIWindow) -> CGRect {
        let raw = convert(layerFrame, to: win)
        guard !raw.isEmpty, raw.origin.x.isFinite, raw.origin.y.isFinite,
              raw.size.width.isFinite, raw.size.height.isFinite else {
            return .zero
        }
        if raw.width < layerFrame.width * 0.65 || raw.height < layerFrame.height * 0.65 {
            return CGRect(
                x: raw.midX - layerFrame.width * 0.5,
                y: raw.midY - layerFrame.height * 0.5,
                width: layerFrame.width,
                height: layerFrame.height
            )
        }
        return raw
    }

    private func ensureOutputTexture(device: MTLDevice, width: Int, height: Int) -> MTLTexture? {
        guard width > 0, height > 0 else { return nil }
        if let existing = outputTexture, existing.width == width, existing.height == height {
            return existing
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        outputTexture = device.makeTexture(descriptor: desc)
        return outputTexture
    }

    private func computeRenderSignature(
        backdropVersion: UInt64,
        winRect: CGRect,
        drawW: CGFloat,
        drawH: CGFloat,
        rad: CGFloat,
        effectiveOpacity: CGFloat,
        isDark: Bool
    ) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        @inline(__always) func mix(_ v: UInt64) {
            h ^= v
            h = h &* 1099511628211
        }
        mix(backdropVersion)
        mix(UInt64(bitPattern: Int64((winRect.origin.x * 2).rounded())))
        mix(UInt64(bitPattern: Int64((winRect.origin.y * 2).rounded())))
        mix(UInt64(drawW.rounded()))
        mix(UInt64(drawH.rounded()))
        mix(UInt64((rad * 4).rounded()))
        mix(UInt64((effectiveOpacity * 1000).rounded()))
        mix(isDark ? 1 : 0)
        mix(UInt64(LUI27Config.shared.materialMode))
        mix(UInt64((stretchScale.x * 1000).rounded()))
        mix(UInt64((stretchScale.y * 1000).rounded()))
        mix(UInt64(bitPattern: Int64((shapeOffset.x * 4).rounded())))
        mix(UInt64(bitPattern: Int64((shapeOffset.y * 4).rounded())))
        mix(UInt64((lensLift * 1000).rounded()))
        mix(UInt64((softEdgePt * 100).rounded()))
        mix(UInt64(mergeShapes.count))
        for sh in mergeShapes {
            mix(UInt64(bitPattern: Int64((sh.frame.minX * 4).rounded())))
            mix(UInt64(bitPattern: Int64((sh.frame.minY * 4).rounded())))
            mix(UInt64((sh.frame.width * 4).rounded()))
            mix(UInt64((sh.frame.height * 4).rounded()))
            mix(UInt64((sh.cornerRadius * 4).rounded()))
        }
        if let fl = fingerLight {
            mix(UInt64((fl.amount * 1000).rounded()))
            mix(UInt64((fl.fill * 1000).rounded()))
            mix(UInt64(bitPattern: Int64((fl.x * 4).rounded())))
            mix(UInt64(bitPattern: Int64((fl.y * 4).rounded())))
        }
        return h == 0 ? 1 : h
    }

    func renderFrame(forceCapture: Bool = false, inScrollFlow: Bool = false) {
        guard let ctx = LGMetalContext.shared,
              let win = window,
              isEffectivelyVisible else {
            return
        }
        lastRenderTimestamp = CACurrentMediaTime()

        let scale = win.screen.scale
        let layerFrame = bounds.insetBy(dx: -paddingPt, dy: -paddingPt)
        let drawW = max(1, ceil(layerFrame.width * scale))
        let drawH = max(1, ceil(layerFrame.height * scale))
        if metalLayer.frame != layerFrame || metalLayer.drawableSize.width != drawW || metalLayer.drawableSize.height != drawH {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            metalLayer.contentsScale = scale
            metalLayer.frame = layerFrame
            metalLayer.drawableSize = CGSize(width: drawW, height: drawH)
            CATransaction.commit()
            lastRenderedSignature = 0
        }

        let systemDark = resolveLocalDark(window: win)
        let now = CACurrentMediaTime()
        let winRect = stableWindowRect(for: layerFrame, in: win)
        guard !winRect.isEmpty else { return }

        var mapTransformOverride: SIMD4<Float>? = nil
        var densityOverride: Float? = nil
        var precomputedMip: MTLTexture? = nil
        var activeBackdropVersion: UInt64 = localBackdropVersion
        let isDark: Bool

        if let comp = compositeBackdropSurface {
            if comp.outputTexture == nil {
                comp.renderFrame(forceCapture: false)
            }
            guard let compTex = comp.outputTexture, !comp.lastOutputWinRect.isEmpty else { return }
            cachedBackdrop = compTex
            detectedDarkness = comp.detectedDarkness
            isDark = comp.lastResolvedDark
            lastResolvedDark = isDark
            activeBackdropVersion = comp.localBackdropVersion &+ 9001

            let bgRect = comp.lastOutputWinRect
            let invW = Float(1.0 / bgRect.width)
            let invH = Float(1.0 / bgRect.height)
            mapTransformOverride = SIMD4<Float>(
                invW,
                invH,
                Float(winRect.minX - bgRect.minX) * invW,
                Float(winRect.minY - bgRect.minY) * invH
            )
            densityOverride = Float(compTex.width) * invW

            if isLens, let srcView = contentSourceView {
                let srcRect = comp.convert(comp.bounds.insetBy(dx: -comp.paddingPt, dy: -comp.paddingPt), to: srcView)
                cachedContent = contentCapturer.captureViewContent(
                    view: srcView,
                    regionInView: srcRect,
                    scale: min(scale, 2.0),
                    device: ctx.device
                )
            } else {
                cachedContent = nil
            }
        } else if let shared = sharedBackdropSurface,
           let sharedTex = shared.cachedBackdrop,
           !shared.lastCapturedWinRect.isEmpty {
            cachedBackdrop = sharedTex
            detectedDarkness = shared.detectedDarkness
            isDark = shared.lastResolvedDark
            activeBackdropVersion = shared.localBackdropVersion &+ 7001

            let bgRect = shared.lastCapturedWinRect
            let invW = Float(1.0 / bgRect.width)
            let invH = Float(1.0 / bgRect.height)
            mapTransformOverride = SIMD4<Float>(
                invW,
                invH,
                Float(winRect.minX - bgRect.minX) * invW,
                Float(winRect.minY - bgRect.minY) * invH
            )
            densityOverride = Float(sharedTex.width) * invW

            if isLens, let srcView = contentSourceView {
                let sharedLayerFrame = shared.bounds.insetBy(dx: -shared.paddingPt, dy: -shared.paddingPt)
                let srcRect = shared.convert(sharedLayerFrame, to: srcView)
                cachedContent = contentCapturer.captureViewContent(
                    view: srcView,
                    regionInView: srcRect,
                    scale: min(scale, 2.0),
                    device: ctx.device
                )
            } else {
                cachedContent = nil
            }
        } else {
            let appMode = LUI27Config.shared.appearanceMode
            if appMode == LGAppearanceMode.light.rawValue {
                isDark = false
            } else if appMode == LGAppearanceMode.dark.rawValue {
                isDark = true
            } else {
                isDark = systemDark
            }
            lastResolvedDark = isDark
            if !isLens && lastReportedDark != isDark {
                lastReportedDark = isDark
                onToneChanged?(isDark)
            }

            if now < themeTransitionUntil {
                cachedBackdrop = isDark ? ctx.darkThemeTransitionTexture : ctx.lightThemeTransitionTexture
                lastCapturedWinRect = winRect
                detectedDarkness = isDark ? 0.92 : 0.05
                localBackdropVersion &+= 1
                activeBackdropVersion = localBackdropVersion
            } else if useSharedWindowBackdrop && !isLens {
                let activeFlow = inScrollFlow || LGGlobalBackdropLoop.shared.isInScrollFlow
                let excluded = Self.collectExcludedViews(in: win)
                if let snap = LGWindowBackdropPool.shared.snapshot(
                    for: win,
                    targetRect: winRect,
                    ctx: ctx,
                    darkHint: isDark,
                    activeFlow: activeFlow,
                    force: forceCapture,
                    excluding: excluded
                ) {
                    cachedBackdrop = snap.raw
                    precomputedMip = snap.mip
                    lastCapturedWinRect = snap.winRect
                    detectedDarkness = snap.darkness
                    lastUsedSharedGPU = snap.usedGPU
                    lastCaptureTime = now
                    localBackdropVersion = snap.version
                    activeBackdropVersion = snap.version

                    let bgRect = snap.winRect
                    let invW = Float(1.0 / bgRect.width)
                    let invH = Float(1.0 / bgRect.height)
                    mapTransformOverride = SIMD4<Float>(
                        invW,
                        invH,
                        Float(winRect.minX - bgRect.minX) * invW,
                        Float(winRect.minY - bgRect.minY) * invH
                    )
                    densityOverride = Float(snap.raw.width) * invW
                }
            } else {
                let activeFlow = inScrollFlow || LGGlobalBackdropLoop.shared.isInScrollFlow
                let minInterval: CFTimeInterval
                if backdropCapturer.lastUsedGPUHierarchy {
                    // Metal / WebKit pages: cap at 30Hz during scroll, 4Hz hash-probe at rest
                    minInterval = activeFlow ? (1.0 / 30.0) : 0.25
                } else {
                    // Fast CA dirty-rect strip: full 120Hz during scroll, 5Hz hash-probe at rest
                    minInterval = activeFlow ? 0.0 : 0.18
                }
                let needCapture = forceCapture || cachedBackdrop == nil || (now - lastCaptureTime) >= minInterval
                if needCapture {
                    var excluded: [UIView] = [self]
                    if !isLens, let sv = superview { excluded.append(sv) }
                    if let bar = excludedBar { excluded.append(bar) }
                    excluded.append(contentsOf: extraExcludedViews)

                    let captureScale: CGFloat = isLens ? min(scale, 1.5) : (captureLowerWindows ? 0.75 : (backdropCapturer.lastUsedGPUHierarchy ? 0.35 : 0.5))
                    let captureRegion: CGRect
                    if captureLowerWindows {
                        let bleedMargin = min(80.0, max(24.0, min(bounds.width, bounds.height) * 0.35))
                        let expanded = winRect.insetBy(dx: -bleedMargin, dy: -bleedMargin)
                        let clipped = expanded.intersection(win.bounds)
                        captureRegion = clipped.isEmpty ? winRect : clipped
                    } else {
                        captureRegion = winRect
                    }
                    var sampledDarkness: Float = detectedDarkness
                    var pixelsChanged: Bool = false
                    if let tex = backdropCapturer.captureWindowBackdrop(
                        window: win,
                        regionInWindow: captureRegion,
                        scale: captureScale,
                        excluding: excluded,
                        device: ctx.device,
                        darkHint: isDark,
                        captureLowerWindows: captureLowerWindows,
                        outDarkness: &sampledDarkness,
                        outChanged: &pixelsChanged
                    ) {
                        cachedBackdrop = tex
                        lastCapturedWinRect = captureRegion
                        detectedDarkness = sampledDarkness
                        lastCaptureTime = now
                        if pixelsChanged || localBackdropVersion == 0 {
                            localBackdropVersion = backdropCapturer.lastUploadVersion
                        }
                    }
                }
                activeBackdropVersion = localBackdropVersion
                if let bgTex = cachedBackdrop, !lastCapturedWinRect.isEmpty, lastCapturedWinRect != winRect {
                    let bgRect = lastCapturedWinRect
                    let invW = Float(1.0 / bgRect.width)
                    let invH = Float(1.0 / bgRect.height)
                    mapTransformOverride = SIMD4<Float>(
                        invW,
                        invH,
                        Float(winRect.minX - bgRect.minX) * invW,
                        Float(winRect.minY - bgRect.minY) * invH
                    )
                    densityOverride = Float(bgTex.width) * invW
                }
            }

            if isLens, let srcView = contentSourceView {
                let srcRect = convert(layerFrame, to: srcView)
                cachedContent = contentCapturer.captureViewContent(
                    view: srcView,
                    regionInView: srcRect,
                    scale: scale,
                    device: ctx.device
                )
            } else {
                cachedContent = nil
            }
        }

        guard let backdrop = cachedBackdrop else { return }

        let rad: CGFloat = cornerRadiusValue < 0
            ? min(bounds.width, bounds.height) * 0.5
            : cornerRadiusValue
        let effectiveOpacity: CGFloat = isLens ? (alpha * CGFloat(max(0.0, min(1.0, lensLift)))) : alpha

        // Zero-redundant-commit guard: if neither the backdrop pixels nor any geometry/optical state changed,
        // skip Metal blur pyramid, drawable acquisition, and GPU command submission completely!
        let sig = computeRenderSignature(
            backdropVersion: activeBackdropVersion,
            winRect: winRect,
            drawW: drawW,
            drawH: drawH,
            rad: rad,
            effectiveOpacity: effectiveOpacity,
            isDark: isDark
        )
        if !forceCapture && !isLens && hasPresentedOnce && sig == lastRenderedSignature && (!keepOutputTexture || outputTexture != nil) {
            return
        }

        let doSyncPresent = syncPresentNextFrame
        if doSyncPresent {
            syncPresentNextFrame = false
            metalLayer.presentsWithTransaction = true
        } else if metalLayer.presentsWithTransaction {
            metalLayer.presentsWithTransaction = false
        }

        guard let drawable = metalLayer.nextDrawable(),
              let cmd = ctx.commandQueue.makeCommandBuffer() else {
            return
        }

        var tintR: CGFloat = 0, tintG: CGFloat = 0, tintB: CGFloat = 0, tintA: CGFloat = 0
        if let tint = glassTint {
            tint.getRed(&tintR, green: &tintG, blue: &tintB, alpha: &tintA)
        }

        let renderTarget: MTLTexture
        let blitToDrawable: Bool
        if keepOutputTexture,
           let outTex = ensureOutputTexture(device: ctx.device, width: drawable.texture.width, height: drawable.texture.height) {
            renderTarget = outTex
            blitToDrawable = true
        } else {
            renderTarget = drawable.texture
            blitToDrawable = false
        }

        let ok = bridge.encodeLiquidGlass(
            commandBuffer: cmd,
            device: ctx.device,
            blurPipeline: ctx.blurPipelineState,
            glassPipeline: ctx.glassPipelineState,
            originalSourceTexture: backdrop,
            itemTexture: cachedContent,
            clearItemTexture: ctx.clearEmptyTexture,
            destinationTexture: renderTarget,
            viewSizePx: SIMD2<Float>(Float(drawW), Float(drawH)),
            paddingPt: CGPoint(x: paddingPt, y: paddingPt),
            cornerRadiusPt: rad,
            stretchScale: stretchScale,
            shapeOffsetPt: shapeOffset,
            scale: scale,
            opacity: effectiveOpacity,
            isDark: isDark,
            isLens: isLens,
            liftedMaterial: liftedMaterial,
            lensLift: lensLift,
            tintRed: tintR,
            tintGreen: tintG,
            tintBlue: tintB,
            tintAlpha: tintA,
            glowAmount: fingerLight?.amount ?? 0,
            glowFill: fingerLight?.fill ?? 0,
            glowCenterPt: CGPoint(x: CGFloat(fingerLight?.x ?? 0), y: CGFloat(fingerLight?.y ?? 0)),
            glowRadiusPt: fingerLight?.radius ?? 40,
            mergeShapes: mergeShapes,
            mergeSmoothingPt: mergeSmoothing,
            softEdgePt: softEdgePt,
            viewportRect: nil,
            backdropMapTransform: mapTransformOverride,
            backdropDensityPt: densityOverride,
            precomputedMipBackdrop: precomputedMip
        )

        if ok {
            if blitToDrawable {
                if let blit = cmd.makeBlitCommandEncoder() {
                    let size = MTLSize(width: renderTarget.width, height: renderTarget.height, depth: 1)
                    blit.copy(
                        from: renderTarget,
                        sourceSlice: 0,
                        sourceLevel: 0,
                        sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                        sourceSize: size,
                        to: drawable.texture,
                        destinationSlice: 0,
                        destinationLevel: 0,
                        destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0)
                    )
                    blit.endEncoding()
                }
                lastOutputWinRect = winRect
            }
            if doSyncPresent {
                cmd.commit()
                cmd.waitUntilScheduled()
                drawable.present()
                metalLayer.presentsWithTransaction = false
            } else {
                cmd.present(drawable)
                cmd.commit()
            }
            lastRenderedSignature = sig
            hasPresentedOnce = true
            if let cb = onPresent {
                DispatchQueue.main.async { cb() }
            }
        }
    }
}
