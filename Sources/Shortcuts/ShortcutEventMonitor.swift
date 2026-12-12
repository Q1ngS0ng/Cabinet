import AppKit
import ApplicationServices

/// A keyboard-only tap leaves unmatched keys and every pointer event untouched.
@MainActor
final class ShortcutEventMonitor {
    var action: (UInt32, UInt) -> (() -> Void)? = { _, _ in nil }
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var consumed = Set<UInt32>()
    private var generation: UInt64 = 0
    var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func start() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        if let tap { CGEvent.tapEnable(tap: tap, enable: true); return isRunning }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                return MainActor.assumeIsolated {
                    Unmanaged<ShortcutEventMonitor>.fromOpaque(context).takeUnretainedValue().receive(type, event)
                }
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap); return false
        }
        self.tap = tap; self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func receive(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            consumed.removeAll(); generation &+= 1
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let key = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp, consumed.remove(key) != nil { return nil }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return consumed.contains(key) ? nil : Unmanaged.passUnretained(event)
        }
        // A fresh press supersedes any missing keyUp for the same key.
        consumed.remove(key)
        guard let perform = action(key, UInt(event.flags.rawValue)) else { return Unmanaged.passUnretained(event) }
        consumed.insert(key)
        // Native menu-bar work must never run inside the input callback.
        let request = generation
        Task { @MainActor [weak self] in
            guard let self, generation == request, isRunning else { return }
            perform()
        }
        return nil
    }

    func stop() {
        generation &+= 1
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil; consumed.removeAll()
    }
}
