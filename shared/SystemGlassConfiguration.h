#pragma once
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const I27GSDomain = @"com.ning.ios2627anims";
static NSString *const I27GSChanged = @"com.ning.ios2627anims/system-glass-changed";
static NSString *const I27GSConfigurationPath = @"/var/mobile/Library/Accessibility/iOS27Animations-systemglass.plist";

static NSString *const I27GSEnabledKey = @"SystemGlassEnabled";
static NSString *const I27GSSearchKey = @"SystemGlassSearch";
static NSString *const I27GSFloatingKey = @"SystemGlassFloating";
static NSString *const I27GSLibraryKey = @"SystemGlassLibrary";
static NSString *const I27GSSpotlightKey = @"SystemGlassSpotlight";
static NSString *const I27GSNavigationKey = @"SystemGlassNavigation";
static NSString *const I27GSDiagnosticsKey = @"SystemGlassDiagnostics";
static NSString *const I27GSExcludeKey = @"SystemGlassExclude";
static NSString *const I27GSDiagnosticLogsKey = @"SystemGlassDiagnosticLogs";

typedef struct {
    BOOL enabled;
    BOOL search;
    BOOL floating;
    BOOL library;
    BOOL spotlight;
    BOOL navigation;
    BOOL diagnostics;
} I27GSConfig;

static inline I27GSConfig I27GSDefaultConfig(void) {
    I27GSConfig config = {NO, YES, YES, YES, YES, YES, NO};
    return config;
}

static inline BOOL I27GSFail(NSError **error, NSInteger code, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"iOS27Animations.SystemGlassConfiguration"
        code:code userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}

static inline BOOL I27GSDecodeBoolean(id value, BOOL *outValue) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    double number = [value doubleValue];
    if (!isfinite(number) || (number != 0.0 && number != 1.0)) return NO;
    if (outValue) *outValue = (number == 1.0);
    return YES;
}

static inline BOOL I27GSTrustedOwner(uid_t owner) {
    return owner == 0 || owner == 501 || owner == geteuid();
}

