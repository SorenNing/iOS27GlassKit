import UIKit
import Metal
import QuartzCore

/// A UIView subclass that renders Liquid Glass effects using Metal.
public class I27TBTheseusView: UIView {

    public var configuration: I27TBTheseusConfiguration = I27TBTheseusConfiguration() {
        didSet {
            if ngSolidSelection { ngUpdateSolidSelection(); return }
            renderer?.updateConfiguration(configuration)
            // The retained fallback is normally hidden. A drag should not
            // rebuild its gradients and blur bookkeeping on each frame.
            if let fallbackView, !fallbackView.isHidden { fallbackView.configure(with: configuration) }
            if oldValue.shape.padding != configuration.shape.padding || oldValue.glassRim != configuration.glassRim {
                setNeedsLayout()
            }
        }
    }

    public var shape: I27TBTheseusShape {
        get { configuration.shape }
        set { configuration.shape = newValue }
    }

    public var blur: I27TBTheseusBlur {
        get { configuration.blur }
        set { configuration.blur = newValue }
    }

    public var refraction: I27TBTheseusRefraction {
        get { configuration.refraction }
        set { configuration.refraction = newValue }
    }

    public var edgeEffects: I27TBTheseusEdgeEffects {
        get { configuration.edgeEffects }
        set { configuration.edgeEffects = newValue }
    }

    public var theme: I27TBTheseusTheme {
        get { configuration.theme }
        set { configuration.theme = newValue }
    }

    public var morph: I27TBTheseusMorphConfiguration {
        get { configuration.morph }
        set { configuration.morph = newValue }
    }

    public var opacity: CGFloat {
        get { configuration.opacity }
        set { configuration.opacity = newValue }
    }

    public weak var sourceView: UIView? {
        didSet {
            renderer?.updateSourceView(sourceView ?? superview)
        }
    }

    /// Called on the main thread once each rendered frame has completed on the
    /// GPU, a vsync before it is on screen.
    var ngOpaqueBackdrop = false
    private var ngWaitingForPresent = false
    private var ngPresented = false
    private var ngBackdropEpoch: UInt64 = 0
    private var ngSolidSelection = false
    private var ngSolidSelectionDark = false

    // Hosted selection is an opaque tint, not another capture of the page.
    // Keep this same view so the pill geometry and motion do not change.
    func ngEnableSolidSelection() {
        guard !ngSolidSelection else { return }
        ngSolidSelection = true
        ngSolidSelectionDark = traitCollection.userInterfaceStyle == .dark
        ngBackdropEpoch &+= 1
        ngWaitingForPresent = false
        renderer?.stopRendering()
        renderer = nil
        providesCaptureSnapshot = false
        captureSnapshotOverride = nil
        sourceView = nil
        fallbackView?.isHidden = true
        metalLayerView?.isHidden = true
        ngUpdateSolidSelection()
    }

    func ngSetSolidSelectionTone(dark: Bool, animated: Bool) {
        guard ngSolidSelection, ngSolidSelectionDark != dark else { return }
        ngSolidSelectionDark = dark
        ngUpdateSolidSelection(animated: animated)
    }

    private func ngUpdateSolidSelection(animated: Bool = false) {
        let tone: CGFloat = ngSolidSelectionDark ? 0.26 : 0.88
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let fill = UIColor(white: tone, alpha: 1)
        let previous = layer.presentation()?.backgroundColor ?? layer.backgroundColor
        let changed = backgroundColor != fill
        backgroundColor = fill
        layer.cornerRadius = shape.cornerRadius
        if changed, let previous, animated, window != nil {
            let fade = CABasicAnimation(keyPath: "backgroundColor")
            fade.fromValue = previous
            fade.toValue = fill.cgColor
            fade.duration = I27TBTabPresentation.appearanceDuration
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(fade, forKey: "ngPillAppearance")
        }
        CATransaction.commit()
    }
    var ngNonblockingRendering = false
    private var ngBackdropHeld = false

