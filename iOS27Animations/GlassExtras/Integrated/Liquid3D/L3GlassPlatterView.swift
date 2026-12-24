import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass Metal replacement for Glass3D (3D Touch / ContextMenu / "..." popup panels).
/// Uses the exact upstream `@glass-hq/liquid-glass` recipe (`alpha = 1.0`) + cross-window backdrop capture +
/// 1:1 `controls/morph.ts` 120Hz open & close liquid droplet morph animations from the real trigger button/icon.
public final class L3GlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var morphAnimator: LGMenuMorphAnimator?
    private var lastAppliedBounds: CGRect = .zero
    private var hasPlayedOpen = false
    private var didLaunchCloseOverlay = false

    var transparency: CGFloat = 25 {
        didSet {
            // Keep surface.alpha strictly at 1.0 (upstream @glass-hq/liquid-glass invariant)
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
        surface.allowZeroAlphaPrewarm = true
        surface.syncPresentNextFrame = true
        surface.cornerRadiusValue = cornerRadius
        surface.alpha = 1.0
        addSubview(surface)

        morphAnimator = LGMenuMorphAnimator(host: self, surface: surface)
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

    @objc(i27lg_triggerCloseMorph)
    public func triggerCloseMorph() {
        guard window != nil, hasPlayedOpen, !didLaunchCloseOverlay, !bounds.isEmpty else { return }
        didLaunchCloseOverlay = true
        let srcWinRect = morphAnimator?.lastSourceWindowRect ?? .zero
        morphAnimator?.stop()
        LGMenuCloseMorphOverlay.launch(
            from: self,
            menuContainer: findExcludedMenuHost(),
            cornerRadius: max(0.0, cornerRadius),
            sourceWindowRect: srcWinRect
        )
    }

    public override func willMove(toWindow newWindow: UIWindow?) {
        // Fallback if a custom popover dismisses without _UIContextMenuUIController
        if newWindow == nil {
            triggerCloseMorph()
        }
        super.willMove(toWindow: newWindow)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            didLaunchCloseOverlay = false
            surface.excludedBar = findExcludedMenuHost()
            surface.allowZeroAlphaPrewarm = true
            surface.syncPresentNextFrame = true
            if !bounds.isEmpty {
                startOpenMorphIfNeeded()
            }
        } else {
            morphAnimator?.stop()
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
        surface.cornerRadiusValue = max(0.0, cornerRadius)
        CATransaction.commit()
        lastAppliedBounds = bounds

        let srcLocal = LGTouchAnchorTracker.shared.recentSourceRect(convertedTo: self)
        morphAnimator?.playOpen(
            bounds: bounds,
            cornerRadius: max(0.0, cornerRadius),
            sourceLocalRect: srcLocal
        )
        // Re-capture once after native open settles so backdrop matches final resting position cleanly
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
            guard let self, self.window != nil, !self.isHidden, !self.bounds.isEmpty else { return }
            self.surface.invalidateBackdrop()
        }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            surface.syncPresentNextFrame = true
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
        if !hasPlayedOpen && window != nil {
            startOpenMorphIfNeeded()
        } else if resized || bounds != lastAppliedBounds {
            lastAppliedBounds = bounds
            if morphAnimator?.isRunning == true {
                morphAnimator?.updateResizedBounds(bounds, cornerRadius: max(0.0, cornerRadius))
            } else {
                // Submenu unfold/collapse (e.g. Photos "筛选"): re-render synchronously so rows never spill outside glass
                surface.syncPresentNextFrame = true
                surface.renderFrame(forceCapture: true)
            }
        }
    }
}
