import AppKit
import ApplicationServices
import Observation
import ServiceManagement

enum CabinetPage: String, CaseIterable {
    case menuBar, shortcuts, settings, beta, diagnostics
    var title: String {
        switch self {
        case .settings: L10n.text("app.settings")
        case .shortcuts: L10n.text("app.shortcuts")
        case .menuBar: L10n.text("app.menuBar")
        case .beta: L10n.text("app.beta")
        case .diagnostics: L10n.text("app.diagnostics")
        }
    }
    var symbol: String {
        switch self {
        case .settings: "gearshape"
        case .shortcuts: "keyboard"
        case .menuBar: "menubar.rectangle"
        case .beta: "testtube.2"
        case .diagnostics: "waveform.path.ecg"
        }
    }
}

@MainActor @Observable
final class CabinetModel {
    var page: CabinetPage = .menuBar { didSet { updateObservation() } }
    let service: NativeMenuBarService
    let editor: NativeMenuBarRowsSettingsModel
    let navigator: MenuBarRowNavigator
    let shortcuts: CabinetShortcuts
    let updates: AppUpdates
    let notificationCenterLink: NotificationCenterLink
    @ObservationIgnored var showTutorial: () -> Void = {}
    @ObservationIgnored var previewTrayAnimation: () -> Void = {}
    var accessibilityGranted = AXIsProcessTrusted()
    var launchAtLogin = SMAppService.mainApp.status == .enabled
    var settingsError: String?
    private(set) var checkingDiagnostics = false
    private(set) var diagnosticsCheckedAt: Date?
    @ObservationIgnored private let log = DiagnosticLog("diagnostics")
    var windowVisible = false { didSet { updateObservation() } }
    var trayVisible = false { didSet { updateObservation() } }
    var language: String {
        get { L10n.language }
        set { L10n.language = newValue; editor.refreshLanguage() }
    }
    var appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system" {
        didSet { UserDefaults.standard.set(appearance, forKey: "appearance"); applyAppearance() }
    }
    var showMenuBarIcon = UserDefaults.standard.object(forKey: "showMenuBarIcon") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showMenuBarIcon, forKey: "showMenuBarIcon") }
    }
    var badgeRevealDuration = BadgeRevealDuration(
        rawValue: UserDefaults.standard.integer(forKey: "badgeRevealDurationBeta")) ?? .untilClear {
        didSet {
            UserDefaults.standard.set(badgeRevealDuration.rawValue, forKey: "badgeRevealDurationBeta")
            service.badgeReveal.duration = badgeRevealDuration
        }
    }
    var badgeSelection = BadgeRevealSelection(defaults: .standard) {
        didSet {
            badgeSelection.save(to: .standard)
            service.setBadgeRevealApps(badgeSelection.monitoredApps)
        }
    }
    var notificationCenterLinkEnabled = UserDefaults.standard.bool(forKey: "notificationCenterLinkBeta") {
        didSet {
            UserDefaults.standard.set(notificationCenterLinkEnabled, forKey: "notificationCenterLinkBeta")
            notificationCenterLink.setEnabled(notificationCenterLinkEnabled)
        }
    }
    var trayAnimationEffect = MenuBarTrayAnimation.Effect(rawValue:
        UserDefaults.standard.string(forKey: "trayAnimationEffect") ?? "") ?? .genie {
        didSet { UserDefaults.standard.set(trayAnimationEffect.rawValue, forKey: "trayAnimationEffect") }
    }
    var trayAnimationDuration = max(MenuBarTrayAnimation.durationRange.lowerBound,
        min(MenuBarTrayAnimation.durationRange.upperBound,
            UserDefaults.standard.object(forKey: "trayAnimationDuration") as? Double ?? MenuBarTrayAnimation.defaultDuration)) {
        didSet { UserDefaults.standard.set(trayAnimationDuration, forKey: "trayAnimationDuration") }
    }

    init(service: NativeMenuBarService? = nil, beforeUpdateRelaunch: @escaping @MainActor () async -> Void = {}) {
        updates = AppUpdates(beforeRelaunch: beforeUpdateRelaunch)
        let preferences = MenuBarPreferences()
        let service = service ?? NativeMenuBarService(configuration: preferences.rows, currentRow: preferences.currentRow,
                                           inputMenu: NativeInputMenuVisibility.shared,
                                           siri: NativeSiriVisibility.shared,
                                           vpn: NativeMenuExtraVisibility.vpn,
                                           timeMachine: NativeMenuExtraVisibility.timeMachine,
                                           save: { preferences.saveRows($0, current: $1) })
        self.service = service
        notificationCenterLink = NotificationCenterLink(service: service)
        shortcuts = CabinetShortcuts(rows: service.rowConfiguration)
        navigator = MenuBarRowNavigator(service: service)
        editor = NativeMenuBarRowsSettingsModel(service: service, navigator: navigator)
        navigator.didChange = { [weak self] in
            guard let self else { return }
            shortcuts.updateRows(service.rowConfiguration)
            await editor.refresh()
        }
        service.badgeReveal.duration = badgeRevealDuration
        service.setBadgeRevealApps(badgeSelection.monitoredApps)
        applyAppearance()
    }

    func refreshPermission() {
        accessibilityGranted = AXIsProcessTrusted()
        notificationCenterLink.refresh()
        shortcuts.refreshAccess()
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if observesMenuBar { Task { await checkDiagnostics() } }
    }

    func requestAccess() {
        if !AXIsProcessTrusted() {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        refreshPermission()
    }

    @discardableResult
    func checkDiagnostics() async -> Bool {
        guard !checkingDiagnostics, !Task.isCancelled else { return false }
        let startedInWindow = windowVisible
        checkingDiagnostics = true
        defer { checkingDiagnostics = false }
        accessibilityGranted = AXIsProcessTrusted()
        launchAtLogin = SMAppService.mainApp.status == .enabled
        if !editor.loading && !editor.applying { await service.waitForPendingInventory() }
        guard await editor.refreshForDiagnostics(), !Task.isCancelled, !startedInWindow || windowVisible else { return false }
        diagnosticsCheckedAt = Date()
        log.note("Accessibility=\(accessibilityGranted), serviceAvailable=\(editor.available), items=\(editor.discoveredItemCount), issue=\(diagnosticsIssue ?? "none")")
        return true
    }

    struct TrayContent {
        let configuration: MenuBarRows
        let selectedRow: Int
        let items: [MenuBarItem]
        let images: [String: CGImage]
    }

    /// Show applied memberships while the navigator previews a pending selection.
    var trayContent: TrayContent {
        // The native current row is not observable. Track its published mirror as well.
        _ = editor.currentRow
        let configuration = editor.baseline
        let items = configuration.selectedKeys.sorted().flatMap { editor.rowItems(for: $0) }
        var images = editor.images
        for item in items where images[item.id] == nil {
            images[item.id] = editor.icons.preview(for: item)?.image
        }
        return TrayContent(configuration: configuration, selectedRow: navigator.selectedRow,
                           items: items, images: images)
    }

    var diagnosticsIssue: String? {
        accessibilityGranted ? editor.unavailableReason
            : L10n.text("diagnostics.accessMissing")
    }
    var diagnosticsDetails: [String] { editor.diagnosticDetails }

    enum DiagnosticServiceStatus: String {
        case waiting, unavailable, attention, partial, available

        var message: String { L10n.text("diagnostics." + rawValue) }
    }

    var diagnosticServiceStatus: DiagnosticServiceStatus {
        if !accessibilityGranted { return .waiting }
        if !editor.available { return .unavailable }
        if editor.unavailableReason != nil { return .attention }
        return diagnosticsDetails.isEmpty ? .available : .partial
    }

    func copyDiagnostics() -> Bool {
        let report = """
        \(AppIdentity.brandName) \(CabinetApp.version)
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        App: \(Bundle.main.bundleURL.path)
        Accessibility: \(accessibilityGranted ? "granted" : "missing")
        Menu bar service: \(diagnosticServiceStatus.message)
        Visibility suspended: \(editor.visibilityIsSuspended)
        Discovered items: \(editor.discoveredItemCount)
        Current row: \(service.currentRow + 1) / \(service.rowConfiguration.rows.count)
        Last check: \(diagnosticsCheckedAt?.ISO8601Format() ?? "not checked")
        Issue: \(diagnosticsIssue ?? "none")
        Details: \(diagnosticsDetails.isEmpty ? "none" : diagnosticsDetails.joined(separator: "\n"))
        """
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(report, forType: .string)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            settingsError = nil
        } catch { settingsError = error.localizedDescription }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    var nativeAppearance: NSAppearance? {
        switch appearance {
        case "light": NSAppearance(named: .aqua)
        case "dark": NSAppearance(named: .darkAqua)
        default: nil
        }
    }

    private func applyAppearance() { NSApp.appearance = nativeAppearance }
    private var observesMenuBar: Bool { trayVisible || windowVisible && (page == .menuBar || page == .diagnostics || page == .beta) }
    private func updateObservation() { editor.setVisible(observesMenuBar) }
}
