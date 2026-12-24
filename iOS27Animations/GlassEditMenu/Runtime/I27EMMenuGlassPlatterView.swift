import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass Metal replacement for GlassEditMenu (text selection / copy-paste bar)
/// with 1:1 `controls/panel.ts` `[0.32, 0.8]` spring expansion animation.
@objc(I27EMMenuGlassPlatterView)
final class I27EMMenuGlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var animator: LGPanelSpringAnimator?
    private var hasPlayedOpen = false
    private var lastDark: Bool?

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

        surface.cornerRadiusValue = -1.0 // capsule edit menu bar
        addSubview(surface)
        animator = LGPanelSpringAnimator(target: self, surface: surface)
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
            if !hasPlayedOpen {
                hasPlayedOpen = true
                animator?.playOpen()
            }
        } else {
            animator?.cancel()
            surface.pauseRendering()
            hasPlayedOpen = false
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = bounds
        surface.cornerRadiusValue = -1.0
        CATransaction.commit()
        DispatchQueue.main.async { [weak self] in
            self?.surface.renderFrame(forceCapture: false)
        }
    }
}
