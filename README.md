# CCLiveRender — 控制中心实时画面渲染

下拉控制中心期间，让前台 App 的 scene 保持 active，游戏 / 导航 / 音乐可视化等画面在模糊层下方继续实时更新。适用于 iOS 15.x（15.4.1 / 15.5 / 15.8.8），Dopamine 无根（rootless）越狱。

## 原理

下拉控制中心时，SpringBoard 的 `UIApplicationSceneDeactivationManager` 会创建一条 `reason=controlCenter` 的失活断言，经 `updateAllScenesForBand` 合并进**所有** scene 的 `UIMutableApplicationSceneSettings.deactivationReasons`。UIKit 据此给每个 App 发 `sceneWillResignActive`，App 便按 Apple 规范自己暂停渲染循环——画面因此在模糊层下"定格"。

系统日志原文（SpringBoard）：
```
Added: <UIApplicationSceneDeactivationAssertion: ...; reason: controlCenter; all scene levels; hasPredicate: NO>
Setting deactivation reasons to: 'controlCenter' for reason: updateAllScenesForBand - Assertion added.
```

`hasPredicate: NO` 说明系统对所有 scene 一视同仁，并没有 per-App 的豁免名单。那些"下拉后仍在动"的 App（如 Apple 自带 QuickLook、部分导航 / 音乐 App）并非拿到了系统特权，而是它们没有在 `sceneWillResignActive` 里暂停自己的渲染循环。

**本插件在 SpringBoard 进程系统侧拦截，不注入任何 App 进程**，因此对"禁止注入插件"的 App 同样有效。两道拦截：

1. **源头**：hook `UIApplicationSceneDeactivationManager -addAssertion:withTransitionContext:`，直接认出并吞掉 `reason=controlCenter` 的断言，它就不会进入断言集合、不会广播。
2. **兜底**：hook `UIMutableApplicationSceneSettings -setDeactivationReasons:`，按位清掉 controlCenter 位（`1<<2`），保留其它所有 reason 位。

两道拦截都只认「controlCenter」本身，不依赖控制中心可见状态，也没有时序问题。

只针对控制中心——来电、Siri、通知中心、切换器、切后台时的失活完全不受影响（不像全局吞掉所有 reason 的方案那样副作用大）。

## 局限

- 控制中心展开期间触摸事件归 SpringBoard，App 只是继续计算 / 渲染，**收不到手指输入**。
- 不保证每个 App 都有可见动态：若某 App 在别处（如 Metal 后台提交被拒）自行停帧，插件无法强制。
- 私有 API，随 iOS 版本脆弱；目标版本锁定 iOS 15.x。

## 编译

```bash
cd CCLiveRender
make clean
make THEOS_PACKAGE_SCHEME=rootless
bash assemble.sh
```

产物在仓库根目录（CI 产物名为 `CCLiveRender_1.0.0_rootless.deb`）。打包用 `assemble.sh` 手工组装（Theos 的 `make package` 在此工程里不保证把设置面板文件可靠打进 deb），脚本末尾校验 6 个关键文件。Makefile 已写死 rootless + arm64/arm64e 双架构。

## 设置

设置 App → 控制中心实时画面渲染：总开关 + 关注作者。修改开关后请重启用户空间。

## 作者

Roxy99999 · 酷安 u/3537755
