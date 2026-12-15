<p align="center">
  <img src="../public/assets/images/banner.png" width="100%" alt="Cabinet" />
</p>

<h1 align="center">屉 · Cabinet</h1>

<p align="center">一款开源的 Mac 菜单栏管理工具。</p>

<p align="center">
  <a href="../LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-15803d?style=flat&amp;labelColor=1c2030" alt="许可：GPL-3.0-only" height="26"></a>
  <a href="#本地构建"><img src="https://img.shields.io/badge/macOS-27-2c3246?style=flat&amp;labelColor=1c2030" alt="macOS 27" height="26"></a>
  <a href="https://q1ngsong.github.io/Cabinet/zh.html"><img src="https://img.shields.io/badge/Website-1c2030?style=flat" alt="网站" height="26"></a>
  <a href="https://github.com/Q1ngSong/Cabinet/releases" title="所有版本的全部 Release 附件累计下载次数"><img src="https://img.shields.io/github/downloads/Q1ngSong/Cabinet/total?style=flat&amp;label=%E4%B8%8B%E8%BD%BD%E9%87%8F&amp;color=4c8dff&amp;labelColor=1c2030" alt="发行附件下载量" height="26"></a>
  <a href="https://github.com/Q1ngSong/Cabinet/releases"><img src="https://img.shields.io/badge/All%20releases-1c2030?style=flat" alt="所有版本" height="26"></a>
  <a href="#社区交流"><img src="https://img.shields.io/badge/QQ%20%E7%BE%A4-096be8?style=flat" alt="QQ 群" height="26"></a>
  <a href="#使用"><img src="https://img.shields.io/badge/Quick%20start-1c2030?style=flat" alt="快速上手" height="26"></a>
  <a href="#支持"><img src="https://img.shields.io/badge/Support-1c2030?style=flat" alt="支持屉" height="26"></a>
  <a href="../README.md" title="English README"><img src="https://img.shields.io/badge/English-7c3aed?style=flat" alt="English" height="26"></a>
  <a href="README.zh-CN.md" title="简体中文 README"><img src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-7c3aed?style=flat" alt="简体中文" height="26"></a>
</p>

<p align="center"><strong>给菜单栏添个小柜子。</strong></p>

<p align="center">
  在意的，留在柜面。其余的，收进抽屉。<br>
  工作一屉，听歌一屉，游戏一屉。<br>
  下一个场景，下一个抽屉，下一组图标。<br>
  让图标随你的生活自由组合。<br>
  让菜单栏回归简单与宁静。
</p>

