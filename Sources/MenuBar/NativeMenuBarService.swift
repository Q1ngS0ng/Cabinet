import AppKit
import ApplicationServices

/// macOS 27 rows select application bundles. Originals keep their native order and menus.
@MainActor
final class NativeMenuBarService: MenuBarService {
    /// Brightness, HDR headroom and desktop changes can notify without changing this layout.
    struct DisplayLayout: Equatable {
        struct Screen: Equatable {
            var frame: CGRect
            var scale: CGFloat
        }
        var main: CGDirectDisplayID
        var screens: [CGDirectDisplayID: Screen]

        @MainActor static func current() -> Self? {
            var screens: [CGDirectDisplayID: Screen] = [:]
            for screen in NSScreen.screens {
                guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                    return nil
                }
                screens[number.uint32Value] = Screen(frame: screen.frame, scale: screen.backingScaleFactor)
            }
            // Use the physical primary display, not NSScreen.main, which follows focus.
            return Self(main: CGMainDisplayID(), screens: screens)
        }
    }

    var visibilityIsSuspended: Bool { suspended }
    private(set) var rowConfiguration: MenuBarRows
    private(set) var currentRow: Int
    var inventoryRevision: Int? { inventoryGeneration }
    var selectedKeys: Set<String> { rowConfiguration.selectedKeys }
    var isAvailable: Bool {
        canRetainVisibility && !systemSleeping && !screensSleeping && sessionState() == .active
    }
    var unavailableReason: String? {
        if !isAvailable { return L10n.text("menuBar.native.unavailable") }
        return failureKey.map { L10n.text($0) } ?? systemItems.issue
    }
    var diagnosticDetails: [String] {
        let details = [failureDetail].compactMap { $0 } + systemItems.diagnostics + lastDiagnostics
        var seen = Set<String>()
        return details.filter { seen.insert($0).inserted }
    }

    private let backend: any MenuBarVisibilityBackend
    private let systemItems: IndependentSystemItems
    private let scan: () async -> NativeMenuBarSnapshot
    private let available: () -> Bool
    private let sessionState: () -> ScreenLock.State
    private let displayLayout: @MainActor () -> DisplayLayout?
    private let save: (MenuBarRows, Int) -> Void
    private let observeWorkspace: Bool
    private let notifications: NotificationCenter
    private let workspaceNotifications: NotificationCenter?
    private let now: () -> ContinuousClock.Instant
    private let feed = Broadcaster<Void>()
    private var known: [String: MenuBarItem] = [:]
    private var inventoryGeneration = 0
    private var availableSystemItems = Set<IndependentSystemItems.Kind>()
    private var hidden = Set<String>()
    private var hiddenSystemItems = Set<Int>()
    private var appliedAllowlist: Set<String>?
    private var appliedSystemAllowlist: Set<Int>?
    private var running = Set<String>()
    private var started = false
    private var updating = false
    private var restoringRevision: Int?
    private var updateWaiters: [CheckedContinuation<Void, Never>] = []
    private var lastScan: ContinuousClock.Instant?
    private var lastDisplayLayout: DisplayLayout?
    private var systemSleeping = false
    private var screensSleeping = false
    private var sessionResigned = false
    private var needsVisibilityRefresh = false
    private var manuallySuspended = false
    private var notificationCenterReveal: UUID?
    private var suspended: Bool { manuallySuspended || failureKey != nil }
    private var epoch = 0
    private var failureKey: String?
    private var failureDetail: String?
    private var lastDiagnostics: [String] = []
    private var reconcileTask: Task<Void, Never>?
    private var applicationRefreshTask: Task<Void, Never>?
    private var applicationsDirty = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private let log = DiagnosticLog("menu-bar")

    init(configuration: MenuBarRows, currentRow: Int = 0,
         backend: (any MenuBarVisibilityBackend)? = nil,
         inputMenu: (any SystemItemVisibilityBackend)? = nil,
         siri: (any SystemItemVisibilityBackend)? = nil,
         vpn: (any SystemItemVisibilityBackend)? = nil,
         timeMachine: (any SystemItemVisibilityBackend)? = nil,
         scan: @escaping () async -> NativeMenuBarSnapshot = { await NativeMenuBarInventory.scan() },
         available: @escaping () -> Bool = { AXIsProcessTrusted() },
         sessionState: @escaping () -> ScreenLock.State = { ScreenLock.state() },
         displayLayout: @escaping @MainActor () -> DisplayLayout? = { DisplayLayout.current() },
         observeWorkspace: Bool = true, now: @escaping () -> ContinuousClock.Instant = { .now },
         notifications: NotificationCenter = .default, workspaceNotifications: NotificationCenter? = nil,
         save: @escaping (MenuBarRows, Int) -> Void = { _, _ in }) {
        rowConfiguration = MenuBarRows(configuration.rows.map { $0.filter { !$0.hasPrefix("session:") } },
                                      names: configuration.names, visibility: configuration.visibility, ids: configuration.ids)
        self.currentRow = rowConfiguration.visibleRow(atOrAfter: currentRow)
        self.backend = backend ?? NativeMenuBarVisibility()
        systemItems = IndependentSystemItems(inputMenu: inputMenu, siri: siri, vpn: vpn, timeMachine: timeMachine)
        self.scan = scan; self.available = available; self.sessionState = sessionState
        self.observeWorkspace = observeWorkspace; self.save = save
        self.displayLayout = displayLayout
        self.now = now
        self.notifications = notifications; self.workspaceNotifications = workspaceNotifications
        systemItems.onChange = { [weak self] in self?.feed.send(()) }
    }

    func start() {
        guard !started else { return }
        started = true
        if observeWorkspace {
            lastDisplayLayout = displayLayout()
            let events: [(NotificationCenter, [Notification.Name])] = [
                (workspaceNotifications ?? NSWorkspace.shared.notificationCenter,
                 [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                  NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                  NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                  NSWorkspace.sessionDidBecomeActiveNotification,
                  NSWorkspace.sessionDidResignActiveNotification]),
                (notifications, [NSApplication.didChangeScreenParametersNotification])
            ]
            for (center, names) in events {
                for name in names {
                    let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                        MainActor.assumeIsolated {
                            if note.name == NSWorkspace.didLaunchApplicationNotification
                                || note.name == NSWorkspace.didTerminateApplicationNotification {
                                let bundle = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                                if ["com.apple.menubaragent", "com.apple.controlcenter", "com.apple.systemuiserver"].contains(bundle?.lowercased() ?? "") {
                                    self?.environmentChanged(reason: note.name)
                                } else { self?.applicationsChanged() }
                            } else { self?.environmentChanged(reason: note.name) }
                        }
                    }
                    observers.append((center, token))
                }
            }
            scheduleReconcile()
        }
    }

    /// Requests release before returning; a suspended operation cannot reapply it after stop.
    func stop() {
        started = false; epoch += 1; restoringRevision = nil
        notificationCenterReveal = nil
        systemSleeping = false; screensSleeping = false; sessionResigned = false
        reconcileTask?.cancel(); reconcileTask = nil
        applicationRefreshTask?.cancel(); applicationRefreshTask = nil; applicationsDirty = false
        observers.forEach { $0.0.removeObserver($0.1) }; observers = []
        revealAll(); known = [:]; running = []; lastScan = nil
        resumeWaiters()
    }

    /// Shutdown waits for the persistent setting after stop has invalidated in-flight work.
    func finishRestoringSystemItems() async {
        guard !started else { return }
        _ = await systemItems.restore()
    }

    func changes() -> AsyncStream<Void> { feed.stream(bufferingNewest: 1) }

    /// Native visibility is global per app; display geometry never filters these identities.
    func inventory() async -> [MenuBarItem] {
        guard started, isAvailable else {
            if started { pauseOrReleaseVisibility() }
            return []
        }
        if !updating, lastScan == nil || now() - lastScan! >= .seconds(5) {
            _ = await update(configuration: rowConfiguration, row: currentRow, persist: false)
        }
        return known.values.map { item in
            let systemHidden = item.systemIdentifier.flatMap(NativeMenuBarSystemItem.init(identifier:))
                .map { hiddenSystemItems.contains($0.rawValue) } ?? false
            let independent = IndependentSystemItems.identify(item)
            return MenuBarItem(id: item.id, title: item.title, bundleID: item.bundleID, frame: item.frame,
                        selectionKey: item.selectionKey, sourceFrame: item.sourceFrame,
                        isVisible: !hidden.contains(item.bundleID) && !systemHidden
                            && !(independent.map { systemItems.hidden.contains($0) } ?? false) && item.isVisible,
                        canMove: item.canMove && (independent.map { systemItems.available.contains($0) } ?? true),
                        systemIdentifier: item.systemIdentifier, ownerPID: item.ownerPID)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func configureRows(_ configuration: MenuBarRows, selecting row: Int?) async -> Bool {
        if let row, !configuration.rows.indices.contains(row) { return false }
        start()
        let revision = epoch
        let baseline = rowConfiguration
        let previousRow = currentRow
        guard await waitForUpdate(), revision == epoch,
              row == nil || currentRow == previousRow,
              Self.normalized(baseline) == Self.normalized(rowConfiguration) else { return false }
        let wasSuspended = suspended
        defer { if wasSuspended != suspended { feed.send(()) } }
        manuallySuspended = false
        systemItems.resume()
        let target = configuration.visibleRow(atOrAfter: row ?? min(currentRow, configuration.rows.count - 1))
        return await update(configuration: configuration, row: target, persist: true)
    }

    func switchRow(to row: Int, allowingHidden: Bool) async -> Bool {
        start()
        let revision = epoch
        guard await waitForUpdate(), revision == epoch, rowConfiguration.rows.indices.contains(row),
              allowingHidden || rowConfiguration.isVisible(row) else { return false }
        let wasSuspended = suspended
        defer { if wasSuspended != suspended { feed.send(()) } }
        manuallySuspended = false
        systemItems.resume()
        return await update(configuration: rowConfiguration, row: row, persist: true)
    }

    /// Recovery intentionally reveals every application; saved memberships are retained.
    func resetLayout() async -> Bool {
        notificationCenterReveal = nil
        epoch += 1; reconcileTask?.cancel(); reconcileTask = nil
        applicationRefreshTask?.cancel(); applicationRefreshTask = nil; applicationsDirty = false
        revealAll(); manuallySuspended = true; failureKey = nil; failureDetail = nil; lastScan = nil
        let revision = epoch
        restoringRevision = revision
        defer {
            if restoringRevision == revision { restoringRevision = nil; resumeWaiters() }
        }
        let restored = await systemItems.restore()
        guard revision == epoch else { return false }
        if started, observeWorkspace { scheduleReconcile() }
        feed.send(())
        return restored
    }

    /// Release only the assessment lease; independent system-item switches stay unchanged.
    func beginNotificationCenterReveal() async -> UUID? {
        guard started, isAvailable, !suspended, notificationCenterReveal == nil else { return nil }
        let token = UUID()
        notificationCenterReveal = token
        epoch += 1
        reconcileTask?.cancel(); reconcileTask = nil
        applicationRefreshTask?.cancel(); applicationRefreshTask = nil; applicationsDirty = false
        resetAssessment()
        return token
    }

    func ownsNotificationCenterReveal(_ token: UUID) -> Bool {
        started && isAvailable && !suspended && notificationCenterReveal == token
    }

    /// Restore the latest saved selection, not the row that was active when the date was clicked.
    func endNotificationCenterReveal(_ token: UUID) async {
        guard notificationCenterReveal == token else { return }
        notificationCenterReveal = nil
        defer { if started, observeWorkspace, reconcileTask == nil { scheduleReconcile() } }
        guard started, !suspended, await waitForUpdate() else { return }
        _ = await update(configuration: rowConfiguration, row: currentRow, persist: false)
    }

    /// System controls retain independent keys; application siblings share their bundle key.
    static func normalized(_ configuration: MenuBarRows, items: [MenuBarItem] = []) -> MenuBarRows {
        MenuBarRows(configuration.rows.map { row in
            row.flatMap { key -> [String] in
                guard !key.hasPrefix("session:") else { return [] }
                if let system = NativeMenuBarSystemItem(selectionKey: key) { return [system.selectionKey] }
                if ["com.apple.controlcenter:native", "com.apple.menubaragent:native"].contains(key.lowercased()) {
                    // Expand an old host-wide assignment only to controls actually discovered,
                    // without enrolling unseen controls from the system-identifier table.
                    let discovered = Set(items.compactMap { item -> String? in
                        guard let identifier = item.systemIdentifier,
                              let system = NativeMenuBarSystemItem(identifier: identifier) else { return nil }
                        return system.selectionKey
                    }).sorted()
                    return discovered.isEmpty ? [key] : discovered
                }
                guard let colon = key.firstIndex(of: ":") else { return [key] }
                let bundle = String(key[..<colon])
                let host = bundle.lowercased()
                if host == "com.apple.systemuiserver", [host + ":native", host + ":single"].contains(key.lowercased()) {
                    // The old single-item Siri reference must not enroll later VPN/anonymous extras.
                    let siri = items.filter { $0.bundleID.lowercased() == host
                        && $0.title.caseInsensitiveCompare("Siri") == .orderedSame
                        && !$0.selectionKey.hasPrefix("session:") }
                    return siri.count == 1 ? [siri[0].selectionKey] : [key]
                }
                if host == "com.apple.textinputmenuagent", key.lowercased() == host + ":native" {
                    let inputs = items.filter { $0.bundleID.lowercased() == host && !$0.selectionKey.hasPrefix("session:") }
                    return inputs.count == 1 ? [inputs[0].selectionKey] : [key]
                }
                // Unsupported system items keep independent references, never a shared host key.
                if NativeMenuBarInventory.isSystemHost(bundle) { return [key] }
                return bundle.isEmpty ? [] : [bundle + ":native"]
            }
        }, names: configuration.names, visibility: configuration.visibility, ids: configuration.ids)
    }

    /// System capacity/folding can omit these known items without ending their owner's lifetime.
    private static func retainsDiscoveryAcrossEmptyReads(_ item: MenuBarItem) -> Bool {
        !item.selectionKey.hasPrefix("session:")
            && (item.systemIdentifier != nil || NativeMenuBarInventory.isSystemHost(item.bundleID)
                || item.bundleID.lowercased() == "com.apple.weather.menu")
    }

    /// AX may briefly stop answering while an existing icon updates. A confirmed hidden
    /// identity remains hidden; an unreadable new target still cannot authorize hiding.
    private func retainsHiddenIdentity(_ item: MenuBarItem) -> Bool {
        guard running.contains(item.bundleID) else { return false }
        if let kind = IndependentSystemItems.identify(item) { return systemItems.hidden.contains(kind) }
        if let system = item.systemIdentifier.flatMap(NativeMenuBarSystemItem.init(identifier:)) {
            return hiddenSystemItems.contains(system.rawValue)
        }
        return hidden.contains(item.bundleID)
    }

    private func update(configuration: MenuBarRows, row: Int, persist: Bool) async -> Bool {
        guard started, isAvailable, !updating, restoringRevision == nil, !Task.isCancelled else { return false }
        updating = true
        defer { updating = false; resumeWaiters() }
        let revision = epoch
        let manualPauseAtEntry = manuallySuspended
        if await updateOnce(configuration: configuration, row: row, persist: persist) { return true }
        // A failed attempt has already revealed everything. Retry once immediately while
        // retaining serialization; persistent failures wait for normal maintenance.
        guard started, revision == epoch, restoringRevision == nil,
              !Task.isCancelled, isAvailable, failureKey != nil,
              manuallySuspended == manualPauseAtEntry else { return false }
        lastScan = nil
        log.note("Retrying native menu bar discovery and visibility after recovery")
        return await updateOnce(configuration: configuration, row: row, persist: persist)
    }

    private func updateOnce(configuration: MenuBarRows, row: Int, persist: Bool) async -> Bool {
        let revision = epoch
        let snapshot = await scan()
        guard started, revision == epoch, !Task.isCancelled, isAvailable else {
            if revision == epoch { pauseOrReleaseVisibility() }
            return false
        }
        lastScan = now()
        let previous = known
        // Discovery is not a current visibility list: folding can omit system items from AX.
        running = snapshot.runningBundleIdentifiers
        // Owner-less entries use bundle-level discovery; native reads carry physical owners.
        let refreshed = Set(snapshot.items.map(\.bundleID))
            .union(snapshot.fullyReadBundleIdentifiers.subtracting(hidden))
            .subtracting(snapshot.unreadableBundleIdentifiers)
            .subtracting(snapshot.unregisteredBundleIdentifiers)
        let nonemptyOwners = Set(snapshot.items.compactMap(\.inventoryOwner))
        if snapshot.failureReason == nil {
            let rediscovered = Set(snapshot.items.filter {
                Self.retainsDiscoveryAcrossEmptyReads($0)
                    && ($0.inventoryOwner.map { snapshot.fullyReadOwners.contains($0) } ?? true)
            }.map(\.selectionKey))
            let inputMenuRediscovered = snapshot.items.contains {
                $0.bundleID.lowercased() == "com.apple.textinputmenuagent"
            }
            let siriRediscovered = snapshot.items.contains {
                SiriMenuBarItem.matches(owner: $0.bundleID, title: $0.title)
            }
            known = known.filter { _, item in
                guard running.contains(item.bundleID),
                      item.inventoryOwner.map({ snapshot.runningOwners.contains($0) }) ?? true else { return false }
                // Revoke stale single-menu capability when new input identities are ambiguous,
                // and remove those stale identities when one canonical menu is read again.
                if inputMenuRediscovered && item.bundleID.lowercased() == "com.apple.textinputmenuagent" { return false }
                if siriRediscovered && SiriMenuBarItem.identifies(item) { return false }
                let concealedSystem = item.systemIdentifier.flatMap(NativeMenuBarSystemItem.init(identifier:))
                    .map { hiddenSystemItems.contains($0.rawValue) } ?? false
                // One owner's nonempty result cannot retire a hidden sibling owner's cache.
                let replaced = item.inventoryOwner.map {
                    snapshot.fullyReadOwners.contains($0)
                        && (nonemptyOwners.contains($0) || !hidden.contains(item.bundleID))
                } ?? refreshed.contains(item.bundleID)
                // Replace the prior AX generation when a stable item reappears.
                return !rediscovered.contains(item.selectionKey)
                    && (!replaced || concealedSystem || Self.retainsDiscoveryAcrossEmptyReads(item))
            }
        }
        // Keep the last owner collection when a partial traversal cannot match AX generations.
        // A first partial read can seed discovery, but cannot accumulate later partial copies.
        let retainedOwners = Set(known.values.compactMap(\.inventoryOwner))
        for item in snapshot.items {
            if let owner = item.inventoryOwner, retainedOwners.contains(owner),
               !snapshot.fullyReadOwners.contains(owner) { continue }
            known[item.id] = item
        }
        // Switching rows moves and hides originals without changing the editor's icon list.
        let independentAvailable = systemItems.available
        let capabilityChanged = availableSystemItems != independentAvailable
        if previous.count != known.count || capabilityChanged || known.contains(where: { id, item in
            guard let old = previous[id] else { return true }
            return old.title != item.title || old.bundleID != item.bundleID || old.selectionKey != item.selectionKey
                || old.canMove != item.canMove || old.systemIdentifier != item.systemIdentifier
        }) { inventoryGeneration += 1 }
        availableSystemItems = independentAvailable
        if previous != known || capabilityChanged { feed.send(()) }
        if lastDiagnostics != snapshot.diagnostics {
            lastDiagnostics = snapshot.diagnostics
            for diagnostic in lastDiagnostics { log.note("Native menu bar discovery: \(diagnostic)") }
            feed.send(())
        }
        let next = Self.normalized(configuration, items: Array(known.values))
        let selected = next.selectedKeys
        let shown = Set(next.rows[row])
        // Failures may recover automatically. An explicit Show all must remain paused.
        let candidates = manuallySuspended ? [] : known.values.filter {
            $0.canMove && selected.contains($0.selectionKey) && !shown.contains($0.selectionKey)
        }
        let confirmedExtras = Set(snapshot.items.filter { NativeMenuExtra.identify($0) != nil }.map(\.selectionKey))
        let concealed = candidates.filter {
            // Native menu-extra identity is independently verified; retain dev's unregistered-owner gate.
            !snapshot.unregisteredBundleIdentifiers.contains($0.bundleID)
                && (!snapshot.unreadableBundleIdentifiers.contains($0.bundleID) || retainsHiddenIdentity($0)
                    || confirmedExtras.contains($0.selectionKey))
        }
        let hiding: Set<String> = notificationCenterReveal != nil ? [] : Set(concealed.filter {
            $0.systemIdentifier == nil && !NativeMenuBarInventory.isSystemHost($0.bundleID)
        }.map(\.bundleID))
        let hidingSystemItems: Set<Int> = notificationCenterReveal != nil ? [] : Set(concealed.compactMap {
            $0.systemIdentifier.flatMap(NativeMenuBarSystemItem.init(identifier:))?.rawValue
        })
        let hideIndependent = Set(concealed.compactMap(IndependentSystemItems.identify))
        let needsRestriction = !hiding.isEmpty || !hidingSystemItems.isEmpty
        // Only an observed item with no bundle identity cannot be exempted from the allowlist.
        let needsAssessment = notificationCenterReveal == nil && candidates.contains {
            !NativeMenuBarInventory.isSystemHost($0.bundleID)
                || $0.systemIdentifier.flatMap(NativeMenuBarSystemItem.init(identifier:)) != nil
        }
        if needsAssessment, snapshot.hasUnidentifiedItems {
            return fail("menuBar.native.unidentified")
        }
        if let reason = snapshot.failureReason {
            log.problem("Native menu bar inventory failed: \(reason)")
            return fail("menuBar.native.incomplete", detail: reason)
        }
        var allowed = running.subtracting(hiding)
        allowed.insert(MenuBarItem.managerBundleID)
        if let own = Bundle.main.bundleIdentifier { allowed.insert(own) }
        let allowedSystemItems = NativeMenuBarSystemItem.allowedByDefault.subtracting(hidingSystemItems)
        // Independent switches hide before the incoming row is admitted, and restore
        // after the outgoing assessment items are hidden. They do not restrict their host.
        if !(await applySystemItems(hideIndependent, hiding: true, revision: revision)) { return false }
        if !needsRestriction {
            resetAssessment()
        } else if needsVisibilityRefresh || appliedAllowlist != allowed || appliedSystemAllowlist != allowedSystemItems {
            guard await backend.apply(allowedBundleIdentifiers: allowed, allowedSystemItems: allowedSystemItems) else {
                guard revision == epoch, started else { return false }
                log.problem("Native visibility failed: \(backend.failureReason ?? "unknown")")
                return fail("menuBar.native.failed", detail: backend.failureReason)
            }
            guard started, revision == epoch, !Task.isCancelled, isAvailable else {
                // reset/stop already invalidates the backend; release a cancellation after success too.
                if revision == epoch { pauseOrReleaseVisibility() }
                return false
            }
            appliedAllowlist = allowed
            appliedSystemAllowlist = allowedSystemItems
            needsVisibilityRefresh = false
        }
        if !(await applySystemItems(hideIndependent, hiding: false, revision: revision)) { return false }
        hidden = hiding
        hiddenSystemItems = hidingSystemItems
        let recovered = failureKey != nil
        failureKey = nil
        failureDetail = nil
        let changed = rowConfiguration != next || currentRow != row
        rowConfiguration = next; currentRow = row
        if persist || changed { save(next, row) }
        if changed || recovered { feed.send(()) }
        return true
    }

    /// Independent failures remain diagnostic; cancelled/stale work cannot commit a row.
    private func applySystemItems(_ desired: Set<IndependentSystemItems.Kind>, hiding: Bool, revision: Int) async -> Bool {
        let valid = await systemItems.apply(desired, hiding: hiding)
        guard started, revision == epoch, !Task.isCancelled, isAvailable else {
            if revision == epoch { pauseOrReleaseVisibility() }
            return false
        }
        return valid
    }

    private func fail(_ key: String, detail: String? = nil) -> Bool {
        log.problem("Native menu bar recovery: \(key)")
        revealAll()
        failureDetail = detail
        if failureKey != key { failureKey = key; feed.send(()) }
        return false
    }

    private func resetAssessment() {
        backend.reset(); appliedAllowlist = nil; appliedSystemAllowlist = nil
        hidden = []; hiddenSystemItems = []; needsVisibilityRefresh = false
    }

    private func revealAll() {
        resetAssessment()
        systemItems.reset()
    }

    private var canRetainVisibility: Bool {
        available() && backend.isAvailable && !sessionResigned && sessionState() != .unavailable
    }

    /// Sleep and a locked console pause discovery, not ownership of a valid restriction.
    /// Permission loss, cancellation and leaving the console still release everything.
    private func pauseOrReleaseVisibility() {
        if !Task.isCancelled, canRetainVisibility {
            lastScan = nil; needsVisibilityRefresh = true
        } else { revealAll() }
    }

    /// Regular inventory reads can use cached items during recovery. Diagnostics needs a settled result.
    func waitForPendingInventory() async {
        while (updating || restoringRevision != nil), started, !Task.isCancelled {
            await withCheckedContinuation { updateWaiters.append($0) }
        }
    }

    /// User actions wait for background discovery instead of failing because a scan is in flight.
    private func waitForUpdate() async -> Bool {
        await waitForPendingInventory()
        if !isAvailable { pauseOrReleaseVisibility() }
        return started && isAvailable && !Task.isCancelled
    }

    private func resumeWaiters() {
        let waiting = updateWaiters
        updateWaiters = []
        for waiter in waiting { waiter.resume() }
    }

    /// Coalesce ordinary app events without releasing the active restriction or cancelling
    /// an activation. Events during a scan/apply require one more scan of the new app set.
    private func applicationsChanged() {
        guard started else { return }
        applicationsDirty = true
        guard applicationRefreshTask == nil else { return }
        let revision = epoch
        applicationRefreshTask = Task { [weak self] in
            guard let self else { return }
            defer { if revision == epoch { applicationRefreshTask = nil } }
            while started, revision == epoch, applicationsDirty, !Task.isCancelled {
                let ready = await waitForUpdate()
                guard ready, started, revision == epoch, !Task.isCancelled else { return }
                applicationsDirty = false
                _ = await update(configuration: rowConfiguration, row: currentRow, persist: false)
            }
        }
    }

    /// Wake can change display geometry several times. Restrictions are global per identity,
    /// so retain them while rescanning; only lost ownership or a renderer restart resets here.
    private func environmentChanged(reason: Notification.Name) {
        guard started else { return }
        switch reason {
        case NSWorkspace.willSleepNotification: systemSleeping = true
        case NSWorkspace.didWakeNotification: systemSleeping = false
        case NSWorkspace.screensDidSleepNotification: screensSleeping = true
        case NSWorkspace.screensDidWakeNotification: screensSleeping = false
        case NSWorkspace.sessionDidResignActiveNotification: sessionResigned = true
        case NSWorkspace.sessionDidBecomeActiveNotification: sessionResigned = false
        default: break
        }
        let layout = displayLayout()
        let sameLayout = layout != nil && layout == lastDisplayLayout
        if reason == NSApplication.didChangeScreenParametersNotification,
           sameLayout, canRetainVisibility { return }
        let refreshesVisibility = [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
            NSApplication.didChangeScreenParametersNotification].contains(reason)
        lastDisplayLayout = layout
        epoch += 1; lastScan = nil
        if refreshesVisibility, canRetainVisibility {
            log.note("Native menu bar environment refresh preserving visibility: \(reason.rawValue)")
            needsVisibilityRefresh = true
            // Let an in-flight activation finish: cancellation would release its active
            // lease. Its old epoch cannot commit, and the next update waits for it.
        } else {
            log.note("Native menu bar environment reset: \(reason.rawValue); available=\(available()), backend=\(backend.isAvailable), session=\(sessionState()), resigned=\(sessionResigned)")
            reconcileTask?.cancel(); applicationRefreshTask?.cancel(); revealAll()
        }
        applicationRefreshTask = nil; applicationsDirty = false
        scheduleReconcile()
    }

    private func scheduleReconcile() {
        let revision = epoch
        reconcileTask = Task { [weak self] in
            while let self, started, revision == epoch, !Task.isCancelled {
                if !isAvailable { pauseOrReleaseVisibility() }
                else {
                    let ready = await waitForUpdate()
                    guard started, revision == epoch, !Task.isCancelled else { return }
                    if ready, lastScan == nil || now() - lastScan! >= .seconds(5) {
                        _ = await update(configuration: rowConfiguration, row: currentRow, persist: false)
                    }
                }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }
}
