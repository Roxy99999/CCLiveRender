//
//  CCLiveRender — Tweak.x
//  控制中心实时画面渲染
//  目标：iOS 15.4.1 / Dopamine rootless（兼容 15.5 / 15.8.8）
//
//  效果：下拉控制中心期间，前台 app 的 scene 保持 active，不被 deactivate，
//        因而 CADisplayLink / Metal / GL 继续提交帧，模糊层下方画面实时更新。
//
//  原理（全部在 SpringBoard 进程，不碰任何 app 进程 —— 因此对
//  「禁止注入插件」的 app 同样有效）：
//    下拉控制中心时，SpringBoard 的 UIApplicationSceneDeactivationManager
//    创建一条 reason=controlCenter 的 UIApplicationSceneDeactivationAssertion，
//    经 updateAllScenesForBand 合并进每个 scene 的
//    UIMutableApplicationSceneSettings.deactivationReasons（controlCenter 位），
//    UIKit 据此给所有 app 发 sceneWillResignActive，app 于是自己暂停渲染。
//    系统对所有 scene 一视同仁（hasPredicate: NO），并无 per-app 豁免。
//
//  为什么只针对 controlCenter 就够精准：
//    deactivationReasons 是位掩码，每种系统中断各占一位 ——
//      SystemGesture=1<<0, NotificationCenter=1<<1, ControlCenter=1<<2,
//      AppSwitcher=1<<3, Siri=1<<4, SystemAnimation=1<<5 ...
//    来电走 Siri 位、通知中心走 NotificationCenter 位、切后台走 backgrounded。
//    所以「只吞 controlCenter 断言 / 只清 controlCenter 位」天然只影响控制中心，
//    其它中断全部照常工作 —— 无需依赖控制中心可见状态，也没有时序问题。
//
//  两道拦截（互相独立，都只认 controlCenter 本身）：
//    ① 源头：hook DeactivationManager -addAssertion:withTransitionContext:，
//       认出 controlCenter 断言直接吞掉，它就不会进入断言集合、不会广播。
//    ② 兜底：hook UIMutableApplicationSceneSettings -setDeactivationReasons:，
//       按位清掉 controlCenter 位(1<<2)，保留其它所有 reason 位。
//
//  不 hook FBScene -updateSettings:，也不全局吞所有 reason —— 那是
//  Immortalizer 的做法，会让锁屏/来电/切后台都失效，副作用过大。
//

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const kDomain = @"com.roxy.ccliverender";
static BOOL clrEnabled = YES;

// UIApplicationSceneDeactivationReasonControlCenter = 2（枚举序号），
// 作为位掩码即 1<<2。两种拦截分别按「断言对象」和「位」判定。
static long long const kCLRControlCenterReason = 2;
static unsigned long long const kCLRControlCenterReasonBit = (1ULL << 2);

static void CLRReloadPrefs() {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    CFPropertyListRef raw = CFPreferencesCopyAppValue(
        CFSTR("enabled"), (__bridge CFStringRef)kDomain);
    if (raw && CFGetTypeID(raw) == CFBooleanGetTypeID()) {
        clrEnabled = CFBooleanGetValue((CFBooleanRef)raw);
    } else {
        clrEnabled = YES;
    }
    if (raw) CFRelease(raw);
}

// 判断一条失活断言是不是「控制中心」造成的。
// 双判据跨版本稳妥：① reason 枚举(=2)  ② description 里的 "reason: controlCenter"。
static BOOL CLRIsControlCenterAssertion(id assertion) {
    if (!assertion) return NO;

    // ① KVC 读 reason（UIApplicationSceneDeactivationAssertion 有 reason 属性）
    @try {
        id reason = [assertion valueForKey:@"reason"];
        if ([reason isKindOfClass:[NSNumber class]] &&
            [reason longLongValue] == kCLRControlCenterReason) {
            return YES;
        }
    } @catch (__unused NSException *e) {
        // KVC 失败则走 description 兜底
    }

    // ② description 兜底（SpringBoard 日志原文即 "reason: controlCenter"）
    NSString *desc = [assertion description];
    if (desc && [desc rangeOfString:@"controlCenter" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        return YES;
    }
    return NO;
}

%ctor {
    CLRReloadPrefs();

    CFNotificationCenterAddObserver(
        CFNotificationCenterGetDarwinNotifyCenter(),
        NULL,
        (CFNotificationCallback)CLRReloadPrefs,
        CFSTR("com.roxy.ccliverender/prefschanged"),
        NULL,
        CFNotificationSuspensionBehaviorDeliverImmediately);
}

// ---------- 拦截①：源头吞掉 controlCenter 失活断言 ----------
%hook UIApplicationSceneDeactivationManager

- (void)addAssertion:(id)assertion withTransitionContext:(id)context {
    if (clrEnabled && CLRIsControlCenterAssertion(assertion)) {
        // 不调用 %orig：这条断言不进入 manager 的 _assertions 集合，
        // updateAllScenesForBand 便不会把 controlCenter 位写进任何 scene。
        return;
    }
    %orig;
}

%end

// ---------- 拦截②：兜底清掉 controlCenter 位 ----------
%hook UIMutableApplicationSceneSettings

- (void)setDeactivationReasons:(unsigned long long)reasons {
    if (clrEnabled && (reasons & kCLRControlCenterReasonBit)) {
        reasons &= ~kCLRControlCenterReasonBit;  // 仅清 controlCenter 位，保留其它 reason
    }
    %orig(reasons);
}

%end
