import AppKit

/// Horizontal icon strip; the enclosing row owns selection and styling.
@MainActor
final class MenuBarTrayView: NSView {
    static let inset: CGFloat = 8
    static let gap: CGFloat = 4
    private let scroll = NSScrollView()
    private let grid = TraySurfaceGrid()
    private var surfaces: [TraySurfaceView] = []
    var ink: NSColor = .labelColor { didSet { if ink != oldValue { surfaces.forEach { $0.ink = ink } } } }
    var onSelect: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false; scroll.hasHorizontalScroller = false
        scroll.horizontalScrollElasticity = .automatic; scroll.verticalScrollElasticity = .none
        scroll.documentView = grid; addSubview(scroll)
        setAccessibilityRole(.group); setAccessibilityLabel(L10n.text("tray.title"))
    }
    required init?(coder: NSCoder) { nil }

    /// Square slots preserve consistent spacing around app artwork.
    static func layout(for items: [MenuBarItem]) -> (frames: [CGRect], height: CGFloat) {
        guard !items.isEmpty else { return ([], 0) }
        let height: CGFloat = 32
        var x: CGFloat = 0
        let frames = items.map { _ in
            let width: CGFloat = 32
            defer { x += width + gap }
            return CGRect(x: x, y: 0, width: width, height: height)
        }
        return (frames, height)
    }

    /// Recolor only uniform black/white artwork; application colors stay intact.
    static func templateImage(_ image: CGImage, color: NSColor) -> CGImage? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self),
              let ink = color.usingColorSpace(.deviceRGB) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var white = true, black = true, visible = false
        for y in 0..<image.height {
            for x in 0..<image.width {
                let i = y * context.bytesPerRow + x * 4, alpha = data[i + 3]
                guard alpha > 0 else { continue }
                visible = true
                white = white && data[i] == alpha && data[i + 1] == alpha && data[i + 2] == alpha
                black = black && data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 0
                if !white && !black { return nil }
            }
        }
        guard visible else { return nil }
        for y in 0..<image.height {
            for x in 0..<image.width {
                let i = y * context.bytesPerRow + x * 4, alpha = CGFloat(data[i + 3])
                data[i] = UInt8((ink.redComponent * alpha).rounded())
                data[i + 1] = UInt8((ink.greenComponent * alpha).rounded())
                data[i + 2] = UInt8((ink.blueComponent * alpha).rounded())
            }
        }
        return context.makeImage()
    }

    func show(items: [MenuBarItem]) {
        defer { surfaces.forEach { $0.ink = ink } }
        if surfaces.map(\.item) == items { return }
        if surfaces.map({ $0.item.id }) == items.map(\.id) {
            for (surface, item) in zip(surfaces, items) { surface.item = item }
            needsLayout = true; return
        }
        let previous = Dictionary(uniqueKeysWithValues: surfaces.map { ($0.item.id, $0) })
        surfaces.forEach { $0.removeFromSuperview() }
        surfaces = items.map { item in
            let surface = previous[item.id] ?? TraySurfaceView(item: item)
            surface.item = item
            surface.onClick = { [weak self] in self?.onSelect?() }
            grid.addSubview(surface)
            return surface
        }
        needsLayout = true
    }
    func updateImage(_ image: CGImage?, for id: String) { surfaces.first { $0.item.id == id }?.pixels = image }
    override func layout() {
        super.layout()
        let verticalInset = min(Self.inset, max(0, (bounds.height - 32) / 2))
        scroll.frame = CGRect(x: Self.inset, y: verticalInset, width: bounds.width - 2 * Self.inset,
                              height: bounds.height - 2 * verticalInset)
        let layout = Self.layout(for: surfaces.map(\.item))
        grid.frame = CGRect(x: 0, y: 0, width: max(scroll.contentSize.width, layout.frames.last?.maxX ?? 0), height: max(scroll.contentSize.height, layout.height))
        for (surface, frame) in zip(surfaces, layout.frames) {
            surface.frame = frame.offsetBy(dx: 0, dy: (grid.bounds.height - layout.height) / 2)
        }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsLayout = true }

}

@MainActor private final class TraySurfaceGrid: NSView { override var isFlipped: Bool { true } }

@MainActor private final class TraySurfaceView: NSView {
    var item: MenuBarItem { didSet { updateDescription() } }
    var pixels: CGImage? { didSet { updateArtwork() } }
    var ink: NSColor = .labelColor { didSet { if ink != oldValue { updateArtwork() } } }
    private var artwork: CGImage?
    var onClick: (() -> Void)?
    private var tracking: NSTrackingArea?
    private var hovered = false { didSet { needsDisplay = true } }
    init(item: MenuBarItem) {
        self.item = item; super.init(frame: .zero)
        setAccessibilityRole(.button); updateDescription()
    }
    required init?(coder: NSCoder) { nil }
    private func updateDescription() {
        let help = L10n.text(!item.canMove ? "rows.settings.nativeReadOnly"
            : item.systemIdentifier != nil ? "rows.settings.nativeSystemItem" : "rows.settings.nativeLinked")
        toolTip = item.title + "\n" + help
        setAccessibilityLabel(item.title); setAccessibilityHelp(help)
    }
    private func updateArtwork() {
        artwork = pixels
        if let pixels {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                artwork = MenuBarTrayView.templateImage(pixels, color: ink) ?? pixels
            }
        }
        needsDisplay = true
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateArtwork() }
    override func draw(_ dirtyRect: NSRect) {
        if hovered || window?.firstResponder === self {
            ink.withAlphaComponent(0.07).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        guard let pixels = artwork else { return }
        let nativeSize: CGFloat = MenuBarSystemIcons.isSystemItem(item) ? 18 : 24
        let limit = CGSize(width: nativeSize, height: nativeSize)
        let scale = min(min(bounds.width, limit.width) / CGFloat(pixels.width),
                        min(bounds.height, limit.height) / CGFloat(pixels.height))
        guard scale.isFinite, scale > 0 else { return }
        let size = CGSize(width: CGFloat(pixels.width) * scale, height: CGFloat(pixels.height) * scale)
        NSImage(cgImage: pixels, size: size).draw(in: CGRect(x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2, width: size.width, height: size.height),
            from: .zero, operation: .sourceOver, fraction: !item.canMove ? 0.55 : 1)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func rightMouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
}
