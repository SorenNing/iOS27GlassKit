#!/usr/bin/env python3
"""Production CPU regressions; portable C++ execution is not a GPU/device claim."""
import hashlib
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]

# Exact, sole optical exception to the released-025 renderer hashes. Never
# regenerate baseline-025-optics.json from the adjusted production renderer.
# Three lifecycle files retain their original hashes under lifecycle_files_027_to_028;
# test_dock_appearance.py reverses only the explicit 027->028 hunks before hashing.
LIGHT60_BLOCK = '''    // 0.1.27: user-requested +60% to the previously listed lighting/shadow parameters only.
    outParams->rimGlow *= 1.6f;
    outParams->specularIntensity *= 1.6f;
    outParams->specularFocus *= 1.6f;
    outParams->lensContour *= 1.6f;
    outParams->lensLight.x *= 1.6f;
    outParams->lensFall.z *= 1.6f;
    outParams->glassHighlight.x *= 1.6f;
    outParams->glassHighlight.y *= 1.6f;
    outParams->glassHighlight.z *= 1.6f;
    outParams->glassShadow.z *= 1.6f;
    outParams->glassShadow.w *= 1.6f;
'''
BUILDER_TAIL = '    outParams->lens26Items = simd_make_float4(11.2f * scale, 0.0f, 0.0f, 0.0f);\n'
OPTICS029_BLOCK = """    // 0.1.29 (-25% refraction) + 0.1.30 (-20% shadow) + 0.1.32 (original side band + 0.48x glow):
    // inner ring shadow at 0.06 * 1.8 * 0.8 = 0.0864; outer drop shadow is cast by the unclipped native host CALayer in NGDock.mm (glassShadow.y stays 0).
    outParams->mergeParams.w *= 0.75f;
    outParams->chainInner.x *= 0.75f;
    outParams->glassOuter.x *= 0.75f;
    outParams->glassShadow.x = 0.06f * 1.8f * 0.8f;
"""
BAND033_BLOCK = '    // 0.1.33: restore the upstream Clear side-band colour bias.\n    outParams->glassRim.w = -0.3f;\n'
COMPAT029 = '    // Kept for ABI compatibility; 029 never enables background Gaussian sampling.\n    (void)hasCoarseBlur;\n'


def strip_authorized_029(builder):
    if builder.count(BAND033_BLOCK) != 1 or not builder.endswith(OPTICS029_BLOCK + BAND033_BLOCK + '}'):
        raise AssertionError('expected sole 029 amplitude and 033 band-bias blocks at builder tail')
    builder = builder.replace(BAND033_BLOCK, '', 1)
    if builder.count(OPTICS029_BLOCK) != 1:
        raise AssertionError('duplicate 029 amplitude block')
    if builder.count(COMPAT029) != 1:
        raise AssertionError('missing exact no-blur compatibility hunk')
    old = 'outParams->glassBlur = simd_make_float4(0.0f, 0.0f, isDark ? 1.0f : 0.0f, 0.0f);'
    if builder.count(old) != 1:
        raise AssertionError('029 must disable Gaussian sampling unconditionally')
    return builder.replace(OPTICS029_BLOCK, '', 1).replace(COMPAT029, '', 1).replace(
        old, old.replace(', 0.0f);', ', hasCoarseBlur ? 1.0f : 0.0f);'), 1)


def strip_authorized_light60(builder):
    """Fail closed: strip only this exact block, once, at the builder's end."""
    if builder.count(LIGHT60_BLOCK) != 1 or not builder.endswith(BUILDER_TAIL + LIGHT60_BLOCK + '}'):
        raise AssertionError('expected sole exact +60% block immediately after lens26Items at builder tail')
    return builder.replace(LIGHT60_BLOCK, '', 1)


