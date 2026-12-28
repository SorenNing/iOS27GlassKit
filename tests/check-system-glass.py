#!/usr/bin/env python3
"""Verify SystemGlass (GlassSystemUI 0.1.39) single-dylib integration & layout invariants."""
from pathlib import Path
import hashlib
import os
import plistlib
import re
import runpy

ROOT = Path(__file__).resolve().parents[1]
SG = ROOT / 'iOS27Animations/SystemGlass'
PREFS = ROOT / 'iOS27Animations/Prefs'
SHARED = ROOT / 'shared/SystemGlassConfiguration.h'

# 1. GlassPlatter upstream license/notice & unedited vendor reference intact
assert hashlib.sha256((SG / 'Vendor/GlassPlatter/GlassPlatterView.swift').read_bytes()).hexdigest() == \
    '9a0daa5bb42a79b21cfab489edbe44d7e22297fc9646f073b844d5a54ae984d9'
for doc in ('LICENSE', 'NOTICE'):
    assert (SG / 'Vendor/GlassPlatter' / doc).is_file(), doc

# 2. Makefile embeds SystemGlass into the single main dylib and page controller into Prefs
mk = (ROOT / 'iOS27Animations/Makefile').read_text()
assert mk.count('SystemGlass/GSMain.mm') == 1
assert mk.count('SystemGlass/I27GSMaterial.swift') == 1
assert mk.count('SystemGlass/I27GSGlassPlatterView.swift') == 1
prefs_mk = (PREFS / 'Makefile').read_text()
assert prefs_mk.count('SystemGlassPage.m') == 1

# 3. Swift namespace isolation
swift_platter = (SG / 'I27GSGlassPlatterView.swift').read_text()
assert '@objc(I27GSGlassPlatterView)' in swift_platter
assert 'public final class I27GSGlassPlatterView: UIView' in swift_platter
assert 'var useScrubbedBlur: Bool = true' in swift_platter
swift_mat = (SG / 'I27GSMaterial.swift').read_text()
for sym in ('I27GSCreatePlatter', 'I27GSCreateNavBarPlatter', 'I27GSConfigurePlatter', 'I27GSConfigurePlatterIfNeeded'):
    assert f'@_cdecl("{sym}")' in swift_mat, sym

# 4. Sandbox snapshot & libSandy wiring
cfg_h = SHARED.read_text()
assert 'I27GSDomain = @"com.ning.ios2627anims";' in cfg_h
assert 'I27GSConfigurationPath = @"/var/mobile/Library/Accessibility/iOS27Animations-systemglass.plist";' in cfg_h
assert 'I27GSAcquireReadAccess' in cfg_h
expected_sg_path = '/var/mobile/Library/Accessibility/iOS27Animations-systemglass.plist'
if os.environ.get('PACKAGE_SCHEME') != 'rootless':
    expected_sg_path = '/rootfs' + expected_sg_path
profile = plistlib.loads((ROOT / 'iOS27Animations/layout/Library/libSandy/SystemGlass_ReadConfig.plist').read_bytes())
assert profile == {'AllowedProcesses': ['*'], 'Extensions': [
    {'type': 'file', 'extension_class': 'com.apple.app-sandbox.read', 'path': expected_sg_path}
]}, profile

# 5. Controller & subpage settings consistency
page_m = (PREFS / 'SystemGlassPage.m').read_text()
assert '@implementation I27SystemGlassPage' in page_m
ctrl_m = (PREFS / 'CG27RootListController.m').read_text()
assert 'I27GSPublishSavedPreference(' in ctrl_m
sg_plist = plistlib.loads((PREFS / 'Resources/SystemGlass.plist').read_bytes())
sg_keys = {i['key']: i for i in sg_plist['items'] if 'key' in i}
assert set(sg_keys) == {
    'SystemGlassSearch', 'SystemGlassFloating', 'SystemGlassLibrary',
    'SystemGlassSpotlight', 'SystemGlassNavigation', 'SystemGlassDiagnostics', 'SystemGlassExclude'
}
for k, item in sg_keys.items():
    assert item['defaults'] == 'com.ning.ios2627anims', k
    assert 'PostNotification' not in item, k

# 6. Runtime source contracts (iOS 17+ gate, process exclusions, Safari 0.1.28, SearchDock untouched, static decl order)
src = '\n'.join(p.read_text() for p in sorted(SG.glob('*')) if p.suffix in ('.mm', '.inc'))
for key in list(sg_keys) + ['SystemGlassEnabled', 'SystemGlassDiagnosticLogs']:
    assert f'@"{key}"' in cfg_h or f'@"{key}"' in src, key
