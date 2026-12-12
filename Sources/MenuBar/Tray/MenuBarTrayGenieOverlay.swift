import AppKit
import QuartzCore

/// Decorative window that draws one tray snapshot as bent strips. It sits above the menu bar so the
/// shape can leave the icon itself, and never takes input, focus or accessibility attention.
@MainActor final class MenuBarTrayGenieOverlay: NSPanel {
    /// Room around the tray and source point so antialiased edges are never clipped.
    private static let margin: CGFloat = 8
    private var strips: [CALayer] = []
    var rows: Int { strips.count }
    var hasSnapshot: Bool { !strips.isEmpty }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true; hidesOnDeactivate = false
        isReleasedWhenClosed = false; animationBehavior = .none
        isExcludedFromWindowsMenu = true
        setAccessibilityElement(false)
        identifier = NSUserInterfaceItemIdentifier("Cabinet.TrayAnimation")
        let canvas = NSView()
        canvas.wantsLayer = true
        canvas.layer?.allowsGroupOpacity = false
        contentView = canvas
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Covers `tray` and `source` (screen coordinates) and splits `image` into strips sharing its contents.
    func load(_ image: CGImage, tray: CGRect, source: CGPoint, over window: NSWindow) {
        level = NSWindow.Level(max(window.level.rawValue, NSWindow.Level.statusBar.rawValue) + 1)
        collectionBehavior = window.collectionBehavior
        setFrame(tray.union(CGRect(origin: source, size: .zero)).insetBy(dx: -Self.margin, dy: -Self.margin).integral,
                 display: false)
        removeStrips()
        guard let host = contentView?.layer else { return }
        let rows = MenuBarTrayGenie.rows(forHeight: tray.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strips = (0..<rows).map { row in
            let layer = CALayer()
            layer.anchorPoint = .zero
            layer.position = .zero
            let span = (row == rows - 1 ? 1 : 1 + CGFloat(MenuBarTrayGenie.overlap)) / CGFloat(rows)
            layer.bounds = CGRect(x: 0, y: 0, width: tray.width, height: tray.height * span)
            layer.contents = image
            // Crop coordinates start at the bottom of the upright image; row 0 is the top strip.
            layer.contentsRect = CGRect(x: 0, y: 1 - CGFloat(row) / CGFloat(rows) - span, width: 1, height: span)
            layer.minificationFilter = .trilinear
            // Shared horizontal edges stay hard so neighbouring strips meet without hairline seams.
            layer.edgeAntialiasingMask = [.layerLeftEdge, .layerRightEdge]
            layer.allowsEdgeAntialiasing = true
            layer.isHidden = true
            host.addSublayer(layer)
            return layer
        }
        CATransaction.commit()
    }

    /// Converts a screen rectangle into this window's drawing coordinates.
    func local(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -frame.minX, dy: -frame.minY) }
    func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - frame.minX, y: point.y - frame.minY) }

    /// Places every strip on its quad of the outline.
    func show(_ edges: [MenuBarTrayGenie.Edge], opacity: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, quad) in zip(strips, MenuBarTrayGenie.quads(edges)) {
            let transform = MenuBarTrayGenie.transform(from: layer.bounds.size, to: quad)
            if let transform { layer.transform = transform }
            layer.isHidden = transform == nil
        }
        contentView?.layer?.opacity = Float(opacity)
        CATransaction.commit()
    }

    /// Hides the window and releases the snapshot.
    func clear() {
        removeStrips()
        orderOut(nil)
    }

    private func removeStrips() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strips.forEach { $0.removeFromSuperlayer() }
        CATransaction.commit()
        strips = []
    }

    /// The tray drawn over a solid version of its glass, which a view snapshot cannot capture.
    static func snapshot(of view: NSView) -> CGImage? {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let content = bitmap.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: bitmap.pixelsWide, height: bitmap.pixelsHigh,
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let radius = MenuBarTrayPaint.cornerRadius * CGFloat(bitmap.pixelsWide) / view.bounds.width
        let rect = CGRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
        let paint = MenuBarTrayPaint(dark: view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        // Opaque, so overlapping strips cannot darken where they meet.
        context.setFillColor(paint.surface.cgColor)
        context.fillPath()
        context.draw(content, in: rect)
        return context.makeImage()
    }
}
