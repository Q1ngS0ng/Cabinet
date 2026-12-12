import SwiftUI

/// macOS 27 groups apps and supported system controls without moving their original icons.
struct NativeMenuBarRowsSettingsPage: View {
    @Bindable var model: NativeMenuBarRowsSettingsModel
    var showMenuBarIcon = true
    var isActive = true
    var showShortcuts: () -> Void = {}
    var showGuide: () -> Void = {}
    @ViewState private var addRowHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hoveredMembership: String?
    @ViewState private var selectedMembership: String?
    @ViewState private var hoveredRowActions: UUID?
    @ViewState private var rowActionFrames: [UUID: CGRect] = [:]
    @ViewState private var rowViewport: CGRect = .zero
    @ViewState private var inventoryHeight: CGFloat = 0
    @ViewState private var searchExpanded = false
    @ViewState private var itemDrag = MenuBarItemDragSession()
    @FocusState private var searchFocused: Bool
    @FocusState private var focusedMembership: String?
    @FocusState private var focusedRemove: String?
    @FocusState private var focusedRowVisibility: UUID?
    @FocusState private var focusedRowRemove: UUID?

    var body: some View {
        SettingsPageTemplate {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        HStack(spacing: 12) {
                            MenuBarIconPicker()
                                .disabled(!showMenuBarIcon)
                                .opacity(showMenuBarIcon ? 1 : 0.4)
                            Text(L10n.text(showMenuBarIcon ? "rows.settings.clickHint" : "rows.settings.iconHiddenHint"))
                                .font(SettingsTypography.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button(L10n.text("rows.settings.shortcuts"), action: showShortcuts)
                        }.controlSize(.small).padding(.horizontal, 24).padding(.vertical, 12)
                        if model.visibilityIsSuspended {
                            Text(L10n.text("rows.settings.nativeResetDone"))
                                .font(SettingsTypography.caption).foregroundStyle(.secondary)
                                .padding(.horizontal, 24).padding(.bottom, 8)
                        }
                        Section {
                            VStack(alignment: .leading, spacing: 20) {
                                MenuBarReorderableRows(rows: model.draft.rows, rowIDs: model.rowIDs, spacing: 20,
                                    enabled: isActive && !model.applying, viewport: visibleRowViewport, move: model.moveRow) { row, handle in
                                    rowEditor(row, handle: handle)
                                }
                                addRowCard
                            }.padding(24)
                        } header: {
                            inventory.padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 20)
                                .background(SettingsSurface.content)
                                .overlay(alignment: .bottom) { Divider().padding(.horizontal, 24) }
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { inventoryHeight = $0 }
                        }
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rowViewport = $0 }
                Divider()
                HStack(spacing: 12) {
                    usageHintsButton
                    let status = model.statusMessage ?? (model.hasChanges ? L10n.text("rows.settings.pending") : "")
                    Text(status).font(SettingsTypography.caption).foregroundStyle(.secondary)
                        .lineLimit(2).help(status).frame(maxWidth: .infinity, alignment: .leading)
                    if model.applying || model.loading { ProgressView().controlSize(.small) }
                    Button(L10n.text("rows.settings.nativeReset")) { Task { await model.resetLayout() } }
                        .help(L10n.text("rows.settings.nativeResetHelp")).disabled(model.applying)
                    Button(L10n.text("rows.settings.revert")) { model.revert() }
                        .disabled(!model.hasChanges || model.applying)
                    Button(L10n.text(model.applying ? "rows.settings.applying" : "rows.settings.apply")) {
                        Task { await model.apply() }
                    }.buttonStyle(.borderedProminent)
                        .disabled((!model.hasChanges && !model.visibilityIsSuspended) || model.applying || model.loading || !model.available)
                }.controlSize(.small).padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .onChange(of: isActive) { _, active in
            if !active { itemDrag.cancel(); hoveredRowActions = nil }
        }
        .onDisappear { itemDrag.cancel() }
    }

