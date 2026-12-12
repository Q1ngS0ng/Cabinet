import AppKit
import Darwin

/// Fixed Apple menu-extra identities. These control icons, never VPN connections or backups.
enum NativeMenuExtra: String, CaseIterable, Sendable {
    case vpn, timeMachine

    var identifier: String {
        self == .vpn ? "com.apple.menuextra.vpn" : "com.apple.menuextra.TimeMachine"
    }
    var title: String { self == .vpn ? "VPN" : "Time Machine" }
    var selectionKey: String {
        self == .vpn ? "com.apple.systemuiserver:label:VPN" : "com.apple.systemuiserver:id:" + identifier
    }
    var bundleURL: URL {
        URL(fileURLWithPath: "/System/Library/CoreServices/Menu Extras/"
            + (self == .vpn ? "VPN" : "TimeMachine") + ".menu")
    }
    var recoveryKey: String { "cabinet.menuBar.\(rawValue)OriginalVisibility" }

    static func identify(_ item: MenuBarItem) -> Self? {
        guard item.bundleID.lowercased() == "com.apple.systemuiserver" else { return nil }
        return allCases.first { $0.selectionKey == item.selectionKey && $0.identifier == item.systemIdentifier }
    }
}

/// Undocumented HIServices calls also exposed through SystemUIPlugin. IDs are 32-bit
/// runtime handles, not pointers or persistent identities; resolve again before removal.
enum NativeMenuExtraAPI {
    struct Reading: Sendable {
        let status: Int32
        let handle: UInt32
        var visible: Bool? { status == 0 ? handle != 0 : nil }
    }
    private typealias Get = @convention(c) (CFString, UnsafeMutablePointer<UInt32>) -> Int32
    private typealias Add = @convention(c) (CFURL, Int32, Int32, Int32, Int32, Int32) -> Int32
    private typealias Remove = @convention(c) (UInt32, Int32) -> Int32
    private static let library = dlopen(
        "/System/Library/Frameworks/ApplicationServices.framework/Versions/A/Frameworks/HIServices.framework/Versions/A/HIServices",
        RTLD_NOW | RTLD_LOCAL)
    private static let get: Get? = symbol("CoreMenuExtraGetMenuExtra")
    private static let add: Add? = symbol("CoreMenuExtraAddMenuExtra")
    private static let remove: Remove? = symbol("CoreMenuExtraRemoveMenuExtra")

    /// Every CoreMenuExtra call is synchronous IPC to SystemUIServer that cannot be cancelled.
    /// Discovery and visibility share this gate, so a frozen host holds at most one blocked call.
    static let gate = BoundedReadGate()
    /// How long a visibility read or write may block the main actor before it is treated as unknown.
    static let callTimeout: DispatchTimeInterval = .milliseconds(250)

    static var isAvailable: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27
            && get != nil && add != nil && remove != nil
    }

    static func read(_ extra: NativeMenuExtra) -> Reading {
        guard isAvailable, let get else { return Reading(status: -4, handle: 0) }
        var handle: UInt32 = 0
        let status = get(extra.identifier as CFString, &handle)
        // Success with zero means not loaded. An IPC failure must remain unknown.
        return Reading(status: status, handle: handle)
    }

    @discardableResult static func setVisible(_ visible: Bool, for extra: NativeMenuExtra) -> Int32 {
        setVisible(visible, for: extra, read: read,
                   add: { add?($0.bundleURL as CFURL, 0, 0, 0, 0, 0) ?? -4 },
                   remove: { remove?($0, 0) ?? -4 })
    }

    /// Injectable transport keeps status/handle semantics testable without changing system settings.
    @discardableResult static func setVisible(_ visible: Bool, for extra: NativeMenuExtra,
        read: (NativeMenuExtra) -> Reading, add: (NativeMenuExtra) -> Int32, remove: (UInt32) -> Int32) -> Int32 {
        let current = read(extra)
        guard let shown = current.visible else { return current.status }
        if shown == visible { return 0 }
        if visible { return add(extra) }
        return remove(current.handle)
    }

    /// Bounded forms for the main actor: nil means the host did not answer in time or an
    /// earlier call is still blocked. Callers treat that as an unreadable host and recover later.
    static func boundedRead(_ extra: NativeMenuExtra) -> Reading? {
        boundedSync(timeout: callTimeout, gate: gate) { read(extra) }
    }

    @discardableResult static func boundedSetVisible(_ visible: Bool, for extra: NativeMenuExtra) -> Int32? {
        boundedSync(timeout: callTimeout, gate: gate) { setVisible(visible, for: extra) }
    }

    /// Runs `work` off the calling thread and waits at most `timeout`. A timed-out call keeps
    /// running in the background and holds the gate, so later calls return nil at once.
    static func boundedSync<T: Sendable>(timeout: DispatchTimeInterval, gate: BoundedReadGate,
                                         _ work: @escaping @Sendable () -> T) -> T? {
        guard gate.begin() else { return nil }
        let result = SyncResult<T>()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            let value = work()
            gate.end()
            result.set(value)
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success else { return nil }
        return result.value
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let library, let address = dlsym(library, name) else { return nil }
        return unsafeBitCast(address, to: T.self)
    }
}

/// One instance and journal per menu extra; restoring one cannot take ownership of the other.
@MainActor
final class NativeMenuExtraVisibility: RestorableSystemItemVisibility {
    static let vpn = NativeMenuExtraVisibility(.vpn)
    static let timeMachine = NativeMenuExtraVisibility(.timeMachine)

    init(_ extra: NativeMenuExtra, hooks: Hooks? = nil, notifications: NotificationCenter = .default,
         workspaceNotifications: NotificationCenter? = NSWorkspace.shared.notificationCenter, attempts: Int = 12) {
        let journal = SystemItemRecoveryRecord(key: extra.recoveryKey)
        let live = Hooks(available: { NativeMenuExtraAPI.isAvailable },
            readVisible: { NativeMenuExtraAPI.boundedRead(extra)?.visible },
            postVisible: { NativeMenuExtraAPI.boundedSetVisible($0, for: extra) },
            loadOriginal: journal.load, saveOriginal: journal.save,
            wait: { try? await Task.sleep(for: .milliseconds(100)) },
            isHostLaunch: { note in
                (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                    .bundleIdentifier?.lowercased() == "com.apple.systemuiserver"
            })
        super.init(name: extra.title + " menu icon", hooks: hooks ?? live, notifications: notifications,
                   workspaceNotifications: workspaceNotifications, attempts: attempts)
    }
}

private final class SyncResult<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T?
    var value: T? { lock.withLock { stored } }
    func set(_ value: T) { lock.withLock { stored = value } }
}
