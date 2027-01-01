/// Recognizing the host alone does not establish that it owns one controllable menu.
enum InputMenuHost {
    static let bundleID = "com.apple.TextInputMenuAgent"
    static let selectionKey = bundleID + ":single"

    static func matches(_ identifier: String?) -> Bool {
        identifier?.lowercased() == bundleID.lowercased()
    }

    static func identifies(_ item: MenuBarItem) -> Bool {
        matches(item.bundleID) && item.selectionKey == selectionKey
    }

    /// A failed scan can report one temporary button before it stops.
    /// The cache checks the process again before retaining its previous item.
    static func replacesCachedMenu(in snapshot: NativeMenuBarSnapshot) -> Bool {
        guard snapshot.unreadableBundleIdentifiers.contains(where: matches) else {
            return snapshot.items.contains { matches($0.bundleID) }
        }
        let owners = snapshot.runningOwners.filter { matches($0.bundleID) }
        guard owners.count == 1, let owner = owners.first else { return true }
        let buttons = snapshot.items.filter { matches($0.bundleID) }
        guard let button = buttons.first else { return false }
        return buttons.count > 1 || button.inventoryOwner != owner || !button.selectionKey.hasPrefix("session:")
    }
}
