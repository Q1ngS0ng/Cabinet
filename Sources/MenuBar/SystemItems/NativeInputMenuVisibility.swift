import AppKit

/// TextInputMenuAgent uses Control Center's insert/remove notification, not an app restriction.
@MainActor
final class NativeInputMenuVisibility: RestorableSystemItemVisibility {
    static let shared = NativeInputMenuVisibility(hooks: liveHooks,
        workspaceNotifications: NSWorkspace.shared.notificationCenter)
    nonisolated static let recoveryKey = "cabinet.menuBar.inputMenuOriginalVisibility"

    init(hooks: Hooks, notifications: NotificationCenter = .default,
         workspaceNotifications: NotificationCenter? = nil, attempts: Int = 12) {
        super.init(name: "system input menu", hooks: hooks, notifications: notifications,
                   workspaceNotifications: workspaceNotifications, attempts: attempts)
    }
}

private extension NativeInputMenuVisibility {
    static var liveHooks: Hooks {
        let domain = "com.apple.TextInputMenu" as CFString
        let journal = SystemItemRecoveryRecord(key: recoveryKey)
        return Hooks(
            available: { ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27
                && NSWorkspace.shared.runningApplications.contains {
                    InputMenuHost.matches($0.bundleIdentifier)
                } },
            readVisible: { SystemItemRecoveryRecord.readBoolean("visible" as CFString, domain: domain) },
            postVisible: { visible in
                let action = visible ? "statusItemInsert" : "statusItemRemove"
                DistributedNotificationCenter.default().postNotificationName(
                    Notification.Name("com.apple.controlcenter.setting." + action), object: nil,
                    userInfo: ["identifier": "TextInputMenu"], deliverImmediately: true)
            },
            loadOriginal: journal.load,
            saveOriginal: journal.save,
            wait: { try? await Task.sleep(for: .milliseconds(100)) },
            isHostLaunch: { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                return InputMenuHost.matches(app?.bundleIdentifier)
            })
    }
}
