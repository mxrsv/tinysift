import SwiftUI

/// Settings › General › Sharing (spec 2026-12-26-usage-sharing): everything TinySift sends about its own use, each with its switch.
struct SharingSettings: View {
    @Environment(\.appSettings) private var settings
    @State private var showsDetails = false

    var body: some View {
        SettingsGroup("Sharing") {
            SettingsSwitchRow(title: UsageSharingCopy.settingTitle, isOn: Binding(
                get: { settings.sharesUsage }, set: { settings.sharesUsage = $0 }),
                icon: .symbol("person.wave.2"), note: UsageSharingCopy.settingNote)
            SettingsRow(icon: .symbol("list.bullet"), title: UsageSharingCopy.listTitle) {
                SettingsButton(title: UsageSharingCopy.details) { showsDetails = true }
                    .popover(isPresented: $showsDetails, arrowEdge: .bottom) { UsageSentList() }
            }
            CleanedTotalRow()
        }
    }
}

/// The switch of `CleanStatsReporter`.
struct CleanedTotalRow: View {
    @Environment(\.appSettings) private var settings

    static let title = "Add to the total cleaned on tinysift.app"
    /// What `CleanStatsReporter` sends, and only that.
    static let note = "After each Clean, TinySift sends how much space it freed, as one number, with no Mac ID, path or file name."

    var body: some View {
        SettingsSwitchRow(title: Self.title, isOn: Binding(
            get: { settings.addsToCleanedTotal }, set: { settings.addsToCleanedTotal = $0 }),
            icon: .symbol("chart.bar"), note: Self.note)
    }
}

/// Every signal `UsageSharing` can send, in words.
struct UsageSentList: View {
    private static let width: CGFloat = 340

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text(UsageSharingCopy.listTitle).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
            note(UsageSharingCopy.listLine)
            list(UsageSharingCopy.onceTitle, UsageSharingCopy.once)
            list(UsageSharingCopy.monthlyTitle, UsageSharingCopy.monthly)
            note(UsageSharingCopy.listPromise)
            note(UsageSharingCopy.listApart)
        }
        .padding(Theme.Space.s4)
        .frame(width: Self.width, alignment: .leading)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
    }

    private func list(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.body, weight: .semibold)).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
            ForEach(lines, id: \.self) { line in
                Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
