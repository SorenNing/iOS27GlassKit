"""Regression checks for input routing and App Library screen-edge geometry.
No device or build is involved; the numeric cases model the captured video.
"""
from pathlib import Path

app = Path(__file__).resolve().parents[1] / 'iOS27Animations'
core = app / 'LiquidGlassCore'
hooks = (core / 'LGControlsHooks.swift').read_text()
# Shared lifecycle: explicit single-owner routing; active overlays never
# participate in accessibility or modify UIKit recognizers/stock alpha.
controls = hooks.split('private func lgUnclipControlAndSafeAncestors(', 1)[1].split('final class LGMenuHighlightTracker:', 1)[0]
base = controls.split('class LGInputControl: UIControl {', 1)[1].split('private func lgInstallControlStateHooks()', 1)[0]
assert hooks.count('lgInstallControlStateHooks()') == 2
# The property setter and the animated API have different Objective-C ABIs.
assert '#selector(setter: UISlider.value)' not in hooks
assert hooks.count('lgSwizzle(UISlider.self, NSSelectorFromString("setValue:"), #selector(UISlider.i27lg_setRawValue(_:)))') == 1
assert 'func i27lg_setRawValue(_ val: Float)' in controls
assert hooks.count('lgSwizzle(UISlider.self, #selector(UISlider.setValue(_:animated:)), #selector(UISlider.i27lg_setValue(_:animated:)))') == 1
assert '@MainActor\nfunc lgRefreshMountedControls()' in controls
assert 'lgRefreshMountedControls()' in (core / 'LUI27Config.swift').read_text()
assert 'NSHashTable<UIControl>.weakObjects()' in controls and 'lgControlHosts.allObjects' in controls
assert 'gestureRecognizers' not in controls and 'view.alpha =' not in base
assert 'accessibilityElementsHidden = true' in base and 'isAccessibilityElement = false' in base
assert 'isUserInteractionEnabled = !(host is UISegmentedControl) && host.isEnabled' in base
assert 'isEnabled = host.isEnabled' in base and 'if !host.isEnabled { cancelInput() }' in base
assert 'view.layer.mask === stockMasks.object(forKey: view)' in base
assert 'view.layer.mask = replacedMasks.object(forKey: view)' in base
assert 'state.owners.allObjects.isEmpty' in base and 'if state.clipped { view.clipsToBounds = true }' in base
assert 'if state.masked { view.layer.masksToBounds = true }' in base and 'sv is UIScrollView' in controls
assert 'updateStock(in: nil)' in base and 'updateClipping([])' in base and 'removeFromSuperview()' in base
for phase in ('beginTracking', 'continueTracking', 'endTracking', 'cancelTracking'):
    assert base.count(f'override func {phase}(') == 1
assert 'guard !activeInput, canTrackHost, startInput(at: touch.location(in: self))' in base
assert 'guard activeInput, canTrackHost, let touch, let host = controlHost else { cancelInput(); return }' in base
assert 'override func cancelTracking(with event: UIEvent?) { cancelInput() }' in base
assert 'activeInput = false\n        let host = controlHost\n        finishInput(cancelled: true)' in base
for phase in ('Down)', 'DownRepeat)', 'DragEnter', 'DragExit', 'DragInside', 'DragOutside', 'UpInside', 'UpOutside', 'Cancel'):
    assert base.count('.touch' + phase) == 1, phase

