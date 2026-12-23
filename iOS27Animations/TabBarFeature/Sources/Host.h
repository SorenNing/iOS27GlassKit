#pragma once
#import <UIKit/UIKit.h>
#import "TabBarIntegration.h"

NS_ASSUME_NONNULL_BEGIN
NSArray<UIView *> * _Nullable NGSystemTabControls(UIView *bar, NSInteger expectedCount);
NSString * _Nullable NGSystemTabButtonTitle(UIView *control, NSString * _Nullable badgeValue);
BOOL NGSystemTabImageIsVisible(UIImage * _Nullable image);
UIImage * _Nullable NGSystemTabButtonImage(UIView *control);
UIImage * _Nullable NGSystemTabBarIconForTab(UIView *bar, UIView *control, NSInteger index, NSInteger count);
UIImage * _Nullable NGSystemTabBarIconForState(UIView *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected);
NSString * _Nullable NGSystemTabBadgeValue(UIView *bar, UIView *control, NSInteger index);
UIImage * _Nullable NGSystemTabBadgeImage(UIView *bar, UIView *control, NSInteger index, NSString * _Nullable badge);
UIColor * _Nullable NGSystemTabBadgeColor(UIView *bar, UIView *control, NSInteger index, UIColor * _Nullable fallbackColor, BOOL dark);
UIColor * _Nullable NGSystemTabBadgeTextColor(UIView *bar, UIView *control, NSInteger index, BOOL dark);
BOOL NGSystemTabItemIsSearch(UITabBarItem *item, UIView *control, NSString * _Nullable title);
UIView *NGSystemTabCreateSearchButton(void (^onTap)(void));
void NGSystemTabConfigureSearchButton(UIView *button,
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
void NGSystemTabTeardownSearchButton(UIView *button);
BOOL NGSystemTabIsQQHost(void);
BOOL NGSystemTabIsDouyinHost(void);
BOOL NGSystemTabIsDouyinBar(UIView *bar);
UIView * _Nullable NGSystemTabDouyinPlusButton(UIView *bar);
BOOL NGActivateDouyinPlusButton(UIView *bar);
UIImage * _Nullable NGSystemTabDouyinTextIcon(UIView *bar, NSString * _Nullable title);
UIImage * _Nullable NGSystemTabDouyinPlusIcon(UIView *bar);
UIColor *NGSystemTabDouyinTintColor(BOOL selected, BOOL dark);
void NGSystemTabStyleDouyinGlass(UIView *glass, BOOL dark);
void NGSystemTabRegisterDouyinBar(UIView * _Nullable bar);
void NGSystemTabAttachDouyinSameTabTap(UIView *glass,
                                       UIView *bar,
                                       NSInteger (^selectedIndexProvider)(void),
                                       BOOL (^isDraggingProvider)(void));
BOOL NGSystemTabIsCustomTargetHost(void);
BOOL NGSystemTabIsCustomBar(UIView *bar);
UIView * _Nullable NGSystemTabFindCustomBarInWindow(UIWindow *window);
void NGSystemTabRegisterCustomBar(UIView * _Nullable bar);
void NGSystemTabEnsureCustomBarHooks(UIView *bar);
void NGSystemTabStyleCustomGlass(UIView *glass, UIView *bar, BOOL dark);
void NGSystemTabAttachCustomGestures(UIView *glass, UIView *bar);
UIView * _Nullable NGSystemTabCustomPlusButton(UIView *bar);
BOOL NGActivateCustomPlusButton(UIView *bar);
BOOL NGSystemTabCustomBarIsSlim(UIView *bar);
BOOL NGSystemTabCustomBarWantsTextOnly(UIView *bar);
UIImage * _Nullable NGSystemTabCustomIconForState(UIView *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected);
BOOL NGSystemTabUsesChildMasking(UIView *bar);
void NGSystemTabSyncChildMasks(UIView *bar, BOOL hide);
BOOL NGSystemTabShouldIgnoreBar(UIView *bar);
BOOL NGSystemTabShouldHideSlot(UIView *bar, UIView *control, UITabBarItem * _Nullable item, NSInteger index);
UIImage * _Nullable NGSystemTabSanitizeIconImage(UIView *bar, UIView *control, UIImage * _Nullable image, UIImage * _Nullable fallbackImage, NSInteger index, NSInteger count, BOOL selected);
UIView * _Nullable NGSystemTabSecondaryHostView(UIView *bar);
UIView * _Nullable NGSystemTabPreferredHostView(UIView *bar);
NSInteger NGSystemTabTransitionState(UIView *bar);
BOOL NGSystemTabSecondaryHidden(UIView *bar);
UIUserInterfaceStyle NGSystemTabEffectiveStyle(UIView *bar, UIUserInterfaceStyle baseStyle);
NSUInteger NGSystemTabQQThemeRevision(void);
void NGSystemTabBumpQQThemeRevision(void);
NSArray<NSString *> *NGSystemTabHostThemeNotificationNames(void);
UIColor *NGSystemTabPreferredSelectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle, UIView * _Nullable selectedControl);
UIColor * _Nullable NGSystemTabPreferredUnselectedTint(UIView *bar, UIUserInterfaceStyle effectiveStyle);
void NGSystemTabSyncSecondaryMask(UIView *bar, BOOL presented);
BOOL NGSystemTabControlSelected(UIView *control);
BOOL NGSystemTabControlEnabled(UIView *control);
NSInteger NGSystemTabSelectedIndex(UIView *bar, NSArray<UIView *> *controls);
BOOL NGActivateSystemTabControl(UIView *bar, UIView *control, NSInteger index);
void NGSystemTabCaptureBegin(void);
void NGSystemTabCaptureEnd(void);
BOOL NGSystemTabIsCapturing(void);
void NGSystemTabNote(NSString *reason, UIView * _Nullable bar);
NSString * _Nullable NGTabResourceBundlePath(void);
void NGSystemTabWatchBarLayer(UIView *bar, CALayer *mask);
void NGSystemTabUnwatchBarLayer(UIView *bar);
NS_ASSUME_NONNULL_END
