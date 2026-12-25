#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

#define LN_PREFS_DOMAIN              "com.ning.liquidnotification"
#define LN_PREFS_CHANGED_NOTIFY      "com.ning.liquidnotification/changed"
#define LN_BACKBOARD_READY_STATE     "com.ning.liquidnotification.backboard.ready"
#define LN_BACKBOARD_READY_NOTIFY    "com.ning.liquidnotification/BackboardReady"
#define LN_BACKBOARD_SAFEMODE_NOTIFY "com.ning.liquidnotification/BackboarddSafeMode"

// Legacy bounded slots (kept for backwards compatibility)
#define LN_MAX_SLOTS                 192U
#define LN_QUICK_ACTION_SLOT_BASE    160U
#define LN_STATE_SLOT_PREFIX         "com.ning.liquidnotification.geometry.v1."
#define LN_STYLE_STATE_NOTIFY        "com.ning.liquidnotification.style.v1"
#define LN_STYLE_MAGIC               0xA7U

#define LN_GUARD_PATH                "/var/mobile/Library/Accessibility/ln-backboardd-guard.bin"
#define LN_IDENTITY_PROBE_PATH       "/var/mobile/Library/Accessibility/ln-gaussian-identity-state.bin"

#define LN_FILTER_PREFIX             "com.ning.liquidnotification.theseus."
#define LN_GROUP_NAMESPACE           @"com.ning.liquidnotification.glass"
#define LN_GROUP_NAME_FMT            "com.ning.liquidnotification.p%d.slot%u"

// Universal zero-IPC in-app & SpringBoard UI glass filter protocol (backboardd native 120Hz)
#define LN_UI_FILTER_PREFIX          "com.ning.lgui."
#define LN_UI_READY_STATE            "com.ning.lgui.backboard.ready"
#define LN_UI_GROUP_NAMESPACE        @"com.ning.lgui.glass"
#define LN_UI_RADIUS_COUNT           17U
#define LN_UI_BACKBOARD_PAD_PT       12.0f

// Zero-IPC real-time parameter matrix lens filter (arbitrary radius, live optics, up to 3 metaball bubbles)
// Carried via standard CAFilter properties `inputLens` and `inputColorMatrix` (20-float CAColorMatrix -> 20-double CA::Render::Vector).
#define LN_LENS_FILTER_NAME          "com.ning.lgui.lens"
#define LN_LENS_INPUT_KEY            "inputLens"
#define LN_LENS_COLOR_KEY            "inputColorMatrix"
#define LN_LENS_MAGIC                26.0625f
#define LN_LENS_MAGIC_DOUBLE         26.0625
#define LN_LENS_MAX_BUBBLES          3U

// Layout of the 20-float `inputLens` vector (CAColorMatrix) — Pure @glass-hq/liquid-glass wire protocol:
//  [0]  magic          = 26.0625f (exact binary float)
//  [1]  widthPt        (full backdrop layer width in pt, including 2*insetPt)
//  [2]  heightPt       (full backdrop layer height in pt, including 2*insetPt)
//  [3]  radiusPt       (< 0 = capsule min(shapeW,shapeH)*0.5; >= 0 = exact cornerRadius in pt)
//  [4]  isRegular      (>= 0.5 = exact upstream `regular(side, dark, pixelRatio)`; < 0.5 = exact upstream `clear(side, pixelRatio)`)
//  [5]  isDark         (>= 0.5 = dark appearance; < 0.5 = light appearance)
//  [6]  insetPt        (outer expansion padding in pt on all 4 sides for unclipped upstream lgRim/shadow)
//  [7]  pixelsPerPoint (screen scale: 2.0 or 3.0; preserves exact geometry even when clipped at screen edges)
//  [8]  meltPt         (smooth-min merge radius in pt when shapeCount >= 2, e.g. 6.0)
//  [9]  refractScale   (0 or 1.0 = exact unmodified upstream recipe.ts values)
//  [10] blurScale      (0 or 1.0 = exact unmodified upstream recipe.ts values)
//  [11] rimScale       (0 or 1.0 = exact unmodified upstream recipe.ts values)
//  [12] highlightBoost (0.0 = exact upstream; > 0 = subtle press highlight feedback)
//  [13] shapeCount     (0 or 1 = single shape; 2..3 = merged multi-capsule shapes below)
//  [14] shapes[0].xy   packed Q8 (cx_pt relative to backdrop center, cy_pt relative to backdrop center, bias=0)
//  [15] shapes[0].zw   packed Q8 (hw_pt, hh_pt, bias=256)
//  [16] shapes[1].xy   packed Q8
//  [17] shapes[1].zw   packed Q8
//  [18] shapes[2].xy   packed Q8
//  [19] shapes[2].zw   packed Q8
typedef struct LNLensWireMatrix {
    float m[20];
} LNLensWireMatrix;

static inline float LNLensPackPairQ8(float aPt, float bPt, float biasPt) {
    int32_t qa = (int32_t)lroundf((aPt - biasPt) * 8.0f);
    int32_t qb = (int32_t)lroundf((bPt - biasPt) * 8.0f);
    if (qa < -2047) qa = -2047;
    if (qa > 2047) qa = 2047;
    if (qb < -2047) qb = -2047;
    if (qb > 2047) qb = 2047;
    int32_t packed = ((qa + 2048) << 12) + (qb + 2048);
    return (float)packed;
}

