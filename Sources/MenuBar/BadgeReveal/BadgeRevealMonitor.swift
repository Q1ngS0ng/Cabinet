import Foundation
import Observation

/// Samples only selected menu bar owners. Visibility and settings are grouped by app.
@MainActor @Observable
final class BadgeRevealMonitor {
    typealias Read = (Set<MenuBarBadgeTarget>) async -> [MenuBarBadgeTarget: Int]
    private let scheduler: any DeadlineScheduler
    private let resolve: @MainActor (MenuBarOwnerID) -> MenuBarBadgeTarget?
    private let read: Read
    private var states: [String: BadgeRevealState] = [:]
    @ObservationIgnored private var targets = Set<MenuBarBadgeTarget>()
    @ObservationIgnored private var sampledOwners = Set<MenuBarBadgeTarget>()
    @ObservationIgnored private var readings: [MenuBarBadgeTarget: Int] = [:]
    @ObservationIgnored private var hiddenByRow = Set<String>()
    @ObservationIgnored private var expiry: ScheduledAction?
    @ObservationIgnored private var poll: ScheduledAction?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored var canRead: () -> Bool = { false }
    @ObservationIgnored var onChange: () -> Void = {}

    var duration: BadgeRevealDuration = .untilClear {
        didSet {
            guard oldValue != duration, !states.isEmpty else { return }
            updateAlerts(from: oldValue) {
                let now = scheduler.now
                for id in states.keys { states[id]?.changeDuration(to: duration, now: now) }
            }
        }
    }

    init(scheduler: (any DeadlineScheduler)? = nil,
         resolve: @escaping @MainActor (MenuBarOwnerID) -> MenuBarBadgeTarget? = MenuBarBadgeTarget.running,
         read: Read? = nil) {
        self.scheduler = scheduler ?? SystemDeadlineScheduler()
        self.resolve = resolve
        let reader = MenuBarBadgeReader()
        self.read = read ?? { await reader.read($0) }
    }

    func state(for id: String) -> BadgeRevealState? { states[id] }

    /// Only apps hidden by the row can change its allowlist. Other selections still show their last valid counts.
    func reconcile(enabled: Set<String>, items: [MenuBarItem], hiding: Set<String>) -> Set<String> {
        guard !enabled.isEmpty, canRead() else { stop(); return [] }
        hiddenByRow = hiding
        let owners = Set(items.compactMap { enabled.contains($0.bundleID) ? $0.badgeOwner : nil })
        let next = Set(owners.compactMap(resolve))
        sampledOwners.formIntersection(next)
        setTargets(next)
        return exceptions(for: duration)
    }

    func restrict(to ids: Set<String>) {
        sampledOwners = sampledOwners.filter { ids.contains($0.bundleID) }
        setTargets(targets.filter { ids.contains($0.bundleID) })
    }

    /// Clear readings and timers, but keep sampledOwners so resuming the same
    /// process after a pause does not trigger another startup alert.
    func stop() {
        hiddenByRow.removeAll()
        setTargets([])
    }

    private func exceptions(for duration: BadgeRevealDuration) -> Set<String> {
        hiddenByRow.filter { states[$0]?.isVisible(for: duration) == true }
    }

    private func setTargets(_ next: Set<MenuBarBadgeTarget>) {
        guard next != targets else { return }
        poll?.cancel()
        poll = nil
        pending?.cancel()
        pending = nil

        // Never transfer a reading to a new process with a recycled PID.
        let retained = Set(targets.intersection(next).map(\.bundleID))
        targets = next
        states = states.filter { retained.contains($0.key) }
        for target in next where states[target.bundleID] == nil { states[target.bundleID] = BadgeRevealState() }
        record(readings.filter { next.contains($0.key) })
        scheduleExpiry()
        if !next.isEmpty { sample() }
    }

    private func sample() {
        guard canRead() else { stop(); return }
        let batch = targets
        pending = Task { [weak self, read] in
            let values = await read(batch)
            guard let self, !Task.isCancelled else { return }
            pending = nil
            guard canRead() else { stop(); return }
            poll = scheduler.schedule(at: scheduler.now + 2) { [weak self] in self?.sample() }
            // Missing owners keep their last valid count until setTargets removes them.
            let updated = readings.merging(values) { _, current in current }
            guard updated != readings else { return }
            updateAlerts(from: duration) { record(updated) }
        }
    }

    private func record(_ values: [MenuBarBadgeTarget: Int]) {
        readings = values
        // Sibling icons may show the same count. Losing one owner must not clear a live sibling.
        var counts: [String: Int] = [:]
        var startupAlerts = Set<String>()
        for (target, value) in values {
            if sampledOwners.insert(target).inserted, value > 0 {
                startupAlerts.insert(target.bundleID)
            }
            counts[target.bundleID] = max(counts[target.bundleID] ?? 0, value)
        }
        let now = scheduler.now
        for id in states.keys {
            let reading = BadgeReading(counts[id])
            let startup = startupAlerts.contains(id)
            guard startup || states[id]?.reading != reading else { continue }
            states[id]?.record(reading, startup: startup, duration: duration, now: now)
        }
    }

    private func updateAlerts(from previousDuration: BadgeRevealDuration, _ update: () -> Void) {
        let previous = exceptions(for: previousDuration)
        update()
        scheduleExpiry()
        if previous != exceptions(for: duration) { onChange() }
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        expiry = nil
        guard let first = states.values.compactMap(\.alertDeadline).min() else { return }
        expiry = scheduler.schedule(at: first) { [weak self] in
            guard let self else { return }
            updateAlerts(from: duration) {
                let now = self.scheduler.now
                for id in self.states.keys { self.states[id]?.expire(at: now) }
            }
        }
    }
}
