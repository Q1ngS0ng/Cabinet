import Foundation

/// System controls with verified independent visibility switches: the input menu and the
/// SystemUIServer extras. The assessment backend never receives their hosts as hiding targets.
/// Each item's failure or external change stays isolated to that item.
@MainActor
final class IndependentSystemItems {
    enum Kind: CaseIterable {
        case inputMenu, siri, vpn, timeMachine
        var title: String {
            switch self {
            case .inputMenu: return L10n.text("rows.settings.inputMenuName")
            case .siri: return "Siri"
            case .vpn: return "VPN"
            case .timeMachine: return L10n.text("rows.settings.timeMachineName")
            }
        }
    }
    private let backends: [Kind: any SystemItemVisibilityBackend]
    private var paused = Set<Kind>()
    private var failures: [Kind: String] = [:]
    /// Items whose current failure is the user's own change outside Cabinet.
    private var externalChanges = Set<Kind>()
    private var generation = 0
    private(set) var hidden = Set<Kind>()
    var onChange: () -> Void = {}

    init(inputMenu: (any SystemItemVisibilityBackend)? = nil, siri: (any SystemItemVisibilityBackend)?,
         vpn: (any SystemItemVisibilityBackend)?, timeMachine: (any SystemItemVisibilityBackend)?) {
        var values: [Kind: any SystemItemVisibilityBackend] = [:]
        values[.inputMenu] = inputMenu; values[.siri] = siri; values[.vpn] = vpn; values[.timeMachine] = timeMachine
        backends = values
    }

    nonisolated static func identify(_ item: MenuBarItem) -> Kind? {
        if NativeMenuBarInventory.isInputMenu(item) { return .inputMenu }
        if SiriMenuBarItem.identifies(item) { return .siri }
        switch NativeMenuExtra.identify(item) {
        case .vpn: return .vpn
        case .timeMachine: return .timeMachine
        case nil: return nil
        }
    }

    var available: Set<Kind> { Set(backends.filter { $0.value.isAvailable }.map(\.key)) }
    var diagnostics: [String] { Kind.allCases.compactMap { kind in failures[kind].map { kind.title + ": " + $0 } } }
    /// The user's own change outside Cabinet is reported in diagnostics only. Any later,
    /// different failure of the same item is a real issue again, even while it stays paused.
    var issue: String? {
        let names = Kind.allCases.filter { failures[$0] != nil && !externalChanges.contains($0) }.map(\.title)
        return names.isEmpty ? nil : L10n.text("menuBar.native.systemItemFailed", names.joined(separator: ", "))
    }

    func resume() { paused = [] }

    /// False means this operation was invalidated, not that one item's interface failed.
    /// Failures and external changes are isolated to the affected item.
    func apply(_ desired: Set<Kind>, hiding: Bool) async -> Bool {
        let revision = generation
        for kind in Kind.allCases where desired.contains(kind) == hiding {
            if hiding && paused.contains(kind) { continue }
            await apply(kind, hidden: hiding)
            guard revision == generation, !Task.isCancelled else { return false }
        }
        return true
    }

    func restore() async -> Bool {
        guard await apply([], hiding: false) else { return false }
        paused = []
        return failures.isEmpty
    }

    func reset() {
        generation += 1
        for backend in backends.values { backend.reset() }
        hidden = []
    }

    private func apply(_ kind: Kind, hidden shouldHide: Bool) async {
        guard let backend = backends[kind] else {
            setFailure(shouldHide ? "The independent menu icon interface is unavailable." : nil, for: kind)
            return
        }
        let revision = generation
        let succeeded = await backend.apply(hidden: shouldHide)
        guard revision == generation, !Task.isCancelled else { return }
        if succeeded {
            if shouldHide { hidden.insert(kind) } else { hidden.remove(kind) }
            setFailure(nil, for: kind)
        } else {
            hidden.remove(kind)
            let external = backend.requiresExplicitResume
            if external { paused.insert(kind) }
            setFailure(backend.failureReason ?? "The menu icon did not confirm its visibility.", for: kind,
                       external: external)
        }
    }

    private func setFailure(_ reason: String?, for kind: Kind, external: Bool = false) {
        let isExternal = reason != nil && external
        guard failures[kind] != reason || externalChanges.contains(kind) != isExternal else { return }
        failures[kind] = reason
        if isExternal { externalChanges.insert(kind) } else { externalChanges.remove(kind) }
        onChange()
    }
}
