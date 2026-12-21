"""028 lifecycle boundaries and real portable execution, not UIKit/GPU proof."""
import hashlib
import json
import re
import unittest

from test_performance_exact import ROOT, compile_run


LIFECYCLE_FILES = {'src/NGDock.mm', 'src/Tweak.m', 'backboard/NGBackboardRender.mm'}


def definition(source, name):
    match = re.search(r'^(?:static )?(?:void|BOOL|bool) ' + name + r'\([^;]*?\) \{', source, re.M)
    if not match:
        raise AssertionError('missing definition: ' + name)
    begin = source.index('{', match.start())
    depth, end = 1, begin + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[match.start():end]


class DockAppearance(unittest.TestCase):
    def test_027_to_028_only_explicit_lifecycle_hunks_changed(self):
        baseline = json.loads((ROOT / 'tests/baseline-025-optics.json').read_text())
        boundary = json.loads((ROOT / 'tests/baseline-027-to-028-lifecycle.json').read_text())
        frontend029 = json.loads((ROOT / 'tests/baseline-028-to-029-frontend.json').read_text())
        optics028 = json.loads((ROOT / 'tests/baseline-028-to-029-optics.json').read_text())
        self.assertEqual(boundary['schema'], 1)
        self.assertEqual(frontend029['schema'], 1)
        self.assertEqual(set(baseline['lifecycle_files_027_to_028']), LIFECYCLE_FILES)
        self.assertEqual(set(boundary['files']), LIFECYCLE_FILES)
        self.assertFalse(LIFECYCLE_FILES & set(baseline['unchanged_files']))
        for path, patches in boundary['files'].items():
            with self.subTest(path=path):
                self.assertTrue(patches, 'no unreviewed whole-file exemption')
                restored = (ROOT / path).read_text()
                if path in frontend029['files']:
                    for patch in frontend029['files'][path]:
                        self.assertNotEqual(patch['before'], patch['after'])
                        self.assertEqual(restored.count(patch['after']), 1, path)
                        restored = restored.replace(patch['after'], patch['before'], 1)
                    self.assertEqual(hashlib.sha256(restored.encode()).hexdigest(),
                                     optics028['unchanged_files'][path], path)
                for patch in patches:
                    self.assertNotEqual(patch['before'], patch['after'])
                    self.assertEqual(restored.count(patch['after']), 1, path)
                    restored = restored.replace(patch['after'], patch['before'], 1)
                self.assertEqual(hashlib.sha256(restored.encode()).hexdigest(),
                                 baseline['lifecycle_files_027_to_028'][path], path)

    def test_real_state_visibility_timeout_zero_and_geometry_precedence(self):
        headers = ''.join('#include "' + str(ROOT / 'src' / name) + '"\n'
                          for name in ('NGDockAppearance.h', 'NGDockIPC.h'))
        code = headers + r'''
#include <cassert>
#include <cmath>
#include <cstdio>
#include <initializer_list>
int main() {
    const double invalid[] = {0.0, -1.0, 0.009, 0.01, NAN, INFINITY, -INFINITY};
    for (double alpha : invalid) {
        auto s = NGDockAppearanceBegin(10.0, alpha);
        assert(s.until == 0.0 && s.alpha == 0.0);
        assert(!NGDockAppearanceHolds(s, 10.0, true, 0.0));
    }
    for (double now : {double(NAN), double(INFINITY), double(-INFINITY)}) {
        auto s = NGDockAppearanceBegin(now, 1.0);
        assert(s.until == 0.0 && s.alpha == 0.0);
    }
    auto tiny = NGDockAppearanceBegin(10.0, std::nextafter(0.01, 1.0));
    assert(tiny.until == 11.0 && tiny.alpha > 0.01);
    for (double alpha : {0.35, 0.8, 1.0, 1.6}) {
        auto s = NGDockAppearanceBegin(10.0, alpha);
        assert(s.until == 11.0 && s.alpha == std::fmin(alpha, 1.0));
        assert(NGDockAppearanceHolds(s, 10.0, true, 0.0));
        assert(NGDockAppearanceHolds(s, std::nextafter(11.0, 10.0), true, 0.0));
        assert(!NGDockAppearanceHolds(s, 11.0, true, 0.0));
        assert(!NGDockAppearanceHolds(s, std::nextafter(11.0, 12.0), true, 0.0));
        assert(!NGDockAppearanceHolds(s, 10.5, false, 0.0));
        assert(!NGDockAppearanceHolds(s, 10.5, true, s.alpha));
        assert(!NGDockAppearanceHolds(s, 10.5, true, 1.0));
        assert(NGDockAppearanceHolds(s, 10.5, true, std::nextafter(s.alpha, 0.0)));
        assert(!NGDockAppearanceHolds(s, NAN, true, 0.0));
    }
    for (int valid = 0; valid < 2; ++valid)
        for (int geometryDark = 0; geometryDark < 2; ++geometryDark)
            for (int routeDark = 0; routeDark < 2; ++routeDark)
                assert(NGDockRenderDark(valid, geometryDark, routeDark) ==
                       (valid ? bool(geometryDark) : bool(routeDark)));
    for (int dark = 0; dark < 2; ++dark) {
        auto bits = NGDockPackGeometryState(358, 88, 44, 3, dark, true);
        auto geometry = NGDockUnpackGeometryState(bits);
        assert(geometry.valid && NGDockRenderDark(geometry.valid, geometry.isDark, !dark) == bool(dark));
        auto bad = NGDockUnpackGeometryState(bits ^ (0xffULL << 56));
        assert(!bad.valid && NGDockRenderDark(bad.valid, bad.isDark, dark) == bool(dark));
    }
    auto empty = NGDockUnpackGeometryState(0);
    assert(!empty.valid && NGDockRenderDark(empty.valid, empty.isDark, true));
    std::puts("DOCK_APPEARANCE_OK finite/clamp/visibility/timeout/zero=PASS geometry_truth_table=8 IPC_precedence=PASS");
}
'''
        self.assertIn('DOCK_APPEARANCE_OK', compile_run(code))

    def test_backend_consumes_geometry_theme_and_trait_guard_precedes_original(self):
        backend = (ROOT / 'backboard/NGBackboardRender.mm').read_text()
        execute = definition(backend, 'ExecuteRender')
        self.assertIn('NGDockGeometryState geometry = ReadDockGeometry(route.isFloating);', execute)
        self.assertIn('bool isDark = NGDockRenderDark(geometry.valid, geometry.isDark, route.isDark);', execute)
        self.assertIn('NGTheseusRenderToDestination(device, nil, command, source, destination, &geometry, isDark);', execute)
        self.assertNotIn('&geometry, route.isDark)', execute)
        tweak = (ROOT / 'src/Tweak.m').read_text()
        for hook, original in (('NGDockTraits', 'gDockTraits'), ('NGFloatingTraits', 'gFloatingTraits')):
            body = definition(tweak, hook)
            self.assertLess(body.index('NGDockWillChangeAppearance(s, prev);'),
                            body.index(original + '(s, c, prev);'))
            self.assertLess(body.index(original + '(s, c, prev);'), body.index('NGRefreshDock(s);'))
        bridge = (ROOT / 'src/Bridge.h').read_text()
        self.assertIn('NGDockWillChangeAppearance(UIView *dock, UITraitCollection * _Nullable previous);', bridge)

    def test_background_migrates_without_replacing_glass_or_filter(self):
        source = (ROOT / 'src/NGDock.mm').read_text()
        refresh = definition(source, 'NGRefreshDock')
        migration = refresh[refresh.index('if (binding && binding.background != background)'):refresh.index('    if (!binding) {')]
        for required in ('oldBackground.hidden = oldHidden;', 'oldBackground.alpha = oldAlpha;',
                         'binding.background = background;', 'background.hidden = YES;',
                         'background.alpha = 0.0;', '[CATransaction setDisableActions:YES];'):
            self.assertIn(required, migration)
        for forbidden in ('NGRemoveDock(', 'binding = nil', 'removeFromSuperview', 'alloc]',
                          'binding.backdropView =', 'binding.backgroundAlpha ='):
            self.assertNotIn(forbidden, migration)
        gap = refresh[refresh.index('if (!background.superview'):refresh.index('    NGDockWillChangeAppearance')]
        self.assertEqual(gap.count('return;'), 2)
        self.assertNotIn('NGRemoveDock(', gap)
        self.assertIn('NGFilterNameForDock(binding.isFloating, binding.filterIsDark, gNGRefreshVariant)', refresh)
        self.assertIn('(float)screenScale, isDark, continuousCapsule)', refresh)
        self.assertEqual(refresh.count('binding.filterIsDark ='), 1)
        self.assertIn('if (modeChanged) [backdropLayer setNeedsDisplay];', refresh)

    def test_one_shot_expiry_handoff_is_weak_generation_guarded_and_honors_visibility(self):
        source = (ROOT / 'src/NGDock.mm').read_text()
        visible = definition(source, 'NGDockIsPresented')
        self.assertIn('if (!dock.window) return NO;', visible)
        self.assertIn('view.hidden || view.alpha <= 0.01', visible)
        self.assertIn('view = view.superview', visible)
        begin = definition(source, 'NGDockWillChangeAppearance')
        self.assertIn('if (binding.active && NGDockIsPresented(dock))', begin)
        self.assertIn('binding.observedStyle == style) return;', begin)
        self.assertEqual(begin.count('dispatch_after('), 1)
        for required in ('__weak UIView *weakDock', '__weak NGDockBinding *weakBinding',
                         '!current.active', 'objc_getAssociatedObject(currentDock, &kNGDockBindingKey) != current',
                         'current.appearance.until != deadline', 'CGFloat pending = current.pendingBackgroundAlpha;',
                         'NGDockHandleBackgroundAlpha(currentDock, pending);'):
            self.assertIn(required, begin)
        self.assertLess(begin.index('current.appearance = (NGDockAppearanceState){0.0, 0.0};'),
                        begin.index('NGDockHandleBackgroundAlpha(currentDock, pending);'))
        handle = definition(source, 'NGDockHandleBackgroundAlpha')
        self.assertLess(handle.index('binding.pendingBackgroundAlpha = clamped;'),
                        handle.index('NGDockAppearanceHolds('))
        self.assertIn('NGDockAppearanceHolds(binding.appearance, CACurrentMediaTime(), presented, clamped)', handle)
        self.assertIn('else if (!presented)', handle)
        self.assertIn('binding.appearance = (NGDockAppearanceState){0.0, 0.0};', handle)
        # A single event-bounded handoff is intentional; no recurring timer or polling.
        self.assertNotIn('NSTimer', begin)
        self.assertNotIn('dispatch_source_create', begin)

    def test_handoff_wait_yields_main_queue_without_weakening_assertions(self):
        source = (ROOT / 'tests/Harness/NGDockTests.mm').read_text()
        wait = source[source.index('    BOOL heldBeforeHandoff'):source.index('    // Refresh idempotency')]
        self.assertNotIn('NGPump(', wait)
        self.assertIn('1.02 * NSEC_PER_SEC', wait)
        self.assertIn('dispatch_after(', wait)
        self.assertIn('heldBeforeHandoff && handedOff && mainQueueYielded', wait)
        self.assertIn('NGDockReadBackgroundAlpha(dock, &handedOffAlpha) && handedOffAlpha == 0.0', wait)
        self.assertIn('[handoffDiag[@"glassAlpha"] doubleValue] < 0.01', wait)
        self.assertIn('SBDockView.class, ^{', source)
        self.assertIn('SBFloatingDockPlatterView.class, ^{', source)


if __name__ == '__main__':
    unittest.main()
