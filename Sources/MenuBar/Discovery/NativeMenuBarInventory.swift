import AppKit
import ApplicationServices
import Darwin

/// A PID can be reused by another app between scans. Row membership still uses selectionKey.
struct MenuBarOwnerID: Hashable, Sendable {
    let pid: Int32
    let bundleID: String?
}

extension MenuBarItem {
    var inventoryOwner: MenuBarOwnerID? {
        ownerPID.map { MenuBarOwnerID(pid: $0, bundleID: bundleID) }
    }
}

/// App identities for the allow-list; a local read failure cannot authorize new hiding of that app.
struct NativeMenuBarSnapshot: Sendable {
    var items: [MenuBarItem]
    var runningBundleIdentifiers: Set<String>
    var hasUnidentifiedItems: Bool
    var failureReason: String? = nil
    /// Includes owners omitted from AX while hidden, so retained items can be revalidated.
    var unregisteredBundleIdentifiers: Set<String> = []
    /// Cannot authorize new hiding; an already confirmed hidden identity may be retained.
    var unreadableBundleIdentifiers: Set<String> = []
    var diagnostics: [String] = []
    /// Complete owner reads, including apps which successfully reported no status items.
    var fullyReadBundleIdentifiers: Set<String> = []
    /// Cache lifetime and replacement follow physical owners, not shared bundle identities.
    var runningOwners: Set<MenuBarOwnerID> = []
    var fullyReadOwners: Set<MenuBarOwnerID> = []
}

/// Reads original owners through AX. macOS 27 no longer gives each item its own capture window.
@MainActor
enum NativeMenuBarInventory {
    nonisolated static let inputMenuSelectionKey = InputMenuHost.selectionKey

    nonisolated static func isInputMenu(_ item: MenuBarItem) -> Bool {
        InputMenuHost.identifies(item)
    }

    struct Owner: Sendable {
        var pid: Int32
        var bundleID: String?
        var name: String
        var hasRegisteredIdentity: Bool
        var isApplication: Bool = true

        var id: MenuBarOwnerID { MenuBarOwnerID(pid: pid, bundleID: bundleID) }
    }

    struct Item: Sendable {
        var id: String
        var title: String
        var identifier: String? = nil
        var frame: CGRect
    }

    struct Reading: Sendable {
        var owner: Owner
        var items: [Item]
        var failureReason: String? = nil
        var failureIsGlobal: Bool = false
    }

    /// A target can disable AX while other apps remain readable. Only lost caller trust
    /// makes that error global; snapshot still rejects unidentified or unregistered owners.
    nonisolated static func failedReading(owner: Owner, items: [Item], message: String,
                                         error: AXFailure? = nil,
                                         accessibilityTrusted: Bool = AXIsProcessTrusted()) -> Reading {
        let detail = error.map { " (\($0))" } ?? ""
        return Reading(owner: owner, items: items,
                       failureReason: "\(owner.name) [\(owner.pid)]: \(message)\(detail)",
                       failureIsGlobal: error == .apiDisabled && !accessibilityTrusted)
    }

