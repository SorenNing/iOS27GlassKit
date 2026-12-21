"""Independent test-only 029 Option B GPU shader oracle, derived from pinned original.

Deliberately keeps all original unoptimized vendor paths (full chainNormal,
chainItem, unguarded glassLight, exterior blurredTexture fetch, unguarded
ngDockPlatterCoverage, and one-tap glassHalfResBackdrop) so the 12-scene GPU
byte-exact gate simultaneously proves Option B optics AND proves all production
GPU stutter/thermal optimizations produce 0 different bytes.
"""
import hashlib

DARK_HELPER_LATERAL = '''static float ngOracleCoverage(float d, float nx, float ny) {
    float hi = max(abs(nx), abs(ny));
    float lo = min(abs(nx), abs(ny));
    float outR = (hi + lo) * 0.5f;
    float ad = abs(d);
    if (ad >= outR) return d < 0.0f ? 1.0f : 0.0f;
    if (ad <= (hi - lo) * 0.5f || lo < 0.0001f) return clamp(0.5f - d / hi, 0.0f, 1.0f);
    float tail = outR - ad;
    float a = tail * tail / (2.0f * hi * lo);
    return d < 0.0f ? 1.0f - a : a;
}

static float ngOracleShade(float d, float nx, float ny, bool dark) {
    float nx2 = nx * nx;
    float edgeWeight = nx2 * nx2 * nx2;
    float inside = ngOracleCoverage(d, nx, ny);
    float alpha = 0.0f;
    if (edgeWeight > 0.0001f) {
        float near = ngOracleCoverage(d - 1.0f, nx, ny);
        float far = ngOracleCoverage(d - 2.0f, nx, ny);
        alpha = (near - inside) * ((dark ? 0.70f : 0.35f) * edgeWeight)
            + (far - near) * ((dark ? 0.34f : 0.17f) * edgeWeight);
    }
    if (inside > 0.0f) {
        float depth = max(-d, 0.0f);
        float bodyShade = 0.0f;
        if (ny < 0.0f) {
            float top = (depth - 33.0f) / 18.0f;
            bodyShade += 0.016f * exp(-top * top) * ny * ny;
        }
        float lat = depth / 35.0f;
        bodyShade += 0.021f * exp(-lat * lat) * nx2;
        alpha += bodyShade * inside;
    }
    return alpha;
}

'''

DARK_HELPER_360 = '''static float ngOracleCoverage(float d, float nx, float ny) {
    float hi = max(abs(nx), abs(ny));
    float lo = min(abs(nx), abs(ny));
    float outR = (hi + lo) * 0.5f;
    float ad = abs(d);
    if (ad >= outR) return d < 0.0f ? 1.0f : 0.0f;
    if (ad <= (hi - lo) * 0.5f || lo < 0.0001f) return clamp(0.5f - d / hi, 0.0f, 1.0f);
    float tail = outR - ad;
    float a = tail * tail / (2.0f * hi * lo);
    return d < 0.0f ? 1.0f - a : a;
}

static float ngOracleShade(float d, float nx, float ny, bool dark) {
    float inside = ngOracleCoverage(d, nx, ny);
    float near = ngOracleCoverage(d - 1.0f, nx, ny);
    float far = ngOracleCoverage(d - 2.0f, nx, ny);
    float alpha = (near - inside) * (dark ? 0.70f : 0.35f) + (far - near) * (dark ? 0.34f : 0.17f);
    if (inside > 0.0f) {
        float depth = max(-d, 0.0f);
        float bodyShade = 0.0f;
        if (ny < 0.0f) {
            float top = (depth - 33.0f) / 18.0f;
            bodyShade += 0.016f * exp(-top * top) * ny * ny;
        }
        float lat = depth / 35.0f;
        bodyShade += 0.021f * exp(-lat * lat) * nx * nx;
        alpha += bodyShade * inside;
    }
    return alpha;
}

'''

