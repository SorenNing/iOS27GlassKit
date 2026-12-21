/* Ning. Native host-only tests, no ISP/dlopen/notify/hardware calls. */
#include "LF27BackendCore.h"
#include "expected.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
static unsigned expectedP(unsigned low) {
    unsigned p = 0;
    while (p < 100 && low >= expected_thresholds[p+1]) ++p;
    return p;
}
static LF27BeamPlan expected(unsigned sum, unsigned p) {
    LF27BeamPlan e = {0};
    unsigned b = (sum > 255 ? 255 : sum) * 100 / 255;
    e.brightnessPercent = b; e.widthPercent = p;
    /* Independent rational model, NOT the sample's multiply/shift magic constants. */
    const unsigned numerators[] = { b*(9000-84*p), b*108*p, b*80*p };
    const uint64_t masks[] = {16, 325, 170};
    for (unsigned j = 0; j < 3; ++j) {
        unsigned whole = numerators[j] / 10000;
        if (!whole) continue;
        unsigned div = j ? 180 : 90;
        unsigned level = (whole*255 + div-1) / div;
        e.masks[e.count] = masks[j];
        e.levels[e.count++] = level > 255 ? 255 : level;
    }
    return e;
}
static void equal(LF27BeamPlan got, LF27BeamPlan want) {
    assert(got.count == want.count && got.brightnessPercent == want.brightnessPercent &&
           got.widthPercent == want.widthPercent && LF27BeamPlansEqual(&got, &want));
    uint64_t all = 0;
    for (unsigned j = 0; j < got.count; ++j) {
        assert(got.levels[j] > 0 && got.levels[j] <= 255 && !(all & got.masks[j]));
        all |= got.masks[j];
    }
    assert((all & ~UINT64_C(511)) == 0);
}
static void arithmetic(void) {
    for (unsigned sum = 0; sum < 256; ++sum)
        for (unsigned w = 0; w <= 10000; ++w)
            equal(LF27MakeBeamPlan(sum << 24, w*100), expected(sum, expectedP(w*100)));
    /* Exhaust ALL legal low32 width states, catching percent boundaries not on grid. */
    unsigned p = 0;
    for (unsigned low = 0; low <= 1000000; ++low) {
        while (p < 100 && low >= expected_thresholds[p+1]) ++p;
        equal(LF27MakeBeamPlan(0xff000000, low), expected(255, p));
    }
    for (unsigned hi = 0; hi < 256; ++hi)
        for (unsigned lo = 0; lo < 256; ++lo)
            equal(LF27MakeBeamPlan((hi<<24)|(lo<<8)|0x00ff00ff, 500000), expected(hi+lo, 50));
    equal(LF27MakeBeamPlan(0xff000000, UINT32_MAX), expected(255, 100));
    assert(!LF27BeamPlansEqual(NULL, NULL));
    puts("PASS arithmetic: 2,560,256 brightness/width pairs + 1,000,001 low32 states + 65,536 packed-byte pairs");
}
static void protocol(void) {
    uint64_t state = 7;
    assert(!LF27EncodeBeamWidth(NAN, true, &state) && state == 7);
    assert(!LF27EncodeBeamWidth(INFINITY, true, &state));
    assert(!LF27EncodeBeamWidth(-INFINITY, false, &state));
    assert(!LF27EncodeBeamWidth(0, true, NULL));
    assert(LF27EncodeBeamWidth(-2, true, &state) && state == LF27_BEAM_ACTIVE);
    assert(LF27EncodeBeamWidth(2, false, &state) && state == 1000000);
    for (unsigned n = 0; n <= 1000000; ++n) {
        assert(LF27EncodeBeamWidth(n / 1000000.0, (n & 1) != 0, &state));
        LF27BeamState d = LF27DecodeBeamState(state);
        assert(d.millionths == n && d.active == ((n & 1) != 0) && d.width == n/1000000.0);
    }
    LF27BeamState raw = LF27DecodeBeamState(UINT64_MAX);
    assert(raw.active && raw.millionths == UINT32_MAX && raw.width > 4000);
    raw = LF27DecodeBeamState(UINT64_C(1)<<63);
    assert(!raw.active && raw.millionths == 0);
    assert(LF27EncodeBeamWidth(0.0000005, true, &state) && (uint32_t)state == 1);
    for (int i = 0; i < 3; ++i) {
        int32_t results[] = {0, INT32_MIN, INT32_MAX};
        LF27BackendStatus s = {31, LF27ErrorSegment, results[i]}, d;
        assert(LF27DecodeBackendStatus(LF27EncodeBackendStatus(s), &d));
        assert(s.flags == d.flags && s.error == d.error && s.driverResult == d.driverResult);
    }
    LF27BackendStatus unchanged = {123, LF27ErrorHook, 9};
    assert(!LF27DecodeBackendStatus(0, &unchanged) && unchanged.flags == 123);
    puts("PASS protocol: 1,000,001 encode/decode roundtrips, invalid values, raw low32, status wire");
}
static int iCalls, sCalls, iResult, sResult;
static void *seenDevice;
static uint32_t seenArg, seenPacked;
static LF27BeamPlan seenPlan;
static int32_t individual(void *device, uint32_t arg, uint32_t packed) {
    assert(device); ++iCalls; seenDevice = device; seenArg = arg; seenPacked = packed;
    return iResult;
}
static int32_t segment(void *device, uint32_t arg, uint8_t a, uint8_t b, uint8_t count,
                       const uint16_t *levels, const uint64_t *masks) {
    assert(device && a == 0 && b == 0 && count > 0 && count <= 3);
    ++sCalls; seenDevice = device; seenArg = arg;
    memset(&seenPlan, 0, sizeof(seenPlan)); seenPlan.count = count;
    memcpy(seenPlan.levels, levels, count*sizeof(*levels));
    memcpy(seenPlan.masks, masks, count*sizeof(*masks));
    return sResult;
}
static void recovery(void) {
    LF27BackendCore c;
    LF27CoreInit(&c, individual, segment);
    int dev1, dev2;
    uint32_t packed = 0xff000000;
    uint64_t active = LF27_BEAM_ACTIVE | 500000;
    assert(LF27CoreNotify(&c, true, active) == 1 && !iCalls && !sCalls && !c.device);
    assert(LF27CoreTorch(&c, NULL, 8, packed, true, active) == -1);
    assert(LF27CoreTorch(&c, &dev1, 8, packed, true, active) == 0);
    assert(sCalls == 1 && c.dirty && c.planValid && seenArg == 8 && !c.device);
    LF27BeamPlan want = expected(255,50);
    assert(LF27BeamPlansEqual(&seenPlan, &want));
    assert(LF27CoreNotify(&c, true, active+1) == 1 && sCalls == 1 && !c.device);
    assert(LF27CoreTorch(&c, &dev1, 8, packed, true, active) == 0 && sCalls == 2);
    assert(LF27CoreNotify(&c, true, 500000) == 1 && iCalls == 0 && c.dirty);
    assert(LF27CoreNotify(&c, true, 500000) == 1 && iCalls == 0);
    /* Disable restores ONLY through a fresh system torch call. */
    assert(LF27CoreTorch(&c, &dev1, 8, packed, true, 500000) == 0);
    assert(iCalls == 1 && seenPacked == packed && !c.dirty && !c.device);
    assert(LF27CoreTorch(&c, &dev1, 8, packed, true, active) == 0);
    assert(LF27CoreNotify(&c, false, active) == 1 && iCalls == 1);
    assert(LF27CoreTorch(&c, &dev1, 8, packed, false, active) == 0);
    assert(iCalls == 2 && c.error == LF27ErrorState && !c.device);
    sResult = 71;
    assert(LF27CoreTorch(&c, &dev1, 8, packed, true, active) == 0);
    assert(iCalls == 3 && seenPacked == packed && c.error == LF27ErrorSegment &&
           c.driverResult == 71 && !c.dirty && !c.planValid && !c.device);
    iResult = -72;
    assert(LF27CoreTorch(&c, &dev1, 8, packed, true, active) == -72);
    assert(c.dirty && !c.planValid && c.error == LF27ErrorIndividual && c.driverResult == -72);
    iResult = 0;
    assert(LF27CoreNotify(&c, true, 0) == 1 && c.dirty);
    assert(LF27CoreTorch(&c, &dev1, 8, packed, true, 0) == 0 && !c.dirty);
    sResult = 0;
    assert(LF27CoreTorch(&c, &dev2, 9, packed, true, active) == 0 && seenDevice == &dev2 && seenArg == 9);
    assert(!c.device && c.sourceKnown);
    iResult = -73;
    assert(LF27CoreTorch(&c, &dev2, 9, 0, true, active) == -73);
    assert(!c.device && !c.packed && !c.dirty && !c.planValid && !c.sourceKnown);
    int calls = iCalls + sCalls;
    assert(LF27CoreNotify(&c, true, active) == 1 && calls == iCalls+sCalls && !c.device);
    iResult = 0;
    assert(LF27CoreTorch(&c, &dev1, 10, 1u<<24, true, active) == 0 && seenPacked == 0);
    assert(!c.device && c.sourceKnown && !c.dirty);
    LF27CoreForgetDevice(&c);
    assert(!c.device && !c.packed && !c.planValid);
    LF27CoreInit(&c, individual, NULL);
    assert(LF27CoreTorch(&c, &dev1, 7, packed, true, active) == 0 &&
           seenPacked == packed && c.error == LF27ErrorSymbols);
    LF27CoreInit(&c, NULL, segment);
    calls = iCalls+sCalls;
    assert(LF27CoreTorch(&c, &dev1, 0, packed, true, active) == -1 && calls == iCalls+sCalls);
    puts("PASS mocked recovery: ABI arguments, deferred notifications, no retained this, system refresh, disable,");
    puts("  state-read failure, segment fallback, double failure/retry, off-failure no-resurrection, zero groups, missing ABI");
}
int main(void) { protocol(); arithmetic(); recovery(); puts("ALL BACKEND TESTS PASSED (no hardware executed)"); }
