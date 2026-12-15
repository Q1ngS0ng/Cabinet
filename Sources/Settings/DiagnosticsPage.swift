import AppKit
import SwiftUI

struct DiagnosticsPage: View {
    let model: CabinetModel
    private enum CopyState { case hidden, ready, copied }
    @ViewState private var copyState: CopyState = .hidden
    @Environment(\.settingsCompactLayout) private var compact

    var body: some View {
        Form {
            Section {
                brandHeader
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            UpdateSettingsSection(updates: model.updates)
            Section(L10n.text("diagnostics.result")) {
                diagnosticSummary
                if !checking, let issue = model.diagnosticsIssue {
                    Text(issue).font(SettingsTypography.caption).foregroundStyle(.orange).textSelection(.enabled)
                }
                LabeledContent(L10n.text("diagnostics.discoveredItems"), value: "\(model.editor.discoveredItemCount)")
                LabeledContent(L10n.text("diagnostics.currentRow"), value: "\(model.service.currentRow + 1) / \(model.service.rowConfiguration.rows.count)")
                LabeledContent(L10n.text("diagnostics.hiding"), value: visibilityStatus)
                if !model.diagnosticsDetails.isEmpty {
                    DisclosureGroup(L10n.text("diagnostics.details")) {
                        VStack(alignment: .leading, spacing: 8) {
                            if model.diagnosticServiceStatus == .partial {
                                Text(L10n.text("diagnostics.partialHint")).foregroundStyle(.secondary)
                            }
                            ForEach(model.diagnosticsDetails, id: \.self) { detail in
                                Text(detail).textSelection(.enabled)
                            }
                        }.font(SettingsTypography.caption).padding(.vertical, 4)
                    }
                }
            }
            Section {
                summaryLayout {
                    statusLabel(L10n.text("diagnostics.accessibility"), healthy: model.accessibilityGranted) {
                        Text(L10n.text("diagnostics.accessDescription"))
                    }
                    if !model.accessibilityGranted {
                        Button(L10n.text("diagnostics.openSettings"), action: model.requestAccess).fixedSize()
                    }
                }
                if !model.accessibilityGranted {
                    Text(L10n.text("diagnostics.enableAccess"))
                        .font(.caption).foregroundStyle(.secondary)
                    DisclosureGroup(L10n.text("diagnostics.accessTrouble")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.text("diagnostics.readdApp"))
                                .font(.caption).foregroundStyle(.secondary)
                            Button(L10n.text("diagnostics.showInFinder")) {
                                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                            }.controlSize(.small)
                        }.padding(.vertical, 4)
                    }
                }
            } header: {
                Text(L10n.text("diagnostics.permissions"))
            } footer: {
                Text(L10n.text("diagnostics.recheckHint"))
            }
            Section {
                LabeledContent(L10n.text("diagnostics.version"), value: "\(AppIdentity.displayName) \(CabinetApp.version)")
                LabeledContent("macOS", value: ProcessInfo.processInfo.operatingSystemVersionString)
            }
        }
        .settingsFormStyle()
        .task(id: isActive) {
            copyState = .hidden
            if isActive { await model.checkDiagnostics() }
        }
        .onChange(of: model.diagnosticsCheckedAt) {
            if copyState == .copied { copyState = .ready }
        }
    }

    private var brandHeader: some View {
        SettingsPreview(height: 208, isActive: isActive) {
            VStack(spacing: 12) {
                Image(nsImage: AppIdentity.brandImage).resizable().frame(width: 64, height: 64)
                    .frame(width: 88, height: 88)
                    .settingsPreviewSurface(cornerRadius: 23)
                VStack(spacing: 6) {
                    Text(AppIdentity.brandName).font(.title3.weight(.semibold))
                    Text("v\(CabinetApp.version)").font(SettingsTypography.body).foregroundStyle(.secondary)
                    versionBadge
                }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: 310, minHeight: 184)
            .background { Color.clear.settingsPreviewSurface(cornerRadius: 22) }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var versionBadge: some View {
        if model.updates.startupProblem == nil {
            if model.updates.checkStatus == .current {
                badge(L10n.text("updates.badge.current"), "checkmark.circle", Color(red: 0, green: 0.34, blue: 0.17))
            } else if model.updates.availableVersion != nil {
                badge(L10n.text("updates.badge.available"), "exclamationmark.circle", .black)
            }
        }
    }

    private func badge(_ text: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(text)
        }
        .font(SettingsTypography.body.weight(.medium))
        .foregroundStyle(color)
    }

    private var isActive: Bool { model.windowVisible && model.page == .diagnostics }
    private var checking: Bool { model.checkingDiagnostics || model.diagnosticsCheckedAt == nil }
    private var summaryLayout: AnyLayout {
        compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))
    }

    private func statusLabel(_ title: String, healthy: Bool, checking: Bool = false,
                             @ViewBuilder details: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: checking ? "clock" : healthy ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(checking ? Color.secondary : healthy ? .green : .orange)
                .frame(width: 18).padding(.top, 3)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(SettingsTypography.body)
                Group { details() }.font(SettingsTypography.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 2)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var diagnosticSummary: some View {
        let status = model.diagnosticServiceStatus
        return summaryLayout {
            statusLabel(L10n.text("diagnostics.menuBarService"), healthy: status == .available, checking: checking) {
                Text(checking ? L10n.text("diagnostics.checking") : status.message)
                if !checking, let date = model.diagnosticsCheckedAt {
                    Text(L10n.text("diagnostics.lastChecked", date.formatted(.dateTime.hour().minute().locale(L10n.locale))))
                }
            }.accessibilityElement(children: .combine)
            HStack {
                Button(L10n.text("diagnostics.run")) {
                    copyState = .hidden
                    Task {
                        if await model.checkDiagnostics(), isActive { copyState = .ready }
                    }
                }
                if copyState != .hidden {
                    Button(L10n.text(copyState == .copied ? "diagnostics.copied" : "diagnostics.copy")) {
                        copyState = model.copyDiagnostics() ? .copied : .ready
                    }
                }
            }.disabled(model.checkingDiagnostics)
        }
    }

    private var visibilityStatus: String {
        if !model.accessibilityGranted || !model.editor.available { return L10n.text("diagnostics.inactive") }
        return model.editor.visibilityIsSuspended ? L10n.text("diagnostics.paused") : L10n.text("diagnostics.showingByRow")
    }
}
