import SwiftUI

/// The Monitor page of Settings (MO1, MO2): how often the live readings update, the unit of a network rate and the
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
            }
            if DeeperSettingsSwitch.isOn {
                SettingsGroup("Processes") {
                    SettingsChoiceRow(icon: .symbol("arrow.up.arrow.down"), title: "Sort the list by", note: "How the CPU and Memory lists open. A click on a column still sorts by it.",
                                      values: ProcessOrder.allCases, label: \.title,
                                      selection: Binding(get: { settings.processOrder }, set: { settings.processOrder = $0 }))
                }
            }
        }
    }
}
