/* Ning. Caller MUST serialize all operations (including driver calls). */
#ifndef LF27_BACKEND_CORE_H
#define LF27_BACKEND_CORE_H
#include "LF27BeamProtocol.h"
#ifdef __cplusplus
extern "C" {
#endif
/* Mangled argument ABI proven; int32 return is sample w0 convention, not a SDK declaration. */
typedef int32_t (*LF27IndividualFn)(void *, uint32_t, uint32_t);
typedef int32_t (*LF27SegmentFn)(void *, uint32_t, uint8_t, uint8_t, uint8_t,
                               const uint16_t *, const uint64_t *);
typedef struct {
    LF27IndividualFn individual;
    LF27SegmentFn segment;
    void *device; /* Non-NULL ONLY during a live LF27CoreTorch call; never cached. */
    uint32_t arg, packed;
    bool dirty, planValid, sourceKnown, requestValid;
    uint64_t requestState; /* Notification-only snapshot: NEVER authorizes device access. */
    LF27BeamPlan plan;
    LF27BackendError error;
    int32_t driverResult;
} LF27BackendCore;
void LF27CoreInit(LF27BackendCore *, LF27IndividualFn, LF27SegmentFn);
void LF27CoreForgetDevice(LF27BackendCore *);
int32_t LF27CoreTorch(LF27BackendCore *, void *, uint32_t arg, uint32_t packed,
                      bool stateValid, uint64_t state);
/* Always returns 1 (deferred); saves request only, NO hardware calls, even disable.
 * Parent must request a genuine system torch update to supply a fresh live this. */
int32_t LF27CoreNotify(LF27BackendCore *, bool stateValid, uint64_t state);
#ifdef __cplusplus
}
#endif
#endif
