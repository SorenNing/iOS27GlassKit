import UIKit
import QuartzCore
import Metal
import Darwin

@_silgen_name("notify_register_check")
private func lg_notify_register_check(_ name: UnsafePointer<CChar>, _ outToken: UnsafeMutablePointer<Int32>) -> UInt32

@_silgen_name("notify_get_state")
private func lg_notify_get_state(_ token: Int32, _ state64: UnsafeMutablePointer<UInt64>) -> UInt32

private let kLGNotifyStatusOK: UInt32 = 0

// MARK: - Zero-Copy Backboardd Native 120Hz Bridge (0% Main-Thread CPU, 0 Residue, Works Over Wallpaper/Metal/WebKit)

@MainActor
final class LGBackboardUIBridge {
    static let shared = LGBackboardUIBridge()

    private static let readyStateName = "com.ning.lgui.backboard.ready"
    private static let groupNamespace = "com.ning.lgui.glass"
    private static let radiiTable: [CGFloat] = [
        -1.0, // 0: capsule
        0.0, 6.0, 8.0, 10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 22.0, 24.0, 26.0, 28.0, 30.0, 34.0, 40.0
    ]

    private var notifyToken: Int32 = -1
    private var cachedState: UInt64 = 0
    private var lastCheckTime: CFTimeInterval = 0
    private var nextLayerGroupID: UInt64 = 1

    private static let backdropLayerClass: CALayer.Type? = NSClassFromString("CABackdropLayer") as? CALayer.Type
    private static let filterClass: AnyObject.Type? = NSClassFromString("CAFilter")
    private static let filterWithTypeSel = NSSelectorFromString("filterWithType:")

