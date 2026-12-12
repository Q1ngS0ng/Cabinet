import AppKit

/// Owns one persistent switch. Save before writing; clear only after confirmed restoration.
/// Each adapter has a separate instance/journal. A killed process recovers at next launch.
@MainActor
class RestorableSystemItemVisibility: SystemItemVisibilityBackend {
    struct Hooks {
        var available: () -> Bool
        var readVisible: () -> Bool?
        var postVisible: (Bool) -> Void
        var loadOriginal: () -> Bool?
        var saveOriginal: (Bool?) -> Bool
        var wait: () async -> Void
        var isHostLaunch: (Notification) -> Bool = { _ in false }
    }

    private let name: String
    private let hooks: Hooks
    private let notifications: NotificationCenter
    private let workspaceNotifications: NotificationCenter?
    private let attempts: Int
    private var original: Bool?
    private var generation: UInt64 = 0
    private var holdingHidden = false
    private var needsRecovery = false
    private var recovery: Task<Bool, Never>?
    private var terminationObserver: NSObjectProtocol?
    private var launchObserver: NSObjectProtocol?
    private(set) var failureReason: String?
    private(set) var requiresExplicitResume = false

    var isAvailable: Bool { hooks.available() }

    init(name: String, hooks: Hooks, notifications: NotificationCenter = .default,
         workspaceNotifications: NotificationCenter? = nil, attempts: Int = 12) {
        self.name = name
        self.hooks = hooks
        self.notifications = notifications
        self.workspaceNotifications = workspaceNotifications
        self.attempts = attempts
        original = hooks.loadOriginal()
        terminationObserver = notifications.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reset() }
        }
        launchObserver = workspaceNotifications?.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, self.needsRecovery, self.hooks.isHostLaunch(note) else { return }
                self.reset()
            }
        }
        // Recovery is independent of the menu-bar module and Accessibility availability.
        if original != nil { reset() }
    }

    deinit {
        if let terminationObserver { notifications.removeObserver(terminationObserver) }
        if let launchObserver { workspaceNotifications?.removeObserver(launchObserver) }
    }

    func apply(hidden: Bool) async -> Bool {
        requiresExplicitResume = false
        if needsRecovery, recovery == nil { reset() }
        let entryGeneration = generation
        if let recovery {
            let recovered = await recovery.value
            guard entryGeneration == generation, recovered, !Task.isCancelled else { return false }
        }
        guard !Task.isCancelled else { reset(); return false }
        if !hidden, original == nil { failureReason = nil; return true }
        guard isAvailable else {
            failureReason = "The \(name) is unavailable."
            reset()
            return false
        }
        if !hidden {
            guard original != nil else { failureReason = nil; return true }
            reset()
            return await recovery?.value ?? (original == nil)
        }
        generation &+= 1
        let request = generation
        failureReason = nil
        if holdingHidden {
            guard let visible = hooks.readVisible() else {
                failureReason = "Could not read the \(name) visibility."
                reset()
                return false
            }
            if !visible { return true }
            // A user or another controller made it visible. Relinquish ownership rather
            // than repeatedly hiding it or restoring a value that overrides that choice.
            relinquishOwnership(keeping: visible)
            failureReason = "The \(name) was changed outside Cabinet."
            requiresExplicitResume = true
            return false
        }
        if original == nil {
            guard let visible = hooks.readVisible() else {
                failureReason = "Could not read the \(name) visibility."
                return false
            }
            guard hooks.saveOriginal(visible) else {
                failureReason = "Could not save the \(name) recovery state."
                return false
            }
            original = visible
        }
        hooks.postVisible(false)
        // Never resend a hide: after an outage, visibility may be the user's newer choice.
        let succeeded = await confirm(false, generation: request, resendAfterOutage: false)
        guard generation == request else { return false }
        if succeeded, !Task.isCancelled {
            holdingHidden = true
            return true
        }
        failureReason = "The \(name) did not confirm hiding."
        reset()
        return false
    }

    /// Sends restoration before returning. The journal remains until a later read confirms it.
    func reset() {
        requiresExplicitResume = false
        generation &+= 1
        recovery?.cancel()
        recovery = nil
        if holdingHidden, hooks.readVisible() == true {
            relinquishOwnership(keeping: true)
        }
        holdingHidden = false
        guard let original else { needsRecovery = false; return }
        needsRecovery = true
        let request = generation
        // Send even if read-back already matches: a preceding hide request may still
        // be queued, and restoration must follow it in that same sequence.
        hooks.postVisible(original)
        recovery = Task { [weak self] in
            guard let self else { return false }
            guard await confirm(original, generation: request, resendAfterOutage: true),
                  generation == request else {
                if generation == request {
                    failureReason = "The \(name) did not confirm restoration."
                    recovery = nil
                }
                return false
            }
            guard hooks.saveOriginal(nil) else {
                failureReason = "Could not clear the \(name) recovery state."
                recovery = nil
                return false
            }
            self.original = nil
            needsRecovery = false
            recovery = nil
            return true
        }
    }

    /// A confirmed hide followed by visibility means a newer external choice owns the switch.
    private func relinquishOwnership(keeping visible: Bool) {
        holdingHidden = false
        original = visible
        if hooks.saveOriginal(visible), hooks.saveOriginal(nil) { original = nil }
    }

    /// Only restoration resends after an outage: it re-applies the saved original value. A
    /// repeated hide could override a choice the user made while the host was unreadable.
    private func confirm(_ visible: Bool, generation request: UInt64, resendAfterOutage: Bool) async -> Bool {
        var matchingReads = 0
        var hostWasUnreadable = false
        for _ in 0..<attempts {
            await hooks.wait()
            guard generation == request, !Task.isCancelled else { return false }
            // Unknown is a transient IPC/read failure, e.g. while the host relaunches; keep polling.
            guard let current = hooks.readVisible() else {
                matchingReads = 0; hostWasUnreadable = true
                continue
            }
            if resendAfterOutage, hostWasUnreadable, current != visible { hooks.postVisible(visible) }
            hostWasUnreadable = false
            matchingReads = current == visible ? matchingReads + 1 : 0
            if matchingReads >= 2 { return true }
        }
        return false
    }
}
