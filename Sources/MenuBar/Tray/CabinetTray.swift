import AppKit
import Observation

/// Hosts the native tray with window-local keyboard navigation.
@MainActor final class CabinetTray: NSObject, NSWindowDelegate {
    private let panel = CabinetTrayPanel()
    private let view = MenuBarRowsView(frame: .zero)
    private let animation = MenuBarTrayAnimation()
    private let model: CabinetModel
    private var anchor: CGRect?
    private var isCornerAnchored = false
    private var displayedRow: Int?
    /// The click outside the tray that last dismissed it by taking focus.
    private var focusLossClick: Int?
    private var observationRevision = 0
    var isVisible: Bool { panel.isVisible }

    init(model: CabinetModel, openSettings: @escaping () -> Void,
         navigate: @escaping (MenuBarRowNavigator.Action) -> Void) {
        self.model = model
        super.init()
        panel.contentView = MenuBarTrayContainerView(tray: view); panel.delegate = self
        panel.onInteraction = { [weak animation] in animation?.finish() }
        panel.onKeyDown = { [weak view] in view?.handleKey($0) ?? false }
        view.onSelectRow = { navigate(.select($0)) }
        view.onCycleRow = { navigate(.cycle($0)) }
        view.onReset = { navigate(.showAll) }
        view.onDismiss = { [weak self] in self?.dismiss() }
        view.onOpenSettings = { [weak self] in
            model.page = model.accessibilityGranted ? .menuBar : .diagnostics
            self?.dismiss(); openSettings()
        }
        view.onResize = { [weak self] in self?.position() }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(dismissImmediately), name: name, object: nil)
        }
        workspace.addObserver(self, selector: #selector(cancelAnimation),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(dismissImmediately),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func toggle(at button: NSStatusBarButton?, isClick: Bool) {
        if isVisible { dismiss(); return }
        guard let anchor = Self.anchor(for: button, isClick: isClick) else { return }
        self.anchor = anchor
        isCornerAnchored = button?.window == nil
        model.trayVisible = true; model.refreshPermission()
        update()
        animation.run(.opening, view: view, source: Self.animationSource(for: anchor), effect: model.trayAnimationEffect,
                      duration: model.trayAnimationDuration)
        panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(view)
    }

    /// Settings preview: opens a closed tray and closes an open one, each with its animation.
    func preview(at button: NSStatusBarButton?) {
        let event = NSApp.currentEvent
        // The press on Preview already took focus from the open tray, which is now playing its closing.
        if let click = focusLossClick, event?.type == .leftMouseUp, event?.eventNumber == click {
            focusLossClick = nil
            return
        }
        toggle(at: button, isClick: false)
    }

    @objc private func cancelAnimation() { animation.finish() }

    @objc func dismiss() { hide(animated: true) }
    @objc private func dismissImmediately() { hide(animated: false) }

    private func hide(animated: Bool) {
        observationRevision += 1
        model.trayVisible = false
        guard panel.isVisible else {
            if !animated { animation.finish() }
            return
        }
        view.finishSelectionAnimation()
        if animated, let anchor {
            animation.run(.closing, view: view, source: Self.animationSource(for: anchor), effect: model.trayAnimationEffect,
                          duration: model.trayAnimationDuration)
        } else { animation.finish() }
        panel.orderOut(nil)
    }

    func stop() {
        dismissImmediately()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    func windowDidResignKey(_ notification: Notification) {
        guard model.trayVisible else { return }
        let event = NSApp.currentEvent
        focusLossClick = event?.type == .leftMouseDown ? event?.eventNumber : nil
        dismiss()
    }

    private func update() {
        observationRevision += 1
        let revision = observationRevision
        withObservationTracking {
            let editor = model.editor
            let configuration = editor.baseline
            let items = configuration.selectedKeys.sorted().flatMap { editor.rowItems(for: $0) }
            _ = editor.currentRow
            _ = model.language
            let current = model.navigator.selectedRow
            // Inventory refreshes update behind the snapshot; a new row must respond immediately.
            if displayedRow != current { animation.finish(); displayedRow = current }
            panel.appearance = model.nativeAppearance
            panel.setAccessibilityLabel(AppIdentity.displayName)
            view.show(items: items, configuration: configuration,
                      current: current,
                      message: model.diagnosticsIssue)
            for item in items {
                view.updateImage(editor.images[item.id] ?? editor.icons.preview(for: item)?.image, for: item.id)
            }
            position(); view.layoutSubtreeIfNeeded(); view.revealSelection()
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isVisible, revision == self.observationRevision else { return }
                self.update()
            }
        }
    }

    /// Secondary-display status scenes may report the primary frame; route the anchor to its screen.
    static func anchor(for button: NSStatusBarButton?, isClick: Bool) -> CGRect? {
        let frame = button?.window?.frame
        let screens = NSScreen.screens
        var pointer = NSEvent.mouseLocation
        if isClick, let location = NSApp.currentEvent?.cgEvent?.location {
            pointer = CGPoint(x: location.x, y: (screens.first?.frame.maxY ?? 0) - location.y)
        }
        let screen = screens.first { $0.frame.contains(pointer) }
        return anchorFrame(button: frame, pointer: pointer, screens: screens.map(\.frame),
            barHeight: max(frame?.height ?? 0, max(NSStatusBar.system.thickness, screen?.safeAreaInsets.top ?? 0)), isClick: isClick)
    }
    static func anchorFrame(button: CGRect?, pointer: CGPoint, screens: [CGRect], barHeight: CGFloat, isClick: Bool) -> CGRect? {
        let source = button.flatMap { button in screens.first { $0.contains(CGPoint(x: button.midX, y: button.midY)) } }
        guard let target = screens.first(where: { $0.contains(pointer) }) ?? source ?? screens.first else { return nil }
        guard let button else {
            return CGRect(x: target.maxX - 24, y: target.maxY - barHeight, width: 24, height: barHeight)
        }
        let width = max(24, button.width)
        let rightInset = source.map { $0.maxX - button.maxX } ?? 8
        let x = isClick ? (button.contains(pointer) ? button.minX : pointer.x - width / 2) : target.maxX - rightInset - width
        return CGRect(x: max(target.minX, min(x, target.maxX - width)), y: target.maxY - barHeight,
                      width: width, height: barHeight)
    }

    private func position() {
        guard let anchor else { return }
        let size = view.preferredSize
        let bounds = NSScreen.screens.first { $0.frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) }?.frame
            ?? anchor.insetBy(dx: -500, dy: -500)
        let content = Self.contentFrame(anchor: anchor, size: size, bounds: bounds, isCornerAnchored: isCornerAnchored)
        let frame = content.insetBy(dx: -MenuBarTrayContainerView.inset, dy: -MenuBarTrayContainerView.inset)
        if panel.frame != frame {
            animation.finish()
            panel.setFrame(frame, display: true)
        }
    }

    /// The genie leaves the bottom edge of the icon centred in the anchor's menu bar slot.
    static func animationSource(for anchor: CGRect) -> CGPoint {
        CGPoint(x: anchor.midX, y: max(anchor.minY, anchor.midY - MenuBarIconStyle.menuBarSize / 2))
    }

    static func contentFrame(anchor: CGRect, size: CGSize, bounds: CGRect, isCornerAnchored: Bool) -> CGRect {
        let x = max(bounds.minX + 8, min(anchor.maxX + 10 - size.width, bounds.maxX - size.width - 8))
        return CGRect(x: x, y: max(bounds.minY + 8, anchor.minY - size.height - (isCornerAnchored ? 8 : 3)),
                      width: size.width, height: size.height)
    }
}

/// A nonactivating panel keeps the tray available without taking over the current app.
@MainActor final class CabinetTrayPanel: NSPanel {
    var onKeyDown: ((NSEvent) -> Bool)?
    var onInteraction: (() -> Void)?
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        hidesOnDeactivate = false; isReleasedWhenClosed = false; isMovable = false
        isExcludedFromWindowsMenu = true; worksWhenModal = true; animationBehavior = .none
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        // A keyboard-opened panel can appear under the pointer without any user interaction.
        switch event.type {
        case .keyDown where event.keyCode != 53:
            onInteraction?()
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel:
            onInteraction?()
        default: break
        }
        if event.type == .keyDown, onKeyDown?(event) == true { return }
        super.sendEvent(event)
    }
}
