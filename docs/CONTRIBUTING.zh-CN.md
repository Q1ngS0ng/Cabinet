# 参与屉的开发

[English](../CONTRIBUTING.md) · [项目介绍](README.zh-CN.md)

第一次参与，可以从补充一条操作说明、修正一处翻译，或提供一组简短的复现步骤开始。不方便提交 PR 时，可以直接用中文或英文[提 Issue](https://github.com/Q1ngSong/Cabinet/issues/new/choose)，无需 Fork。想增加新功能时，建议先在 [Issues](https://github.com/Q1ngSong/Cabinet/issues) 里说说你想让哪件事变得更方便。

## 一次只讨论一个主题

**审核者能否接受其中一项改动，同时拒绝另一项？** 如果可以，就分开提 PR。同一项改动所需的测试、翻译和文档放在一起。例如，修复快捷键问题时，把回归测试放进同一个 PR。托盘界面的重新设计可以另开一个 PR。

## 提交 PR

提交改动时，请遵循[屉的许可证](../LICENSE)（`GPL-3.0-only`）。引入其他项目的代码时，请注明来源并保留相应的许可声明。

1. [Fork 仓库](https://github.com/Q1ngSong/Cabinet/fork)时，请**取消勾选「Copy the main branch only」**，这样你的 Fork 就会包含 `develop`。
2. 在自己的 Fork 里从 `develop` 新建分支，例如 `shortcut-guide`。如果之前只复制了 `main`，打开 **Branches → New branch**，在 **Source** 下选择仓库 `Q1ngSong/Cabinet` 和分支 `develop`。
3. 完成改动并[检查结果](#检查改动)。Git 提交信息用英文。收到审核意见后，可以继续向同一分支追加提交。
4. 把分支推送到自己的 Fork。提交 PR 时，目标选 **`Q1ngSong/Cabinet:develop`**，来源选自己的分支。维护者从 `develop` 中选取已审核的改动，随稳定版更新 `main`。

PR 标题用英文，例如 `docs: explain how to change a shortcut`。根据改动的主要目的选一个类型。分支名无需加类型前缀。

| 类型 | 适用范围 |
| --- | --- |
| `docs` | 指南、示例和参考文档 |
| `fix` | 修复问题 |
| `feat` | 新增功能 |
| `refactor` | 调整代码结构，保持行为不变 |
| `perf` | 性能优化 |
| `test` | 只改测试 |
| `ci` | 自动检查和构建流程 |
| `chore` | 其他仓库维护工作 |

## 检查改动

- **文档** — 预览改过的页面，点开链接。如果操作步骤有变动，也核对另一种语言的对应页面。
- **应用文案** — 核对[语言文件](../Sources/Resources/Localization)，保留占位符。在仓库根目录运行 `python3 scripts/localization.py`。
- **应用行为** — 在 macOS 上[本地构建](README.zh-CN.md#本地构建)，试一下受影响的操作。反馈菜单栏问题时，写明屉和 macOS 的版本、辅助功能权限状态，以及切换行前后看到了哪些图标。可以从[菜单栏接口参考](MENUBAR_APIS.zh-CN.md)查找相关代码。

修复问题时，写明修改前后的实际结果。如果不确定怎么写自动化测试，先提供手动操作步骤和预期结果，可以直接在这个 PR 里请大家帮忙。

在 PR 描述里简述改动，附上相关议题，说明哪些情况还没验证。分享截图或诊断信息前，请先移除个人信息。
