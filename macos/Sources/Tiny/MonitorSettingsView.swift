import SwiftUI

/// The Monitor page of Settings (MO1, MO2): how often the live readings update and the unit of a network rate. MO3's sidebar switches
/// went with the sidebar (settings-redesign S16); Edit Board hides tiles now.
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
        }
    }
}
