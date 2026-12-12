import AppKit
import QuartzCore

/// Native row layout for macOS 27 artwork and the fixed glass appearance.
@MainActor final class MenuBarRowsView: NSView {
    static let rowHeight: CGFloat = 72
    static let headerHeight: CGFloat = 50
    static let chromeHeight: CGFloat = 94
    static let size = CGSize(width: 348, height: chromeHeight + 3 * rowHeight)
    var preferredSize: CGSize {
        CGSize(width: 348, height: Self.chromeHeight + CGFloat(min(6, choices.count)) * Self.rowHeight + messageHeight)
    }
    private var messageHeight: CGFloat { footer.isHidden ? 0 : 40 }
    private let background = MenuBarTraySkinView()
    private let mark = NSImageView(image: MenuBarIconStyle.drawers.image)
    private let settings = NSButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil) ?? NSImage(),
                                    target: nil, action: nil)
    private let quit = NSButton(image: NSImage(systemSymbolName: "power", accessibilityDescription: nil) ?? NSImage(),
                                target: nil, action: nil)
    private let scroll = NSScrollView()
    private let rows = FlippedRowsView()
    private let selectionBackground = MenuBarTraySkinView(row: true)
    private static let selectionAnimation = "rowSelection"
    private let title = NSTextField(labelWithString: L10n.text("tray.rows.title"))
    private let hint = NSTextField(labelWithString: L10n.text("tray.rows.choose"))
    private let footer = NSTextField(wrappingLabelWithString: "")
    private let reset = NSButton(image: NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: nil) ?? NSImage(),
                                 target: nil, action: nil)
    private var choices: [MenuBarRowChoice] = []
    private var rowIndices: [Int] = []
    var onSelectRow: ((Int) -> Void)?
    var onCycleRow: ((Int) -> Void)?
    var onDismiss: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onResize: (() -> Void)?
    var onReset: (() -> Void)?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = false
        addSubview(background)
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        mark.contentTintColor = .labelColor
        hint.font = .systemFont(ofSize: 10); hint.textColor = .secondaryLabelColor
        hint.alignment = .right; hint.stringValue = "1–9 · Tab/⇧Tab · Esc"
        hint.toolTip = L10n.text("tray.rows.choose")
        footer.font = .systemFont(ofSize: 10); footer.textColor = .secondaryLabelColor; footer.isHidden = true
        reset.isBordered = false; reset.contentTintColor = .secondaryLabelColor
        reset.font = .systemFont(ofSize: 10); reset.imagePosition = .imageLeading
        reset.imageHugsTitle = true; reset.alignment = .left
        reset.image = reset.image?.withSymbolConfiguration(.init(pointSize: 10, weight: .regular))
        reset.target = self; reset.action = #selector(resetPressed)
        settings.isBordered = false; settings.contentTintColor = .secondaryLabelColor
        settings.toolTip = L10n.text("app.settings"); settings.setAccessibilityLabel(settings.toolTip)
        settings.target = self; settings.action = #selector(settingsPressed)
        quit.isBordered = false; quit.target = self; quit.action = #selector(quitPressed)
        [mark, title, hint, footer, reset, settings, quit].forEach(addSubview)
        updateMaterial()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(accessibilityChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = false; scroll.borderType = .noBorder
        rows.autoresizingMask = [.width]
        selectionBackground.isHidden = true
        rows.addSubview(selectionBackground)
        scroll.documentView = rows; addSubview(scroll)
        setAccessibilityRole(.group); setAccessibilityLabel(L10n.text("tray.rows.title"))
    }
    required init?(coder: NSCoder) { nil }
    func show(items: [MenuBarItem], configuration: MenuBarRows, current: Int, message: String? = nil) {
        setAccessibilityLabel(L10n.text("tray.rows.title"))
        if rowIndices != configuration.visibleRows {
            finishSelectionAnimation()
            selectionBackground.isHidden = true
            choices.forEach { $0.removeFromSuperview() }
            rowIndices = configuration.visibleRows
            choices = rowIndices.map { row in
                let choice = MenuBarRowChoice(row: row)
                choice.autoresizingMask = [.width]
                choice.onPress = { [weak self] in self?.onSelectRow?(row) }
                choice.strip.onSelect = { [weak self] in self?.onSelectRow?(row) }
                rows.addSubview(choice)
                return choice
            }
        }

        for (index, choice) in choices.enumerated() {
            let row = rowIndices[index]
            let group = configuration.rows[row].flatMap { key in items.filter { $0.selectionKey == key } }
            choice.strip.show(items: group)
            choice.empty.isHidden = !group.isEmpty
            choice.empty.stringValue = L10n.text(configuration.rows[row].isEmpty
                ? "tray.rows.nativeEmpty" : "tray.rows.offline")
            choice.name.stringValue = configuration.names[row]
            choice.name.isHidden = configuration.names[row].isEmpty
            choice.needsLayout = true
            choice.setAccessibilityLabel(configuration.title(for: row))
            choice.selected = row == current
        }
        reset.toolTip = L10n.text("rows.settings.nativeResetHelp")
        reset.setAccessibilityLabel(reset.toolTip)
        reset.title = L10n.text("tray.rows.showAll")
        let numberedRows = rowIndices.filter { $0 < 9 }.map { $0 + 1 }
        let numbers = numberedRows.count > 1 && numberedRows == Array(1..<(numberedRows.count + 1))
            ? "1–\(numberedRows.count)" : numberedRows.map(String.init).joined(separator: ",")
        hint.stringValue = (numbers.isEmpty ? "" : numbers + " · ") + "Tab/⇧Tab · Esc"
        hint.toolTip = L10n.text("tray.rows.choose")
        updateMaterial()
        title.stringValue = AppIdentity.displayName
        quit.toolTip = L10n.text("app.quit"); quit.setAccessibilityLabel(quit.toolTip)
        settings.toolTip = L10n.text("app.settings"); settings.setAccessibilityLabel(settings.toolTip)
        showMessage(message ?? "")
    }
    func revealSelection() {
        if let choice = choices.first(where: \.selected) { choice.scrollToVisible(choice.bounds) }
    }
    func finishSelectionAnimation() {
        selectionBackground.layer?.removeAnimation(forKey: Self.selectionAnimation)
    }
    /// A single surface follows the latest target from its current onscreen position.
    private func positionSelection() {
        guard let choice = choices.first(where: \.selected) else {
            finishSelectionAnimation()
            selectionBackground.isHidden = true
            return
        }
        let target = choice.frame
        let animate = window?.isVisible == true && !selectionBackground.isHidden
            && selectionBackground.frame.size == target.size
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard selectionBackground.frame != target || selectionBackground.isHidden else { return }
        let layer = selectionBackground.layer
        let start = layer?.presentation()?.position ?? layer?.position
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        finishSelectionAnimation()
        selectionBackground.frame = target
        selectionBackground.isHidden = false
        if animate, let layer, let start, start != layer.position {
            let animation = CABasicAnimation(keyPath: "position")
            animation.fromValue = NSValue(point: start)
            animation.toValue = NSValue(point: layer.position)
            animation.duration = 0.16
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: Self.selectionAnimation)
        }
        CATransaction.commit()
    }
    /// Routine instructions stay in the tooltip; progress and failures get a readable status area.
    func showMessage(_ text: String) {
        let wasHidden = footer.isHidden
        footer.stringValue = text
        footer.isHidden = text.isEmpty
        toolTip = L10n.text("tray.rows.choose")
        needsLayout = true
        if wasHidden != footer.isHidden { onResize?() }
    }
    private func updateMaterial() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let paint = MenuBarTrayPaint(dark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
            background.update(paint)
            selectionBackground.update(paint, selected: true)
            title.textColor = paint.ink; mark.contentTintColor = paint.ink
            hint.textColor = paint.secondary; footer.textColor = paint.secondary
            quit.contentTintColor = paint.secondary
            settings.contentTintColor = paint.secondary; reset.contentTintColor = paint.secondary
            reset.attributedTitle = NSAttributedString(string: reset.title,
                attributes: [.foregroundColor: paint.secondary, .font: reset.font ?? NSFont.systemFont(ofSize: 10)])
            choices.forEach { $0.apply(paint) }
        }
    }
    @objc private func accessibilityChanged() {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { finishSelectionAnimation() }
        updateMaterial()
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance(); updateMaterial()
    }
    @objc private func quitPressed() { NSApp.terminate(nil) }
    @objc private func settingsPressed() { onOpenSettings?() }
    @objc private func resetPressed() { onReset?() }
    func updateImage(_ image: CGImage?, for id: String) { choices.forEach { $0.strip.updateImage(image, for: id) } }
    override func layout() {
        super.layout()
        background.frame = bounds
        mark.frame = CGRect(x: 20, y: 14, width: 22, height: 22)
        title.frame = CGRect(x: 56, y: 15, width: bounds.width - 138, height: 19)
        quit.frame = CGRect(x: bounds.width - 70, y: 13, width: 24, height: 24)
        settings.frame = CGRect(x: bounds.width - 42, y: 13, width: 24, height: 24)
        scroll.frame = CGRect(x: 14, y: Self.headerHeight, width: bounds.width - 28,
                              height: max(0, bounds.height - Self.chromeHeight - messageHeight))
        rows.frame = CGRect(x: 0, y: 0, width: scroll.contentSize.width, height: CGFloat(choices.count) * Self.rowHeight)
        for (row, choice) in choices.enumerated() {
            choice.frame = CGRect(x: 0, y: CGFloat(row) * Self.rowHeight, width: rows.bounds.width, height: Self.rowHeight - 6)
        }
        positionSelection()
        footer.frame = CGRect(x: 18, y: scroll.frame.maxY + 3, width: bounds.width - 36, height: 34)
        reset.frame = CGRect(x: 18, y: bounds.height - 35, width: 110, height: 22)
        hint.frame = CGRect(x: 140, y: bounds.height - 31, width: bounds.width - 160, height: 16)
    }
    override func cancelOperation(_ sender: Any?) { onDismiss?() }
    /// The panel routes these before AppKit can use Tab to focus a footer button.
    @discardableResult func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if event.keyCode == 53 { onDismiss?(); return true }
        if event.keyCode == 48, modifiers.subtracting(.shift).isEmpty {
            if !event.isARepeat { onCycleRow?(modifiers.contains(.shift) ? -1 : 1) }
            return true
        }
        guard modifiers.isEmpty else { return false }
        if event.keyCode == 125 || event.keyCode == 126 {
            if !event.isARepeat { onCycleRow?(event.keyCode == 125 ? 1 : -1) }
            return true
        }
        if let characters = event.charactersIgnoringModifiers, let row = Int(characters),
           (1...9).contains(row), rowIndices.contains(row - 1) {
            if !event.isARepeat { onSelectRow?(row - 1) }
            return true
        }
        return false
    }
    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }

}

