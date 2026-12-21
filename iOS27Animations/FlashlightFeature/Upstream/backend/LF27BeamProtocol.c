/* Ning; arm64e VA 0x4948..0x4c74, sample SHA256 in EVIDENCE.md. */
#include "LF27BeamProtocol.h"
#include <math.h>
#include <stddef.h>
#include <float.h>
_Static_assert(sizeof(float) == 4 && FLT_RADIX == 2 && FLT_MANT_DIG == 24,
               "Requires IEEE-754 binary32");
bool LF27EncodeBeamWidth(double width, bool active, uint64_t *state) {
    if (!state || !isfinite(width)) return false;
    width = width < 0 ? 0 : width > 1 ? 1 : width;
    /* Sender VA 0x6a28..0x6a60: fmadd then unsigned truncation. */
    uint32_t low = (uint32_t)fma(width, 1000000.0, 0.5);
    *state = low | (active ? LF27_BEAM_ACTIVE : UINT64_C(0));
    return true;
}
LF27BeamState LF27DecodeBeamState(uint64_t state) {
    LF27BeamState result = { (state & LF27_BEAM_ACTIVE) != 0,
                            (uint32_t)state, (uint32_t)state / 1000000.0 };
    return result;
}
LF27BeamPlan LF27MakeBeamPlan(uint32_t packed, uint32_t millionths) {
    LF27BeamPlan r = {0};
    unsigned sum = (packed >> 24) + ((packed >> 8) & 255u);
    if (sum > 255) sum = 255;
    unsigned b = sum * 100u / 255u;
    /* Two explicit binary32 rounding points. Do NOT replace with low/10000. */
    volatile float width = (float)((double)millionths / 1000000.0);
    volatile float scaled = width * 100.0f;
    unsigned p = scaled >= 100.0f ? 100u : (unsigned)scaled;
    r.brightnessPercent = (uint8_t)b; r.widthPercent = (uint8_t)p;
    unsigned products[3] = { b * (9000u - 84u*p), b*p*108u, b*p*80u };
    const uint64_t masks[3] = { UINT64_C(0x10), UINT64_C(0x145), UINT64_C(0xaa) };
    for (unsigned i = 0; i < 3; ++i) {
        if (products[i] < 10000u) continue;
        unsigned d = products[i] / 10000u;
        unsigned divisor = i == 0 ? 90u : 180u;
        unsigned level = (255u*d + divisor-1u) / divisor;
        r.masks[r.count] = masks[i];
        r.levels[r.count++] = (uint16_t)(level > 255u ? 255u : level);
    }
    return r;
}
bool LF27BeamPlansEqual(const LF27BeamPlan *a, const LF27BeamPlan *b) {
    if (!a || !b || a->count > 3 || b->count > 3 || a->count != b->count) return false;
    for (unsigned i = 0; i < a->count; ++i)
        if (a->levels[i] != b->levels[i] || a->masks[i] != b->masks[i]) return false;
    return true;
}
uint64_t LF27EncodeBackendStatus(LF27BackendStatus s) {
    return LF27_STATUS_VERSION | ((uint64_t)(s.flags & 255u) << 8) |
           ((uint64_t)((unsigned)s.error & 65535u) << 16) |
           ((uint64_t)(uint32_t)s.driverResult << 32);
}
bool LF27DecodeBackendStatus(uint64_t state, LF27BackendStatus *s) {
    if (!s || (state & 255u) != LF27_STATUS_VERSION) return false;
    s->flags = (uint32_t)((state >> 8) & 255u);
    s->error = (LF27BackendError)((state >> 16) & 65535u);
    uint32_t bits = (uint32_t)(state >> 32);
    s->driverResult = bits <= INT32_MAX ? (int32_t)bits : -1 - (int32_t)(UINT32_MAX-bits);
    return true;
}
