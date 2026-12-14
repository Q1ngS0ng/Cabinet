import AppKit
import ApplicationServices

extension MenuBarItem {
    /// Discovery and polling use the same set of app-owned menu bar items.
    var badgeOwner: MenuBarOwnerID? {
        guard canMove, !bundleID.isEmpty, !MenuBarSystemIcons.isSystemItem(self),
              let owner = inventoryOwner, owner.pid > 0 else { return nil }
        return owner
    }
}

struct MenuBarBadgeTarget: Hashable, Sendable {
    let bundleID: String
    let pid: Int32
    let launchDate: Date?

    // Resolve the actual owner, including menu bar utilities with accessory activation policies.
    static func running(_ owner: MenuBarOwnerID) -> Self? {
        guard let id = owner.bundleID, let app = NSRunningApplication(processIdentifier: owner.pid),
              !app.isTerminated, app.bundleIdentifier == id else { return nil }
        return Self(bundleID: id, pid: owner.pid, launchDate: app.launchDate)
    }
}

/// Read only the selected owner's status items. A missing title is not a zero count.
actor MenuBarBadgeReader {
    static func count(in title: String) -> Int? {
        // Some status items pad the number with spaces even when the badge is empty.
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return 0 }
        guard text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(text)
    }

    func read(_ targets: Set<MenuBarBadgeTarget>) -> [MenuBarBadgeTarget: Int] {
        var counts: [MenuBarBadgeTarget: Int] = [:]
        for target in targets {
            guard !Task.isCancelled else { break }
            let owner = MenuBarOwnerID(pid: target.pid, bundleID: target.bundleID)
            guard MenuBarBadgeTarget.running(owner) == target, let value = count(for: target.pid),
                  MenuBarBadgeTarget.running(owner) == target else { continue }
            counts[target] = value
        }
        return counts
    }

    private func count(for pid: Int32) -> Int? {
        let app = AXRead.application(pid)
        guard let bar = AXRead.element(AXRead.attribute(app, kAXExtrasMenuBarAttribute)) else { return nil }

        // Follow only menu bar groups. Never descend into a status item's menu.
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(400))
        var remaining = 128
        var groups = [bar]
        var highest: Int?
        while let group = groups.popLast() {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return nil }
            AXUIElementSetMessagingTimeout(group, AXRead.timeout)
            guard let children = AXRead.children(group, limit: remaining) else { return nil }
            remaining -= children.count
            for item in children {
                guard !Task.isCancelled, ContinuousClock.now < deadline else { return nil }
                var owner: pid_t = 0
                AXUIElementSetMessagingTimeout(item, AXRead.timeout)
                guard AXUIElementGetPid(item, &owner) == .success else { return nil }
                guard owner == pid else { continue }
                guard let role = AXRead.string(AXRead.attribute(item, kAXRoleAttribute)) else { return nil }
                switch role {
                case kAXGroupRole:
                    groups.append(item)
                case kAXMenuBarItemRole:
                    // A failed read could hide a larger count than the other items reported.
                    switch AXRead.value(item, kAXTitleAttribute) {
                    case .failure(.unsupported): continue
                    case .failure: return nil
                    case .success(let raw):
                        guard let title = AXRead.string(raw), let count = Self.count(in: title) else { continue }
                        highest = max(highest ?? 0, count)
                    }
                default:
                    continue
                }
            }
        }
        return highest
    }
}
