#pragma once
#include <CoreFoundation/CoreFoundation.h>

#define I27LD_DOMAIN CFSTR("com.ning.ios2627anims")
#define I27LD_KEY CFSTR("LiquidDesktopEnabled")
#define I27LD_CHANGED CFSTR("com.ning.ios2627anims/liquid-desktop-changed")

static inline Boolean I27LDReadEnabled(void) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(I27LD_KEY, I27LD_DOMAIN);
    Boolean enabled = value && CFGetTypeID(value) == CFBooleanGetTypeID() &&
        CFBooleanGetValue((CFBooleanRef)value);
    if (value) CFRelease(value);
    return enabled;
}
