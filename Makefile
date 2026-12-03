# MyTweak Makefile — Theos rootless + roothide
TARGET := iphone:clang:14.5:14.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

# ===== Tweak 本体 =====
TWEAK_NAME = MyTweak
MyTweak_FILES = Sources/Tweak.m Sources/MinisDiagnostics.m
MyTweak_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -w
# CoreFoundation：MinisDiagnostics.m 用到 CFSwapInt32；跨进程通知也走 CF
MyTweak_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore CoreFoundation

# ===== 设置面板 PreferenceBundle =====
# 显式链接 Preferences（chained fixups 下 dynamic_lookup 会被 dyld 拒载）
MyTweakPrefs_PRIVATE_FRAMEWORKS = Preferences
MyTweakPrefs_LDFLAGS = -F$(TARGET_PRIVATE_FRAMEWORK_PATH)

BUNDLE_NAME = MyTweakPrefs
MyTweakPrefs_FILES = Sources/RootListController.m Sources/MinisDiagnostics.m
MyTweakPrefs_INSTALL_PATH = /Library/PreferenceBundles
MyTweakPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
MyTweakPrefs_CFLAGS = -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -w

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/bundle.mk
