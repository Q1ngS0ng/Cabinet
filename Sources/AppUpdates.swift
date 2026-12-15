import AppKit
import Combine
import Observation
import Sparkle

/// Sparkle owns scheduling, downloading, signature verification and installation.
@MainActor @Observable
final class AppUpdates: NSObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private(set) var isConfigured = false
    private(set) var canCheckForUpdates = false
    private(set) var automaticallyChecksForUpdates = false
    private(set) var automaticallyDownloadsUpdates = false
    private(set) var checkInterval: AppUpdateInterval = .sixHours
    private(set) var lastUpdateCheckDate: Date?
    private(set) var checkStatus: AppUpdateStatus = .idle
    private(set) var startupProblem: String?
    @ObservationIgnored private var updater: SPUUpdater?
    @ObservationIgnored private var observations: Set<AnyCancellable> = []
    @ObservationIgnored private let beforeRelaunch: @MainActor () async -> Void

    init(beforeRelaunch: @escaping @MainActor () async -> Void) {
        self.beforeRelaunch = beforeRelaunch
        super.init()
    }

    func start() {
        guard updater == nil else { return }
        guard Self.isConfigurationValid(Bundle.main.infoDictionary ?? [:]) else {
            startupProblem = L10n.text("updates.notConfigured")
            return
        }
        isConfigured = true
        let driver = CabinetUpdateDriver(hostBundle: .main, delegate: self)
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)
        self.updater = updater
        updater.publisher(for: \.canCheckForUpdates)
            .sink { [weak self] value in self?.canCheckForUpdates = value }.store(in: &observations)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .sink { [weak self] value in self?.automaticallyChecksForUpdates = value }.store(in: &observations)
        updater.publisher(for: \.automaticallyDownloadsUpdates)
            .sink { [weak self] value in self?.automaticallyDownloadsUpdates = value }.store(in: &observations)
        updater.publisher(for: \.updateCheckInterval)
            .sink { [weak self] value in self?.checkInterval = AppUpdateInterval(rawValue: value) ?? .sixHours }
            .store(in: &observations)
        updater.publisher(for: \.lastUpdateCheckDate)
            .sink { [weak self] value in self?.lastUpdateCheckDate = value }.store(in: &observations)
        do { try updater.start() }
        catch { startupProblem = L10n.text("updates.unavailable", error.localizedDescription) }
    }

    static func isConfigurationValid(_ info: [String: Any]) -> Bool {
        guard let feed = info["SUFeedURL"] as? String, let url = URL(string: feed),
              url.scheme == "https", url.host != nil,
              let key = info["SUPublicEDKey"] as? String,
              let bytes = Data(base64Encoded: key), bytes.count == 32 else { return false }
        return true
    }

    var availableVersion: String? {
        switch checkStatus {
        case .available(let version), .downloaded(let version): version
        default: nil
        }
    }

    var updateMode: AppUpdateMode {
        AppUpdateMode(checks: automaticallyChecksForUpdates, downloads: automaticallyDownloadsUpdates)
    }

    func setUpdateMode(_ mode: AppUpdateMode) {
        guard let updater, startupProblem == nil else { return }
        mode.apply(to: updater)
    }

    func setCheckInterval(_ interval: AppUpdateInterval) {
        guard let updater, startupProblem == nil else { return }
        updater.updateCheckInterval = interval.rawValue
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        updater?.checkForUpdates()
    }

    // Sparkle also sets sessionInProgress while scheduling its next check.
    // Only a real check should replace the last confirmed result.
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        checkStatus = .checking
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        checkStatus = .available(item.displayVersionString)
    }

    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        checkStatus = .downloaded(item.displayVersionString)
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        if let error, let result = AppUpdateStatus.result(for: error) { checkStatus = result }
        else if checkStatus == .checking { checkStatus = .idle }
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillShowReleaseNotesText(_ notes: NSAttributedString, forUpdate update: SUAppcastItem,
                                                   withBundleDisplayVersion: String, bundleVersion: String) -> NSAttributedString? {
        guard update.isCriticalUpdate else { return nil }
        let result = NSMutableAttributedString(
            string: L10n.text("updates.criticalRecommendation") + "\n",
            attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.labelColor]
        )
        result.append(notes)
        return result
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                 forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip {
            checkStatus = .idle
        } else if state.stage == .downloaded || state.stage == .installing {
            // Resuming an update doesn't repeat the download callback.
            checkStatus = .downloaded(item.displayVersionString)
        }
    }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock install: @escaping () -> Void) -> Bool {
        Task {
            await beforeRelaunch()
            install()
        }
        return true
    }
}

