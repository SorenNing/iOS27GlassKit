import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass Metal replacement for GlassEditMenu (text selection / copy-paste bar).
/// Uses the exact upstream `@glass-hq/liquid-glass` recipe with cross-window backdrop capture and strictly preserves UIKit's native animations.
@objc(I27EMMenuGlassPlatterView)
final class I27EMMenuGlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var lastDark: Bool?
    private var lastAppliedBounds: CGRect = .zero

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

        surface.paddingPt = 16.0
        surface.autoLiveBackdrop = false
        surface.captureLowerWindows = true
        surface.cornerRadiusValue = -1.0 // capsule edit menu bar
        surface.alpha = 1.0
        addSubview(surface)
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
        if surface.excludedBar == nil { surface.excludedBar = superview }
        let resized = (surface.frame != bounds)
        if resized {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.frame = bounds
            surface.cornerRadiusValue = -1.0
            CATransaction.commit()
        }
        if resized || bounds != lastAppliedBounds {
            lastAppliedBounds = bounds
            surface.renderFrame(forceCapture: false)
        }
    }
}
