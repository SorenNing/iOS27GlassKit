"""Verify authorized shader edits and original Theseus Clear side-band restoration.
CPU execution validates the gain helper and byte-exact Vendor inverse, not Apple Metal compilation.
"""
from pathlib import Path
import hashlib, importlib.util, shutil, subprocess, tempfile, unittest

P = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('folder_lighting', P / 'tools/folder-lighting.py')
lighting = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lighting)


class LightingGain(unittest.TestCase):
    def test_performance_update_keeps_017_shader_byte_identical(self):
        generated = lighting.transform(lighting.VENDOR.read_bytes().decode())
        # SHA-256 of the generated input recorded by the 0.1.17 CI build.
        self.assertEqual(hashlib.sha256(generated.encode()).hexdigest(),
                         '4176fb29a5faa9df5c2036f1eef68f9a43f74fb1ccaab3e53359d9517f1533dc')

    def test_exact_patch_scope_and_inverse(self):
        original = lighting.VENDOR.read_text()
        generated = lighting.transform(original)
        self.assertEqual(sum(c for _, _, c in lighting.PATCHES), 9)
        self.assertIn((lighting.OPAQUE_FEATHER_BEFORE, lighting.OPAQUE_FEATHER_AFTER, 1), lighting.PATCHES)
        self.assertIn((lighting.OPAQUE_OUTSIDE_BEFORE, lighting.OPAQUE_OUTSIDE_AFTER, 1), lighting.PATCHES)
        self.assertEqual(generated.count('gfFolderEdgeAmplitude('), 5)
        self.assertNotIn('gfFolderPlatterShadeAlpha', generated)
        self.assertNotIn('gfFolderPlatterCoverage', generated)
        self.assertNotIn('color = half4(0.0h, 0.0h, 0.0h, half(shade));', generated)
        self.assertIn('outsideBackdrop', generated)
        inverse = generated
        for before, after, count in reversed(lighting.PATCHES):
            self.assertEqual(inverse.count(after), count)
            inverse = inverse.replace(after, before)
        self.assertEqual(inverse, original)
        with tempfile.TemporaryDirectory(prefix='gf-lighting-proof-') as d:
            output = Path(d) / 'Folder.metal'
            proof = lighting.build(output)
            self.assertEqual(proof['increasePercent'], 30)
            self.assertEqual(proof['gain'], 1.3)
            self.assertEqual(proof['edgeGlowMix'], 0.8)
            self.assertEqual(proof['edgeGlowReductionPercent'], 20)
            self.assertTrue(proof['originalSideBandRestored'])
            self.assertTrue(proof['opaqueBackdropOutsideSDF'])
            self.assertEqual(output.read_text(), generated)
            self.assertTrue(proof['geometryAndRefractionUnchanged'])
            self.assertTrue(proof['clearBlurUnchanged'])
            self.assertTrue(proof['geometryAndWidthsUnchanged'])
            self.assertEqual(proof['edgeShade']['mode'], 'original-theseus-side-band')
            self.assertFalse(proof['edgeShade']['legacySideBandReplaced'])
            self.assertTrue(proof['edgeShade']['customPlatterShadeRemoved'])
            shadow = proof['nativeShadow']
            self.assertEqual(shadow['color'], 'black')
            self.assertAlmostEqual(shadow['baseOpacity'] * shadow['gain'], 0.0156)
            self.assertEqual(shadow['opacity'], 0.0156)
            self.assertEqual(shadow['sigmaPt'], 2.8)
            self.assertEqual(shadow['offsetPt'], [0.0, 8.03])
            self.assertEqual(shadow['shaderAmount'], 0.0)
            self.assertFalse(shadow['implementedByGenerator'])

    def test_active_native_branch_preserves_original_side_band_and_glow(self):
        generated = lighting.transform(lighting.VENDOR.read_text())
        native = generated[generated.index('static half4 glassRimComposite('):
                           generated.index('// MARK: - Glass Rendering')]
        for expression in (
            'GLASS_BAND_EXTENT_PT * px - frameD',
            'GLASS_BAND_REMAP * (1.0 - v)',
            'float3 lowered = min(glassFace(halfBack, params), halfBack);',
            'outside = (1.0 - drop) * mix(halfBack, lowered, band);',
            'restore = (1.0 - coverage) * (1.0 - drop) * (1.0 - band) * (back - halfBack);',
            'color *= 1.0 + params.glassRim.w * band * (3.0 - 2.0 * color);',
            'color += restore;',
            'float3 glowed = clamp(color + gfFolderEdgeAmplitude(light) * (glassVibrancy(color, params.glassHighlight) - color), 0.0, 1.0);',
            'color = mix(baseClamped, glowed, 0.8);',
            'gfFolderEdgeAmplitude(params.glassShadow.x)',
            'gfFolderEdgeAmplitude(params.glassShadow.y)',
        ):
            self.assertEqual(native.count(expression), 1, expression)
        self.assertNotIn('gfFolderPlatterShadeAlpha', native)
        self.assertNotIn('gfFolderPlatterCoverage', native)
        self.assertEqual(
            generated.count('glassDropShadow(dropD, params.glassShadow.z, gfFolderEdgeAmplitude(params.glassShadow.y))'),
            2,
        )
        renderer = (P / 'backboard/GFTheseusClearRenderer.mm').read_text()
        self.assertIn('outParams->glassRim = simd_make_float4(1.0f, 1.30900f, 0.0f, 0.0f);', renderer)
        self.assertIn('outParams->glassShadow = simd_make_float4(0.0f, 0.0f,', renderer)

    def test_real_helper_host_execution(self):
        generated = lighting.transform(lighting.VENDOR.read_text())
        start = generated.index('static float gfFolderEdgeAmplitude(')
        end = generated.index('static half4 glassRimComposite(')
        helpers = generated[start:end]
        self.assertEqual(helpers.count('static float '), 1)
        source = '''#include <cmath>
#include <cstdio>
''' + helpers + r'''
int main() {
    if (gfFolderEdgeAmplitude(0.0f) != 0.0f) return 1;
    for (int i = -100000; i <= 100000; ++i) {
        float value = float(i) / 100000.0f;
        double expected = double(value) * 1.3;
        float actual = gfFolderEdgeAmplitude(value);
        if (std::fabs(double(actual) - expected) > 4.0e-7) return 2;
    }
    std::puts("LIGHTING_GAIN_OK samples=200001 gain=1.3 zero_preserved=1 original_side_band=1");
    return 0;
}
'''
        compiler = shutil.which('clang++') or shutil.which('g++')
        self.assertIsNotNone(compiler)
        with tempfile.TemporaryDirectory(prefix='gf-light-gain-') as d:
            f = Path(d) / 'test.cpp'
            exe = Path(d) / 'test'
            f.write_text(source)
            subprocess.run([compiler, '-std=c++17', str(f), '-o', str(exe)], check=True, timeout=60)
            result = subprocess.run([str(exe)], capture_output=True, text=True, check=True, timeout=15)
            self.assertIn('LIGHTING_GAIN_OK', result.stdout)
            print(result.stdout, flush=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