    /// System hosts expose proxies or built-in controls, not independently manageable apps.
    nonisolated static func isSystemHost(_ bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        if InputMenuHost.matches(id) { return true }
        return ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.menubaragent",
                "com.apple.siri", "com.apple.sirincservice",
                "com.apple.spotlight"].contains(id)
            || id.hasPrefix("com.apple.menuextra.")
    }

    private static func runningOwners(forDrag dragOwners: Set<MenuBarOwnerID>?) -> [Owner] {
        let workspace = NSWorkspace.shared
        return workspace.runningApplications.filter { app in
            guard processExists(app.processIdentifier) else { return false }
            guard let dragOwners else { return true }
            // Keep renderer and system hosts for proxy resolution and uniqueness checks.
            let bundle = app.bundleIdentifier
            return bundle == MenuBarItem.managerBundleID || bundle.map(isSystemHost) == true
                || dragOwners.contains(MenuBarOwnerID(pid: app.processIdentifier, bundleID: bundle))
        }.map { app in
            let bundle = app.bundleIdentifier
            let registered = bundle.map { workspace.urlsForApplications(withBundleIdentifier: $0) } ?? []
            return Owner(pid: app.processIdentifier, bundleID: bundle,
                         name: app.localizedName ?? bundle ?? String(app.processIdentifier),
                         hasRegisteredIdentity: registeredIdentity(running: app.bundleURL, registered: registered),
                         isApplication: app.bundleURL?.pathExtension.lowercased() == "app")
        }
    }

    /// A drag only needs fresh geometry for known status items. Never use a scoped read for visibility.
    static func scan(dragOwners: Set<MenuBarOwnerID>? = nil) async -> NativeMenuBarSnapshot {
        let owners = runningOwners(forDrag: dragOwners)
        let candidates = owners.filter(isCandidate)
        let rendererPIDs = owners.filter { $0.bundleID?.lowercased() == "com.apple.menubaragent" }.map(\.pid)
        let readings = await withTaskGroup(of: Reading.self) { group in
            var remaining = candidates.makeIterator()
            for _ in 0..<4 {
                if let owner = remaining.next() { group.addTask { read(owner, rendererPIDs: rendererPIDs) } }
            }
            var readings: [Reading] = []
            for await reading in group {
                readings.append(reading)
                if Task.isCancelled { group.cancelAll(); continue }
                if let owner = remaining.next() { group.addTask { read(owner, rendererPIDs: rendererPIDs) } }
            }
            return readings
        }
        let missing = readings.filter { $0.items.isEmpty && canUseRendererIdentity($0.owner) }.map(\.owner)
        let rendered = await withTaskGroup(of: [Int32: Item].self) { group in
            group.addTask { readAppRendererItems(owners: missing, rendererPIDs: rendererPIDs) }
            return await group.next() ?? [:]
        }
        var result = snapshot(owners: owners, readings: readings, rendered: rendered,
                              cancelled: Task.isCancelled, isRunning: processExists)
        // Menu-extra queries return no frames. Leave their IPC gate free for the visibility service.
        let systemHosts = owners.filter { $0.bundleID?.lowercased() == "com.apple.systemuiserver" && processExists($0.pid) }
        if dragOwners == nil, systemHosts.count == 1, !Task.isCancelled {
            // A hung SystemUIServer must not stall discovery; unread extras stay out of this scan.
            let extras = await NativeMenuExtraInventory.read(timeout: .seconds(1))
            if extras == nil, !Task.isCancelled {
                result.diagnostics.append("SystemUIServer menu extras did not answer in time.")
            }
            if let extras, !Task.isCancelled, processExists(systemHosts[0].pid) {
                result = NativeMenuExtraInventory.include(in: result, host: systemHosts[0], readings: extras)
            }
        }
        if !currentProcessIsRegistered(owners: owners, pid: ProcessInfo.processInfo.processIdentifier,
                                       bundleID: Bundle.main.bundleIdentifier) {
            result.failureReason = result.failureReason ?? "Cabinet must run from its registered application location."
        }
        return result
    }

    /// Launch Services can retain exited helpers after an app update, even with
    /// isTerminated == false. Only ESRCH proves absence; permission errors do not.
    nonisolated static func processExists(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno != ESRCH
    }

    /// A bundle name alone is insufficient: unregistered helpers and build-folder copies can be hidden anyway.
    nonisolated static func registeredIdentity(running: URL?, registered: URL?) -> Bool {
        guard let running, let registered,
              running.pathExtension.lowercased() == "app", registered.pathExtension.lowercased() == "app" else { return false }
        return running.resolvingSymlinksInPath().standardizedFileURL
            == registered.resolvingSymlinksInPath().standardizedFileURL
    }

    nonisolated static func registeredIdentity(running: URL?, registered: [URL]) -> Bool {
        registered.contains { registeredIdentity(running: running, registered: $0) }
    }

    /// The recovery controls must belong to a registered app; adding their bundle to the list is not enough.
    nonisolated static func currentProcessIsRegistered(owners: [Owner], pid: Int32, bundleID: String?) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return owners.contains { $0.pid == pid && $0.bundleID == bundleID && $0.hasRegisteredIdentity }
    }

    /// Services such as universalaccessd are not applications exposing status-item trees.
    nonisolated static func isCandidate(_ owner: Owner) -> Bool {
        if owner.bundleID == MenuBarItem.managerBundleID { return false }
        return owner.isApplication || owner.bundleID.map(isSystemHost) == true
    }

    /// AX identities remain individual; a shared selection key changes an app's items together.
    nonisolated static func snapshot(owners: [Owner], readings: [Reading], rendered: [Int32: Item] = [:],
                                    cancelled: Bool = false, isRunning: (Int32) -> Bool = { _ in true }) -> NativeMenuBarSnapshot {
        // Recheck after the asynchronous AX reads: an owner may exit during discovery.
        let owners = owners.filter { isRunning($0.pid) }
        let liveOwners = Set(owners.map(\.id))
        let readings = readings.filter { liveOwners.contains($0.owner.id) }
        let bundles = Set(owners.compactMap(\.bundleID).filter { !$0.isEmpty }).union([MenuBarItem.managerBundleID])
        let unregistered = Set(owners.compactMap { owner -> String? in
            guard !owner.hasRegisteredIdentity, let bundle = owner.bundleID,
                  !bundle.isEmpty, !isSystemHost(bundle) else { return nil }
            return bundle
        })
        var items: [MenuBarItem] = []
        var unidentified = false
        var failure = cancelled ? "Menu bar inventory was cancelled." : nil
        var unreadable = Set<String>()
        var fullyRead = Set<String>()
        var fullyReadOwners = Set<MenuBarOwnerID>()
        var unreadableOwners = Set<MenuBarOwnerID>()
        var diagnostics: [String] = []
        if owners.contains(where: { $0.bundleID == MenuBarItem.managerBundleID && !$0.hasRegisteredIdentity }) {
            failure = failure ?? "Cabinet must run from its registered application location."
        }
        var completed = Set<MenuBarOwnerID>()
        let inputMenuOwners = owners.filter { InputMenuHost.matches($0.bundleID) }
        let canIdentifyInputMenu = !cancelled && inputMenuOwners.count == 1
        let canIdentifySiri = !cancelled && owners.filter {
            $0.bundleID?.lowercased() == "com.apple.systemuiserver"
        }.count == 1

        func recordFailure(_ owner: Owner, _ reason: String, global: Bool = false, identityConfirmed: Bool = false) {
            diagnostics.append(reason)
            unreadableOwners.insert(owner.id)
            if global { failure = failure ?? reason }
            else if let bundle = owner.bundleID, !bundle.isEmpty {
                if !identityConfirmed { unreadable.insert(bundle) }
            }
        }
        if inputMenuOwners.count > 1 {
            for owner in inputMenuOwners {
                recordFailure(owner, "\(owner.name): multiple input menu owners prevent a unique visibility target.")
            }
        }
        for reading in readings.sorted(by: { $0.owner.pid < $1.owner.pid }) {
            let owner = reading.owner
            completed.insert(owner.id)
            if owner.bundleID == MenuBarItem.managerBundleID { continue }
            let fallback = reading.items.isEmpty && canUseRendererIdentity(owner) ? rendered[owner.pid] : nil
            let entries = fallback.map { [$0] } ?? reading.items
            if let reason = reading.failureReason {
                recordFailure(owner, reason, global: reading.failureIsGlobal, identityConfirmed: fallback != nil)
            } else if let bundle = owner.bundleID, !bundle.isEmpty,
                      !owner.hasRegisteredIdentity && !isSystemHost(bundle) {
                diagnostics.append("\(owner.name) [\(owner.pid)]: unregistered application; its items remain unmanaged.")
            }
            if reading.failureReason == nil, let bundle = owner.bundleID, !bundle.isEmpty,
               owner.hasRegisteredIdentity || isSystemHost(bundle) {
                fullyRead.insert(bundle)
                // A renderer slot confirms the app, not its complete collection of status items.
                if fallback == nil { fullyReadOwners.insert(owner.id) }
            }
            guard !entries.isEmpty else { continue }
            guard let bundle = owner.bundleID, !bundle.isEmpty else {
                unidentified = true
                continue
            }
            guard owner.hasRegisteredIdentity || isSystemHost(bundle) else {
                // A known bundle can stay allowed without authorizing us to manage its items.
                continue
            }
            items.append(contentsOf: menuBarItems(
                from: entries, for: reading, bundle: bundle,
                canIdentifyInputMenu: canIdentifyInputMenu, canIdentifySiri: canIdentifySiri
            ))
        }
        for owner in owners where isCandidate(owner) && !completed.contains(owner.id) {
            recordFailure(owner, "\(owner.name): menu bar inventory did not finish reading this owner.")
        }
        fullyRead.subtract(unreadable)
        fullyRead.subtract(unregistered)
        fullyReadOwners.subtract(unreadableOwners)
        if failure != nil { fullyRead = []; fullyReadOwners = [] }
        return NativeMenuBarSnapshot(items: items.sorted { ($0.bundleID, $0.id) < ($1.bundleID, $1.id) },
                                     runningBundleIdentifiers: bundles,
                                     hasUnidentifiedItems: unidentified, failureReason: failure,
                                     unregisteredBundleIdentifiers: unregistered,
                                     unreadableBundleIdentifiers: unreadable, diagnostics: diagnostics,
                                     fullyReadBundleIdentifiers: fullyRead,
                                     runningOwners: liveOwners, fullyReadOwners: fullyReadOwners)
    }

    /// An item ID tracks one icon. Its selection key can group several icons in the same row.
    private nonisolated static func menuBarItems(
        from entries: [Item], for reading: Reading, bundle: String,
        canIdentifyInputMenu: Bool, canIdentifySiri: Bool
    ) -> [MenuBarItem] {
        let owner = reading.owner
        let readSucceeded = reading.failureReason == nil
        let systemHost = isSystemHost(bundle)
        let inputMenu = canIdentifyInputMenu && readSucceeded && entries.count == 1 && InputMenuHost.matches(bundle)
        let uniqueSiri = canIdentifySiri && readSucceeded && entries.filter {
            SiriMenuBarItem.matches(owner: bundle, title: $0.title)
        }.count == 1
        let identifierCounts = Dictionary(entries.compactMap(\.identifier).filter { !$0.isEmpty }
            .map { ($0, 1) }, uniquingKeysWith: +)
        let titleCounts = Dictionary(entries.map(\.title).filter { !$0.isEmpty }
            .map { ($0, 1) }, uniquingKeysWith: +)

        return entries.map { item in
            // Only a unique AX identifier can survive element recreation without merging siblings.
            let stableIdentifier = item.identifier.flatMap { readSucceeded && identifierCounts[$0] == 1 ? $0 : nil }
            let id = stableIdentifier.map { "ax:\(owner.pid):id:\($0)" } ?? item.id
            let systemItem = NativeMenuBarSystemItem.identify(owner: bundle, identifier: item.identifier)
            let siri = uniqueSiri && SiriMenuBarItem.matches(owner: bundle, title: item.title)
            let key = if inputMenu {
                inputMenuSelectionKey
            } else if siri {
                SiriMenuBarItem.selectionKey
            } else if let systemItem {
                systemItem.selectionKey
            } else if !systemHost {
                bundle + ":native"
            } else if let stableIdentifier {
                bundle + ":id:" + stableIdentifier
            } else if readSucceeded, item.title != owner.name, titleCounts[item.title] == 1 {
                bundle + ":label:" + item.title
            } else {
                // Anonymous siblings cannot safely share a persistent host-wide reference.
                "session:\(owner.pid):" + item.id
            }
            return MenuBarItem(id: id, title: item.title.isEmpty ? owner.name : item.title,
                               bundleID: bundle, frame: item.frame, selectionKey: key, isVisible: false,
                               canMove: inputMenu || siri || systemItem != nil || !systemHost,
                               systemIdentifier: systemItem?.identifier, ownerPID: owner.pid)
        }
    }

    /// A renderer slot confirms app-level ownership, never an individual system control.
    private nonisolated static func canUseRendererIdentity(_ owner: Owner) -> Bool {
        guard owner.hasRegisteredIdentity, let bundle = owner.bundleID, !bundle.isEmpty else { return false }
        return !isSystemHost(bundle) && bundle != MenuBarItem.managerBundleID
    }

    nonisolated static func appRendererItem(owner: Owner, rendererPID: Int32, childPIDs: [Int32],
                                            slotRole: String, slotFrame: CGRect, windowFrame: CGRect) -> Item? {
        guard canUseRendererIdentity(owner), owner.pid != rendererPID, !childPIDs.isEmpty,
              childPIDs.allSatisfy({ $0 == owner.pid }), slotRole == kAXGroupRole,
              isMenuBarRendererWindow(windowFrame), isMenuBarRendererWindow(slotFrame),
              slotFrame.width <= 512, windowFrame.contains(slotFrame) else { return nil }
        return Item(id: "renderer:\(owner.pid)", title: owner.name, frame: slotFrame)
    }

    /// Inspect only MenuBarAgent's direct status slots. A foreign AX reference carries
    /// its PID even if that app disables AX; never descend into the foreign app's tree.
    nonisolated static func readAppRendererItems(owners: [Owner], rendererPIDs: [Int32]) -> [Int32: Item] {
        let wanted = Dictionary(owners.filter(canUseRendererIdentity).map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        guard !wanted.isEmpty else { return [:] }
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        var found: [Int32: Item] = [:]
        for rendererPID in rendererPIDs {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return found }
            guard let windows = AXRead.attribute(AXRead.application(rendererPID), kAXWindowsAttribute) as? [AXUIElement],
                  windows.count <= 32 else { continue }
            for window in windows {
                guard !Task.isCancelled, ContinuousClock.now < deadline else { return found }
                AXUIElementSetMessagingTimeout(window, AXRead.timeout)
                var windowPID: pid_t = 0
                guard AXUIElementGetPid(window, &windowPID) == .success, windowPID == rendererPID,
                      AXRead.string(AXRead.attribute(window, kAXRoleAttribute)) == kAXWindowRole,
                      let windowFrame = try? AXRead.frame(of: window).get(), isMenuBarRendererWindow(windowFrame),
                      let slots = AXRead.children(window, limit: 256) else { continue }
                for slot in slots {
                    guard !Task.isCancelled, ContinuousClock.now < deadline else { return found }
                    AXUIElementSetMessagingTimeout(slot, AXRead.timeout)
                    var slotPID: pid_t = 0
                    guard AXUIElementGetPid(slot, &slotPID) == .success, slotPID == rendererPID,
                          AXRead.string(AXRead.attribute(slot, kAXRoleAttribute)) == kAXGroupRole,
                          let slotFrame = try? AXRead.frame(of: slot).get(),
                          let references = AXRead.children(slot, limit: 16) else { continue }
                    var pids: [Int32] = []
                    for reference in references {
                        var pid: pid_t = 0
                        guard AXUIElementGetPid(reference, &pid) == .success else { break }
                        pids.append(pid)
                    }
                    guard pids.count == references.count, let pid = pids.first, let owner = wanted[pid],
                          found[pid] == nil,
                          let item = appRendererItem(owner: owner, rendererPID: rendererPID, childPIDs: pids,
                                                     slotRole: kAXGroupRole, slotFrame: slotFrame, windowFrame: windowFrame) else { continue }
                    found[pid] = item
                }
            }
        }
        return found
    }

    /// Missing AXExtrasMenuBar means no items; timeout, invalid trees and cancellation are distinct failures.
    private nonisolated static func read(_ owner: Owner, rendererPIDs: [Int32]) -> Reading {
        let original = readOwner(owner)
        guard InputMenuHost.matches(owner.bundleID),
              original.failureReason == nil, original.items.isEmpty else { return original }
        return readInputMenuRenderer(owner, rendererPIDs: rendererPIDs)
    }

    nonisolated static func itemTitle(fallback: String, read: (String) -> String?) -> String {
        if let description = read(kAXDescriptionAttribute), !description.isEmpty { return description }
        if let title = read(kAXTitleAttribute), !title.isEmpty { return title }
        return fallback
    }

    /// Only menu-height renderer windows may supply the input menu's missing owner tree.
    nonisolated static func isMenuBarRendererWindow(_ frame: CGRect) -> Bool {
        !frame.isNull && !frame.isInfinite && frame.origin.x.isFinite && frame.origin.y.isFinite
            && frame.width.isFinite && frame.width > 0 && frame.height.isFinite && frame.height > 0 && frame.height <= 80
    }

    nonisolated static func inputMenuRendererItem(owner: Owner, pid: Int32, role: String, id: String,
                                                 title: String, identifier: String?, frame: CGRect,
                                                 windowFrame: CGRect) -> Item? {
        guard InputMenuHost.matches(owner.bundleID), pid == owner.pid,
              [kAXButtonRole, kAXMenuBarItemRole].contains(role), isMenuBarRendererWindow(windowFrame),
              isMenuBarRendererWindow(frame), windowFrame.contains(frame), frame.width <= 512 else { return nil }
        return Item(id: id, title: title.isEmpty ? owner.name : title, identifier: identifier, frame: frame)
    }

    /// Separate displays may render the same input menu. Never merge siblings in one window.
    nonisolated static func inputMenuRendererItems(owner: Owner, windows: [[Item]]) -> [Item] {
        let items = windows.flatMap { $0 }
        guard items.count > 1, windows.allSatisfy({ $0.count <= 1 }), let first = items.first else { return items }
        if let identifier = first.identifier, !identifier.isEmpty {
            return items.allSatisfy { $0.identifier == identifier } ? [first] : items
        }
        guard !first.title.isEmpty, first.title != owner.name,
              items.allSatisfy({ ($0.identifier?.isEmpty ?? true) && $0.title == first.title }) else { return items }
        return [first]
    }

    /// macOS 27 can omit AXExtrasMenuBar while its cross-process renderer button survives.
    /// Unreadable or truncated trees remain failures; they must not authorize hiding.
    private nonisolated static func readInputMenuRenderer(_ owner: Owner, rendererPIDs: [Int32]) -> Reading {
        var items: [Item] = []
        func failed(_ message: String, error: AXFailure? = nil) -> Reading {
            failedReading(owner: owner, items: items, message: message, error: error)
        }
        guard !rendererPIDs.isEmpty else { return failed("input-menu renderer unavailable") }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        var visited = Set<CFHashCode>()
        var inspectedWindows = 0
        var windowItems: [[Item]] = []
        for rendererPID in rendererPIDs {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return failed("input-menu renderer scan interrupted") }
            let windows: [AXUIElement]
            switch AXRead.value(AXRead.application(rendererPID), kAXWindowsAttribute) {
            case .failure(let error): return failed("could not read input-menu renderer windows", error: error)
            case .success(let value):
                guard let elements = value as? [AXUIElement], elements.count <= 32 else { return failed("invalid input-menu renderer windows") }
                windows = elements
            }
            for window in windows {
                guard !Task.isCancelled, ContinuousClock.now < deadline else { return failed("input-menu renderer scan interrupted") }
                AXUIElementSetMessagingTimeout(window, AXRead.timeout)
                let windowFrame: CGRect
                switch AXRead.frame(of: window) {
                case .failure(let error): return failed("could not read input-menu renderer geometry", error: error)
                case .success(let frame): windowFrame = frame
                }
                guard isMenuBarRendererWindow(windowFrame) else { continue }
                inspectedWindows += 1
                windowItems.append([])
                var stack = [(window, 0)]
                while let (node, depth) = stack.popLast() {
                    guard !Task.isCancelled, ContinuousClock.now < deadline, depth <= 6, visited.count < 512 else {
                        return failed("input-menu renderer traversal incomplete")
                    }
                    guard visited.insert(CFHash(node)).inserted else { continue }
                    AXUIElementSetMessagingTimeout(node, AXRead.timeout)
                    var pid: pid_t = 0
                    let pidResult = AXUIElementGetPid(node, &pid)
                    guard pidResult == .success else { return failed("input-menu renderer owner unavailable", error: AXFailure(pidResult)) }
                    // Other applications' menus must not broaden this fallback into a full desktop scan.
                    guard pid == rendererPID || pid == owner.pid else { continue }
                    let role: String
                    switch AXRead.value(node, kAXRoleAttribute) {
                    case .failure(let error): return failed("input-menu renderer role unavailable", error: error)
                    case .success(let value):
                        guard let text = AXRead.string(value) else { return failed("invalid input-menu renderer role") }
                        role = text
                    }
                    if pid == owner.pid, [kAXButtonRole, kAXMenuBarItemRole].contains(role) {
                        let frame: CGRect
                        switch AXRead.frame(of: node) {
                        case .failure(let error): return failed("input-menu renderer item geometry unavailable", error: error)
                        case .success(let value): frame = value
                        }
                        let identifier = AXRead.string(AXRead.attribute(node, kAXIdentifierAttribute)).flatMap { $0.isEmpty ? nil : $0 }
                        let title = itemTitle(fallback: owner.name) {
                            AXRead.string(AXRead.attribute(node, $0))
                        }
                        guard let item = inputMenuRendererItem(owner: owner, pid: pid, role: role,
                            id: "ax:\(owner.pid):\(CFHash(node))", title: title, identifier: identifier,
                            frame: frame, windowFrame: windowFrame) else { return failed("input-menu renderer item is outside its menu bar") }
                        items.append(item)
                        windowItems[windowItems.count - 1].append(item)
                        continue
                    }
                    var count: CFIndex = 0
                    let countResult = AXUIElementGetAttributeValueCount(node, kAXChildrenAttribute as CFString, &count)
                    if countResult == .attributeUnsupported || countResult == .noValue { continue }
                    guard countResult == .success, count >= 0, count <= 512 - visited.count - stack.count else {
                        return failed("could not enumerate input-menu renderer children", error: AXFailure(countResult))
                    }
                    if count > 0 {
                        var children: CFArray?
                        let copied = AXUIElementCopyAttributeValues(node, kAXChildrenAttribute as CFString, 0, count, &children)
                        guard copied == .success, let values = children as? [AXUIElement], values.count == count else {
                            return failed("could not read input-menu renderer children", error: AXFailure(copied))
                        }
                        stack.append(contentsOf: values.reversed().map { ($0, depth + 1) })
                    }
                }
            }
        }
        guard !Task.isCancelled, ContinuousClock.now < deadline else { return failed("input-menu renderer scan interrupted") }
        guard inspectedWindows > 0 else { return failed("no input-menu renderer window was readable") }
        return Reading(owner: owner, items: inputMenuRendererItems(owner: owner, windows: windowItems))
    }

    private nonisolated static func readOwner(_ owner: Owner) -> Reading {
        var items: [Item] = []
        func failed(_ message: String, error: AXFailure? = nil) -> Reading {
            failedReading(owner: owner, items: items, message: message, error: error)
        }
        guard !Task.isCancelled else { return failed("inventory cancelled") }
        let app = AXRead.application(owner.pid)
        let root: AXUIElement
        switch AXRead.value(app, "AXExtrasMenuBar") {
        case .failure(.unsupported): return Reading(owner: owner, items: [])
        case .failure(let error): return failed("could not read menu bar", error: error)
        case .success(let value):
            guard let element = AXRead.element(value) else { return failed("invalid menu bar element") }
            root = element
        }
        var stack = [(root, 0)]
        var visited = Set<CFHashCode>()
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while let (node, depth) = stack.popLast() {
            guard !Task.isCancelled, ContinuousClock.now < deadline,
                  depth <= 12, visited.count < 512, items.count < 128 else { return failed("menu bar traversal incomplete") }
            guard visited.insert(CFHash(node)).inserted else { continue }
            AXUIElementSetMessagingTimeout(node, AXRead.timeout)
            let role: String
            switch AXRead.value(node, kAXRoleAttribute) {
            case .failure(let error): return failed("could not read menu bar role", error: error)
            case .success(let value):
                guard let value = AXRead.string(value) else { return failed("invalid menu bar role") }
                role = value
            }
            if role == kAXMenuBarItemRole {
                // A hidden item may have no current geometry; its owner still needs an identity.
                let identifier = AXRead.string(AXRead.attribute(node, kAXIdentifierAttribute)).flatMap { $0.isEmpty ? nil : $0 }
                let title = itemTitle(fallback: identifier ?? owner.name) {
                    AXRead.string(AXRead.attribute(node, $0))
                }
                items.append(Item(id: "ax:\(owner.pid):\(CFHash(node))", title: title, identifier: identifier,
                                  frame: (try? AXRead.frame(of: node).get()) ?? .zero))
                continue
            }
            var count: CFIndex = 0
            let result = AXUIElementGetAttributeValueCount(node, kAXChildrenAttribute as CFString, &count)
            if result == .attributeUnsupported || result == .noValue { continue }
            guard result == .success, count >= 0, count <= 512 - visited.count - stack.count else {
                return failed("could not enumerate menu bar children", error: AXFailure(result))
            }
            if count > 0 {
                var children: CFArray?
                let copied = AXUIElementCopyAttributeValues(node, kAXChildrenAttribute as CFString, 0, count, &children)
                guard copied == .success,
                      let values = children as? [AXUIElement], values.count == count else {
                    return failed("could not read menu bar children", error: AXFailure(copied))
                }
                stack.append(contentsOf: values.reversed().map { ($0, depth + 1) })
            }
        }
        return Reading(owner: owner, items: items)
    }
}
