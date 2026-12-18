# 子工程被 aggregate.mk 用 make -C 调用时，须自行初始化 Theos 环境
include $(THEOS)/makefiles/common.mk

# 「设置」进程是 arm64e 二进制，bundle 必须 arm64 + arm64e 双架构，
# 纯 arm64 会报「未能载入软件包，因为它已损坏或丢失必要的资源」。
ARCHS = arm64 arm64e

BUNDLE_NAME = CCLiveRenderPrefs
CCLiveRenderPrefs_FILES = CCLiveRenderRootListController.m
CCLiveRenderPrefs_ROOT_PATH = /Library/PreferenceBundles
CCLiveRenderPrefs_IS_PREFERENCE_BUNDLE = YES
CCLiveRenderPrefs_FRAMEWORKS = UIKit
# 云端 SDK 无 Preferences.tbd，符号运行时由「设置」App 解析
CCLiveRenderPrefs_LDFLAGS = -Wl,-undefined,dynamic_lookup
CCLiveRenderPrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