[下载最新版](https://github.com/Q1ngSong/Cabinet/releases/latest) · [首次安装](#首次安装)

> 🎉 **[屉 1.2.0](https://github.com/Q1ngSong/Cabinet/releases/tag/v1.2.0)**
> 在「Beta 功能测试」中为微信、QQ 或网易邮箱大师开启数字提醒。菜单栏图标旁出现数字时，切到其他行也能看到这个图标，直到数字清零或计时结束。

## 演示

屉（Cabinet）是个开源的 Mac 菜单栏小工具。把图标分成多行后，点一下屉就能切到下一行，也可以用快捷键直接选行。

右键点击屉图标打开托盘，每个抽屉里的图标都会排成一行。下图选中了「工作」，菜单栏上只显示这一行的图标和常驻图标。

[![当前选中「工作」行，常驻图标仍在菜单栏上。旁边展示了鼠标操作和默认快捷键。](../public/assets/images/cabinet-demo-zh-CN.png)](https://q1ngsong.github.io/Cabinet/zh.html#demo)

[看一段演示](https://q1ngsong.github.io/Cabinet/zh.html#demo) · [对比其他菜单栏工具](https://q1ngsong.github.io/Cabinet/zh.html#comparison)

## 下载

[下载最新版 DMG](https://github.com/Q1ngSong/Cabinet/releases/latest)，适用于搭载 Apple 芯片、运行 macOS 27 的 Mac。

### 首次安装

屉由个人维护，暂时还负担不起 Apple 开发者计划的年费。这个版本没有 Developer ID 签名，也没有经过 Apple 公证。

1. 打开 DMG，把屉拖进「应用程序」，再从「应用程序」双击打开。
2. 如果 macOS 提示无法验证开发者，或无法检查应用是否含有恶意软件，请先确认你信任下载来源，再到「系统设置 → 隐私与安全性」点「仍要打开」。具体步骤见 [Apple 官方说明](https://support.apple.com/zh-cn/102445)。
3. 首次打开屉后，还要单独授予「辅助功能」权限，屉才能管理菜单栏图标。可以跟着教程设置，也可以稍后到设置的「诊断」里授权。

屉采用 [GNU GPL（GPL-3.0-only）](../LICENSE)。你也可以[查看源码](../Sources)，[在本地构建](#本地构建)。

## 使用

可以跟随我们的引导体验：

1. 打开「设置 → 菜单栏」，双击行名，把前两行分别改成「工作」和「闲暇」。按 Return 确认，按 Esc 取消。
2. 从「已发现的项目」里把图标拖进相应的行。想常驻菜单栏的图标留在原处就好。在行内拖动可以调整顺序，排好后点「应用」。
3. 按 **⌥1** 切到「工作」，按 **⌥2** 切到「闲暇」。也可以点击屉的菜单栏图标切到下一行，右键点击打开托盘。

一时想不起图标收在哪一行了？先点「显示全部图标」，用完再选一行。原来的分组和顺序都会保留。

正常退出时，屉会把菜单栏恢复原样。如果屉意外退出，下次打开时会尝试恢复输入菜单。

### 默认快捷键

| 操作 | 全局快捷键 | 托盘打开时 |
| --- | --- | --- |
| 上一行 | ⌥← | ↑ 或 Shift-Tab |
| 下一行 | ⌥→ | ↓ 或 Tab |
| 直达指定行 | ⌥1–⌥9 | 1–9 |
| 打开托盘 | ⌥M | — |
| 关闭托盘 | — | Esc |
| 打开或关闭设置 | ⌥/ | — |

在「设置 → 快捷键」里改了全局快捷键，教程也会跟着改。想再练一遍，可以从设置或「快速上手」重新打开教程。

设置里有浅色和深色两种液态玻璃外观，还有 20 款菜单栏图标可选。默认那款叫「错屉」。

点设置窗口左上角的应用图标，可以找到「致谢」「快速上手」「更新日志」和「支持」。

## 常见问题

### 同一个图标可以放进多行吗？

可以。比如日历已经放在「工作」里，开会时也要用。只要从「已发现的项目」里把日历再拖到「会议」，点「应用」，两行里就都有日历了。

如果直接把日历从「工作」拖到「会议」，它就从「工作」里移走了。

同一个应用的多个图标会一起显示或隐藏。屉支持的系统图标可以单独分组。

### 屉需要屏幕录制权限吗？

不需要。[图标预览](MENUBAR_APIS.zh-CN.md#使用屉的功能操作入口与依赖)用的是应用自带的图标。屉需要「辅助功能」权限来显示和隐藏菜单栏图标。

如果切换后图标没变，可以打开「诊断」，检查辅助功能权限和菜单栏状态。这里也能查看出错原因、复制诊断信息。

## 本地构建

需要包含 macOS 27 SDK 的 Xcode 或 Command Line Tools。本次使用 Swift 6.4 构建，Swift Package Manager 会下载用于应用内更新的 Sparkle。

屉使用 macOS 私有菜单栏接口，系统更新后可能需要适配。

```sh
sh scripts/build.sh
```

构建产物位于 `dist/Cabinet.app`。源码副本默认使用临时签名，不需要维护者的证书。通过诊断页前往系统设置授予辅助功能权限；无需屏幕录制权限。临时签名在重新构建后可能需要重新授权，长期安装使用时应保持签名身份一致。

使用自己的证书时，可在构建前设置 `CABINET_SIGNING_IDENTITY`。本地可选的 `Configuration/signing.json` 用于固定证书，已加入忽略列表；存在此配置时，构建会校验固定身份，不会静默退回临时签名。维护者的本机签名配置不随源码分发。

## 从哪里读代码

[CabinetApp](../Sources/CabinetApp.swift) 启动应用，[CabinetModel](../Sources/CabinetModel.swift) 连接行切换、设置和托盘。

| 想改什么 | 从这里开始 |
| --- | --- |
| 扫描后显示哪些图标 | [项目发现](../Sources/MenuBar/Discovery/NativeMenuBarInventory.swift) 记录每个进程的读取结果，[清单缓存](../Sources/MenuBar/Discovery/MenuBarInventoryCache.swift) 决定读取不完整时保留哪些项目。同一应用可以有多个图标。 |
| 切换行时的行为 | [行导航](../Sources/MenuBar/MenuBarRowNavigator.swift) 选择目标行，[NativeMenuBarService](../Sources/MenuBar/NativeMenuBarService.swift) 负责显隐和故障恢复。项目按 `selectionKey` 分配到行。 |
| 设置和托盘 | [编辑器](../Sources/Settings/NativeMenuBarRowsSettingsModel.swift) 保存尚未应用的草稿。[托盘](../Sources/MenuBar/Tray/CabinetTray.swift) 通过 `CabinetModel.trayContent` 读取已应用的行。 |
| 快捷键 | [CabinetShortcut](../Sources/Shortcuts/CabinetShortcut.swift) 定义按键匹配规则，[CabinetShortcuts](../Sources/Shortcuts/CabinetShortcuts.swift) 注册快捷键。 |

在仓库根目录运行 `python3 scripts/localization.py` 和 `python3 scripts/contributors.py` 检查随应用分发的数据。只有本地存在 `Tests/CabinetTests` 目录时，Swift 才会启用测试目标。修改菜单栏行为时，请说明操作步骤、预期出现的图标和实际看到的图标。

## 关键接口参考

[菜单栏核心功能与接口参考](MENUBAR_APIS.zh-CN.md) · [English](MENUBAR_APIS.md)：先介绍项目发现、权限、可见性控制与恢复，再说明行切换、托盘及快捷键所依赖的接口，供开发者学习和审核。

## 参与贡献

Fork 仓库时，请**取消勾选「Copy the main branch only」**，这样你的 Fork 就会包含 `develop`。按[贡献指南](CONTRIBUTING.zh-CN.md)从 `develop` 新建分支，再向 `Q1ngSong/Cabinet:develop` 提交 PR。

不方便提交 PR？可以直接[提 Issue](https://github.com/Q1ngSong/Cabinet/issues/new/choose) 反馈问题或提出建议，无需 Fork。中英文都可以。

## 社区交流

想看看大家怎么整理菜单栏？[加入 Cabinet QQ 群](https://qm.qq.com/q/2685aEFmmM)，也可以在 QQ 中搜索群号 **1140285140**。

## 支持

如需支持后续开发，可点击设置窗口左上角的应用图标，打开「支持」。

## 关于开源许可证的变更

屉（Cabinet）已由 MIT 许可证转为 [GNU 通用公共许可证第 3 版](../LICENSE)（`GPL-3.0-only`）。本次许可变更已获得全体贡献者的同意。

本次变更不会影响普通用户的日常使用，也不会影响开发者参与项目开发。我们依然欢迎任何人学习源码、提交改进、修复问题和参与贡献。

我们希望通过此次调整，保护社区共同创造的成果，避免项目代码在未经授权的情况下被用于闭源软件的分发。

如果你对外分发基于屉且受 GPL 约束的衍生应用，须以相同的许可证授权该应用，并按许可证要求向接收者提供对应的源代码。无论是个人还是组织，无论是否借助 AI Agent 开发，都适用这一规则。

包括 [v1.1.1](https://github.com/Q1ngSong/Cabinet/blob/v1.1.1/LICENSE) 在内，此前以 MIT 许可证发布的版本仍适用原有许可条款。

**感谢每一位用户和贡献者对屉的支持。**

## 许可

版权所有 (c) 2026 Yuyang Zhang。屉按 [GPL-3.0-only](../LICENSE) 授权，不提供担保。

分发修改版时，请标明改动及日期。分发二进制文件时，请按协议提供对应源码及所需构建脚本。

帮助窗口使用 MIT 许可的 Marked，完整归属说明见[第三方致谢](../THIRD_PARTY_NOTICES.md)。