    private init() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            { _, _, _, _, _ in
                DispatchQueue.main.async {
                    LGBackboardUIBridge.shared.resetAvailabilityCache()
                    LGGlassSurface.refreshAllActive()
                }
            },
            Self.readyStateName as CFString,
            nil,
            .deliverImmediately
        )
    }

    func resetAvailabilityCache() {
        lastCheckTime = 0
        cachedState = 0
    }

    var isAvailable: Bool {
        guard Self.backdropLayerClass != nil, Self.filterClass != nil else { return false }
        let now = CACurrentMediaTime()
        if (cachedState == 1 || cachedState == 3) && (now - lastCheckTime) < 5.0 { return true }
        if cachedState == 0 && lastCheckTime > 0 && (now - lastCheckTime) < 1.5 { return false }
        lastCheckTime = now

        if notifyToken < 0 {
            var tok: Int32 = -1
            if Self.readyStateName.withCString({ lg_notify_register_check($0, &tok) }) == kLGNotifyStatusOK {
                notifyToken = tok
            }
        }
        guard notifyToken >= 0 else {
            cachedState = 0
            return false
        }
        var state: UInt64 = 0
        if lg_notify_get_state(notifyToken, &state) == kLGNotifyStatusOK {
            cachedState = (state == 1 || state == 3) ? state : 0
        } else {
            cachedState = 0
        }
        return cachedState == 1 || cachedState == 3
    }

    var needsProbeRadius: Bool {
        cachedState == 3
    }

    func allocateGroupName() -> String {
        let id = nextLayerGroupID
        nextLayerGroupID &+= 1
        return "com.ning.lgui.p\(getpid()).g\(id)"
    }

    private static func safeSet(_ layer: CALayer, _ key: String, _ selector: String, _ value: Any) {
        if layer.responds(to: NSSelectorFromString(selector)) {
            layer.setValue(value, forKey: key)
        }
    }

    func makeBackdropLayer(groupName: String, ignoresScreenClip: Bool) -> CALayer? {
        guard let cls = Self.backdropLayerClass else { return nil }
        let layer = cls.init()
        layer.masksToBounds = true
        layer.cornerCurve = .circular
        layer.allowsEdgeAntialiasing = true
        Self.safeSet(layer, "scale", "setScale:", NSNumber(value: 1.0))
        Self.safeSet(layer, "enabled", "setEnabled:", NSNumber(value: true))
        Self.safeSet(layer, "ignoresScreenClip", "setIgnoresScreenClip:", NSNumber(value: ignoresScreenClip))
        Self.safeSet(layer, "marginWidth", "setMarginWidth:", NSNumber(value: 0.0))
        Self.safeSet(layer, "zoom", "setZoom:", NSNumber(value: 0.0))
        Self.safeSet(layer, "allowsInPlaceFiltering", "setAllowsInPlaceFiltering:", NSNumber(value: false))
        Self.safeSet(layer, "reducesCaptureBitDepth", "setReducesCaptureBitDepth:", NSNumber(value: false))
        Self.safeSet(layer, "zoomEnabled", "setZoomEnabled:", NSNumber(value: false))
        Self.safeSet(layer, "usesGlobalGroupNamespace", "setUsesGlobalGroupNamespace:", NSNumber(value: false))
        Self.safeSet(layer, "layerUsesCoreImageFilters", "setLayerUsesCoreImageFilters:", NSNumber(value: false))
        Self.safeSet(layer, "windowServerAware", "setWindowServerAware:", NSNumber(value: false))
        Self.safeSet(layer, "groupNamespace", "setGroupNamespace:", Self.groupNamespace)
        Self.safeSet(layer, "groupName", "setGroupName:", groupName)
        return layer
    }

    func filterName(isRegular: Bool, isDark: Bool, scale: CGFloat, radiusPt: CGFloat, isCapsule: Bool) -> String {
        let rIdx: Int
        if isCapsule || radiusPt < 0 {
            rIdx = 0
        } else {
            var bestIdx = 1
            var bestDist = CGFloat.greatestFiniteMagnitude
            for i in 1..<Self.radiiTable.count {
                let d = abs(Self.radiiTable[i] - radiusPt)
                if d < bestDist {
                    bestDist = d
                    bestIdx = i
                }
            }
            rIdx = bestIdx
        }
        let matChar = isRegular ? "r" : "c"
        let toneChar = isDark ? "d" : "l"
        let sc = (scale >= 2.5) ? 3 : 2
        return "com.ning.lgui.\(matChar).\(toneChar).\(sc).\(rIdx)"
    }

    func lensFilterName(material: LGMaterial, isDark: Bool, scale: CGFloat) -> String {
        let matChar: String
        switch material {
        case .knob:  matChar = "k"
        case .thumb: matChar = "t"
        default:     matChar = "n"
        }
        let toneChar = isDark ? "d" : "l"
        let sc = (scale >= 2.5) ? 3 : 2
        return "com.ning.lgui.\(matChar).\(toneChar).\(sc).0"
    }

    func mergedSearchFilterName(isRegular: Bool, isDark: Bool, scale: CGFloat, gapPt: CGFloat) -> String {
        let matChar = isRegular ? "r" : "c"
        let toneChar = isDark ? "d" : "l"
        let sc = (scale >= 2.5) ? 3 : 2
        let rawIdx = Int(((gapPt + 6.0) * 0.5).rounded())
        let gIdx = max(0, min(15, rawIdx))
        return "com.ning.lgui.m.\(matChar).\(toneChar).\(sc).\(gIdx)"
    }

    /// Exact upstream recipe.ts outset(recipe) = ceil(shadowRadius * 1.7 + shadowOffset)
    static func outsetFor(side: CGFloat, isRegular: Bool) -> CGFloat {
        guard isRegular else { return 15.0 }
        let t = max(0.0, min(1.0, (side - 64.0) / 96.0))
        let shadowRadius = 4.0 + 20.0 * t
        return max(15.0, ceil(shadowRadius * 1.7 + 8.0))
    }

    func makeFilter(typeName: String) -> AnyObject? {
        guard let cls = Self.filterClass as? NSObject.Type,
              cls.responds(to: Self.filterWithTypeSel),
              let filter = cls.perform(Self.filterWithTypeSel, with: typeName)?.takeUnretainedValue() as? NSObject else {
            return nil
        }
        if needsProbeRadius {
            filter.setValue(NSNumber(value: 0.01), forKey: "inputRadius")
        }
        return filter
    }
}

