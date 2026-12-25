#import <UIKit/UIKit.h>
#import "DesktopPreferences.h"
#import "GFFolderIPC.h"

static CFPropertyListRef I27LDFolderCopyPreference(CFStringRef key, CFStringRef domain) {
    if (!CFEqual(key, CFSTR("Enabled")) || !CFEqual(domain, CFSTR(GF_FOLDER_PREFS_DOMAIN))) {
        return CFPreferencesCopyAppValue(key, domain);
    }
    CFPreferencesAppSynchronize(I27LD_DOMAIN);
    return CFRetain(I27LDReadEnabled() ? kCFBooleanTrue : kCFBooleanFalse);
}

// Scope the preference adapter to this translation unit only.
#define CFPreferencesCopyAppValue I27LDFolderCopyPreference
#include "I27LD_GFFolder.mm"
#undef CFPreferencesCopyAppValue

// Marker class observed by legacy NotificationGlassIntegration so the unified
// single-pass Metal backboard renderer owns Notification Glass with zero overlap.
@interface I27LDNotifGlassOwner : NSObject
@end
@implementation I27LDNotifGlassOwner
@end

__attribute__((constructor)) static void I27LDInstallFolderSettings(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        I27LDPublishDesktopStyleFromPrefs();
        CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(center, NULL,
            GFChanged, I27LD_CHANGED, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center, NULL,
            GFChanged, CFSTR("com.ning.notificationplatterglass.preferences-changed"), NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}
