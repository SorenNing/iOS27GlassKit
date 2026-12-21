/* Ning. Pure state machine: no notify, ObjC, loader, or hardware dependencies. */
#include "LF27BackendCore.h"
#include <string.h>
void LF27CoreInit(LF27BackendCore *c, LF27IndividualFn i, LF27SegmentFn s) {
    memset(c, 0, sizeof(*c)); c->individual = i; c->segment = s;
}
void LF27CoreForgetDevice(LF27BackendCore *c) {
    c->device = 0; c->arg = c->packed = 0;
    c->dirty = c->planValid = c->sourceKnown = c->requestValid = false;
    c->requestState = 0;
    memset(&c->plan, 0, sizeof(c->plan));
}
static int32_t individual(LF27BackendCore *c, uint32_t packed) {
    int32_t r = c->individual(c->device, c->arg, packed);
    c->planValid = false;
    if (r == 0) c->dirty = false;
    else { c->error = LF27ErrorIndividual; c->driverResult = r; }
    return r;
}
static int32_t apply(LF27BackendCore *c, bool valid, uint64_t state) {
    c->error = LF27ErrorNone; c->driverResult = 0;
    if (!c->device || !c->individual) { c->error = LF27ErrorNoDevice; return -1; }
    LF27BeamState beam = LF27DecodeBeamState(state);
    if (!valid || !beam.active || !c->segment) {
        if (!valid) c->error = LF27ErrorState;
        else if (!c->segment) c->error = LF27ErrorSymbols;
        return individual(c, c->packed);
    }
    LF27BeamPlan plan = LF27MakeBeamPlan(c->packed, beam.millionths);
    if (plan.count == 0) {
        /* Proven sample path: forward individual(...,0), NOT stale packed. */
        return individual(c, 0);
    }
    c->dirty = true; c->planValid = false; /* Failure can have partially modified hardware. */
    int32_t r = c->segment(c->device, c->arg, 0, 0, plan.count, plan.levels, plan.masks);
    if (r == 0) { c->plan = plan; c->planValid = true; return 0; }
    c->error = LF27ErrorSegment; c->driverResult = r;
    /* Deliberate recovery improvement over the sample: restore ORIGINAL packed. */
    return individual(c, c->packed);
}
int32_t LF27CoreTorch(LF27BackendCore *c, void *device, uint32_t arg, uint32_t packed,
                      bool valid, uint64_t state) {
    if (!device || !c->individual) { c->error = LF27ErrorNoDevice; return -1; }
    if (packed == 0) {
        /* Clear BEFORE forwarding off, even if the off call fails. Never resurrect. */
        LF27CoreForgetDevice(c);
        c->error = LF27ErrorNone;
        int32_t r = c->individual(device, arg, 0);
        c->driverResult = r;
        if (r != 0) c->error = LF27ErrorIndividual;
        return r;
    }
    c->device = device; c->arg = arg; c->packed = packed; c->sourceKnown = true;
    c->requestValid = valid; c->requestState = state;
    /* Always use the CURRENT system-call this; never deduplicate actual torch calls. */
    int32_t result = apply(c, valid, state);
    c->device = 0; /* Never retain a C++ this beyond its system-call dynamic scope. */
    return result;
}
int32_t LF27CoreNotify(LF27BackendCore *c, bool valid, uint64_t state) {
    /* Identical requests deduplicate without any driver work. Disable also defers:
     * a cached/raw this cannot safely be used to restore hardware after this turn. */
    if (c->requestValid != valid || c->requestState != state) {
        c->requestValid = valid; c->requestState = state;
    }
    return 1;
}
