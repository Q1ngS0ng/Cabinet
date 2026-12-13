import Foundation

/// User-facing names are independent of process names and changing status descriptions.
enum MenuBarItemName {
    /// The input source supplies the artwork; row membership belongs to its system menu.
    static func isInputMenu(_ item: MenuBarItem) -> Bool {
        InputMenuHost.matches(item.bundleID)
            && item.selectionKey.lowercased() == InputMenuHost.selectionKey.lowercased()
    }

    /// Activity content can name an iPhone or Mac app without changing its system host.
    static func isLiveActivity(_ item: MenuBarItem) -> Bool {
        guard item.bundleID.lowercased() == "com.apple.menubaragent" else { return false }
        return [item.id, item.selectionKey].contains { identity in
            guard let marker = identity.range(of: ":id:") else { return false }
            return identity[marker.upperBound...].hasPrefix("live-activity-pill-")
        }
    }

    static func displayName(for item: MenuBarItem, applicationName: String?) -> String {
        if NativeMenuExtra.identify(item) == .timeMachine { return L10n.text("rows.settings.timeMachineName") }
        if isInputMenu(item) { return L10n.text("rows.settings.inputMenuName") }
        if isLiveActivity(item) { return L10n.text("rows.settings.liveActivityName") }
        if item.bundleID.lowercased() == "com.apple.weather.menu" { return L10n.text("rows.settings.weatherName") }
        let source = !MenuBarSystemIcons.isSystemItem(item) ? applicationName ?? item.title : item.title
        let name = source.components(separatedBy: CharacterSet(charactersIn: ",，\n\r")).first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if MenuBarSystemIcons.isSystemItem(item), item.systemIdentifier == nil,
           ["systemuiserver", "menubaragent", "controlcenter", "textinputmenuagent", item.bundleID.lowercased()].contains(name.lowercased()) {
            return L10n.text("rows.settings.systemItemName")
        }
        return name.isEmpty ? item.title : name
    }
}