/// Only a scheduled, noncritical offer belongs exclusively in Settings.
@MainActor final class CabinetUpdateDriver: SPUStandardUserDriver {
    override func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if state.userInitiated || item.isCriticalUpdate {
            super.showUpdateFound(with: item, state: state, reply: reply)
        } else {
            // Finish this check without skipping the release or blocking the next scheduled check.
            reply(.dismiss)
        }
    }
}

enum AppUpdateInterval: TimeInterval, CaseIterable, Identifiable {
    case sixHours = 21600, daily = 86400, weekly = 604800
    var id: Self { self }
    var title: String {
        switch self {
        case .sixHours: L10n.text("updates.interval.sixHours")
        case .daily: L10n.text("updates.interval.daily")
        case .weekly: L10n.text("updates.interval.weekly")
        }
    }
}

/// Both flags belong to Sparkle's host preferences, including changes made by its own dialogs.
enum AppUpdateMode: String, CaseIterable, Identifiable {
    case manual, notify, automatic
    var id: Self { self }
    var title: String {
        switch self {
        case .manual: L10n.text("updates.manual")
        case .notify: L10n.text("updates.notify")
        case .automatic: L10n.text("updates.automatic")
        }
    }

    init(checks: Bool, downloads: Bool) {
        self = checks ? (downloads ? .automatic : .notify) : .manual
    }

    @MainActor func apply(to updater: SPUUpdater) {
        // Enable checks first: Sparkle only permits automatic installation when checks are on.
        if self == .manual {
            updater.automaticallyDownloadsUpdates = false
            updater.automaticallyChecksForUpdates = false
        } else {
            updater.automaticallyChecksForUpdates = true
            updater.automaticallyDownloadsUpdates = self == .automatic
        }
    }
}

enum AppUpdateStatus: Equatable {
    case idle, checking, current
    case available(String), downloaded(String), noCompatibleUpdate(String), failed(String)

    var message: String {
        switch self {
        case .idle: L10n.text("updates.idle")
        case .checking: L10n.text("updates.checking")
        case .current: L10n.text("updates.current")
        case .available(let version): L10n.text("updates.available", version)
        case .downloaded(let version): L10n.text("updates.downloaded", version)
        case .noCompatibleUpdate(let reason): reason
        case .failed(let reason): L10n.text("updates.failed", reason)
        }
    }
    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    static func result(for error: Error) -> Self? {
        let error = error as NSError
        guard error.domain == SUSparkleErrorDomain else { return .failed(error.localizedDescription) }
        switch error.code {
        case Int(SUError.noUpdateError.rawValue):
            let reason = (error.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)?.int32Value
            if reason == SPUNoUpdateFoundReason.onLatestVersion.rawValue {
                // Sparkle also reports this reason when every candidate was filtered out.
                return error.userInfo[SPULatestAppcastItemFoundKey] is SUAppcastItem ? .current : .idle
            }
            if reason == SPUNoUpdateFoundReason.onNewerThanLatestVersion.rawValue {
                return .noCompatibleUpdate(L10n.text("updates.newer"))
            }
            // An empty feed, unsupported OS or unsupported CPU does not mean the App is up to date.
            return .noCompatibleUpdate(L10n.text("updates.incompatible", error.localizedDescription))
        case Int(SUError.installationCanceledError.rawValue), Int(SUError.installationAuthorizeLaterError.rawValue):
            return nil
        default:
            return .failed(error.localizedDescription)
        }
    }
}
