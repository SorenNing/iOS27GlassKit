// Portable real-C++ driver. test_performance_exact.py prepends the production
// layout and separately extracted frozen025/frozen028/production029/reference029 builders.
#include <cstdlib>
#include <limits>

// Independent specification: these values are applied to frozen-025 output,
// never to output from the current builder or to an extracted production block.
static void ApplyIndependentLight60Expectation(NGTheseusGlassParams &expected) {
    expected.rimGlow *= 1.6f;
    expected.specularIntensity *= 1.6f;
    expected.specularFocus *= 1.6f;
    expected.lensContour *= 1.6f;
    expected.lensLight.x *= 1.6f;
    expected.lensFall.z *= 1.6f;
    expected.glassHighlight.x *= 1.6f;
    expected.glassHighlight.y *= 1.6f;
    expected.glassHighlight.z *= 1.6f;
    expected.glassShadow.z *= 1.6f;
    expected.glassShadow.w *= 1.6f;
}

static constexpr size_t kLightOffsets[] = {
    offsetof(NGTheseusGlassParams, rimGlow),
    offsetof(NGTheseusGlassParams, specularIntensity),
    offsetof(NGTheseusGlassParams, specularFocus),
    offsetof(NGTheseusGlassParams, lensContour),
    offsetof(NGTheseusGlassParams, lensLight) + offsetof(simd_float4, x),
    offsetof(NGTheseusGlassParams, lensFall) + offsetof(simd_float4, z),
    offsetof(NGTheseusGlassParams, glassHighlight) + offsetof(simd_float4, x),
    offsetof(NGTheseusGlassParams, glassHighlight) + offsetof(simd_float4, y),
    offsetof(NGTheseusGlassParams, glassHighlight) + offsetof(simd_float4, z),
    offsetof(NGTheseusGlassParams, glassShadow) + offsetof(simd_float4, z),
    offsetof(NGTheseusGlassParams, glassShadow) + offsetof(simd_float4, w),
};
static_assert(sizeof(kLightOffsets) / sizeof(kLightOffsets[0]) == 11, "only 11 scalar gains");

static uint32_t BitsAt(const NGTheseusGlassParams &params, size_t offset) {
    uint32_t value;
    std::memcpy(&value, reinterpret_cast<const uint8_t *>(&params) + offset, sizeof(value));
    return value;
}

static void RequireBytes(const NGTheseusGlassParams &actual, const NGTheseusGlassParams &expected,
                         unsigned sample, unsigned flags, const char *label) {
    if (std::memcmp(&actual, &expected, sizeof(expected)) == 0) return;
    const auto *a = reinterpret_cast<const uint8_t *>(&actual);
    const auto *e = reinterpret_cast<const uint8_t *>(&expected);
    for (size_t j = 0; j < sizeof(expected); ++j) {
        if (a[j] == e[j]) continue;
        std::fprintf(stderr, "%s sample=%u flags=%u byte=%zu actual=%02x expected=%02x\n",
                     label, sample, flags, j, a[j], e[j]);
        std::abort();
    }
}

static void RequireOtherBytesUnchanged(const NGTheseusGlassParams &actual,
                                      const NGTheseusGlassParams &frozen, unsigned sample, unsigned flags) {
    NGTheseusGlassParams restored;
    std::memcpy(&restored, &actual, sizeof(restored));
    for (size_t offset : kLightOffsets) {
        // All 11 are nonzero in the frozen builder, including shadow sigma/offset.
        assert(BitsAt(actual, offset) != BitsAt(frozen, offset));
        std::memcpy(reinterpret_cast<uint8_t *>(&restored) + offset,
                    reinterpret_cast<const uint8_t *>(&frozen) + offset, sizeof(float));
    }
    RequireBytes(restored, frozen, sample, flags, "non-light/padding bytes changed");
}

