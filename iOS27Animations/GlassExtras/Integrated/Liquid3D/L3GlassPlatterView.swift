import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass Metal replacement for Glass3D (3D Touch / ContextMenu / "..." popup panels)
/// with 1:1 `controls/panel.ts` `[0.32, 0.8]` spring expansion animation.
public final class L3GlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var animator: LGPanelSpringAnimator?
    private var hasPlayedOpen = false

    var transparency: CGFloat = 25 {
        didSet {
            if transparency != oldValue {
                let clamped = max(0.0, min(100.0, transparency))
                surface.alpha = max(0.35, 1.0 - clamped * 0.0035)
            }
        }
    }

    public var cornerRadius: CGFloat = 20 {
        didSet {
            if cornerRadius != oldValue {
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

        surface.cornerRadiusValue = cornerRadius
        addSubview(surface)
        animator = LGPanelSpringAnimator(target: self, surface: surface)
    }

    public override func didMoveToWindow() {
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

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            surface.invalidateBackdrop()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        if surface.excludedBar == nil { surface.excludedBar = superview }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.frame = bounds
        surface.cornerRadiusValue = max(0.0, cornerRadius)
        CATransaction.commit()
        DispatchQueue.main.async { [weak self] in
            self?.surface.renderFrame(forceCapture: false)
        }
    }
}
