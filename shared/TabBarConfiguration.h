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

// These two compile-time seams are exclusively for the native Foundation harness.
// No environment/path override exists in a production build.
#if defined(CG27TB_TESTING)
#if !defined(CG27TB_TEST_CONFIGURATION_PATH) || !defined(CG27TB_TEST_DOMAIN)
#error Native tests must supply an isolated snapshot path and preferences domain.
#endif
static NSString *const CG27TBConfigurationPath = CG27TB_TEST_CONFIGURATION_PATH;
static NSString *const CG27TBDomain = CG27TB_TEST_DOMAIN;
#else
static NSString *const CG27TBConfigurationPath = @"/var/mobile/Library/Accessibility/iOS27Animations-tabbar.plist";
static NSString *const CG27TBDomain = @"com.ning.ios2627anims";
#endif
static NSString *const CG27TBChanged = @"com.ning.ios2627anims/changed";
static NSString *const CG27TBKey = @"TabBarEnabled";
static NSString *const CG27TBStandaloneSearchKey = @"TabBarStandaloneSearchEnabled";
static NSString *const CG27TBAdaptiveWidthKey = @"TabBarAdaptiveWidthEnabled";

static NSString *const CG27TBHiddenMaskKey = @"TabBarHiddenMask";
static NSString *const CG27TBHideMasterKey = @"TabBarHideButtonsEnabled";
enum { CG27TBHiddenMaskAll = 0x0FFFu };

static inline NSArray<NSString *> *CG27TBHiddenKeys(void) {
    return @[@"TabBarHidePDDVideo", @"TabBarHideTaobaoVideo", @"TabBarHideJDGuang", @"TabBarHideMeituanVideo", @"TabBarHideMeituanXiaotuan", @"TabBarHideCTXingboke", @"TabBarHideSodaDouyin", @"TabBarHideXGrok", @"TabBarHideTencentShort", @"TabBarHideTencentShop", @"TabBarHideHongguoMall", @"TabBarHideTongchengWelfare"];
}

typedef struct {
    BOOL enabled;
    BOOL standaloneSearch;
    BOOL adaptiveWidth;
    uint32_t hiddenTabMask;
} CG27TBConfig;

static inline CG27TBConfig CG27TBDefaultConfig(void) {
    CG27TBConfig config = {NO, YES, NO, CG27TBHiddenMaskAll};
    return config;
}

static inline BOOL CG27TBFail(NSError **error, NSInteger code, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"iOS27Animations.TabBarConfiguration"
        code:code userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}

// Do not accept strings, arbitrary truthy objects, fractions, NaN, or infinity.
// On invalid input the decoder leaves the caller's value untouched.
static inline BOOL CG27TBDecodeBoolean(id value, BOOL *outValue) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    double number = [value doubleValue];
    if (!isfinite(number) || (number != 0.0 && number != 1.0)) return NO;
    if (outValue) *outValue = (number == 1.0);
    return YES;
}

static inline BOOL CG27TBTrustedOwner(uid_t owner) {
    return owner == 0 || owner == 501 || owner == geteuid();
}

