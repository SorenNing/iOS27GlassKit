TARGET := iphone:clang:latest:16.0
ARCHS = arm64e
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = iOS2627AnimsPrefs
iOS2627AnimsPrefs_FILES = CG27RootListController.m Glass3DPage.m PopupGlassPage.m SystemGlassPage.m NotificationGlassPage.m ../GlassExtras/PopupRuntime.m
iOS2627AnimsPrefs_INSTALL_PATH = /Library/PreferenceBundles
iOS2627AnimsPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation CoreGraphics
iOS2627AnimsPrefs_PRIVATE_FRAMEWORKS = Preferences
iOS2627AnimsPrefs_LDFLAGS += -F$(THEOS_PROJECT_DIR)/Prefs/linker -Wl,-dead_strip
iOS2627AnimsPrefs_CFLAGS = -Oz -fobjc-arc -Wall -Wextra -Wno-deprecated-declarations -fno-ptrauth-objc-class-ro
include $(THEOS_MAKE_PATH)/bundle.mk
