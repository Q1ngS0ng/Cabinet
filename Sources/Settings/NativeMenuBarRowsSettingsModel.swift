import AppKit
import Observation

/// Row memberships are edited locally; Apply changes native visibility without moving icons.
@MainActor @Observable
final class NativeMenuBarRowsSettingsModel {
    private(set) var draft: MenuBarRows
    private(set) var baseline: MenuBarRows
    private(set) var items: [MenuBarItem] = []
    private(set) var knownItems: [String: MenuBarItem] = [:]
    private(set) var images: [String: CGImage] = [:]
    private(set) var applicationNames: [String: String] = [:]
    private(set) var currentRow: Int
    private(set) var available: Bool
    private(set) var visibilityIsSuspended: Bool
    private(set) var unavailableReason: String?
    private(set) var diagnosticDetails: [String]
    private var messageKey: String?
    var message: String? { messageKey.map { L10n.text($0) } }
    private(set) var loading = false
    private(set) var applying = false
    private var rowOrder: MenuBarRowOrder
    var search = ""
    @ObservationIgnored private let service: any MenuBarService
    @ObservationIgnored private let navigator: MenuBarRowNavigator
    @ObservationIgnored let icons: MenuBarIconCache
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private var refreshPending = false
    @ObservationIgnored private let refreshResults = Broadcaster<Void>()
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var inventoryRevision: Int?
    @ObservationIgnored private var rowSelection: Task<Bool, Never>?

    init(service: any MenuBarService, icons: MenuBarIconCache? = nil, navigator: MenuBarRowNavigator? = nil) {
        self.service = service; self.icons = icons ?? MenuBarIconCache()
        self.navigator = navigator ?? MenuBarRowNavigator(service: service)
        let rows = service.rowConfiguration
        draft = rows; baseline = rows
        rowOrder = MenuBarRowOrder(count: rows.rows.count)
        currentRow = service.currentRow; available = service.isAvailable
        visibilityIsSuspended = service.visibilityIsSuspended
        unavailableReason = service.unavailableReason
        diagnosticDetails = service.diagnosticDetails
    }

    deinit { observation?.cancel() }

    func setVisible(_ visible: Bool) {
        guard !visible || !stopped else { return }
        guard visible != (observation != nil) else { return }
        if !visible { observation?.cancel(); observation = nil; refreshPending = false; return }
        let changes = service.changes()
        observation = Task { [weak self] in
            await self?.refresh()
            for await _ in changes {
                guard !Task.isCancelled else { return }
                await self?.serviceChanged()
            }
        }
    }

    /// Pending UI work must not restart discovery after application shutdown begins.
    func stop() {
        stopped = true
        refreshResults.finish()
        rowSelection?.cancel()
        setVisible(false)
    }

    private func serviceChanged() async {
        let availabilityChanged = available != service.isAvailable
        readStatus()
        guard availabilityChanged || baseline != service.rowConfiguration || service.inventoryRevision == nil
            || inventoryRevision != service.inventoryRevision else { return }
        await refresh()
    }

