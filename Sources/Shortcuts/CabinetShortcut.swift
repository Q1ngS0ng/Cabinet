import AppKit
import Carbon
import IOKit.hidsystem

enum CabinetCommand: UInt32, CaseIterable {
    case openTray = 1, nextRow = 2, previousRow = 3, openSettings = 4
    var title: String {
        switch self {
        case .openTray: L10n.text("shortcuts.openTray")
        case .nextRow: L10n.text("shortcuts.nextRow")
        case .previousRow: L10n.text("shortcuts.previousRow")
        case .openSettings: L10n.text("shortcuts.openSettings")
        }
    }
    var defaultShortcut: CabinetShortcut {
        let code: Int
        let key: String
        switch self {
        case .openTray: code = kVK_ANSI_M; key = "M"
        case .nextRow: code = kVK_RightArrow; key = "→"
        case .previousRow: code = kVK_LeftArrow; key = "←"
        case .openSettings: code = kVK_ANSI_Slash; key = "/"
        }
        return CabinetShortcut(keyCode: UInt32(code), modifiers: UInt32(optionKey), key: key)
    }
}

enum CabinetShortcutAction: Hashable {
    case command(CabinetCommand)
    case row(String)
}

/// Missing side requirements accept either key; recorded sides require an exact match.
struct ShortcutModifierSides: Codable, Equatable, Sendable {
    enum Side: String, Codable, Sendable {
        case left, right, both, unknown

        init(flags: UInt, left: UInt, right: UInt) {
            switch (flags & left != 0, flags & right != 0) {
            case (true, false): self = .left
            case (false, true): self = .right
            case (true, true): self = .both
            case (false, false): self = .unknown
            }
        }
    }
    let control: Side?
    let option: Side?
    let command: Side?
    let shift: Side?

    private static let masks: [(carbon: UInt32, left: UInt, right: UInt)] = [
        (UInt32(controlKey), UInt(NX_DEVICELCTLKEYMASK), UInt(NX_DEVICERCTLKEYMASK)),
        (UInt32(optionKey), UInt(NX_DEVICELALTKEYMASK), UInt(NX_DEVICERALTKEYMASK)),
        (UInt32(cmdKey), UInt(NX_DEVICELCMDKEYMASK), UInt(NX_DEVICERCMDKEYMASK)),
        (UInt32(shiftKey), UInt(NX_DEVICELSHIFTKEYMASK), UInt(NX_DEVICERSHIFTKEYMASK))
    ]
    private var values: [Side?] { [control, option, command, shift] }
    var hasUnknownSide: Bool { values.contains(.unknown) }
    var isSpecific: Bool { control != nil || option != nil || shift != nil || command != nil }

    init(flags: UInt, modifiers: UInt32) {
        let sides = Self.masks.map { mask -> Side? in
            modifiers & mask.carbon == 0 ? nil : Side(flags: flags, left: mask.left, right: mask.right)
        }
        control = sides[0]; option = sides[1]; command = sides[2]; shift = sides[3]
    }
    func isValid(for modifiers: UInt32) -> Bool {
        !hasUnknownSide && zip(values, Self.masks).allSatisfy { side, mask in
            side == nil || modifiers & mask.carbon != 0
        }
    }
    func matches(flags: UInt) -> Bool {
        zip(values, Self.masks).allSatisfy { side, mask in
            side == nil || side == Side(flags: flags, left: mask.left, right: mask.right)
        }
    }
    func overlaps(_ other: Self) -> Bool {
        zip(values, other.values).allSatisfy { $0 == nil || $1 == nil || $0 == $1 }
    }
    static func label(_ symbol: String, side: Side?) -> String {
        guard let side else { return symbol }
        return L10n.text("shortcuts.modifier." + side.rawValue, symbol)
    }
}

enum ShortcutMatchMode: Hashable {
    case functional, physical
}

struct CabinetShortcut: Codable, Equatable, Sendable {
    let keyCode: UInt32
    let modifiers: UInt32
    let key: String
    let modifierSides: ShortcutModifierSides?
    var requiresModifierSides: Bool { modifierSides?.isSpecific == true }
    var mode: ShortcutMatchMode { requiresModifierSides ? .physical : .functional }

