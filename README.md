<p align="center">
  <img src="public/assets/images/banner.png" width="100%" alt="Cabinet" />
</p>

<h1 align="center">Cabinet</h1>

<p align="center">An open-source menu bar manager for macOS.</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-15803d?style=flat&amp;labelColor=1c2030" alt="License: GPL-3.0-only" height="26"></a>
  <a href="#build-locally"><img src="https://img.shields.io/badge/macOS-27-2c3246?style=flat&amp;labelColor=1c2030" alt="macOS 27" height="26"></a>
  <a href="https://q1ngsong.github.io/Cabinet/"><img src="https://img.shields.io/badge/Website-1c2030?style=flat" alt="Website" height="26"></a>
  <a href="https://github.com/Q1ngSong/Cabinet/releases" title="Total downloads of all release assets across all versions"><img src="https://img.shields.io/github/downloads/Q1ngSong/Cabinet/total?style=flat&amp;label=Downloads&amp;color=4c8dff&amp;labelColor=1c2030" alt="Release asset downloads" height="26"></a>
  <a href="https://github.com/Q1ngSong/Cabinet/releases"><img src="https://img.shields.io/badge/All%20releases-1c2030?style=flat" alt="All releases" height="26"></a>
  <a href="#use"><img src="https://img.shields.io/badge/Quick%20start-1c2030?style=flat" alt="Quick start" height="26"></a>
  <a href="#support"><img src="https://img.shields.io/badge/Support-1c2030?style=flat" alt="Support Cabinet" height="26"></a>
  <a href="README.md" title="English README"><img src="https://img.shields.io/badge/English-7c3aed?style=flat" alt="English" height="26"></a>
  <a href="docs/README.zh-CN.md" title="简体中文 README"><img src="https://img.shields.io/badge/%E7%AE%80%E4%BD%93%E4%B8%AD%E6%96%87-7c3aed?style=flat" alt="简体中文" height="26"></a>
</p>

<p align="center"><strong>A nightstand for your menu bar.</strong></p>

<p align="center">
  Your favorites on top. The rest in drawers.<br>
  One for work, one for music, one for games.
</p>

<p align="center">
  When the day winds down, one click<br>
  puts your work icons out of sight<br>
  and your music controls within reach.
</p>

