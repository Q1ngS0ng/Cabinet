/// Row restrictions before temporary badge reveals. The independent controls have
/// their own switches, so their host applications must remain on the allowlist.
struct MenuBarVisibilityPolicy {
    struct Targets {
        var bundles = Set<String>()
        var systemItems = Set<Int>()
        var independent = Set<IndependentSystemItems.Kind>()
    }

    let snapshot: NativeMenuBarSnapshot
    let previouslyHidden: Targets

    /// A nil result means an unidentified item prevents safe use of the allowlist.
    /// An empty result means no restrictions are needed.
    func targets(for items: [MenuBarItem], in layout: MenuBarRows, row: Int, independentOnly: Bool) -> Targets? {
        guard !items.isEmpty else { return Targets() }
        let selected = layout.selectedKeys
        let shown = Set(layout.rows[row])
        let candidates = items.filter {
            $0.canMove && selected.contains($0.selectionKey) && !shown.contains($0.selectionKey)
        }
        // Assess the whole row before excluding individual unreadable or unregistered owners.
        if !independentOnly, snapshot.hasUnidentifiedItems, candidates.contains(where: {
            !NativeMenuBarInventory.isSystemHost($0.bundleID)
                || $0.systemIdentifier.flatMap(NativeMenuBarSystemItem.init(identifier:)) != nil
        }) { return nil }

        let confirmedExtras = Set(snapshot.items.filter { NativeMenuExtra.identify($0) != nil }.map(\.selectionKey))
        var result = Targets()
        for item in candidates {
            guard !snapshot.unregisteredBundleIdentifiers.contains(item.bundleID) else { continue }
            let independent = IndependentSystemItems.identify(item)
            let system = item.systemIdentifier.flatMap(NativeMenuBarSystemItem.init(identifier:))?.rawValue
            if snapshot.unreadableBundleIdentifiers.contains(item.bundleID),
               !confirmedExtras.contains(item.selectionKey),
               !retainsHiddenIdentity(item.bundleID, independent: independent, system: system) { continue }

            if let independent { result.independent.insert(independent) }
            guard !independentOnly else { continue }
            if let system { result.systemItems.insert(system) }
            if item.systemIdentifier == nil && !NativeMenuBarInventory.isSystemHost(item.bundleID) {
                result.bundles.insert(item.bundleID)
            }
        }
        return result
    }

    /// An AX timeout can preserve an existing restriction, never authorize a new one.
    private func retainsHiddenIdentity(
        _ bundle: String, independent: IndependentSystemItems.Kind?, system: Int?
    ) -> Bool {
        guard snapshot.runningBundleIdentifiers.contains(bundle) else { return false }
        if let independent { return previouslyHidden.independent.contains(independent) }
        if let system { return previouslyHidden.systemItems.contains(system) }
        return previouslyHidden.bundles.contains(bundle)
    }
}
