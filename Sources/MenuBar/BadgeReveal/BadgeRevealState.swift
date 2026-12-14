import Foundation

enum BadgeRevealDuration: Int, CaseIterable {
    case untilClear = 0, seconds15 = 15, seconds30 = 30, seconds60 = 60
}

/// The best usable title across an app's menu bar owners.
enum BadgeReading: Equatable {
    case unavailable
    case empty
    case number(Int)

    init(_ count: Int?) {
        guard let count else { self = .unavailable; return }
        self = count == 0 ? .empty : .number(count)
    }

    var count: Int? {
        switch self {
        case .unavailable: nil
        case .empty: 0
        case .number(let value): value
        }
    }
}

/// One app's menu bar count and the deadline for a timed alert.
struct BadgeRevealState: Equatable {
    private(set) var reading: BadgeReading = .unavailable
    private(set) var hasSeenNumber = false
    private(set) var alertDeadline: TimeInterval?

    func isVisible(for duration: BadgeRevealDuration) -> Bool {
        duration == .untilClear ? (reading.count ?? 0) > 0 : alertDeadline != nil
    }

    mutating func record(_ next: BadgeReading, startup: Bool = false, duration: BadgeRevealDuration, now: TimeInterval) {
        let baseline = startup ? 0 : reading.count
        reading = next
        switch next {
        case .unavailable:
            // Break the growth baseline without cancelling an existing timer.
            return
        case .empty:
            alertDeadline = nil
        case .number(let value):
            hasSeenNumber = true
            if duration != .untilClear, let baseline, value > baseline {
                alertDeadline = now + TimeInterval(duration.rawValue)
            }
        }
    }

    mutating func changeDuration(to duration: BadgeRevealDuration, now: TimeInterval) {
        alertDeadline = duration != .untilClear && (reading.count ?? 0) > 0 ? now + TimeInterval(duration.rawValue) : nil
    }

    mutating func expire(at now: TimeInterval) {
        if let deadline = alertDeadline, deadline <= now { alertDeadline = nil }
    }
}