/// Global fallback display loop — stays 100% PAUSED (0Hz / 0% CPU) when native backboardd rendering is active.
/// Only runs if backboardd is unavailable (e.g. Safe Mode), strictly capped at <=15Hz so UI never freezes or overheats.
@MainActor
final class LGGlobalBackdropLoop: NSObject {
    static let shared = LGGlobalBackdropLoop()
    private var displayLink: CADisplayLink?
    private var scrollFlowUntil: CFTimeInterval = 0
    private var lastFallbackTick: CFTimeInterval = 0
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
                if LGGlassSurface.hasAutoLiveSurfaces {
                    LGWindowBackdropPool.shared.clearAll()
                    self?.notifyScrollOrMotion(duration: 0.60)
                }
            }
        }
    }

    func ensureRunning() {
        guard LGGlassSurface.hasAutoLiveSurfaces else {
            displayLink?.isPaused = true
            return
        }
        installLifecycleObserverIfNeeded()
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(onTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        displayLink?.isPaused = false
    }

    func notifyScrollOrMotion(duration: CFTimeInterval = 0.60) {
        guard LGGlassSurface.hasAutoLiveSurfaces else { return }
        let target = CACurrentMediaTime() + duration
        if target > scrollFlowUntil { scrollFlowUntil = target }
        ensureRunning()
    }

    var isInScrollFlow: Bool {
        RunLoop.current.currentMode == .tracking || CACurrentMediaTime() < scrollFlowUntil
    }

    @objc private func onTick(_ link: CADisplayLink) {
        if UIApplication.shared.applicationState != .active || !LGGlassSurface.hasAutoLiveSurfaces {
            displayLink?.isPaused = true
            return
        }
        let now = CACurrentMediaTime()
        let activeFlow = (now < scrollFlowUntil) || (RunLoop.current.currentMode == .tracking)
        let interval: CFTimeInterval = activeFlow ? (1.0 / 15.0) : 0.40
        if (now - lastFallbackTick) < interval { return }
        lastFallbackTick = now

        let surfaces = LGGlassSurface.allActiveSurfaces()
        var anyFallback = false
        for s in surfaces {
            if s.isLens || !s.autoLiveBackdrop || s.isUsingNativeBackboard { continue }
            guard s.isEffectivelyVisible else { continue }
            anyFallback = true
            s.renderFrame(forceCapture: false, inScrollFlow: activeFlow)
        }
        if !anyFallback || (!activeFlow && now > scrollFlowUntil + 1.0) {
            displayLink?.isPaused = true
        }
    }
}

/// Pure 1:1 @glass-hq/liquid-glass surface & GlassGroup view.
/// Primary engine: Native QuartzCore backboardd 120Hz zero-copy Metal (`LGBackboardRenderGlass`)
///   -> 0% Main-Thread CPU, 0 `drawHierarchy`, 0 `CALayer.render`, 0 residue, 0 heat, works over Wallpaper/Metal/WebKit!
/// Lens engine (`isLens == true`, active only during 0.4s touch hold/drag):
///   -> In-app Metal `lifted(.lens / .knob / .thumb)` shader for chromatic dispersion + optical icon magnification.
@MainActor
final class LGGlassSurface: UIView {
    private static let activeSurfaces = NSHashTable<LGGlassSurface>.weakObjects()
    private static let fallbackCandidates = NSHashTable<LGGlassSurface>.weakObjects()

    private func refreshCandidate() {
        if window != nil && !isLens && autoLiveBackdrop && !isUsingNativeBackboard {
            Self.fallbackCandidates.add(self)
        } else { Self.fallbackCandidates.remove(self) }
    }

    static func allActiveSurfaces() -> [LGGlassSurface] {
        activeSurfaces.allObjects
    }

    static var hasAutoLiveSurfaces: Bool {
        for s in fallbackCandidates.allObjects {
            if !s.isLens && s.autoLiveBackdrop && !s.isUsingNativeBackboard && s.isEffectivelyVisible {
                return true
            }
        }
        return false
    }

    static func refreshAllActive() {
        LGWindowBackdropPool.shared.clearAll()
        for s in activeSurfaces.allObjects {
            s.lastRenderedSignature = 0
            s.invalidateBackdrop()
        }
    }

    static func collectExcludedViews(in window: UIWindow) -> [UIView] {
        var result: [UIView] = []
        var seen = Set<ObjectIdentifier>()
        @inline(__always) func add(_ v: UIView?) {
            guard let v else { return }
            let id = ObjectIdentifier(v)
            if seen.insert(id).inserted { result.append(v) }
        }
        for s in activeSurfaces.allObjects {
            guard s.window === window, !s.isHidden, s.alpha > 0.005 else { continue }
            add(s)
            if !s.isLens { add(s.superview) }
            add(s.excludedBar)
            for ex in s.extraExcludedViews { add(ex) }
        }
        return result
    }

