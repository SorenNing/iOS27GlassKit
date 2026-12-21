#import "Gate.h"
#import <UIKit/UIKit.h>
#import "../../shared/GlassEditMenuConfiguration.h"
#import "../../shared/TabBarConfiguration.h"
#include <dlfcn.h>

static BOOL enabled, queued, started;

BOOL I27EMEnabled(void) { return NSThread.isMainThread && enabled; }

static BOOL I27EMGrantRead(void) {
    typedef int (*ApplyProfile)(const char *);
    static ApplyProfile apply;
    static void *handle;
    if (!apply) apply = (ApplyProfile)dlsym(RTLD_DEFAULT, "libSandy_applyProfile");
    if (!apply) {
        NSString *root = CG27TBImageRoot((const void *)&I27EMGrantRead);
        if (!handle && root) {
            NSString *library = [root stringByAppendingString:@"/usr/lib/libsandy.dylib"];
            handle = dlopen(library.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
        }
        if (!handle) handle = dlopen("/usr/lib/libsandy.dylib", RTLD_NOW | RTLD_LOCAL);
        if (handle) apply = (ApplyProfile)dlsym(handle, "libSandy_applyProfile");
    }
    return apply && apply("GlassEditMenu_ReadConfig") == 0;
}

static void I27EMRefresh(void) {
    static BOOL granted;
    BOOL next = NO;
    if (!I27EMRead(&next) && !granted) {
        granted = I27EMGrantRead();
        (void)I27EMRead(&next);
    }
    if (next == enabled) return;
    enabled = next;
    I27EMApplyEnabledChange();
}

static void I27EMQueueRefresh(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (queued) return;
        queued = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            queued = NO;
            I27EMRefresh();
        });
    });
}

static void I27EMChangedCallback(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFStringRef name, __unused const void *object, __unused CFDictionaryRef info) {
    I27EMQueueRefresh();
}

void I27EMStartGate(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ I27EMStartGate(); });
        return;
    }
    if (started) return;
    started = YES;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
        I27EMChangedCallback, (__bridge CFStringRef)I27EMChanged, NULL,
        CFNotificationSuspensionBehaviorDeliverImmediately);
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { I27EMQueueRefresh(); }];
    // Defer startup filesystem I/O until after dyld constructors have returned.
    I27EMQueueRefresh();
}
