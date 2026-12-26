#!/usr/bin/env python3
"""Execute actual production Bridge.swift with Foundation/UIKit stand-ins on macOS.
Verifies standalone 27TabBar 0.5 parity (mask reassertion on UIKit reset, no relinquish
blacklisting, synchronous constructor hook contract, ON/OFF/ON hot toggle, refreshVisible).
Not a real UIKit, Metal, device visual or touch test.
"""
import os, pathlib, re, shutil, subprocess, tempfile, plistlib, sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
FEATURE = ROOT / 'iOS27Animations/TabBarFeature'
B = (FEATURE / 'Sources/Bridge.swift').read_text()
INTG = (FEATURE / 'Sources/TabBarIntegration.m').read_text()
HOST = (FEATURE / 'Sources/Host.m').read_text()

assert 'if bar.layer.mask !== nativeMask { bar.layer.mask = nativeMask }' in B
assert 'relinquished' not in B and 'pendingMounts' not in B
assert '(view is UIWindow || view.window != nil)' in B
assert 'if (NSThread.isMainThread) I27TBInstallHostHooks();' in INTG
assert 'UIWindowDidBecomeVisibleNotification' not in INTG
assert 'UISceneDidActivateNotification' not in INTG
assert 'I27TBCanInstallHooks()' in HOST.split('void I27TBInstallHostHooks', 1)[1]
assert 'NGInstallSnapshotHooks(cls);' in HOST and 'NGInstallLayerHooks();' in HOST
assert 'NGSetMask' in HOST and 'NGRenderInContext' in HOST
assert 'NGSystemTabWatchBarLayer' in HOST and 'NGSystemTabUnwatchBarLayer' in HOST
assert 'NGIsWatchedLayerPtrFast' in HOST and 'NGActivePortalCountAtomic' in HOST
_is_enabled_body = INTG.split('BOOL I27TBIsEnabled(void)', 1)[1].split('\n}', 1)[0]
assert 'objc_lookUpClass' not in _is_enabled_body and 'I27TBCanInstallHooks' not in _is_enabled_body
assert 'RunLoop.main.add(next, forMode: hosted ? .default : .common)' in B
for path in ['.github/workflows/build-roothide.yml', '.github/workflows/build-arm64-rootless.yml']:
    assert 'tests/tabbar-mount-regression.py' in (ROOT / path).read_text()
print('PASS standalone-0.5 parity source gates (sync constructor hooks, mask reassert, no relinquish/noisy reloads)', flush=True)

if not shutil.which('xcrun'):
    print('SKIP actual production Swift/Foundation parity regression: requires macOS xcrun; NOT executed locally')
    sys.exit(0)

S = (FEATURE / 'Upstream/tests/ReplacementStandins.swift').read_text()
def _patch_standin(text, old, new):
    assert old in text, f'ReplacementStandins anchor missing: {old!r}'
    return text.replace(old, new, 1)

S = _patch_standin(
    S,
    '    func animationKeys() -> [String]? { nil }',
    '    var testAnimationKeys: [String]? = nil\n    func animationKeys() -> [String]? { testAnimationKeys }',
)
S = _patch_standin(
    S,
    '''final class CADisplayLink {
    var preferredFramesPerSecond = 60
    var preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
    init(target: Any, selector: Selector) {}
    func add(to: RunLoop, forMode: RunLoop.Mode) {}
    func invalidate() {}
}''',
    '''final class CADisplayLink {
    static var activeLinks: [CADisplayLink] = []
    weak var targetObj: AnyObject?
    var selector: Selector
    var preferredFramesPerSecond = 60
    var preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
    var invalidated = false
    init(target: Any, selector: Selector) { self.targetObj = target as AnyObject; self.selector = selector }
    func add(to: RunLoop, forMode: RunLoop.Mode) { CADisplayLink.activeLinks.append(self) }
    func invalidate() { invalidated = true; CADisplayLink.activeLinks.removeAll { $0 === self } }
    func fire() { guard !invalidated, let ticker = targetObj as? SystemTabsPresentationTicker else { return }; ticker.step() }
}''',
)
S = _patch_standin(
    S,
    'class UIImage: NSObject { enum Mode { case alwaysTemplate }; func withRenderingMode(_ mode: Mode) -> UIImage { self } }',
    'class UIImage: NSObject { var isVisiblyEmpty = false; enum Mode { case alwaysTemplate }; func withRenderingMode(_ mode: Mode) -> UIImage { self } }',
)
S = _patch_standin(S, 'var ngBadgeColor: UIColor?;',
                   'var ngBadgeColor: UIColor?; var ngBadgeImage: UIImage?; var ngBadgeTextColor: UIColor?;')
