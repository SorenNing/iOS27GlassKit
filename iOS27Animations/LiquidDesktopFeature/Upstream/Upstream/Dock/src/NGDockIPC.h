#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

#define NG_DOCK_PREFS_DOMAIN             "com.ning.glassswitchdock"
#define NG_DOCK_PREFS_CHANGED_NOTIFY     "com.ning.glassswitchdock/changed"
#define NG_DOCK_BACKBOARD_READY_STATE    "com.ning.glassswitchdock.backboard.ready"
#define NG_DOCK_BACKBOARD_READY_NOTIFY   "com.ning.glassswitchdock/BackboardReady"
#define NG_DOCK_BACKBOARD_SAFEMODE_NOTIFY "com.ning.glassswitchdock/BackboarddSafeMode"

#define NG_DOCK_STATE_SLOT_DOCK          "com.ning.glassswitchdock.state.dock"
#define NG_DOCK_STATE_SLOT_FLOATING      "com.ning.glassswitchdock.state.floating"

#define NG_DOCK_GUARD_PATH               "/var/mobile/Library/Accessibility/gsd-backboardd-guard.bin"
#define NG_DOCK_IDENTITY_PROBE_PATH      "/var/mobile/Library/Accessibility/gsd-gaussian-identity-state.bin"

#define NG_DOCK_FILTER_PREFIX            "com.ning.glassswitchdock.theseus."
#define NG_DOCK_FILTER_DOCK_LIGHT        "com.ning.glassswitchdock.theseus.dock.light"
#define NG_DOCK_FILTER_DOCK_DARK         "com.ning.glassswitchdock.theseus.dock.dark"
#define NG_DOCK_FILTER_FLOATING_LIGHT    "com.ning.glassswitchdock.theseus.floating.light"
#define NG_DOCK_FILTER_FLOATING_DARK     "com.ning.glassswitchdock.theseus.floating.dark"

#define NG_DOCK_READY_OFF                0ULL
#define NG_DOCK_READY_IDENTITY_HOOKED    1ULL
#define NG_DOCK_READY_PROBE_FALLBACK     3ULL

#define NG_DOCK_STATE_MAGIC              0xA5U

typedef struct NGDockGeometryState {
    float widthPt;
    float heightPt;
    float cornerRadiusPt;
    float screenScale;
    bool isDark;
    bool continuousCapsule;
    bool valid;
} NGDockGeometryState;

static inline uint16_t NGDockClampFixed16(float value, float minVal, float maxVal) {
    if (!isfinite(value)) value = minVal;
    if (value < minVal) value = minVal;
    if (value > maxVal) value = maxVal;
    long scaled = lroundf(value * 16.0f);
    if (scaled < 0) scaled = 0;
    if (scaled > 65535) scaled = 65535;
    return (uint16_t)scaled;
}

static inline uint64_t NGDockPackGeometryState(float widthPt, float heightPt, float cornerRadiusPt,
                                               float screenScale, bool isDark, bool continuousCapsule) {
    if (!isfinite(widthPt) || !isfinite(heightPt) || widthPt < 1.0f || heightPt < 1.0f) return 0ULL;
    float halfShort = fminf(widthPt, heightPt) * 0.5f;
    if (!isfinite(cornerRadiusPt) || cornerRadiusPt < 0.0f) cornerRadiusPt = 0.0f;
    if (cornerRadiusPt > halfShort) cornerRadiusPt = halfShort;
    if (!isfinite(screenScale) || screenScale < 1.0f) screenScale = 2.0f;
    if (screenScale > 4.0f) screenScale = 4.0f;

    uint64_t wBits = (uint64_t)NGDockClampFixed16(widthPt, 1.0f, 4095.0f);
    uint64_t hBits = (uint64_t)NGDockClampFixed16(heightPt, 1.0f, 4095.0f);
    uint64_t rBits = (uint64_t)NGDockClampFixed16(cornerRadiusPt, 0.0f, 2047.5f);
    uint64_t darkBit = isDark ? 1ULL : 0ULL;
    uint64_t capBit = continuousCapsule ? 1ULL : 0ULL;
    long sScaled = lroundf(screenScale * 4.0f);
    if (sScaled < 4) sScaled = 4;
    if (sScaled > 16) sScaled = 16;
    uint64_t sBits = (uint64_t)(sScaled & 0x3F);

    return (wBits)
         | (hBits << 16)
         | (rBits << 32)
         | (darkBit << 48)
         | (capBit << 49)
         | (sBits << 50)
         | ((uint64_t)NG_DOCK_STATE_MAGIC << 56);
}

static inline NGDockGeometryState NGDockUnpackGeometryState(uint64_t packed) {
    NGDockGeometryState out = {0.0f, 0.0f, 0.0f, 2.0f, false, false, false};
    if (((packed >> 56) & 0xFFU) != NG_DOCK_STATE_MAGIC) return out;
    float w = (float)(packed & 0xFFFFU) / 16.0f;
    float h = (float)((packed >> 16) & 0xFFFFU) / 16.0f;
    float r = (float)((packed >> 32) & 0xFFFFU) / 16.0f;
    float s = (float)((packed >> 50) & 0x3FU) / 4.0f;
    if (w < 1.0f || h < 1.0f || s < 1.0f || s > 4.0f) return out;
    float halfShort = fminf(w, h) * 0.5f;
    if (r > halfShort) r = halfShort;
    out.widthPt = w;
    out.heightPt = h;
    out.cornerRadiusPt = r;
    out.screenScale = s;
    out.isDark = ((packed >> 48) & 1ULL) != 0ULL;
    out.continuousCapsule = ((packed >> 49) & 1ULL) != 0ULL;
    out.valid = true;
    return out;
}