    var hasChanges: Bool { draft != baseline || rowOrder.isReordered }
    var rowIDs: [UUID] { rowOrder.ids }
    var statusMessage: String? { unavailableReason ?? message }
    var unavailableMessage: String { unavailableReason ?? L10n.text("menuBar.native.unavailable") }
    var discoveredItemCount: Int { Set(items.map(\.selectionKey)).count }
    var filteredItems: [MenuBarItem] {
        var seen = Set<String>()
        var groups = Array(repeating: [MenuBarItem](), count: 3)
        // Keep inventory positions stable during edits; regroup after Apply updates the baseline.
        let assigned = baseline.selectedKeys
        for item in items {
            let matches = search.isEmpty || item.title.localizedCaseInsensitiveContains(search)
                || item.bundleID.localizedCaseInsensitiveContains(search) || shortName(for: item).localizedCaseInsensitiveContains(search)
            // One entry per visibility group; search still considers every sibling's title.
            guard matches, seen.insert(item.selectionKey).inserted else { continue }
            let group = !item.canMove ? 0 : assigned.contains(item.selectionKey) ? 1 : 2
            groups[group].append(item)
        }
        return groups.flatMap { $0 }
    }
    func shortName(for item: MenuBarItem) -> String {
        Self.shortName(for: item, applicationName: applicationNames[item.bundleID])
    }
    /// Status descriptions can be weather or connection state; app labels should remain recognizable.
    static func shortName(for item: MenuBarItem, applicationName: String?) -> String {
        MenuBarItemName.displayName(for: item, applicationName: applicationName)
    }
    func liveItems(for key: String) -> [MenuBarItem] { items.filter { $0.selectionKey == key } }
    func isOffline(_ item: MenuBarItem) -> Bool { !items.contains { $0.id == item.id } }
    func itemStatus(_ item: MenuBarItem) -> String {
        guard !isOffline(item) else { return "" }
        let key = !item.canMove ? "rows.settings.nativeReadOnly"
            : MenuBarItemName.isInputMenu(item) ? "rows.settings.nativeInputMenu"
            : item.systemIdentifier != nil || SiriMenuBarItem.identifies(item)
                ? "rows.settings.nativeSystemItem" : "rows.settings.nativeLinked"
        return L10n.text(key)
    }
    func help(for item: MenuBarItem) -> String {
        let namedSystemItem = MenuBarItemName.isLiveActivity(item) || MenuBarItemName.isInputMenu(item)
        let title = namedSystemItem ? shortName(for: item) + " · " + item.title : item.title
        return [title, itemStatus(item)].filter { !$0.isEmpty }.joined(separator: "\n")
    }
    func rowItems(for key: String) -> [MenuBarItem] {
        let live = liveItems(for: key)
        if !live.isEmpty { return live }
        let remembered = knownItems.values.filter { $0.selectionKey == key }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if !remembered.isEmpty { return remembered }
        if let cached = icons.offlineItem(for: key) { return [cached] }
        let bundle = String(key.split(separator: ":", maxSplits: 1).first ?? "")
        return [MenuBarItem(id: "offline:" + key, title: bundle, bundleID: bundle,
                            frame: CGRect(x: 0, y: 0, width: 28, height: 28), selectionKey: key,
                            isVisible: false, canMove: false)]
    }

    /// Only diagnostics waits. The navigator's refresh callback must return before Apply can finish.
    func refreshForDiagnostics() async -> Bool {
        guard !stopped, !Task.isCancelled else { return false }
        while loading || applying {
            var results = refreshResults.stream(bufferingNewest: 1).makeAsyncIterator()
            if await results.next() != nil { return !stopped && !Task.isCancelled }
            // Reopening the window can replace a cancelled observation with a new scan.
            guard observation != nil, !stopped, !Task.isCancelled else { return false }
        }
        await refresh()
        return !stopped && !Task.isCancelled
    }

    func refresh() async {
        guard !stopped, !Task.isCancelled else {
            if !loading && !applying { refreshResults.finish() }
            return
        }
        guard !loading, !applying else { refreshPending = true; return }
        refreshPending = false
        loading = true
        defer {
            loading = false
            if !applying { refreshResults.finish() }
            if refreshPending {
                refreshPending = false
                Task { [weak self] in await self?.refresh() }
            }
        }
        if service.isAvailable { service.start() }
        let found = await service.inventory()
        guard !stopped, !Task.isCancelled else { return }
        inventoryRevision = service.inventoryRevision
        icons.rememberApplications(in: found)
        // Native discovery migrates old per-item keys; retain a draft only after a user edit.
        if !hasChanges { resetDraft() }
        readStatus()
        items = found.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let bundles = Set(items.filter { !MenuBarSystemIcons.isSystemItem($0) }.map(\.bundleID))
        applicationNames = applicationNames.filter { bundles.contains($0.key) }
        for bundle in bundles {
            if let name = MenuBarIconCache.applicationName(bundle) {
                applicationNames[bundle] = name
            }
        }

        // Replace live groups in full, keeping individual icons for selected offline groups.
        var missingKeys = draft.selectedKeys.union(baseline.selectedKeys)
        missingKeys.subtract(items.lazy.map(\.selectionKey))
        var refreshedItems = knownItems.filter { missingKeys.contains($0.value.selectionKey) }
        for item in items { refreshedItems[item.id] = item }
        knownItems = refreshedItems

        var refreshedImages: [String: CGImage] = [:]
        for item in refreshedItems.values {
            missingKeys.remove(item.selectionKey)
            refreshedImages[item.id] = icons.preview(for: item)?.image
        }
        for key in missingKeys {
            if let item = icons.offlineItem(for: key) {
                refreshedImages[item.id] = icons.preview(for: item)?.image
            }
        }
        images = refreshedImages
        if !applying { refreshResults.send(()) }
    }

    func refreshLanguage() { unavailableReason = service.unavailableReason }

    private func readStatus() {
        available = service.isAvailable; unavailableReason = service.unavailableReason
        diagnosticDetails = service.diagnosticDetails
        visibilityIsSuspended = service.visibilityIsSuspended; currentRow = rowOrder.index(for: service.currentRow)
    }

