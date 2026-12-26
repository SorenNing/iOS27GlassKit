#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>

#define LN_PREFS_DOMAIN              "com.ning.liquidnotification"
#define LN_PREFS_CHANGED_NOTIFY      "com.ning.liquidnotification/changed"
#define LN_BACKBOARD_READY_STATE     "com.ning.liquidnotification.backboard.ready"
#define LN_BACKBOARD_READY_NOTIFY    "com.ning.liquidnotification/BackboardReady"
#define LN_BACKBOARD_SAFEMODE_NOTIFY "com.ning.liquidnotification/BackboarddSafeMode"

// Bounded active slots:
// - Slots 0..127: Notification cards, media, activities, summary and actions
// - Slots 128..159: Floating notification banners
// - Slots 160..191: Lock Screen Flashlight & Camera CSQuickActionsButton orbs
#define LN_MAX_SLOTS                 192U
#define LN_BANNER_SLOT_BASE          128U
#define LN_QUICK_ACTION_SLOT_BASE    160U
#define LN_STATE_SLOT_PREFIX         "com.ning.liquidnotification.geometry.v2."
#define LN_RENDER_RECEIPT_FMT        "com.ning.liquidnotification.render.v2.%u.%u.%s"

// v2 carries a non-zero per-slot admission epoch instead of v1's constant
// magic byte. A delayed render result must not affect a recycled card.
static inline uint8_t LNRenderEpoch(uint64_t wire) { return (uint8_t)(wire >> 56); }
static inline uint64_t LNGeometryWithEpoch(uint64_t packed, uint8_t epoch) {
    return packed && epoch ? ((packed & UINT64_C(0x00ffffffffffffff)) | ((uint64_t)epoch << 56)) : 0;
}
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
#define LN_UI_MERGE_GAP_COUNT        16U
#define LN_UI_GLASS_PAD_PT           15.0f

// UI glass material kinds packed into 16-bit route slotId
#define LN_UI_MAT_REGULAR            0U
#define LN_UI_MAT_CLEAR              1U
#define LN_UI_MAT_LENS               2U
#define LN_UI_MAT_KNOB               3U
#define LN_UI_MAT_THUMB              4U

static inline float LNUIGlassOutsetForSide(float side, bool isRegular) {
    if (!isRegular) return LN_UI_GLASS_PAD_PT;
    float t = (side - 64.0f) / 96.0f;
    if (t < 0.0f) t = 0.0f;
    if (t > 1.0f) t = 1.0f;
    float shadowRadius = 4.0f + 20.0f * t;
    float out = ceilf(shadowRadius * 1.7f + 8.0f);
    return out < LN_UI_GLASS_PAD_PT ? LN_UI_GLASS_PAD_PT : out;
}