    private var addRowCard: some View {
        let title = model.draft.title(for: model.draft.rows.count)
        return Button { model.resize(to: model.draft.rows.count + 1) } label: {
            ZStack {
                Text(title).font(SettingsTypography.sectionTitle).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary).frame(width: 22, height: 22)
                    .background {
                        Circle().strokeBorder(Color.secondary.opacity(0.7),
                            style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [2, 3]))
                    }
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .padding(12)
            .background(Color.accentColor.opacity(addRowHovered ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(addRowHovered ? Color.accentColor : Color.secondary.opacity(0.35),
                                  style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).disabled(model.applying)
            .accessibilityLabel(L10n.text("rows.settings.addRow")).accessibilityValue(title)
            .help(L10n.text("rows.settings.addRow"))
            .onHover { addRowHovered = $0 }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: addRowHovered)
    }

    private var usageHintsButton: some View {
        Button(action: showGuide) {
            Label(L10n.text("rows.settings.usageNotes"), systemImage: "info.circle")
        }
    }

    private var inventory: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.text("rows.settings.inventory")).font(SettingsTypography.sectionTitle)
                Text("\(model.discoveredItemCount)").font(SettingsTypography.caption).foregroundStyle(.secondary)
                Button { setSearchExpanded(!searchExpanded) } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 12))
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(L10n.text(searchExpanded ? "rows.settings.closeSearch" : "rows.settings.openSearch"))
                    .accessibilityLabel(L10n.text(searchExpanded ? "rows.settings.closeSearch" : "rows.settings.openSearch"))
                    .accessibilityAddTraits(searchExpanded ? .isSelected : [])
                Spacer()
            }
            if searchExpanded {
                TextField(L10n.text("rows.settings.search"), text: $model.search).textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .task {
                        await Task.yield()
                        if searchExpanded && isActive { searchFocused = true }
                    }
                    .onExitCommand { setSearchExpanded(false) }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if model.filteredItems.isEmpty {
                Text(!model.available ? model.unavailableMessage : L10n.text(model.loading ? "rows.settings.loading" : "rows.settings.noItems"))
                    .font(SettingsTypography.caption).foregroundStyle(.secondary)
            } else {
                MenuBarIconTrayLayout(spacing: 8) {
                    let assigned = model.draft.selectedKeys
                    ForEach(model.filteredItems) { item in
                        Menu {
                            ForEach(model.draft.rows.indices, id: \.self) { row in
                                Button(model.draft.title(for: row)) { model.insert(item.selectionKey, in: row) }
                                    .disabled(model.draft.contains(item.selectionKey, in: row))
                            }
                        } label: { itemChip(item, showsName: true) }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden)
                            .frame(height: 32)
                            .overlay(alignment: .topLeading) {
                                if assigned.contains(item.selectionKey) {
                                    Circle().fill(Color.green).frame(width: 6, height: 6)
                                        .overlay { Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5) }
                                        .padding(.leading, 22).padding(.top, 2)
                                        .allowsHitTesting(false).accessibilityHidden(true)
                                }
                            }
                            .accessibilityValue([model.itemStatus(item), assigned.contains(item.selectionKey)
                                ? L10n.text("rows.settings.assigned") : ""].filter { !$0.isEmpty }.joined(separator: ". "))
                            .onDrag { itemDrag.begin(MenuBarItemDrag(key: item.selectionKey)) }
                            .onDragSessionUpdated { if case .ended = $0.phase { itemDrag.cancel() } }
                            .disabled(!item.canMove || model.applying)
                    }
                }.padding(12).background { menuBarBackground }
            }
        }
    }

    private func setSearchExpanded(_ expanded: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
            searchExpanded = expanded
            if !expanded { model.search = "" }
        }
        if !expanded { searchFocused = false }
    }

    private var visibleRowViewport: CGRect {
        // Before pinning, the rows already start below the inventory. Only its pinned height clips drops.
        let top = min(rowViewport.maxY, rowViewport.minY + inventoryHeight)
        return CGRect(x: rowViewport.minX, y: top, width: rowViewport.width, height: max(0, rowViewport.maxY - top))
    }

    private func rowEditor(_ row: Int, handle: MenuBarRowDragHandle) -> some View {
        let id = model.rowIDs[row]
        let visible = model.draft.isVisible(row)
        let actionsExpanded = hoveredRowActions == id || focusedRowVisibility == id || focusedRowRemove == id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                handle
                MenuBarRowTitle(title: model.draft.title(for: row), enabled: isActive && !model.applying) {
                    model.renameRow(row, to: $0)
                }
                .opacity(visible ? 1 : 0.55)
                .accessibilityValue(visible ? "" : L10n.text("rows.settings.hidden"))
                Spacer()
                Text(L10n.text("rows.settings.nativeItems", String(model.draft.rows[row].count)))
                    .font(SettingsTypography.caption).foregroundStyle(.secondary)
                rowActions(row)
            }.controlSize(.small)
                .frame(minHeight: 24)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: actionsExpanded)
                .coordinateSpace(name: id)
                .onContinuousHover { phase in
                    guard hoveredRowActions == id else { return }
                    if case .active(let point) = phase, rowActionFrames[id]?.contains(point) == true { return }
                    hoveredRowActions = nil; focusedRowVisibility = nil; focusedRowRemove = nil
                }
            MenuBarIconStrip {
                HStack(spacing: 8) {
                    ForEach(model.draft.rows[row], id: \.self) { key in
                        let membership = "\(row):\(key)"
                        let showsRemove = hoveredMembership == membership || focusedMembership == membership || focusedRemove == membership
                        let highlighted = focusedMembership == membership || focusedRemove == membership
                            || (selectedMembership == membership && focusedMembership == nil && focusedRemove == nil)
                        HStack(spacing: 4) {
                            ForEach(model.rowItems(for: key)) { item in itemChip(item) }
                        }
                        .padding(4).background(Color.primary.opacity(highlighted || showsRemove ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 6))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 2)
                                .opacity(highlighted ? 1 : 0)
                                .allowsHitTesting(false)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            let selecting = selectedMembership != membership
                            selectedMembership = selecting ? membership : nil
                            focusedMembership = selecting ? membership : nil
                            if selecting { Task { await model.selectRow(row) } }
                        }
                        .accessibilityAddTraits(selectedMembership == membership ? .isSelected : [])
                        .overlay(alignment: .bottomTrailing) {
                            Button { model.remove(key, from: row) } label: {
                                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, Color(white: 0.3)).font(.system(size: 10))
                                    .frame(width: 14, height: 14)
                            }
                            .buttonStyle(.plain).help(L10n.text("rows.settings.removeItem"))
                            .accessibilityLabel(L10n.text("rows.settings.removeItem"))
                            .opacity(showsRemove ? 1 : 0).allowsHitTesting(showsRemove)
                            .focused($focusedRemove, equals: membership)
                        }
                        .onHover { hoveredMembership = $0 ? membership : nil }
                        // Only an explicit selection should capture editing keys or initial focus.
                        .focusable(interactions: selectedMembership == membership ? .edit : .activate)
                        .focused($focusedMembership, equals: membership).focusEffectDisabled()
                        .onDeleteCommand { model.remove(key, from: row) }
                        .accessibilityAction(named: L10n.text("rows.settings.showRow")) { Task { await model.selectRow(row) } }
                        .accessibilityAction(named: L10n.text("rows.settings.removeItem")) { model.remove(key, from: row) }
                        .onDrag { itemDrag.begin(MenuBarItemDrag(key: key, sourceRow: model.rowIDs[row])) }
                        .onDragSessionUpdated { if case .ended = $0.phase { itemDrag.cancel() } }
                        .dragConfiguration(.init(operationsWithinApp: .init(allowCopy: false, allowMove: true),
                                                 operationsOutsideApp: .init(allowCopy: false)))
                        .overlay { dropTarget(in: row, before: key) }
                    }
                    if model.draft.rows[row].isEmpty {
                        Text(L10n.text("rows.settings.drop")).font(SettingsTypography.caption).foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 12).frame(minHeight: 48, alignment: .leading)
            }.background { menuBarBackground }
                .background { dropTarget(in: row) }
                .disabled(model.applying)
        }
    }

    private func rowActions(_ row: Int) -> some View {
        let id = model.rowIDs[row]
        let visible = model.draft.isVisible(row)
        let lastVisible = visible && model.draft.visibleRows.count == 1
        let visibilityLabel = L10n.text(visible ? "rows.settings.hideRow" : "rows.settings.unhideRow", model.draft.title(for: row))
        let removeLabel = L10n.text("rows.settings.removeRow", model.draft.title(for: row))
        let expanded = hoveredRowActions == id || focusedRowVisibility == id || focusedRowRemove == id
        return HStack(spacing: 8) {
            if expanded {
                Button { model.setRowVisible(row, !visible) } label: {
                    Image(systemName: visible ? "eye" : "eye.slash").frame(width: 16, height: 16)
                }
                    .disabled(model.applying || lastVisible)
                    .accessibilityLabel(visibilityLabel)
                    .help(lastVisible ? L10n.text("rows.settings.keepVisibleRow") : visibilityLabel)
                    .focused($focusedRowVisibility, equals: id)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            Button { confirmRemoveRow(row) } label: { Image(systemName: "trash").frame(width: 16, height: 16) }
                .disabled(model.draft.rows.count == 1 || model.applying)
                .accessibilityLabel(removeLabel).help(removeLabel)
                .focused($focusedRowRemove, equals: id)
                .onHover { if $0 { hoveredRowActions = id } }
        }
        .accessibilityElement(children: .contain)
        // The stable row header tracks the pointer while this group's width animates.
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(id)) } action: { rowActionFrames[id] = $0 }
    }

    private func itemChip(_ item: MenuBarItem, showsName: Bool = false) -> some View {
        let iconSize: CGFloat = showsName || !MenuBarSystemIcons.isSystemItem(item) ? 24 : 18
        return HStack(spacing: 6) {
            Group {
                if let image = model.images[item.id] {
                    ItemArtwork(image: image, colorScheme: colorScheme).equatable()
                        .scaledToFit().frame(width: iconSize, height: iconSize)
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: "app").font(.system(size: iconSize)).frame(width: 24, height: 24)
                }
            }
            if showsName {
                Text(model.shortName(for: item)).font(SettingsTypography.caption).lineLimit(1)
                    .frame(maxWidth: 120, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            }
        }
        .foregroundStyle(.primary).padding(.horizontal, 6).padding(.vertical, 4)
        .help(model.help(for: item))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MenuBarItemName.isLiveActivity(item) || NativeMenuExtra.identify(item) != nil
            ? model.shortName(for: item) : item.title)
        .accessibilityValue(model.itemStatus(item))
    }

    private var menuBarBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return Group {
            if colorScheme == .dark {
                Color.white.opacity(0.025)
                    .glassEffect(.regular, in: shape)
                    .clipShape(shape)
                    .shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 1)
            } else {
                shape.fill(Color.primary.opacity(0.025))
                    .overlay {
                        shape.strokeBorder(Color.primary.opacity(0.045), lineWidth: 0.5)
                    }
            }
        }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
    private func dropTarget(in row: Int, before key: String? = nil) -> MenuBarItemDropTarget {
        MenuBarItemDropTarget(session: itemDrag, enabled: isActive && !model.applying, viewport: visibleRowViewport) {
            model.drop($0, in: row, before: key)
        }
    }
    private func confirmRemoveRow(_ row: Int) {
        guard !model.applying, model.draft.rows.indices.contains(row), model.draft.rows.count > 1 else { return }
        let draft = model.draft
        if !draft.rows[row].isEmpty {
            let alert = NSAlert()
            alert.icon = AppIdentity.appIcon
            let title = draft.title(for: row)
            alert.messageText = L10n.text("rows.settings.removeRowConfirm", title)
            alert.informativeText = L10n.text("rows.settings.removeRowDetail")
            alert.addButton(withTitle: L10n.text("rows.settings.removeRow", title)).hasDestructiveAction = true
            alert.addButton(withTitle: L10n.text("workspaces.cancel"))
            guard alert.runModal() == .alertFirstButtonReturn, draft == model.draft else { return }
        }
        model.removeRow(at: row)
    }
}

/// Reuse the tinted artwork while scrolling or hovering over adjacent items.
private struct ItemArtwork: View, Equatable {
    let image: CGImage
    let colorScheme: ColorScheme

    var body: some View {
        let tinted = MenuBarTrayView.templateImage(image, color: colorScheme == .dark ? .white : .black)
        Image(decorative: tinted ?? image, scale: 2).resizable()
    }
}