    // MARK: - Native Backboardd Layers (Primary Zero-Copy 120Hz Path — 100% Pure Upstream Shader, Zero Fake Shadow)
    private static let nativeBackboardPadPt: CGFloat = 15.0 // Exact upstream recipe.ts outset(regular) = ceil(4*1.7 + 8) = 15pt
    private struct NativeGlassUnit {
        let backdropLayer: CALayer
        let groupName: String
        var lastFilterName: String = ""
        var lastFrame: CGRect = .zero
        var lastRadius: CGFloat = -999
        var lastRegular: Bool = true
        var lastDark: Bool = false
    }
    private var nativeUnits: [NativeGlassUnit] = []
    private(set) var isUsingNativeBackboard: Bool = false { didSet { if oldValue != isUsingNativeBackboard { refreshCandidate() } } }

    // MARK: - Metal Path (Used for active finger-drag Lens chromatic dispersion, or Safe-Mode fallback)
    private let metalLayer = CAMetalLayer()
    private let bridge = LGRendererBridge()
    private let backdropCapturer = LGTextureCapturer()
    private let contentCapturer = LGTextureCapturer()

    private var cachedBackdrop: MTLTexture?
    private var cachedContent: MTLTexture?
    private var lastCaptureTime: CFTimeInterval = 0
    private var lastRenderTimestamp: CFTimeInterval = 0
    private var lastCapturedWinRect: CGRect = .zero
    private var lastReportedDark: Bool?
    private var lastResolvedDark: Bool = false
    private var themeTransitionUntil: CFTimeInterval = 0
    private var lastUsedSharedGPU: Bool = false
    private var localBackdropVersion: UInt64 = 0
    private var lastRenderedSignature: UInt64 = 0
    private var hasPresentedOnce: Bool = false

    private(set) var outputTexture: MTLTexture?
    private(set) var lastOutputWinRect: CGRect = .zero

    // Public API (100% compatible with all modules)
    var keepOutputTexture: Bool = false
    var autoLiveBackdrop: Bool = false { didSet { if autoLiveBackdrop != oldValue { refreshCandidate() } } }
    var useSharedWindowBackdrop: Bool = false
    var captureLowerWindows: Bool = false
    var allowZeroAlphaPrewarm: Bool = false
    var syncPresentNextFrame: Bool = false
    var skipWindowBackdropForLens: Bool = false

    weak var excludedBar: UIView?
    var extraExcludedViews: [UIView] = []
    weak var contentSourceView: UIView?
    weak var sharedBackdropSurface: LGGlassSurface?
    weak var compositeBackdropSurface: LGGlassSurface?

    var onPresent: (() -> Void)?
    var onToneChanged: ((Bool) -> Void)?
    private(set) var detectedDarkness: Float = 0.0

    // Optical geometry & parameters
    var isLens: Bool = false { didSet { if oldValue != isLens { refreshCandidate() } } }
    var featureModule: LGFeatureModule = .controls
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
    // Arbitrary animated shapes are not tab/search pairs. Keep their source
    // and destination in one drawable and evaluate the shader's soft field.
    var morphSides: SIMD3<Float>? // destination, source, recipe blend
    var opticalGains = SIMD3<Float>(repeating: 1)
    fileprivate var needsLocalShapes: Bool {
        morphSides != nil || opticalGains != SIMD3<Float>(repeating: 1)
            || (mergeShapes.count == 2 && mergeShapes[1].frame.midX < mergeShapes[0].frame.midX)
    }
    private(set) var lastLocalPassSucceeded = false
    private var rejectedFilterUntil: CFTimeInterval = 0
    private var nativeReady: Bool {
        !needsLocalShapes && CACurrentMediaTime() >= rejectedFilterUntil && LGBackboardUIBridge.shared.isAvailable
    }

