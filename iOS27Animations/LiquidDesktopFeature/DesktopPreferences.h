#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <notify.h>
#include <stdbool.h>
#include <stdint.h>

#define I27LD_DOMAIN CFSTR("com.ning.ios2627anims")
#define I27LD_KEY CFSTR("LiquidDesktopEnabled")
#define I27LD_MATERIAL_KEY CFSTR("LGDesktopMaterialMode")
#define I27LD_APPEARANCE_KEY CFSTR("LGDesktopAppearanceMode")
#define I27LD_CHANGED CFSTR("com.ning.ios2627anims/liquid-desktop-changed")
#define I27LD_STYLE_NOTIFY "com.ning.ios2627anims.desktop.style.v1"
#define I27LD_STYLE_MAGIC 0xD7U

static inline Boolean I27LDReadEnabled(void) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(I27LD_KEY, I27LD_DOMAIN);
    Boolean enabled = value && CFGetTypeID(value) == CFBooleanGetTypeID() &&
        CFBooleanGetValue((CFBooleanRef)value);
    if (value) CFRelease(value);
    return enabled;
}

static inline int I27LDReadIntPref(CFStringRef key, int fallback) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(key, I27LD_DOMAIN);
    int result = fallback;
    if (value && CFGetTypeID(value) == CFNumberGetTypeID()) {
        int v = fallback;
        if (CFNumberGetValue((CFNumberRef)value, kCFNumberIntType, &v)) result = v;
    }
    if (value) CFRelease(value);
    return result;
}

static inline uint64_t I27LDPackDesktopStyle(int materialMode, int appearanceMode) {
    uint64_t mat = (materialMode == 0) ? 0ULL : 1ULL; // 0 = Regular, 1 = Clear (default)
    uint64_t app = (appearanceMode >= 0 && appearanceMode <= 2) ? (uint64_t)appearanceMode : 0ULL;
    return mat | (app << 8) | ((uint64_t)I27LD_STYLE_MAGIC << 56);
}

static inline void I27LDPublishDesktopStyleFromPrefs(void) {
    CFPreferencesAppSynchronize(I27LD_DOMAIN);
    int mat = I27LDReadIntPref(I27LD_MATERIAL_KEY, 1);
    int app = I27LDReadIntPref(I27LD_APPEARANCE_KEY, 0);
    int token = -1;
    if (notify_register_check(I27LD_STYLE_NOTIFY, &token) == NOTIFY_STATUS_OK && token >= 0) {
        (void)notify_set_state(token, I27LDPackDesktopStyle(mat, app));
        notify_post(I27LD_STYLE_NOTIFY);
        notify_cancel(token);
    }
}
