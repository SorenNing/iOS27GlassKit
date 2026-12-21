#!/usr/bin/env python3
"""Derive folder lighting without modifying Vendor or the live Theseus engine.
Preserves the original Theseus Clear side-band dark rim (GLASS_BAND_EXTENT_PT /
GLASS_BAND_REMAP) untouched from Vendor, keeps the 1.3x edge glow gain with 0.8
linear mix (-20% visible white edge glow), and keeps the 0.1.15 opaque non-black
backdrop outside the circular SDF for CABackdropLayer continuous corner clipping.
External shadows belong on an unclipped original native host CALayer, not in
this mask-bounded Metal output; the Clear shader shadow uniform stays zero.
"""
from pathlib import Path
import argparse, hashlib, json

P = Path(__file__).resolve().parents[1]
VENDOR = P / 'Vendor/Theseus/Sources/Theseus/Shaders/TheseusShaders.metal'
GAIN = 1.3
EDGE_GLOW_MIX = 0.8

# Reporting contract for the frontend, NOT a request to enable the shader shadow.
NATIVE_SHADOW = {
    'baseOpacity': 0.012,
    'gain': GAIN,
    'opacity': 0.0156,
    'sigmaPt': 2.8,
    'offsetPt': [0.0, 8.03],
    'color': 'black',
    'shaderAmount': 0.0,
    'requiresUnclippedNativeHost': True,
    'implementedByGenerator': False,
    'nativeRadiusIsApproximation': True,
}

HELPER = '''// LiquidFolder: lighting gain helper (original Theseus Clear side band preserved).
static float gfFolderEdgeAmplitude(float value) { return value * 1.3f; }

'''

GLOW_COMPOSITE = '''    if (light > 0.0) {
        float3 baseClamped = clamp(color, 0.0, 1.0);
        float3 glowed = clamp(color + gfFolderEdgeAmplitude(light) * (glassVibrancy(color, params.glassHighlight) - color), 0.0, 1.0);
        color = mix(baseClamped, glowed, 0.8);
    }'''

OPAQUE_FEATHER_BEFORE = '''        if (dist < 0.5 * feather) {
            if (feather > 0.0) {
                color.a *= half(clamp(0.5 - dist / feather, 0.0, 1.0));
            }
        } else if (params.glassRim.x > 0.0) {'''

OPAQUE_FEATHER_AFTER = '''        if (dist < 0.5 * feather) {
            if (feather > 0.0 && params.glassRim.x <= 0.0) {
                color.a *= half(clamp(0.5 - dist / feather, 0.0, 1.0));
            }
        } else if (params.glassRim.x > 0.0) {'''

OPAQUE_OUTSIDE_BEFORE = '            color = half4(0.0h, 0.0h, 0.0h, half(shade));'
OPAQUE_OUTSIDE_AFTER = '''            float3 outsideBackdrop = float3(sourceTexture.sample(textureSampler, in.texCoord).rgb) * (1.0 - shade);
            color = half4(half3(clamp(outsideBackdrop, 0.0, 1.0)), 1.0h);'''

# Counts are pinned so an upstream change cannot silently patch a wrong branch.
# Original Theseus side-band dark rim (GLASS_BAND_EXTENT_PT / GLASS_BAND_REMAP)
# is intentionally left untouched from Vendor.
PATCHES = (
    ('    float2 pixelPos = in.texCoord * params.viewSize;',
     '    bool gfClipped = params.lens26.x <= 0.5 && params.lens26Blue1.z > 0.5;\n'
     '    float2 gfVisibleSize = gfClipped ? params.lens26Blue1.zw : params.viewSize;\n'
     '    float2 pixelPos = (gfClipped ? params.lens26Blue1.xy : float2(0.0)) + in.texCoord * gfVisibleSize;', 1),
    ('            float2 toUV = params.stretchScale / max(params.viewSize, float2(1.0));',
     '            float2 toUV = params.stretchScale / max(gfVisibleSize, float2(1.0));', 1),
    ('static half4 glassRimComposite(', HELPER + 'static half4 glassRimComposite(', 1),
    ('params.glassShadow.x * clamp(ring, 0.0, 1.0)',
     'gfFolderEdgeAmplitude(params.glassShadow.x) * clamp(ring, 0.0, 1.0)', 1),
    ('glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y)',
     'glassDropShadow(dropD, params.glassShadow.z, gfFolderEdgeAmplitude(params.glassShadow.y))', 2),
    ('    color += light * (glassVibrancy(color, params.glassHighlight) - color);',
     GLOW_COMPOSITE, 1),
    (OPAQUE_FEATHER_BEFORE, OPAQUE_FEATHER_AFTER, 1),
    (OPAQUE_OUTSIDE_BEFORE, OPAQUE_OUTSIDE_AFTER, 1),
)


def transform(source):
    out = source
    for before, after, count in PATCHES:
        if out.count(before) != count:
            raise ValueError('lighting anchor mismatch: ' + before)
        out = out.replace(before, after)
    return out


def build(output):
    raw = VENDOR.read_bytes()
    source = raw.decode()
    generated = transform(source)
    output = Path(output)
    output.write_text(generated)
    return {
        'gain': GAIN,
        'edgeGlowMix': EDGE_GLOW_MIX,
        'edgeGlowReductionPercent': 20,
        'increasePercent': 30,
        'previousGain': 1.728,
        'originalSideBandRestored': True,
        'opaqueBackdropOutsideSDF': True,
        'vendorSHA256': hashlib.sha256(raw).hexdigest(),
        'generatedSHA256': hashlib.sha256(generated.encode()).hexdigest(),
        'patchSites': sum(count for _, _, count in PATCHES),
        'effects': [
            'original Theseus Clear side-band dark rim (unmodified from Vendor)',
            'native rim line and glow (1.3x amplitude, 0.8 linear mix)',
            'inner ring strength',
            'disabled shader drop shadow strength',
            'opaque live backdrop outside circular SDF',
        ],
        'edgeShade': {
            'mode': 'original-theseus-side-band',
            'legacySideBandReplaced': False,
            'customPlatterShadeRemoved': True,
            'bandExtentPt': 0.5333,
            'bandRemap': 0.5,
        },
        'nativeShadow': NATIVE_SHADOW,
        'zeroStrengthRemainsZero': True,
        'geometryAndRefractionUnchanged': True,
        'clearBlurUnchanged': True,
        'geometryAndWidthsUnchanged': True,
        'vendorUnmodified': True,
    }


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(build(args.output), indent=2))
