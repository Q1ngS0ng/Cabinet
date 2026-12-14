import Foundation

/// Discover legacy extras by their registered bundle IDs. Time Machine's AX node has no
/// name/identifier on macOS 27, so anonymous AX nodes must never authorize its control.
enum NativeMenuExtraInventory {
    static func read() -> [NativeMenuExtra: NativeMenuExtraAPI.Reading] {
        Dictionary(uniqueKeysWithValues: NativeMenuExtra.allCases.map { ($0, NativeMenuExtraAPI.read($0)) })
    }

    /// The private query is synchronous IPC to SystemUIServer and cannot be cancelled.
    /// Run it off the cooperative pool and stop waiting after `timeout` or cancellation.
    static func read(timeout: Duration) async -> [NativeMenuExtra: NativeMenuExtraAPI.Reading]? {
        await bounded(timeout: timeout, gate: NativeMenuExtraAPI.gate) { read() }
    }

    /// Nil means timed out, cancelled, or a previous call is still blocked. At most one
    /// blocked call exists per gate, so a hung host cannot accumulate stuck threads.
    static func bounded<T: Sendable>(timeout: Duration, gate: BoundedReadGate,
                                     _ work: @escaping @Sendable () -> T) async -> T? {
        guard gate.begin() else { return nil }
        let result = OnceResult<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                result.install(continuation)
                DispatchQueue.global(qos: .userInitiated).async {
                    let value = work()
                    gate.end()
                    result.finish(value)
                }
                Task {
                    try? await Task.sleep(for: timeout)
                    result.finish(nil)
                }
            }
        } onCancel: { result.finish(nil) }
    }

    static func include(in snapshot: NativeMenuBarSnapshot, host: NativeMenuBarInventory.Owner?,
                        readings: [NativeMenuExtra: NativeMenuExtraAPI.Reading]) -> NativeMenuBarSnapshot {
        guard let host, let bundle = host.bundleID, bundle.lowercased() == "com.apple.systemuiserver" else { return snapshot }
        var result = snapshot
        let present = NativeMenuExtra.allCases.filter { readings[$0]?.visible == true }
        // Replace an uneditable, unnamed shell only when it is the only one, Time Machine has
        // no named AX entry, and Time Machine is independently confirmed; otherwise the shell
        // belongs to another extra. Its AX identity is never carried into the named entry or
        // used as the destination of a visibility request.
        func isNamedTimeMachine(_ item: MenuBarItem) -> Bool {
            item.systemIdentifier == NativeMenuExtra.timeMachine.identifier
                || ["Time Machine", "TimeMachine"].contains(item.title)
        }
        let hostItems = snapshot.items.filter { $0.bundleID == bundle }
        let anonymous = hostItems.filter { $0.selectionKey.hasPrefix("session:")
            && ($0.title.isEmpty || $0.title.caseInsensitiveCompare(host.name) == .orderedSame) }
        let anonymousTimeMachine = anonymous.count == 1 && !hostItems.contains(where: isNamedTimeMachine)
            ? anonymous[0].id : nil
        result.items.removeAll { item in
            guard item.bundleID == bundle else { return false }
            if present.contains(.vpn), item.title.caseInsensitiveCompare("VPN") == .orderedSame { return true }
            if present.contains(.timeMachine) {
                if isNamedTimeMachine(item) { return true }
                if item.id == anonymousTimeMachine { return true }
            }
            return false
        }
        for extra in present {
            let item = MenuBarItem(id: "menu-extra:\(host.pid):" + extra.identifier, title: extra.title,
                bundleID: bundle, frame: .zero, selectionKey: extra.selectionKey, isVisible: false,
                canMove: true, systemIdentifier: extra.identifier)
            result.items.append(item)
        }
        for extra in NativeMenuExtra.allCases where readings[extra]?.visible == nil {
            if let reading = readings[extra] {
                result.diagnostics.append("\(extra.title): menu-extra query failed (OSStatus \(reading.status)).")
            }
        }
        return result
    }
}

final class BoundedReadGate: @unchecked Sendable {
    private let lock = NSLock()
    private var busy = false
    func begin() -> Bool { lock.withLock { if busy { return false }; busy = true; return true } }
    func end() { lock.withLock { busy = false } }
}

/// Resumes its continuation once; a cancellation before installation is kept until then.
private final class OnceResult<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T?, Never>?
    private var finished = false
    private var early: T??

    func install(_ continuation: CheckedContinuation<T?, Never>) {
        let pending: T?? = lock.withLock {
            if finished, let early { return early }
            self.continuation = continuation
            return nil
        }
        if let pending { continuation.resume(returning: pending) }
    }

    func finish(_ value: T?) {
        let target: CheckedContinuation<T?, Never>? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            if continuation == nil { early = .some(value) }
            defer { continuation = nil }
            return continuation
        }
        target?.resume(returning: value)
    }
}
