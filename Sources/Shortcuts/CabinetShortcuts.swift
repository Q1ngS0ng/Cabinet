import AppKit
import Carbon
import Observation

/// Generic bindings use Carbon; side-specific bindings use a keyboard-only event tap.
@MainActor @Observable
final class CabinetShortcuts {
    private(set) var values: [CabinetCommand: CabinetShortcut] = [:]
    private(set) var rows: MenuBarRows
    private var customRows: [String: CabinetShortcut]
    private var errorKeys: [CabinetShortcutAction: String] = [:]
    @ObservationIgnored var perform: (CabinetCommand) -> Void = { _ in }
    @ObservationIgnored var performRow: (Int) -> Void = { _ in }
    @ObservationIgnored private var references: [CabinetShortcutAction: [EventHotKeyRef]] = [:]
    @ObservationIgnored private var installed: [CabinetShortcutAction: CabinetShortcut] = [:]
    @ObservationIgnored private var identifiers: [UInt32: CabinetShortcutAction] = [:]
    @ObservationIgnored private var nextIdentifier: UInt32 = 0
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var recording = false
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keyMonitor = ShortcutEventMonitor()

    init(defaults: UserDefaults = .standard, rows: MenuBarRows = MenuBarRows()) {
        self.defaults = defaults; self.rows = rows
        customRows = defaults.data(forKey: "rowShortcuts")
            .flatMap { try? JSONDecoder().decode([String: CabinetShortcut].self, from: $0) }?
            .filter { $0.value.isValid } ?? [:]
        for command in CabinetCommand.allCases {
            let key = "shortcut.\(command.rawValue)"
            let data = defaults.data(forKey: key)
            let saved = data.flatMap { try? JSONDecoder().decode(CabinetShortcut.self, from: $0) }
            var shortcut = (saved?.isValid == true ? saved : nil) ?? command.defaultShortcut
            // Older profiles inferred Previous Row from Next Row. Resolve it only once.
            let needsPrevious = command == .previousRow && data == nil
            if needsPrevious, let next = values[.nextRow], !next.requiresModifierSides {
                let matching = CabinetShortcut(keyCode: UInt32(kVK_LeftArrow), modifiers: next.modifiers, key: "←")
                if !values.values.contains(where: { $0.conflicts(with: matching) }) { shortcut = matching }
            }
            if values.values.contains(where: { $0.keyCode == shortcut.keyCode && $0.conflicts(with: shortcut) }) {
                errorKeys[.command(command)] = "shortcuts.duplicate"
                continue
            }
            values[command] = shortcut
            if needsPrevious { defaults.set(try? JSONEncoder().encode(shortcut), forKey: key) }
        }
        keyMonitor.action = { [weak self] key, flags in
            guard let self, started, !recording,
                  let binding = installed.first(where: {
                      $0.value.requiresModifierSides && $0.value.matches(keyCode: key, flags: flags)
                  }) else { return nil }
            return { [weak self] in
                guard let self, installed[binding.key] == binding.value else { return }
                activate(binding.key)
            }
        }
    }

    var actions: [CabinetShortcutAction] {
        CabinetCommand.allCases.map(CabinetShortcutAction.command) + rows.ids.map(CabinetShortcutAction.row)
    }
    func title(for action: CabinetShortcutAction) -> String {
        switch action {
        case .command(let command): return command.title
        case .row(let id):
            guard let index = rows.ids.firstIndex(of: id) else { return "" }
            return rows.names[index].isEmpty
                ? L10n.text("shortcuts.selectRow", String(index + 1))
                : L10n.text("shortcuts.namedRow", rows.names[index], String(index + 1))
        }
    }
    func shortcut(for action: CabinetShortcutAction) -> CabinetShortcut? {
        switch action {
        case .command(let command): return values[command]
        case .row(let id):
            guard let index = rows.ids.firstIndex(of: id) else { return nil }
            return customRows[id] ?? CabinetShortcut.rowDefault(index)
        }
    }
    func error(for action: CabinetShortcutAction) -> String? { errorKeys[action].map { L10n.text($0) } }

    func updateRows(_ configuration: MenuBarRows) {
        guard rows != configuration else { return }
        let bindingsChanged = rows.ids != configuration.ids
        rows = configuration
        // Names, memberships and visibility update the UI without interrupting active shortcuts.
        guard bindingsChanged else { return }
        customRows = customRows.filter { configuration.ids.contains($0.key) }
        saveRows()
        if started, !recording { installAll() }
    }

    func start() {
        guard !started else { return }
        started = true
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                          nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard result == noErr, identifier.signature == 0x43414254 else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated {
                let owner = Unmanaged<CabinetShortcuts>.fromOpaque(context).takeUnretainedValue()
                if let action = owner.identifiers[identifier.id], !owner.recording { owner.activate(action) }
            }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status != noErr { handler = nil }
        installAll()
    }

    private func activate(_ action: CabinetShortcutAction) {
        guard started, !recording, installed[action] != nil else { return }
        switch action {
        case .command(let command): perform(command)
        case .row(let id):
            if let index = rows.ids.firstIndex(of: id) { performRow(index) }
        }
    }

