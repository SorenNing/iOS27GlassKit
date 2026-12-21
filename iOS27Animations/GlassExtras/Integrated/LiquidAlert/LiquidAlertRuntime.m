#import <math.h>
#import "LiquidAlertRuntime.h"
#import <dlfcn.h>
#import <notify.h>
#import <os/lock.h>

static os_unfair_lock gConfigLock = OS_UNFAIR_LOCK_INIT;
static BOOL gConfigLoaded = NO;
static LAConfig gCachedConfig;

// C99 前置声明
static LAConfig LADefaultConfig(void);
static float LAClampFloat(float v, float lo, float hi);
static void LAApplyDictToConfig(NSDictionary *dict, LAConfig *cfg);
static NSDictionary *LAReadPrefsDictionary(void);
static void LAApplyLibSandyOnce(void);

static LAConfig LADefaultConfig(void) {
    LAConfig cfg;
    cfg.enabled = LA_DEFAULT_ENABLED;
    cfg.desktopDiagnostics = LA_DEFAULT_DESKTOP_DIAGNOSTICS;
    cfg.springMotion = LA_DEFAULT_SPRING_MOTION;
    cfg.capsuleButtons = LA_DEFAULT_CAPSULE_BUTTONS;
    cfg.cornerRadius = LA_DEFAULT_CORNER_RADIUS;
    cfg.glassTransparency = LA_DEFAULT_GLASS_TRANSPARENCY;
    cfg.rimGlow = cfg.rimShade = cfg.cardShadow = LA_DEFAULT_GLASS_GAIN;
    return cfg;
}

static float LAClampFloat(float v, float lo, float hi) {
    if (isnan(v)) return lo;
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static void LAApplyDictToConfig(NSDictionary *dict, LAConfig *cfg) {
    if (![dict isKindOfClass:[NSDictionary class]] || !cfg) return;
    id v = nil;
    if ((v = dict[LA_KEY_ENABLED]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->enabled = [v boolValue];
    }
    if ((v = dict[LA_KEY_DESKTOP_DIAGNOSTICS]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->desktopDiagnostics = [v boolValue];
    }
    if ((v = dict[LA_KEY_SPRING_MOTION]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->springMotion = [v boolValue];
    }
    if ((v = dict[LA_KEY_CAPSULE_BUTTONS]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->capsuleButtons = [v boolValue];
    }
    if ((v = dict[LA_KEY_RIM_GLOW]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->rimGlow = LAClampFloat([v floatValue], 0.0f, LA_MAX_GLASS_GAIN);
    }
    if ((v = dict[LA_KEY_RIM_SHADE]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->rimShade = LAClampFloat([v floatValue], 0.0f, LA_MAX_GLASS_GAIN);
    }
    if ((v = dict[LA_KEY_CARD_SHADOW]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->cardShadow = LAClampFloat([v floatValue], 0.0f, LA_MAX_GLASS_GAIN);
    }
    if ((v = dict[LA_KEY_GLASS_TRANSPARENCY]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->glassTransparency = LAClampFloat([v floatValue], 0.0f, 100.0f);
    }
    if ((v = dict[LA_KEY_CORNER_RADIUS]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->cornerRadius = LAClampFloat([v floatValue], 18.0f, 44.0f);
    }
}

static void LAApplyLibSandyOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        typedef int (*libSandyApplyProfileFn)(const char *);
        void *handle = dlopen("@rpath/libsandy.dylib", RTLD_LAZY);
        if (!handle) handle = dlopen("/var/jb/usr/lib/libsandy.dylib", RTLD_LAZY);
        if (!handle) handle = dlopen("/usr/lib/libsandy.dylib", RTLD_LAZY);
        if (handle) {
            libSandyApplyProfileFn fn = (libSandyApplyProfileFn)dlsym(handle, "libSandy_applyProfile");
            if (fn) {
                fn("LiquidAlert_ReadConfig");
            }
        }
    });
}

static NSDictionary *LAReadPrefsDictionary(void) {
    LAApplyLibSandyOnce();

    // 1. 优先读跨进程 Accessibility 原子快照（沙盒内 App 最稳）
    NSDictionary *snap = [NSDictionary dictionaryWithContentsOfFile:LA_SNAPSHOT_PATH];
    if ([snap isKindOfClass:[NSDictionary class]] && snap.count > 0) {
        return snap;
    }

    // 2. 回退 CFPreferences
    CFStringRef domain = (__bridge CFStringRef)LA_PREFS_DOMAIN;
    CFPreferencesAppSynchronize(domain);
    CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        CFDictionaryRef cfDict = CFPreferencesCopyMultiple(keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFRelease(keys);
        if (cfDict) {
            return (__bridge_transfer NSDictionary *)cfDict;
        }
    }

    // 3. 回退常见路径 plist
    NSArray<NSString *> *paths = @[
        @"/var/mobile/Library/Preferences/com.ning.liquidalert.plist",
        @"/var/jb/var/mobile/Library/Preferences/com.ning.liquidalert.plist"
    ];
    for (NSString *p in paths) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
        if ([d isKindOfClass:[NSDictionary class]] && d.count > 0) {
            return d;
        }
    }
    return nil;
}

void LAReloadConfig(void) {
    LAConfig fresh = LADefaultConfig();
    NSDictionary *dict = LAReadPrefsDictionary();
    if (dict) {
        LAApplyDictToConfig(dict, &fresh);
    }
    os_unfair_lock_lock(&gConfigLock);
    gCachedConfig = fresh;
    gConfigLoaded = YES;
    os_unfair_lock_unlock(&gConfigLock);
}

LAConfig LAGetConfig(void) {
    static dispatch_once_t notifyOnce;
    dispatch_once(&notifyOnce, ^{
        int token = 0;
        notify_register_dispatch(LA_NOTIFY_CHANGED, &token, dispatch_get_main_queue(), ^(int t) {
            (void)t;
            LAReloadConfig();
        });
    });

    os_unfair_lock_lock(&gConfigLock);
    BOOL loaded = gConfigLoaded;
    LAConfig cfg = gCachedConfig;
    os_unfair_lock_unlock(&gConfigLock);

    if (!loaded) {
        LAReloadConfig();
        os_unfair_lock_lock(&gConfigLock);
        cfg = gCachedConfig;
        os_unfair_lock_unlock(&gConfigLock);
    }
    return cfg;
}

void LAWriteConfigSnapshot(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]]) return;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:dict
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:nil];
    if (data.length > 0) {
        NSString *dir = [LA_SNAPSHOT_PATH stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        [data writeToFile:LA_SNAPSHOT_PATH atomically:YES];
    }
}
