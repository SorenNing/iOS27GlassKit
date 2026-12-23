#!/usr/bin/env python3
"""Validate the code staged into the merged package (pure desktop only)."""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FEATURE = ROOT / 'iOS27Animations' / 'LiquidDesktopFeature'
spec = importlib.util.spec_from_file_location('desktop_build', FEATURE / 'build.py')
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
_, shaders = build.check()
assert set(shaders) == {'NG', 'GF', 'default'}
release = build.performance_sources()
profile = build.performance_sources(profile=True)
assert release.keys() == profile.keys()
for name, text in release.items():
    assert 'I27LD_PROFILE_SCOPE' not in text, name
    assert 'gf-frontend-state.json' not in text, name
    assert 'GFRenderDiagnostic(' not in text and 'GFReserveRenderDiagnostic(' not in text, name
assert 'gf-frontend-state.json' in profile['I27LD_GFFolder.mm']
assert 'GFRenderDiagnostic(' in profile['GFBackboardRender.mm']
assert 'addCompletedHandler:' not in release['GFBackboardRender.mm']
assert 'addCompletedHandler:' not in release['GFTheseusClearRenderer.mm']
assert 'struct FolderThreadState' in release['GFTheseusClearRenderer.mm']
assert 'I27LDDockIsGuardedPtr' in release['I27LD_NGDock.mm']
assert 'I27LDDockQueueRefresh' in release['I27LD_NGDockTweak.m']
assert 'I27LDIsNotifView' not in release['I27LD_GFFolder.mm']
assert 'CSQuickActionsButton' not in release['I27LD_GFFolder.mm']
assert 'I27LDSyncLargeFolderTint' in release['I27LD_GFFolder.mm']
assert 'isReplaceableBg' in release['I27LD_GFFolder.mm']
assert 'gI27LDOwnBgSwap' in release['I27LD_GFFolder.mm']
assert 'uniformPodZoom' in release['GFTheseusClearRenderer.h']
for configuration in (release, profile):
    assert 'podAxisErrorPx <= 2.0f' in configuration['GFTheseusClearRenderer.h']
    assert 'maxAxisScale < 0.992f * geomScale' in configuration['GFTheseusClearRenderer.h']
    assert 'w + 0.5f < gw * geomScale' in configuration['GFTheseusClearRenderer.h']
    assert 'outParams->glassRim.w = -0.22f;' in configuration['GFTheseusClearRenderer.mm']
    assert 'const BOOL skipDownPass = (pixelsPerPoint <= 1.6f);' in configuration['GFTheseusClearRenderer.mm']
    generated_folder = configuration['I27LD_GFFolder.mm']
    assert 'binding.isLibraryPod ? @0.5 : @1' in generated_folder
    assert 'binding.isLibraryPod ? @YES : @NO' in generated_folder
    assert 'disablesOccludedBackdropBlurs' in generated_folder
    assert 'I27LDSyncSparkFolderBg' in generated_folder and 'sparkFolderBackgroundView' in generated_folder
    assert 'live.needsConfigSync = YES;' in generated_folder and 'GFRefresh(icon);' in generated_folder
    assert 'material == lifecycle.ownedSmallBackdropView;' in generated_folder
    assert 'CGRectEqualToRect(currentBg.frame, view.bounds)' in generated_folder
assert b'sideWeight * sideBand' in shaders['GF']
assert b'fragment half4 glassQuarterDown4x4(' in shaders['NG']
assert b'fragment half4 glassQuarterBlurH(' in shaders['NG']
assert b'fragment half4 glassQuarterBlurV(' in shaders['NG']
assert b'fragment half4 glassQuarterDown4x4(' in shaders['GF']
assert b'fragment half4 glassQuarterBlurH(' in shaders['GF']
assert b'fragment half4 glassQuarterBlurV(' in shaders['GF']

folder = release['I27LD_GFFolder.mm']
assert folder.index('static void I27LDFolderQueueRefresh(BOOL reload);') < folder.index('static void I27LDFolderQueueRefresh(BOOL reload) {')
assert 'if (!state && !GFEnabled()) return;' in folder
assert 'if (!wasEnabled && GFEnabled()) I27LDFolderScanWindows();' in folder
assert 'requests.fetch_or(reload ? 3u : 1u' in folder and 'requests.exchange(0,' in folder
dock = release['I27LD_NGDock.mm']
assert 'if (gNGHasCachedReadyState) {' in dock
assert 'if (!binding && !objc_getAssociatedObject(dock, &kI27LDSeenDockKey)) {' in dock
print('PASS: pure desktop Dock/Folder routing, refresh, and diagnostics')