    func ngHoldBackdrop(_ held: Bool) {
        guard ngBackdropHeld != held else { return }
        ngBackdropHeld = held
        renderer?.ngBackdropHeld = held
        if !held {
            renderer?.setNeedsRender()
            if ngAppearancePending { ngCheckPlatterAppearance(ngAppearanceGate.generation, retries: 2) }
        }
    }
    var ngCaptureScale: CGFloat = 1 { didSet { renderer?.ngCaptureScale = ngCaptureScale } }
    var ngIsReparenting = false
    var ngLensFrame: CGRect? { didSet { renderer?.ngLensFrame = ngLensFrame } }
    var ngLensBoxSize: CGSize? { didSet { renderer?.ngLensBoxSize = ngLensBoxSize } }
    var ngBackdropBlurRadius: CGFloat = 0 { didSet { renderer?.ngBackdropBlurRadius = ngBackdropBlurRadius } }
    var ngBackdropOverlay: ((CGContext, UIView) -> Void)? { didSet { renderer?.ngBackdropOverlay = ngBackdropOverlay } }
    var ngBackdropStripRegion: (() -> CGRect?)? { didSet { renderer?.ngBackdropStripRegion = ngBackdropStripRegion } }
    var ngBackdropOverlaySignature: (() -> Int)? { didSet { renderer?.ngBackdropOverlaySignature = ngBackdropOverlaySignature } }
    var ngItemLayerSignature: (() -> Int)? { didSet { renderer?.ngItemLayerSignature = ngItemLayerSignature } }
    func ngInvalidateBackdropStrip() { renderer?.invalidateBackdropStrip() }
    func ngInvalidateItemCache() { renderer?.invalidateItemCache() }
    var ngFrostedPlatter = false
    private let ngAppearanceImage = CALayer()
    private var ngAppearanceSnapshot: CGImage?
    private var ngAppearanceReveal: ((Bool) -> Void)?
    private var ngAppearanceGate = I27TBTabAppearanceGate()
    private var ngAppearancePending = false

    // Ordinary page switches leave the already-mounted frosted surface and
    // its feathered edge alone. Only theme switches cross-fade old optics.
    @discardableResult
    func ngRefreshPlatter(crossfade: Bool, onReveal: ((Bool) -> Void)? = nil) -> Bool {
        guard !ngSolidSelection else { return false }
        ngBackdropEpoch &+= 1
        var held = false
        if crossfade, ngPresented, !isUsingFallback, let renderer, let metal = metalLayerView,
           let image = captureSnapshot ?? ngAppearanceSnapshot,
           !bounds.isEmpty, !metal.isHidden {
            let generation = ngAppearanceGate.begin()
            renderer.ngAppearanceTicket = nil
            renderer.ngVisiblePresent = nil
            held = true
            ngAppearancePending = true
            // Reversing a theme during the fade must not restore its cover to 100%.
            let shownOpacity = ngAppearanceImage.superlayer == nil ? 1
                : (ngAppearanceImage.presentation()?.opacity ?? ngAppearanceImage.opacity)
            let coverImage = ngAppearanceImage.superlayer == nil ? image : (ngAppearanceSnapshot ?? image)
            ngAppearanceSnapshot = coverImage
            ngAppearanceReveal = onReveal
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            ngAppearanceImage.removeAllAnimations()
            ngAppearanceImage.frame = captureSnapshotFrame
            ngAppearanceImage.contentsGravity = .resize
            ngAppearanceImage.contents = coverImage
            ngAppearanceImage.opacity = shownOpacity
            if ngAppearanceImage.superlayer == nil { layer.insertSublayer(ngAppearanceImage, above: metal.layer) }
            CATransaction.commit()
            ngCheckPlatterAppearance(generation, retries: 2)
        } else if onReveal != nil {
            ngClearPlatterAppearance(notify: false)
        }
        captureSnapshot = nil
        captureSnapshotOverride = nil
        ngConfigurePresentCallback()
        applySnapshotSetting()
        renderer?.setNeedsRender()
        return held
    }