S += '''
func NGSystemTabBadgeImage(_ bar: UIView, _ control: UIView, _ index: Int, _ badge: String?) -> UIImage? { nil }
func NGSystemTabBadgeColor(_ bar: UIView, _ control: UIView, _ index: Int, _ fallback: UIColor?, _ dark: Bool) -> UIColor? { fallback }
func NGSystemTabBadgeTextColor(_ bar: UIView, _ control: UIView, _ index: Int, _ dark: Bool) -> UIColor? { nil }
'''
S = _patch_standin(
    S,
    'func NGSystemTabImageIsVisible(_ image: UIImage?) -> Bool { image != nil }',
    'var testBarColumnIcons: [Int: UIImage] = [:]\nfunc NGSystemTabImageIsVisible(_ image: UIImage?) -> Bool { guard let image else { return false }; return !image.isVisiblyEmpty }',
)
S = _patch_standin(
    S,
    '    weak var ngExcludedBar: UITabBar?',
    '    weak var ngExcludedBar: UIView?',
)
S = _patch_standin(
    S,
    '''func NGSystemTabBarIconForTab(_ bar: UITabBar, _ control: UIView, _ index: Int, _ count: Int) -> UIImage? {
    NGSystemTabButtonImage(control)
}''',
    '''func NGSystemTabBarIconForTab(_ bar: UIView, _ control: UIView, _ index: Int, _ count: Int) -> UIImage? {
    if let img = NGSystemTabButtonImage(control), NGSystemTabImageIsVisible(img) { return img }
    return testBarColumnIcons[index]
}''',
)
S = _patch_standin(
    S,
    'func NGSystemTabControls(_ bar: UITabBar, _ count: Int) -> [UIView]? { bar.controls }',
    '''func NGSystemTabControls(_ bar: UIView, _ count: Int) -> [UIView]? {
    if testCustomTargetHost, let customBar = testCustomBarView, bar === customBar {
        return testCustomControls.count >= 2 ? testCustomControls : nil
    }
    guard let tabBar = bar as? UITabBar, let controls = tabBar.controls else { return nil }
    if testDouyinBar { return controls.count >= 2 ? controls : nil }
    guard controls.count == count else { return nil }; return controls
}''',
)
S = _patch_standin(
    S,
    '''func NGSystemTabBarIconForState(_ bar: UITabBar, _ control: UIView, _ index: Int, _ count: Int, _ selected: Bool) -> UIImage? {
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
}''',
    '''func NGSystemTabBarIconForState(_ bar: UIView, _ control: UIView, _ index: Int, _ count: Int, _ selected: Bool) -> UIImage? {
    NGSystemTabBarIconForTab(bar, control, index, count)
}
func NGSystemTabBadgeValue(_ bar: UIView, _ control: UIView, _ index: Int) -> String? {
    guard let tabBar = bar as? UITabBar, let items = tabBar.items, index >= 0, index < items.count else { return nil }
    return items[index].badgeValue
}
func NGSystemTabSecondaryHostView(_ bar: UIView) -> UIView? { qqSecondaryHost }
func NGSystemTabPreferredHostView(_ bar: UIView) -> UIView? { qqPreferredHost }
func NGSystemTabTransitionState(_ bar: UIView) -> Int { qqTransitionState }
func NGSystemTabSecondaryHidden(_ bar: UIView) -> Bool { qqSecondaryHidden }
func NGSystemTabEffectiveStyle(_ bar: UIView, _ baseStyle: Style) -> Style { qqEffectiveStyleOverride ?? baseStyle }
func NGSystemTabSyncSecondaryMask(_ bar: UIView, _ presented: Bool) { qqSecondaryMaskActive = presented && qqSecondaryHost != nil }
func NGSystemTabControlSelected(_ control: UIView) -> Bool { (control as? UIControl)?.isSelected ?? false }
func NGSystemTabControlEnabled(_ control: UIView) -> Bool { (control as? UIControl)?.isEnabled ?? true }
func NGSystemTabSelectedIndex(_ bar: UIView, _ controls: [UIView]) -> Int {
    if let tabBar = bar as? UITabBar, let selected = tabBar.selectedItem, let items = tabBar.items,
       let index = items.firstIndex(where: { $0 === selected }), index < controls.count { return index }
    for (index, control) in controls.enumerated() where NGSystemTabControlSelected(control) { return index }
    return -1
}
var nativeActivations = 0
var nativeAllowsSelection = true
func NGActivateSystemTabControl(_ bar: UIView, _ control: UIView, _ index: Int) -> Bool {
    nativeActivations += 1
    if nativeAllowsSelection {
        if testCustomTargetHost, let customBar = testCustomBarView, bar === customBar, index < testCustomControls.count {
            for (i, c) in testCustomControls.enumerated() { c.isSelected = (i == index) }
            SystemTabsBridge.update(bar)
        } else if testDouyinBar, let tabBar = bar as? UITabBar, let controls = tabBar.controls, index < controls.count {
            for (i, c) in controls.enumerated() { c.isSelected = (i == index) }
            SystemTabsBridge.update(bar)
        } else if let tabBar = bar as? UITabBar, let items = tabBar.items, index < items.count {
            tabBar.selectedItem = items[index]
            SystemTabsBridge.update(bar) // Synchronous native layout must not re-enter selection.
        }
    }
    return true
}''',
)
S = _patch_standin(
    S,
    '''func NGSystemTabNote(_ reason: String, _ bar: UITabBar?) {}
func NGSystemTabIsCapturing() -> Bool { false }
func NGSystemTabWatchBarLayer(_ bar: UITabBar, _ mask: CALayer) {}
func NGSystemTabUnwatchBarLayer(_ bar: UITabBar) {}''',
    '''var testCapturing = false
var testEnabled = true
var testStandaloneSearch = false
var testAdaptiveWidth = false
var testDouyinHost = false
var testDouyinBar = false
var testDouyinPlusView: UIView? = nil
var testDouyinPlusActivations = 0
var testDouyinSameTabAttached = 0
var testCustomTargetHost = false
var testCustomBarView: UIView? = nil
var testCustomControls: [UIControl] = []
var testCustomPlusView: UIView? = nil
var testCustomPlusActivations = 0
var testCustomSlim = false
var testCustomTextOnly = false
var testCustomHooksEnsured = 0
var testCustomGesturesAttached = 0
var testCustomGlassDark: Bool? = nil
var testCustomRegisteredBar: UIView? = nil
var testDeferred = 0
var testNotes: [String] = []
var testWatchedBarLayers: [ObjectIdentifier: CALayer] = [:]
class TestSearchButton: UIView {
    var onTap: (() -> Void)?
    var isSelectedState = false
    var isEnabledState = true
    var configuredTitle: String?
    var configuredAccessibility: String?
    var configuredDark = false
    override var overrideUserInterfaceStyle: Style {
        didSet { configuredDark = (overrideUserInterfaceStyle == .dark) }
    }
}
struct LGFingerLight {
    var amount: Float = 0
    var fill: Float = 0
    var x: Float = 0
    var y: Float = 0
    var radius: Float = 0
}
final class LGMetalContext {
    static let shared: LGMetalContext? = LGMetalContext()
}
typealias LGGlassSurface = TheseusView
typealias LGTabBarItem = TheseusTabBarItem
typealias LGTabBar = TheseusTabBar
extension TheseusTabBar {
    func ngSetSelectionPillHidden(_ hidden: Bool) {}
    func ngSetMergedSearchRect(_ rectInSelf: CGRect?, light: LGFingerLight? = nil, searchView: UIView? = nil) {}
}
final class LGSearchGlassButton: TestSearchButton {
    var onActivate: (() -> Void)? {
        didSet { onTap = onActivate }
    }
    var onFlexChanged: ((CGRect, LGFingerLight?) -> Void)?
    func syncHostInteraction(_ interactive: Bool) { isUserInteractionEnabled = interactive && isEnabledState }
    override init() { super.init() }
    init(frame: CGRect) { super.init(); self.frame = frame; self.bounds = CGRect(origin: .zero, size: frame.size) }
    func currentDeformedRect(restingFrame: CGRect) -> CGRect { restingFrame }
    func configure(icon: UIImage?, selectedIcon: UIImage?, accessibility: String?, badge: String?, badgeColor: UIColor?, selectedTint: UIColor, unselectedTint: UIColor, isSelected: Bool, isEnabled: Bool) {
        isSelectedState = isSelected
        isEnabledState = isEnabled
        configuredAccessibility = accessibility
        isUserInteractionEnabled = isEnabled
    }
}
func I27TBIsEnabled() -> Bool { testEnabled }
func I27TBStandaloneSearchEnabled() -> Bool { testEnabled && testStandaloneSearch }
func I27TBAdaptiveWidthEnabled() -> Bool { testEnabled && testAdaptiveWidth }
func I27TBHiddenTabMask() -> UInt32 { testEnabled ? 0x0FFF : 0 }
func I27TBDeferUntilCaptureEnds() { testDeferred += 1 }
func NGSystemTabIsDouyinHost() -> Bool { testDouyinHost }
func NGSystemTabIsDouyinBar(_ bar: UIView) -> Bool { testDouyinHost && testDouyinBar }
func NGSystemTabDouyinPlusButton(_ bar: UIView) -> UIView? { (testDouyinHost && testDouyinBar) ? testDouyinPlusView : nil }
func NGActivateDouyinPlusButton(_ bar: UIView) -> Bool {
    guard testDouyinHost, testDouyinBar, testDouyinPlusView != nil else { return false }
    testDouyinPlusActivations += 1
    return true
}
func NGSystemTabDouyinTextIcon(_ bar: UIView, _ title: String?) -> UIImage? {
    guard let title, !title.isEmpty else { return nil }
    return UIImage()
}
func NGSystemTabDouyinPlusIcon(_ bar: UIView) -> UIImage? { UIImage() }
func NGSystemTabDouyinTintColor(_ selected: Bool, _ dark: Bool) -> UIColor {
    if dark { return selected ? .white : .clear }
    return selected ? .black : .clear
}
func NGSystemTabAttachDouyinSameTabTap(_ glass: UIView, _ bar: UIView, _ selectedIndexProvider: @escaping () -> Int, _ isDraggingProvider: @escaping () -> Bool) {
    testDouyinSameTabAttached += 1
}
func NGSystemTabIsCustomTargetHost() -> Bool { testCustomTargetHost }
func NGSystemTabIsCustomBar(_ bar: UIView) -> Bool { testCustomTargetHost && testCustomBarView === bar }
func NGSystemTabFindCustomBarInWindow(_ window: UIWindow) -> UIView? {
    guard testCustomTargetHost, let b = testCustomBarView, b.window === window else { return nil }
    return b
}
func NGSystemTabRegisterCustomBar(_ bar: UIView?) { testCustomRegisteredBar = bar }
func NGSystemTabEnsureCustomBarHooks(_ bar: UIView) { testCustomHooksEnsured += 1 }
func NGSystemTabStyleCustomGlass(_ glass: UIView, _ bar: UIView, _ dark: Bool) { testCustomGlassDark = dark }
func NGSystemTabAttachCustomGestures(_ glass: UIView, _ bar: UIView) { testCustomGesturesAttached += 1 }
func NGSystemTabCustomPlusButton(_ bar: UIView) -> UIView? { (testCustomTargetHost && testCustomBarView === bar) ? testCustomPlusView : nil }
func NGActivateCustomPlusButton(_ bar: UIView) -> Bool {
    guard testCustomTargetHost, testCustomBarView === bar, testCustomPlusView != nil else { return false }
    testCustomPlusActivations += 1
    return true
}
func NGSystemTabCustomBarIsSlim(_ bar: UIView) -> Bool { testCustomTargetHost && testCustomBarView === bar && testCustomSlim }
func NGSystemTabCustomBarWantsTextOnly(_ bar: UIView) -> Bool { testCustomTargetHost && testCustomBarView === bar && testCustomTextOnly }
func NGSystemTabCustomIconForState(_ bar: UIView, _ control: UIView, _ index: Int, _ count: Int, _ selected: Bool) -> UIImage? {
    NGSystemTabButtonImage(control)
}
func NGSystemTabUsesChildMasking(_ bar: UIView) -> Bool { false }
func NGSystemTabSyncChildMasks(_ bar: UIView, _ hide: Bool) {}
func NGSystemTabShouldIgnoreBar(_ bar: UIView) -> Bool { false }
var testHiddenSlotIndices: Set<Int> = []
func NGSystemTabShouldHideSlot(_ bar: UIView, _ control: UIView, _ item: UITabBarItem?, _ index: Int) -> Bool {
    testHiddenSlotIndices.contains(index)
}
func NGSystemTabSanitizeIconImage(_ bar: UIView, _ control: UIView, _ image: UIImage?, _ fallbackImage: UIImage?, _ index: Int, _ count: Int, _ selected: Bool) -> UIImage? {
    image ?? fallbackImage
}
var testDouyinGlassDark: Bool? = nil
var testDouyinRegisteredBar: UIView? = nil
var testQQThemeRevision: UInt = 0
var testQQHostThemeNotificationNames: [String] = []
var testQQSelectedTintOverride: UIColor? = nil
var testQQUnselectedTintOverride: UIColor? = nil
func NGSystemTabQQThemeRevision() -> UInt { testQQThemeRevision }
func NGSystemTabBumpQQThemeRevision() { testQQThemeRevision &+= 1 }
func NGSystemTabHostThemeNotificationNames() -> [String] { testQQHostThemeNotificationNames }
func NGSystemTabPreferredSelectedTint(_ bar: UIView, _ effectiveStyle: Style, _ selectedControl: UIView?) -> UIColor {
    testQQSelectedTintOverride ?? bar.tintColor
}
func NGSystemTabPreferredUnselectedTint(_ bar: UIView, _ effectiveStyle: Style) -> UIColor? {
    if let override = testQQUnselectedTintOverride { return override }
    let unsel = (bar as? UITabBar)?.unselectedItemTintColor
    if qqHostMode && effectiveStyle == .dark && unsel === UIColor.black { return nil }
    return unsel
}
func NGSystemTabStyleDouyinGlass(_ glass: UIView, _ dark: Bool) {
    testDouyinGlassDark = dark
}
func NGSystemTabRegisterDouyinBar(_ bar: UIView?) {
    testDouyinRegisteredBar = bar
}
func NGSystemTabItemIsSearch(_ item: UITabBarItem, _ control: UIView, _ title: String?) -> Bool {
    let raw = (title ?? item.title ?? item.accessibilityLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return raw == "搜索" || raw == "search"
}
func NGSystemTabCreateSearchButton(_ onTap: @escaping () -> Void) -> UIView {
    let btn = TestSearchButton()
    btn.onTap = onTap
    return btn
}
func NGSystemTabConfigureSearchButton(_ button: UIView, _ icon: UIImage?, _ selectedIcon: UIImage?, _ title: String?, _ accessibilityLabel: String?, _ badge: String?, _ badgeColor: UIColor?, _ selectedTint: UIColor, _ unselectedTint: UIColor, _ selected: Bool, _ enabled: Bool, _ dark: Bool, _ overrideStyle: Style) {
    guard let btn = button as? TestSearchButton else { return }
    btn.isSelectedState = selected
    btn.isEnabledState = enabled
    btn.configuredTitle = title
    btn.configuredAccessibility = accessibilityLabel
    btn.configuredDark = dark
    btn.overrideUserInterfaceStyle = overrideStyle
}
func NGSystemTabTeardownSearchButton(_ button: UIView) {
    if let btn = button as? TestSearchButton { btn.onTap = nil }
    button.isHidden = true
    button.isUserInteractionEnabled = false
    button.removeFromSuperview()
}
func NGSystemTabNote(_ reason: String, _ bar: UIView?) { testNotes.append(reason) }
func NGSystemTabIsCapturing() -> Bool { testCapturing }
func NGSystemTabWatchBarLayer(_ bar: UIView, _ mask: CALayer) { testWatchedBarLayers[ObjectIdentifier(bar.layer)] = mask }
func NGSystemTabUnwatchBarLayer(_ bar: UIView) { testWatchedBarLayers.removeValue(forKey: ObjectIdentifier(bar.layer)) }''',
)
B = B.replace('import UIKit', '').replace('import QuartzCore', '')
B = re.sub(r'@objc(?:\([^)]*\))?\s*', '', B).replace('@MainActor ', '')
T = (ROOT / 'tests/tabbar-mount-cases.swift').read_text()

with tempfile.TemporaryDirectory(prefix='tabbar-standalone-parity-') as tmp:
    D = pathlib.Path(tmp)
    bundle = D / 'Resources.bundle'
    bundle.mkdir()
    (bundle / 'default.metallib').write_bytes(b'fixture-only')
    (bundle / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': 'com.ning.tests.parity', 'CFBundlePackageType': 'BNDL'}))
    source = D / 'main.swift'
    source.write_text(S + '\n' + (FEATURE / 'Sources/TabPresentation.swift').read_text() + '\n' + B + '\n' + T)
    exe = D / 'parity-test'
    subprocess.run(['xcrun', 'swiftc', '-swift-version', '5', str(source), '-o', str(exe)], check=True)
    env = dict(os.environ, MTL_HUD_ENABLED='0')
    result = subprocess.run([str(exe), str(bundle)], env=env, capture_output=True, text=True, timeout=30)
    print(result.stdout, flush=True)
    if result.returncode:
        print(result.stderr, flush=True)
        raise SystemExit(result.returncode)
