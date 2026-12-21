// Native macOS Foundation harness: production algorithms are included unchanged.
// Only filesystem/domain locations, notification observation, and syscall faults
// are test seams. CFPreferences, plist parsing and all snapshot IO are real.
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int checks, notifications;
#ifndef CG27TB_TEST_NO_SANDY
static int grants;
#endif
static BOOL notifiedValue;
static BOOL failWrite, failMode, failSync, failRename, interruptWrite, shortWrite;
#define REQUIRE(x) do { ++checks; if (!(x)) { fprintf(stderr, "FAIL %s:%d %s\n", __FILE__, __LINE__, #x); abort(); } } while (0)
static inline BOOL CG27TBReadSnapshot(BOOL *outValue);

#ifndef CG27TB_TEST_NO_SANDY
// Exported main-image shim is resolved by the production dlsym path, not linked.
__attribute__((visibility("default"))) int libSandy_applyProfile(const char *profile) {
    REQUIRE(profile && strcmp(profile, "TabBar_ReadConfig") == 0);
    ++grants;
    return 27;
}
#else
static void *TBMissingSymbol(void *handle, const char *name) {
    (void)handle;
    REQUIRE(strcmp(name, "libSandy_applyProfile") == 0);
    return NULL;
}
static void *TBMissingLibrary(const char *name, int flags) {
    (void)flags;
    REQUIRE(name && strstr(name, "/usr/lib/libsandy.dylib"));
    return NULL;
}
#define dlsym TBMissingSymbol
#define dlopen TBMissingLibrary
#endif

static void TBObservePost(CFNotificationCenterRef center, CFStringRef name,
                          const void *object, CFDictionaryRef info, Boolean immediate) {
    REQUIRE(CFEqual(name, CFSTR("com.ning.ios2627anims/changed")));
    REQUIRE(CG27TBReadSnapshot(&notifiedValue));
    struct stat status;
    REQUIRE(lstat([CG27TB_TEST_CONFIGURATION_PATH fileSystemRepresentation], &status) == 0);
    REQUIRE((status.st_mode & 0777) == 0644);
    ++notifications;
    CFNotificationCenterPostNotification(center, name, object, info, immediate);
}
static ssize_t TBFaultWrite(int fd, const void *bytes, size_t length) {
    if (interruptWrite) { interruptWrite = NO; errno = EINTR; return -1; }
    if (failWrite) { errno = ENOSPC; return -1; }
    if (shortWrite && length > 3) length = 3;
    return write(fd, bytes, length);
}
static int TBFaultMode(int fd, mode_t mode) {
    if (failMode) { errno = EPERM; return -1; }
    return fchmod(fd, mode);
}
static int TBFaultSync(int fd) {
    if (failSync) { errno = EIO; return -1; }
    return fsync(fd);
}
static int TBFaultRename(int from, const char *source, int to, const char *target) {
    if (failRename) { errno = EPERM; return -1; }
    return renameat(from, source, to, target);
}
#define CFNotificationCenterPostNotification TBObservePost
#define write TBFaultWrite
#define fchmod TBFaultMode
#define fsync TBFaultSync
#define renameat TBFaultRename
#import "shared/TabBarConfiguration.h"
#undef CFNotificationCenterPostNotification
#undef write
#undef fchmod
#undef fsync
#undef renameat
#ifdef CG27TB_TEST_NO_SANDY
#undef dlsym
#undef dlopen
#endif

