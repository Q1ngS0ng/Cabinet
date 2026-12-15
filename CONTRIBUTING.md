# Contributing to Cabinet

[简体中文](docs/CONTRIBUTING.zh-CN.md) · [README](README.md)

For a first contribution, clarify an instruction, improve a translation or share the steps to reproduce a bug. You can [open an issue](https://github.com/Q1ngSong/Cabinet/issues/new/choose) in English or Chinese without a fork or pull request. For a new feature, describe the task you want to make easier in [Issues](https://github.com/Q1ngSong/Cabinet/issues) before you start coding.

## Choose one topic

**Could a reviewer accept one change and decline the other?** If so, open separate pull requests. Keep the tests, translations and documentation needed for a change in the same PR. For example, a shortcut fix and its regression test go together. A redesign of the tray can be reviewed separately.

## Open a pull request

Please follow [Cabinet’s license](LICENSE) (`GPL-3.0-only`) when submitting changes. Keep applicable third-party notices and identify any imported code.

1. When you [fork Cabinet](https://github.com/Q1ngSong/Cabinet/fork), **uncheck “Copy the main branch only”** so your fork includes `develop`.
2. In your fork, create a branch such as `shortcut-guide` from `develop`. If your fork only has `main`, go to **Branches → New branch** and choose `Q1ngSong/Cabinet` and `develop` under **Source**.
3. Make the change and [check it](#check-your-change). Write commit messages in English. You can add commits to the same branch as you address feedback.
4. Push your branch to your fork. Set the PR base to **`Q1ngSong/Cabinet:develop`** and the source to your branch. Maintainers select reviewed changes from `develop` for stable releases on `main`.

Use one type in the English PR title, for example `docs: explain how to change a shortcut`. Choose the type that best describes the outcome. Branch names need no type prefix.

| Type | Use it for |
| --- | --- |
| `docs` | Guides, examples and reference material |
| `fix` | Correcting a bug |
| `feat` | Adding a capability |
| `refactor` | Restructuring code while preserving behavior |
| `perf` | Improving performance |
| `test` | Changes to tests alone |
| `ci` | Automated checks and build workflows |
| `chore` | Other repository maintenance |

## Check your change

- **Documentation** — Preview the edited pages and follow the links. Check the corresponding page in the other language when instructions change.
- **App text** — Check the [language files](Sources/Resources/Localization) and preserve placeholders. Run `python3 scripts/localization.py` from the repository root.
- **App behavior** — [Build on macOS](README.md#build-locally) and try the affected action. For a menu bar issue, include the Cabinet and macOS versions, Accessibility status and what appeared before and after switching rows. The [menu bar reference](docs/MENUBAR_APIS.md) can help you find the relevant code.

For a bug fix, show the result before and after the change. If you're unsure how to write an automated test, include the steps you tried and what you expected to happen. You can ask for help in the same PR.

Summarize the change, link any related issue and note anything you couldn't verify. Remove personal information from screenshots and diagnostics before sharing.
