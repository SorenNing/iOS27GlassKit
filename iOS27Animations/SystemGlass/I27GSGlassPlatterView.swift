import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass Metal replacement for SystemGlass (NavigationBar buttons, Toolbars,
/// Safari bar, Search bars, App Library). Preserves all mature SystemGlass UIKit/transition hooks
/// while upgrading rendering from legacy UIBlurEffect + CPU rims to 71-field Metal optics at 120Hz.
@objc(I27GSGlassPlatterView)
public final class I27GSGlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var lastAppliedBounds: CGRect = .zero

    var useScrubbedBlur: Bool = true
    var transparency: CGFloat = 25 {
        didSet {
            if transparency != oldValue {
                applyTransparency()
            }
        }
    }

    public var cornerRadius: CGFloat = 20 {
        didSet {
            if cornerRadius != oldValue {
                applyCornerRadius()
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
        applyTransparency()
    }

    private func applyTransparency() {
        let clamped = max(0.0, min(100.0, transparency))
        surface.alpha = max(0.35, 1.0 - clamped * 0.0035)
    }

    private func applyCornerRadius() {
        let minSide = min(bounds.width, bounds.height)
        if minSide > 2 && cornerRadius >= minSide * 0.45 {
            surface.cornerRadiusValue = -1.0 // true capsule
        } else {
            surface.cornerRadiusValue = max(0.0, cornerRadius)
        }
    }

    func strengths(_ glow: Double, _ shade: Double, _ shadow: Double) -> Bool {
        return false
    }

    @discardableResult
    func configure(radius: Double, transparency newTransparency: Double, glow: Double, shade: Double, shadow: Double) -> Bool {
        let newRadius = CGFloat(radius)
        let newTrans = CGFloat(newTransparency)
        var changed = false
        if abs(cornerRadius - newRadius) > 0.25 {
            cornerRadius = newRadius
            changed = true
        }
        if abs(transparency - newTrans) > 0.25 {
            transparency = newTrans
            changed = true
        }
        if changed && window != nil && !bounds.isEmpty {
            surface.renderFrame(forceCapture: false)
        }
        return changed
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            if let host = findExcludedBarHost() {
                surface.excludedBar = host
            }
            applyCornerRadius()
            surface.invalidateBackdrop()
        } else {
            surface.pauseRendering()
        }
    }

    private func findExcludedBarHost() -> UIView? {
        var cur = superview
        while let v = cur {
            if v is UINavigationBar || v is UIToolbar || v is UISearchBar {
                return v
            }
            cur = v.superview
        }
        return superview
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
            surface.excludedBar = findExcludedBarHost()
        }
        let resized = (surface.frame != bounds)
        if resized {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.frame = bounds
            CATransaction.commit()
        }
        applyCornerRadius()
        if resized || bounds != lastAppliedBounds {
            lastAppliedBounds = bounds
            DispatchQueue.main.async { [weak self] in
                self?.surface.renderFrame(forceCapture: false)
            }
        }
    }
}