static void Require88pt3x(const NGTheseusGlassParams &actual, bool dark, bool capsule, bool coarse) {
    // Literal IEEE-754 expectations, independently rounded float32 operations.
    // Scalar order is exactly kLightOffsets. The shadow is 0.699f*9*3*1.6f,
    // offset is 8.03f*3*1.6f; decimal-looking constants must not hide an ULP error.
    const uint32_t light[] = {0x3ef5c290, 0x3f4ccccd, 0x3f6147af, 0x3ec08313,
        0x3eb43958, 0x3e23d70b, 0x4001b329, 0x3fd79d0b, 0x3ea3d70b, 0x41f1930b, 0x421a2d0f};
    const uint32_t darkBits[] = {0x3ef5c290, 0x3f4ccccd, 0x3f6147af, 0x3ebc6a7f,
        0x3e449ba6, 0x3e449ba6, 0x4001b329, 0x3fd79d0b, 0x3ea3d70b, 0x41f1930b, 0x421a2d0f};
    for (size_t j = 0; j < 11; ++j) assert(BitsAt(actual, kLightOffsets[j]) == (dark ? darkBits[j] : light[j]));
    assert(actual.viewSize.x == 1074.f && actual.viewSize.y == 264.f);
    assert(actual.cornerRadius == -90.f && actual.edgeWidth == 30.f && actual.glassScale.x == 3.f);
    assert(BitsAt(actual, offsetof(NGTheseusGlassParams, glassShadow)) == 0);
    assert(BitsAt(actual, offsetof(NGTheseusGlassParams, glassShadow) + sizeof(float)) == 0);
    assert(actual.glassHighlight.w == (dark ? 0.f : 1.f));
    assert(actual.glassBlur.z == (dark ? 1.f : 0.f) && actual.glassBlur.w == (coarse ? 1.f : 0.f));
    assert(actual.tintParams.z == (capsule ? 1.f : 0.f));
    assert(actual.lensRim2.w == (dark ? 0.f : 0.012f));
    assert(actual.lens26Shadow.x == 0.f && actual.lens26Shadow.y == 0.f &&
           actual.lens26Shadow.z == 0.f && actual.lens26Shadow.w == 0.f);
}

struct Geometry { float width, height, radius, scale; };
static uint32_t state = 0x60270125;
static uint32_t Random32() { state ^= state << 13; state ^= state >> 17; return state ^= state << 5; }

static Geometry SampleGeometry(unsigned i) {
    const float inf = std::numeric_limits<float>::infinity();
    const float nan = std::numeric_limits<float>::quiet_NaN();
    const float tiny = std::numeric_limits<float>::denorm_min();
    const float huge = std::numeric_limits<float>::max();
    const Geometry edges[] = {
        {1074,264,30,3}, {760,184,46,2}, {716,176,44,2}, {761,185,30,3}, {264,1074,30,3},
        {0,0,0,0}, {-0.f,-0.f,-0.f,-0.f}, {-1,-100,-10,-1}, {1,1,0.01f,0.5f}, {2,2,999,4},
        {huge,huge,huge,huge}, {tiny,tiny,tiny,tiny}, {inf,264,inf,inf}, {264,inf,-inf,-inf},
        {nan,264,nan,nan}, {264,nan,0.01f,3}, {inf,inf,inf,3}, {nan,nan,nan,nan},
        {1074,264,30,std::nextafter(0.5f,0.f)}, {1074,264,30,std::nextafter(0.5f,1.f)},
        {1074,264,30,std::nextafter(4.f,0.f)}, {1074,264,30,std::nextafter(4.f,inf)},
        {1074,264,std::nextafter(0.01f,0.f),3}, {1074,264,std::nextafter(0.01f,1.f),3},
        {1074,264,std::nextafter(44.f,0.f),3}, {1074,264,std::nextafter(44.f,inf),3},
    };
    if (i < sizeof(edges) / sizeof(edges[0])) return edges[i];
    const float scales[] = {0.5f, 1.f, 1.5f, 2.f, 2.75f, 3.f, 4.f};
    const float shortSides[] = {1.f, 20.f/0.36f, 64.f, 80.f, 88.f, 60.f/0.65f, 160.f};
    float scale = scales[Random32() % (sizeof(scales) / sizeof(scales[0]))];
    if ((i % 3) == 0) {
        float side = shortSides[Random32() % (sizeof(shortSides) / sizeof(shortSides[0]))] * scale;
        if (i & 1) side = std::nextafter(side, (i & 2) ? inf : 0.f);
        float radius = (i & 4) ? side / scale * 0.5f : 0.01f;
        return (i & 8) ? Geometry{side,4096,radius,scale} : Geometry{4096,side,radius,scale};
    }
    return {float(Random32()%16001)/4.f - 1.f, float(Random32()%4001)/4.f - 1.f,
            float(Random32()%80001)/100.f - 20.f, float(Random32()%551)/100.f - 0.5f};
}

