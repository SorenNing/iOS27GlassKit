// Copyright (c) Ning. SpringBoard integration wrapper for LiquidFlashlight27 inside iOS27Animations.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import "Generated/integration/LF27Integration.h"

static NSString *const kI27LFDomain = @"com.ning.ios2627anims";
static NSString *const kI27LFEnabledKey = @"Flashlight27Enabled";
static NSString *const kI27LFChangedNotification = @"com.ning.ios2627anims/changed";

typedef const char *(*I27LFJBRootFn)(const char *);

static NSBundle *I27LFTryBundlePath(NSString *candidate) {
    if (!candidate.length) return nil;
    NSBundle *bundle = [NSBundle bundleWithPath:candidate];
    if (bundle && [bundle URLForResource:@"Flashlight-Dynamic" withExtension:@"ca"]) return bundle;
    return nil;
}

static NSString *I27LFResolveJBRoot(NSString *relPath, NSArray<NSString *> *searchBases) {
    if (!relPath.length) return nil;
    I27LFJBRootFn fn = reinterpret_cast<I27LFJBRootFn>(dlsym(RTLD_DEFAULT, "jbroot"));
    if (!fn) {
        NSMutableArray<NSString *> *libCandidates = [NSMutableArray array];
        for (NSString *startPath in searchBases) {
            NSString *dir = [startPath stringByDeletingLastPathComponent];
            [libCandidates addObject:[dir stringByAppendingPathComponent:@".jbroot/usr/lib/libroothide.dylib"]];
            for (int depth = 0; depth < 8 && dir.length > 1; ++depth) {
                [libCandidates addObject:[dir stringByAppendingPathComponent:@"usr/lib/libroothide.dylib"]];
                NSString *parent = [dir stringByDeletingLastPathComponent];
                if ([parent isEqualToString:dir]) break;
                dir = parent;
            }
        }
        [libCandidates addObject:@"/usr/lib/libroothide.dylib"];
        for (NSString *lib in libCandidates) {
            void *h = dlopen(lib.UTF8String, RTLD_LAZY | RTLD_LOCAL);
            if (!h) continue;
            void *sym = dlsym(h, "jbroot");
            if (sym) {
                fn = reinterpret_cast<I27LFJBRootFn>(sym);
                break;
            }
            dlclose(h);
        }
    }
    if (!fn) return nil;
    const char *resolved = fn(relPath.UTF8String);
    return (resolved && resolved[0]) ? [NSString stringWithUTF8String:resolved] : nil;
}

static NSBundle *I27LFFindResources(void) {
    static NSBundle *cached = nil;
    if (cached) return cached;
    Dl_info image = {};
    NSString *rawPath = nil;
    if (dladdr(reinterpret_cast<const void *>(&I27LFFindResources), &image) && image.dli_fname) {
        rawPath = [NSString stringWithUTF8String:image.dli_fname];
    }

    NSMutableArray<NSString *> *bases = [NSMutableArray array];
    if (rawPath.length) {
        [bases addObject:rawPath];
        NSString *resolvedPath = [rawPath stringByResolvingSymlinksInPath];
        if (resolvedPath.length && ![resolvedPath isEqualToString:rawPath]) [bases addObject:resolvedPath];
    }

    NSArray<NSString *> *relatives = @[
        @"Library/Application Support/iOS27Animations/LiquidFlashlight27.bundle",
        @"Library/Application Support/LiquidFlashlight27.bundle",
    ];

    for (NSString *startPath in bases) {
        NSString *dir = [startPath stringByDeletingLastPathComponent];
        for (NSString *rel in relatives) {
            NSBundle *jbLink = I27LFTryBundlePath([dir stringByAppendingPathComponent:[@".jbroot" stringByAppendingPathComponent:rel]]);
            if (jbLink) { cached = jbLink; return cached; }
        }
        for (int depth = 0; depth < 8 && dir.length > 1; ++depth) {
            for (NSString *rel in relatives) {
                NSBundle *b = I27LFTryBundlePath([dir stringByAppendingPathComponent:rel]);
                if (b) { cached = b; return cached; }
            }
            NSBundle *appSup = I27LFTryBundlePath([dir stringByAppendingPathComponent:@"Application Support/iOS27Animations/LiquidFlashlight27.bundle"]);
            if (appSup) { cached = appSup; return cached; }
            NSString *parent = [dir stringByDeletingLastPathComponent];
            if ([parent isEqualToString:dir]) break;
            dir = parent;
        }
    }

    for (NSString *rel in relatives) {
        NSString *jbBundle = I27LFResolveJBRoot([@"/" stringByAppendingString:rel], bases);
        if (jbBundle.length) {
            NSBundle *b = I27LFTryBundlePath(jbBundle);
            if (b) { cached = b; return cached; }
        }
    }

    for (NSString *rel in relatives) {
        for (NSString *prefix in @[@"/var/jb/", @"/"]) {
            NSBundle *b = I27LFTryBundlePath([prefix stringByAppendingString:rel]);
            if (b) { cached = b; return cached; }
        }
    }
    return nil;
}

static BOOL I27LFReadEnabled(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kI27LFDomain);
    CFPropertyListRef value = CFPreferencesCopyAppValue((__bridge CFStringRef)kI27LFEnabledKey, (__bridge CFStringRef)kI27LFDomain);
    BOOL enabled = NO;
    if (value && CFGetTypeID(value) == CFBooleanGetTypeID()) {
        enabled = CFBooleanGetValue(static_cast<CFBooleanRef>(value));
    } else if (value && CFGetTypeID(value) == CFNumberGetTypeID()) {
        int num = 0;
        if (CFNumberGetValue(static_cast<CFNumberRef>(value), kCFNumberIntType, &num)) enabled = (num != 0);
    }
    if (value) CFRelease(value);
    return enabled;
}

static void I27LFApplyPreference(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ I27LFApplyPreference(); });
        return;
    }
    BOOL enabled = I27LFReadEnabled();
    if (!enabled) {
        LF27SetIntegrationEnabled(NO, nil);
        return;
    }
    NSBundle *bundle = I27LFFindResources();
    if (!bundle) {
        NSLog(@"[iOS27Animations/Flashlight27] LiquidFlashlight27.bundle not found; system flashlight left intact");
        return;
    }
    LF27SetIntegrationEnabled(YES, bundle);
}

static void I27LFPrefsChanged(__unused CFNotificationCenterRef center, __unused void *observer,
                              __unused CFStringRef name, __unused const void *object,
                              __unused CFDictionaryRef userInfo) {
    I27LFApplyPreference();
}

__attribute__((constructor)) static void I27LFStart(void) {
    @autoreleasepool {
        if (@available(iOS 17.0, *)) {
            NSString *bid = NSBundle.mainBundle.bundleIdentifier;
            NSString *proc = NSProcessInfo.processInfo.processName;
            if (![bid isEqualToString:@"com.apple.springboard"] && ![proc isEqualToString:@"SpringBoard"]) return;
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
                I27LFPrefsChanged, (__bridge CFStringRef)kI27LFChangedNotification, NULL,
                CFNotificationSuspensionBehaviorDeliverImmediately);
            dispatch_async(dispatch_get_main_queue(), ^{
                I27LFApplyPreference();
            });
        }
    }
}
