import Foundation
import CoreGraphics

struct AutoMask: OptionSet { let rawValue: Int }
class UIColor: NSObject { static let clear = UIColor(); static let blue = UIColor(); static let black = UIColor(); static let white = UIColor() }
class UIImage: NSObject { enum Mode { case alwaysTemplate }; func withRenderingMode(_ mode: Mode) -> UIImage { self } }
struct CAFrameRateRange {
    var minimum: Float
    var maximum: Float
    var preferred: Float?
    init(minimum: Float, maximum: Float, preferred: Float? = nil) {
        self.minimum = minimum; self.maximum = maximum; self.preferred = preferred
    }
}
class CALayer: NSObject {
    var mask: CALayer?
    var frame = CGRect.zero
    var backgroundColor: NSObject?
    var opacity: Float = 1
    var isHidden = false
    weak var superlayer: CALayer?
    func presentation() -> CALayer? { self }
    func animationKeys() -> [String]? { nil }
    func removeAllAnimations() {}
}
extension UIColor { var cgColor: NSObject { self } }
final class CADisplayLink {
    var preferredFramesPerSecond = 60
    var preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
    init(target: Any, selector: Selector) {}
    func add(to: RunLoop, forMode: RunLoop.Mode) {}
    func invalidate() {}
}
enum CATransaction {
    static func begin() {}
    static func commit() {}
    static func setDisableActions(_ v: Bool) {}
}
enum Direction { case leftToRight, rightToLeft }
enum Style { case unspecified, light, dark }
enum Semantic { case unspecified, forceLeftToRight, forceRightToLeft }
enum Idiom { case phone, pad }
class Traits { var userInterfaceIdiom = Idiom.phone; var userInterfaceStyle = Style.light }
class UIGestureRecognizer: NSObject { var isEnabled = true }
class UIView: NSObject {
    var frame = CGRect.zero
    var bounds = CGRect.zero
    var transform = CGAffineTransform.identity
    var alpha: CGFloat = 1
    var isHidden = false
    var isUserInteractionEnabled = true
    var accessibilityElementsHidden = false
    var autoresizingMask: AutoMask = []
    var layer = CALayer()
    weak var superview: UIView?
    weak var window: UIWindow?
    var subviews: [UIView] = []
    var gestureRecognizers: [UIGestureRecognizer]? = nil
    var traitCollection = Traits()
    var effectiveUserInterfaceLayoutDirection = Direction.leftToRight
    var overrideUserInterfaceStyle = Style.unspecified
    var semanticContentAttribute = Semantic.unspecified
    var tintColor: UIColor! = .blue
    func addSubview(_ view: UIView) {
        view.removeFromSuperview()
        subviews.append(view); view.superview = self; view.window = window
    }
    func bringSubviewToFront(_ view: UIView) {
        guard let i = subviews.firstIndex(where: { $0 === view }) else { return }
        subviews.remove(at: i); subviews.append(view)
    }
    func insertSubview(_ view: UIView, aboveSubview sibling: UIView) {
        view.removeFromSuperview()
        let i = subviews.firstIndex(where: { $0 === sibling }) ?? subviews.count-1
        subviews.insert(view, at: min(i+1, subviews.count)); view.superview = self; view.window = window
    }
    func removeFromSuperview() { superview?.subviews.removeAll(where: { $0 === self }); superview = nil; window = nil }
    func convert(_ p: CGPoint, to v: UIView?) -> CGPoint { p }
    func convert(_ r: CGRect, to v: UIView?) -> CGRect { r.offsetBy(dx: frame.minX, dy: frame.minY) }
    func convert(_ r: CGRect, from v: UIView?) -> CGRect { r }
    static func performWithoutAnimation(_ block: () -> Void) { block() }
}
class TheseusView: UIView {
    var continuousUpdate = false
    func pauseRendering() {}
    func resumeRendering() {}
    func ngPrepareReplacement() {}
}
class UIViewController { var viewIfLoaded: UIView? }
class UIWindow: UIView { var rootViewController: UIViewController?; var safeAreaInsets = (bottom: CGFloat(34), top: CGFloat(0)) }
class UIScene: NSObject {
    enum ActivationState { case unattached, foregroundActive, foregroundInactive, background }
    var activationState = ActivationState.foregroundActive
}
class UIWindowScene: UIScene { var windows: [UIWindow] = [] }
class UIScrollView: UIView { var contentOffset = CGPoint.zero }
class UIControl: UIView { var isEnabled = true; var isSelected = false; var nativeTitle: String?; var nativeImage: UIImage?; var accessibilityLabel: String? }
class UITabBarItem: NSObject {
    var title: String?; var image: UIImage?; var selectedImage: UIImage?; var accessibilityLabel: String?
    var badgeValue: String?; var badgeColor: UIColor?; var isEnabled = true
}
class UITabBar: UIView {
    var items: [UITabBarItem]?; var selectedItem: UITabBarItem?; var isCustomizing = false
    var unselectedItemTintColor: UIColor?; var controls: [UIControl]?
}
struct TheseusTabBarItem {
    var icon: UIImage?; var selectedIcon: UIImage?; var title: String?
    var ngLabel: String?; var ngBadge: String?; var ngBadgeColor: UIColor?; var ngEnabled = true
    init(icon: UIImage?, selectedIcon: UIImage?, title: String?) { self.icon = icon; self.selectedIcon = selectedIcon; self.title = title }
}
class TheseusTabBar: UIView {
    weak var ngExcludedBar: UITabBar?
    var ngUseHostPosition = false; var ngHostFrame = CGRect.zero
    var ngGlassDidPresent: (() -> Void)?; var ngActivateNative: ((Int) -> Int?)?
    var items: [TheseusTabBarItem] = []; var selectedIndex = 0
    var barHeight: CGFloat = 63; var preferredItemWidth: CGFloat = 66
    var selectedTintColor = UIColor.blue; var unselectedTintColor = UIColor.clear
    static let nativeUnselectedTint = UIColor.clear
    var ngHostIsInteracting = false
    var ngOnInteractionEnded: (() -> Void)?
    var ngDeferDragActivation = false
    private var ngReparentDepth = 0
    var ngIsReparenting: Bool { ngReparentDepth > 0 }
    var reparentBegins = 0; var reparentEnds = 0
    var prepared = 0; var invalidations = 0
    init(frame: CGRect) { super.init(); self.frame = frame; bounds = CGRect(origin: .zero, size: frame.size) }
    func ngBeginReparenting() { ngReparentDepth += 1; reparentBegins += 1 }
    func ngEndReparenting() { if ngReparentDepth > 0 { ngReparentDepth -= 1 }; reparentEnds += 1 }
    func ngApplyHostFrame(_ f: CGRect) { ngHostFrame = f; frame = f; bounds = CGRect(origin: .zero, size: f.size) }
    func ngPrepareReplacement() { prepared += 1 }
    func ngRefreshItems(_ newItems: [TheseusTabBarItem], changed: [Int]) { items = newItems }
    func ngApplySelection(_ index: Int) { if selectedIndex != index { selectedIndex = index } }
    func ngCancelInteractionIfNeeded() { ngHostIsInteracting = false }
    func ngHealStuckInteraction() { ngHostIsInteracting = false }
    func invalidateBackground() { invalidations += 1 }
}
class UIApplication {
    static let shared = UIApplication()
    enum State { case active, background }
    var applicationState = State.active
    var connectedScenes: Set<UIScene> = []
    var windows: [UIWindow] = []
    static let didBecomeActiveNotification = Notification.Name("active")
    static let didEnterBackgroundNotification = Notification.Name("background")
    static let protectedDataDidBecomeAvailableNotification = Notification.Name("unlock")
}
enum UIAccessibility {
    static var isVoiceOverRunning = false
    static var isReduceTransparencyEnabled = false
    static let voiceOverStatusDidChangeNotification = Notification.Name("voiceover")
    static let reduceTransparencyStatusDidChangeNotification = Notification.Name("transparency")
}
func NGTabResourceBundlePath() -> String? { CommandLine.arguments[1] }
func NGSystemTabControls(_ bar: UITabBar, _ count: Int) -> [UIView]? { bar.controls }
func NGSystemTabButtonTitle(_ control: UIView, _ badge: String?) -> String? {
    guard let control = control as? UIControl else { return nil }
    return control.nativeTitle == badge ? nil : control.nativeTitle
}
func NGSystemTabImageIsVisible(_ image: UIImage?) -> Bool { image != nil }
func NGSystemTabButtonImage(_ control: UIView) -> UIImage? { (control as? UIControl)?.nativeImage }
func NGSystemTabBarIconForTab(_ bar: UITabBar, _ control: UIView, _ index: Int, _ count: Int) -> UIImage? {
    NGSystemTabButtonImage(control)
}
var qqHostMode = false
var qqSecondaryHost: UIView?
var qqPreferredHost: UIView?
var qqTransitionState: Int = 0
var qqSecondaryHidden = false
var qqEffectiveStyleOverride: Style?
var qqSecondaryMaskActive = false
func NGSystemTabIsQQHost() -> Bool { qqHostMode }
func NGSystemTabBarIconForState(_ bar: UITabBar, _ control: UIView, _ index: Int, _ count: Int, _ selected: Bool) -> UIImage? {
    NGSystemTabBarIconForTab(bar, control, index, count)
}
func NGSystemTabBadgeValue(_ bar: UITabBar, _ control: UIView, _ index: Int) -> String? {
    guard let items = bar.items, index >= 0, index < items.count else { return nil }
    return items[index].badgeValue
}
func NGSystemTabSecondaryHostView(_ bar: UITabBar) -> UIView? { qqSecondaryHost }
func NGSystemTabPreferredHostView(_ bar: UITabBar) -> UIView? { qqPreferredHost }
func NGSystemTabTransitionState(_ bar: UITabBar) -> Int { qqTransitionState }
func NGSystemTabSecondaryHidden(_ bar: UITabBar) -> Bool { qqSecondaryHidden }
func NGSystemTabEffectiveStyle(_ bar: UITabBar, _ baseStyle: Style) -> Style { qqEffectiveStyleOverride ?? baseStyle }
func NGSystemTabSyncSecondaryMask(_ bar: UITabBar, _ presented: Bool) { qqSecondaryMaskActive = presented && qqSecondaryHost != nil }
func NGSystemTabControlSelected(_ control: UIView) -> Bool { (control as? UIControl)?.isSelected ?? false }
func NGSystemTabControlEnabled(_ control: UIView) -> Bool { (control as? UIControl)?.isEnabled ?? true }
func NGSystemTabSelectedIndex(_ bar: UITabBar, _ controls: [UIView]) -> Int {
    if let selected = bar.selectedItem, let items = bar.items,
       let index = items.firstIndex(where: { $0 === selected }), index < controls.count { return index }
    for (index, control) in controls.enumerated() where NGSystemTabControlSelected(control) { return index }
    return -1
}
var nativeActivations = 0
var nativeAllowsSelection = true
func NGActivateSystemTabControl(_ bar: UITabBar, _ control: UIView, _ index: Int) -> Bool {
    nativeActivations += 1
    if nativeAllowsSelection, let items = bar.items, index < items.count {
        bar.selectedItem = items[index]
        SystemTabsBridge.update(bar) // Synchronous native layout must not re-enter selection.
    }
    return true
}
func NGSystemTabNote(_ reason: String, _ bar: UITabBar?) {}
func NGSystemTabIsCapturing() -> Bool { false }
func NGSystemTabWatchBarLayer(_ bar: UITabBar, _ mask: CALayer) {}
func NGSystemTabUnwatchBarLayer(_ bar: UITabBar) {}
