#pragma once
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
NSArray<UIView *> * _Nullable NGSystemTabControls(UITabBar *bar, NSInteger expectedCount);
NSString * _Nullable NGSystemTabButtonTitle(UIView *control, NSString * _Nullable badgeValue);
BOOL NGSystemTabImageIsVisible(UIImage * _Nullable image);
UIImage * _Nullable NGSystemTabButtonImage(UIView *control);
UIImage * _Nullable NGSystemTabBarIconForTab(UITabBar *bar, UIView *control, NSInteger index, NSInteger count);
UIImage * _Nullable NGSystemTabBarIconForState(UITabBar *bar, UIView *control, NSInteger index, NSInteger count, BOOL selected);
NSString * _Nullable NGSystemTabBadgeValue(UITabBar *bar, UIView *control, NSInteger index);
BOOL NGSystemTabIsQQHost(void);
UIView * _Nullable NGSystemTabSecondaryHostView(UITabBar *bar);
UIView * _Nullable NGSystemTabPreferredHostView(UITabBar *bar);
NSInteger NGSystemTabTransitionState(UITabBar *bar);
BOOL NGSystemTabSecondaryHidden(UITabBar *bar);
UIUserInterfaceStyle NGSystemTabEffectiveStyle(UITabBar *bar, UIUserInterfaceStyle baseStyle);
void NGSystemTabSyncSecondaryMask(UITabBar *bar, BOOL presented);
BOOL NGSystemTabControlSelected(UIView *control);
BOOL NGSystemTabControlEnabled(UIView *control);
NSInteger NGSystemTabSelectedIndex(UITabBar *bar, NSArray<UIView *> *controls);
BOOL NGActivateSystemTabControl(UITabBar *bar, UIView *control, NSInteger index);
void NGSystemTabCaptureBegin(void);
void NGSystemTabCaptureEnd(void);
BOOL NGSystemTabIsCapturing(void);
void NGSystemTabNote(NSString *reason, UITabBar * _Nullable bar);
NSString * _Nullable NGTabResourceBundlePath(void);
void NGSystemTabWatchBarLayer(UITabBar *bar, CALayer *mask);
void NGSystemTabUnwatchBarLayer(UITabBar *bar);
NS_ASSUME_NONNULL_END