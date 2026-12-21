#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

#define GF_FOLDER_PREFS_DOMAIN             "com.ning.glassfolder"
#define GF_FOLDER_PREFS_CHANGED_NOTIFY     "com.ning.glassfolder/changed"
#define GF_FOLDER_BACKBOARD_READY_STATE    "com.ning.glassfolder.backboard.ready"
#define GF_FOLDER_BACKBOARD_READY_NOTIFY   "com.ning.glassfolder/BackboardReady"
#define GF_FOLDER_BACKBOARD_SAFEMODE_NOTIFY "com.ning.glassfolder/BackboarddSafeMode"
#define GF_FOLDER_RENDER_DIAGNOSTIC_PATH    "/var/mobile/Library/Accessibility/gf-render-state.json"

// Bounded active slots, reclaimed after the layer-removal transaction completes.
#define GF_FOLDER_MAX_SLOTS 512U
#define GF_FOLDER_STATE_SLOT_PREFIX "com.ning.glassfolder.geometry.v1."

#define GF_FOLDER_GUARD_PATH               "/var/mobile/Library/Accessibility/gf-backboardd-guard.bin"
#define GF_FOLDER_IDENTITY_PROBE_PATH      "/var/mobile/Library/Accessibility/gf-gaussian-identity-state.bin"

#define GF_FOLDER_FILTER_PREFIX            "com.ning.glassfolder.theseus."
// Filter names: prefix + decimal slot + light/dark + v0/v1. Atom resolves the exact slot.
#define GF_FOLDER_READY_OFF                0ULL
#define GF_FOLDER_READY_IDENTITY_HOOKED    1ULL
#define GF_FOLDER_READY_PROBE_FALLBACK     3ULL

#define GF_FOLDER_STATE_MAGIC              0xF3U

typedef struct GFFolderGeometryState {
    float widthPt;
    float heightPt;
    float cornerRadiusPt;
    float screenScale;
    bool isDark;
    bool continuousCapsule;
    bool valid;
} GFFolderGeometryState;

static inline uint16_t GFFolderClampFixed16(float value, float minVal, float maxVal) {
    if (!isfinite(value)) value = minVal;
    if (value < minVal) value = minVal;
    if (value > maxVal) value = maxVal;
    long scaled = lroundf(value * 16.0f);
    if (scaled < 0) scaled = 0;
    if (scaled > 65535) scaled = 65535;
    return (uint16_t)scaled;
}

static inline uint64_t GFFolderPackGeometryState(float widthPt, float heightPt, float cornerRadiusPt,
                                               float screenScale, bool isDark, bool continuousCapsule) {
    if (!isfinite(widthPt) || !isfinite(heightPt) || widthPt < 1.0f || heightPt < 1.0f) return 0ULL;
    float halfShort = fminf(widthPt, heightPt) * 0.5f;
    if (!isfinite(cornerRadiusPt) || cornerRadiusPt < 0.0f) cornerRadiusPt = 0.0f;
    if (cornerRadiusPt > halfShort) cornerRadiusPt = halfShort;
    if (!isfinite(screenScale) || screenScale < 1.0f) screenScale = 2.0f;
    if (screenScale > 4.0f) screenScale = 4.0f;

    uint64_t wBits = (uint64_t)GFFolderClampFixed16(widthPt, 1.0f, 4095.0f);
    uint64_t hBits = (uint64_t)GFFolderClampFixed16(heightPt, 1.0f, 4095.0f);
    uint64_t rBits = (uint64_t)GFFolderClampFixed16(cornerRadiusPt, 0.0f, 2047.5f);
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
         | ((uint64_t)GF_FOLDER_STATE_MAGIC << 56);
}

static inline GFFolderGeometryState GFFolderUnpackGeometryState(uint64_t packed) {
    GFFolderGeometryState out = {0.0f, 0.0f, 0.0f, 2.0f, false, false, false};
    if (((packed >> 56) & 0xFFU) != GF_FOLDER_STATE_MAGIC) return out;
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
