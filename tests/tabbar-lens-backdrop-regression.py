#!/usr/bin/env python3
"""Verify pure @glass-hq/liquid-glass optical engine contracts for TabBar & in-app glass:
- Zero legacy Theseus generated files
- Premultiplied alpha lgPage blend (no black edge halo)
- surface.output lens chaining (no raw page bleed inside drag lens)
- Global 120Hz backdrop loop + dynamic traitCollection dark/light color resolution
- Standalone search glass button + GlassGroup merge support
"""
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[1]
CORE = ROOT / 'iOS27Animations/LiquidGlassCore'
GEN = ROOT / 'iOS27Animations/TabBarFeature/Generated'

# 1. Zero legacy Theseus files in Generated/
legacy_theseus = sorted(p.name for p in GEN.glob('*Theseus*'))
assert not legacy_theseus, f'Unexpected legacy Theseus generated files: {legacy_theseus}'

# 2. Pure @glass-hq/liquid-glass Metal shader contracts
metal = (CORE / 'LiquidGlass.metal').read_text()
assert 'fragment float4 lgGlassFragment(' in metal
assert 'fragment float4 lgBlurPyramidFragment(' in metal
assert 'c.rgb + fallbackBg * (1.0f - c.a)' in metal

# 3. LGGlassSurface 120Hz global backdrop + surface.output chaining + 0.30s theme transition guard
surface = (CORE / 'LGGlassSurface.swift').read_text()
assert 'final class LGGlobalBackdropLoop' in surface
assert 'var keepOutputTexture: Bool = false' in surface
assert 'weak var compositeBackdropSurface: LGGlassSurface?' in surface
assert 'themeTransitionUntil' in surface

# 4. LGTabBar lens chaining + selection pill hide + GlassGroup merged search
tabbar = (CORE / 'LGTabBar.swift').read_text()
assert 'backgroundGlassView.keepOutputTexture = true' in tabbar
assert 'lensSurface.compositeBackdropSurface = backgroundGlassView' in tabbar
assert 'func ngSetSelectionPillHidden(_ hidden: Bool)' in tabbar
assert 'func ngSetMergedSearchRect(_ rectInSelf: CGRect?, light: LGFingerLight? = nil, searchView: UIView? = nil)' in tabbar
assert 'final class LGSearchGlassButton: UIView' in tabbar

# 5. LGMetalContext dynamic color resolution + Metal subtree detection + I27TB capture lock
ctx = (CORE / 'LGMetalContext.swift').read_text()
assert 'resolvedColor(with:' in ctx
assert 'containsExternalMetalLayer' in ctx
assert 'I27TBSystemTabCaptureBegin()' in ctx

# 6. Both CI workflows run this regression
for wf in ('.github/workflows/build-roothide.yml', '.github/workflows/build-arm64-rootless.yml'):
    assert 'tests/tabbar-lens-backdrop-regression.py' in (ROOT / wf).read_text(), wf

print('PASS pure @glass-hq/liquid-glass optical engine & TabBar lens-chaining contracts', flush=True)