static inline BOOL CG27TBDecodeSnapshotConfig(NSData *data, CG27TBConfig *outConfig) {
    if (!data.length || data.length > 4096) return NO;
    id envelope = [NSPropertyListSerialization propertyListWithData:data
        options:NSPropertyListImmutable format:NULL error:NULL];
    if (![envelope isKindOfClass:NSDictionary.class]) return NO;
    NSDictionary *dict = (NSDictionary *)envelope;
    NSUInteger count = dict.count;
    if (count < 2 || count > 5) return NO;
    for (id key in dict) {
        if (![key isKindOfClass:NSString.class]) return NO;
        NSString *name = (NSString *)key;
        if (![name isEqualToString:@"Schema"] &&
            ![name isEqualToString:CG27TBKey] &&
            ![name isEqualToString:CG27TBStandaloneSearchKey] &&
            ![name isEqualToString:CG27TBAdaptiveWidthKey] &&
            ![name isEqualToString:CG27TBHiddenMaskKey]) {
            return NO;
        }
    }
    id schema = dict[@"Schema"];
    if (![schema isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)schema) == CFBooleanGetTypeID() ||
        [schema doubleValue] != 1.0) return NO;
    CG27TBConfig parsed = CG27TBDefaultConfig();
    if (!CG27TBDecodeBoolean(dict[CG27TBKey], &parsed.enabled)) return NO;
    id standalone = dict[CG27TBStandaloneSearchKey];
    if (standalone && !CG27TBDecodeBoolean(standalone, &parsed.standaloneSearch)) return NO;
    id adaptive = dict[CG27TBAdaptiveWidthKey];
    if (adaptive && !CG27TBDecodeBoolean(adaptive, &parsed.adaptiveWidth)) return NO;
    id hidden = dict[CG27TBHiddenMaskKey];
    if (hidden) {
        if (![hidden isKindOfClass:NSNumber.class] ||
            CFGetTypeID((__bridge CFTypeRef)hidden) == CFBooleanGetTypeID()) return NO;
        double value = [hidden doubleValue];
        if (!isfinite(value) || value < 0 || value > CG27TBHiddenMaskAll || floor(value) != value) return NO;
        parsed.hiddenTabMask = (uint32_t)value;
    }
    if (outConfig) *outConfig = parsed;
    return YES;
}

static inline BOOL CG27TBDecodeSnapshot(NSData *data, BOOL *outValue) {
    CG27TBConfig parsed = CG27TBDefaultConfig();
    if (!CG27TBDecodeSnapshotConfig(data, &parsed)) return NO;
    if (outValue) *outValue = parsed.enabled;
    return YES;
}