OLD_BAND = '''    float band = 0.0;
    float3 outside = back;
    float3 restore = float3(0.0);
    if (coverage < 1.0) {
        float dropD = glassFrameDistance(p - float2(0.0, params.glassShadow.w), center, halfSize, params, mergeShapes, mergeCount, mergeK);
        float drop = glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y);
        float c = cos(max(params.glassRim.y, 0.01));
        float reach = (1.0 - coverage) * clamp((GLASS_BAND_EXTENT_PT * px - frameD) / fw + 0.5, 0.0, 1.0);
        for (int side = 0; side < (generation26 ? 0 : 2); side++) {
            float facing = (side == 0) ? n.x : -n.x;
            float v = clamp((facing - c) / (1.0 - c), 0.0, 1.0) * reach;
            band += v / max(1.0 + GLASS_BAND_REMAP * (1.0 - v), 1e-6);
        }
        float3 lowered = min(glassFace(halfBack, params), halfBack);
        outside = (1.0 - drop) * mix(halfBack, lowered, band);
        restore = (1.0 - coverage) * (1.0 - drop) * (1.0 - band) * (back - halfBack);
    }

    float3 color = mix(outside, inside, coverage);
    color *= 1.0 + params.glassRim.w * band * (3.0 - 2.0 * color);
    color += restore;'''

NEW_BAND_ORACLE = '''    (void)halfBack;
    float3 color = inside;
    if (coverage < 1.0) {
        float dropD = glassFrameDistance(p - float2(0.0, params.glassShadow.w), center, halfSize, params, mergeShapes, mergeCount, mergeK);
        float drop = glassDropShadow(dropD, params.glassShadow.z, params.glassShadow.y);
        float3 outside = back * (1.0 - drop);
        color = mix(outside, inside, coverage);
    }'''


def reference_shader(original, original_band=True, dark_custom=False, glow_mix=0.48,
                     lateral_only=True, shade_gain=1.08, no_ring_shadow=False):
    if hashlib.sha256(original.encode()).hexdigest() != '608b0a6dd118a035c72c84009b56233d69e42b3020e95e9b184e72bf250db3fd':
        raise ValueError('reference requires original immutable shader')
    start = original.index('static float3 glassHalfResBackdrop(')
    end = original.index('\n}\n', start) + 3
    header = original[start:original.index('{', start)]
    identity = '''{
    constexpr sampler fullResolution(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    return float3(t.sample(fullResolution, uv).rgb);
}
'''
    source = original[:start] + header + identity + original[end:]
    assert source.count('static half4 glassRimComposite(') == 1
    assert source.count(OLD_BAND) == 1
    assert source.count('    float s = -frameD;') == 1
    glow_anchor = '    color += light * (glassVibrancy(color, params.glassHighlight) - color);'
    assert source.count(glow_anchor) == 1
    if no_ring_shadow:
        assert source.count('params.glassShadow.x * clamp(ring, 0.0, 1.0)') == 1
        source = source.replace(
            'params.glassShadow.x * clamp(ring, 0.0, 1.0)',
            '0.0f * clamp(ring, 0.0, 1.0)',
            1,
        )
    if not original_band:
        source = source.replace(OLD_BAND, NEW_BAND_ORACLE, 1)
    if dark_custom:
        helper = DARK_HELPER_LATERAL if lateral_only else DARK_HELPER_360
        source = source.replace('static half4 glassRimComposite(', helper + 'static half4 glassRimComposite(', 1)
        gain_lit = f'{shade_gain:.2f}f' if abs(shade_gain - round(shade_gain, 2)) < 1e-6 else f'{shade_gain:.6f}f'
        shade_stmt = (
            '    float shadeAlpha = ngOracleShade(frameD, n.x, n.y, params.glassHighlight.w < 0.5);\n'
            f'    color *= 1.0 - clamp(shadeAlpha * {gain_lit}, 0.0f, 1.0f);\n'
            '    float s = -frameD;'
        )
        source = source.replace('    float s = -frameD;', shade_stmt, 1)
    if glow_mix < 0.9999:
        glow_lit = f'{glow_mix:.2f}f'
        reduced_glow = (
            '    if (light > 0.0f) {\n'
            '        float3 glowed = clamp(color + light * (glassVibrancy(color, params.glassHighlight) - color), 0.0f, 1.0f);\n'
            '        float3 baseClamped = clamp(color, 0.0f, 1.0f);\n'
            f'        color = mix(baseClamped, glowed, {glow_lit});\n'
            '    }'
        )
        source = source.replace(glow_anchor, reduced_glow, 1)
    return source
