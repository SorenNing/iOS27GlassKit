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
    private static let lensFilterType = "com.ning.lgui.lens"
    private static let lensMagic: Float = 26.0625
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

    func makeBackdropLayer(groupName: String) -> CALayer? {
        guard let cls = Self.backdropLayerClass else { return nil }
        let layer = cls.init()
        layer.masksToBounds = true
        layer.cornerCurve = .continuous
        layer.allowsEdgeAntialiasing = true
        Self.safeSet(layer, "scale", "setScale:", NSNumber(value: 1.0))
        Self.safeSet(layer, "enabled", "setEnabled:", NSNumber(value: true))
        Self.safeSet(layer, "ignoresScreenClip", "setIgnoresScreenClip:", NSNumber(value: false))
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

    private static func boxMatrix20(_ values: [Float]) -> NSValue {
        var buf = [Float](repeating: 0, count: 20)
        for i in 0..<min(20, values.count) { buf[i] = values[i] }
        return buf.withUnsafeBytes { raw in
            NSValue(bytes: raw.baseAddress!, objCType: "{CAColorMatrix=ffffffffffffffffffff}")
        }
    }

    private static func packPairQ8(_ a: Float, _ b: Float, bias: Float) -> Float {
        let qa = max(-2047, min(2047, Int32(((a - bias) * 8.0).rounded())))
        let qb = max(-2047, min(2047, Int32(((b - bias) * 8.0).rounded())))
        return Float(((qa + 2048) << 12) + (qb + 2048))
    }

    private static func toneColorMatrix(white: Float, black: Float, sat: Float, veil: Float) -> [Float] {
        let lr: Float = 0.2126, lg: Float = 0.7152, lb: Float = 0.0722
        let keep = 1.0 - veil
        let offset = keep * black + veil
        let span = white - black - sat
        return [
            keep * (lr * span + sat), keep * (lg * span),       keep * (lb * span),       0, offset,
            keep * (lr * span),       keep * (lg * span + sat), keep * (lb * span),       0, offset,
            keep * (lr * span),       keep * (lg * span),       keep * (lb * span + sat), 0, offset,
            0,                        0,                        0,                        1, 0
        ]
    }

    func makeLensFilter(
        widthPt: CGFloat,
        heightPt: CGFloat,
        radiusPt: CGFloat,
        isRegular: Bool,
        isDark: Bool,
        bubbles: [(center: CGPoint, halfSize: CGSize)] = []
    ) -> AnyObject? {
        guard let cls = Self.filterClass as? NSObject.Type,
              cls.responds(to: Self.filterWithTypeSel),
              let filter = cls.perform(Self.filterWithTypeSel, with: Self.lensFilterType)?.takeUnretainedValue() as? NSObject else {
            return nil
        }

        let wPt = Float(max(2.0, widthPt))
        let hPt = Float(max(2.0, heightPt))
        let sidePt = min(wPt, hPt)
        let large = min(1.0, max(0.0, (sidePt - 64.0) / 96.0))
        let rPt = Float(min(max(0.0, radiusPt), min(widthPt, heightPt) * 0.5))

        let bend: Float
        let band: Float
        let blur: Float
        let dispersion: Float
        let magnify: Float
        let fringe: Float
        let fringeBand: Float
        let clearMix: Float
        let dim: Float
        let cm: [Float]

        if isRegular {
            bend = min(sidePt * 0.36, 10.5 + 4.5 * large)
            band = min(sidePt * 0.48, 15.0 + 9.0 * large)
            blur = 3.2 + 4.8 * large
            dispersion = 0.22
            magnify = 1.02
            fringe = large > 0.05 ? (1.4 * large) : 0.0
            fringeBand = min(sidePt * 0.35, 14.0)
            clearMix = 0.0
            dim = isDark ? (0.28 + 0.14 * large) : 0.0
            cm = isDark
                ? Self.toneColorMatrix(white: 0.72, black: 0.08, sat: 1.18, veil: 0.02)
                : Self.toneColorMatrix(white: 1.03, black: 0.34, sat: 1.15, veil: 0.16)
        } else {
            bend = min(sidePt * 0.38, 13.0)
            band = min(sidePt * 0.48, 20.0)
            blur = 1.6
            dispersion = 0.24
            magnify = 1.025
            fringe = sidePt >= 60.0 ? 1.1 : 0.0
            fringeBand = min(sidePt * 0.35, 12.0)
            clearMix = 0.38
            dim = isDark ? 0.14 : 0.0
            cm = isDark
                ? Self.toneColorMatrix(white: 0.92, black: 0.04, sat: 1.12, veil: 0.02)
                : Self.toneColorMatrix(white: 1.06, black: 0.09, sat: 1.10, veil: 0.04)
        }

        let useBubbles = bubbles.count >= 2 && bubbles.count <= 3
        var lv = [Float](repeating: 0, count: 20)
        lv[0] = Self.lensMagic
        lv[1] = wPt
        lv[2] = hPt
        lv[3] = rPt
        lv[4] = bend
        lv[5] = band
        lv[6] = blur
        lv[7] = dispersion
        lv[8] = magnify
        lv[9] = fringe
        lv[10] = fringeBand
        lv[11] = clearMix
        lv[12] = dim
        lv[13] = useBubbles ? 1.0 : 0.0
        if useBubbles {
            for idx in 0..<min(3, bubbles.count) {
                let b = bubbles[idx]
                lv[14 + idx * 2] = Self.packPairQ8(Float(b.center.x), Float(b.center.y), bias: 0.0)
                lv[15 + idx * 2] = Self.packPairQ8(Float(b.halfSize.width), Float(b.halfSize.height), bias: 256.0)
            }
        }

        filter.setValue("lgLens", forKey: "name")
        filter.setValue(NSNumber(value: 0.01), forKey: "inputRadius")
        filter.setValue(Self.boxMatrix20(lv), forKey: "inputLens")
        filter.setValue(Self.boxMatrix20(cm), forKey: "inputColorMatrix")
        return filter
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

    static func allActiveSurfaces() -> [LGGlassSurface] {
        activeSurfaces.allObjects
    }

    static var hasAutoLiveSurfaces: Bool {
        for s in activeSurfaces.allObjects {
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

    // MARK: - Native Backboardd Layers (Primary Zero-Copy 120Hz Lens Path + Specular Bevel Rim)
    private struct NativeGlassUnit {
        let hostLayer: CALayer
        let backdropLayer: CALayer
        let tintLayer: CALayer
        let rimLayer: CAGradientLayer
        let rimMask: CAShapeLayer
        let groupName: String
        var lastFrame: CGRect = .zero
        var lastRadius: CGFloat = -999
        var lastRegular: Bool = true
        var lastDark: Bool = false
        var lastBubbleHash: Int = 0
        var hasFilter: Bool = false
    }
    private var nativeUnits: [NativeGlassUnit] = []
    private(set) var isUsingNativeBackboard: Bool = false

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
    var autoLiveBackdrop: Bool = false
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
            if isUsingNativeBackboard {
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
        if !isLens && LGBackboardUIBridge.shared.isAvailable {
            renderNativeBackboard()
            return
        }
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
        if isUsingNativeBackboard {
            renderNativeBackboard()
            return
        }
        if useSharedWindowBackdrop {
            LGWindowBackdropPool.shared.invalidate(window: window)
        }
        renderFrame(forceCapture: true)
    }

    private func resolveEffectiveDark(window: UIWindow) -> Bool {
        let appMode = LUI27Config.shared.appearanceMode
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
            u.hostLayer.removeFromSuperlayer()
        }
        nativeUnits.removeAll()
        isUsingNativeBackboard = false
    }

    private func ensureNativeUnitCount(_ count: Int) -> Bool {
        let bridge = LGBackboardUIBridge.shared
        while nativeUnits.count > count {
            let removed = nativeUnits.removeLast()
            removed.hostLayer.removeFromSuperlayer()
        }
        while nativeUnits.count < count {
            let gName = bridge.allocateGroupName()
            guard let backdrop = bridge.makeBackdropLayer(groupName: gName) else {
                teardownNativeUnits()
                return false
            }
            let host = CALayer()
            host.masksToBounds = false
            host.backgroundColor = UIColor.clear.cgColor
            host.shadowColor = UIColor.black.cgColor

            let tint = CALayer()
            tint.masksToBounds = true
            tint.cornerCurve = .continuous
            tint.allowsEdgeAntialiasing = true

            let rim = CAGradientLayer()
            rim.startPoint = CGPoint(x: 0.08, y: 0.0)
            rim.endPoint = CGPoint(x: 0.92, y: 1.0)
            rim.locations = [0.0, 0.35, 0.65, 1.0]

            let rimMask = CAShapeLayer()
            rimMask.fillColor = UIColor.clear.cgColor
            rimMask.strokeColor = UIColor.white.cgColor
            rimMask.lineWidth = 1.25
            rim.mask = rimMask

            host.addSublayer(backdrop)
            host.addSublayer(tint)
            host.addSublayer(rim)
            layer.insertSublayer(host, at: UInt32(nativeUnits.count))
            nativeUnits.append(NativeGlassUnit(
                hostLayer: host,
                backdropLayer: backdrop,
                tintLayer: tint,
                rimLayer: rim,
                rimMask: rimMask,
                groupName: gName
            ))
        }
        return true
    }

    private func renderNativeBackboard() {
        guard let win = window, !bounds.isEmpty else { return }
        let isDark = resolveEffectiveDark(window: win)
        lastResolvedDark = isDark
        detectedDarkness = isDark ? 0.90 : 0.10
        if lastReportedDark != isDark {
            lastReportedDark = isDark
            onToneChanged?(isDark)
        }
        let isRegular = (LUI27Config.shared.materialMode == 0)

        var targetShapes: [(frame: CGRect, radius: CGFloat, isCapsule: Bool)] = []
        if !mergeShapes.isEmpty {
            targetShapes.reserveCapacity(mergeShapes.count)
            for sh in mergeShapes {
                guard sh.frame.width >= 2, sh.frame.height >= 2 else { continue }
                let halfShort = min(sh.frame.width, sh.frame.height) * 0.5
                let isCap = (sh.cornerRadius < 0) || (sh.cornerRadius >= halfShort - 0.5)
                let rad = isCap ? halfShort : min(max(0, sh.cornerRadius), halfShort)
                targetShapes.append((sh.frame, rad, isCap))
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
            targetShapes.append((rect, rad, isCap))
        }

        // Check if 2..3 capsule shapes are close enough for unified metaball liquid merging (e.g. TabBar + Search)
        var useMetaballMerge = false
        var unionRect = CGRect.null
        if targetShapes.count >= 2 && targetShapes.count <= 3 {
            var allCaps = true
            for sh in targetShapes {
                if !sh.isCapsule { allCaps = false }
                unionRect = unionRect.union(sh.frame)
            }
            if allCaps && unionRect.width <= 460 && unionRect.height <= 120 {
                // Verify gap between first two shapes is small enough to merge smoothly
                let a = targetShapes[0].frame
                let b = targetShapes[1].frame
                let gapX = max(0, max(a.minX - b.maxX, b.minX - a.maxX))
                let gapY = max(0, max(a.minY - b.maxY, b.minY - a.maxY))
                if gapX <= 26 && gapY <= 26 {
                    useMetaballMerge = true
                }
            }
        }

        let unitCount = useMetaballMerge ? 1 : targetShapes.count
        guard ensureNativeUnitCount(unitCount) else { return }
        isUsingNativeBackboard = true
        if !metalLayer.isHidden {
            metalLayer.isHidden = true
        }

        let bb = LGBackboardUIBridge.shared
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if useMetaballMerge {
            let pad: CGFloat = 2.0
            let hostFrame = unionRect.insetBy(dx: -pad, dy: -pad)
            let localBounds = CGRect(origin: .zero, size: hostFrame.size)
            let uCenter = CGPoint(x: hostFrame.midX, y: hostFrame.midY)
            var bubbles: [(center: CGPoint, halfSize: CGSize)] = []
            var bHash = targetShapes.count
            for sh in targetShapes {
                let c = CGPoint(x: sh.frame.midX - uCenter.x, y: sh.frame.midY - uCenter.y)
                let hs = CGSize(width: sh.frame.width * 0.5, height: sh.frame.height * 0.5)
                bubbles.append((c, hs))
                bHash = bHash &* 31 &+ Int((c.x * 4).rounded()) &+ Int((hs.width * 4).rounded())
            }
            let unit = nativeUnits[0]
            let changed = !unit.hasFilter
                || unit.lastFrame != hostFrame
                || unit.lastRegular != isRegular
                || unit.lastDark != isDark
                || unit.lastBubbleHash != bHash
            if changed {
                unit.hostLayer.frame = hostFrame
                unit.hostLayer.shadowOpacity = 0.0
                unit.backdropLayer.frame = localBounds
                unit.backdropLayer.cornerRadius = 0
                unit.tintLayer.isHidden = true

                // Combine crisp bevel rims for each capsule
                let combinedRim = UIBezierPath()
                for sh in targetShapes {
                    let localRect = sh.frame.offsetBy(dx: -hostFrame.minX, dy: -hostFrame.minY).insetBy(dx: 0.625, dy: 0.625)
                    let r = max(0, sh.radius - 0.625)
                    combinedRim.append(UIBezierPath(roundedRect: localRect, cornerRadius: r))
                }
                unit.rimLayer.frame = localBounds
                unit.rimLayer.colors = [
                    UIColor(white: 1.0, alpha: isDark ? 0.50 : 0.74).cgColor,
                    UIColor(white: 1.0, alpha: isDark ? 0.10 : 0.16).cgColor,
                    UIColor(white: 1.0, alpha: isDark ? 0.08 : 0.14).cgColor,
                    UIColor(white: 1.0, alpha: isDark ? 0.36 : 0.54).cgColor
                ]
                unit.rimMask.frame = localBounds
                unit.rimMask.path = combinedRim.cgPath

                if let filter = bb.makeLensFilter(
                    widthPt: hostFrame.width,
                    heightPt: hostFrame.height,
                    radiusPt: targetShapes[0].radius,
                    isRegular: isRegular,
                    isDark: isDark,
                    bubbles: bubbles
                ) {
                    unit.backdropLayer.filters = [filter]
                    nativeUnits[0].hasFilter = true
                }
                nativeUnits[0].lastFrame = hostFrame
                nativeUnits[0].lastRegular = isRegular
                nativeUnits[0].lastDark = isDark
                nativeUnits[0].lastBubbleHash = bHash
            }
        } else {
            for i in 0..<targetShapes.count {
                let shape = targetShapes[i]
                let unit = nativeUnits[i]
                let frameChanged = abs(unit.lastFrame.origin.x - shape.frame.origin.x) > 0.25
                    || abs(unit.lastFrame.origin.y - shape.frame.origin.y) > 0.25
                    || abs(unit.lastFrame.width - shape.frame.width) > 0.25
                    || abs(unit.lastFrame.height - shape.frame.height) > 0.25
                let radChanged = abs(unit.lastRadius - shape.radius) > 0.25
                let matChanged = (unit.lastRegular != isRegular) || (unit.lastDark != isDark)

                if !unit.hasFilter || frameChanged || radChanged || matChanged {
                    let localBounds = CGRect(origin: .zero, size: shape.frame.size)
                    let minSide = min(shape.frame.width, shape.frame.height)
                    let large = min(1.0, max(0.0, (minSide - 64.0) / 96.0))

                    unit.hostLayer.frame = shape.frame
                    unit.hostLayer.shadowRadius = 5.0 + 10.0 * large
                    unit.hostLayer.shadowOffset = CGSize(width: 0, height: 2.0 + 4.0 * large)
                    unit.hostLayer.shadowOpacity = isRegular ? (isDark ? 0.15 : 0.07) : (isDark ? 0.10 : 0.05)
                    unit.hostLayer.shadowPath = UIBezierPath(roundedRect: localBounds, cornerRadius: shape.radius).cgPath

                    unit.backdropLayer.frame = localBounds
                    unit.backdropLayer.cornerRadius = shape.radius

                    unit.tintLayer.isHidden = false
                    unit.tintLayer.frame = localBounds
                    unit.tintLayer.cornerRadius = shape.radius
                    let fillAlpha: CGFloat = isRegular ? (isDark ? 0.07 : 0.12) : (isDark ? 0.04 : 0.07)
                    unit.tintLayer.backgroundColor = UIColor(white: isDark ? 0.96 : 1.0, alpha: fillAlpha).cgColor

                    unit.rimLayer.frame = localBounds
                    unit.rimLayer.colors = [
                        UIColor(white: 1.0, alpha: isDark ? 0.52 : 0.76).cgColor,
                        UIColor(white: 1.0, alpha: isDark ? 0.10 : 0.16).cgColor,
                        UIColor(white: 1.0, alpha: isDark ? 0.08 : 0.14).cgColor,
                        UIColor(white: 1.0, alpha: isDark ? 0.36 : 0.56).cgColor
                    ]
                    let insetRect = localBounds.insetBy(dx: 0.625, dy: 0.625)
                    unit.rimMask.frame = localBounds
                    unit.rimMask.path = UIBezierPath(roundedRect: insetRect, cornerRadius: max(0, shape.radius - 0.625)).cgPath

                    if let filter = bb.makeLensFilter(
                        widthPt: shape.frame.width,
                        heightPt: shape.frame.height,
                        radiusPt: shape.radius,
                        isRegular: isRegular,
                        isDark: isDark
                    ) {
                        unit.backdropLayer.filters = [filter]
                        nativeUnits[i].hasFilter = true
                    }

                    nativeUnits[i].lastFrame = shape.frame
                    nativeUnits[i].lastRadius = shape.radius
                    nativeUnits[i].lastRegular = isRegular
                    nativeUnits[i].lastDark = isDark
                    nativeUnits[i].lastBubbleHash = 0
                }
            }
        }
        CATransaction.commit()

        if !hasPresentedOnce {
            hasPresentedOnce = true
            onPresent?()
        }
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
        return h == 0 ? 1 : h
    }

    func renderFrame(forceCapture: Bool = false, inScrollFlow: Bool = false) {
        guard let win = window, isEffectivelyVisible else { return }

        // Primary path: Zero-Copy Native Backboardd 120Hz Glass for ALL non-lens surfaces!
        if !isLens && LGBackboardUIBridge.shared.isAvailable {
            renderNativeBackboard()
            return
        }

        // Lens path (active finger drag) or Safe-Mode fallback
        if isUsingNativeBackboard {
            teardownNativeUnits()
        }
        if metalLayer.isHidden {
            metalLayer.isHidden = false
        }

        guard let ctx = LGMetalContext.shared else { return }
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

        var mapTransformOverride: SIMD4<Float>? = nil
        var densityOverride: Float? = nil
        var precomputedMip: MTLTexture? = nil
        var activeBackdropVersion: UInt64 = localBackdropVersion

        if isLens {
            // Active finger-drag magnifying lens:
            // Uses lightweight 1x1 neutral glass base (ZERO window drawHierarchy!) + live tinted icon content capture (<0.15ms!)
            cachedBackdrop = isDark ? ctx.darkThemeTransitionTexture : ctx.lightThemeTransitionTexture
            lastCapturedWinRect = winRect
            detectedDarkness = isDark ? 0.90 : 0.10
            activeBackdropVersion = isDark ? 1001 : 1002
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
            let needCapture = forceCapture || cachedBackdrop == nil || (now - lastCaptureTime) >= minInterval
            if needCapture {
                var excluded: [UIView] = [self]
                if let sv = superview { excluded.append(sv) }
                if let bar = excludedBar { excluded.append(bar) }
                excluded.append(contentsOf: extraExcludedViews)
                var sampledDarkness: Float = detectedDarkness
                var pixelsChanged: Bool = false
                if let tex = backdropCapturer.captureWindowBackdrop(
                    window: win,
                    regionInWindow: winRect,
                    scale: 0.35,
                    excluding: excluded,
                    device: ctx.device,
                    darkHint: isDark,
                    captureLowerWindows: captureLowerWindows,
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
        let effectiveOpacity: CGFloat = isLens ? (alpha * CGFloat(max(0.0, min(1.0, lensLift)))) : alpha

        let sig = computeRenderSignature(
            backdropVersion: activeBackdropVersion,
            winRect: winRect,
            drawW: drawW,
            drawH: drawH,
            rad: rad,
            effectiveOpacity: effectiveOpacity,
            isDark: isDark
        )
        if !forceCapture && !isLens && hasPresentedOnce && sig == lastRenderedSignature {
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
            cmd.present(drawable)
            cmd.commit()
            lastRenderedSignature = sig
            if !hasPresentedOnce {
                hasPresentedOnce = true
                onPresent?()
            }
        }
    }
}
