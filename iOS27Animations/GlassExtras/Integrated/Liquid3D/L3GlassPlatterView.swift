import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass Metal replacement for Glass3D (3D Touch / ContextMenu / "..." popup panels).
/// Uses the exact upstream `@glass-hq/liquid-glass` recipe with cross-window backdrop capture and strictly preserves
/// UIKit's native open/collapse animations from the trigger button without overriding `self.transform`.
public final class L3GlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var lastAppliedBounds: CGRect = .zero

    var transparency: CGFloat = 25 {
        didSet {
            // Keep surface.alpha strictly at 1.0 (upstream @glass-hq/liquid-glass invariant):
            // lowering view alpha bleeds sharp unblurred text directly through the glass surface.
            surface.alpha = 1.0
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

        surface.paddingPt = 24.0
        surface.autoLiveBackdrop = false
        surface.captureLowerWindows = true
        surface.cornerRadiusValue = cornerRadius
        surface.alpha = 1.0
        addSubview(surface)
    }

    private func findExcludedMenuHost() -> UIView? {
        var cur = superview
        var best: UIView? = superview
        var steps = 0
        while let v = cur, steps < 5 {
            if v is UIWindow { break }
            let cname = NSStringFromClass(type(of: v))
            if cname.contains("ContextMenuListView") || cname.contains("ContextMenuView") || cname.contains("PopoverView") {
                best = v
                break
            }
            best = v
            cur = v.superview
            steps += 1
        }
        return best
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            surface.excludedBar = findExcludedMenuHost()
            surface.invalidateBackdrop()
            // Re-capture once after native open spring settles so backdrop aligns cleanly with final resting frame
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
                guard let self, self.window != nil, !self.isHidden, !self.bounds.isEmpty else { return }
                self.surface.invalidateBackdrop()
            }
        } else {
            surface.pauseRendering()
            lastAppliedBounds = .zero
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
            surface.excludedBar = findExcludedMenuHost()
        }
        let resized = (surface.frame != bounds)
        if resized {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surface.frame = bounds
            surface.cornerRadiusValue = max(0.0, cornerRadius)
            CATransaction.commit()
        }
        if resized || bounds != lastAppliedBounds {
            lastAppliedBounds = bounds
            surface.renderFrame(forceCapture: false)
        }
    }
}
