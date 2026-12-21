/* Ning. Brightness hook/observer intentionally belongs to parent SBUI layer.
 * Evidence shows setLevel: AND setFlashlightLevel:withError: selectors, not an
 * established normalized-double SBUI setter. Do not conflate those two APIs. */
#include "LF27TorchBridge.h"
#import <Foundation/Foundation.h>
#include <dispatch/dispatch.h>
#include <notify.h>
#include <pthread.h>
#include <math.h>
namespace {
pthread_mutex_t gNotifyMutex = PTHREAD_MUTEX_INITIALIZER;
int gPublishToken = -1, gReadStatusToken = -1;
bool gPublished = false;
uint64_t gPublishedState;
LF27BrightnessSetter gSetter;
LF27BrightnessReader gReader;
void *gAdapterContext;
LF27BrightnessObserver gObserver;
void *gObserverContext;
bool normalized(double x) { return isfinite(x) && x >= 0 && x <= 1; }
void observed(double x) { if (gObserver) gObserver(x, gObserverContext); }
}
extern "C" bool LF27PublishBeamWidth(double width, bool enabled) {
    uint64_t state;
    if (!LF27EncodeBeamWidth(width, enabled, &state)) return false;
    pthread_mutex_lock(&gNotifyMutex);
    bool ok = false;
    if (gPublishToken == -1 && notify_register_check(LF27_BEAM_CHANNEL, &gPublishToken) != 0)
        gPublishToken = -1;
    if (gPublishToken != -1) {
        uint64_t current = 0;
        if (gPublished && state == gPublishedState &&
            notify_get_state(gPublishToken, &current) == 0 && current == state) ok = true;
        else if (notify_set_state(gPublishToken, state) == 0 && notify_post(LF27_BEAM_CHANNEL) == 0) {
            gPublished = true; gPublishedState = state; ok = true;
        }
    }
    pthread_mutex_unlock(&gNotifyMutex);
    return ok;
}
extern "C" bool LF27ReadBackendStatus(LF27BackendStatus *out) {
    if (!out) return false;
    pthread_mutex_lock(&gNotifyMutex);
    if (gReadStatusToken == -1 && notify_register_check(LF27_STATUS_CHANNEL, &gReadStatusToken) != 0)
        gReadStatusToken = -1;
    uint64_t state = 0;
    bool ok = gReadStatusToken != -1 && notify_get_state(gReadStatusToken, &state) == 0 &&
              LF27DecodeBackendStatus(state, out);
    pthread_mutex_unlock(&gNotifyMutex);
    return ok;
}
extern "C" bool LF27TorchBridgeConfigureBrightness(LF27BrightnessSetter setter,
                                                    LF27BrightnessReader reader, void *context) {
    if (![NSThread isMainThread]) return false;
    gSetter = setter; gReader = reader; gAdapterContext = context;
    return true;
}
extern "C" bool LF27SetTorchBrightness(double brightness) {
    return [NSThread isMainThread] && normalized(brightness) && gSetter &&
           gSetter(brightness, gAdapterContext);
}
extern "C" bool LF27ReadTorchBrightness(double *out) {
    if (![NSThread isMainThread] || !out || !gReader) return false;
    double value = NAN;
    if (!gReader(&value, gAdapterContext) || !normalized(value)) return false;
    *out = value; return true;
}
extern "C" bool LF27TorchBridgeSetBrightnessObserver(LF27BrightnessObserver observer, void *context) {
    if (![NSThread isMainThread]) return false;
    gObserver = observer; gObserverContext = context; return true;
}
extern "C" void LF27TorchBridgeBrightnessDidChange(double brightness) {
    if (!normalized(brightness)) return;
    if ([NSThread isMainThread]) observed(brightness);
    else dispatch_async(dispatch_get_main_queue(), ^{ observed(brightness); });
}
