# Menu-bar features and key APIs

English · [简体中文](MENUBAR_APIS.zh-CN.md) · [Back to README](../README.md)

Cabinet checks Accessibility access, reads the menu bar items and identifies the process that owns each one. When you switch rows, Cabinet works out which items to show based on the selected row and the icons you keep visible. It then asks macOS to update the menu bar. If the operation fails or the app quits, Cabinet tries to restore the previous state.

**Reading an item and controlling its visibility are separate operations.** Cabinet may have Accessibility access before the system is ready to show or hide items.

This reference covers menu bar behavior. It omits general app setup, appearance, drawing and packaging. The English and Chinese tables use the same IDs.

- **Public** means the API is part of the public macOS SDK.
- **Mixed** means Cabinet uses a public API but also depends on a system protocol or element hierarchy that may change.
- **Private** means the framework or protocol is undocumented.

The notes cover macOS 27 and do not establish compatibility with other versions or devices. The API review took place on 2026-12-07. Source links were checked against the development branch on 2026-12-12, so some details may differ from the latest release.

## Menu-item discovery and permission

Cabinet identifies each item and the process that owns it. Reading this metadata leaves the item in place and captures no pixels.

| ID | Feature | API / protocol dependency | Classification | Implementation and review notes | Source |
| --- | --- | --- | --- | --- | --- |
| D01 | Check Accessibility access | `AXIsProcessTrusted`, `AXIsProcessTrustedWithOptions` [A7](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions) | Public | Cabinet checks permission before reading menu bar items. The prompt opens asynchronously, so the check returns the status at the time of the call. After approval, Cabinet still needs to check whether it can change visibility. | [CabinetModel.swift:120](../Sources/CabinetModel.swift#L120) |
| D02 | Read menu bar item metadata | `AXUIElementCreateApplication`, `CopyAttributeValue`, `CopyMultipleAttributeValues`, `AXValueGetValue` [A8](https://developer.apple.com/documentation/applicationservices/axuielement_h) | Public | Cabinet reads each item's role, identifier, name, position and size. The result contains no icon pixels. Handle a missing process separately from one that has stopped responding. | [AXRead.swift:25](../Sources/Core/AXRead.swift#L25) |
| D03 | Limit traversal and check ownership | `AXUIElementGetAttributeValueCount`, `CopyAttributeValues`, `GetPid`, `SetMessagingTimeout` [A8](https://developer.apple.com/documentation/applicationservices/axuielement_h) | Public | Cabinet limits how many children it reads and checks which process owns them. The 0.15-second AXRead timeout applies to each call. A full scan can take longer. A timeout tells us nothing about how many children there are. | [AXRead.swift:100](../Sources/Core/AXRead.swift#L100) |
| D04 | Find menu extras and items drawn by a proxy | `AXExtrasMenuBar` (SDK: `kAXExtrasMenuBarAttribute`) [H3]; MenuBarAgent / TextInputMenuAgent tree shapes | Mixed | Cabinet reads menu extras first and checks renderer nodes when needed. The SDK header declares the attribute. Process names, proxy relationships and tree structure can change, so verify them at runtime. | [NativeMenuBarInventory.swift:486](../Sources/MenuBar/Discovery/NativeMenuBarInventory.swift#L486) |

## Visibility control and recovery

Cabinet builds an allowlist from the selected row and pinned icons. It uses bundle identifiers for apps and numeric IDs for recognized system items. The input menu has its own notification and recovery mechanism.

| ID | Feature | API / protocol dependency | Classification | Implementation and review notes | Source |
| --- | --- | --- | --- | --- | --- |
| V01 | Load the framework that controls visibility | `dlopen`, `NSClassFromString`, `NSSelectorFromString`; MenuBarClientCore.framework | Private target / public runtime tools | Cabinet uses public runtime functions to load a private framework. The ABI can change even when the OS version and selector checks pass. | [NativeMenuBarVisibility.swift:198](../Sources/MenuBar/NativeMenuBarVisibility.swift#L198) |
| V02 | Show the selected row and pinned items | `MBAssessmentModeConfiguration`, `MBAssessmentModeAssertion`; `initWithAllowedSystemItems:allowedBundleIdentifiers:`, `activateWithConfiguration:completionHandler:`, `invalidate` | Private | Cabinet applies the allowlist and invalidates the assertion during recovery. Dynamic Objective-C calls must match the ABI, keep blocks alive and handle late callbacks. A failure should lift restrictions to avoid hiding more items. | [NativeMenuBarVisibility.swift:200](../Sources/MenuBar/NativeMenuBarVisibility.swift#L200) |
| V03 | Control recognized system icons | Numeric system-item mapping (battery…controlCenter) | Project mapping / private protocol | Cabinet maps system items to numeric identifiers. It controls values 0 through 8 and keeps 0 through 255 in the default allowlist. Apple provides no public enum for this mapping. Leave unknown values uninterpreted. | [NativeMenuBarSystemItem.swift:3](../Sources/MenuBar/NativeMenuBarSystemItem.swift#L3) |
| V04 | Check input menu visibility | `CFPreferencesCopyAppValue`, `CFPreferencesAppSynchronize`; `visible` in `com.apple.TextInputMenu` | Mixed | Cabinet reads the setting again after a change or a restore. The read APIs are public, but the meaning of the system preferences domain and key may change. A nil value means the state is unknown. | [NativeInputMenuVisibility.swift:26](../Sources/MenuBar/SystemItems/NativeInputMenuVisibility.swift#L26) · [SystemItemRecoveryRecord.swift:19](../Sources/MenuBar/SystemItems/SystemItemRecoveryRecord.swift#L19) |
| V05 | Ask macOS to show or hide the input menu | `DistributedNotificationCenter.postNotificationName`; `com.apple.controlcenter.setting.statusItemInsert/Remove` | Mixed / undocumented notification protocol | On supported configurations, Cabinet sends a notification with identifier set to TextInputMenu. Posting the request does not confirm success. Cabinet reads the setting again to check the result. | [NativeInputMenuVisibility.swift:28](../Sources/MenuBar/SystemItems/NativeInputMenuVisibility.swift#L28) |
| V06 | Restore the input menu after an interruption or on quit | `CFPreferencesSetAppValue`, `CFPreferencesAppSynchronize` (application-owned domain) | Public + project recovery protocol | Cabinet saves the original setting in its own preferences before requesting a change. Saving this record leaves the system visible key untouched. Check recovery on normal quit and after relaunch. Clear the record only once restoration is confirmed. | [SystemItemRecoveryRecord.swift:11](../Sources/MenuBar/SystemItems/SystemItemRecoveryRecord.swift#L11) |

## Using Cabinet: feature entry points and dependencies

Use the table to trace an action from the menu bar, tray or Settings to its implementation.

| ID | Feature | API / protocol dependency | Classification | Implementation and review notes | Source |
| --- | --- | --- | --- | --- | --- |
| F01 | Create the Cabinet menu bar icon | `NSStatusBar.system.statusItem(withLength:)`, `NSStatusItem.button` [A1](https://developer.apple.com/documentation/appkit/nsstatusbar) | Public | Cabinet creates and retains its own status item. This API gives it no control over icons from other apps. | [CabinetApp.swift:40](../Sources/CabinetApp.swift#L40) |
| F02 | Switch rows or open the tray | `NSControl.sendAction(on:)`, `NSEvent.type / modifierFlags` | Public | The button handles mouse events locally. Releasing the left button advances to the next row. Right-click or Control-click opens the tray on release. | [CabinetApp.swift:43](../Sources/CabinetApp.swift#L43) |
| F03 | Show or hide Cabinet's own icon | `NSStatusItem.isVisible` | Public | Cabinet toggles its own icon according to the setting. It uses a separate private interface for other apps. Autosaving preferences can trigger another update before the first one finishes. | [CabinetApp.swift:115](../Sources/CabinetApp.swift#L115) |
| F04 | Global shortcuts for rows, the tray and Settings | `RegisterEventHotKey`, `UnregisterEventHotKey`, `InstallEventHandler` [H4], `CGEvent.tapCreate` | Public Carbon and Core Graphics | Cabinet registers standard shortcuts with Carbon. For shortcuts that distinguish left and right modifier keys, a session event tap listens for key presses and releases. The tap requires Accessibility access. | [CabinetShortcuts.swift:168](../Sources/Shortcuts/CabinetShortcuts.swift#L168) · [ShortcutEventMonitor.swift:18](../Sources/Shortcuts/ShortcutEventMonitor.swift#L18) |
| F05 | Navigate and close the tray | `NSResponder.keyDown(with:)`, `NSEvent.keyCode / modifierFlags / isARepeat` | Public | The tray window handles these keys locally. Tab, Shift-Tab and the up and down arrows cycle through rows. Number keys select a row. Escape closes the tray. Cabinet’s navigation code handles the selection. | [MenuBarRowsView.swift:205](../Sources/MenuBar/Tray/MenuBarRowsView.swift#L205) |
| F06 | Cycle through visible rows or show all icons | `MenuBarRowNavigator.submit` → `MenuBarService.switchRow / resetLayout` | Project logic; ultimately depends on V01–V06 | macOS has no API for menu bar rows. Cabinet selects the target row, calculates the allowlist and queues the changes. Show all icons removes the restrictions without moving individual icons. | [MenuBarRowNavigator.swift:32](../Sources/MenuBar/MenuBarRowNavigator.swift#L32) |
| F07 | Move and reorder icons in Settings | `NSItemProvider`, `Transferable`, `UTType`, `NSDraggingDestination`, `NSDraggingInfo` | Public + project membership logic | The drag data identifies the source row. Moving an icon edits the draft until you click Apply. The system status item stays in place during the drag. Cabinet disables the settling animation during prepare. | [MenuBarItemDrag.swift:8](../Sources/Settings/MenuBarItemDrag.swift#L8) |
| F08 | Show which app owns an item | `NSRunningApplication.icon`, `NSWorkspace.urlForApplication / icon(forFile:)` | Public | Cabinet builds previews from each app’s own artwork. It does not capture the menu bar or request Screen Recording permission. | [MenuBarIconCache.swift:69](../Sources/MenuBar/MenuBarIconCache.swift#L69) |
| F09 | Identify the current input source | `TISCopyCurrentKeyboardInputSource`, `TISGetInputSourceProperty` [H1] | Public Carbon | Several input sources can share a host. Cabinet looks up and caches the icon by input source ID. The IconRef fallback uses NSImage(iconRef:), deprecated in macOS 11 [H2]. | [MenuBarSystemIcons.swift:134](../Sources/MenuBar/MenuBarSystemIcons.swift#L134) |

## Menu bar number alerts (Beta)

Stable checks only selected, verified apps. All lets users select other eligible apps. Returning to Stable clears selections outside that scope. Regular icon discovery is independent of this setting.

The [reader](../Sources/MenuBar/BadgeReveal/MenuBarBadgeReader.swift) uses existing Accessibility access to read `AXTitle` on the target process's menu bar items. It checks child counts before copying and visits at most 128 children per process per batch. Whitespace or zero indicates an empty count. Positive integers give the current count. Without a usable title the reading is unavailable. Color changes and dots alone cannot signal unread messages here.

The [monitor](../Sources/MenuBar/BadgeReveal/BadgeRevealMonitor.swift) takes the highest usable count per app and waits two seconds after each batch before polling again. A failed read keeps the last valid count for that process without extending its timer. A confirmed zero replaces it, and removing the process drops its count. The menu bar service temporarily excludes alerting apps from the current row's hidden set without changing row membership.

## API documentation and SDK evidence

- [A1: NSStatusBar](https://developer.apple.com/documentation/appkit/nsstatusbar)
- [A4: NSRunningApplication.icon](https://developer.apple.com/documentation/appkit/nsrunningapplication/icon)
- [A5: NSWorkspace icon APIs](https://developer.apple.com/documentation/appkit/nsworkspace)
- [A7: AXIsProcessTrustedWithOptions](https://developer.apple.com/documentation/applicationservices/1459186-axisprocesstrustedwithoptions)
- [A8: AXUIElement](https://developer.apple.com/documentation/applicationservices/axuielement_h)

These headers ship with the **macOS SDK** in Xcode or Command Line Tools; they are not files in the Cabinet repository. Their declarations and comments document parameters, properties, and deprecation information.

| Marker | Header (framework) | Purpose |
| --- | --- | --- |
| H1 | `TextInputSources.h` (Carbon / HIToolbox) | Input-source queries, property semantics, and ownership |
| H2 | `NSImage.h` (AppKit) | Deprecation declaration for `initWithIconRef:` |
| H3 | `AXAttributeConstants.h` (ApplicationServices / HIServices) | `kAXExtrasMenuBarAttribute` maps to `AXExtrasMenuBar` |
| H4 | `CarbonEvents.h` (Carbon / HIToolbox) | Global hotkey declarations, including `RegisterEventHotKey` |

To locate a header on your machine, such as `CarbonEvents.h`, install ripgrep and run:

```sh
rg --files "$(xcrun --show-sdk-path)/System/Library/Frameworks" | rg '/CarbonEvents\.h$'
```

The command prints the file’s full path in the active SDK; open that path in your editor. Replace the final filename to locate another header.

For drag/drop, see [NSDraggingDestination](https://developer.apple.com/documentation/appkit/nsdraggingdestination) and [animatesToDestination](https://developer.apple.com/documentation/appkit/nsdragginginfo/animatestodestination).