[Download Cabinet](https://github.com/Q1ngSong/Cabinet/releases/latest) · [Installation guide](#first-installation) · [简体中文](docs/README.zh-CN.md)

> 🎉 **[Cabinet 1.2.0](https://github.com/Q1ngSong/Cabinet/releases/tag/v1.2.0)**
> In **Beta Testing**, enable count alerts for WeChat, QQ, or NetEase Mail Master. When a number appears next to an app’s menu bar icon, you can see the icon on every row until the count clears or the timer expires.

## Demo

Cabinet is a small, open-source menu bar manager for macOS. Group your icons into rows. Click Cabinet's menu bar icon to switch to the next row, or use a keyboard shortcut to jump straight to the one you want.

Right-click the icon to open the tray, where each drawer appears as a row of icons. Here, **Work** is selected. Its icons appear alongside the ones you always keep in view.

[![The Work row is selected and pinned icons remain visible. The accompanying guide shows mouse controls and default keyboard shortcuts.](public/assets/images/cabinet-demo-en.png)](https://q1ngsong.github.io/Cabinet/#demo)

[Watch the demo](https://q1ngsong.github.io/Cabinet/#demo) · [Compare menu bar apps](https://q1ngsong.github.io/Cabinet/#comparison)

## Download

[Download the latest DMG](https://github.com/Q1ngSong/Cabinet/releases/latest) for Macs with Apple Silicon running macOS 27.

### First installation

Cabinet is independently maintained. The annual Apple Developer Program fee is outside our budget for now. This release has no Developer ID signature and hasn't been notarized by Apple.

1. Open the DMG and drag Cabinet into **Applications**. Then open the **Applications** folder and double-click Cabinet.
2. If macOS can't verify the developer or check Cabinet for malicious software, continue only if you trust the download. Go to **System Settings → Privacy & Security** and click **Open Anyway**. See [Apple's instructions](https://support.apple.com/en-us/102445).
3. Cabinet needs separate **Accessibility** permission to manage menu bar icons. Grant access during the first-run tutorial or later in Cabinet under **Settings → Diagnostics**.

Cabinet is licensed under the [GNU GPL (GPL-3.0-only)](LICENSE). You can [read the source](Sources) and [build it yourself](#build-locally).

## Use

Try the built-in tutorial to practice switching rows. When you're ready to use your own icons, start with two rows.

1. In **Settings → Menu bar**, double-click a row name to edit it. Name the first two rows **Work** and **Play**. Press Return to confirm or Esc to cancel.
2. Drag icons from **Discovered items** into either row. Leave everyday icons in place to keep them visible. Drag within a row to reorder the icons, then click **Apply**.
3. Press **⌥1** for Work or **⌥2** for Play. Click Cabinet's menu bar icon to go to the next row, or right-click it to open the tray.

Can't remember which row an icon is in? Choose **Show all icons**, then select a row again when you're done. Your groups and icon order stay the same.

When you quit Cabinet normally, it restores your menu bar. After an unexpected quit, Cabinet tries to restore the input menu the next time you open it.

### Default keyboard shortcuts

| Action | Global shortcut | With the tray open |
| --- | --- | --- |
| Previous row | ⌥← | ↑ or Shift-Tab |
| Next row | ⌥→ | ↓ or Tab |
| Jump to a row | ⌥1–⌥9 | 1–9 |
| Open the tray | ⌥M | — |
| Close the tray | — | Esc |
| Show or hide Settings | ⌥/ | — |

If you change your global shortcuts in **Settings → Shortcuts**, the tutorial uses your new key combinations. You can replay it from Settings or **Getting started**.

In Settings, you can choose light or dark Liquid Glass and pick one of 20 menu bar icons. The default icon is called Offset.

Click the app icon in the upper left of Settings for Thanks, Getting started, Changelog and Support.

## FAQ

### Can I show the same icon in more than one row?

Yes. If Calendar is already in Work, drag it from **Discovered items** into Meetings and click **Apply**. You'll see Calendar in both rows.

Dragging Calendar directly from Work to Meetings moves it out of Work.

Icons from the same app appear and disappear together. You can place supported system icons in separate rows.

### Does Cabinet need Screen Recording permission?

No. Cabinet uses the app's own icon for [previews](docs/MENUBAR_APIS.md#using-cabinet-feature-entry-points-and-dependencies). It needs **Accessibility** access to show and hide menu bar items.

If the icons don't change when you switch rows, open **Settings → Diagnostics** to check Accessibility access and menu bar status. You can also see what went wrong and copy a diagnostic report there.

## Build locally

Requires macOS 27 and an Xcode or Command Line Tools installation containing the macOS 27 SDK. This snapshot is built with Swift 6.4. Swift Package Manager downloads Sparkle for in-app updates.

Cabinet uses private macOS menu-bar interfaces, so future system updates may require compatibility changes.

```sh
sh scripts/build.sh
```

The application is written to `dist/Cabinet.app`. Source checkouts use ad-hoc signing and do not require the maintainer’s certificate. Grant Accessibility access through Diagnostics; Screen Recording access is not required. Ad-hoc rebuilds can require Accessibility reauthorization, so keep a consistent signing identity for an installed build.

To use your own certificate, set `CABINET_SIGNING_IDENTITY` when building. An optional, ignored `Configuration/signing.json` can pin a local certificate; when present, the build checks that identity and never silently falls back. The maintainer’s local signing configuration is not distributed.

## Find your way around the code

[CabinetApp](Sources/CabinetApp.swift) starts the app. [CabinetModel](Sources/CabinetModel.swift) connects row navigation, settings, and the tray.

| If you want to change… | Start here |
| --- | --- |
| Which icons appear after a scan | [Discovery](Sources/MenuBar/Discovery/NativeMenuBarInventory.swift) records what each process returned. The [inventory cache](Sources/MenuBar/Discovery/MenuBarInventoryCache.swift) decides what survives an incomplete scan. One app can own several icons. |
| What happens when you switch rows | The [navigator](Sources/MenuBar/MenuBarRowNavigator.swift) selects a row. [NativeMenuBarService](Sources/MenuBar/NativeMenuBarService.swift) applies visibility and handles recovery. Row membership uses `selectionKey`. |
| Settings or the tray | The [editor](Sources/Settings/NativeMenuBarRowsSettingsModel.swift) holds unsaved changes. The [tray](Sources/MenuBar/Tray/CabinetTray.swift) reads `CabinetModel.trayContent` to show applied rows. |
| Shortcuts | [CabinetShortcut](Sources/Shortcuts/CabinetShortcut.swift) defines key matching. [CabinetShortcuts](Sources/Shortcuts/CabinetShortcuts.swift) registers bindings. |

Run `python3 scripts/localization.py` and `python3 scripts/contributors.py` from the repository root to check bundled data. The Swift test target is enabled only when `Tests/CabinetTests` exists locally. For a menu bar change, include the steps you tried, the expected icons, and the icons you actually saw.

## Key API references

[Menu-bar feature and API reference](docs/MENUBAR_APIS.md) — core discovery, permission, visibility and recovery APIs, followed by the interfaces behind row switching, tray controls, and shortcuts.

## Contributing

When you fork Cabinet, **uncheck “Copy the main branch only”** to include `develop`. Follow the [contribution guide](CONTRIBUTING.md) to create a branch from `develop` and open a pull request against `Q1ngSong/Cabinet:develop`.

You can also [open an issue](https://github.com/Q1ngSong/Cabinet/issues/new/choose) in English or Chinese to report a bug or suggest an improvement. No fork or pull request is required.

## Support

To support development, click the app icon in the top-left corner of Settings and open **Support**.

## Change to Cabinet’s open source license

Cabinet has moved from the MIT License to the [GNU General Public License](LICENSE), version 3 only (`GPL-3.0-only`). All contributors have agreed to this license change.

You can keep using Cabinet as usual. We continue to welcome everyone who wants to study the source, suggest improvements, fix bugs, or contribute in other ways.

We want to protect the work our community has built together and prevent its distribution as part of closed-source software without permission.

If you distribute a derivative app based on Cabinet that falls under the GPL, you must license it under the same terms and make the corresponding source code available to recipients. This applies to individuals and organizations alike, whether or not they use AI agents to help develop the app.

Earlier releases distributed under the MIT License, including [v1.1.1](https://github.com/Q1ngSong/Cabinet/blob/v1.1.1/LICENSE), retain their original terms.

**Thank you to everyone who uses or contributes to Cabinet.**

## License and attribution

Copyright (c) 2026 Yuyang Zhang. Cabinet is licensed under [GPL-3.0-only](LICENSE) and comes without warranty.

When distributing a modified version, identify and date your changes. When distributing binaries, provide the corresponding source code, including the scripts needed to build them.

The help window includes Marked under its MIT license. See [third-party notices](THIRD_PARTY_NOTICES.md).
