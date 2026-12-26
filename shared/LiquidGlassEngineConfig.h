#pragma once
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const I27LGDomain = @"com.ning.ios2627anims";
static NSString *const I27LGChanged = @"com.ning.ios2627anims/changed";
static NSString *const I27LGConfigPath = @"/var/mobile/Library/Accessibility/iOS27Animations-liquidglass.plist";

// Legacy global fallback keys
static NSString *const I27LGMaterialModeKey = @"LGMaterialMode";
static NSString *const I27LGAppearanceModeKey = @"LGAppearanceMode";

// Independent per-module material (0 = Regular, 1 = Clear) & appearance (0 = Auto, 1 = Light, 2 = Dark) keys
static NSString *const I27LGDesktopMaterialKey = @"LGDesktopMaterialMode";
static NSString *const I27LGDesktopAppearanceKey = @"LGDesktopAppearanceMode";
static NSString *const I27LGTabBarMaterialKey = @"LGTabBarMaterialMode";
static NSString *const I27LGTabBarAppearanceKey = @"LGTabBarAppearanceMode";
static NSString *const I27LGGlass3DMaterialKey = @"LGGlass3DMaterialMode";
static NSString *const I27LGGlass3DAppearanceKey = @"LGGlass3DAppearanceMode";
static NSString *const I27LGPopupMaterialKey = @"LGPopupMaterialMode";
static NSString *const I27LGPopupAppearanceKey = @"LGPopupAppearanceMode";
static NSString *const I27LGEditMenuMaterialKey = @"LGEditMenuMaterialMode";
static NSString *const I27LGEditMenuAppearanceKey = @"LGEditMenuAppearanceMode";
static NSString *const I27LGSystemGlassMaterialKey = @"LGSystemGlassMaterialMode";
static NSString *const I27LGSystemGlassAppearanceKey = @"LGSystemGlassAppearanceMode";
static NSString *const I27LGNotificationMaterialKey = @"LGNotificationMaterialMode";
static NSString *const I27LGNotificationAppearanceKey = @"LGNotificationAppearanceMode";

static NSString *const I27LGLoupeKey = @"LGColorLoupeEnabled";
static NSString *const I27LGFingerGlowKey = @"LGFingerGlowEnabled";
static NSString *const I27LGSwitchEnabledKey = @"LGSwitchEnabled";
static NSString *const I27LGSliderEnabledKey = @"LGSliderEnabled";
static NSString *const I27LGSegmentedEnabledKey = @"LGSegmentedEnabled";
static NSString *const I27LGTopProgressiveBlurKey = @"LGTopProgressiveBlurEnabled";

static inline BOOL I27LGIsManagedKey(NSString *key) {
    if (!key) return NO;
    return [key isEqualToString:I27LGMaterialModeKey]
        || [key isEqualToString:I27LGAppearanceModeKey]
        || [key isEqualToString:I27LGDesktopMaterialKey]
        || [key isEqualToString:I27LGDesktopAppearanceKey]
        || [key isEqualToString:I27LGTabBarMaterialKey]
        || [key isEqualToString:I27LGTabBarAppearanceKey]
        || [key isEqualToString:I27LGGlass3DMaterialKey]
        || [key isEqualToString:I27LGGlass3DAppearanceKey]
        || [key isEqualToString:I27LGPopupMaterialKey]
        || [key isEqualToString:I27LGPopupAppearanceKey]
        || [key isEqualToString:I27LGEditMenuMaterialKey]
        || [key isEqualToString:I27LGEditMenuAppearanceKey]
        || [key isEqualToString:I27LGSystemGlassMaterialKey]
        || [key isEqualToString:I27LGSystemGlassAppearanceKey]
        || [key isEqualToString:I27LGNotificationMaterialKey]
        || [key isEqualToString:I27LGNotificationAppearanceKey]
        || [key isEqualToString:I27LGLoupeKey]
        || [key isEqualToString:I27LGFingerGlowKey]
        || [key isEqualToString:I27LGSwitchEnabledKey]
        || [key isEqualToString:I27LGSliderEnabledKey]
        || [key isEqualToString:I27LGSegmentedEnabledKey]
        || [key isEqualToString:I27LGTopProgressiveBlurKey];
}

static inline BOOL I27LGPublishSavedPreference(NSError **error) {
    (void)error;
    CFPreferencesAppSynchronize((__bridge CFStringRef)I27LGDomain);
    NSDictionary *defaults = @{
        I27LGMaterialModeKey: @0,
        I27LGAppearanceModeKey: @0,
        I27LGDesktopMaterialKey: @1,      // Desktop defaults to Clear (1), switchable to Regular (0)
        I27LGDesktopAppearanceKey: @0,
        I27LGTabBarMaterialKey: @0,
        I27LGTabBarAppearanceKey: @0,
        I27LGGlass3DMaterialKey: @0,
        I27LGGlass3DAppearanceKey: @0,
        I27LGPopupMaterialKey: @0,
        I27LGPopupAppearanceKey: @0,
        I27LGEditMenuMaterialKey: @0,
        I27LGEditMenuAppearanceKey: @0,
        I27LGSystemGlassMaterialKey: @0,
        I27LGSystemGlassAppearanceKey: @0,
        I27LGNotificationMaterialKey: @0, // Notification defaults to Regular (0), switchable to Clear (1)
        I27LGNotificationAppearanceKey: @0,
        I27LGFingerGlowKey: @YES,
        I27LGLoupeKey: @YES,
        I27LGSwitchEnabledKey: @NO,
        I27LGSliderEnabledKey: @NO,
        I27LGSegmentedEnabledKey: @NO,
        I27LGTopProgressiveBlurKey: @NO,
    };
    NSMutableDictionary *snap = [NSMutableDictionary dictionary];
    for (NSString *k in defaults) {
        id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, (__bridge CFStringRef)I27LGDomain));
        snap[k] = v ?: defaults[k];
    }
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:snap
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:nil];
    if (!data.length) return NO;
    NSString *tmp = [I27LGConfigPath stringByAppendingString:@".tmp"];
    if (![data writeToFile:tmp atomically:NO]) return NO;
    chmod(tmp.fileSystemRepresentation, 0644);
    if (rename(tmp.fileSystemRepresentation, I27LGConfigPath.fileSystemRepresentation) != 0) {
        unlink(tmp.fileSystemRepresentation);
        return NO;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)I27LGChanged,
                                         NULL, NULL, YES);
    return YES;
}
