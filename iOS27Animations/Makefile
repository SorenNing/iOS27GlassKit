TARGET := iphone:clang:latest:16.0
ARCHS = arm64e
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = SpringBoard
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = iOS2627Anims
TABBAR_DIR = TabBarFeature
iOS2627Anims_FILES = $(wildcard $(TABBAR_DIR)/Generated/I27TB_*.m) SystemGlass/ControlCenter.mm
iOS2627Anims_FILES += GlassEditMenu/Gate.m GlassEditMenu/Runtime/I27EMRuntime.m
iOS2627Anims_SWIFT_FILES = $(wildcard $(TABBAR_DIR)/Generated/I27TB_*.swift) GlassEditMenu/Runtime/I27EMMenuBridge.swift GlassEditMenu/Runtime/I27EMMenuGlassPlatterView.swift
iOS2627Anims_FILES += GlassExtras/MenuEntry.mm GlassExtras/PopupRuntime.m GlassExtras/Integrated/LiquidAlert/LiquidAlertGlassView.m GlassExtras/Integrated/LiquidAlert/Tweak.m SystemGlass/GSMain.mm LiquidGlassCore/LGControlsBootstrap.m
iOS2627Anims_SWIFT_FILES += $(wildcard LiquidGlassCore/*.swift) GlassExtras/Integrated/Liquid3D/L3Material.swift GlassExtras/Integrated/Liquid3D/L3GlassPlatterView.swift SystemGlass/I27GSMaterial.swift SystemGlass/I27GSGlassPlatterView.swift
# Older libobjc runtimes cannot load signed class_ro pointers from new clang.
iOS2627Anims_CFLAGS = -Oz -fobjc-arc -Wall -Wextra -Wno-deprecated-declarations -fno-ptrauth-objc-class-ro -ILiquidGlassCore
iOS2627Anims_SWIFTFLAGS = -Osize -whole-module-optimization
ifeq ($(PROFILE_APP_LIBRARY),1)
iOS2627Anims_SWIFTFLAGS += -D I27_GLASS_PROFILE
endif
iOS2627Anims_LDFLAGS = -Wl,-dead_strip -lc++
iOS2627Anims_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore CoreGraphics Metal MetalKit CoreVideo IOSurface Accelerate
iOS2627Anims_SWIFT_VERSION = 5
iOS2627Anims_SWIFT_BRIDGING_HEADER = iOS2627Anims-Bridging-Header.h
include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += Prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
