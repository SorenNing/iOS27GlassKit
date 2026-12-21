#!/usr/bin/env python3
"""Portable Dock-only zero-sampling source contracts."""
import hashlib
import json
import plistlib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PINNED = {'Theseus': '71ca1c127a4e7fe3387361f160c4890dbd427f66'}
KEYS = {'enabledDock'}


def text(p):
    return (ROOT / p).read_text()


def specs():
    d = plistlib.loads((ROOT / 'prefs/Resources/Root.plist').read_bytes())
    return d.get('items', d.get('PreferenceSpecifiers', []))


def manifest():
    d = json.loads(text('Vendor/manifest.json'))
    d = d.get('files', d)
    if isinstance(d, list):
        d = {x['path']: x['sha256'] for x in d}
    return {('Vendor/' + p if not p.startswith('Vendor/') else p): (v['sha256'] if isinstance(v, dict) else v)
            for p, v in d.items()}


class Structure(unittest.TestCase):
    def test_vendor_subset_hashes_and_pins(self):
        hashes = manifest()
        for p, d in hashes.items():
            self.assertEqual(hashlib.sha256((ROOT / p).read_bytes()).hexdigest(), d, p)
        for name, pin in PINNED.items():
            self.assertEqual(json.loads(text(f'Vendor/{name}/UPSTREAM.json'))['revision'], pin)
        self.assertFalse((ROOT / 'Vendor/Theseus/Sources/Theseus/Components/TheseusSwitch.swift').exists())

    def test_dock_only_settings(self):
        values = [x for x in specs() if x.get('key')]
        self.assertEqual({x['key'] for x in values}, KEYS)
        self.assertEqual(len(values), 1)
        for x in values:
            self.assertEqual(x['defaults'], 'com.ning.glassswitchdock')
        self.assertEqual(len([x for x in values if x['key'] == 'enabledDock' and x['cell'] == 'PSSwitchCell']), 1)

    def test_no_switch_or_wallpaper_capture_in_production_sources(self):
        for folder in ('src', 'backboard', 'prefs'):
            for f in (ROOT / folder).rglob('*'):
                if f.is_file() and f.suffix in ('.m', '.mm', '.h', '.swift', '.plist'):
                    s = f.read_text(errors='ignore')
                    for forbidden in ('enabledSwitch', 'NGTheseusSwitch', 'NGRefreshSwitch',
                                      'NGWallpaperBackdrop', 'drawViewHierarchyInRect:', 'com.ning.clock', 'FTClock'):
                        self.assertNotIn(forbidden, s, f'{forbidden} found in {f}')

    def test_springboard_and_backboard_filters(self):
        sb = plistlib.loads((ROOT / 'src/Filter.plist').read_bytes())
        bb = plistlib.loads((ROOT / 'backboard/Filter.plist').read_bytes())
        self.assertEqual(sb['Filter']['Bundles'], ['com.apple.springboard'])
        self.assertEqual(bb['Filter']['Bundles'], ['com.apple.backboardd'])

    def test_dock_runtime_and_harness_present(self):
        tweak = text('src/Tweak.m')
        self.assertIn('SBDockView', tweak)
        self.assertIn('SBFloatingDockPlatterView', tweak)
        self.assertIn('setBackgroundAlpha:', tweak)
        self.assertIn('backgroundAlpha', tweak)
        self.assertIn('_backgroundContrastDidChange:', tweak)
        self.assertIn('UIApplicationDidBecomeActiveNotification', tweak)
        dock = text('src/NGDock.mm')
        self.assertIn('CABackdropLayer', dock)
        self.assertIn('CAFilter', dock)
        self.assertIn('belowSubview:', dock)
        self.assertNotIn('aboveSubview:', dock)
        self.assertIn('NGDockHandleBackgroundAlpha', dock)
        self.assertIn('NGDockReadBackgroundAlpha', dock)
        self.assertIn('ensureFilterIntact', dock)
        self.assertIn('notify_post', dock)
        self.assertNotIn('NSTimer', dock)
        b = text('src/Bridge.h')
        for fn in ('NGRefreshDock', 'NGRemoveDock', 'NGRefreshDocks', 'NGDockHandleBackgroundAlpha',
                   'NGDockReadBackgroundAlpha', 'NGPreferencesReload', 'NGStorePreference', 'NGBundleResources'):
            self.assertIn(fn + '(', b)
        for f in ('main.m', 'NGDockTests.mm', 'NGResourceTests.m'):
            self.assertTrue((ROOT / 'tests/Harness' / f).is_file())


if __name__ == '__main__':
    unittest.main()
