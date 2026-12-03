import SwiftUI

/// The Monitor page of Settings (MO1 to MO3): how often the live readings update, the unit of a network rate, and which pages the
/// main window's sidebar lists.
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
            SettingsGroup("Sidebar pages") {
                ForEach(NavigationSections.switchable(hasBattery: NavigationSections.macHasBattery), id: \.self) { screen in
                    SettingsSwitchRow(title: screen.title, isOn: Binding(
                        get: { !settings.hiddenSidebarPages.contains(screen) }, set: { setListed(screen, $0) }),
                        icon: .screen(screen))
                }
            }
        }
    }

    private func setListed(_ screen: AppState.Screen, _ listed: Bool) {
        var hidden = settings.hiddenSidebarPages
        if listed { hidden.remove(screen) } else { hidden.insert(screen) }
        settings.hiddenSidebarPages = hidden
    }
}
