# 菜单栏核心功能与接口参考

[English](MENUBAR_APIS.md) · 简体中文 · [返回 README](README.zh-CN.md)

屉先检查「辅助功能」权限，再读取菜单栏项目，确认每个项目属于哪个进程。切换行时，屉根据当前行和常驻图标算出哪些项目应该显示，再请 macOS 更新菜单栏。操作失败或应用退出时，屉会尝试恢复原来的显示状态。

**读取图标信息和控制图标显示是两个独立的步骤。** 即使已经授予辅助功能权限，负责显示和隐藏图标的系统接口也可能还没准备好。

本文只讨论菜单栏相关接口，不涉及应用搭建、外观、绘图和打包。中英文表格使用相同的编号，方便对照源码。

- **公开**指 macOS SDK 公开的接口。
- **混合**表示接口本身公开，但屉还依赖可能随系统版本变化的协议或元素层级。
- **私有**指 Apple 未公开的框架或协议。

本文针对 macOS 27，不能据此判断其他系统版本或设备是否兼容。接口说明于 2026-12-07 核对，源码链接于 2026-12-12 按开发分支复核。部分实现可能和最新发布版不同。

## 发现菜单栏项目与权限

读取菜单栏项目时，屉可以查到提供该项目的应用或系统进程。这个步骤不会截取图标，也不会改变它的显示状态。

