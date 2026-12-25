#!/usr/bin/env python3
"""Verify pure @glass-hq/liquid-glass optical engine contracts for iOS27GlassKit 1.0.20+:
- Zero legacy Theseus generated files
- Unified backboardd zero-copy 120Hz Metal engine (`LGBackboardRenderGlass` regular + clear)
- Universal in-app & SpringBoard UI glass route table (`com.ning.lgui.*` / `LN_UI_READY_STATE`)
- LGGlassSurface primary backboardd CABackdropLayer path (0% CPU, 0 drawHierarchy, 0 residue)
- LGTabBar synchronous backboardd geometry + lightweight lens-only drag optics (zero Files freeze)
- Container-level 1:1 morph.ts open/close animation with zero close-overlay ghosting
"""
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
CORE = ROOT / 'iOS27Animations/LiquidGlassCore'
GEN = ROOT / 'iOS27Animations/TabBarFeature/Generated'
NOTIF = ROOT / 'iOS27Animations/NotificationGlass'

# 1. Zero legacy Theseus files in Generated/
legacy_theseus = sorted(p.name for p in GEN.glob('*Theseus*'))
assert not legacy_theseus, f'Unexpected legacy Theseus generated files: {legacy_theseus}'

# 2. Pure @glass-hq/liquid-glass Metal shader contracts (in-app + unified backboard)
metal = (CORE / 'LiquidGlass.metal').read_text()
assert 'fragment float4 lgGlassFragment(' in metal
assert 'fragment float4 lgBlurPyramidFragment(' in metal
assert 'fragment float4 lgBackboardCopyFragment(' in metal
assert 'fragment float4 lgBackboardGlassFragment(' in metal
assert 'c.rgb + fallbackBg * (1.0f - c.a)' in metal

# 3. Unified backboardd renderer supports BOTH exact upstream `regular` & `clear` + 7-level pyramid
bb_h = (CORE / 'LGBackboardClearRenderer.h').read_text()
bb_mm = (CORE / 'LGBackboardClearRenderer.mm').read_text()
assert 'BOOL LGBackboardRenderGlass(' in bb_h
assert 'bool isRegular;' in bb_h
assert 'BOOL LGBackboardRenderGlass(' in bb_mm
assert 'BOOL LGBackboardRenderClear(' in bb_mm
assert 'kMaxPyramidLevels = 7' in bb_mm
assert 'if (req->isRegular)' in bb_mm
assert 'lgBackboardGlassFragment' in bb_mm

# 4. Universal zero-IPC UI glass routes registered in backboardd
ipc_h = (NOTIF / 'src/LNNotificationIPC.h').read_text()
reg_mm = (NOTIF / 'backboard/LNBackboardRegister.mm').read_text()
ren_mm = (NOTIF / 'backboard/GFBackboardRender.mm').read_text()
clr_mm = (NOTIF / 'backboard/GFTheseusClearRenderer.mm').read_text()
assert 'LN_UI_FILTER_PREFIX' in ipc_h
assert 'LN_UI_READY_STATE' in ipc_h
assert 'uiGlassRoutes' in reg_mm
assert 'registerUIGlass()' in reg_mm
assert 'publishUIReady(' in reg_mm
assert 'GFBackboardRenderUIGlass13(' in ren_mm
assert 'GFBackboardRenderUIGlass14(' in ren_mm
assert 'GFTheseusRenderUIGlassToDestination(' in clr_mm

# 5. LGGlassSurface primary backboardd 120Hz path + throttled safe-mode fallback + zero-window lens
surface = (CORE / 'LGGlassSurface.swift').read_text()
assert 'final class LGBackboardUIBridge' in surface
assert 'com.ning.lgui.backboard.ready' in surface
assert 'private func renderNativeBackboard()' in surface
assert 'var isUsingNativeBackboard: Bool = false' in surface
assert 'final class LGGlobalBackdropLoop' in surface
assert 'var skipWindowBackdropForLens: Bool = false' in surface
assert 'func computeRenderSignature(' in surface
assert 'func stableWindowRect(' in surface

# 6. LGTabBar zero-freeze backboardd background + lightweight drag lens + GlassGroup search
tabbar = (CORE / 'LGTabBar.swift').read_text()
assert 'backgroundGlassView.keepOutputTexture = false' in tabbar
assert 'lensSurface.skipWindowBackdropForLens = true' in tabbar
assert 'updateBackgroundGlassGeometryOnly()' in tabbar
assert 'func ngSetSelectionPillHidden(_ hidden: Bool)' in tabbar
assert 'func ngSetMergedSearchRect(_ rectInSelf: CGRect?, light: LGFingerLight? = nil, searchView: UIView? = nil)' in tabbar
assert 'final class LGSearchGlassButton: UIView' in tabbar

# 7. LiquidGlassEngine exact upstream recipe.ts values
eng = (CORE / 'LiquidGlassEngine.swift').read_text()
assert 'static func lowered(kind: LGMaterial)' in eng
assert 'r[Int(LG_RING_OPACITY)] = 0.06' in eng
assert 'r[Int(LG_SHADOW_ALPHA)] = 0.3' in eng

# 8. Container-level 1:1 morph.ts open/close animation with zero close-overlay ghosting
hooks = (CORE / 'LGControlsHooks.swift').read_text()
assert 'final class LGTouchAnchorTracker' in hooks
assert 'final class LGMenuMorphAnimator' in hooks
assert 'LGMenuCloseMorphOverlay' not in hooks
assert 'dismissalTransitionWillBegin' in hooks
assert 'i27lg.morphCloseTransform' in hooks
assert 'MainActor.assumeIsolated' not in hooks

# 9. Zero-IPC 20-float CAFilter matrix lens + Notification M03 shade contracts (1.0.21+)
assert 'fragment float4 lgLensGlassFragment(' in metal
assert 'fragment float4 lgLensBlurFragment(' in metal
assert 'fragment float4 lgLensReduceFragment(' in metal
assert 'BOOL LGBackboardRenderLens(' in bb_h
assert 'BOOL LGBackboardRenderLens(' in bb_mm
assert 'LN_LENS_FILTER_NAME' in ipc_h
assert 'registerLensFilter()' in reg_mm
assert 'GFBackboardRenderLens13(' in ren_mm
assert 'GFTheseusRenderLensToDestination(' in clr_mm
assert 'func makeLensFilter(' in surface
notif_mm = (NOTIF / 'src/LNNotification.mm').read_text()
assert '@implementation LNNotificationShade' in notif_mm
assert 'darkenFront:' in notif_mm
assert 'LNCompositorGlassLayer' in notif_mm

# 10. Both CI workflows run this regression
for wf in ('.github/workflows/build-roothide.yml', '.github/workflows/build-arm64-rootless.yml'):
    assert 'tests/tabbar-lens-backdrop-regression.py' in (ROOT / wf).read_text(), wf

print('PASS pure @glass-hq/liquid-glass backboardd zero-copy & morph.ts contracts', flush=True)
