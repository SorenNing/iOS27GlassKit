"""Verify the original Theseus Clear side-band dark rim is preserved untouched
from Vendor and validate its exact angular/distance profile on CPU.
CPU-only: no Metal SDK, generated resources, or device access required.
"""
from pathlib import Path
import importlib.util, shutil, subprocess, tempfile, unittest

P = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('folder_lighting', P / 'tools/folder-lighting.py')
lighting = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lighting)


class ShadeDistribution(unittest.TestCase):
    def test_original_theseus_side_band_preserved_and_verified(self):
        vendor = lighting.VENDOR.read_text()
        generated = lighting.transform(vendor)

        # Extract the side-band block from Vendor and generated glassRimComposite.
        def extract_side_band(src):
            a = src.index('    bool generation26 = params.glassRim.x > 1.5;')
            b = src.index('    if (tintColor.a > 0.001h) {')
            return src[a:b]

        vendor_block = extract_side_band(vendor)
        gen_block = extract_side_band(generated)
        expected_gen_block = vendor_block.replace(
            'glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y)',
            'glassDropShadow(dropD, params.glassShadow.z, gfFolderEdgeAmplitude(params.glassShadow.y))',
        )
        self.assertEqual(gen_block, expected_gen_block)
        self.assertNotIn('gfFolderPlatterShadeAlpha', generated)
        self.assertNotIn('gfFolderPlatterCoverage', generated)

        # Verify the exact original Theseus Clear side-band formula (glassRim.y = 1.30900 rad).
        source = r'''
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>

static float clampf(float x, float a, float b) { return std::min(std::max(x, a), b); }

static float originalTheseusSideBand(float frameD, float nx, float ny, float px, float rimAngleRad) {
    constexpr float GLASS_BAND_EXTENT_PT = 0.5333f;
    constexpr float GLASS_BAND_REMAP = 0.5f;
    float fw = std::max(std::abs(nx) + std::abs(ny), 1e-4f);
    float coverage = clampf(0.5f - frameD / fw, 0.0f, 1.0f);
    if (coverage >= 1.0f) return 0.0f;
    float c = std::cos(std::max(rimAngleRad, 0.01f));
    float reach = (1.0f - coverage) * clampf((GLASS_BAND_EXTENT_PT * px - frameD) / fw + 0.5f, 0.0f, 1.0f);
    float band = 0.0f;
    for (int side = 0; side < 2; ++side) {
        float facing = (side == 0) ? nx : -nx;
        float v = clampf((facing - c) / (1.0f - c), 0.0f, 1.0f) * reach;
        band += v / std::max(1.0f + GLASS_BAND_REMAP * (1.0f - v), 1e-6f);
    }
    return band;
}

static int checks = 0;
static void require(bool ok, const char* label) {
    ++checks;
    if (!ok) { std::printf("ORIGINAL_BAND_FAIL %s\n", label); std::exit(1); }
}

int main() {
    const double pi = 3.14159265358979323846;
    const float px = 3.0f;
    const float rimAngle = 1.30900f; // Theseus Clear glassRim.y (75 deg)

    // Top/bottom straight edges strictly zero across all distances.
    for (int i = -16; i <= 24; ++i) {
        float d = i * 0.25f;
        require(originalTheseusSideBand(d, 0.0f, 1.0f, px, rimAngle) == 0.0f, "bottom band zero");
        require(originalTheseusSideBand(d, 0.0f, -1.0f, px, rimAngle) == 0.0f, "top band zero");
    }

    // Left/right lateral edges peak near frameD = 0.75px (outside frameD=0, inside 0.5333*3=1.6px).
    float latLeft = originalTheseusSideBand(0.75f, -1.0f, 0.0f, px, rimAngle);
    float latRight = originalTheseusSideBand(0.75f, 1.0f, 0.0f, px, rimAngle);
    require(latLeft > 0.99f && latLeft <= 1.0001f, "lateral left peak ~1");
    require(std::abs(latLeft - latRight) < 1e-6f, "lateral symmetry");

    // 45-degree corner is smooth and positive (cos(45)=0.7071 > cos(75)=0.2588).
    float corner = originalTheseusSideBand(0.75f, std::cos(pi / 4.0), std::sin(pi / 4.0), px, rimAngle);
    require(corner > 0.45f && corner < latRight, "45-deg corner smooth positive taper");

    // Outside band extent (> 1.6 + 0.5*fw) returns strictly 0.
    require(originalTheseusSideBand(4.0f, 1.0f, 0.0f, px, rimAngle) == 0.0f, "far outside zero");
    require(originalTheseusSideBand(-2.0f, 1.0f, 0.0f, px, rimAngle) == 0.0f, "deep inside zero");

    // 720-angle mirror symmetry & finite [0, 1] bounds.
    for (int angle = 0; angle < 720; ++angle) {
        double theta = angle * pi / 360.0;
        float nx = std::cos(theta), ny = std::sin(theta);
        for (int i = -4; i <= 16; ++i) {
            float d = i * 0.25f;
            float b = originalTheseusSideBand(d, nx, ny, px, rimAngle);
            float mx = originalTheseusSideBand(d, -nx, ny, px, rimAngle);
            float my = originalTheseusSideBand(d, nx, -ny, px, rimAngle);
            require(std::isfinite(b) && b >= 0.0f && b <= 1.0001f, "finite bounded [0,1]");
            require(std::abs(b - mx) < 1e-6f && std::abs(b - my) < 1e-6f, "4-quadrant mirror symmetry");
        }
    }

    std::printf("ORIGINAL_THESEUS_BAND_OK checks=%d angular_normals=720 rimAngle=%.5f\n", checks, rimAngle);
    return 0;
}
'''
        compiler = shutil.which('clang++') or shutil.which('g++')
        self.assertIsNotNone(compiler)
        with tempfile.TemporaryDirectory(prefix='gf-orig-band-') as d:
            f = Path(d) / 'test.cpp'
            exe = Path(d) / 'test'
            f.write_text(source)
            subprocess.run([compiler, '-std=c++17', str(f), '-o', str(exe)], check=True, timeout=60)
            result = subprocess.run([str(exe)], capture_output=True, text=True, check=True, timeout=15)
            self.assertIn('ORIGINAL_THESEUS_BAND_OK', result.stdout)
            print(result.stdout, flush=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