static void ApplyIndependent029Expectation(NGTheseusGlassParams &expected) {
    expected.glassBlur.w = 0.f;
    expected.mergeParams.w *= 0.75f;
    expected.chainInner.x *= 0.75f;
    expected.glassOuter.x *= 0.75f;
    expected.glassShadow.x = 0.06f * 1.8f * 0.8f;
    expected.glassRim.w = -0.3f;
}

static constexpr size_t k029Offsets[] = {
    offsetof(NGTheseusGlassParams, mergeParams) + 3*sizeof(float),
    offsetof(NGTheseusGlassParams, chainInner),
    offsetof(NGTheseusGlassParams, glassOuter),
    offsetof(NGTheseusGlassParams, glassBlur) + 3*sizeof(float),
    offsetof(NGTheseusGlassParams, glassShadow),
    offsetof(NGTheseusGlassParams, glassRim) + offsetof(simd_float4, w)
};

static void RequireNonRefractionBytes028(const NGTheseusGlassParams &actual,
                                         const NGTheseusGlassParams &frozen, unsigned sample, unsigned flags) {
    NGTheseusGlassParams restored = actual;
    for (size_t offset : k029Offsets) {
        std::memcpy(reinterpret_cast<uint8_t *>(&restored)+offset,
                    reinterpret_cast<const uint8_t *>(&frozen)+offset, sizeof(float));
    }
    RequireBytes(restored, frozen, sample, flags, "029 non-refraction/lighting/padding bytes changed vs 028");
    for (size_t offset : kLightOffsets) {
        assert(BitsAt(actual,offset) == BitsAt(frozen,offset));
    }
    assert(actual.chainInner.y == frozen.chainInner.y && actual.glassOuter.y == frozen.glassOuter.y);
    assert(actual.edgeWidth == frozen.edgeWidth && actual.iorFactor == frozen.iorFactor);
    assert(actual.chromaticSpread == frozen.chromaticSpread && actual.shapeEdge.z == frozen.shapeEdge.z);
    // Execute the actual native-glass displacement equation from the pinned shader
    // over depth/normal samples; height and spatial support MUST NOT be scaled.
    for (unsigned depth = 0; depth <= 8; ++depth) {
        float t = float(depth)/8.f;
        float falloff = (t < 1.f) ? 1.f - sqrtf(fmaxf(t * (2.f-t), 0.f)) : 0.f;
        float oldOff = frozen.chainInner.x * falloff;
        float newOff = actual.chainInner.x * falloff;
        assert(fabsf(newOff - oldOff*0.75f) <= fmaxf(1e-5f, fabsf(oldOff)*2e-7f));
    }
}

