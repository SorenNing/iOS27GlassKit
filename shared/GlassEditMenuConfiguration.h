#pragma once
#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const I27EMDomain = @"com.ning.ios2627anims";
static NSString *const I27EMKey = @"GlassEditMenuEnabled";
static NSString *const I27EMChanged = @"com.ning.ios2627anims/glass-edit-menu-changed";
static NSString *const I27EMPath = @"/var/mobile/Library/Accessibility/iOS27Animations-editmenu.plist";

static inline BOOL I27EMRead(BOOL *enabled) {
    int fd = open(I27EMPath.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return NO;
    struct stat st;
    BOOL valid = fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_nlink <= 1 &&
        (st.st_uid == 0 || st.st_uid == 501) && !(st.st_mode & 0022);
    uint8_t bytes[5]; size_t length = 0;
    while (valid && length < sizeof(bytes)) {
        ssize_t n = read(fd, bytes + length, sizeof(bytes) - length);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) { valid = NO; break; }
        if (n == 0) break;
        length += (size_t)n;
    }
    close(fd);
    if (!valid || length != 4 || bytes[0] != 'E' || bytes[1] != '1' ||
        (bytes[2] != '0' && bytes[2] != '1') || bytes[3] != '\n') return NO;
    *enabled = bytes[2] == '1';
    return YES;
}

static inline BOOL I27EMPublish(BOOL enabled) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"]) return NO;
    BOOL saved;
    if (!I27EMRead(&saved) || saved != enabled) {
        NSString *parent = I27EMPath.stringByDeletingLastPathComponent;
        NSString *leaf = I27EMPath.lastPathComponent;
        if (mkdir(parent.fileSystemRepresentation, 0755) && errno != EEXIST) return NO;
        int dir = open(parent.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
        if (dir < 0) return NO;
        struct stat st;
        if (fstat(dir, &st) || (st.st_uid != 0 && st.st_uid != 501) || (st.st_mode & 0022)) {
            close(dir); return NO;
        }
        NSString *temp = [@".editmenu-" stringByAppendingString:NSUUID.UUID.UUIDString];
        int fd = openat(dir, temp.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
        if (fd < 0) { close(dir); return NO; }
        ssize_t n;
        do { n = write(fd, enabled ? "E11\n" : "E10\n", 4); } while (n < 0 && errno == EINTR);
        BOOL ok = n == 4 && fchmod(fd, 0644) == 0 && fsync(fd) == 0;
        if (close(fd)) ok = NO;
        if (ok) ok = renameat(dir, temp.fileSystemRepresentation, dir, leaf.fileSystemRepresentation) == 0;
        if (!ok) unlinkat(dir, temp.fileSystemRepresentation, 0);
        close(dir);
        if (!ok) return NO;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)I27EMChanged, NULL, NULL, YES);
    return YES;
}