static void removeSnapshot(void) {
    REQUIRE(unlink(CG27TBConfigurationPath.fileSystemRepresentation) == 0 || errno == ENOENT);
}
static NSData *encoded(id envelope, NSPropertyListFormat format) {
    return [NSPropertyListSerialization dataWithPropertyList:envelope format:format options:0 error:NULL];
}
static void put(NSData *data) {
    removeSnapshot();
    REQUIRE([data writeToFile:CG27TBConfigurationPath options:0 error:NULL]);
    REQUIRE(chmod(CG27TBConfigurationPath.fileSystemRepresentation, 0644) == 0);
}
static void expectClosed(void) {
    BOOL value = YES;
    REQUIRE(!CG27TBReadSnapshot(&value) && !value);
    REQUIRE(!CG27TBReadSnapshot(NULL));
}
static void acquire(void) {
#ifndef CG27TB_TEST_NO_SANDY
    int before = grants;
    REQUIRE(CG27TBAcquireReadAccess() == 27 && grants == before + 1);
#else
    REQUIRE(CG27TBAcquireReadAccess() == -1);
#endif
}
static void setSaved(id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)CG27TBKey,
        (__bridge CFPropertyListRef)value, (__bridge CFStringRef)CG27TBDomain);
    REQUIRE(CFPreferencesAppSynchronize((__bridge CFStringRef)CG27TBDomain));
}
static void assertNoTemporaries(void) {
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:
                            CG27TBConfigurationPath.stringByDeletingLastPathComponent error:NULL])
        REQUIRE(![name hasSuffix:@".tmp"]);
}

