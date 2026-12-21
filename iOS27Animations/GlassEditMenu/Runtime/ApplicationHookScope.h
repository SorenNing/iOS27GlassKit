#pragma once
#import <Foundation/Foundation.h>

// This integrated dylib must not install UIKit hooks inside app extensions or
// the third-party keyboard app itself. Loading and hooking are not equivalent.
static inline BOOL NGAllowsApplicationHooksForBundle(NSBundle *bundle) {
    if(!bundle)return NO;
    NSString *identifier=bundle.bundleIdentifier;
    if(!identifier.length)return NO;
    if([bundle.bundlePath.pathExtension.lowercaseString isEqualToString:@"appex"] ||
       [bundle.infoDictionary[@"NSExtension"] isKindOfClass:NSDictionary.class])return NO;
    if([identifier isEqualToString:@"com.tencent.wetype"] ||
       [identifier hasPrefix:@"com.tencent.wetype."])return NO;
    return YES;
}
static inline BOOL NGAllowsApplicationHooks(void) {
    static dispatch_once_t once;
    static BOOL allowed;
    dispatch_once(&once, ^{
        allowed = NGAllowsApplicationHooksForBundle(NSBundle.mainBundle);
    });
    return allowed;
}
