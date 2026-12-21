// Ning. SpringBoard-only integration; no constructor in this module.
#pragma once
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
// Main-thread setup is dispatched internally. Safe to call repeatedly.
__attribute__((visibility("default"))) void LF27InstallIntegration(NSBundle *resourceBundle);
__attribute__((visibility("default"))) void LF27SetIntegrationEnabled(BOOL enabled, NSBundle *resourceBundle);
#ifdef __cplusplus
}
#endif