    func resize(to count: Int) {
        guard !applying else { return }
        draft.resize(to: count); rowOrder.resize(to: draft.rows.count)
        currentRow = rowOrder.index(for: service.currentRow); messageKey = nil
    }
    func removeRow(at row: Int) {
        guard !applying, draft.rows.count > 1, draft.rows.indices.contains(row) else { return }
        draft.removeRow(at: row)
        rowOrder.remove(at: row); currentRow = rowOrder.index(for: service.currentRow); messageKey = nil
    }
    @discardableResult func moveRow(from source: Int, to destination: Int) -> Bool {
        guard !applying, rowOrder.move(from: source, to: destination) else { return false }
        draft.moveRow(from: source, to: destination)
        currentRow = rowOrder.index(for: service.currentRow); messageKey = nil
        return true
    }
    func renameRow(_ row: Int, to name: String) {
        guard !applying else { return }
        draft.rename(row, to: name); messageKey = nil
    }
    func setRowVisible(_ row: Int, _ visible: Bool) {
        guard !applying else { return }
        draft.setVisible(visible, for: row); messageKey = nil
    }
    @discardableResult func insert(_ key: String, in row: Int, before target: String? = nil) -> Bool {
        guard !applying, MenuBarRows.accepts(key), draft.rows.indices.contains(row),
              items.contains(where: { $0.selectionKey == key && $0.canMove }) || draft.selectedKeys.contains(key) else { return false }
        draft.insert(key, in: row, before: target); messageKey = nil; return true
    }

    /// Only a completed row drop removes its source membership; inventory drags add a membership.
    @discardableResult func drop(_ item: MenuBarItemDrag, in row: Int, before target: String? = nil) -> Bool {
        guard !applying, draft.rows.indices.contains(row),
              target.map({ draft.contains($0, in: row) }) ?? true else { return false }
        guard let sourceID = item.sourceRow else { return insert(item.key, in: row, before: target) }
        guard let source = rowIDs.firstIndex(of: sourceID), draft.contains(item.key, in: source) else { return false }
        var moved = draft
        moved.insert(item.key, in: row, before: target)
        if source != row { moved.remove(item.key, from: source) }
        draft = moved; messageKey = nil
        return true
    }

    func remove(_ key: String, from row: Int) {
        guard !applying else { return }
        draft.remove(key, from: row); messageKey = nil
    }
    func revert() {
        guard !applying else { return }
        resetDraft(); messageKey = nil
    }

    private func resetDraft() {
        let rows = service.rowConfiguration
        // Inventory refreshes must not replace views (or interrupt a drag) when rows are unchanged.
        if draft != rows || rowOrder.isReordered { rowOrder = MenuBarRowOrder(count: rows.rows.count) }
        draft = rows; baseline = rows; currentRow = service.currentRow
    }

    func resetLayout() async {
        guard !applying else { return }
        applying = true; messageKey = "rows.settings.nativeResetting"
        let success = await navigator.submit(.showAll).value
        readStatus()
        messageKey = success ? "rows.settings.nativeResetDone" : "tray.rows.resetFailed"
        applying = false
        await refresh()
    }

    func apply() async {
        guard !stopped, !Task.isCancelled else { return }
        guard hasChanges || visibilityIsSuspended, !applying, !loading else { return }
        guard service.rowConfiguration == baseline else { messageKey = "rows.settings.conflict"; return }
        applying = true; messageKey = nil
        let order = rowOrder
        let success = await navigator.configureRows(draft, replacing: baseline,
                                                    selecting: { order.index(for: $0) }).value
        if success { resetDraft() }
        readStatus()
        if success {
            messageKey = "rows.settings.saved"
        } else {
            messageKey = service.rowConfiguration == baseline
                ? "rows.settings.failed" : "rows.settings.conflict"
        }
        applying = false
        await refresh()
    }

    func selectRow(_ row: Int) async {
        guard !stopped, !Task.isCancelled, rowSelection == nil, !hasChanges, !applying, !loading,
              service.rowConfiguration.isVisible(row) else { return }
        guard service.rowConfiguration == baseline else { messageKey = "rows.settings.conflict"; return }
        guard row != service.currentRow || service.visibilityIsSuspended else { readStatus(); return }
        messageKey = nil
        let selection = navigator.submit(.select(row))
        rowSelection = selection
        defer { rowSelection = nil }
        let success = await selection.value
        guard !stopped, !Task.isCancelled else { return }
        readStatus()
        if !success { messageKey = "tray.rows.failed" }
    }
}
