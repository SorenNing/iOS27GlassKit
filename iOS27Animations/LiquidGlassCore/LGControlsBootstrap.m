#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

static BOOL I27LGProcessEligible(void) {
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *bid = bundle.bundleIdentifier;
    NSString *path = bundle.bundlePath.lowercaseString;
    if (!bid.length || ![path.pathExtension isEqualToString:@"app"] || [path containsString:@".appex/"]) return NO;
    if ([bid isEqualToString:@"com.apple.springboard"] ||
        [NSProcessInfo.processInfo.processName isEqualToString:@"SpringBoard"]) return NO;
    if ([bid hasPrefix:@"com.apple.WebKit"] || [bid containsString:@"Keyboard"]) return NO;
    return YES;
}

__attribute__((constructor))
static void I27LGControlsInit(void) {
    @autoreleasepool {
        if (!I27LGProcessEligible()) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            Class cls = NSClassFromString(@"LGControlsBootstrap");
            if (cls) {
                SEL sel = NSSelectorFromString(@"installIfEligible");
                if ([cls respondsToSelector:sel]) {
                    ((void (*)(id, SEL))objc_msgSend)(cls, sel);
                }
            }
        });
    }
}
