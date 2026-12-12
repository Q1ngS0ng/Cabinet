import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var model: CabinetModel
    @ViewState private var helpTab: HelpTab?
    @ViewState private var tutorialAfterHelp = false
    @AppStorage("helpViewedVersion") private var viewedVersion = ""

    var body: some View {
        GeometryReader { room in
            let width = SettingsPageLayout.navigationWidth(available: room.size.width)
            let compact = width < 128
            HStack(spacing: 0) {
                VStack(spacing: 14) {
                    Button {
                        let initial: HelpTab = viewedVersion == CabinetApp.version ? .thanks : .changelog
                        viewedVersion = CabinetApp.version
                        helpTab = initial
                    } label: {
                        HStack(spacing: 8) {
                            Image(nsImage: AppIdentity.brandImage).frame(width: 26, height: 26)
                            if !compact { Text(AppIdentity.brandName).font(SettingsTypography.brand).lineLimit(1).minimumScaleFactor(0.8) }
                            if viewedVersion != CabinetApp.version {
                                Image(systemName: "bubble.left.fill").font(.system(size: 9)).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth: .infinity, alignment: compact ? .center : .leading).padding(.horizontal, 16)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).help(L10n.text("help.title")).padding(.top, 52)
                    VStack(spacing: 3) {
                        ForEach([CabinetPage.menuBar, .shortcuts, .settings], id: \.self) { page in
                            navigationButton(page, compact: compact)
                        }
                    }.padding(.horizontal, 12)
                    Spacer()
                    VStack(spacing: 3) {
                        navigationButton(.beta, compact: compact)
                        navigationButton(.diagnostics, compact: compact)
                    }.padding(.horizontal, 12).padding(.bottom, 16)
                }.frame(width: width).background {
                    SettingsSurface.navigation
                }
                SettingsPages(model: model, showGuide: { helpTab = .guide })
                .environment(\.settingsCompactLayout, room.size.width - width < 600)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .sheet(item: $helpTab, onDismiss: {
                if tutorialAfterHelp { tutorialAfterHelp = false; model.showTutorial() }
            }) { tab in
                HelpSheet(initialTab: tab, availableSize: room.size,
                          appearance: model.nativeAppearance, startTutorial: {
                              tutorialAfterHelp = true; helpTab = nil
                          })
            }
        }
        .environment(\.locale, Locale(identifier: model.language))
        .preferredColorScheme(model.appearance == "system" ? nil : model.appearance == "dark" ? .dark : .light)
        .padding(2).ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 716, minHeight: 520)
    }

    private func navigationButton(_ page: CabinetPage, compact: Bool) -> some View {
        Button { model.page = page } label: {
            HStack(spacing: 10) {
                Image(systemName: page.symbol).font(.system(size: 17)).frame(width: 18)
                if !compact { Text(page.title).font(SettingsTypography.sidebarItem) }
                if page == .diagnostics, model.updates.availableVersion != nil {
                    Circle().fill(.tint).frame(width: 6, height: 6)
                        .accessibilityLabel(L10n.text("updates.available", model.updates.availableVersion ?? ""))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: compact ? .center : .leading)
            .padding(.horizontal, 12)
            .background(.primary.opacity(model.page == page ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(page.title)
    }
}

/// Keep visited editors mounted so navigation preserves layout, scrolling and local state.
private struct SettingsPages: View {
    @Bindable var model: CabinetModel
    let showGuide: () -> Void
    @ViewState private var visited = Set<CabinetPage>()
    var body: some View {
        ZStack {
            ForEach(CabinetPage.allCases.filter { visited.contains($0) || $0 == model.page }, id: \.self) { page in
                Group {
                    switch page {
                    case .menuBar:
                        NativeMenuBarRowsSettingsPage(model: model.editor, showMenuBarIcon: model.showMenuBarIcon,
                                                     isActive: model.page == .menuBar,
                                                     showShortcuts: { model.page = .shortcuts }, showGuide: showGuide)
                    case .shortcuts: ShortcutsPage(shortcuts: model.shortcuts, isActive: model.page == .shortcuts)
                    case .settings: GeneralPage(model: model)
                    case .beta: BetaPage(model: model)
                    case .diagnostics: DiagnosticsPage(model: model)
                    }
                }
                .settingsPageTitle(page.title)
                .opacity(page == model.page ? 1 : 0)
                .allowsHitTesting(page == model.page)
                .disabled(page != model.page)
                .accessibilityHidden(page != model.page)
                .zIndex(page == model.page ? 1 : 0)
            }
        }
        .onChange(of: model.page, initial: true) { _, page in visited.insert(page) }
    }

}

private struct GeneralPage: View {
    @Bindable var model: CabinetModel
    var body: some View {
        Form {
            Section {
                HStack {
                    Text(L10n.text("settings.appearance"))
                    Spacer(minLength: 12)
                    HStack(spacing: 2) {
                        ForEach(["light", "dark", "system"], id: \.self) { appearance in
                            Button { model.appearance = appearance } label: {
                                Text(L10n.text("settings." + appearance))
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                                    .background {
                                        if model.appearance == appearance {
                                            RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.12))
                                        }
                                    }
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(model.appearance == appearance ? .primary : .secondary)
                            .accessibilityAddTraits(model.appearance == appearance ? .isSelected : [])
                        }
                    }
                    .padding(2)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(L10n.text("settings.appearance"))
                }
            }
            Section(L10n.text("settings.trayAnimation")) {
                Picker(L10n.text("settings.trayAnimation.effect"), selection: $model.trayAnimationEffect) {
                    ForEach(MenuBarTrayAnimation.Effect.allCases, id: \.self) { effect in
                        Text(L10n.text("settings.trayAnimation." + effect.rawValue)).tag(effect)
                    }
                }
                HStack {
                    Text(L10n.text("settings.trayAnimation.duration"))
                    Spacer(minLength: 12)
                    Slider(value: $model.trayAnimationDuration, in: MenuBarTrayAnimation.durationRange, step: 0.05)
                        .frame(width: 180)
                        .accessibilityLabel(L10n.text("settings.trayAnimation.duration"))
                    Text(String(format: "%.2f s", model.trayAnimationDuration))
                        .monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                }.disabled(model.trayAnimationEffect == .none)
                HStack(alignment: .top) {
                    Text(L10n.text("settings.trayAnimation.hint")).font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Button(L10n.text("settings.trayAnimation.preview")) { model.previewTrayAnimation() }
                }
            }
            Section(L10n.text("settings.preferences")) {
                Picker(L10n.text("settings.language"), selection: $model.language) {
                    ForEach(L10n.languages) { language in
                        Text(language.name).tag(language.id)
                    }
                }
                Toggle(L10n.text("settings.launchAtLogin"),
                       isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin))
                Toggle(L10n.text("settings.showMenuBarIcon"), isOn: $model.showMenuBarIcon)
                if !model.showMenuBarIcon {
                    Text(L10n.text("settings.hiddenIconHint",
                                  (model.shortcuts.values[.openTray] ?? CabinetCommand.openTray.defaultShortcut).label))
                        .font(.caption).foregroundStyle(.secondary)
                    if let error = model.shortcuts.error(for: .command(.openTray)) {
                        Button(L10n.text("settings.fixTrayShortcut", error)) { model.page = .shortcuts }
                    }
                }
                if let error = model.settingsError { Text(error).foregroundStyle(.secondary) }
            }
            Section {
                HStack {
                    Text(L10n.text("tutorial.settingsHint"))
                    Spacer()
                    Button(L10n.text("tutorial.start"), action: model.showTutorial)
                }
            }
        }.settingsFormStyle()
    }
}

private struct BetaPage: View {
    @Bindable var model: CabinetModel
    var body: some View {
        Form {
            Section {
                Toggle(L10n.text("settings.notificationCenterLinkBeta"), isOn: $model.notificationCenterLinkEnabled)
                Text(L10n.text("settings.notificationCenterLinkBetaHint"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.settingsFormStyle()
    }
}

private struct ShortcutsPage: View {
    @Bindable var shortcuts: CabinetShortcuts
    var isActive: Bool
    @ViewState private var recording: CabinetShortcutAction?
    @ViewState private var matchMode: ShortcutMatchMode = .functional
    @ViewState private var monitor: Any?
    @ViewState private var rowsExpanded = false

    var body: some View {
        SettingsPageTemplate {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    shortcutRows(CabinetCommand.allCases.map(CabinetShortcutAction.command))
                    Divider().padding(.horizontal, 14)
                    DisclosureGroup(isExpanded: $rowsExpanded) {
                        VStack(alignment: .leading, spacing: 8) {
                            shortcutRows(shortcuts.rows.ids.map(CabinetShortcutAction.row))
                            Text(L10n.text("shortcuts.rowHint"))
                                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
                        }.padding(.top, 8)
                    } label: {
                        HStack {
                            Text(L10n.text("shortcuts.directRows"))
                            Spacer()
                            Text(L10n.text("shortcuts.rowPattern")).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 14)
                    Text(L10n.text("shortcuts.hint"))
                        .font(.caption).foregroundStyle(.secondary).padding(14)
                }.padding(20)
            }
        }.onDisappear(perform: stopRecording)
            .onChange(of: isActive) { _, active in if !active { stopRecording() } }
            .onChange(of: rowsExpanded) { _, expanded in if !expanded { stopRecording() } }
            // Presenting a sheet keeps this page mounted, but ends its recording session.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stopRecording() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in stopRecording() }
    }

    private func shortcutRows(_ actions: [CabinetShortcutAction]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(actions, id: \.self) { action in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(shortcuts.title(for: action)); Spacer()
                        Button(recording == action ? L10n.text("shortcuts.record") : shortcuts.shortcut(for: action)?.label ?? "—") {
                            record(action)
                        }.frame(width: 150)
                        Button { stopRecording(); _ = shortcuts.reset(action) } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }.help(L10n.text("shortcuts.reset"))
                    }
                    if recording == action {
                        Picker(L10n.text("shortcuts.matchMode"), selection: $matchMode) {
                            Text(L10n.text("shortcuts.functional")).tag(ShortcutMatchMode.functional)
                            Text(L10n.text("shortcuts.physical")).tag(ShortcutMatchMode.physical)
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                        Text(L10n.text(matchMode == .physical ? "shortcuts.physicalHint" : "shortcuts.functionalHint"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let error = shortcuts.error(for: action) { Text(error).font(.caption).foregroundStyle(.secondary) }
                }.padding(14)
                if action != actions.last { Divider().padding(.horizontal, 14) }
            }
        }
    }

    private func record(_ action: CabinetShortcutAction) {
        stopRecording()
        guard let window = NSApp.keyWindow else { return }
        matchMode = shortcuts.shortcut(for: action)?.mode ?? .functional
        shortcuts.suspendRecordingHotkeys(); recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak window] event in
            guard let window, window.isKeyWindow, event.window === window else {
                stopRecording()
                return event
            }
            if event.keyCode != 53 {
                let shortcut = CabinetShortcut(event: event, mode: matchMode)
                if !shortcuts.set(shortcut, for: action) { return nil }
            }
            stopRecording()
            return nil
        }
    }
    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if recording != nil { shortcuts.resumeRecordingHotkeys() }
        monitor = nil; recording = nil
    }
}