@MainActor private final class MenuBarRowChoice: NSView {
    let strip = MenuBarTrayView(frame: .zero)
    let empty = NSTextField(labelWithString: L10n.text("tray.rows.empty"))
    let name = NSTextField(labelWithString: "")
    private let number: NSTextField
    private let background = MenuBarTraySkinView(row: true)
    private var paint: MenuBarTrayPaint?
    private var tracking: NSTrackingArea?
    private var hovered = false { didSet { updatePaint() } }
    var onPress: (() -> Void)?
    var selected = false {
        didSet {
            updatePaint()
            setAccessibilityValue(selected ? 1 : 0)
        }
    }
    override var isFlipped: Bool { true }
    init(row: Int) {
        number = NSTextField(labelWithString: "\(row + 1)")
        super.init(frame: .zero)
        addSubview(background)
        number.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium); number.alignment = .center
        number.textColor = .secondaryLabelColor
        empty.font = .systemFont(ofSize: 11); empty.textColor = .secondaryLabelColor
        name.font = .systemFont(ofSize: 10, weight: .medium); name.lineBreakMode = .byTruncatingTail
        [number, strip, empty, name].forEach(addSubview)
        setAccessibilityRole(.button); setAccessibilityLabel(L10n.text("tray.rows.number", String(row + 1)))
    }
    required init?(coder: NSCoder) { nil }
    func apply(_ paint: MenuBarTrayPaint) { self.paint = paint; updatePaint() }
    private func updatePaint() {
        guard let paint else { return }
        background.update(paint, hovered: hovered && !selected)
        number.textColor = selected ? paint.ink : paint.secondary
        empty.textColor = paint.ink
        name.textColor = paint.secondary
        strip.ink = paint.ink
        needsDisplay = true
    }
    override func layout() {
        super.layout()
        background.frame = bounds
        let labelY = (bounds.height - 18) / 2
        number.frame = CGRect(x: 10, y: labelY, width: 22, height: 18)
        name.frame = CGRect(x: 50, y: 3, width: max(0, bounds.width - 62), height: 16)
        strip.frame = CGRect(x: 42, y: name.isHidden ? 5 : 20, width: max(0, bounds.width - 50), height: bounds.height - (name.isHidden ? 10 : 22))
        empty.frame = CGRect(x: 50, y: labelY, width: max(0, bounds.width - 62), height: 18)
    }
    override func draw(_ dirtyRect: NSRect) {
        (paint?.ink ?? .labelColor).withAlphaComponent(0.18).setFill()
        NSRect(x: 39, y: (bounds.height - 26) / 2, width: 0.5, height: 26).fill()
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?() } }
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }
}

@MainActor private final class FlippedRowsView: NSView {
    override var isFlipped: Bool { true }
}

/// Transparent space belongs to the shadow, not the tray's layout or click target.
@MainActor final class MenuBarTrayContainerView: NSView {
    let tray: MenuBarRowsView
    static let inset = MenuBarTraySkinView.shadowOutset

    static func size(for content: CGSize) -> CGSize {
        CGSize(width: content.width + 2 * inset, height: content.height + 2 * inset)
    }

    init(tray: MenuBarRowsView) {
        self.tray = tray
        super.init(frame: CGRect(origin: .zero, size: Self.size(for: tray.preferredSize)))
        clipsToBounds = false
        tray.frame = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        addSubview(tray)
    }
    required init?(coder: NSCoder) { nil }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        tray.frame = CGRect(x: Self.inset, y: Self.inset,
                            width: max(0, bounds.width - 2 * Self.inset),
                            height: max(0, bounds.height - 2 * Self.inset))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard tray.frame.contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point)
    }
}
