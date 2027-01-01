import SwiftUI

extension MenuBarItem {
    /// The system input menu keeps its place while editing is temporarily unavailable.
    var usesRowGrouping: Bool { canMove || InputMenuHost.identifies(self) }
}

/// The library previews draft memberships, including hidden rows. Apply updates the menu bar.
struct MenuBarIconInventory {
    private(set) var readOnly: [MenuBarItem] = []
    private(set) var assigned: [MenuBarItem] = []
    private(set) var shortcuts: [MenuBarItem] = []
    private(set) var permanent: [MenuBarItem] = []
    private(set) var permanentShortcuts: [MenuBarItem] = []

    var hasPermanentItems: Bool { !permanent.isEmpty || !permanentShortcuts.isEmpty }

    func permanentItem(id: String) -> MenuBarItem? {
        permanent.first { $0.id == id } ?? permanentShortcuts.first { $0.id == id }
    }

    /// Tabs filter the upper groups only. Both sources share the permanent strip.
    func showing(_ source: MenuBarInventoryState.Source?) -> Self {
        var result = self
        switch source {
        case .discovered:
            result.shortcuts = []
        case .custom:
            result.readOnly = []
            result.assigned = []
        case nil:
            break
        }
        return result
    }

    init(discovered: [MenuBarItem], custom: [MenuBarItem], assignedKeys: Set<String>) {
        var seen = Set<String>()
        for item in discovered where seen.insert(item.selectionKey).inserted {
            if !item.usesRowGrouping {
                readOnly.append(item)
            } else if assignedKeys.contains(item.selectionKey) {
                assigned.append(item)
            } else {
                permanent.append(item)
            }
        }
        for item in custom {
            if assignedKeys.contains(item.selectionKey) {
                shortcuts.append(item)
            } else {
                permanentShortcuts.append(item)
            }
        }
    }
}

struct MenuBarInventoryState {
    enum Source { case discovered, custom }
    enum DropArea { case disclosure, inventory }

    var source = Source.discovered
    var expanded = true
    var searchVisible = false
    private(set) var dropArea: DropArea?

    var receiving: Bool { dropArea != nil }
    var isOpen: Bool { expanded || receiving }
    var visibleSource: Source { receiving ? .custom : source }

    // Dragging previews the destination. Only a successful drop commits the change of tab.
    mutating func target(_ area: DropArea, active: Bool) {
        if active { dropArea = area } else if dropArea == area { dropArea = nil }
    }

    mutating func finishDrop(accepted: Bool) {
        dropArea = nil
        guard accepted else { return }
        expanded = true
        searchVisible = false
        source = .custom
    }
}

@MainActor @Observable
final class MenuBarRowHover {
    struct Icon: Equatable {
        let row: UUID
        let key: String
        let name: String
    }

    private(set) var displayed: Icon?
    private(set) var keyboardFocus: String?
    @ObservationIgnored private var restore: Task<Void, Never>?

    func focus(_ membership: String?) {
        if membership != nil { clear() }
        keyboardFocus = membership
    }

    func enter(_ icon: Icon) {
        restore?.cancel()
        restore = nil
        keyboardFocus = nil
        displayed = icon
    }

    func leave(_ icon: Icon) {
        guard displayed == icon, restore == nil else { return }
        restore = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.clear()
        }
    }

    func clear() {
        restore?.cancel()
        restore = nil
        displayed = nil
        keyboardFocus = nil
    }
}
