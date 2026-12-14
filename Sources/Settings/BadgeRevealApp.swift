import CoreGraphics

/// One switch per app, including enabled apps that are temporarily offline.
struct BadgeRevealApp: Identifiable {
    let id: String
    let name: String
    let item: MenuBarItem?

    @MainActor static func list(items: [MenuBarItem], names: [String: String],
                                selection: BadgeRevealSelection) -> [Self] {
        var live: [String: MenuBarItem] = [:]
        for item in items where selection.scope.includes(item.bundleID) && item.badgeOwner != nil {
            live[item.bundleID] = item
        }
        return selection.enabled.union(live.keys).map { id in
            Self(id: id, name: names[id] ?? MenuBarIconCache.applicationName(id) ?? id, item: live[id])
        }.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }
}

extension CabinetModel {
    struct BadgeRow: Identifiable {
        let id: String
        let name: String
        let image: CGImage?
        let status: String?
    }

    var badgeRows: [BadgeRow] {
        let apps = BadgeRevealApp.list(items: editor.items, names: editor.applicationNames,
                                       selection: badgeSelection)
        let assigned = editor.baseline.selectedKeys
        return apps.map { app in
            let image = app.item.flatMap { editor.images[$0.id] }
            let status = badgeSelection[app.id] ? badgeStatus(for: app, assigned: assigned) : nil
            return BadgeRow(id: app.id, name: app.name, image: image, status: status)
        }
    }

    private func badgeStatus(for app: BadgeRevealApp, assigned: Set<String>) -> String {
        guard let item = app.item else { return L10n.text("settings.badgeInactive") }
        guard let state = service.badgeReveal.state(for: app.id) else { return L10n.text("settings.badgePaused") }
        let value: String
        switch state.reading {
        case .unavailable:
            value = L10n.text("settings.badgeUnavailable")
        case .empty:
            value = state.hasSeenNumber ? L10n.text("settings.badgeCleared") : L10n.text("settings.badgeReady")
        case .number(let count):
            value = L10n.text("settings.badgeCount", String(count))
        }
        return assigned.contains(item.selectionKey) ? value : L10n.text("settings.badgeUnassigned", value)
    }
}