// Inverse of totalShort = side + 2 * LNUIGlassOutsetForSide(side, isRegular)
static inline float LNUIGlassSolveInsetFromTotal(float totalShortPt, bool isRegular) {
    if (!isRegular) return LN_UI_GLASS_PAD_PT;
    if (totalShortPt <= 94.0f) return LN_UI_GLASS_PAD_PT; // side <= 64 -> outset = 15
    if (totalShortPt >= 258.0f) return 49.0f;             // side >= 160 -> outset = 49
    float lo = 64.0f, hi = 160.0f;
    for (int i = 0; i < 12; ++i) {
        float mid = 0.5f * (lo + hi);
        float tot = mid + 2.0f * LNUIGlassOutsetForSide(mid, true);
        if (tot < totalShortPt) lo = mid;
        else hi = mid;
    }
    return LNUIGlassOutsetForSide(0.5f * (lo + hi), true);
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

static inline float LNUIGlassMergeGapForIndex(uint32_t idx) {
    if (idx >= LN_UI_MERGE_GAP_COUNT) idx = LN_UI_MERGE_GAP_COUNT - 1U;
    return -6.0f + (float)idx * 2.0f; // -6pt .. +24pt in 2pt steps
}

// Bit layout of 16-bit slotId:
// bit 0: isRegular (compat for regular/clear)
// bit 1: is3x
// bits 2..7: paramIdx (radiusIdx 0..16 or mergeGapIdx 0..15)
// bits 8..10: matKind (0=regular, 1=clear, 2=lens, 3=knob, 4=thumb)
// bit 11: isMergedSearch (dual-capsule metaball)
static inline uint32_t LNUIGlassPackSlotEx(uint32_t matKind, bool is3x, uint32_t paramIdx, bool isMergedSearch) {
    bool isReg = (matKind == LN_UI_MAT_REGULAR);
    return (isReg ? 1U : 0U)
         | ((is3x ? 1U : 0U) << 1)
         | ((paramIdx & 0x3FU) << 2)
         | ((matKind & 0x7U) << 8)
         | ((isMergedSearch ? 1U : 0U) << 11);
}

static inline uint32_t LNUIGlassPackSlot(bool isRegular, bool is3x, uint32_t radiusIdx) {
    return LNUIGlassPackSlotEx(isRegular ? LN_UI_MAT_REGULAR : LN_UI_MAT_CLEAR, is3x, radiusIdx, false);
}

static inline bool LNUIGlassSlotIsRegular(uint32_t packed) {
    return (packed & 1U) != 0U;
}

static inline uint32_t LNUIGlassSlotMatKind(uint32_t packed) {
    uint32_t mk = (packed >> 8) & 0x7U;
    if (mk == 0U && !(packed & 1U)) return LN_UI_MAT_CLEAR;
    return mk;
}

static inline bool LNUIGlassSlotIsMergedSearch(uint32_t packed) {
    return ((packed >> 11) & 1U) != 0U;
}

static inline float LNUIGlassSlotScale(uint32_t packed) {
    return ((packed >> 1) & 1U) ? 3.0f : 2.0f;
}

static inline float LNUIGlassSlotRadius(uint32_t packed) {
    if (LNUIGlassSlotIsMergedSearch(packed)) return -1.0f;
    return LNUIGlassRadiusForIndex((packed >> 2) & 0x3FU);
}

static inline float LNUIGlassSlotMergeGap(uint32_t packed) {
    return LNUIGlassMergeGapForIndex((packed >> 2) & 0x3FU);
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
    bool isRegular;
    uint8_t appearanceMode; // 0 = Auto, 1 = Light, 2 = Dark
    bool valid;
} LNStyleState;

static inline LNStyleState LNDefaultStyleState(void) {
    LNStyleState s = { 60U, 45U, 30U, 60U, 60U, false, true, 0U, true };
    return s;
}

static inline uint8_t LNClampPct(int v) {
    if (v < 0) return 0U;
    if (v > 100) return 100U;
    return (uint8_t)v;
}

static inline uint64_t LNPackStyleStateEx(int jellyPct, int milkyPct, int blurPct, int rimDarkPct, int refractPct,
                                          bool milkyEnabled, bool isRegular, int appearanceMode) {
    uint64_t appBits = (appearanceMode >= 0 && appearanceMode <= 2) ? (uint64_t)appearanceMode : 0ULL;
    return ((uint64_t)LNClampPct(jellyPct))
         | ((uint64_t)LNClampPct(milkyPct) << 8)
         | ((uint64_t)LNClampPct(blurPct) << 16)
         | ((uint64_t)LNClampPct(rimDarkPct) << 24)
         | ((milkyEnabled ? 1ULL : 0ULL) << 32)
         | ((isRegular ? 1ULL : 0ULL) << 33)
         | ((appBits & 3ULL) << 34)
         | (1ULL << 36) // extended material+appearance bits valid
         | ((uint64_t)LNClampPct(refractPct) << 40)
         | ((uint64_t)LN_STYLE_MAGIC << 56);
}

static inline uint64_t LNPackStyleState(int jellyPct, int milkyPct, int blurPct, int rimDarkPct, int refractPct, bool milkyEnabled) {
    return LNPackStyleStateEx(jellyPct, milkyPct, blurPct, rimDarkPct, refractPct, milkyEnabled, true, 0);
}

static inline LNStyleState LNUnpackStyleState(uint64_t packed) {
    if (((packed >> 56) & 0xFFU) != LN_STYLE_MAGIC) return LNDefaultStyleState();
    LNStyleState out;
    out.jellyPct = LNClampPct((int)(packed & 0xFFU));
    out.milkyPct = LNClampPct((int)((packed >> 8) & 0xFFU));
    out.blurPct = LNClampPct((int)((packed >> 16) & 0xFFU));
    out.rimDarkPct = LNClampPct((int)((packed >> 24) & 0xFFU));
    out.milkyEnabled = ((packed >> 32) & 1ULL) != 0ULL;
    bool hasExt = ((packed >> 36) & 1ULL) != 0ULL;
    out.isRegular = hasExt ? (((packed >> 33) & 1ULL) != 0ULL) : true;
    out.appearanceMode = hasExt ? (uint8_t)((packed >> 34) & 3ULL) : 0U;
    if (out.appearanceMode > 2U) out.appearanceMode = 0U;
    out.refractPct = LNClampPct((int)((packed >> 40) & 0xFFU));
    out.valid = true;
    return out;
}