int main() {
    static_assert(sizeof(float) == 4 && std::numeric_limits<float>::is_iec559, "IEEE float32 required");
    static_assert(sizeof(NGTheseusGlassParams) == 1152, "production layout");
    static_assert(offsetof(NGTheseusGlassParams, tint) == 96, "production alignment");
    for (size_t i = 0; i < 11; ++i) {
        assert(kLightOffsets[i] + sizeof(float) <= sizeof(NGTheseusGlassParams));
        for (size_t j = 0; j < i; ++j) assert(kLightOffsets[i] != kLightOffsets[j]);
    }
    frozen025::NGTheseusBuildClearParams(1,1,1,1,false,false,false,nullptr);
    frozen028::NGTheseusBuildClearParams(1,1,1,1,false,false,false,nullptr);
    production029::NGTheseusBuildClearParams(1,1,1,1,false,false,false,nullptr);
    reference029::NGReference029BuildClearParams(1,1,1,1,false,false,false,nullptr);
    unsigned cases = 0;
    for (unsigned i = 0; i < 12500; ++i) {
        const Geometry g = SampleGeometry(i);
        for (unsigned flags = 0; flags < 8; ++flags) {
            const bool dark = flags & 1, capsule = flags & 2, coarse = flags & 4;
            NGTheseusGlassParams frozen, expected, actual, gpuExpected;
            std::memset(&frozen, 0xcc, sizeof(frozen));
            std::memset(&actual, 0xa5, sizeof(actual));
            std::memset(&gpuExpected, 0x5a, sizeof(gpuExpected));
            frozen025::NGTheseusBuildClearParams(g.width,g.height,g.radius,g.scale,dark,capsule,coarse,&frozen);
            std::memcpy(&expected, &frozen, sizeof(expected));
            ApplyIndependentLight60Expectation(expected);
            NGTheseusGlassParams frozen28;
            frozen028::NGTheseusBuildClearParams(g.width,g.height,g.radius,g.scale,dark,capsule,coarse,&frozen28);
            RequireBytes(frozen28, expected, i, flags, "frozen028 vs independent frozen025+60%");
            RequireOtherBytesUnchanged(frozen28, frozen, i, flags);
            if (i == 0) Require88pt3x(frozen28, dark, capsule, coarse);
            ApplyIndependent029Expectation(expected);
            production029::NGTheseusBuildClearParams(g.width,g.height,g.radius,g.scale,dark,capsule,coarse,&actual);
            reference029::NGReference029BuildClearParams(g.width,g.height,g.radius,g.scale,dark,capsule,coarse,&gpuExpected);
            RequireBytes(actual, expected, i, flags, "production029 vs independent frozen028 specification");
            RequireBytes(gpuExpected, expected, i, flags, "reference029 vs independent frozen028 specification");
            RequireNonRefractionBytes028(actual, frozen28, i, flags);
            RequireNonRefractionBytes028(gpuExpected, frozen28, i, flags);
            if (i == 0) {
                NGTheseusGlassParams brightnessCheck = actual;
                brightnessCheck.glassShadow.x = frozen28.glassShadow.x;
                Require88pt3x(brightnessCheck, dark, capsule, false);
                assert(actual.lensContour == frozen28.lensContour);
                assert(actual.lensFall.z == frozen28.lensFall.z);
                assert(actual.glassShadow.x == 0.06f * 1.8f * 0.8f);
                assert(BitsAt(actual, offsetof(NGTheseusGlassParams, glassShadow) + sizeof(float)) == 0);
                assert(actual.chainInner.x == (0.65f * 88.f) * 3.f * 0.75f);
                assert(actual.chainInner.y == 20.f * 3.f);
                assert(actual.mergeParams.w == 45.f * 3.f * 0.75f);
            }
            ++cases;
        }
    }
    assert(cases == 100000);
    std::printf("OPTICS029_FROZEN028_BYTES_EXACT_OK cases=%u bytes=%zu expected_renderer_bytes=%zu "
                "authorized_scalars=6 preserved_bytes_per_case=1128 bright_scalars_unchanged=11 original_side_band=1 "
                "dual_theme/dual_shape/coarse/scale/boundaries/88pt3x/optionB_ring_shadow=PASS\n",
                cases, size_t(cases)*sizeof(NGTheseusGlassParams), size_t(cases)*sizeof(NGTheseusGlassParams));
}
