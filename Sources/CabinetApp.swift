import AppKit
import SwiftUI

@main @MainActor
enum CabinetApp {
    /// Keep the app, bundle metadata and bundled changelog on the same version.
    static let version = "1.2.0"
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        AppIdentity.installAppIcon(in: app)
        let delegate = CabinetDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class CabinetDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private lazy var model = CabinetModel(beforeUpdateRelaunch: { [weak self] in await self?.prepareForTermination() })
    private var statusItem: NSStatusItem?
    private var preferencesObserver: NSObjectProtocol?
    private var displayedIcon: MenuBarIconStyle?
    private var updatingMenuBarIcon = false
    private var settingsWindow: NSWindow?
    private let tutorial = CabinetTutorialWindow()
    private lazy var tray = CabinetTray(model: model, openSettings: { [weak self] in self?.showSettings() },
                                       navigate: { [weak self] in self?.navigate($0) })
    private var signals: [DispatchSourceSignal] = []
    private var shuttingDown = false
    private var shutdownTask: Task<Void, Never>?
    private var launched = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: AppIdentity.bundleIdentifier)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            other.activate(); NSApp.terminate(nil); return
        }
        launched = true
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Cabinet.Main"
        item.button?.target = self; item.button?.action = #selector(statusClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        updateMenuBarIcon()
        preferencesObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
            object: UserDefaults.standard, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateMenuBarIcon() }
            }
        model.shortcuts.perform = { [weak self] command in
            guard let self else { return }
            if tutorial.handle(command) { return }
            switch command {
            case .openTray: self.toggleTray()
            case .nextRow: self.navigate(.cycle(1))
            case .previousRow: self.navigate(.cycle(-1))
            case .openSettings: self.toggleSettings()
            }
        }
        model.shortcuts.performRow = { [weak self] row in
            guard let self, !tutorial.handleRow(row) else { return }
            navigate(.jump(row))
        }
        model.showTutorial = { [weak self] in self?.showTutorial() }
        model.previewTrayAnimation = { [weak self] in
            guard let self else { return }
            tray.preview(at: statusItem?.isVisible == true ? statusItem?.button : nil)
        }
        model.shortcuts.start(); model.service.start()
        model.notificationCenterLink.start(enabled: model.notificationCenterLinkEnabled)
        model.updates.start()
        for code in [SIGTERM, SIGINT] {
            signal(code, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: code, queue: .main)
            source.setEventHandler {
                // Leave the dispatch callback before AppKit waits for async cleanup on the main queue.
                RunLoop.main.perform(inModes: [.common]) {
                    MainActor.assumeIsolated { NSApp.terminate(nil) }
                }
            }
            source.resume(); signals.append(source)
        }
        if CabinetTutorial.claimFirstPresentation() { showTutorial() }
        else if !model.accessibilityGranted { model.page = .diagnostics; showSettings() }
        else if !model.showMenuBarIcon, model.shortcuts.error(for: .command(.openTray)) != nil {
            model.page = .shortcuts; showSettings()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { if launched { model.refreshPermission() } }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings(); return true
    }

    @objc private func statusClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true { toggleTray(isClick: true) }
        else { tray.dismiss(); navigate(.cycle(1)) }
    }

    private func navigate(_ action: MenuBarRowNavigator.Action) {
        model.refreshPermission()
        if case .showAll = action {} else if !model.accessibilityGranted {
            model.page = .diagnostics; showSettings(); return
        }
        guard !shuttingDown else { return }
        model.navigator.submit(action)
    }

    private func updateMenuBarIcon() {
        // AppKit writes the item's autosaved visibility and notifies defaults before this call returns.
        guard !updatingMenuBarIcon else { return }
        updatingMenuBarIcon = true
        defer { updatingMenuBarIcon = false }
        if let statusItem, statusItem.isVisible != model.showMenuBarIcon {
            tray.dismiss()
            statusItem.isVisible = model.showMenuBarIcon
        }
        let style = MenuBarIconStyle.current
        if displayedIcon != style { statusItem?.button?.image = style.image; displayedIcon = style }
        statusItem?.button?.toolTip = L10n.text("app.statusHint")
        settingsWindow?.title = AppIdentity.displayName
        tutorial.refreshTitle()
    }

    private func toggleTray(isClick: Bool = false) {
        let button = statusItem?.isVisible == true ? statusItem?.button : nil
        tray.toggle(at: button, isClick: isClick)
    }

    private func showTutorial() {
        tray.dismiss()
        tutorial.show(model: model) { [weak self] page in
            self?.model.page = page; self?.showSettings()
        }
    }

    private func toggleSettings() {
        if let window = settingsWindow, window.isKeyWindow, NSApp.isActive, window.isVisible,
           window.isOnActiveSpace, !window.isMiniaturized, !NSApp.isHidden { window.close() }
        else { showSettings() }
    }

    @objc func showSettings() {
        tray.dismiss()
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 660),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = AppIdentity.displayName; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false; window.minSize = NSSize(width: 716, height: 520)
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .canJoinAllApplications]
            window.contentView = NSHostingView(rootView: SettingsView(model: model)); window.delegate = self
            window.setFrameAutosaveName("Cabinet.Settings"); window.center(); settingsWindow = window
        }
        guard let window = settingsWindow else { return }
        model.windowVisible = true; model.refreshPermission()
        // Order the window onto the current Space before activation can select its previous desktop.
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.orderFrontRegardless()
        NSApp.activate(); window.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) { model.windowVisible = false }
    func windowDidBecomeKey(_ notification: Notification) { model.refreshPermission() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard launched else { return .terminateNow }
        Task {
            await prepareForTermination()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Sparkle and a normal quit share one cleanup task, so relaunch cannot bypass restoration.
    private func prepareForTermination() async {
        if let shutdownTask { await shutdownTask.value; return }
        shuttingDown = true
        model.notificationCenterLink.stop()
        model.navigator.stop(); tray.stop()
        model.editor.stop()
        model.service.stop(); model.shortcuts.stop()
        if let preferencesObserver { NotificationCenter.default.removeObserver(preferencesObserver) }
        model.windowVisible = false; model.trayVisible = false
        let task = Task { await model.service.finishRestoringSystemItems() }
        shutdownTask = task
        await task.value
    }
    func applicationWillTerminate(_ notification: Notification) { if launched { model.service.stop() } }
}