    var currentBackdropTexture: MTLTexture? { cachedBackdrop }
    var continuousUpdate: Bool = false
    var usedHeavyCapture: Bool {
        isUsingNativeBackboard ? false : (useSharedWindowBackdrop ? lastUsedSharedGPU : backdropCapturer.lastUsedGPUHierarchy)
    }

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
        metalLayer.isHidden = true
        layer.addSublayer(metalLayer)
        Self.activeSurfaces.add(self)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshCandidate()
        if let scale = window?.screen.scale {
            metalLayer.contentsScale = scale
            if !bounds.isEmpty {
                renderFrame(forceCapture: true)
            }
            if autoLiveBackdrop && !isUsingNativeBackboard {
                LGGlobalBackdropLoop.shared.notifyScrollOrMotion(duration: 0.50)
            }
        } else {
            pauseRendering()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            lastRenderedSignature = 0
            if isUsingNativeBackboard && nativeReady {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                renderFrame(forceCapture: false)
                CATransaction.commit()
                return
            }
            themeTransitionUntil = CACurrentMediaTime() + 0.25
            cachedBackdrop = nil
            lastCaptureTime = 0
            LGWindowBackdropPool.shared.invalidate(window: window)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            renderFrame(forceCapture: false)
            CATransaction.commit()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        if nativeReady && renderNativeBackboard() { return }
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

    private func releaseLocalResources() {
        cachedBackdrop = nil
        cachedContent = nil
        backdropCapturer.releaseIdleResources()
        contentCapturer.releaseIdleResources()
        bridge.releaseIdleResources()
        localBackdropVersion = 0
        lastRenderedSignature = 0
    }

    func pauseRendering() {
        releaseLocalResources()
        outputTexture = nil
        lastRenderedSignature = 0
        hasPresentedOnce = false
    }

    func invalidateBackdrop() {
        lastCaptureTime = 0
        lastRenderedSignature = 0
        if isUsingNativeBackboard && nativeReady && renderNativeBackboard() { return }
        if useSharedWindowBackdrop {
            LGWindowBackdropPool.shared.invalidate(window: window)
        }
        renderFrame(forceCapture: true)
    }

    private func resolveEffectiveDark(window: UIWindow) -> Bool {
        let appMode = LUI27Config.shared.appearanceMode(for: featureModule)
        if appMode == LGAppearanceMode.light.rawValue { return false }
        if appMode == LGAppearanceMode.dark.rawValue { return true }
        if overrideUserInterfaceStyle == .dark { return true }
        if overrideUserInterfaceStyle == .light { return false }
        let localStyle = traitCollection.userInterfaceStyle
        if localStyle == .dark { return true }
        if localStyle == .light { return false }
        return window.traitCollection.userInterfaceStyle == .dark
    }

    // MARK: - Native Backboardd Zero-Copy 120Hz Rendering

    private func teardownNativeUnits() {
        for u in nativeUnits {
            u.backdropLayer.removeFromSuperlayer()
        }
        nativeUnits.removeAll()
        isUsingNativeBackboard = false
    }

    private func ensureNativeUnitCount(_ count: Int) -> Bool {
        let bridge = LGBackboardUIBridge.shared
        while nativeUnits.count > count {
            let removed = nativeUnits.removeLast()
            removed.backdropLayer.removeFromSuperlayer()
        }
        while nativeUnits.count < count {
            let gName = bridge.allocateGroupName()
            // The filter infers the inset from the full texture with no clip offset.
            // Keep the full local surface when an App Library page slides offscreen,
            // or the renderer rebuilds a shorter capsule inside the visible slice.
            // The same rule keeps the rim outside menu rows and edge bar buttons.
            guard let backdrop = bridge.makeBackdropLayer(
                groupName: gName, ignoresScreenClip: featureModule == .glass3D || featureModule == .systemGlass
            ) else {
                teardownNativeUnits()
                return false
            }
            layer.insertSublayer(backdrop, at: UInt32(nativeUnits.count))
            nativeUnits.append(NativeGlassUnit(backdropLayer: backdrop, groupName: gName))
        }
        return true
    }

    private func renderNativeBackboard() -> Bool {
        guard let win = window, !bounds.isEmpty else { return false }
        let scale = win.screen.scale
        let isDark = resolveEffectiveDark(window: win)
        lastResolvedDark = isDark
        detectedDarkness = isDark ? 0.90 : 0.10
        if lastReportedDark != isDark {
            lastReportedDark = isDark
            onToneChanged?(isDark)
        }
        let isRegular = (LUI27Config.shared.materialMode(for: featureModule) == 0)

        // Single-layer dual-capsule metaball merge (TabBar + standalone Search orb)
        let isMergedSearchPair = (!isLens && mergeShapes.count == 2 && mergeSmoothing > 0.5)
        var targetShapes: [(frame: CGRect, radius: CGFloat, isCapsule: Bool, mergeGap: CGFloat?)] = []
        if isMergedSearchPair {
            let s0 = mergeShapes[0].frame
            let s1 = mergeShapes[1].frame
            if s0.width >= 2, s0.height >= 2, s1.width >= 2, s1.height >= 2 {
                let unionRect = s0.union(s1)
                let gap = s1.minX - s0.maxX
                targetShapes.append((unionRect, unionRect.height * 0.5, true, gap))
            }
        } else if !mergeShapes.isEmpty {
            targetShapes.reserveCapacity(mergeShapes.count)
            for sh in mergeShapes {
                guard sh.frame.width >= 2, sh.frame.height >= 2 else { continue }
                let halfShort = min(sh.frame.width, sh.frame.height) * 0.5
                let isCap = (sh.cornerRadius < 0) || (sh.cornerRadius >= halfShort - 0.5)
                let rad = isCap ? halfShort : min(max(0, sh.cornerRadius), halfShort)
                targetShapes.append((sh.frame, rad, isCap, nil))
            }
        }
        if targetShapes.isEmpty {
            let sx = max(0.2, stretchScale.x)
            let sy = max(0.2, stretchScale.y)
            let w = bounds.width * sx
            let h = bounds.height * sy
            let rect = CGRect(
                x: bounds.midX + shapeOffset.x - w * 0.5,
                y: bounds.midY + shapeOffset.y - h * 0.5,
                width: w,
                height: h
            )
            let halfShort = min(w, h) * 0.5
            let isCap = (cornerRadiusValue < 0) || (cornerRadiusValue >= halfShort - 0.5)
            let rad = isCap ? halfShort : min(max(0, cornerRadiusValue), halfShort)
            targetShapes.append((rect, rad, isCap, nil))
        }

        guard ensureNativeUnitCount(targetShapes.count) else {
            rejectedFilterUntil = CACurrentMediaTime() + 0.5
            return false
        }

        let bb = LGBackboardUIBridge.shared
        let targetOpacity: Float = isLens ? lgClamp(lensLift) : 1.0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<targetShapes.count {
            let shape = targetShapes[i]
            let fName: String
            let pad: CGFloat
            if isLens {
                fName = bb.lensFilterName(material: liftedMaterial, isDark: isDark, scale: scale)
                pad = Self.nativeBackboardPadPt
            } else if let gap = shape.mergeGap {
                fName = bb.mergedSearchFilterName(isRegular: isRegular, isDark: isDark, scale: scale, gapPt: gap)
                pad = Self.nativeBackboardPadPt
            } else {
                fName = bb.filterName(
                    isRegular: isRegular,
                    isDark: isDark,
                    scale: scale,
                    radiusPt: shape.radius,
                    isCapsule: shape.isCapsule
                )
                pad = LGBackboardUIBridge.outsetFor(side: min(shape.frame.width, shape.frame.height), isRegular: isRegular)
            }
            let unit = nativeUnits[i]
            let frameChanged = (unit.lastFrame != shape.frame)
            let radChanged = abs(unit.lastRadius - shape.radius) > 0.1
            let matChanged = (unit.lastRegular != isRegular) || (unit.lastDark != isDark) || (unit.lastFilterName != fName)

            if frameChanged || radChanged || matChanged {
                unit.backdropLayer.frame = shape.frame.insetBy(dx: -pad, dy: -pad)
                unit.backdropLayer.cornerRadius = shape.radius + pad
                nativeUnits[i].lastFrame = shape.frame
                nativeUnits[i].lastRadius = shape.radius
                nativeUnits[i].lastRegular = isRegular
                nativeUnits[i].lastDark = isDark
            }
            if abs(unit.backdropLayer.opacity - targetOpacity) > 0.005 {
                unit.backdropLayer.opacity = targetOpacity
            }

            if unit.lastFilterName != fName {
                guard let filter = bb.makeFilter(typeName: fName),
                      LGSurfaceFilter.install(filter, on: unit.backdropLayer) else {
                    rejectedFilterUntil = CACurrentMediaTime() + 0.5
                    teardownNativeUnits()
                    CATransaction.commit()
                    return false
                }
                nativeUnits[i].lastFilterName = fName
            }
        }
        isUsingNativeBackboard = true
        if !metalLayer.isHidden {
            metalLayer.isHidden = true
            releaseLocalResources()
        }
        CATransaction.commit()
        if !hasPresentedOnce {
            hasPresentedOnce = true
            onPresent?()
        }
        return true
    }

    // MARK: - Render Entrypoint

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
        mix(UInt64(LUI27Config.shared.materialMode(for: featureModule)))
        mix(UInt64(LUI27Config.shared.appearanceMode(for: featureModule)))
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
        return h == 0 ? 1 : h
    }

