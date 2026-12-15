import SwiftUI

struct UpdateSettingsSection: View {
    let updates: AppUpdates

    var body: some View {
        Section(L10n.text("updates.title")) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(updates.startupProblem ?? updates.checkStatus.message)
                        .foregroundStyle(updates.startupProblem != nil || updates.checkStatus.isFailure ? Color.red : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let date = updates.lastUpdateCheckDate {
                        Text(L10n.text("updates.lastChecked", date.formatted(.dateTime.year().month().day().hour().minute()
                            .locale(L10n.locale))))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(L10n.text("updates.neverChecked")).foregroundStyle(.secondary)
                    }
                }.font(.caption)
                Spacer(minLength: 8)
                if updates.checkStatus == .checking { ProgressView().controlSize(.small) }
                Button(checkTitle, action: updates.checkForUpdates)
                    .disabled(!updates.canCheckForUpdates)
                    .fixedSize()
            }.padding(.vertical, 4)
            Picker(L10n.text("updates.policy"), selection: Binding(get: { updates.updateMode }, set: updates.setUpdateMode)) {
                ForEach(AppUpdateMode.allCases) { mode in Text(mode.title).tag(mode) }
            }
            if updates.updateMode != .manual {
                Picker(L10n.text("updates.interval"), selection: Binding(get: { updates.checkInterval }, set: updates.setCheckInterval)) {
                    ForEach(AppUpdateInterval.allCases) { interval in Text(interval.title).tag(interval) }
                }
            }
        }
        .disabled(!updates.isConfigured || updates.startupProblem != nil)
    }

    private var checkTitle: String {
        if let version = updates.availableVersion { return L10n.text("updates.install", version) }
        return L10n.text("updates.check")
    }
}
