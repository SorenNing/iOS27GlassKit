import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass replacement for GlassEditMenu (text selection / copy-paste bar).
/// Uses native backboardd 120Hz zero-copy Liquid Glass + container-level 1:1 `controls/morph.ts` animation.
@objc(I27EMMenuGlassPlatterView)
final class I27EMMenuGlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var morphAnimator: LGMenuMorphAnimator?
    private var lastDark: Bool?
    private var lastAppliedBounds: CGRect = .zero
    private var hasPlayedOpen = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isUserInteractionEnabled = false

        surface.featureModule = .editMenu
        surface.paddingPt = 16.0
        surface.autoLiveBackdrop = false
        surface.captureLowerWindows = true
        surface.allowZeroAlphaPrewarm = true
        surface.cornerRadiusValue = -1.0 // capsule edit menu bar
        surface.alpha = 1.0
        addSubview(surface)

        morphAnimator = LGMenuMorphAnimator(platterHost: self, surface: surface)
    }

    func setMenuAppearance(dark: Bool) {
        guard lastDark != dark else { return }
        lastDark = dark
        overrideUserInterfaceStyle = dark ? .dark : .light
        surface.overrideUserInterfaceStyle = dark ? .dark : .light
        surface.invalidateBackdrop()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            surface.excludedBar = superview
            if !bounds.isEmpty {
                startOpenMorphIfNeeded()
            }
        } else {
            morphAnimator?.stop(resetTransforms: true)
            surface.pauseRendering()
            lastAppliedBounds = .zero
            hasPlayedOpen = false
        }
    }

    private func startOpenMorphIfNeeded() {
        guard !hasPlayedOpen, window != nil, !bounds.isEmpty else { return }
        hasPlayedOpen = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = bounds
        surface.cornerRadiusValue = -1.0
        CATransaction.commit()
        lastAppliedBounds = bounds
        surface.renderFrame(forceCapture: true)

        if let container = superview {
            morphAnimator?.playOpen(
                container: container,
                bounds: bounds,
                cornerRadius: min(bounds.width, bounds.height) * 0.5
            )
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
        if surface.excludedBar == nil { surface.excludedBar = superview }
        let resized = (surface.frame != bounds)
        if resized {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.frame = bounds
            surface.cornerRadiusValue = -1.0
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
