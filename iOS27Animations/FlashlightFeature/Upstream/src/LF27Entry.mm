// Copyright (c) Ning. Independent iOS 27.3 Dynamic Flashlight port for iOS 17.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import "../integration/LF27Integration.h"

static void LF27WriteEntryDiag(NSString *stage, NSString *dylibPath, NSString *bundlePath, NSString *error) {
    @try {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        d[@"version"] = @"0.1.15";
        d[@"stage"] = stage ?: @"unknown";
        if (dylibPath) d[@"dylibPath"] = dylibPath;
        if (bundlePath) d[@"bundlePath"] = bundlePath;
        if (error) d[@"error"] = error;
        d[@"timestamp"] = @((long long)[[NSDate date] timeIntervalSince1970]);
        NSData *json = [NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted error:nil];
        if (json) [json writeToFile:@"/var/mobile/Library/Caches/lf27-state.json" atomically:YES];
    } @catch (...) {}
}

typedef const char *(*LF27JBRootFn)(const char *);

static NSBundle *LF27TryBundlePath(NSString *candidate) {
    if (!candidate.length) return nil;
    NSBundle *bundle = [NSBundle bundleWithPath:candidate];
    if (bundle && [bundle URLForResource:@"Flashlight-Dynamic" withExtension:@"ca"]) return bundle;
    return nil;
}

static NSString *LF27ResolveJBRoot(NSString *relPath, NSArray<NSString *> *searchBases) {
    if (!relPath.length) return nil;
    LF27JBRootFn fn = reinterpret_cast<LF27JBRootFn>(dlsym(RTLD_DEFAULT, "jbroot"));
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
                fn = reinterpret_cast<LF27JBRootFn>(sym);
                break;
            }
            dlclose(h);
        }
    }
    if (!fn) return nil;
    const char *resolved = fn(relPath.UTF8String);
    return (resolved && resolved[0]) ? [NSString stringWithUTF8String:resolved] : nil;
}

static NSBundle *LF27FindResources(NSString **outDylibPath) {
    Dl_info image = {};
    NSString *rawPath = nil;
    if (dladdr((const void *)&LF27FindResources, &image) && image.dli_fname) {
        rawPath = [NSString stringWithUTF8String:image.dli_fname];
    }
    if (outDylibPath) *outDylibPath = rawPath;

    // Support RootHide (<jbroot>/usr/lib/TweakInject/*.dylib, .jbroot symlink, jbroot())
    // and Rootless/Rootful (<prefix>/Library/MobileSubstrate/DynamicLibraries/*.dylib).
    NSMutableArray<NSString *> *bases = [NSMutableArray array];
    if (rawPath.length) {
        [bases addObject:rawPath];
        NSString *resolvedPath = [rawPath stringByResolvingSymlinksInPath];
        if (resolvedPath.length && ![resolvedPath isEqualToString:rawPath]) [bases addObject:resolvedPath];
    }

    for (NSString *startPath in bases) {
        NSString *dir = [startPath stringByDeletingLastPathComponent];
        NSBundle *jbLink = LF27TryBundlePath([dir stringByAppendingPathComponent:@".jbroot/Library/Application Support/LiquidFlashlight27.bundle"]);
        if (jbLink) return jbLink;
        for (int depth = 0; depth < 8 && dir.length > 1; ++depth) {
            NSBundle *b = LF27TryBundlePath([dir stringByAppendingPathComponent:@"Library/Application Support/LiquidFlashlight27.bundle"]);
            if (b) return b;
            b = LF27TryBundlePath([dir stringByAppendingPathComponent:@"Application Support/LiquidFlashlight27.bundle"]);
            if (b) return b;
            NSString *parent = [dir stringByDeletingLastPathComponent];
            if ([parent isEqualToString:dir]) break;
            dir = parent;
        }
    }

    NSString *jbBundle = LF27ResolveJBRoot(@"/Library/Application Support/LiquidFlashlight27.bundle", bases);
    if (jbBundle.length) {
        NSBundle *b = LF27TryBundlePath(jbBundle);
        if (b) return b;
    }

    for (NSString *fallback in @[
        @"/var/jb/Library/Application Support/LiquidFlashlight27.bundle",
        @"/Library/Application Support/LiquidFlashlight27.bundle",
    ]) {
        NSBundle *b = LF27TryBundlePath(fallback);
        if (b) return b;
    }
    return nil;
}

__attribute__((constructor)) static void LF27Start(void) {
    @autoreleasepool {
        NSString *bid = NSBundle.mainBundle.bundleIdentifier;
        NSString *proc = NSProcessInfo.processInfo.processName;
        if (![bid isEqualToString:@"com.apple.springboard"] && ![proc isEqualToString:@"SpringBoard"]) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *dylibPath = nil;
            NSBundle *bundle = LF27FindResources(&dylibPath);
            if (!bundle) {
                LF27WriteEntryDiag(@"bundle-missing", dylibPath, nil, @"LiquidFlashlight27.bundle not found");
                NSLog(@"[LiquidFlashlight27] resource bundle missing (dylib=%@); system flashlight left intact", dylibPath);
                return;
            }
            LF27InstallIntegration(bundle);
        });
    }
}
