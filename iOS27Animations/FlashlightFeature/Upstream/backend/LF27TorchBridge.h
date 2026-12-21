/* Ning. SpringBoard bridge only: NEVER link LF27Media.mm here. */
#ifndef LF27_TORCH_BRIDGE_H
#define LF27_TORCH_BRIDGE_H
#include "LF27BeamProtocol.h"
#ifdef __cplusplus
extern "C" {
#endif
/* Thread-safe; true == state successfully posted (or identical), NOT ISP success. */
bool LF27PublishBeamWidth(double width, bool overrideEnabled);
/* false == no valid versioned status available. Last snapshot may be stale. */
bool LF27ReadBackendStatus(LF27BackendStatus *status);
/* Parent owns the actual SBUI adapter and verified brightness observer/hook.
 * These normalized [0,1] APIs never guess a private selector ABI or level range.
 * Configure/read/set/observer registration are MAIN-THREAD ONLY. NULL clears. */
typedef bool (*LF27BrightnessSetter)(double brightness, void *context);
typedef bool (*LF27BrightnessReader)(double *brightness, void *context);
typedef void (*LF27BrightnessObserver)(double brightness, void *context);
bool LF27TorchBridgeConfigureBrightness(LF27BrightnessSetter setter,
                                         LF27BrightnessReader reader, void *context);
bool LF27SetTorchBrightness(double brightness);
bool LF27ReadTorchBrightness(double *brightness);
bool LF27TorchBridgeSetBrightnessObserver(LF27BrightnessObserver observer, void *context);
/* Feed ONLY real system brightness events here; does not feed back into setter.
 * May be called from any queue; observer runs on main queue. Context is borrowed. */
void LF27TorchBridgeBrightnessDidChange(double brightness);
#ifdef __cplusplus
}
#endif
#endif
