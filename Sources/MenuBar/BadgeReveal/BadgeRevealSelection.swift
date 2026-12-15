import Foundation

/// The list and the monitor share one selection. Narrowing its scope forgets excluded apps.
struct BadgeRevealSelection {
    enum Scope: String {
        case stable, all

        // Apps whose menu bar counts have been verified through an unread / read cycle.
        private static let verified: Set<String> = ["com.tencent.xinWeChat", "com.tencent.qq", "com.netease.macmail"]

        func includes(_ id: String) -> Bool { self == .all || Self.verified.contains(id) }
    }

    var isEnabled = false
    var monitoredApps: Set<String> { isEnabled ? enabled : [] }

    var scope: Scope {
        didSet { enabled = enabled.filter(scope.includes) }
    }
    private(set) var enabled: Set<String>

    init(scope: Scope = .stable, enabled: Set<String> = []) {
        self.scope = scope
        self.enabled = enabled.filter(scope.includes)
    }

    subscript(id: String) -> Bool {
        get { enabled.contains(id) }
        set {
            if newValue && scope.includes(id) { enabled.insert(id) }
            else { enabled.remove(id) }
        }
    }

    init(defaults: UserDefaults) {
        let scope = Scope(rawValue: defaults.string(forKey: "badgeRevealScopeBeta") ?? "") ?? .stable
        let saved = Set(defaults.stringArray(forKey: "badgeRevealAppsBeta") ?? [])
        self.init(scope: scope, enabled: saved)
        // Before the master switch, selecting any eligible app enabled monitoring.
        isEnabled = defaults.object(forKey: "badgeRevealEnabledBeta") as? Bool ?? !enabled.isEmpty
        // Older builds saved only app IDs. Discard out-of-scope choices before the first scan.
        if enabled != saved { save(to: defaults) }
    }

    func save(to defaults: UserDefaults) {
        defaults.set(isEnabled, forKey: "badgeRevealEnabledBeta")
        defaults.set(enabled.sorted(), forKey: "badgeRevealAppsBeta")
        defaults.set(scope.rawValue, forKey: "badgeRevealScopeBeta")
    }
}
