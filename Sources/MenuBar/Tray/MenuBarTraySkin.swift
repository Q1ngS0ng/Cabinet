import AppKit

/// Fixed light and dark Liquid Glass colors for the native tray.
@MainActor struct MenuBarTrayPaint {
    nonisolated static let cornerRadius: CGFloat = 23
    let dark: Bool
    let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    var surface: NSColor { color(dark ? 0x272a30 : 0xf6f7fa) }
    var ink: NSColor { color(dark ? 0xf2f4f8 : 0x202631) }
    var secondary: NSColor { strong ? ink : color(dark ? 0xc4cbd6 : 0x515e70) }
    var accent: NSColor { color(dark ? 0xc2d0e7 : 0x2868ca) }
    var highlight: NSColor { color(dark ? 0xeef5ff : 0xb5d2ff) }
    private func color(_ rgb: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

/// The original tray’s glass and selected-row paint; decorative views never take mouse hits.
@MainActor final class MenuBarTraySkinView: NSView {
    static let shadowOutset: CGFloat = 32
    private let isRow: Bool
    private let glass = NSGlassEffectView()
    private let wash = NSView()
    private var paint: MenuBarTrayPaint?
    private var selected = false
    private var hovered = false

    init(row: Bool = false) {
        isRow = row
        super.init(frame: .zero)
        wantsLayer = true; clipsToBounds = false
        if !row {
            wash.wantsLayer = true
            glass.style = .regular; glass.cornerRadius = MenuBarTrayPaint.cornerRadius
            glass.contentView = wash; addSubview(glass)
        }
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(_ paint: MenuBarTrayPaint, selected: Bool = false, hovered: Bool = false) {
        self.paint = paint; self.selected = selected; self.hovered = hovered
        if !isRow {
            let solid = paint.opaque || paint.strong
            glass.isHidden = solid
            wash.layer?.backgroundColor = paint.surface.withAlphaComponent(paint.dark ? 0.74 : 0.68).cgColor
            layer?.backgroundColor = solid ? paint.surface.cgColor : nil
            layer?.cornerRadius = MenuBarTrayPaint.cornerRadius; layer?.cornerCurve = .continuous
            layer?.borderWidth = paint.strong ? 1.5 : 0
            layer?.borderColor = paint.ink.cgColor
        }
        needsLayout = true; needsDisplay = true
    }
    override func layout() { super.layout(); glass.frame = bounds }

    override func draw(_ dirtyRect: NSRect) {
        guard isRow, let paint else { return }
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 13, yRadius: 13)
        if selected {
            paint.accent.withAlphaComponent(paint.strong ? 0.25 : paint.dark ? 0.11 : 0.10).setFill(); shape.fill()
            if !paint.strong {
                gradient(.white.withAlphaComponent(paint.dark ? 0.12 : 0.40),
                         .white.withAlphaComponent(paint.dark ? 0.016 : 0.04), in: shape)
            }
            paint.accent.withAlphaComponent(paint.strong ? 1 : paint.dark ? 0.50 : 0.44).setStroke()
            shape.lineWidth = paint.strong ? 1.5 : 0.75; shape.stroke()
            let marker = NSBezierPath(roundedRect: CGRect(x: 0.5, y: (bounds.height - 26) / 2, width: 3, height: 26),
                                     xRadius: 1, yRadius: 1)
            if paint.strong || paint.opaque { paint.accent.setFill(); marker.fill() }
            else {
                gradient(paint.highlight.withAlphaComponent(0.82), paint.accent.withAlphaComponent(0.78), in: marker)
                NSColor.white.withAlphaComponent(0.72).setFill()
                CGRect(x: 0.5, y: (bounds.height - 26) / 2, width: 0.5, height: 26).fill()
            }
        } else if hovered {
            NSColor.white.withAlphaComponent(paint.dark ? 0.07 : 0.30).setFill(); shape.fill()
        }
    }
    private func gradient(_ top: NSColor, _ bottom: NSColor, in shape: NSBezierPath) {
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        shape.addClip()
        NSGradient(starting: top, ending: bottom)?.draw(from: CGPoint(x: 0, y: shape.bounds.minY),
            to: CGPoint(x: 0, y: shape.bounds.maxY), options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
    }
}
