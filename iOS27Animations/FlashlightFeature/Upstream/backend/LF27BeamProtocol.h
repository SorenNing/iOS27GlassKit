/* Ning. Evidence: local-isp-analysis */
#ifndef LF27_BEAM_PROTOCOL_H
#define LF27_BEAM_PROTOCOL_H
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#define LF27_BEAM_CHANNEL "com.ning.liquidflashlight27.beamwidth"
#define LF27_STATUS_CHANNEL "com.ning.liquidflashlight27.backend.status"
#define LF27_BEAM_ACTIVE (UINT64_C(1) << 32)
#define LF27_STATUS_VERSION 1u
/* Status is a last-published snapshot, NOT a process-liveness/hardware probe. */
enum {
    LF27StatusBound = 1u << 0,
    LF27StatusDevice = 1u << 1,
    LF27StatusApplied = 1u << 2,
    LF27StatusLifetimeUnverified = 1u << 3,
    LF27StatusH13 = 1u << 4
};
typedef enum {
    LF27ErrorNone = 0, LF27ErrorNoModule = 1, LF27ErrorSymbols = 2,
    LF27ErrorHook = 3, LF27ErrorNotify = 4, LF27ErrorNoDevice = 5,
    LF27ErrorSegment = 6, LF27ErrorIndividual = 7,
    LF27ErrorState = 8, LF27ErrorExpiredDevice = 9
} LF27BackendError;
typedef struct {
    uint32_t flags;
    LF27BackendError error;
    int32_t driverResult; /* w0 == 0 is success, inferred from sample only. */
} LF27BackendStatus;
typedef struct { bool active; uint32_t millionths; double width; } LF27BeamState;
typedef struct {
    uint8_t count, brightnessPercent, widthPercent;
    uint16_t levels[3];
    uint64_t masks[3];
} LF27BeamPlan;
/* Finite input only; clamp [0,1], round half-up to millionths. No write on error. */
bool LF27EncodeBeamWidth(double width, bool active, uint64_t *state);
/* Receiver preserves ALL low32 values and ignores high bits except bit32. */
LF27BeamState LF27DecodeBeamState(uint64_t state);
LF27BeamPlan LF27MakeBeamPlan(uint32_t packed, uint32_t millionths);
bool LF27BeamPlansEqual(const LF27BeamPlan *a, const LF27BeamPlan *b);
uint64_t LF27EncodeBackendStatus(LF27BackendStatus status);
bool LF27DecodeBackendStatus(uint64_t state, LF27BackendStatus *status);
#ifdef __cplusplus
}
#endif
#endif