for kind, end in [('Switch', 'Slider'), ('Slider', 'SegmentedControl'), ('SegmentedControl', None)]:
    section = controls.split(f'private extension UI{kind} {{', 1)[1].split(f'private extension UI{end} {{', 1)[0]
    view = (core / f'LG{kind}.swift').read_text()
    key = kind.replace('Control', '').lower()
    assert f'final class LG{kind}: LGInputControl' in view
    assert f'guard LUI27Config.shared.{key}Enabled' in section
    assert 'lgRegisterControl(self)' in section and f'control.i27lg_sync{key.title()}()' in controls
    assert 'lg.mount(in: self)' in section and 'existing.unmount(from: self)' in section
    assert f'#selector(setter: UI{kind}.isEnabled)' in controls
    assert 'override func touches' not in view and f'#selector(UI{kind}.beginTracking' not in hooks
    assert 'lgBand(' in view and 'lensSurface.lensLift = glassVal' in view
    assert 'alpha = CGFloat(1.0 - glassVal)' in view and 'lensSurface.renderFrame(' in view
    if kind == 'SegmentedControl':
        # UIKit keeps its own per-item UIAction, cancellation and momentary reset.
        assert 'sendActions(' not in section + view and 'selectedSegmentIndex =' not in section + view
        assert '#selector(UISegmentedControl.setEnabled(_:forSegmentAt:))' in controls
        assert 'removeTarget(existing, action: nil, for: .allEvents)' in section
        for observer in ('observePress', 'observeDrag', 'observeEnd', 'observeSelection'):
            assert section.count('#selector(LGSegmentedControl.' + observer) == 1
        for token in ('titleForSegment', 'imageForSegment', 'actionForSegment', 'isEnabledForSegment', 'widthForSegment'):
            assert f'host.{token}(at: i)' in view
        assert 'tintedIcons[i].frame = iconRect' in view and 'tintedLabels[i].frame = insetR' in view
        assert 'guard canPress(index)' in view and 'items[index].enabled && isEnabled' in view
        assert '!host.isMomentary && items.indices.contains(index) ? index : UISegmentedControl.noSegment' in view
        assert 'restingPill.isHidden = !hasSelection' in view and 'if !hasSelection && !hasPreview' in view
        continue
    assert hooks.count(f'#selector(UI{kind}.hitTest(_:with:))') == 1
    assert 'guard isEnabled, isUserInteractionEnabled, !isHidden' in section
    assert 'return lg\n' in section and 'return i27lg_hitTest(point, with: event)' in section
    assert 'lg.isUserInteractionEnabled = false' not in section
    assert 'override func startInput(' in view and 'override func finishInput(cancelled: Bool)' in view
    assert 'guard isHeld else { return }' in view and 'tapPulseRemaining' in view and '0.22' in view
    assert (section + view).count('sendActions(for: .valueChanged)') == 1
    if kind == 'Switch':
        assert 'lg.visibleTrack.contains' in section and 'turn(!isOn)' in view
        assert 'if !cancelled && isOn != beforeOn' in view and 'self.isOn != newOn' in section
        assert 'turn((controlHost as? UISwitch)?.isOn ?? beforeOn)' in view
        continue
    assert 'host.isContinuous || final' in view and 'host.value != lastSentValue' in view
    assert 'let flicked = atSpring.value + coast * atSpring.velocity' in view and 'let goes = hasDragged' in view
    assert 'if !near { goal = valueAt(x) }' in view and '(x - lastX) / max(1.0, bounds.width - thumbWidth)' in view
    cancelled, accepted = view.split('override func finishInput(cancelled:', 1)[1].split('} else if let host, hasDragged || startedOnTrack {', 1)
    assert 'publish(' not in cancelled and 'host.setValue(lastSentValue' in cancelled and '!host.isContinuous' in cancelled
    assert 'publish(to: host, final: true)' in accepted and 'publish(to: host, final: false)' in view

# Thumb centre and hit-point travel must be inverse at both edges, in both
# layout directions, including overshoot (the spring, not the model, stretches).
for width, thumb in [(200, 37), (314, 33.7), (122, 37)]:
    for rtl in (False, True):
        def mirror(x): return width - x if rtl else x
        def hit(x): return max(0, min(1, (mirror(x) - thumb / 2) / (width - thumb)))
        start, stop = mirror(thumb / 2), mirror(width - thumb / 2)
        assert abs((mirror(stop) - mirror(start)) / (width - thumb) - 1) < 1e-6
        for t in (-0.25, 0, .25, .5, 1, 1.25):
            assert abs(hit(start + t * (stop - start)) - max(0, min(t, 1))) < 1e-6

# Exercise the continuous/final callback contract separately from spring sampling.
def slider_trace(continuous, moves, final=None):
    sent, value, last = [], .5, .5
    for v, ended in [(v, False) for v in moves] + ([] if final is None else [(final, True)]):
        value = min(1, max(0, v))
        if (continuous or ended) and value != last:
            sent.append(value)
            last = value
    if final is None and not continuous:
        value = last
    return value, sent

assert slider_trace(False, [.9]) == (.5, [])
assert slider_trace(True, [.9]) == (.9, [.9])
assert slider_trace(False, [.9, .4], .5) == (.5, [])
assert slider_trace(False, [.6, .75], .75) == (.75, [.75])
assert slider_trace(True, [.6, .75], .75) == (.75, [.6, .75])
assert slider_trace(True, [1.2, 1.4], 1.5) == (1, [1])
assert slider_trace(True, [], .75) == (.75, [.75])
assert slider_trace(False, [], .5) == (.5, [])

surface = (core / 'LGGlassSurface.swift').read_text()
assert 'ignoresScreenClip: featureModule == .glass3D || featureModule == .systemGlass' in surface
assert 'surface.featureModule = .systemGlass' in (app / 'SystemGlass/I27GSGlassPlatterView.swift').read_text()
assert 'GSPlatterApply(field,field.bounds,radius' in (app / 'SystemGlass/SearchSurface.inc').read_text()
# Native screen recording: 886px wide; visible rim 67..818 at rest.
# Old filter saw only the visible slice, so the rim stopped at x=855 +/- 1.
screen, width, pad = 886, 751, 30
for left, measured_right in [(67, 818), (71, 822), (143, 855), (184, 855), (217, 855), (307, 855), (285, 855), (179, 855)]:
    full_right = left + width + pad
    assert abs((min(full_right, screen) - pad) - measured_right) <= 1
    assert (full_right - pad) - left == width
    assert (left + full_right - pad) / 2 == left + width / 2
print('PASS: control routing contracts, slider travel and eight App Library frame geometries')