static inline BOOL I27GSDecodeSnapshotConfig(NSData *data, I27GSConfig *outConfig, NSString **outExclude) {
    if (!data.length || data.length > 16384) return NO;
    id envelope = [NSPropertyListSerialization propertyListWithData:data
        options:NSPropertyListImmutable format:NULL error:NULL];
    if (![envelope isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *dict = (NSDictionary *)envelope;
    NSUInteger count = dict.count;
    if (count < 2 || count > 9) return NO;
    NSSet<NSString *> *allowed = [NSSet setWithObjects:
        @"Schema", I27GSEnabledKey, I27GSSearchKey, I27GSFloatingKey,
        I27GSLibraryKey, I27GSSpotlightKey, I27GSNavigationKey,
        I27GSDiagnosticsKey, I27GSExcludeKey, nil];
    for (id key in dict) {
        if (![key isKindOfClass:NSString.class] || ![allowed containsObject:(NSString *)key]) {
            return NO;
        }
    }
    id schema = dict[@"Schema"];
    if (![schema isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)schema) == CFBooleanGetTypeID() ||
        [schema doubleValue] != 1.0) return NO;
    I27GSConfig parsed = I27GSDefaultConfig();
    if (!I27GSDecodeBoolean(dict[I27GSEnabledKey], &parsed.enabled)) return NO;
    id search = dict[I27GSSearchKey];
    if (search && !I27GSDecodeBoolean(search, &parsed.search)) return NO;
    id floating = dict[I27GSFloatingKey];
    if (floating && !I27GSDecodeBoolean(floating, &parsed.floating)) return NO;
    id library = dict[I27GSLibraryKey];
    if (library && !I27GSDecodeBoolean(library, &parsed.library)) return NO;
    id spotlight = dict[I27GSSpotlightKey];
    if (spotlight && !I27GSDecodeBoolean(spotlight, &parsed.spotlight)) return NO;
    id navigation = dict[I27GSNavigationKey];
    if (navigation && !I27GSDecodeBoolean(navigation, &parsed.navigation)) return NO;
    id diagnostics = dict[I27GSDiagnosticsKey];
    if (diagnostics && !I27GSDecodeBoolean(diagnostics, &parsed.diagnostics)) return NO;
    NSString *exclude = @"";
    id rawExclude = dict[I27GSExcludeKey];
    if (rawExclude) {
        if (![rawExclude isKindOfClass:NSString.class]) return NO;
        NSString *str = (NSString *)rawExclude;
        if (str.length > 4096) return NO;
        exclude = [str copy];
    }
    if (outConfig) *outConfig = parsed;
    if (outExclude) *outExclude = exclude;
    return YES;
}

static inline BOOL I27GSReadSnapshotConfig(I27GSConfig *outConfig, NSString **outExclude) {
    if (outConfig) *outConfig = I27GSDefaultConfig();
    if (outExclude) *outExclude = @"";
    int fd = open(I27GSConfigurationPath.fileSystemRepresentation,
                  O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return NO;
    struct stat status;
    BOOL safe = fstat(fd, &status) == 0 && S_ISREG(status.st_mode) &&
        status.st_nlink <= 1 && I27GSTrustedOwner(status.st_uid) &&
        !(status.st_mode & 0022) && status.st_size > 0 && status.st_size <= 16384;
    unsigned char bytes[16385];
    size_t length = 0;
    while (safe && length < sizeof(bytes)) {
        ssize_t count = read(fd, bytes + length, sizeof(bytes) - length);
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { safe = NO; break; }
        if (count == 0) break;
        length += (size_t)count;
    }
    close(fd);
    if (!safe || !length || length > 16384) return NO;
    I27GSConfig parsed = I27GSDefaultConfig();
    NSString *exclude = @"";
    if (!I27GSDecodeSnapshotConfig([NSData dataWithBytes:bytes length:length], &parsed, &exclude)) return NO;
    if (outConfig) *outConfig = parsed;
    if (outExclude) *outExclude = exclude;
    return YES;
}

static inline NSString *I27GSImageRoot(const void *anchor) {
    Dl_info image;
    memset(&image, 0, sizeof(image));
    if (!dladdr(anchor, &image) || !image.dli_fname) return nil;
    char resolved[PATH_MAX] = {0};
    NSString *path = [NSString stringWithUTF8String:
        realpath(image.dli_fname, resolved) ?: image.dli_fname];
    for (NSString *marker in @[@"/Library/MobileSubstrate/DynamicLibraries/",
            @"/usr/lib/TweakInject/", @"/Library/PreferenceBundles/"]) {
        NSRange range = [path rangeOfString:marker options:NSBackwardsSearch];
        if (range.location != NSNotFound) return [path substringToIndex:range.location];
    }
    return nil;
}

static inline int I27GSAcquireReadAccess(void) {
    typedef int (*ApplyProfile)(const char *);
    static ApplyProfile apply;
    static void *handle;
    @synchronized (NSBundle.class) {
        if (!apply) apply = (ApplyProfile)dlsym(RTLD_DEFAULT, "libSandy_applyProfile");
        if (!apply) {
            NSString *root = I27GSImageRoot((const void *)&I27GSAcquireReadAccess);
            if (!handle && root) {
                NSString *library = [root stringByAppendingString:@"/usr/lib/libsandy.dylib"];
                handle = dlopen(library.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
            }
            if (!handle) handle = dlopen("/usr/lib/libsandy.dylib", RTLD_NOW | RTLD_LOCAL);
            if (handle) apply = (ApplyProfile)dlsym(handle, "libSandy_applyProfile");
        }
        return apply ? apply("SystemGlass_ReadConfig") : -1;
    }
}

static inline BOOL I27GSIsPublisher(void) {
    return [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"];
}

static inline BOOL I27GSWriteSnapshotConfig(I27GSConfig config, NSString *exclude, NSError **error) {
    NSString *parent = I27GSConfigurationPath.stringByDeletingLastPathComponent;
    NSString *leaf = I27GSConfigurationPath.lastPathComponent;
    if (mkdir(parent.fileSystemRepresentation, 0755) != 0 && errno != EEXIST)
        return I27GSFail(error, errno, @"cannot-create-snapshot-directory");
    int directory = open(parent.fileSystemRepresentation,
                         O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    if (directory < 0) return I27GSFail(error, errno, @"unsafe-or-unavailable-snapshot-directory");
    struct stat status;
    if (fstat(directory, &status) != 0 || !S_ISDIR(status.st_mode) ||
        !I27GSTrustedOwner(status.st_uid) || (status.st_mode & 0022)) {
        close(directory);
        return I27GSFail(error, 1, @"unsafe-snapshot-directory");
    }
    int existing = fstatat(directory, leaf.fileSystemRepresentation, &status, AT_SYMLINK_NOFOLLOW);
    if ((existing != 0 && errno != ENOENT) ||
        (existing == 0 && (!S_ISREG(status.st_mode) || status.st_nlink != 1 ||
                          !I27GSTrustedOwner(status.st_uid)))) {
        close(directory);
        return I27GSFail(error, 2, @"unsafe-snapshot-target");
    }
    NSString *cleanExclude = [exclude isKindOfClass:NSString.class] ? exclude : @"";
    if (cleanExclude.length > 4096) cleanExclude = [cleanExclude substringToIndex:4096];
    NSDictionary *payload = @{
        @"Schema": @1,
        I27GSEnabledKey: @(config.enabled),
        I27GSSearchKey: @(config.search),
        I27GSFloatingKey: @(config.floating),
        I27GSLibraryKey: @(config.library),
        I27GSSpotlightKey: @(config.spotlight),
        I27GSNavigationKey: @(config.navigation),
        I27GSDiagnosticsKey: @(config.diagnostics),
        I27GSExcludeKey: cleanExclude,
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:payload
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    if (!data) { close(directory); return NO; }
    NSString *temporary = [NSString stringWithFormat:@".%@.%@.tmp", leaf, NSUUID.UUID.UUIDString];
    int fd = openat(directory, temporary.fileSystemRepresentation,
                    O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) {
        int failure = errno;
        close(directory);
        return I27GSFail(error, failure, @"cannot-create-snapshot-temporary");
    }
    int failure = 0;
    const unsigned char *bytes = (const unsigned char *)data.bytes;
    size_t offset = 0;
    while (offset < data.length) {
        ssize_t count = write(fd, bytes + offset, data.length - offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) { failure = count < 0 ? errno : EIO; break; }
        offset += (size_t)count;
    }
    if (!failure && fchmod(fd, 0644) != 0) failure = errno;
    if (!failure && fsync(fd) != 0) failure = errno;
    if (close(fd) != 0 && !failure) failure = errno;
    if (!failure && renameat(directory, temporary.fileSystemRepresentation,
                             directory, leaf.fileSystemRepresentation) != 0) failure = errno;
    if (failure) {
        unlinkat(directory, temporary.fileSystemRepresentation, 0);
        close(directory);
        return I27GSFail(error, failure, @"cannot-commit-snapshot");
    }
    (void)fsync(directory);
    close(directory);
    return YES;
}

static inline BOOL I27GSPublishConfig(I27GSConfig config, NSString *exclude, NSError **error) {
    if (error) *error = nil;
    if (!I27GSIsPublisher()) return I27GSFail(error, 3, @"publisher-not-authorized");
    if (!I27GSWriteSnapshotConfig(config, exclude, error)) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)I27GSChanged, NULL, NULL, YES);
    return YES;
}

static inline BOOL I27GSSavedDictionaryFromImage(NSDictionary **outDictionary, NSError **error) {
    if (outDictionary) *outDictionary = nil;
    NSString *root = I27GSImageRoot((const void *)&I27GSSavedDictionaryFromImage);
    if (!root) return YES;
    NSString *path = [root stringByAppendingFormat:
        @"/var/mobile/Library/Preferences/%@.plist", I27GSDomain];
    struct stat status;
    if (lstat(path.fileSystemRepresentation, &status) != 0) {
        if (errno == ENOENT) return YES;
        return I27GSFail(error, errno, @"saved-preferences-unavailable");
    }
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:error];
    if (!data) return NO;
    id dictionary = [NSPropertyListSerialization propertyListWithData:data
        options:NSPropertyListImmutable format:NULL error:error];
    if (![dictionary isKindOfClass:NSDictionary.class])
        return I27GSFail(error, 4, @"invalid-saved-preferences");
    if (outDictionary) *outDictionary = (NSDictionary *)dictionary;
    return YES;
}

static inline BOOL I27GSReadSavedBoolKey(NSDictionary *imageDict, NSString *key, BOOL defaultVal, BOOL *outValue, NSError **error) {
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(
        (__bridge CFStringRef)key, (__bridge CFStringRef)I27GSDomain));
    if (!value && imageDict) value = imageDict[key];
    BOOL flag = defaultVal;
    if (value && !I27GSDecodeBoolean(value, &flag))
        return I27GSFail(error, 6, @"invalid-saved-systemglass-value");
    if (outValue) *outValue = flag;
    return YES;
}

static inline BOOL I27GSPublishSavedPreference(NSError **error) {
    if (error) *error = nil;
    if (!I27GSIsPublisher()) return I27GSFail(error, 3, @"publisher-not-authorized");
    if (!CFPreferencesAppSynchronize((__bridge CFStringRef)I27GSDomain))
        return I27GSFail(error, 5, @"saved-preferences-synchronize-failed");
    NSDictionary *imageDict = nil;
    if (!I27GSSavedDictionaryFromImage(&imageDict, error)) return NO;
    I27GSConfig cfg = I27GSDefaultConfig();
    if (!I27GSReadSavedBoolKey(imageDict, I27GSEnabledKey, NO, &cfg.enabled, error)) return NO;
    if (!I27GSReadSavedBoolKey(imageDict, I27GSSearchKey, YES, &cfg.search, error)) return NO;
    if (!I27GSReadSavedBoolKey(imageDict, I27GSFloatingKey, YES, &cfg.floating, error)) return NO;
    if (!I27GSReadSavedBoolKey(imageDict, I27GSLibraryKey, YES, &cfg.library, error)) return NO;
    if (!I27GSReadSavedBoolKey(imageDict, I27GSSpotlightKey, YES, &cfg.spotlight, error)) return NO;
    if (!I27GSReadSavedBoolKey(imageDict, I27GSNavigationKey, YES, &cfg.navigation, error)) return NO;
    if (!I27GSReadSavedBoolKey(imageDict, I27GSDiagnosticsKey, NO, &cfg.diagnostics, error)) return NO;
    id rawExclude = CFBridgingRelease(CFPreferencesCopyAppValue(
        (__bridge CFStringRef)I27GSExcludeKey, (__bridge CFStringRef)I27GSDomain));
    if (!rawExclude && imageDict) rawExclude = imageDict[I27GSExcludeKey];
    NSString *exclude = [rawExclude isKindOfClass:NSString.class] ? (NSString *)rawExclude : @"";
    return I27GSPublishConfig(cfg, exclude, error);
}
