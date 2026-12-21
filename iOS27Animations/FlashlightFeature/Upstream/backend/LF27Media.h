/* Ning. Only link this header/implementation into the ISP-side dylib. */
#ifndef LF27_MEDIA_H
#define LF27_MEDIA_H
#include "LF27BeamProtocol.h"
#ifdef __cplusplus
extern "C" {
#endif
/* Retry loader/symbol resolution asynchronously; no torch/device creation. */
void LF27MediaRetryBinding(void);
/* Call only from a separately VERIFIED device-destruction/session-end hook.
 * Does not dereference device or try to restore a potentially dead object. */
void LF27MediaInvalidateDevice(void *device);
LF27BackendStatus LF27MediaCopyLocalStatus(void);
#ifdef __cplusplus
}
#endif
#endif