// Consumer: one exact file, never cfprefsd, never Settings' plist or a cached ON.
// Do not open/stat the parent directory: the sandbox profile grants ONLY this file.
static inline BOOL CG27TBReadSnapshotConfig(CG27TBConfig *outConfig) {
    if (outConfig) *outConfig = CG27TBDefaultConfig();
    int fd = open(CG27TBConfigurationPath.fileSystemRepresentation,
                  O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return NO;
    struct stat status;
    // A trusted old inode may have link count zero after atomic replacement;
    // it is still a complete immutable snapshot. Reject extra hard links (>1).
    BOOL safe = fstat(fd, &status) == 0 && S_ISREG(status.st_mode) &&
        status.st_nlink <= 1 && CG27TBTrustedOwner(status.st_uid) &&
        !(status.st_mode & 0022) && status.st_size > 0 && status.st_size <= 4096;
    unsigned char bytes[4097];
    size_t length = 0;
    while (safe && length < sizeof(bytes)) {
        ssize_t count = read(fd, bytes + length, sizeof(bytes) - length);
        if (count < 0 && errno == EINTR) continue;
        if (count < 0) { safe = NO; break; }
        if (count == 0) break;
        length += (size_t)count;
    }
    close(fd);
    if (!safe || !length || length > 4096) return NO;
    CG27TBConfig parsed = CG27TBDefaultConfig();
    if (!CG27TBDecodeSnapshotConfig([NSData dataWithBytes:bytes length:length], &parsed)) return NO;
    if (outConfig) *outConfig = parsed;
    return YES;
}

static inline BOOL CG27TBReadSnapshot(BOOL *outValue) {
    if (outValue) *outValue = NO;
    CG27TBConfig parsed = CG27TBDefaultConfig();
    if (!CG27TBReadSnapshotConfig(&parsed)) return NO;
    if (outValue) *outValue = parsed.enabled;
    return YES;
}

// realpath is essential for RootHide's actual jbroot (not a guessed /var/jb).
// Used only for locating libsandy and the trusted Settings publisher's own plist;
// it never supplies an alternative consumer snapshot path.
static inline NSString *CG27TBImageRoot(const void *anchor) {
    Dl_info image = {0};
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

// Call on EVERY runtime reload, before CG27TBReadSnapshot, even after a failed grant.
// No hard link-time dependency: an already loaded libSandy/shim takes precedence.
static inline int CG27TBAcquireReadAccess(void) {
    typedef int (*ApplyProfile)(const char *);
    static ApplyProfile apply;
    static void *handle;
    @synchronized (NSBundle.class) {
        if (!apply) apply = (ApplyProfile)dlsym(RTLD_DEFAULT, "libSandy_applyProfile");
        if (!apply) {
            NSString *root = CG27TBImageRoot((const void *)&CG27TBAcquireReadAccess);
            if (!handle && root) {
                NSString *library = [root stringByAppendingString:@"/usr/lib/libsandy.dylib"];
                handle = dlopen(library.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
            }
            if (!handle) handle = dlopen("/usr/lib/libsandy.dylib", RTLD_NOW | RTLD_LOCAL);
            if (handle) apply = (ApplyProfile)dlsym(handle, "libSandy_applyProfile");
        }
        return apply ? apply("TabBar_ReadConfig") : -1;
    }
}

static inline BOOL CG27TBIsPublisher(void) {
    return [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"];
}

// Publisher only. Keep the directory pinned, never follow a target/temp symlink,
// and finish data + 0644 permissions BEFORE the atomic same-directory rename.
static inline BOOL CG27TBWriteSnapshotConfig(CG27TBConfig config, NSError **error) {
    NSString *parent = CG27TBConfigurationPath.stringByDeletingLastPathComponent;
    NSString *leaf = CG27TBConfigurationPath.lastPathComponent;
    if (mkdir(parent.fileSystemRepresentation, 0755) != 0 && errno != EEXIST)
        return CG27TBFail(error, errno, @"cannot-create-snapshot-directory");
    int directory = open(parent.fileSystemRepresentation,
                         O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    if (directory < 0) return CG27TBFail(error, errno, @"unsafe-or-unavailable-snapshot-directory");
    struct stat status;
    if (fstat(directory, &status) != 0 || !S_ISDIR(status.st_mode) ||
        !CG27TBTrustedOwner(status.st_uid) || (status.st_mode & 0022)) {
        close(directory);
        return CG27TBFail(error, 1, @"unsafe-snapshot-directory");
    }
    int existing = fstatat(directory, leaf.fileSystemRepresentation, &status, AT_SYMLINK_NOFOLLOW);
    if ((existing != 0 && errno != ENOENT) ||
        (existing == 0 && (!S_ISREG(status.st_mode) || status.st_nlink != 1 ||
                          !CG27TBTrustedOwner(status.st_uid)))) {
        close(directory);
        return CG27TBFail(error, 2, @"unsafe-snapshot-target");
    }
    NSDictionary *payload = @{
        @"Schema": @1,
        CG27TBKey: @(config.enabled),
        CG27TBStandaloneSearchKey: @(config.standaloneSearch),
        CG27TBAdaptiveWidthKey: @(config.adaptiveWidth),
        CG27TBHiddenMaskKey: @(config.hiddenTabMask & CG27TBHiddenMaskAll),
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
        return CG27TBFail(error, failure, @"cannot-create-snapshot-temporary");
    }
    int failure = 0;
    const unsigned char *bytes = data.bytes;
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
        return CG27TBFail(error, failure, @"cannot-commit-snapshot");
    }
    // Atomicity is guaranteed by renameat; directory fsync is best effort on iOS.
    (void)fsync(directory);
    close(directory);
    return YES;
}

static inline BOOL CG27TBWriteSnapshot(BOOL enabled, NSError **error) {
    CG27TBConfig config = {enabled, NO, NO, CG27TBHiddenMaskAll};
    return CG27TBWriteSnapshotConfig(config, error);
}

static inline BOOL CG27TBPublishConfig(CG27TBConfig config, NSError **error) {
    if (error) *error = nil;
    if (!CG27TBIsPublisher()) return CG27TBFail(error, 3, @"publisher-not-authorized");
    if (!CG27TBWriteSnapshotConfig(config, error)) return NO;
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)CG27TBChanged, NULL, NULL, YES);
    return YES;
}

static inline BOOL CG27TBPublishValue(BOOL enabled, NSError **error) {
    CG27TBConfig config = {enabled, NO, NO, CG27TBHiddenMaskAll};
    return CG27TBPublishConfig(config, error);
}

// Settings only: RootHide's saved plist is relative to the resolved prefs image.
// A malformed persisted plist/value is an error, not a fallback to a stale cache.
static inline BOOL CG27TBSavedDictionaryFromImage(NSDictionary **outDictionary, NSError **error) {
    if (outDictionary) *outDictionary = nil;
    NSString *root = CG27TBImageRoot((const void *)&CG27TBSavedDictionaryFromImage);
    if (!root) return YES;
    NSString *path = [root stringByAppendingFormat:
        @"/var/mobile/Library/Preferences/%@.plist", CG27TBDomain];
    struct stat status;
    if (lstat(path.fileSystemRepresentation, &status) != 0) {
        if (errno == ENOENT) return YES;
        return CG27TBFail(error, errno, @"saved-preferences-unavailable");
    }
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:error];
    if (!data) return NO;
    id dictionary = [NSPropertyListSerialization propertyListWithData:data
        options:NSPropertyListImmutable format:NULL error:error];
    if (![dictionary isKindOfClass:NSDictionary.class])
        return CG27TBFail(error, 4, @"invalid-saved-preferences");
    if (outDictionary) *outDictionary = (NSDictionary *)dictionary;
    return YES;
}

static inline BOOL CG27TBReadSavedBoolKey(NSDictionary *imageDict, NSString *key, BOOL *outValue, NSError **error) {
    id value = imageDict ? imageDict[key] : nil;
    if (!value) value = CFBridgingRelease(CFPreferencesCopyAppValue(
        (__bridge CFStringRef)key, (__bridge CFStringRef)CG27TBDomain));
    BOOL flag = NO;
    if (value && !CG27TBDecodeBoolean(value, &flag))
        return CG27TBFail(error, 6, @"invalid-saved-tabbar-value");
    if (outValue) *outValue = flag;
    return YES;
}

// Used on Settings reconstruction/viewWillAppear. Missing saved keys mean default NO.
// Cross-App consumers cannot reach CFPreferences through either consumer API.
static inline BOOL CG27TBPublishSavedPreference(NSError **error) {
    if (error) *error = nil;
    if (!CG27TBIsPublisher()) return CG27TBFail(error, 3, @"publisher-not-authorized");
    if (!CFPreferencesAppSynchronize((__bridge CFStringRef)CG27TBDomain))
        return CG27TBFail(error, 5, @"saved-preferences-synchronize-failed");
    NSDictionary *imageDict = nil;
    if (!CG27TBSavedDictionaryFromImage(&imageDict, error)) return NO;
    BOOL enabled = NO;
    BOOL standaloneSearch = YES;
    BOOL adaptiveWidth = NO;
    if (!CG27TBReadSavedBoolKey(imageDict, CG27TBKey, &enabled, error)) return NO;
    if (!CG27TBReadSavedBoolKey(imageDict, CG27TBStandaloneSearchKey, &standaloneSearch, error)) return NO;
    if (!CG27TBReadSavedBoolKey(imageDict, CG27TBAdaptiveWidthKey, &adaptiveWidth, error)) return NO;
    uint32_t mask = CG27TBHiddenMaskAll;
    NSArray<NSString *> *keys = [CG27TBHiddenKeys() arrayByAddingObject:CG27TBHideMasterKey];
    for (NSUInteger i = 0; i < keys.count; i++) {
        NSString *key = keys[i];
        id value = imageDict[key] ?: CFBridgingRelease(CFPreferencesCopyAppValue(
            (__bridge CFStringRef)key, (__bridge CFStringRef)CG27TBDomain));
        BOOL hide = YES;
        if (value && !CG27TBDecodeBoolean(value, &hide))
            return CG27TBFail(error, 6, @"invalid-saved-hide-value");
        if (!hide) {
            if (i == keys.count - 1) mask = 0;
            else mask &= ~(1u << i);
        }
    }
    CG27TBConfig config = {enabled, standaloneSearch, adaptiveWidth, mask};
    return CG27TBPublishConfig(config, error);
}