static void unitTests(void) {
    REQUIRE(CG27TBIsPublisher());
    REQUIRE([CG27TBKey isEqualToString:@"TabBarEnabled"]);
    BOOL value = YES;
    REQUIRE(!CG27TBDecodeBoolean(nil, &value) && value);
    for (id invalid in @[@"1", @"true", @[], @{}, NSNull.null, @2, @(-1), @0.5,
                         @(NAN), @(INFINITY), @(-INFINITY)]) {
        REQUIRE(!CG27TBDecodeBoolean(invalid, &value) && value);
    }
    for (NSNumber *valid in @[@NO, @YES, @0, @1, @0.0, @1.0]) {
        REQUIRE(CG27TBDecodeBoolean(valid, &value) && value == valid.boolValue);
        REQUIRE(CG27TBDecodeBoolean(valid, NULL));
    }
    acquire(); acquire(); acquire();
    removeSnapshot(); expectClosed();
    for (id invalid in @[@[], @{}, @{@"Schema":@1}, @{@"TabBarEnabled":@YES},
            @{@"Schema":@2, @"TabBarEnabled":@YES}, @{@"Schema":@YES, @"TabBarEnabled":@YES},
            @{@"Schema":@"1", @"TabBarEnabled":@YES}, @{@"Schema":@1, @"TabBarEnabled":@2},
            @{@"Schema":@1, @"TabBarEnabled":@"true"},
            @{@"Schema":@1, @"TabBarEnabled":@YES, @"Extra":@1}]) {
        put(encoded(invalid, NSPropertyListBinaryFormat_v1_0)); expectClosed();
    }
    put([@"broken" dataUsingEncoding:NSUTF8StringEncoding]); expectClosed();
    put(NSData.data); expectClosed();
    put([NSMutableData dataWithLength:4097]); expectClosed();
    for (NSNumber *state in @[@NO, @YES]) {
        for (NSNumber *format in @[@(NSPropertyListXMLFormat_v1_0), @(NSPropertyListBinaryFormat_v1_0)]) {
            put(encoded(@{@"Schema":@1, CG27TBKey:state}, format.unsignedIntegerValue));
            value = !state.boolValue;
            REQUIRE(CG27TBReadSnapshot(&value) && value == state.boolValue);
            CG27TBConfig cfg = {YES, YES, YES, 0};
            REQUIRE(CG27TBReadSnapshotConfig(&cfg) && cfg.enabled == state.boolValue &&
                    !cfg.standaloneSearch && !cfg.adaptiveWidth);
        }
    }
    put(encoded(@{@"Schema":@1, CG27TBKey:@YES, CG27TBStandaloneSearchKey:@YES, CG27TBAdaptiveWidthKey:@NO},
                NSPropertyListBinaryFormat_v1_0));
    {
        CG27TBConfig cfg = CG27TBDefaultConfig();
        REQUIRE(CG27TBReadSnapshotConfig(&cfg) && cfg.enabled && cfg.standaloneSearch && !cfg.adaptiveWidth);
    }
    put(encoded(@{@"Schema":@1, CG27TBKey:@YES, CG27TBStandaloneSearchKey:@"yes"},
                NSPropertyListBinaryFormat_v1_0));
    expectClosed();
    NSError *error = [NSError errorWithDomain:@"stale" code:1 userInfo:nil];
    mode_t mask = umask(0077);
    REQUIRE(CG27TBPublishValue(YES, &error) && !error && notifiedValue);
    umask(mask);
    REQUIRE(CG27TBReadSnapshot(&value) && value);
    REQUIRE(chmod(CG27TBConfigurationPath.fileSystemRepresentation, 0600) == 0);
    REQUIRE(CG27TBPublishValue(YES, &error) && !error && notifiedValue);
    REQUIRE(chmod(CG27TBConfigurationPath.fileSystemRepresentation, 0666) == 0);
    expectClosed();
    REQUIRE(CG27TBPublishValue(NO, &error) && !error && !notifiedValue);
    REQUIRE(CG27TBReadSnapshot(&value) && !value);
    // An already-open reader keeps an immutable complete old inode across rename.
    int oldFD = open(CG27TBConfigurationPath.fileSystemRepresentation, O_RDONLY);
    REQUIRE(oldFD >= 0);
    struct stat before, after;
    REQUIRE(fstat(oldFD, &before) == 0);
    REQUIRE(CG27TBPublishValue(YES, NULL));
    REQUIRE(stat(CG27TBConfigurationPath.fileSystemRepresentation, &after) == 0);
    REQUIRE(before.st_ino != after.st_ino);
    unsigned char bytes[4096]; ssize_t length = read(oldFD, bytes, sizeof(bytes));
    close(oldFD);
    REQUIRE(length > 0);
    REQUIRE(CG27TBDecodeSnapshot([NSData dataWithBytes:bytes length:(NSUInteger)length], &value) && !value);
    // Every pre-commit failure preserves the old snapshot and emits no Darwin event.
    BOOL *faults[] = {&failWrite, &failMode, &failSync, &failRename};
    for (size_t i = 0; i < sizeof(faults) / sizeof(faults[0]); ++i) {
        int posted = notifications;
        NSData *previous = [NSData dataWithContentsOfFile:CG27TBConfigurationPath];
        *faults[i] = YES; error = nil;
        REQUIRE(!CG27TBPublishValue(NO, &error) && error);
        *faults[i] = NO;
        REQUIRE(notifications == posted);
        REQUIRE([previous isEqualToData:[NSData dataWithContentsOfFile:CG27TBConfigurationPath]]);
        REQUIRE(CG27TBReadSnapshot(&value) && value);
        assertNoTemporaries();
    }
    interruptWrite = YES; shortWrite = YES;
    REQUIRE(CG27TBPublishValue(NO, NULL));
    shortWrite = NO;
    REQUIRE(CG27TBReadSnapshot(&value) && !value);

    NSString *target = [CG27TBConfigurationPath.stringByDeletingLastPathComponent
                       stringByAppendingPathComponent:@"unrelated.plist"];
    NSData *sentinel = [@"do-not-touch" dataUsingEncoding:NSUTF8StringEncoding];
    REQUIRE([sentinel writeToFile:target atomically:YES]);
    removeSnapshot();
    REQUIRE(symlink(target.fileSystemRepresentation, CG27TBConfigurationPath.fileSystemRepresentation) == 0);
    expectClosed();
    int posted = notifications; error = nil;
    REQUIRE(!CG27TBPublishValue(YES, &error) && error && notifications == posted);
    REQUIRE([sentinel isEqualToData:[NSData dataWithContentsOfFile:target]]);
    removeSnapshot();
    REQUIRE(CG27TBPublishValue(YES, NULL));
    NSString *alias = [target stringByAppendingString:@".hardlink"];
    REQUIRE(link(CG27TBConfigurationPath.fileSystemRepresentation, alias.fileSystemRepresentation) == 0);
    expectClosed();
    REQUIRE(!CG27TBPublishValue(NO, NULL));
    REQUIRE(unlink(alias.fileSystemRepresentation) == 0);
    removeSnapshot();
    REQUIRE(mkfifo(CG27TBConfigurationPath.fileSystemRepresentation, 0644) == 0);
    expectClosed(); REQUIRE(!CG27TBPublishValue(YES, NULL)); removeSnapshot();
    REQUIRE(mkdir(CG27TBConfigurationPath.fileSystemRepresentation, 0755) == 0);
    expectClosed(); REQUIRE(!CG27TBPublishValue(YES, NULL));
    REQUIRE(rmdir(CG27TBConfigurationPath.fileSystemRepresentation) == 0);

    NSString *parent = CG27TBConfigurationPath.stringByDeletingLastPathComponent;
    NSString *moved = [parent stringByAppendingString:@".moved"];
    REQUIRE(rename(parent.fileSystemRepresentation, moved.fileSystemRepresentation) == 0);
    REQUIRE(symlink(moved.fileSystemRepresentation, parent.fileSystemRepresentation) == 0);
    REQUIRE(!CG27TBPublishValue(YES, NULL));
    REQUIRE(unlink(parent.fileSystemRepresentation) == 0);
    REQUIRE(rename(moved.fileSystemRepresentation, parent.fileSystemRepresentation) == 0);
    REQUIRE(chmod(parent.fileSystemRepresentation, 0777) == 0);
    REQUIRE(!CG27TBPublishValue(YES, NULL));
    REQUIRE(chmod(parent.fileSystemRepresentation, 0755) == 0);
    REQUIRE(unlink(target.fileSystemRepresentation) == 0);
    REQUIRE(CG27TBPublishValue(NO, NULL));
    assertNoTemporaries();
    printf("PASS %d native production-header assertions (IO, schema, faults, notify ordering)\n", checks);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        REQUIRE(argc >= 2);
        NSString *command = @(argv[1]);
        if ([command isEqualToString:@"unit"]) { unitTests(); return 0; }
        if ([command isEqualToString:@"save"] || [command isEqualToString:@"save-invalid"] ||
            [command isEqualToString:@"clear-pref"]) {
            REQUIRE(CG27TBIsPublisher());
            id saved = [command isEqualToString:@"clear-pref"] ? nil :
                ([command isEqualToString:@"save-invalid"] ? (id)@"not-a-boolean" : (id)@(argc == 3 && !strcmp(argv[2], "1")));
            setSaved(saved);
        } else if ([command isEqualToString:@"republish"] ||
                   [command isEqualToString:@"republish-fails"]) {
            NSError *error = nil;
            BOOL ok = CG27TBPublishSavedPreference(&error);
            if ([command isEqualToString:@"republish-fails"]) REQUIRE(!ok && error && !notifications);
            else REQUIRE(ok && !error && notifications == 1);
        } else if ([command isEqualToString:@"write"]) {
            REQUIRE(argc == 3);
            REQUIRE(CG27TBPublishValue(!strcmp(argv[2], "1"), NULL));
            REQUIRE(notifications == 1);
        } else if ([command isEqualToString:@"unauthorized"]) {
            REQUIRE(!CG27TBIsPublisher());
            NSError *error = nil;
            REQUIRE(!CG27TBPublishValue(YES, &error) && error);
            error = nil;
            REQUIRE(!CG27TBPublishSavedPreference(&error) && error && !notifications);
        } else if ([command isEqualToString:@"read"] ||
                   [command isEqualToString:@"closed"] || [command isEqualToString:@"poison-read"]) {
            // A foreign process can have a contradictory cfprefsd value: ignore it.
            if ([command isEqualToString:@"poison-read"]) setSaved(@YES);
            acquire();
            if (![command isEqualToString:@"read"]) expectClosed();
            else {
                REQUIRE(argc == 3);
                BOOL value = !(!strcmp(argv[2], "1"));
                REQUIRE(CG27TBReadSnapshot(&value) && value == !strcmp(argv[2], "1"));
            }
        } else if ([command isEqualToString:@"stress-write"]) {
            for (int i = 0; i < 200; ++i) REQUIRE(CG27TBPublishValue((BOOL)(i & 1), NULL));
        } else if ([command isEqualToString:@"stress-read"]) {
            for (int i = 0; i < 1000; ++i) {
                acquire(); BOOL value = NO;
                REQUIRE(CG27TBReadSnapshot(&value));
            }
        } else {
            fprintf(stderr, "unknown test command\n"); return 2;
        }
    }
    return 0;
}
