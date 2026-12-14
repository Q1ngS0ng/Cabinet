import Foundation

/// Stores Cabinet's row configuration in its own preferences domain.
@MainActor
struct MenuBarPreferences {
    var defaults: UserDefaults = .standard
    var rows: MenuBarRows {
        guard let storedRows = defaults.array(forKey: "rows") as? [[String]] else {
            return MenuBarRows([[], [], []], names: ["", "", L10n.text("rows.settings.defaultHiddenName")],
                               visibility: [true, true, false])
        }
        return MenuBarRows(storedRows, names: defaults.stringArray(forKey: "rowNames") ?? [],
                           visibility: defaults.array(forKey: "rowVisibility") as? [Bool] ?? [],
                           ids: defaults.stringArray(forKey: "rowIDs") ?? [])
    }
    var currentRow: Int { defaults.integer(forKey: "currentRow") }
    func saveRows(_ rows: MenuBarRows, current: Int) {
        defaults.set(rows.rows, forKey: "rows")
        defaults.set(rows.names, forKey: "rowNames")
        defaults.set(rows.visibility, forKey: "rowVisibility")
        defaults.set(rows.ids, forKey: "rowIDs")
        defaults.set(current, forKey: "currentRow")
    }
}
