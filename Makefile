# ============================================================
# CCLiveRender — rootless (Dopamine) 编译配置
# ============================================================

# 编译机最新 iOS SDK，最低部署 15.0（覆盖 15.4.1 / 15.5 / 15.8.8）
TARGET := iphone:clang:latest:15.0
# iPhone 12 mini 是 A14（arm64e），SpringBoard 是 arm64e 二进制，
# 纯 arm64 的 dylib 会被 dyld 静默拒载 —— 必须双架构。
ARCHS = arm64 arm64e

# Dopamine 无根越狱，启用 rootless scheme（/Library → /var/jb/Library）
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CCLiveRender
CCLiveRender_FILES = Tweak.x
CCLiveRender_CFLAGS = -fobjc-arc
# rootless dylib 依赖 @rpath/CydiaSubstrate.framework，显式写入 rpath，
# 否则 dyld 找不到 substrate，%ctor 不执行、tweak 形同虚设。
CCLiveRender_LDFLAGS += -Wl,-rpath,/var/jb/usr/lib -Wl,-rpath,/var/jb/Library/Frameworks

include $(THEOS_MAKE_PATH)/tweak.mk

# 设置面板子工程
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk

# 不生成 postinst：respring 时机交还用户（Sileo 完成页自选立即/稍后注销）。