def frozen025_source():
    baseline = json.loads((ROOT / 'tests/baseline-025-optics.json').read_text())
    path = 'tests/Harness/NGBaseline025Renderer.mm'
    data = (ROOT / path).read_bytes()
    if hashlib.sha256(data).hexdigest() != baseline['unchanged_files'][path]:
        raise AssertionError('released-025 renderer bytes changed')
    return data.decode()


def function(source, name):
    match = re.search(r'^(?:static )?(?:void|RenderUniformSet) ' + name + r'\(', source, re.M)
    if not match:
        raise AssertionError('missing definition: ' + name)
    begin = source.index('{', match.start())
    depth = 1
    end = begin + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[match.start():end]

def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()

def gpu_commands(source):
    tail = source[source.index('    // Pass 1 & 2:'):source.index('\nvoid NGTheseusRendererShutdown')]
    tail = tail.replace('    NGTheseusGlassParams params;\n    NGTheseusBuildClearParams(vpW, vpH, radiusPt, pixelsPerPoint, isDark, continuousCapsule, true, &params);', '    UNIFORMS_FROM_EXACT_KEY')
    tail = tail.replace('    const NGTheseusGlassParams &params = uniforms.glass;', '    UNIFORMS_FROM_EXACT_KEY')
    return tail

def compile_run(code):
    compiler = shutil.which('clang++') or shutil.which('c++')
    if not compiler:
        raise RuntimeError('C++ compiler required for real CPU regression execution')
    with tempfile.TemporaryDirectory(prefix='ng-exact-') as tmp:
        src = pathlib.Path(tmp) / 'main.cpp'
        binary = pathlib.Path(tmp) / 'regressions'
        src.write_text(code)
        compile_result = subprocess.run([compiler, '-std=c++17', '-O2', '-pthread', '-Wall', '-Wextra', '-Werror',
                        '-I', str(ROOT / 'backboard'), str(src), '-o', str(binary)],
                       capture_output=True, text=True, timeout=180)
        if compile_result.returncode:
            raise AssertionError(compile_result.stdout + compile_result.stderr)
        result = subprocess.run([str(binary)], capture_output=True, text=True, timeout=180)
        if result.returncode:
            raise AssertionError(f'C++ regression exited {result.returncode}:\n' + result.stdout + result.stderr)
        print(result.stdout.strip())
        return result.stdout

# Reverse only the reviewed MRU hunk before checking the original header hash.
CACHE_MRU_BEFORE = '''    uint64_t sequence_ = 0;
public:
    void clear() {
        for (auto &e : entries_) e.valid = false;
        sequence_ = 0;
    }
    template <typename Builder>
    const Value &get(const Key &key, Builder build) {
        Entry *victim = &entries_[0];
        for (auto &e : entries_) {
            if (e.valid && e.key == key) {
                e.used = ++sequence_;
                return e.value;
            }
            if (!e.valid || (victim->valid && e.used < victim->used)) victim = &e;
        }
        victim->value = build(key);
        victim->key = key;
        victim->valid = true;
        victim->used = ++sequence_;
        return victim->value;
    }
'''
CACHE_MRU_AFTER = '''    uint64_t sequence_ = 0;
    size_t lastHit_ = 0;
public:
    void clear() {
        for (auto &e : entries_) e.valid = false;
        sequence_ = 0;
        lastHit_ = 0;
    }
    template <typename Builder>
    const Value &get(const Key &key, Builder build) {
        Entry &mru = entries_[lastHit_];
        if (mru.valid && mru.key == key) {
            mru.used = ++sequence_;
            return mru.value;
        }
        size_t victim = 0;
        for (size_t i = 0; i < Capacity; ++i) {
            Entry &e = entries_[i];
            if (i != lastHit_ && e.valid && e.key == key) {
                e.used = ++sequence_;
                lastHit_ = i;
                return e.value;
            }
            if (!e.valid || (entries_[victim].valid && e.used < entries_[victim].used)) victim = i;
        }
        Entry &e = entries_[victim];
        e.value = build(key);
        e.key = key;
        e.valid = true;
        e.used = ++sequence_;
        lastHit_ = victim;
        return e.value;
    }
'''


