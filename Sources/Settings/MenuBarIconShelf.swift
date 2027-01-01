import SwiftUI

struct MenuBarIconShelf: View {
    private static let labelWidth: CGFloat = 72

    @Bindable var model: NativeMenuBarRowsSettingsModel
    @Binding var state: MenuBarInventoryState
    let itemDrag: MenuBarItemDragSession
    let isActive: Bool
    let availableHeight: CGFloat
    @ViewState private var disclosureWidth: CGFloat = 72
    @ViewState private var sectionHeight: CGFloat = 100
    @ViewState private var pinHeight: CGFloat = 53
    @ViewState private var hovered: MenuBarItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedKey: String?

    private var query: String { state.receiving ? "" : model.search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let source = state.isOpen && query.isEmpty ? state.visibleSource : nil
        let groups = model.iconInventory(matching: query).showing(source)
        let hasPins = groups.hasPermanentItems
        let showPins = query.isEmpty || hasPins
        let showSections = query.isEmpty || !hasPins || !groups.readOnly.isEmpty
            || !groups.assigned.isEmpty || !groups.shortcuts.isEmpty
        // Keep the row header, at least one editable row and the footer accessible in a short window.
        let capacity = max(180, availableHeight - 192)
        let reserved: CGFloat = showSections ? 110 : 54
        let pinSpace = showPins ? min(pinHeight, capacity - (state.isOpen ? reserved : 0)) : 0
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                if state.isOpen {
                    MenuBarIconToolbar(model: model, state: $state, isActive: isActive,
                                       isFiltering: !query.isEmpty, detail: detail)
                        .padding(.leading, disclosureWidth + 12).frame(height: 53)
                    Divider()
                    if showSections {
                        ScrollView {
                            sections(groups)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sectionHeight = $0 }
                        }
                        .frame(height: min(sectionHeight, capacity - 55 - pinSpace))
                        .scrollBounceBehavior(.basedOnSize)
                        if showPins { Divider() }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: state.isOpen ? nil : 0, alignment: .top)
            .clipped()
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18).delay(state.isOpen ? 0.14 : 0)) {
                $0.opacity(state.isOpen ? 1 : 0)
            }
            // The same strip travels up beside the disclosure when the library closes.
            if showPins {
                permanentStrip(groups)
                    .frame(height: pinSpace)
                    .padding(.leading, state.isOpen ? 0 : disclosureWidth + 24)
            }
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 12) {
                MenuBarIconDisclosure(model: model, state: $state, itemDrag: itemDrag, isActive: isActive)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { disclosureWidth = $0 }
                if !state.isOpen { Divider().frame(height: 18) }
            }.frame(height: 53)
        }
        .padding(.horizontal, 16)
        .background { SettingsCard() }
        .contentShape(Rectangle())
        .overlay {
            if state.receiving {
                RoundedRectangle(cornerRadius: 11)
                    .fill(Color.accentColor.opacity(0.05))
                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
                    .padding(6).allowsHitTesting(false)
            }
        }
        .modifier(MenuBarShortcutDrop(model: model, state: $state, itemDrag: itemDrag,
                                      isActive: isActive, area: .inventory))
        .onChange(of: state.visibleSource) { hovered = nil; focusedKey = nil }
        .onChange(of: state.isOpen) { hovered = nil; focusedKey = nil }
        .onChange(of: isActive) { hovered = nil }
    }

    private var activeItem: MenuBarItem? {
        hovered ?? focusedKey.flatMap { model.liveItems(for: $0).first }
    }

    private var detail: String {
        if state.receiving { return L10n.text("rows.settings.customRelease") }
        guard let activeItem else { return "" }
        return Self.membershipDetail(for: activeItem, model: model)
    }

    static func membershipDetail(for item: MenuBarItem, model: NativeMenuBarRowsSettingsModel) -> String {
        let rows = model.draft.rows.indices.filter { model.draft.contains(item.selectionKey, in: $0) }
        let assigned = !rows.isEmpty
        let pending = assigned != model.baseline.selectedKeys.contains(item.selectionKey)
        let pinned = !assigned && item.usesRowGrouping
        // The pin label already shows the name. Keep the toolbar for unapplied changes.
        if pinned && !pending { return "" }
        var parts = pinned ? [] : [model.shortName(for: item)]
        parts.append(rows.isEmpty
            ? L10n.text(pinned ? "rows.settings.permanent" : "rows.settings.readOnly")
            : rows.map { model.draft.title(for: $0) }.joined(separator: ", "))
        if pending { parts.append(L10n.text("rows.settings.pendingMembership")) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private func sections(_ groups: MenuBarIconInventory) -> some View {
        let hasFixed = !groups.readOnly.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            if hasFixed { group("rows.settings.readOnly", groups.readOnly) }
            if !groups.assigned.isEmpty {
                if hasFixed { Divider() }
                group("rows.settings.inRows", groups.assigned)
            }
            if !groups.shortcuts.isEmpty {
                if hasFixed || !groups.assigned.isEmpty { Divider() }
                group(query.isEmpty ? "rows.settings.inRows" : "rows.settings.customInventory", groups.shortcuts)
            }
            if !hasFixed && groups.assigned.isEmpty && groups.shortcuts.isEmpty {
                Text(emptyMessage).font(SettingsTypography.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 70)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyMessage: String {
        if !query.isEmpty { return L10n.text("rows.settings.noItems") }
        if state.visibleSource == .custom { return L10n.text("rows.settings.customDrop") }
        if !model.available { return model.unavailableMessage }
        return L10n.text(model.loading ? "rows.settings.loading" : "rows.settings.noAssigned")
    }

    private func label(_ key: String) -> some View {
        Text(L10n.text(key)).font(SettingsTypography.caption).fontWeight(.medium)
            .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            .frame(width: Self.labelWidth, height: 32, alignment: .leading)
    }

    private func group(_ key: String, _ items: [MenuBarItem]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            label(key)
            MenuBarIconTrayLayout(spacing: 4) { inventoryItems(items, named: !query.isEmpty) }
        }.padding(.vertical, availableHeight < 500 ? 6 : 9)
    }

    private func permanentStrip(_ groups: MenuBarIconInventory) -> some View {
        let item = activeItem.flatMap { groups.permanentItem(id: $0.id) }
        let name = item.map { model.shortName(for: $0) } ?? L10n.text("rows.settings.permanent")
        return HStack(alignment: .top, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "pin").font(.system(size: 11)).accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    Text(name).fixedSize()
                    Text(name).fixedSize().frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.75),
                                                    .init(color: .clear, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                }
                .padding(.trailing, 4)
                .font(.system(size: 12, weight: .medium))
                .contentTransition(.opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: name)
            }.foregroundStyle(.secondary).frame(width: Self.labelWidth, height: 53, alignment: .leading)
            ScrollView {
                MenuBarIconTrayLayout(spacing: 4) {
                    if !groups.hasPermanentItems {
                        Text(L10n.text("rows.settings.noPermanent"))
                            .font(SettingsTypography.caption).foregroundStyle(.tertiary)
                            .padding(.leading, 6).frame(minHeight: 32)
                    }
                    inventoryItems(groups.permanent, pinned: true)
                    if !groups.permanent.isEmpty && !groups.permanentShortcuts.isEmpty {
                        Rectangle().fill(.separator).frame(width: 1, height: 18)
                            .padding(.vertical, 7).padding(.horizontal, 4)
                    }
                    inventoryItems(groups.permanentShortcuts, pinned: true)
                }
                .padding(.vertical, 9).frame(minHeight: 53)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pinHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func inventoryItems(_ items: [MenuBarItem], named: Bool = false, pinned: Bool = false) -> some View {
        let assigned = model.draft.selectedKeys
        return ForEach(items) { item in
            Menu {
                if pinned {
                    Text(model.shortName(for: item))
                    if model.locationWarnings.contains(item, grouped: true) {
                        Text(L10n.text("rows.settings.locationWarning"))
                    }
                    Divider()
                }
                actions(for: item)
            } label: {
                HStack(spacing: 0) {
                    MenuBarItemChip(model: model, item: item)
                    if named {
                        Text(model.shortName(for: item)).font(SettingsTypography.caption)
                            .lineLimit(1).frame(maxWidth: 106, alignment: .leading)
                    }
                }
            }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: named ? 142 : 38, height: 32, alignment: .leading)
                // AppKit needs a titled menu to announce an icon-only menu button.
                .accessibilityRepresentation {
                    Menu(model.shortName(for: item)) { actions(for: item) }
                        .menuStyle(.borderlessButton)
                }
                .modifier(MenuBarItemHints(
                    model: model, item: item, grouped: true, assigned: assigned.contains(item.selectionKey),
                    nameShownInline: pinned
                ))
                .onDrag { itemDrag.begin(MenuBarItemDrag(key: item.selectionKey)) }
                .onDragSessionUpdated { if case .ended = $0.phase { itemDrag.cancel() } }
                .disabled(!item.canMove || model.applying)
                .focused($focusedKey, equals: item.selectionKey)
                .onHover { inside in
                    if inside {
                        hovered = item
                    } else if hovered?.id == item.id {
                        hovered = nil
                    }
                }
        }
    }

    @ViewBuilder private func actions(for item: MenuBarItem) -> some View {
        ForEach(model.draft.rows.indices, id: \.self) { row in
            Button(model.draft.title(for: row)) { model.insert(item.selectionKey, in: row) }
                .disabled(model.draft.contains(item.selectionKey, in: row))
        }
        if item.isCustom {
            Divider()
            Button(L10n.text("rows.settings.customEdit")) { model.editCustom(item.selectionKey) }
            Button(L10n.text("rows.settings.customDelete"), role: .destructive) { confirmDeleteCustom(item) }
                .disabled(model.hasChanges || model.applying)
            if model.hasChanges {
                Text(L10n.text("rows.settings.customDeletePending"))
            }
        }
    }

    private func confirmDeleteCustom(_ item: MenuBarItem) {
        guard item.isCustom, !model.hasChanges, !model.applying else { return }
        let alert = NSAlert()
        alert.icon = AppIdentity.appIcon
        alert.messageText = L10n.text("rows.settings.customDeleteConfirm", model.shortName(for: item))
        alert.informativeText = L10n.text("rows.settings.customDeleteDetail")
        alert.addButton(withTitle: L10n.text("rows.settings.customDelete")).hasDestructiveAction = true
        alert.addButton(withTitle: L10n.text("workspaces.cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, !model.hasChanges, !model.applying else { return }
        model.deleteCustom(item.selectionKey)
    }
}