    func renderFrame(forceCapture: Bool = false, inScrollFlow: Bool = false) {
        lastLocalPassSucceeded = false
        guard let win = window, isEffectivelyVisible else { return }
        #if I27_GLASS_PROFILE
        let renderBegan = CACurrentMediaTime()
        defer {
            LGProfile.record(start: renderBegan, native: isUsingNativeBackboard,
                             textures: cachedBackdrop?.allocatedSize ?? 0)
        }
        #endif

        // Primary path: Zero-Copy Native Backboardd 120Hz Glass for ALL surfaces INCLUDING chained lenses!
        if nativeReady && renderNativeBackboard() { return }

        // Lens path (active finger drag) or Safe-Mode fallback
        if isUsingNativeBackboard {
            lastRenderedSignature = 0
            teardownNativeUnits()
        }
        if metalLayer.isHidden {
            metalLayer.isHidden = false
            if autoLiveBackdrop { LGGlobalBackdropLoop.shared.notifyScrollOrMotion() }
        }

        guard let ctx = LGMetalContext.shared else { return }
        if metalLayer.device == nil { metalLayer.device = ctx.device }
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

        let now = CACurrentMediaTime()
        let winRect = stableWindowRect(for: layerFrame, in: win)
        guard !winRect.isEmpty else { return }

        let isDark = resolveEffectiveDark(window: win)
        lastResolvedDark = isDark
        if !isLens && lastReportedDark != isDark {
            lastReportedDark = isDark
            onToneChanged?(isDark)
        }

        let mapTransformOverride: SIMD4<Float>? = nil
        let densityOverride: Float? = nil
        let precomputedMip: MTLTexture? = nil
        var activeBackdropVersion: UInt64 = localBackdropVersion

        if isLens {
            // Safe-Mode Metal fallback only (primary path uses native backboardd zero-copy chained CABackdropLayer).
            // Capture real backdrop behind lens instead of solid 1x1 white/black fake texture!
            var excluded: [UIView] = [self]
            excluded.append(contentsOf: extraExcludedViews)
            var sampledDarkness: Float = detectedDarkness
            var pixelsChanged: Bool = false
            if let captured = backdropCapturer.captureWindowBackdrop(
                window: win,
                regionInWindow: winRect,
                scale: 0.5,
                excluding: excluded,
                device: ctx.device,
                darkHint: isDark,
                captureLowerWindows: false,
                outDarkness: &sampledDarkness,
                outChanged: &pixelsChanged
            ) {
                cachedBackdrop = captured
                lastCapturedWinRect = winRect
                detectedDarkness = sampledDarkness
                lastCaptureTime = now
                if pixelsChanged || localBackdropVersion == 0 {
                    localBackdropVersion = backdropCapturer.lastUploadVersion
                }
            }
            activeBackdropVersion = localBackdropVersion
            if let srcView = contentSourceView {
                let srcRect = convert(layerFrame, to: srcView)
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
            // Safe-Mode fallback (strictly throttled, never blocks main thread)
            let minInterval: CFTimeInterval = inScrollFlow ? (1.0 / 15.0) : 0.40
            let needCapture = needsLocalShapes || forceCapture || cachedBackdrop == nil || (now - lastCaptureTime) >= minInterval
            if needCapture {
                var excluded: [UIView] = [self]
                if let sv = superview, morphSides == nil { excluded.append(sv) }
                if let bar = excludedBar { excluded.append(bar) }
                excluded.append(contentsOf: extraExcludedViews)
                var sampledDarkness: Float = detectedDarkness
                var pixelsChanged: Bool = false
                if let tex = backdropCapturer.captureWindowBackdrop(
                    window: win,
                    regionInWindow: winRect,
                    scale: needsLocalShapes ? scale : 0.35,
                    excluding: excluded,
                    device: ctx.device,
                    darkHint: isDark,
                    captureLowerWindows: captureLowerWindows,
                    requireCurrentPixels: needsLocalShapes,
                    outDarkness: &sampledDarkness,
                    outChanged: &pixelsChanged
                ) {
                    cachedBackdrop = tex
                    lastCapturedWinRect = winRect
                    detectedDarkness = sampledDarkness
                    lastCaptureTime = now
                    if pixelsChanged || localBackdropVersion == 0 {
                        localBackdropVersion = backdropCapturer.lastUploadVersion
                    }
                }
            }
            activeBackdropVersion = localBackdropVersion
            cachedContent = nil
        }

        guard let backdrop = cachedBackdrop else { return }

        let rad: CGFloat = cornerRadiusValue < 0
            ? min(bounds.width, bounds.height) * 0.5
            : cornerRadiusValue
        let effectiveOpacity: CGFloat = isLens ? CGFloat(max(0.0, min(1.0, lensLift))) : 1

        let sig = computeRenderSignature(
            backdropVersion: activeBackdropVersion,
            winRect: winRect,
            drawW: drawW,
            drawH: drawH,
            rad: rad,
            effectiveOpacity: effectiveOpacity,
            isDark: isDark
        )
        if !needsLocalShapes && !forceCapture && !isLens && hasPresentedOnce && sig == lastRenderedSignature {
            return
        }

        guard let drawable = metalLayer.nextDrawable(),
              let cmd = ctx.commandQueue.makeCommandBuffer() else {
            return
        }

        var tintR: CGFloat = 0, tintG: CGFloat = 0, tintB: CGFloat = 0, tintA: CGFloat = 0
        if let tint = glassTint {
            tint.getRed(&tintR, green: &tintG, blue: &tintB, alpha: &tintA)
        }

        let ok = bridge.encodeLiquidGlass(
            commandBuffer: cmd,
            device: ctx.device,
            blurPipeline: ctx.blurPipelineState,
            glassPipeline: ctx.glassPipelineState,
            originalSourceTexture: backdrop,
            itemTexture: cachedContent,
            clearItemTexture: ctx.clearEmptyTexture,
            destinationTexture: drawable.texture,
            viewSizePx: SIMD2<Float>(Float(drawW), Float(drawH)),
            paddingPt: CGPoint(x: paddingPt, y: paddingPt),
            cornerRadiusPt: rad,
            stretchScale: stretchScale,
            shapeOffsetPt: shapeOffset,
            scale: scale,
            opacity: effectiveOpacity,
            isDark: isDark,
            isLens: isLens,
            featureModule: featureModule,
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
            morphSides: morphSides,
            opticalGains: opticalGains,
            viewportRect: nil,
            backdropMapTransform: mapTransformOverride,
            backdropDensityPt: densityOverride,
            precomputedMipBackdrop: precomputedMip
        )

        if ok {
            cmd.present(drawable)
            cmd.commit()
            lastLocalPassSucceeded = true
            lastRenderedSignature = sig
            if !hasPresentedOnce {
                hasPresentedOnce = true
                onPresent?()
            }
        }
    }
}

#if I27_GLASS_PROFILE
// Opt-in only. Aggregated counters, no UI contents or per-touch logging.
@MainActor
private enum LGProfile {
    static var since: CFTimeInterval = 0
    static var nativeCount = 0, localCount = 0, slowCount = 0, maxTextureBytes = 0
    static var maximum: CFTimeInterval = 0
    static func record(start: CFTimeInterval, native: Bool, textures: Int) {
        let now = CACurrentMediaTime(), cost = now - start
        if since == 0 { since = now }
        if native { nativeCount += 1 } else { localCount += 1 }
        if cost > 1.0 / 120.0 { slowCount += 1 }
        maximum = max(maximum, cost)
        maxTextureBytes = max(maxTextureBytes, textures)
        guard now - since >= 5 else { return }
        let all = LGGlassSurface.allActiveSurfaces()
        let count = all.filter { $0.isEffectivelyVisible }.count
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        NSLog("[GlassKit.Profile] native=\(nativeCount) local=\(localCount) slowSubmits=\(slowCount) maxMS=\(maximum*1000) visible=\(count) maxInputBytes=\(maxTextureBytes) thermal=\(thermal)")
        since = now; nativeCount = 0; localCount = 0; slowCount = 0; maximum = 0; maxTextureBytes = 0
    }
}
#endif
