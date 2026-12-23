#pragma once
#import <UIKit/UIKit.h>
#import "I27TB_TabBarIntegration.h"

NS_ASSUME_NONNULL_BEGIN
NSArray<UIView *> * _Nullable I27TBSystemTabControls(UIView *bar, NSInteger expectedCount);
NSString * _Nullable I27TBSystemTabButtonTitle(UIView *control, NSString * _Nullable badgeValue);
BOOL I27TBSystemTabImageIsVisible(UIImage * _Nullable image);
UIImage * _Nullable I27TBSystemTabButtonImage(UIView *control);
UIImage * _Nullable I27TBSystemTabBarIconForTab(UIView *bar, UIView *control, NSInteger index, NSInteger count);
UIImage * _Nullable I27TBSystemTabBarIconForState(UIView *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected);
NSString * _Nullable I27TBSystemTabBadgeValue(UIView *bar, UIView *control, NSInteger index);
UIImage * _Nullable I27TBSystemTabBadgeImage(UIView *bar, UIView *control, NSInteger index, NSString * _Nullable badge);
UIColor * _Nullable I27TBSystemTabBadgeColor(UIView *bar, UIView *control, NSInteger index, UIColor * _Nullable fallbackColor, BOOL dark);
UIColor * _Nullable I27TBSystemTabBadgeTextColor(UIView *bar, UIView *control, NSInteger index, BOOL dark);
BOOL I27TBSystemTabItemIsSearch(UITabBarItem *item, UIView *control, NSString * _Nullable title);
UIView *I27TBSystemTabCreateSearchButton(void (^onTap)(void));
void I27TBSystemTabConfigureSearchButton(UIView *button,
                                      UIImage * _Nullable icon,
                                      UIImage * _Nullable selectedIcon,
                                      NSString * _Nullable title,
                                      NSString * _Nullable accessibilityLabel,
                                      NSString * _Nullable badge,
                                      UIColor * _Nullable badgeColor,
                                      UIColor *selectedTint,
                                      UIColor *unselectedTint,
                                      BOOL selected,
                                      BOOL enabled,
                                      BOOL dark,
                                      UIUserInterfaceStyle overrideStyle);
void I27TBSystemTabTeardownSearchButton(UIView *button);
BOOL I27TBSystemTabIsQQHost(void);
BOOL I27TBSystemTabIsDouyinHost(void);
BOOL I27TBSystemTabIsDouyinBar(UIView *bar);
UIView * _Nullable I27TBSystemTabDouyinPlusButton(UIView *bar);
BOOL I27TBActivateDouyinPlusButton(UIView *bar);
UIImage * _Nullable I27TBSystemTabDouyinTextIcon(UIView *bar, NSString * _Nullable title);
UIImage * _Nullable I27TBSystemTabDouyinPlusIcon(UIView *bar);
UIColor *I27TBSystemTabDouyinTintColor(BOOL selected, BOOL dark);
void I27TBSystemTabStyleDouyinGlass(UIView *glass, BOOL dark);
void I27TBSystemTabRegisterDouyinBar(UIView * _Nullable bar);
void I27TBSystemTabAttachDouyinSameTabTap(UIView *glass,
                                       UIView *bar,
                                       NSInteger (^selectedIndexProvider)(void),
                                       BOOL (^isDraggingProvider)(void));
BOOL I27TBSystemTabIsCustomTargetHost(void);
BOOL I27TBSystemTabIsCustomBar(UIView *bar);
UIView * _Nullable I27TBSystemTabFindCustomBarInWindow(UIWindow *window);
void I27TBSystemTabRegisterCustomBar(UIView * _Nullable bar);
void I27TBSystemTabEnsureCustomBarHooks(UIView *bar);
void I27TBSystemTabStyleCustomGlass(UIView *glass, UIView *bar, BOOL dark);
void I27TBSystemTabAttachCustomGestures(UIView *glass, UIView *bar);
UIView * _Nullable I27TBSystemTabCustomPlusButton(UIView *bar);
BOOL I27TBActivateCustomPlusButton(UIView *bar);
BOOL I27TBSystemTabCustomBarIsSlim(UIView *bar);
BOOL I27TBSystemTabCustomBarWantsTextOnly(UIView *bar);
UIImage * _Nullable I27TBSystemTabCustomIconForState(UIView *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected);
BOOL I27TBSystemTabUsesChildMasking(UIView *bar);
void I27TBSystemTabSyncChildMasks(UIView *bar, BOOL hide);
BOOL I27TBSystemTabShouldIgnoreBar(UIView *bar);
BOOL I27TBSystemTabShouldHideSlot(UIView *bar, UIView *control, UITabBarItem * _Nullable item, NSInteger index);
UIImage * _Nullable I27TBSystemTabSanitizeIconImage(UIView *bar, UIView *control, UIImage * _Nullable image, UIImage * _Nullable fallbackImage, NSInteger index, NSInteger count, BOOL selected);
UIView * _Nullable I27TBSystemTabSecondaryHostView(UIView *bar);
UIView * _Nullable I27TBSystemTabPreferredHostView(UIView *bar);
NSInteger I27TBSystemTabTransitionState(UIView *bar);
BOOL I27TBSystemTabSecondaryHidden(UIView *bar);
UIUserInterfaceStyle I27TBSystemTabEffectiveStyle(UIView *bar, UIUserInterfaceStyle baseStyle);
NSUInteger I27TBSystemTabQQThemeRevision(void);
void I27TBSystemTabBumpQQThemeRevision(void);
NSArray<NSString *> *I27TBSystemTabHostThemeNotificationNames(void);
UIColor *I27TBSystemTabPreferredSelectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle, UIView * _Nullable selectedControl);
UIColor * _Nullable I27TBSystemTabPreferredUnselectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle);
void I27TBSystemTabSyncSecondaryMask(UIView *bar, BOOL presented);
BOOL I27TBSystemTabControlSelected(UIView *control);
BOOL I27TBSystemTabControlEnabled(UIView *control);
NSInteger I27TBSystemTabSelectedIndex(UIView *bar, NSArray<UIView *> *controls);
BOOL I27TBActivateSystemTabControl(UIView *bar, UIView *control, NSInteger index);
void I27TBSystemTabCaptureBegin(void);
void I27TBSystemTabCaptureEnd(void);
BOOL I27TBSystemTabIsCapturing(void);
void I27TBSystemTabNote(NSString *reason, UIView * _Nullable bar);
NSString * _Nullable I27TBTabResourceBundlePath(void);
void I27TBSystemTabWatchBarLayer(UIView *bar, CALayer *mask);
void I27TBSystemTabUnwatchBarLayer(UIView *bar);
NS_ASSUME_NONNULL_END