| 编号 | 功能 | 依赖接口 / 协议 | 性质 | 实现与审核要点 | 源码入口 |
| --- | --- | --- | --- | --- | --- |
| D01 | 检查辅助功能权限 | `AXIsProcessTrusted`、`AXIsProcessTrustedWithOptions` [A7](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions) | 公开 | 读取菜单栏项目前，屉会检查权限，必要时提示用户授权。提示框异步弹出，本次检查仍返回提示前的状态。授权后还要确认系统能否控制图标。 | [CabinetModel.swift:120](../Sources/CabinetModel.swift#L120) |
| D02 | 读取菜单栏项目信息 | `AXUIElementCreateApplication`、`CopyAttributeValue`、`CopyMultipleAttributeValues`、`AXValueGetValue` [A8](https://developer.apple.com/documentation/applicationservices/axuielement_h) | 公开 | 读取项目的角色、标识、名称、位置和大小。这里不会读取图标像素。目标进程已经退出和暂时无响应需要分别处理。 | [AXRead.swift:25](../Sources/Core/AXRead.swift#L25) |
| D03 | 限制遍历范围并核对所属进程 | `AXUIElementGetAttributeValueCount`、`CopyAttributeValues`、`GetPid`、`SetMessagingTimeout` [A8](https://developer.apple.com/documentation/applicationservices/axuielement_h) | 公开 | 屉限制每次读取的子元素数量，并核对它们所属的进程。AXRead 的 0.15 秒超时只适用于单次调用。完整扫描可能更久，调用超时也不能当作没有子元素。 | [AXRead.swift:100](../Sources/Core/AXRead.swift#L100) |
| D04 | 查找菜单栏附加项和代理显示的图标 | `AXExtrasMenuBar`（SDK 的 `kAXExtrasMenuBarAttribute`）[H3]；MenuBarAgent / TextInputMenuAgent 树形态 | 混合 | 屉先读取菜单栏附加项，必要时检查负责渲染的代理节点。SDK 头文件公开了这个属性。进程名、代理关系和元素层级都可能变化，使用前需要核对。 | [NativeMenuBarInventory.swift:486](../Sources/MenuBar/Discovery/NativeMenuBarInventory.swift#L486) |

## 控制图标可见性与恢复

屉根据当前行和常驻图标生成允许列表。应用按 bundle ID 区分，已识别的系统图标按数字编号区分。输入菜单另有一套通知和恢复机制。

| 编号 | 功能 | 依赖接口 / 协议 | 性质 | 实现与审核要点 | 源码入口 |
| --- | --- | --- | --- | --- | --- |
| V01 | 加载控制图标显示的系统框架 | `dlopen`、`NSClassFromString`、`NSSelectorFromString`；MenuBarClientCore.framework | 私有目标 / 公开运行时工具 | 屉用公开的动态加载函数访问私有框架。即使核对了系统版本和 selector，仍需留意 ABI 变化。 | [NativeMenuBarVisibility.swift:198](../Sources/MenuBar/NativeMenuBarVisibility.swift#L198) |
| V02 | 显示当前行和常驻图标，恢复时解除限制 | `MBAssessmentModeConfiguration`、`MBAssessmentModeAssertion`；`initWithAllowedSystemItems:allowedBundleIdentifiers:`、`activateWithConfiguration:completionHandler:`、`invalidate` | 私有 | 屉按允许列表启用限制，恢复时撤销 assertion。动态调用 Objective-C 接口时，要核对 ABI、确保 block 在回调前有效，并处理过期回调。操作失败时应解除限制，避免隐藏更多图标。 | [NativeMenuBarVisibility.swift:200](../Sources/MenuBar/NativeMenuBarVisibility.swift#L200) |
| V03 | 控制已识别的系统图标 | 系统项目数字映射（battery…controlCenter） | 项目映射 / 私有协议 | 屉用数字标识系统图标。已确认可控制的值为 0 到 8，默认允许列表保留 0 到 255。这套映射没有公开的 Apple 枚举可查，不能据此推断其他数值的含义。 | [NativeMenuBarSystemItem.swift:3](../Sources/MenuBar/NativeMenuBarSystemItem.swift#L3) |
| V04 | 确认输入菜单是否可见 | `CFPreferencesCopyAppValue`、`CFPreferencesAppSynchronize`；`com.apple.TextInputMenu` 的 `visible` | 混合 | 更改或恢复输入菜单后，屉会重新读取开关状态。读取接口公开，但系统偏好域和键的含义可能变化。nil 表示状态未知，不能当作 false。 | [NativeInputMenuVisibility.swift:26](../Sources/MenuBar/SystemItems/NativeInputMenuVisibility.swift#L26) · [SystemItemRecoveryRecord.swift:19](../Sources/MenuBar/SystemItems/SystemItemRecoveryRecord.swift#L19) |
| V05 | 请求显示或隐藏输入菜单 | `DistributedNotificationCenter.postNotificationName`；`com.apple.controlcenter.setting.statusItemInsert/Remove` | 混合 / 未公开通知协议 | 满足支持条件时，屉发送通知，指定 identifier 为 TextInputMenu。系统收到请求后未必会执行，所以还要读取开关状态确认结果。 | [NativeInputMenuVisibility.swift:28](../Sources/MenuBar/SystemItems/NativeInputMenuVisibility.swift#L28) |
| V06 | 退出或重启后恢复输入菜单 | `CFPreferencesSetAppValue`、`CFPreferencesAppSynchronize`（应用自身域） | 公开 + 项目恢复协议 | 更改输入菜单前，屉会把原值存进自己的偏好设置，确认恢复后才清除记录。保存记录不会改写系统的 visible 键。正常退出和意外退出后重新启动时都要检查恢复情况。 | [SystemItemRecoveryRecord.swift:11](../Sources/MenuBar/SystemItems/SystemItemRecoveryRecord.swift#L11) |

## 使用屉的功能：操作入口与依赖

下表按操作列出屉调用的接口和对应的源码位置。

| 编号 | 功能 | 依赖接口 / 协议 | 性质 | 实现与审核要点 | 源码入口 |
| --- | --- | --- | --- | --- | --- |
| F01 | 创建屉的菜单栏图标 | `NSStatusBar.system.statusItem(withLength:)`、`NSStatusItem.button` [A1](https://developer.apple.com/documentation/appkit/nsstatusbar) | 公开 | 屉创建并保留自己的状态栏项目。这个接口只能管理屉自己的图标，无法控制其他应用的图标。 | [CabinetApp.swift:40](../Sources/CabinetApp.swift#L40) |
| F02 | 点击切行，右键打开托盘 | `NSControl.sendAction(on:)`、`NSEvent.type / modifierFlags` | 公开 | 屉只处理自己图标上的鼠标事件。松开左键时切到下一行，松开右键或按住 Control 点击时打开托盘。 | [CabinetApp.swift:43](../Sources/CabinetApp.swift#L43) |
| F03 | 显示或隐藏屉自己的图标 | `NSStatusItem.isVisible` | 公开 | 屉根据设置切换自身图标的显示状态。控制其他应用的图标另用私有接口。系统自动保存偏好设置时可能再次触发更新，需防止重入。 | [CabinetApp.swift:115](../Sources/CabinetApp.swift#L115) |
| F04 | 切换行、托盘和设置的全局快捷键 | `RegisterEventHotKey`、`UnregisterEventHotKey`、`InstallEventHandler` [H4]、`CGEvent.tapCreate` | 公开 Carbon 与 Core Graphics | 屉通过 Carbon 注册普通快捷键。如果组合键要区分左、右修饰键，屉会在当前会话中监听按键按下和松开事件。这需要辅助功能权限。 | [CabinetShortcuts.swift:168](../Sources/Shortcuts/CabinetShortcuts.swift#L168) · [ShortcutEventMonitor.swift:18](../Sources/Shortcuts/ShortcutEventMonitor.swift#L18) |
| F05 | 在托盘中切换行或关闭托盘 | `NSResponder.keyDown(with:)`、`NSEvent.keyCode / modifierFlags / isARepeat` | 公开 | 托盘窗口在本地处理按键。Tab、Shift-Tab 和上下箭头用于切行，数字键选行，Esc 关闭托盘。选中哪一行仍由屉的导航逻辑决定。 | [MenuBarRowsView.swift:205](../Sources/MenuBar/Tray/MenuBarRowsView.swift#L205) |
| F06 | 切换行、跳过隐藏行或显示全部图标 | `MenuBarRowNavigator.submit` → `MenuBarService.switchRow / resetLayout` | 项目逻辑，最终依赖 V01–V06 | macOS 没有直接管理菜单栏行的接口。屉计算目标行和允许显示的项目，再依次执行请求。选择「显示全部图标」会解除限制，无需逐个移动图标。 | [MenuBarRowNavigator.swift:32](../Sources/MenuBar/MenuBarRowNavigator.swift#L32) |
| F07 | 在设置中移动图标和调整顺序 | `NSItemProvider`、`Transferable`、`UTType`、`NSDraggingDestination`、`NSDraggingInfo` | 公开 + 项目归属逻辑 | 拖放数据带有来源行。跨行拖动先更新草稿，点击「应用」后才生效。拖动过程不会移动系统菜单栏里的图标。屉在 prepare 阶段关闭系统的落位动画。 | [MenuBarItemDrag.swift:8](../Sources/Settings/MenuBarItemDrag.swift#L8) |
| F08 | 用应用图标标明项目归属 | `NSRunningApplication.icon`、`NSWorkspace.urlForApplication / icon(forFile:)` | 公开 | 预览使用应用自带的图标，不会截取菜单栏画面，也无需屏幕录制权限。 | [MenuBarIconCache.swift:69](../Sources/MenuBar/MenuBarIconCache.swift#L69) |
| F09 | 识别当前输入源 | `TISCopyCurrentKeyboardInputSource`、`TISGetInputSourceProperty` [H1] | 公开 Carbon | 同一个宿主进程可以对应多个输入源。屉按当前输入源的 ID 查找和缓存图标。IconRef 回退路径使用的 NSImage(iconRef:) 自 macOS 11 起已弃用 [H2]。 | [MenuBarSystemIcons.swift:134](../Sources/MenuBar/MenuBarSystemIcons.swift#L134) |

## 菜单栏数字提醒（Beta）

「稳定」仅检测已勾选的已验证应用。「所有」允许用户勾选其他符合条件的应用。切回「稳定」会移除范围外的勾选。普通图标发现不受此设置影响。

[读取器](../Sources/MenuBar/BadgeReveal/MenuBarBadgeReader.swift)沿用辅助功能权限，仅在目标进程的菜单栏中读取项目的 `AXTitle`。每个进程每轮最多遍历 128 个子项，复制前先检查数量。空白或零表示无数字，正整数表示当前数字，无法取得可用标题时标为不可用。仅靠颜色或红点无法判断未读。

[监测器](../Sources/MenuBar/BadgeReveal/BadgeRevealMonitor.swift)按应用取可用读数的最大值，每批结束后再等 2 秒开始下一批。读取失败时保留该进程上次的有效数字，计时照常继续。确认清零时更新为零，移除进程时丢弃其读数。菜单栏服务从当前行要求隐藏的应用中临时排除提醒项，保留原有的行归属。

## 接口资料与 SDK 核对

- [A1：NSStatusBar](https://developer.apple.com/documentation/appkit/nsstatusbar)
- [A4：NSRunningApplication.icon](https://developer.apple.com/documentation/appkit/nsrunningapplication/icon)
- [A5：NSWorkspace 图标接口](https://developer.apple.com/documentation/appkit/nsworkspace)
- [A7：AXIsProcessTrustedWithOptions](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions)
- [A8：AXUIElement](https://developer.apple.com/documentation/applicationservices/axuielement_h)

以下头文件随 Xcode 或 Command Line Tools 的 **macOS SDK** 提供，不属于 Cabinet 仓库。它们包含系统接口的声明和说明，可用于核对参数、属性与弃用信息。

| 标记 | 头文件（所属框架） | 用途 |
| --- | --- | --- |
| H1 | `TextInputSources.h`（Carbon / HIToolbox） | 输入源查询、属性含义与所有权 |
| H2 | `NSImage.h`（AppKit） | `initWithIconRef:` 的弃用声明 |
| H3 | `AXAttributeConstants.h`（ApplicationServices / HIServices） | `kAXExtrasMenuBarAttribute` 对应 `AXExtrasMenuBar` |
| H4 | `CarbonEvents.h`（Carbon / HIToolbox） | `RegisterEventHotKey` 等全局快捷键接口声明 |

如需在本机定位头文件，例如 `CarbonEvents.h`，安装 ripgrep 后执行：

```sh
rg --files "$(xcrun --show-sdk-path)/System/Library/Frameworks" | rg '/CarbonEvents\.h$'
```

命令会输出当前 SDK 中该文件的完整路径，再用编辑器打开即可。查找其他头文件时，替换最后的文件名。

拖放行为可参考 [NSDraggingDestination](https://developer.apple.com/documentation/appkit/nsdraggingdestination) 与 [animatesToDestination](https://developer.apple.com/documentation/appkit/nsdragginginfo/animatestodestination)。
