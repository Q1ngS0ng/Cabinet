import SwiftUI

struct BadgeRevealSection: View {
    @Bindable var model: CabinetModel

    var body: some View {
        Section {
            Toggle(L10n.text("settings.badgeRevealTitle"), isOn: $model.badgeSelection.isEnabled)
                .accessibilityIdentifier("badgeRevealEnabled")
            Text(L10n.text("settings.badgeRevealHint"))
                .font(.caption).foregroundStyle(.secondary)
            if model.badgeSelection.isEnabled {
                options
            }
        }
    }

    @ViewBuilder private var options: some View {
        Picker(L10n.text("settings.badgeScope"), selection: $model.badgeSelection.scope) {
            Text(L10n.text("settings.badgeStable")).tag(BadgeRevealSelection.Scope.stable)
            Text(L10n.text("settings.badgeAll")).tag(BadgeRevealSelection.Scope.all)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("badgeScope")
        Text(L10n.text(model.badgeSelection.scope == .stable ? "settings.badgeStableHint" : "settings.badgeAllHint"))
            .font(.caption).foregroundStyle(.secondary)
        Picker(L10n.text("settings.badgeDuration"), selection: $model.badgeRevealDuration) {
            ForEach(BadgeRevealDuration.allCases, id: \.self) { duration in
                Text(duration == .untilClear ? L10n.text("settings.badgeUntilClear")
                     : L10n.text("settings.badgeSeconds", String(duration.rawValue))).tag(duration)
            }
        }
        let apps = model.badgeRows
        if apps.isEmpty {
            Text(L10n.text("settings.badgeRevealEmpty")).foregroundStyle(.secondary)
        }
        ForEach(apps) { app in badgeRow(app) }
    }

    private func badgeRow(_ app: CabinetModel.BadgeRow) -> some View {
        let id = app.id
        return Toggle(isOn: $model.badgeSelection[id]) {
            HStack(spacing: 8) {
                if let image = app.image {
                    Image(decorative: image, scale: 2)
                        .resizable().scaledToFit().frame(width: 22, height: 22)
                }
                VStack(alignment: .leading) {
                    Text(app.name).lineLimit(1).truncationMode(.middle)
                    if let status = app.status {
                        Text(status)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityIdentifier("badgeToggle." + id)
        .help(id)
    }
}