    // Called only after the tab bar has installed the new palette in its renderer.
    func ngPreparePlatterAppearance(dark: Bool) {
        guard ngAppearancePending, let renderer else { return }
        renderer.ngAppearanceTicket = ngAppearanceGate.prepare(dark: dark)
        renderer.ngVisiblePresent = { [weak self] shown in self?.ngFinishPlatterAppearance(shown) }
        renderer.setNeedsRender()
    }

    @objc private func ngPlatterBecameActive() {
        guard ngAppearancePending, window != nil else { return }
        renderer?.setNeedsRender()
        ngCheckPlatterAppearance(ngAppearanceGate.generation, retries: 2)
    }

    private func ngCheckPlatterAppearance(_ generation: UInt64, retries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.ngAppearancePending, self.ngAppearanceGate.generation == generation,
                  !self.ngBackdropHeld, UIApplication.shared.applicationState == .active else { return }
            self.renderer?.setNeedsRender()
            if retries > 0 {
                self.ngCheckPlatterAppearance(generation, retries: retries - 1)
            } else {
                // Lost drawable: use the existing real material fallback, not a
                // success callback for a frame that never reached display.
                self.ngPresented = false
                self.ngPrepareReplacement()
                self.ngClearPlatterAppearance()
            }
            // When inactive, the renderer requests a fresh frame on activation.
        }
    }

    private func ngFinishPlatterAppearance(_ ticket: I27TBTabAppearanceTicket) {
        guard UIApplication.shared.applicationState == .active,
              ngAppearancePending, ngAppearanceGate.accept(ticket) else { return }
        let generation = ticket.generation
        ngAppearancePending = false
        renderer?.ngAppearanceTicket = nil
        renderer?.ngVisiblePresent = nil
        let reveal = ngAppearanceReveal
        ngAppearanceReveal = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.ngAppearanceGate.generation == generation else { return }
            self.ngAppearanceImage.removeFromSuperlayer()
            self.ngAppearanceImage.contents = nil
            self.ngAppearanceSnapshot = nil
        }
        let visibleOpacity = ngAppearanceImage.presentation()?.opacity ?? ngAppearanceImage.opacity
        ngAppearanceImage.opacity = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = visibleOpacity
        fade.toValue = 0
        fade.duration = I27TBTabPresentation.appearanceDuration
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ngAppearanceImage.add(fade, forKey: "ngAppearance")
        CATransaction.commit()
        reveal?(true)
    }

    private func ngClearPlatterAppearance(notify: Bool = true) {
        ngAppearanceGate.begin()
        ngAppearancePending = false
        renderer?.ngAppearanceTicket = nil
        renderer?.ngVisiblePresent = nil
        ngAppearanceImage.removeAllAnimations()
        ngAppearanceImage.removeFromSuperlayer()
        ngAppearanceImage.contents = nil
        ngAppearanceSnapshot = nil
        let reveal = ngAppearanceReveal
        ngAppearanceReveal = nil
        if notify { reveal?(false) }
    }

    func ngPrepareReplacement() {
        guard !ngSolidSelection else { return }
        ngWaitingForPresent = !ngPresented
        guard ngWaitingForPresent else { return }
        if fallbackView == nil {
            let fallback = I27TBVisualEffectFallbackView()
            fallback.isUserInteractionEnabled = false
            fallback.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            fallback.frame = bounds
            insertSubview(fallback, at: 0)
            fallbackView = fallback
        }
        fallbackView?.ngFrostedPlatter = ngFrostedPlatter
        fallbackView?.configure(with: configuration)
        fallbackView?.updateForTraitCollection(traitCollection)
        fallbackView?.isHidden = false
        // Keep acquiring drawables while masking the stale texture on screen.
        if ngOpaqueBackdrop { metalLayerView?.alpha = 0 }
        ngConfigurePresentCallback()
    }

    private func ngConfigurePresentCallback() {
        if ngWaitingForPresent || onPresent != nil {
            let epoch = ngBackdropEpoch
            renderer?.onPresent = { [weak self] in
                guard let self, self.ngBackdropEpoch == epoch, !self.isUsingFallback else { return }
                self.ngFramePresented()
            }
        } else { renderer?.onPresent = nil }
    }

    private func ngFramePresented() {
        ngPresented = true
        ngWaitingForPresent = false
        if !isUsingFallback {
            UIView.performWithoutAnimation {
                metalLayerView?.alpha = 1
                fallbackView?.isHidden = true
            }
        }
        onPresent?()
        ngConfigurePresentCallback()
    }

    public var onPresent: (() -> Void)? {
        didSet { ngConfigurePresentCallback() }
    }

    /// Keeps a copy of each rendered frame so another glass view capturing
    /// the tree sees this one as rendered, not as a flat veil.
    public var providesCaptureSnapshot: Bool = false {
        didSet { applySnapshotSetting() }
    }

    private(set) var captureSnapshot: CGImage?

    /// What a capture shows in this view's place instead of the bare
    /// snapshot, with its frame in this view's coordinates.
    var captureSnapshotOverride: (image: CGImage, frame: CGRect)?

    /// Called on the main thread whenever `captureSnapshot` is replaced.
    var snapshotDidUpdate: (() -> Void)?

    /// Average colour of the last rendered frame around the centre; nil until a snapshot exists.
    var renderedCenterColor: UIColor? {
        if ngSolidSelection { return backgroundColor }
        guard let snapshot = captureSnapshot else { return nil }
        let side = 8
        let rect = CGRect(x: snapshot.width / 2 - side / 2, y: snapshot.height / 2 - side / 2, width: side, height: side)
        guard let patch = snapshot.cropping(to: rect),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return nil }
        context.draw(patch, in: CGRect(x: 0, y: 0, width: side, height: side))
        let bytes = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
        var sums = [CGFloat](repeating: 0, count: 4)
        for index in 0..<(side * side) {
            for channel in 0..<4 { sums[channel] += CGFloat(bytes[index * 4 + channel]) }
        }
        let count = CGFloat(side * side) * 255
        let alpha = max(sums[3] / count, 0.001)
        return UIColor(red: sums[0] / count / alpha, green: sums[1] / count / alpha, blue: sums[2] / count / alpha, alpha: 1)
    }

    var backdropLuminance: CGFloat? {
        renderer?.lastBackdropColor?.luminance
    }

    var captureSnapshotFrame: CGRect {
        let padding = configuration.drawPadding(for: bounds.size)
        return bounds.insetBy(dx: -padding.x, dy: -padding.y)
    }

    private func applySnapshotSetting() {
        metalLayer?.framebufferOnly = !providesCaptureSnapshot
        renderer?.keepsSnapshot = providesCaptureSnapshot
        let epoch = ngBackdropEpoch
        renderer?.onSnapshot = providesCaptureSnapshot ? { [weak self] image in
            guard let self, self.ngBackdropEpoch == epoch else { return }
            self.captureSnapshot = image
            self.snapshotDidUpdate?()
        } : nil
        if providesCaptureSnapshot {
            renderer?.setNeedsRender()
        } else {
            captureSnapshot = nil
        }
    }

    /// Called right before and right after this view captures its backdrop.
    var captureWillBegin: (() -> Void)? {
        didSet { renderer?.willCapture = captureWillBegin }
    }

    var captureDidEnd: (() -> Void)? {
        didSet { renderer?.didCapture = captureDidEnd }
    }

    /// Draws the layer a lens chain bends and composites over the glass, in
    /// the source view's coordinates.
    var captureItemLayer: ((CGContext, UIView) -> Void)? {
        didSet { renderer?.drawItemLayer = captureItemLayer }
    }

    public var continuousUpdate: Bool = false {
        didSet {
            renderer?.continuousUpdate = continuousUpdate
        }
    }

    /// Views hidden from the backdrop capture besides this view, weakly held. A
    /// component whose chrome is a TheseusView passes its own subtree here.
    public func setCaptureExcludedViews(_ views: [UIView]) {
        captureExclusions.removeAllObjects()
        views.forEach { captureExclusions.add($0) }
        syncCaptureExclusions()
    }

    private let captureExclusions = NSHashTable<UIView>.weakObjects()

    private func syncCaptureExclusions() {
        guard let renderer = renderer else { return }
        renderer.extraExcludedViews.removeAllObjects()
        captureExclusions.allObjects.forEach { renderer.extraExcludedViews.add($0) }
    }

    public var isRendering: Bool {
        renderer?.isRendering ?? false
    }

    public var currentQuality: I27TBQualityLevel {
        renderer?.currentQuality ?? .medium
    }

    private var renderer: I27TBTheseusRenderer?
    private var fallbackView: I27TBVisualEffectFallbackView?
    private var isUsingFallback: Bool = false
    private var metalLayerView: UIView?

    // Hierarchy moves and backend switches must not restart a renderer the owner paused.
    private var isRenderPausedByOwner: Bool = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    public convenience init(configuration: I27TBTheseusConfiguration) {
        self.init(frame: .zero)
        self.configuration = configuration
    }

    private func commonInit() {
        clipsToBounds = false
        backgroundColor = .clear
        isOpaque = false

        let metalContainer = I27TBMetalLayerView()
        metalContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        metalContainer.frame = bounds
        addSubview(metalContainer)
        metalLayerView = metalContainer

        let metalLayer = metalContainer.metalLayer
        metalLayer.masksToBounds = false
        metalLayer.isOpaque = false
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.contentsScale = UIScreen.main.scale
        metalLayer.contentsGravity = .resize

        metalLayer.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "contentsScale": NSNull()
        ]

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsDidChange),
            name: I27TBTheseusSettings.settingsDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(self, selector: #selector(ngPlatterBecameActive),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func settingsDidChange() {
        updateRenderingMode()
        setNeedsLayout()

        // The Metal renderer observes settings itself; only the fallback needs re-configuring.
        if isUsingFallback {
            fallbackView?.configure(with: configuration)
        }
    }

    public var metalLayer: CAMetalLayer? {
        (metalLayerView as? I27TBMetalLayerView)?.metalLayer
    }

    public override func didMoveToSuperview() {
        super.didMoveToSuperview()

        if superview != nil {
            updateRenderingMode()
            if !isUsingFallback && window != nil && !isRenderPausedByOwner {
                setupRenderer()
                startRenderingIfAllowed()
            }
        } else {
            ngClearPlatterAppearance()
            renderer?.stopRendering()
            renderer = nil
        }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()

        if let window = window {
            metalLayer?.contentsScale = window.screen.scale
            if !isUsingFallback && !isRenderPausedByOwner {
                setupRenderer()
                startRenderingIfAllowed()
            }
            renderer?.setNeedsRender()
        } else if !ngIsReparenting {
            renderer?.stopRendering()
        }
    }

    private func startRenderingIfAllowed() {
        guard !isRenderPausedByOwner, window != nil else { return }
        renderer?.startRendering()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()

        fallbackView?.frame = bounds
        if ngAppearanceImage.superlayer != nil { ngAppearanceImage.frame = captureSnapshotFrame }

        guard let metalLayer = metalLayer else { return }

        let scale = metalLayer.contentsScale
        let padding = configuration.drawPadding(for: bounds.size)
        metalLayerView?.frame = bounds.insetBy(dx: -padding.x, dy: -padding.y)
        let paddingX = padding.x * scale
        let paddingY = padding.y * scale
        let drawableSize = CGSize(
            width: (bounds.width * scale + paddingX * 2).rounded(),
            height: (bounds.height * scale + paddingY * 2).rounded()
        )

        if metalLayer.drawableSize != drawableSize {
            metalLayer.drawableSize = drawableSize
            renderer?.setNeedsRender()
        }
    }

    public func invalidateBackground() {
        renderer?.setNeedsRender()
    }

    /// Renders a frame right away instead of at the next display-link tick.
    public func renderNow() {
        renderer?.renderNow()
    }

    /// Hosts the CAMetalLayer; hidden while another glass captures the tree, since
    /// `layer.render` cannot read Metal contents. Nil on the fallback backend.
    var captureMetalHost: UIView? { ngSolidSelection ? nil : metalLayerView }

    /// Flat material stand-in for captures, derived from the shared material model.
    var captureVeilColor: UIColor {
        let isDark: Bool
        if #available(iOS 13.0, *) {
            isDark = traitCollection.userInterfaceStyle == .dark
        } else {
            isDark = configuration.theme.isDark
        }
        let spectrum = I27TBTheseusSettings.shared.tintSpectrum
        let backdropColor = renderer?.lastBackdropColor ?? .grey(isDark ? 0.2 : 0.85)
        let veil = configuration.glassRim.map {
            I27TBTheseusMaterialModel.veilColor(glassRim: $0, isDark: isDark, spectrum: spectrum, backdrop: backdropColor)
        } ?? I27TBTheseusMaterialModel.veilColor(
            configuration: configuration,
            isDark: isDark,
            spectrum: spectrum,
            backdrop: backdropColor
        )
        var tintR: CGFloat = 0, tintG: CGFloat = 0, tintB: CGFloat = 0, tintA: CGFloat = 0
        configuration.theme.tintColor.getRed(&tintR, green: &tintG, blue: &tintB, alpha: &tintA)
        tintA *= min(max(configuration.theme.tintOpacity, 0.0), 1.0)
        let weight = min(max(configuration.theme.surfaceTintWeight, 0.0), 1.0)
        guard tintA * weight > 0.001 else { return veil }
        var veilR: CGFloat = 0, veilG: CGFloat = 0, veilB: CGFloat = 0, veilAlpha: CGFloat = 0
        veil.getRed(&veilR, green: &veilG, blue: &veilB, alpha: &veilAlpha)
        let back = [backdropColor.red, backdropColor.green, backdropColor.blue].map { min(max($0, 0), 1) }
        let veilRGB = [veilR, veilG, veilB]
        let body = (0..<3).map { veilAlpha * veilRGB[$0] + (1 - veilAlpha) * back[$0] }
        let result: [CGFloat]
        if configuration.glassRim != nil {
            let tinted = I27TBTheseusConfiguration.I27TBGlassRim.tintMatrix(red: tintR, green: tintG, blue: tintB, isDark: isDark).apply(body)
            let share = tintA * weight
            result = (0..<3).map { min(max(body[$0] + share * (tinted[$0] - body[$0]), 0), 1) }
        } else {
            result = I27TBTheseusMaterialModel.tinted([tintR, tintG, tintB], alpha: tintA, weight: weight, body: body, model: I27TBTheseusMaterialModel.tintModel(isDark: isDark))
        }
        let share = tintA * weight
        return I27TBTheseusMaterialModel.veil(producing: result, over: back, minimumAlpha: share + veilAlpha * (1 - share))
    }

    /// Pauses Metal rendering to conserve resources when the view is offscreen or hidden.
    public func pauseRendering() {
        isRenderPausedByOwner = true
        renderer?.isPausedExternally = true
        renderer?.stopRendering()
    }

    /// Resumes Metal rendering; a view outside any window stays idle until it enters one.
    public func resumeRendering() {
        isRenderPausedByOwner = false
        if !isUsingFallback && window != nil {
            setupRenderer()
        }
        renderer?.isPausedExternally = false
        startRenderingIfAllowed()
    }

    public func setBlurRadius(_ radius: CGFloat, animated: Bool = false) {
        blur.radius = radius
    }

    public func setSigma(_ sigma: CGFloat) {
        blur.sigma = sigma
        renderer?.configuration.blur.sigma = sigma
    }

    /// Stretch/squish for morph animations; each component is clamped to
    /// 0.05...20 and the shader divides by it.
    public func setMorphScale(_ scale: CGPoint) {
        let I27TBclamped = CGPoint(
            x: min(max(scale.x, 0.05), 20.0),
            y: min(max(scale.y, 0.05), 20.0)
        )
        morph.scale = I27TBclamped
        renderer?.configuration.morph.scale = I27TBclamped
        renderer?.setNeedsRender()
    }

    private func setupRenderer() {
        guard !ngSolidSelection else { return }
        guard renderer == nil, !isUsingFallback else { return }
        guard let metalLayer = metalLayer else { return }

        let effectiveSourceView = sourceView ?? superview
        renderer = I27TBTheseusRenderer(
            metalLayer: metalLayer,
            sourceView: effectiveSourceView
        )
        renderer?.hostView = self
        renderer?.ngNonblockingRendering = ngNonblockingRendering
        renderer?.ngBackdropHeld = ngBackdropHeld
        renderer?.ngCaptureScale = ngCaptureScale
        renderer?.ngLensFrame = ngLensFrame
        renderer?.ngLensBoxSize = ngLensBoxSize
        renderer?.ngBackdropBlurRadius = ngBackdropBlurRadius
        renderer?.ngBackdropOverlay = ngBackdropOverlay
        renderer?.ngBackdropStripRegion = ngBackdropStripRegion
        renderer?.ngBackdropOverlaySignature = ngBackdropOverlaySignature
        renderer?.ngItemLayerSignature = ngItemLayerSignature
        renderer?.configuration = configuration
        renderer?.continuousUpdate = continuousUpdate
        ngConfigurePresentCallback()
        renderer?.willCapture = captureWillBegin
        renderer?.didCapture = captureDidEnd
        renderer?.drawItemLayer = captureItemLayer
        applySnapshotSetting()
        renderer?.isTintDimmed = tintAdjustmentMode == .dimmed
        renderer?.isPausedExternally = isRenderPausedByOwner
        syncCaptureExclusions()
    }

    private func updateRenderingMode() {
        guard !ngSolidSelection else { return }
        let shouldUseFallback = I27TBTheseusSettings.shared.shouldUseFallback

        guard shouldUseFallback != isUsingFallback else { return }

        isUsingFallback = shouldUseFallback

        if shouldUseFallback {
            renderer?.stopRendering()
            renderer = nil
            ngClearPlatterAppearance()
                metalLayerView?.isHidden = true

            if fallbackView == nil {
                let fb = I27TBVisualEffectFallbackView()
                fb.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                fb.frame = bounds
                insertSubview(fb, at: 0)
                fallbackView = fb
            }
            fallbackView?.isHidden = false
            fallbackView?.ngFrostedPlatter = ngFrostedPlatter
            fallbackView?.configure(with: configuration)
            fallbackView?.updateForTraitCollection(traitCollection)
        } else {
            fallbackView?.isHidden = !ngWaitingForPresent

            metalLayerView?.isHidden = false
            setupRenderer()
            startRenderingIfAllowed()
        }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if ngSolidSelection { ngUpdateSolidSelection(); return }
        fallbackView?.updateForTraitCollection(traitCollection)
        renderer?.setNeedsRender()
    }

    /// Sheet dimming: the glass tint desaturates with `tintAdjustmentMode`; the fallback does this itself.
    public override func tintColorDidChange() {
        super.tintColorDidChange()
        renderer?.isTintDimmed = tintAdjustmentMode == .dimmed
    }
}

private class I27TBMetalLayerView: UIView {

    override class var layerClass: AnyClass {
        CAMetalLayer.self
    }

    var metalLayer: CAMetalLayer {
        layer as! CAMetalLayer
    }
}
