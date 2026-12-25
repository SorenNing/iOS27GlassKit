#import <Foundation/Foundation.h>
#include <stdatomic.h>
#import "DesktopPreferences.h"

// Retain the original integration as source; the host owns only the on/off policy.
#define NGDockEnabled I27LDOriginalDockEnabled
#define NGPreferencesReload I27LDOriginalDockReload
#include "Upstream/Integration/DockDefaults.m"
#undef NGDockEnabled
#undef NGPreferencesReload

static atomic_bool I27LDDockEnabled;
BOOL NGDockEnabled(void) { return atomic_load_explicit(&I27LDDockEnabled, memory_order_relaxed); }
void NGPreferencesReload(void) {
    CFPreferencesAppSynchronize(I27LD_DOMAIN);
    atomic_store_explicit(&I27LDDockEnabled, I27LDReadEnabled(), memory_order_relaxed);
    I27LDPublishDesktopStyleFromPrefs();
    I27LDOriginalDockReload();
}

static void I27LDDockChanged(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFStringRef name, __unused const void *object, __unused CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{ NGPreferencesReload(); NGRefreshAll(); });
}

__attribute__((constructor)) static void I27LDInstallDockSettings(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
            I27LDDockChanged, I27LD_CHANGED, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}
