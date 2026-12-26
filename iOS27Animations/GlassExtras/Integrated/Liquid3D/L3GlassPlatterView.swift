import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass replacement for Glass3D (3D Touch / ContextMenu / "..." popup panels).
/// Uses native backboardd 120Hz zero-copy Liquid Glass (works over Wallpaper/Metal/Photos with 0% CPU)
/// + container-level 1:1 `controls/morph.ts` open & close liquid droplet animations with zero ghosting.
public final class L3GlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var morphAnimator: LGMenuMorphAnimator?
    private var lastAppliedBounds: CGRect = .zero
    private var hasPlayedOpen = false
    private var didTriggerClose = false

    var transparency: CGFloat = 25 {
        didSet {
            // A value of 25 is the original recipe. Only an explicit change
            // moves away from that baseline; never dim the text or controls.
            let amount = min(100, max(0, transparency))
            surface.alpha = amount > 25 ? (100 - amount) / 75 : 1.0
            surface.backgroundColor = .clear
            if amount < 25 {
                let tint = UIColor.secondarySystemBackground.withAlphaComponent((25 - amount) / 25)
                layer.backgroundColor = tint.resolvedColor(with: traitCollection).cgColor
                layer.cornerRadius = cornerRadius
            } else { layer.backgroundColor = nil }
        }
    }

    public var cornerRadius: CGFloat = 20 {
        didSet {
            if abs(cornerRadius - oldValue) > 0.1 {
                surface.cornerRadiusValue = max(0.0, cornerRadius)
                setNeedsLayout()
            }
        }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false

        surface.featureModule = .glass3D
        surface.paddingPt = 20.0
        surface.autoLiveBackdrop = false
        surface.captureLowerWindows = true
        surface.allowZeroAlphaPrewarm = true
        surface.cornerRadiusValue = cornerRadius
        surface.alpha = 1.0
        addSubview(surface)

        morphAnimator = LGMenuMorphAnimator(platterHost: self, surface: surface)
    }

    private func findMenuContainer() -> UIView? {
        var cur = superview
        let best: UIView? = superview
        var steps = 0
        while let v = cur, steps < 4 {
            if v is UIWindow { break }
            let cname = NSStringFromClass(type(of: v))
            if cname.contains("ContextMenuListView") || cname.contains("PopoverView") {
                return v
            }
            cur = v.superview
            steps += 1
        }
        return best
    }

    @objc(i27lg_triggerCloseMorph)
    public func triggerCloseMorph() {
        guard window != nil, hasPlayedOpen, !didTriggerClose else { return }
        didTriggerClose = true
        morphAnimator?.playClose(container: findMenuContainer())
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            didTriggerClose = false
            surface.excludedBar = findMenuContainer()
            if !bounds.isEmpty {
                startOpenMorphIfNeeded()
            }
        } else {
            morphAnimator?.stop(resetTransforms: true)
            surface.pauseRendering()
            lastAppliedBounds = .zero
            hasPlayedOpen = false
            didTriggerClose = false
        }
    }

    func presentMorph(in root: UIView) {
        guard window != nil, LGSurfaceFilter.menusEnabled(), !UIAccessibility.isReduceMotionEnabled else { return }
        if didTriggerClose { didTriggerClose = false; hasPlayedOpen = false }
        startOpenMorphIfNeeded()
        guard hasPlayedOpen, morphAnimator?.isRunning == true else { return }
        // Only remove competing tracks on our own menu, never its parent window.
        for name in ["transform", "position", "bounds"] { root.layer.removeAnimation(forKey: name) }
    }

    private func startOpenMorphIfNeeded() {
        guard !hasPlayedOpen, !didTriggerClose, window != nil, !bounds.isEmpty,
              let container = findMenuContainer(), container.window != nil,
              LGSurfaceFilter.menusEnabled(), !UIAccessibility.isReduceMotionEnabled else { return }
        hasPlayedOpen = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = bounds
        surface.cornerRadiusValue = max(0.0, cornerRadius)
        CATransaction.commit()
        lastAppliedBounds = bounds
        surface.renderFrame(forceCapture: true)

        morphAnimator?.playOpen(container: container, bounds: bounds, cornerRadius: max(0.0, cornerRadius))
        if morphAnimator?.isRunning == true {
            container.layer.removeAnimation(forKey: "transform")
            LGMenuHighlightTracker.attach(to: container)
        }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            surface.invalidateBackdrop()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        if surface.excludedBar == nil {
            surface.excludedBar = findMenuContainer()
        }
        let resized = (surface.frame != bounds)
        if resized {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.frame = bounds
            surface.cornerRadiusValue = max(0.0, cornerRadius)
            CATransaction.commit()
        }
        if !hasPlayedOpen && window != nil {
            startOpenMorphIfNeeded()
        } else if resized || bounds != lastAppliedBounds {
            lastAppliedBounds = bounds
            surface.renderFrame(forceCapture: false)
        }
    }
}
