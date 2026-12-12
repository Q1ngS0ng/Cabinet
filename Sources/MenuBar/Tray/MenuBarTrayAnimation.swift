import AppKit
import QuartzCore

/// Times tray transitions. Each display frame moves the progress, asks `MenuBarTrayGenie` for the
/// outline and lets `MenuBarTrayGenieOverlay` draw it; the live panel appears under the overlay once
/// the shape has settled. A reversal in either direction continues from the current shape.
@MainActor final class MenuBarTrayAnimation: NSObject {
    enum Effect: String, CaseIterable { case genie, none }
    enum Transition { case opening, closing }
    nonisolated static let defaultDuration = 0.45
    nonisolated static let durationRange = 0.2...1.2

    private let overlay = MenuBarTrayGenieOverlay()
    private weak var livePanel: NSWindow?
    private var link: CADisplayLink?
    private var motion: Motion?

    private struct Motion {
        let transition: Transition
        let started: CFTimeInterval
        let from: Double
        let duration: TimeInterval
        /// Tray frame and source point in overlay coordinates.
        let target: CGRect
        let source: CGPoint
        var progress: Double
    }

    /// Call before ordering the live panel in or out. `source` is where the shape starts, in screen coordinates.
    func run(_ transition: Transition, view: NSView, source: CGPoint, effect: Effect, duration: TimeInterval) {
        let current = motion?.progress
        guard effect == .genie, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let window = view.window, view.bounds.width > 0, view.bounds.height > 0 else { return finish() }
        let tray = window.convertToScreen(view.convert(view.bounds, to: nil))
        // Closing straight after opening reuses the same strips; anything else gets a fresh snapshot.
        if !(transition == .closing && motion?.transition == .opening && overlay.hasSnapshot) {
            guard let image = MenuBarTrayGenieOverlay.snapshot(of: view) else { return finish() }
            overlay.load(image, tray: tray, source: source, over: window)
        }
        livePanel = window
        // Closing a settled tray skips the handover span, which only matters while opening.
        let start = transition == .opening ? (current ?? 0) : min(current ?? 1, MenuBarTrayGenie.settle)
        motion = Motion(transition: transition, started: CACurrentMediaTime(), from: start,
                        duration: min(max(duration, Self.durationRange.lowerBound), Self.durationRange.upperBound),
                        target: overlay.local(tray), source: overlay.local(source), progress: start)
        draw(start)
        overlay.orderFront(nil)
        if link == nil, let content = overlay.contentView {
            let link = content.displayLink(target: self, selector: #selector(step))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    /// Cancels either transition, shows the live panel and releases the snapshot.
    func finish() {
        link?.invalidate(); link = nil
        motion = nil
        livePanel?.alphaValue = 1
        overlay.clear()
    }

    @objc private func step(_ link: CADisplayLink) {
        guard var motion else { return finish() }
        let elapsed = (CACurrentMediaTime() - motion.started) / motion.duration
        let opening = motion.transition == .opening
        motion.progress = opening ? min(1, motion.from + elapsed) : max(0, motion.from - elapsed)
        self.motion = motion
        if opening ? motion.progress >= 1 : motion.progress <= 0 { return finish() }
        draw(motion.progress)
    }

    private func draw(_ progress: Double) {
        guard let motion else { return }
        let edges = MenuBarTrayGenie.outline(progress: progress, target: motion.target, source: motion.source,
                                             rows: overlay.rows)
        overlay.show(edges, opacity: MenuBarTrayGenie.snapshotOpacity(at: progress))
        if motion.transition == .opening { livePanel?.alphaValue = MenuBarTrayGenie.showsPanel(at: progress) ? 1 : 0 }
    }
}