static inline void LNLensUnpackPairQ8(double packedVal, float biasPt, float *outA, float *outB) {
    int32_t packed = (int32_t)llround(packedVal);
    if (packed <= 0) {
        if (outA) *outA = 0.0f;
        if (outB) *outB = 0.0f;
        return;
    }
    int32_t qa = ((packed >> 12) & 0xFFF) - 2048;
    int32_t qb = (packed & 0xFFF) - 2048;
    if (outA) *outA = ((float)qa) * 0.125f + biasPt;
    if (outB) *outB = ((float)qb) * 0.125f + biasPt;
}

static inline LNLensWireMatrix LNLensMakeIdentityColorMatrix(void) {
    LNLensWireMatrix c = {{
        1.0f, 0.0f, 0.0f, 0.0f, 0.0f,
        0.0f, 1.0f, 0.0f, 0.0f, 0.0f,
        0.0f, 0.0f, 1.0f, 0.0f, 0.0f,
        0.0f, 0.0f, 0.0f, 1.0f, 0.0f
    }};
    return c;
}

static inline LNLensWireMatrix LNLensMakeToneColorMatrix(float white, float black, float saturation, float veil) {
    const float lr = 0.2126f, lg = 0.7152f, lb = 0.0722f;
    const float keep = 1.0f - veil;
    const float offset = keep * black + veil;
    const float span = white - black - saturation;
    LNLensWireMatrix c = {{
        keep * (lr * span + saturation), keep * (lg * span),              keep * (lb * span),              0.0f, offset,
        keep * (lr * span),              keep * (lg * span + saturation), keep * (lb * span),              0.0f, offset,
        keep * (lr * span),              keep * (lg * span),              keep * (lb * span + saturation), 0.0f, offset,
        0.0f,                            0.0f,                            0.0f,                            1.0f, 0.0f
    }};
    return c;
}

static inline float LNUIGlassRadiusForIndex(uint32_t idx) {
    static const float kRadii[LN_UI_RADIUS_COUNT] = {
        -1.0f,  // 0: capsule (min(w, h) * 0.5)
        0.0f,   // 1
        6.0f,   // 2
        8.0f,   // 3
        10.0f,  // 4
        12.0f,  // 5
        14.0f,  // 6
        16.0f,  // 7
        18.0f,  // 8
        20.0f,  // 9
        22.0f,  // 10
        24.0f,  // 11
        26.0f,  // 12
        28.0f,  // 13
        30.0f,  // 14
        34.0f,  // 15
        40.0f   // 16
    };
    return idx < LN_UI_RADIUS_COUNT ? kRadii[idx] : -1.0f;
}

static inline uint32_t LNUIGlassPackSlot(bool isRegular, bool is3x, uint32_t radiusIdx) {
    return (isRegular ? 1U : 0U)
         | ((is3x ? 1U : 0U) << 1)
         | ((radiusIdx & 0x3FU) << 2);
}

static inline bool LNUIGlassSlotIsRegular(uint32_t packed) {
    return (packed & 1U) != 0U;
}

static inline float LNUIGlassSlotScale(uint32_t packed) {
    return ((packed >> 1) & 1U) ? 3.0f : 2.0f;
}

static inline float LNUIGlassSlotRadius(uint32_t packed) {
    return LNUIGlassRadiusForIndex((packed >> 2) & 0x3FU);
}

#define LN_READY_OFF                 0ULL
#define LN_READY_IDENTITY_HOOKED     1ULL
#define LN_READY_PROBE_FALLBACK      3ULL

#define LN_STATE_MAGIC               0xF3U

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
         | ((uint64_t)LN_STATE_MAGIC << 56);
}

static inline GFFolderGeometryState GFFolderUnpackGeometryState(uint64_t packed) {
    GFFolderGeometryState out = {0.0f, 0.0f, 0.0f, 2.0f, false, false, false};
    if (((packed >> 56) & 0xFFU) != LN_STATE_MAGIC) return out;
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

typedef struct LNStyleState {
    uint8_t jellyPct;
    uint8_t milkyPct;
    uint8_t blurPct;
    uint8_t rimDarkPct;
    uint8_t refractPct;
    bool milkyEnabled;
    bool valid;
} LNStyleState;

static inline LNStyleState LNDefaultStyleState(void) {
    LNStyleState s = { 60U, 45U, 30U, 60U, 60U, false, true };
    return s;
}

static inline uint8_t LNClampPct(int v) {
    if (v < 0) return 0U;
    if (v > 100) return 100U;
    return (uint8_t)v;
}

static inline uint64_t LNPackStyleState(int jellyPct, int milkyPct, int blurPct, int rimDarkPct, int refractPct, bool milkyEnabled) {
    return ((uint64_t)LNClampPct(jellyPct))
         | ((uint64_t)LNClampPct(milkyPct) << 8)
         | ((uint64_t)LNClampPct(blurPct) << 16)
         | ((uint64_t)LNClampPct(rimDarkPct) << 24)
         | ((milkyEnabled ? 1ULL : 0ULL) << 32)
         | ((uint64_t)LNClampPct(refractPct) << 40)
         | ((uint64_t)LN_STYLE_MAGIC << 56);
}

static inline LNStyleState LNUnpackStyleState(uint64_t packed) {
    if (((packed >> 56) & 0xFFU) != LN_STYLE_MAGIC) return LNDefaultStyleState();
    LNStyleState out;
    out.jellyPct = LNClampPct((int)(packed & 0xFFU));
    out.milkyPct = LNClampPct((int)((packed >> 8) & 0xFFU));
    out.blurPct = LNClampPct((int)((packed >> 16) & 0xFFU));
    out.rimDarkPct = LNClampPct((int)((packed >> 24) & 0xFFU));
    out.milkyEnabled = ((packed >> 32) & 1ULL) != 0ULL;
    out.refractPct = LNClampPct((int)((packed >> 40) & 0xFFU));
    out.valid = true;
    return out;
}
