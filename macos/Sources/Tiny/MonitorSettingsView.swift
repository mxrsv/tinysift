import SwiftUI

/// The Monitor page of Settings (MO1, MO2): how often the live readings update, the units of a network rate and of a size and the
/// order the process list opens in (S7). MO3's sidebar switches went with the sidebar (settings-redesign S16); Edit Board hides tiles now.
struct MonitorSettingsView: View {
    @Environment(\.appSettings) private var settings

    var body: some View {
        SettingsPage(title: "Monitor") {
            SettingsGroup("Readings") {
                SettingsChoiceRow(icon: .symbol("clock"), title: "Update readings every", values: AppSettings.refreshIntervalChoices,
                                  label: { "\($0) s" },
                                  selection: Binding(get: { settings.refreshInterval }, set: { settings.refreshInterval = $0 }))
                SettingsChoiceRow(icon: .screen(.network), title: "Network speed", values: NetworkSpeedUnit.allCases, label: \.title,
                                  selection: Binding(get: { settings.networkUnit }, set: { settings.networkUnit = $0 }))
                if DeeperSettingsSwitch.isOn { SizesRow() }
            }
            if DeeperSettingsSwitch.isOn {
                SettingsGroup("Processes") {
                    SettingsChoiceRow(icon: .symbol("arrow.up.arrow.down"), title: ProcessOrder.title, note: "How the CPU and Memory lists open. A click on a column still sorts by it.",
                                      values: ProcessOrder.allCases, label: \.title,
                                      selection: Binding(get: { settings.processOrder }, set: { settings.processOrder = $0 }))
                }
            }
        }
    }
}

/// S7: GB as macOS writes it, or GiB (`SizeUnit`).
struct SizesRow: View {
    @Environment(\.appSettings) private var settings

    static let note = "GB is what Finder shows. GiB counts in steps of 1,024, for disk and memory alike."

    var body: some View {
        SettingsChoiceRow(icon: .symbol("ruler"), title: SizeUnit.rowTitle, note: Self.note, values: SizeUnit.allCases, label: \.title,
                          selection: Binding(get: { settings.sizeUnit }, set: { settings.sizeUnit = $0 }))
    }
}
