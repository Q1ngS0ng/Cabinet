/// Items outlive a single Accessibility scan. A hidden process can return no items,
/// and a partial read can assign fresh identities to items we already have.
struct MenuBarInventoryCache {
    private var itemsByID: [String: MenuBarItem] = [:]
    private var availableControls = Set<IndependentSystemItems.Kind>()
    private(set) var revision = 0

    var items: [MenuBarItem] { Array(itemsByID.values) }

    func canEdit(_ item: MenuBarItem) -> Bool {
        item.canMove && (!InputMenuHost.identifies(item) || availableControls.contains(.inputMenu))
    }

    mutating func removeAllItems() {
        itemsByID.removeAll()
    }

    /// Returns whether observers need a refresh. Only changes that affect the
    /// editor's contents advance its revision, so switching rows preserves drafts.
    mutating func reconcile(
        _ snapshot: NativeMenuBarSnapshot,
        hiddenBundles: Set<String>,
        hiddenSystemItems: Set<Int>,
        availableControls controls: Set<IndependentSystemItems.Kind>
    ) -> Bool {
        let previous = itemsByID
        if snapshot.failureReason == nil {
            discardReplacedItems(in: snapshot, hiddenBundles: hiddenBundles, hiddenSystemItems: hiddenSystemItems)
        }

        // Seed all items from an owner's first partial read, then keep that
        // collection intact until a complete read can replace it.
        let retained = Set(itemsByID.values.compactMap(\.inventoryOwner))
        for item in snapshot.items {
            if let owner = item.inventoryOwner, retained.contains(owner),
               !snapshot.fullyReadOwners.contains(owner) { continue }
            itemsByID[item.id] = item
        }

        // Keep the last verified identity for visibility, but suspend editing until the scan recovers.
        var editable = controls
        if snapshot.unreadableBundleIdentifiers.contains(where: InputMenuHost.matches) {
            editable.remove(.inputMenu)
        }
        let controlsChanged = availableControls != editable
        availableControls = editable
        if controlsChanged || editorContentsChanged(from: previous) { revision += 1 }
        return controlsChanged || previous != itemsByID
    }

    private func editorContentsChanged(from previous: [String: MenuBarItem]) -> Bool {
        if previous.count != itemsByID.count { return true }
        return itemsByID.contains { id, item in
            guard let old = previous[id] else { return true }
            return old.title != item.title || old.bundleID != item.bundleID
                || old.selectionKey != item.selectionKey || old.canMove != item.canMove
                || old.systemIdentifier != item.systemIdentifier
        }
    }

    private mutating func discardReplacedItems(
        in snapshot: NativeMenuBarSnapshot, hiddenBundles: Set<String>, hiddenSystemItems: Set<Int>
    ) {
        // Entries without an AX owner can only be refreshed at bundle scope.
        let refreshedBundles = Set(snapshot.items.map(\.bundleID))
            .union(snapshot.fullyReadBundleIdentifiers.subtracting(hiddenBundles))
            .subtracting(snapshot.unreadableBundleIdentifiers)
            .subtracting(snapshot.unregisteredBundleIdentifiers)
        let nonemptyOwners = Set(snapshot.items.compactMap(\.inventoryOwner))
        let rediscovered = Set(snapshot.items.compactMap { item -> String? in
            guard item.canDisappearWhileRunning else { return nil }
            if let owner = item.inventoryOwner, !snapshot.fullyReadOwners.contains(owner) { return nil }
            return item.selectionKey
        })
        let replaceInputMenu = InputMenuHost.replacesCachedMenu(in: snapshot)
        let hasSiri = snapshot.items.contains { SiriMenuBarItem.matches(owner: $0.bundleID, title: $0.title) }

        itemsByID = itemsByID.filter { _, item in
            guard snapshot.runningBundleIdentifiers.contains(item.bundleID) else { return false }
            // Losing the unique identity also revokes the old control's capabilities.
            if replaceInputMenu && InputMenuHost.matches(item.bundleID) { return false }
            if hasSiri && SiriMenuBarItem.identifies(item) { return false }
            if rediscovered.contains(item.selectionKey) { return false }

            if let owner = item.inventoryOwner {
                guard snapshot.runningOwners.contains(owner) else { return false }
                guard snapshot.fullyReadOwners.contains(owner) else { return true }
                if hiddenBundles.contains(item.bundleID) && !nonemptyOwners.contains(owner) { return true }
            } else if !refreshedBundles.contains(item.bundleID) {
                return true
            }
            if let control = item.systemIdentifier.flatMap(NativeMenuBarSystemItem.init(identifier:)),
               hiddenSystemItems.contains(control.rawValue) { return true }
            return item.canDisappearWhileRunning
        }
    }
}

private extension MenuBarItem {
    /// Folding and system capacity can temporarily omit these items from a complete read.
    var canDisappearWhileRunning: Bool {
        !selectionKey.hasPrefix("session:")
            && (systemIdentifier != nil || NativeMenuBarInventory.isSystemHost(bundleID)
                || bundleID.lowercased() == "com.apple.weather.menu")
    }
}