    private func prepare(_ shortcut: CabinetShortcut?, for action: CabinetShortcutAction) -> Bool {
        guard actions.contains(action), shortcut?.isValid != false else {
            errorKeys[action] = shortcut?.modifierSides?.hasUnknownSide == true
                ? "shortcuts.sideUnknown" : "shortcuts.modifierRequired"
            return false
        }
        if let shortcut {
            guard !actions.contains(where: { $0 != action && self.shortcut(for: $0)?.conflicts(with: shortcut) == true }) else {
                errorKeys[action] = "shortcuts.duplicate"; return false
            }
        }
        if started, installed[action] != shortcut || (shortcut?.requiresModifierSides == true && !keyMonitor.isRunning) {
            if let shortcut {
                guard install(shortcut, for: action) else { return false }
            } else { unregister(action) }
        }
        errorKeys[action] = nil
        return true
    }

    @discardableResult func set(_ shortcut: CabinetShortcut, for action: CabinetShortcutAction) -> Bool {
        guard prepare(shortcut, for: action) else { return false }
        switch action {
        case .command(let command):
            values[command] = shortcut
            defaults.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut.\(command.rawValue)")
        case .row(let id):
            customRows[id] = shortcut; saveRows()
        }
        return true
    }

    @discardableResult func reset(_ action: CabinetShortcutAction) -> Bool {
        switch action {
        case .command(let command): return set(command.defaultShortcut, for: action)
        case .row(let id):
            guard let index = rows.ids.firstIndex(of: id) else { return false }
            guard prepare(CabinetShortcut.rowDefault(index), for: action) else { return false }
            if customRows.removeValue(forKey: id) != nil { saveRows() }
            return true
        }
    }

    private func register(_ code: UInt32, modifiers: UInt32) -> (id: UInt32, ref: EventHotKeyRef)? {
        nextIdentifier &+= 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(code, modifiers, EventHotKeyID(signature: 0x43414254, id: nextIdentifier),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return nil }
        return (nextIdentifier, ref)
    }

    private func install(_ shortcut: CabinetShortcut, for action: CabinetShortcutAction, restoring: Bool = false) -> Bool {
        var replacements: [(id: UInt32, ref: EventHotKeyRef)] = []
        if shortcut.requiresModifierSides {
            guard keyMonitor.start() else { errorKeys[action] = "shortcuts.sideUnavailable"; return false }
        } else {
            guard handler != nil else { errorKeys[action] = "shortcuts.registrationFailed"; return false }
            for code in restoring ? [shortcut.keyCode] : shortcut.keyCodes {
                guard let registration = register(code, modifiers: shortcut.modifiers) else {
                    replacements.forEach { UnregisterEventHotKey($0.ref) }
                    errorKeys[action] = "shortcuts.unavailable"
                    return false
                }
                replacements.append(registration)
            }
        }
        unregister(action, replacingWith: shortcut)
        for (id, ref) in replacements {
            references[action, default: []].append(ref)
            identifiers[id] = action
        }
        installed[action] = shortcut; errorKeys[action] = nil
        return true
    }

    private func installAll() {
        unregister()
        for action in actions {
            guard let shortcut = shortcut(for: action) else {
                if case .command = action { errorKeys[action] = "shortcuts.duplicate" }
                continue
            }
            if installed.values.contains(where: { $0.keyCode == shortcut.keyCode && $0.conflicts(with: shortcut) }) {
                errorKeys[action] = "shortcuts.duplicate"
            } else { _ = install(shortcut, for: action, restoring: true) }
        }

        // Existing bindings take precedence over newly supported keypad equivalents.
        for (action, shortcut) in installed {
            guard let alias = shortcut.keyCodes.dropFirst().first else { continue }
            guard !installed.values.contains(where: { $0.keyCode == alias && $0.modifiers == shortcut.modifiers }),
                  let (id, ref) = register(alias, modifiers: shortcut.modifiers) else {
                errorKeys[action] = "shortcuts.digitAliasUnavailable"
                continue
            }
            references[action, default: []].append(ref)
            identifiers[id] = action
        }
    }
    private func unregister(_ action: CabinetShortcutAction, replacingWith replacement: CabinetShortcut? = nil) {
        references.removeValue(forKey: action)?.forEach { UnregisterEventHotKey($0) }
        if installed.removeValue(forKey: action)?.requiresModifierSides == true,
           replacement?.requiresModifierSides != true, !installed.values.contains(where: \.requiresModifierSides) {
            keyMonitor.stop()
        }
        identifiers = identifiers.filter { $0.value != action }
    }
    private func unregister() {
        references.values.joined().forEach { UnregisterEventHotKey($0) }
        references = [:]; installed = [:]; identifiers = [:]; errorKeys = [:]
        keyMonitor.stop()
    }
    private func saveRows() { defaults.set(try? JSONEncoder().encode(customRows), forKey: "rowShortcuts") }

    func refreshAccess() {
        guard started, !recording else { return }
        if !AXIsProcessTrusted() {
            keyMonitor.stop()
            for action in actions where shortcut(for: action)?.requiresModifierSides == true {
                unregister(action); errorKeys[action] = "shortcuts.sideUnavailable"
            }
        } else {
            for action in actions {
                guard let shortcut = shortcut(for: action), shortcut.requiresModifierSides,
                      installed[action] == nil || !keyMonitor.isRunning else { continue }
                _ = prepare(shortcut, for: action)
            }
        }
    }

    func suspendRecordingHotkeys() { recording = true; unregister() }
    func resumeRecordingHotkeys() { recording = false; if started { installAll() } }
    func stop() {
        started = false; recording = false; unregister()
        if let handler { RemoveEventHandler(handler) }; handler = nil
    }
}