class ExactPerformance(unittest.TestCase):
    def test_frozen_025_and_028_optics_preserved_except_exact_029_hunks(self):
        baseline = json.loads((ROOT / 'tests/baseline-025-optics.json').read_text())
        b028 = json.loads((ROOT / 'tests/baseline-028-to-029-optics.json').read_text())
        source = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        frozen28 = (ROOT / 'tests/Harness/NGBaseline027ExpectedRenderer.mm').read_text()
        restored28 = strip_authorized_029(function(source, 'NGTheseusBuildClearParams'))
        self.assertEqual(digest(restored28), b028['builder028_sha256'])
        self.assertEqual(restored28, function(frozen28, 'NGTheseusBuildClearParams'))
        for name, expected in baseline['functions'].items():
            actual = function(frozen28 if name == 'EncodeBlurPass' else source, name)
            if name == 'NGTheseusBuildClearParams':
                actual = strip_authorized_light60(strip_authorized_029(actual))
            self.assertEqual(digest(actual), expected, name)
        # Old GPU baseline stays pinned and executable, but it is not 029's oracle.
        normalized28 = frozen28.replace('NGBaseline027ExpectedRendererShutdown', 'NGTheseusRendererShutdown')
        self.assertEqual(digest(gpu_commands(normalized28)), baseline['gpu_commands'])
        frontend029 = json.loads((ROOT / 'tests/baseline-028-to-029-frontend.json').read_text())['files']
        for path, expected in {**baseline['unchanged_files'], **b028['unchanged_files']}.items():
            if path == 'backboard/NGExactCache.h':
                current = (ROOT / path).read_bytes()
                after = CACHE_MRU_AFTER.encode()
                self.assertEqual(current.count(after), 1, path)
                restored = current.replace(after, CACHE_MRU_BEFORE.encode(), 1)
                self.assertEqual(hashlib.sha256(restored).hexdigest(), expected, path)
            elif path in frontend029:
                restored = (ROOT / path).read_text()
                for patch in frontend029[path]:
                    self.assertEqual(restored.count(patch['after']), 1, path)
                    restored = restored.replace(patch['after'], patch['before'], 1)
                self.assertEqual(digest(restored), expected, path)
            else:
                self.assertEqual(hashlib.sha256((ROOT / path).read_bytes()).hexdigest(), expected, path)
        start = source.index('    float pixelsPerPoint = 3.0f;')
        end = source.index('\n    // One full-resolution composite.', start)
        self.assertEqual(digest(source[start:end]), b028['geometry028_sha256'])
        self.assertNotIn('sleep', source)
        self.assertNotIn('waitUntilCompleted', source)

    def test_029_strip_rejects_missing_duplicate_moved_or_altered_hunks(self):
        source = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        builder = function(source, 'NGTheseusBuildClearParams')
        invalid = [builder.replace(BAND033_BLOCK, ''), builder.replace(BAND033_BLOCK, BAND033_BLOCK*2),
                   builder.replace('glassRim.w = -0.3f', 'glassRim.w = 0.0f'),
                   builder.replace(OPTICS029_BLOCK, ''), builder.replace(OPTICS029_BLOCK, OPTICS029_BLOCK*2),
                   builder.replace('chainInner.x *= 0.75f', 'chainInner.y *= 0.75f'),
                   builder.replace('glassOuter.x *= 0.75f', 'glassOuter.x *= 0.8f'),
                   builder.replace(COMPAT029, ''), builder.replace(OPTICS029_BLOCK, OPTICS029_BLOCK+'    outParams->iorFactor *= 0.75f;\n')]
        for value in invalid:
            with self.assertRaises(AssertionError): strip_authorized_029(value)
        unauthorized = builder.replace('outParams->opacity = 1.0f;', 'outParams->opacity = 0.5f;')
        self.assertNotEqual(digest(strip_authorized_029(unauthorized)), digest(strip_authorized_029(builder)))

    def test_light60_strip_rejects_missing_duplicate_moved_or_altered_blocks(self):
        frozen = function(frozen025_source(), 'NGTheseusBuildClearParams')
        adjusted = frozen[:-1] + LIGHT60_BLOCK + '}'
        self.assertEqual(strip_authorized_light60(adjusted), frozen)
        invalid = [frozen, adjusted.replace('rimGlow *= 1.6f', 'rimGlow *= 1.5f'),
                   adjusted.replace('lensLight.x *=', 'lensLight.y *='),
                   adjusted.replace(LIGHT60_BLOCK, LIGHT60_BLOCK * 2),
                   adjusted.replace(LIGHT60_BLOCK, LIGHT60_BLOCK + '    outParams->opacity *= 1.6f;\n'),
                   adjusted.replace(BUILDER_TAIL + LIGHT60_BLOCK, LIGHT60_BLOCK + BUILDER_TAIL)]
        for builder in invalid:
            with self.subTest(builder=builder[-700:]):
                with self.assertRaises(AssertionError):
                    strip_authorized_light60(builder)
        unauthorized = adjusted.replace('outParams->opacity = 1.0f;', 'outParams->opacity = 0.5f;')
        self.assertNotEqual(digest(strip_authorized_light60(unauthorized)), digest(frozen))

    def test_light60_expected_renderer_is_only_frozen025_plus_authorized_gain(self):
        frozen = frozen025_source()
        expected = frozen.replace('NGBaseline025', 'NGBaseline027Expected')
        builder = function(expected, 'NGTheseusBuildClearParams')
        expected = expected.replace(builder, builder[:-1] + LIGHT60_BLOCK + '}', 1)
        actual = (ROOT / 'tests/Harness/NGBaseline027ExpectedRenderer.mm').read_text()
        self.assertEqual(actual, expected, 'GPU expectation must derive only from the frozen-025 renderer')

    def test_gpu_harness_keeps_independent_029_and_original_health_thresholds(self):
        source = (ROOT / 'tests/Harness/NGDockTests.mm').read_text()
        self.assertIn('NGReference029RenderToDestination(device, referenceLibrary, comparison', source)
        self.assertIn('backboard.gpu.optics029_expected_byte_exact_12_scenes', source)
        self.assertIn('for (unsigned i = 0; i < 12; ++i)', source)
        self.assertIn('comparedScenes == 12 && comparedBytes > 0 && maxChannelDelta <= 1 && differentBytes * 1000 <= comparedBytes', source)
        self.assertIn('backboard.gpu.optics029_face_alpha_rim_health', source)
        self.assertIn('(maxFaceErr255 <= 4.0) && (bbPx[ck + 3] >= 250) && (bbPx[3] == 0) && (rimLuma > centerLuma)', source)
        self.assertIn('[origMeta[@"matchesClearPreset"] boolValue]', source)
        self.assertIn('backboard.gpu.optics029_high_frequency_no_blur', source)
        self.assertIn('backboard.gpu.inner_ring_shadow_verified', source)
        self.assertIn('backboard.gpu.edge_glow_reduced40_verified', source)
        self.assertIn('multiLsbBrighterGlowPixels == 0 && significantBrighterGlowPixels <= 64 && maxBrighterJump255 <= 1.0', source)
        self.assertIn('backboard.gpu.top_bottom_black_line_removed_verified', source)
        self.assertIn('backboard.gpu.original_lateral_edge_restored_verified', source)
        self.assertIn('rimGlowReductionRatio', source)
        self.assertIn('rimGlowReductionFrom030Ratio', source)
        self.assertIn('reference029-noshadow', source)
        self.assertIn('reference029-fullglow', source)
        self.assertIn('zero_bias_control', source)
        self.assertIn('reference029-prev030', source)
        self.assertIn('0.144', source)
        self.assertIn('0.2016', source)
        self.assertNotIn('backboard.gpu.light60_expected_byte_exact_12_scenes', source)

    def test_real_029_params_match_independent_frozen028_bytes_100000(self):
        frozen = frozen025_source()
        current = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        frozen28 = (ROOT / 'tests/Harness/NGBaseline027ExpectedRenderer.mm').read_text()
        reference = (ROOT / 'tests/Harness/NGReference029Renderer.mm').read_text()
        hdr = (ROOT / 'backboard/NGTheseusClearRenderer.h').read_text()
        structs = hdr[hdr.index('typedef struct NGTheseusBlurParams'):hdr.index('#ifdef __cplusplus\nstatic_assert')]
        builders = []
        for namespace, source in (('frozen025', frozen), ('frozen028', frozen28), ('production029', current)):
            constants = '\n'.join(re.findall(r'^static constexpr float .*$', source, re.M))
            builders.append('namespace ' + namespace + ' {\n' + constants + '\n' +
                            function(source, 'NGTheseusBuildClearParams') + '\n}\n')
        independent = function(reference, 'NGReference029BuildClearParams').replace(
            'NGBaseline027ExpectedBuildClearParams(', 'frozen028::NGTheseusBuildClearParams(')
        builders.append('namespace reference029 {\n' + independent + '\n}\n')
        code = """#include <cassert>
#include <cmath>
#include <cstddef>
#include <cstdio>
#include <cstdint>
#include <cstring>
struct alignas(8) simd_float2 { float x, y; };
struct alignas(16) simd_float4 { float x, y, z, w; };
static simd_float2 simd_make_float2(float x, float y) { return {x,y}; }
static simd_float4 simd_make_float4(float x,float y,float z,float w) { return {x,y,z,w}; }
""" + structs + '\n' + '\n'.join(builders) + (ROOT / 'tests/light60-params-test.cpp').read_text()
        result = compile_run(code)
        self.assertIn('OPTICS029_FROZEN028_BYTES_EXACT_OK cases=100000 bytes=115200000', result)
        self.assertIn('authorized_scalars=6 preserved_bytes_per_case=1128 bright_scalars_unchanged=11 original_side_band=1', result)
        self.assertIn('88pt3x/optionB_ring_shadow=PASS', result)

    def test_real_uniform_cache_matches_uncached_production_bytes(self):
        source = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        hdr = (ROOT / 'backboard/NGTheseusClearRenderer.h').read_text()
        structs = hdr[hdr.index('typedef struct NGTheseusBlurParams'):hdr.index('#ifdef __cplusplus\nstatic_assert')]
        constants = '\n'.join(re.findall(r'^static constexpr float .*$', source, re.M))
        equations = '\n'.join(function(source, name) for name in
                               ['NGTheseusComputeBlurSpec', 'NGTheseusComputeGaussianWeights', 'NGTheseusBuildClearParams'])
        value = source[source.index('struct RenderUniformSet {'):source.index('static NGExactCache<')]
        code = '''#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <cstdint>
using std::isfinite;
#include "NGExactCache.h"
struct alignas(8) simd_float2 { float x, y; };
struct alignas(16) simd_float4 { float x, y, z, w; };
static simd_float2 simd_make_float2(float x, float y) { return {x,y}; }
static simd_float4 simd_make_float4(float x,float y,float z,float w) { return {x,y,z,w}; }
''' + structs + '\n' + constants + '\n' + equations + '\n' + value + r'''
static uint32_t state = 12345;
static uint32_t random32() { state ^= state << 13; state ^= state >> 17; return state ^= state << 5; }
int main() {
    static_assert(sizeof(NGTheseusGlassParams) == 1152, "production layout");
    static_assert(offsetof(NGTheseusGlassParams, tint) == 96, "production alignment");
    NGExactCache<NGRenderUniformKey, RenderUniformSet, 4> cache;
    unsigned calls = 0, checks = 0;
    auto build = [&](const NGRenderUniformKey &k) { ++calls; return BuildRenderUniformSet(k); };
    for (unsigned i = 0; i < 25000; ++i) {
        NGRenderUniformKey key{float(60 + random32()%1600), float(20 + random32()%400),
            float(random32()%20000)/100.f, float(50 + random32()%351)/100.f,
            float(25 + random32()%176)/100.f, bool(i&1), bool(i&2)};
        for (unsigned repeat = 0; repeat < 4; ++repeat) {
            auto actual = cache.get(key, build);
            NGTheseusGlassParams expected;
            NGTheseusBuildClearParams(key.width,key.height,key.radius,key.scale,key.isDark,key.continuousCapsule,false,&expected);
            assert(!memcmp(&actual.glass,&expected,sizeof(expected)));
            static_assert(sizeof(RenderUniformSet) == sizeof(NGTheseusGlassParams), "no blur uniforms");
            assert(actual.glass.glassBlur.w == 0.f);
            ++checks;
        }
    }
    assert(calls == 25000);
    unsigned before = calls;
    NGRenderUniformKey keys[4] = {{1,2,3,4,1,false,false},{2,2,3,4,1,false,false},
                                  {3,2,3,4,1,false,false},{4,2,3,4,1,false,false}};
    cache.clear();
    for (auto &k:keys) cache.get(k,build);
    for (unsigned i=0;i<1000;++i) cache.get(keys[i%4],build);
    assert(calls==before+4);
    auto next = keys[0]; next.width=std::nextafter(next.width,2.f);
    cache.get(next,build); assert(calls==before+5);
    next=keys[0]; next.width=-0.f; cache.get(next,build);
    next.width=0.f; before=calls; cache.get(next,build); assert(calls==before+1);
    cache.clear(); before=calls; cache.get(next,build); assert(calls==before+1);
    std::printf("UNIFORM_BYTES_EXACT_OK cases=%u bytes=%u cache_hits=75000 nextafter/signed_zero/reset=PASS\n", checks,checks*1152);
}
'''
        self.assertIn('UNIFORM_BYTES_EXACT_OK', compile_run(code))

    def test_mru_hit_checks_one_key_and_preserves_lru_order(self):
        code = r'''
#include <cassert>
#include <cstdio>
#include "NGExactCache.h"
struct Key {
    int id;
    static inline unsigned comparisons = 0;
    bool operator==(const Key &other) const { ++comparisons; return id == other.id; }
};
int main() {
    NGExactCache<Key, int, 4> cache;
    unsigned builds = 0;
    auto fetch = [&](int id) {
        assert(cache.get(Key{id}, [&](const Key &k) { ++builds; return k.id; }) == id);
    };
    for (int id = 0; id < 4; ++id) fetch(id);
    fetch(0); // Promote a non-MRU entry at the end of the backing array.
    Key::comparisons = 0;
    fetch(0);
    assert(Key::comparisons == 1 && builds == 4);
    fetch(4); // Must evict 1, not the just-promoted 0.
    fetch(0);
    fetch(2);
    fetch(3);
    assert(builds == 5);
    fetch(1);
    assert(builds == 6);
    cache.clear();
    Key::comparisons = 0;
    fetch(1);
    assert(Key::comparisons == 0 && builds == 7);
    std::puts("CACHE_MRU_LRU_RESET_OK");
}
'''
        self.assertIn('CACHE_MRU_LRU_RESET_OK', compile_run(code))

    def test_atomic_route_collisions_concurrency_and_negative_passthrough(self):
        code = (ROOT / 'tests/route-table-test.cpp').read_text()
        self.assertIn('ATOMIC_ROUTES_OK', compile_run(code))

if __name__ == '__main__':
    unittest.main()