    // Carbon key codes are not consecutive. The index is the digit on both keyboards.
    private static let digitCodes: [(numberRow: Int, keypad: Int)] = [
        (kVK_ANSI_0, kVK_ANSI_Keypad0), (kVK_ANSI_1, kVK_ANSI_Keypad1),
        (kVK_ANSI_2, kVK_ANSI_Keypad2), (kVK_ANSI_3, kVK_ANSI_Keypad3),
        (kVK_ANSI_4, kVK_ANSI_Keypad4), (kVK_ANSI_5, kVK_ANSI_Keypad5),
        (kVK_ANSI_6, kVK_ANSI_Keypad6), (kVK_ANSI_7, kVK_ANSI_Keypad7),
        (kVK_ANSI_8, kVK_ANSI_Keypad8), (kVK_ANSI_9, kVK_ANSI_Keypad9)
    ]

    var numberRowDigit: Int? { Self.digitCodes.firstIndex { $0.numberRow == keyCode } }
    private var keypadDigit: Int? { Self.digitCodes.firstIndex { $0.keypad == keyCode } }

    var digitAlias: UInt32? {
        guard mode == .functional else { return nil }
        if let numberRowDigit { return UInt32(Self.digitCodes[numberRowDigit].keypad) }
        if let keypadDigit { return UInt32(Self.digitCodes[keypadDigit].numberRow) }
        return nil
    }

    var keyCodes: [UInt32] {
        guard let digitAlias else { return [keyCode] }
        return [keyCode, digitAlias]
    }

    var keyLabel: String {
        if keyCode == kVK_Space { return L10n.text("shortcuts.space") }
        if let digit = keypadDigit {
            return mode == .physical ? L10n.text("shortcuts.keypad", String(digit)) : String(digit)
        }
        return key
    }

    var modifierKeys: [(id: String, label: String, side: ShortcutModifierSides.Side?)] {
        let parts: [(Int, String, String, ShortcutModifierSides.Side?)] = [
            (controlKey, "Control", "⌃", modifierSides?.control), (optionKey, "Option", "⌥", modifierSides?.option),
            (shiftKey, "Shift", "⇧", modifierSides?.shift), (cmdKey, "Command", "⌘", modifierSides?.command)
        ]
        return parts.compactMap { mask, id, symbol, side in
            guard modifiers & UInt32(mask) != 0 else { return nil }
            return (id, ShortcutModifierSides.label(symbol, side: side), side)
        }
    }
    var label: String { (modifierKeys.map(\.label) + [keyLabel]).joined(separator: " ") }
    var isValid: Bool {
        keyCode <= 127 && modifiers & UInt32(controlKey | optionKey | cmdKey) != 0
            && modifiers & ~UInt32(controlKey | optionKey | shiftKey | cmdKey) == 0
            && modifierSides?.isValid(for: modifiers) != false
    }
    init(keyCode: UInt32, modifiers: UInt32, key: String, modifierSides: ShortcutModifierSides? = nil) {
        self.keyCode = keyCode; self.modifiers = modifiers; self.key = key
        self.modifierSides = modifierSides
    }
    init(event: NSEvent, mode: ShortcutMatchMode = .functional) {
        keyCode = UInt32(event.keyCode)
        modifiers = Self.carbonModifiers(event.modifierFlags.rawValue)
        modifierSides = mode == .physical
            ? ShortcutModifierSides(flags: event.modifierFlags.rawValue, modifiers: modifiers) : nil
        let special: [UInt16: String] = [123: "←", 124: "→", 125: "↓", 126: "↑", 36: "↩", 48: "⇥", 49: "Space", 51: "⌫"]
        key = special[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? "\(event.keyCode)"
    }
    static func rowDefault(_ index: Int) -> Self? {
        guard (0..<9).contains(index) else { return nil }
        let digit = index + 1
        return Self(keyCode: UInt32(digitCodes[digit].numberRow), modifiers: UInt32(optionKey), key: String(digit))
    }
    func conflicts(with other: Self) -> Bool {
        guard modifiers == other.modifiers, keyCodes.contains(where: other.keyCodes.contains) else { return false }
        guard let modifierSides, let otherSides = other.modifierSides else { return true }
        return modifierSides.overlaps(otherSides)
    }
    func matches(keyCode: UInt32, flags: UInt) -> Bool {
        (self.keyCode == keyCode || digitAlias == keyCode)
            && modifiers == Self.carbonModifiers(flags)
            && modifierSides?.matches(flags: flags) != false
    }
    private static func carbonModifiers(_ raw: UInt) -> UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: raw)
        return [(NSEvent.ModifierFlags.command, cmdKey), (.option, optionKey), (.control, controlKey), (.shift, shiftKey)]
            .reduce(0) { $0 | (flags.contains($1.0) ? UInt32($1.1) : 0) }
    }
}
