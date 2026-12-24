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

static NSString *const I27LGMaterialModeKey = @"LGMaterialMode";
static NSString *const I27LGAppearanceModeKey = @"LGAppearanceMode";
static NSString *const I27LGFingerGlowKey = @"LGFingerGlowEnabled";
static NSString *const I27LGSwitchEnabledKey = @"LGSwitchEnabled";
static NSString *const I27LGSliderEnabledKey = @"LGSliderEnabled";
static NSString *const I27LGSegmentedEnabledKey = @"LGSegmentedEnabled";

static inline BOOL I27LGPublishSavedPreference(NSError **error) {
    (void)error;
    CFPreferencesAppSynchronize((__bridge CFStringRef)I27LGDomain);
    NSDictionary *defaults = @{
        I27LGMaterialModeKey: @0,
        I27LGAppearanceModeKey: @0,
        I27LGFingerGlowKey: @YES,
        I27LGSwitchEnabledKey: @NO,
        I27LGSliderEnabledKey: @NO,
        I27LGSegmentedEnabledKey: @NO,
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