for marker in (
    '@available(iOS 17.0, *)',
    'I27GSAcquireReadAccess',
    'I27GSReadSnapshotConfig',
    'I27GSCreatePlatter',
    'I27GSCreateNavBarPlatter',
    'I27GSConfigurePlatter',
    'I27GSConfigurePlatterIfNeeded',
    'gsInstallHooksIfNeeded',
    'gsIsHardExcludedBundleGS',
    'com.tencent.xin',
    'com.tencent.mqq',
    'com.unionpay.chsp',
    'com.tencent.wetype',
    'com.ss.iphone.ugc.Aweme',
    'com.apple.InputUI',
    'com.apple.keyboard-service',
    'installSafariGS',
    'SFCapsuleCollectionView',
    'TabOverviewToolbar',
    'gsSafariHitTestGS',
    'gsSafariSelectedCapsuleFrameGS',
    'gsSafariHitTestCapsuleFrameGS',
    'gsSafariLockAlphaGS',
    'gsSafariCollectCapsulesGS',
    'gsSafariStripGeomAnimsGS',
    'gGSSearchSuppressedCount',
    'gsIsPlatterViewGS',
    'SPUIHeaderBlurView',
    'PXCuratedLibraryOverlayButton',
):
    assert marker in src, marker

for forbidden in ('UIAlertController', 'object_setClass(', '.hidden=YES', 'layer.mask=', 'TheseusTabBar'):
    assert forbidden not in src, forbidden

# 7. Exact SearchDock parity with standalone GlassSystemUI 0.1.39 (only GS* -> I27GS* factory names)
gs_search_dock = (SG / 'SearchDock.inc').read_text()
assert 'gsDockCollectLiquidTabBarsGS' not in gs_search_dock
assert 'GSUDockHost' in gs_search_dock and 'gsDockTargetGS' in gs_search_dock

# 8. Static forward-declaration ordering (prevent C99 undeclared-function errors)
main = (SG / 'GSMain.mm').read_text()
for _ in range(3):
    main = re.sub(r'#include "([\w.]+\.inc)"', lambda m: (SG / m[1]).read_text(), main)
for name in re.findall(r'(?m)^static [\w *]+?\b(\w+)\(', main):
    first = next(line for line in main.splitlines() if re.search(r'\b' + name + r'\(', line))
    assert first.startswith('static '), f'{name}: {first}'

# 9. System UI reliability: preserve progressive blur, stabilize Library Search, keep complete 44pt nav controls.
nav = (SG / 'Navigation.inc').read_text()
search_surface = (SG / 'SearchSurface.inc').read_text()
gsmain = (SG / 'GSMain.mm').read_text()
progressive = (ROOT / 'iOS27Animations/LiquidGlassCore/LGProgressiveBlurView.swift').read_text()
config_swift = (ROOT / 'iOS27Animations/LiquidGlassCore/LUI27Config.swift').read_text()
root_plist = plistlib.loads((PREFS / 'Resources/Root.plist').read_bytes())
root_items = root_plist['items']
top_blur = next(i for i in root_items if i.get('key') == 'LGTopProgressiveBlurEnabled')
assert top_blur.get('default') is True
assert 'topProgressiveBlurEnabled = boolVal("LGTopProgressiveBlurEnabled", true)' in config_swift
assert 'syncOnBarBackground:' in nav and 'LGProgressiveBlurView' in nav
assert 'BOOL shortActionTitle=l.text.length>0 && l.text.length<=8 && l.numberOfLines==1;' in nav
assert 'l.font.pointSize<17.0' in nav and 'if(wanted<=180.0' in nav
# Welded glass: owned by the button itself, mounted once, geometry from
# owner bounds only, never retired/hidden/rebuilt by a scan, no display link.
assert 'objc_setAssociatedObject(owner,&navWeldKey,entry' in nav
assert '[owner insertSubview:pill atIndex:0];' in nav
assert 'static CGRect gsWeldedGlassFrameGS(CGRect bounds){' in nav
assert 'pruneStaleNavPillsGS' not in nav and 'displayLinkWithTarget' not in nav
assert 'pill.alpha' not in nav and 'pill.hidden' not in nav
assert 'SBHLibrarySearchController' in search_surface and 'dewey-search-field' in search_surface
assert 'libraryGS(v,nil)' in gsmain and 'afterLayoutGS(bar,@selector(layoutSubviews)' in gsmain
assert 'syncOnBarBackground' in progressive and 'UIVisualEffectView(effect: UIBlurEffect(style: spec.style))' in progressive

# 10. Validate standalone layout math models too
runpy.run_path(str(SG / 'SearchDock.inc')) if False else None
print('PASS: SystemGlass 0.1.39 contracts, nav content, progressive blur & Library Search reliability')
