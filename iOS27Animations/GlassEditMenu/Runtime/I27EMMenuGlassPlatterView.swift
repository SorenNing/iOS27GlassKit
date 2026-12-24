import UIKit
import QuartzCore

/// 100% @glass-hq/liquid-glass Metal replacement for GlassEditMenu (text selection / copy-paste bar).
/// Uses the exact upstream `@glass-hq/liquid-glass` recipe (`alpha = 1.0`) + cross-window backdrop capture +
/// 1:1 `controls/morph.ts` 120Hz open & close liquid droplet morph animations.
@objc(I27EMMenuGlassPlatterView)
final class I27EMMenuGlassPlatterView: UIView {
    private let surface = LGGlassSurface(frame: .zero)
    private var morphAnimator: LGMenuMorphAnimator?
    private var lastDark: Bool?
    private var lastAppliedBounds: CGRect = .zero
    private var hasPlayedOpen = false
    private var didLaunchCloseOverlay = false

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
        surface.allowZeroAlphaPrewarm = true
        surface.syncPresentNextFrame = true
        surface.cornerRadiusValue = -1.0 // capsule edit menu bar
        surface.alpha = 1.0
        addSubview(surface)

        morphAnimator = LGMenuMorphAnimator(host: self, surface: surface)
    }

    func setMenuAppearance(dark: Bool) {
        guard lastDark != dark else { return }
        lastDark = dark
        overrideUserInterfaceStyle = dark ? .dark : .light
        surface.overrideUserInterfaceStyle = dark ? .dark : .light
        surface.syncPresentNextFrame = true
        surface.invalidateBackdrop()
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil, window != nil, hasPlayedOpen, !didLaunchCloseOverlay, !bounds.isEmpty {
            didLaunchCloseOverlay = true
            let srcWinRect = morphAnimator?.lastSourceWindowRect ?? .zero
            morphAnimator?.stop()
            LGMenuCloseMorphOverlay.launch(
                from: self,
                menuContainer: superview,
                cornerRadius: min(bounds.width, bounds.height) * 0.5,
                sourceWindowRect: srcWinRect
            )
        }
        super.willMove(toWindow: newWindow)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            didLaunchCloseOverlay = false
            surface.excludedBar = superview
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
        surface.cornerRadiusValue = -1.0
        CATransaction.commit()
        lastAppliedBounds = bounds

        let srcLocal = LGTouchAnchorTracker.shared.recentSourceRect(convertedTo: self)
        morphAnimator?.playOpen(
            bounds: bounds,
            cornerRadius: min(bounds.width, bounds.height) * 0.5,
            sourceLocalRect: srcLocal
        )
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            surface.syncPresentNextFrame = true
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
            if morphAnimator?.isRunning == true {
                morphAnimator?.updateResizedBounds(bounds, cornerRadius: min(bounds.width, bounds.height) * 0.5)
            } else {
                surface.syncPresentNextFrame = true
                surface.renderFrame(forceCapture: true)
            }
        }
    }
}
