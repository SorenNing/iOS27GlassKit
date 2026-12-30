import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass Metal replacement for SystemGlass (NavigationBar buttons, Toolbars,
/// Safari bar, Search bars, App Library).
/// Uses per-window shared backdrop & precomputed blur-pyramid pooling (`useSharedWindowBackdrop = true`)
/// plus compact 12pt padding and exact upstream `@glass-hq/liquid-glass` optical recipes for zero-heat smoothness.
@objc(I27GSGlassPlatterView)
public final class I27GSGlassPlatterView: UIView {
    @objc dynamic var featureModule: Int = 0 {
        didSet {
            surface.featureModule = LGFeatureModule(rawValue: featureModule) ?? .systemGlass
        }
    }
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

        surface.featureModule = .systemGlass
        surface.paddingPt = 12.0
        surface.autoLiveBackdrop = true
        surface.useSharedWindowBackdrop = true
        surface.cornerRadiusValue = cornerRadius
        surface.alpha = 1.0
        addSubview(surface)
        applyTransparency()
    }

    private func applyTransparency() {
        // Keep surface.alpha strictly at 1.0 (upstream @glass-hq/liquid-glass invariant)
        surface.alpha = 1.0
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
            lastAppliedBounds = .zero
        }
    }

    private func findExcludedBarHost() -> UIView? {
        var cur = superview
        var steps = 0
        while let v = cur, steps < 8 {
            if v is UIWindow { break }
            if v is UINavigationBar || v is UIToolbar || v is UISearchBar {
                return v
            }
            let cname = NSStringFromClass(type(of: v))
            if cname.contains("SFCapsuleCollectionView")
                || cname.contains("GSSafariBarHost")
                || cname.contains("TabOverviewToolbar")
                || cname.contains("GSUNavPillsHost") {
                return v
            }
            cur = v.superview
            steps += 1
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
            surface.renderFrame(forceCapture: false)
        }
    }
}
