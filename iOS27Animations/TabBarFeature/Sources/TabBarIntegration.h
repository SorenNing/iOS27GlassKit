#pragma once
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Independent default-OFF feature. These names are already private: never rename.
FOUNDATION_EXPORT BOOL I27TBIsEnabled(void);
FOUNDATION_EXPORT BOOL I27TBStandaloneSearchEnabled(void);
FOUNDATION_EXPORT BOOL I27TBAdaptiveWidthEnabled(void);
FOUNDATION_EXPORT uint32_t I27TBHiddenTabMask(void);

enum {
    I27TBHideBitPDDVideo = 1u << 0,
    I27TBHideBitTaobaoVideo = 1u << 1,
    I27TBHideBitJDGuang = 1u << 2,
    I27TBHideBitMeituanVideo = 1u << 3,
    I27TBHideBitMeituanXiaotuan = 1u << 4,
    I27TBHideBitCTXingboke = 1u << 5,
    I27TBHideBitSodaDouyin = 1u << 6,
    I27TBHideBitXGrok = 1u << 7,
    I27TBHideBitTencentShort = 1u << 8,
    I27TBHideBitTencentShop = 1u << 9,
    I27TBHideBitHongguoMall = 1u << 10,
    I27TBHideBitTongchengWelfare = 1u << 11,
};
FOUNDATION_EXPORT BOOL I27TBCanInstallHooks(void);
FOUNDATION_EXPORT void I27TBReloadPreferences(void);
FOUNDATION_EXPORT void I27TBInstallHostHooks(void);
// A synchronous renderer capture must finish before attaching/restoring layers.
FOUNDATION_EXPORT void I27TBDeferUntilCaptureEnds(void);
FOUNDATION_EXPORT void I27TBReconcileAfterCapture(void);
NS_ASSUME_NONNULL_END
