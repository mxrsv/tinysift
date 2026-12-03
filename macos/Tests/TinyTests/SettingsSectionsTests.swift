import AppKit
import SwiftUI

/// The Settings window's sections: their order, alerts gating, default section, and the words and symbols every section carries.
enum SettingsSectionsTests {
    static func run() throws {
        try theOrderIsPinned()
        try alertsFollowsBuildSwitch()
        try generalIsFirstAndTheDefault()
        try everySectionHasATitleAndASymbol()
        try theSelectedSectionsMarkReachesItsContrast()
        print("PASS: 5 settings section checks (order pinned, Alerts follows build switch, General first and default, every section has a title and symbol, selection mark at 3:1)")
    }

    /// The selected row's fill is nearly the sidebar's colour, so its mark carries the state: WCAG 1.4.11 asks 3:1 on that fill. The
    /// fill is the new look's wash, laid over the sidebar first. Dark only (DS91). The older tokens reached 4.5:1; the new look's
    /// `data` on its wash measures 3.7:1, so this holds the WCAG floor until the owner picks the mark's colour.
    private static func theSelectedSectionsMarkReachesItsContrast() throws {
        for name in [NSAppearance.Name.darkAqua, .accessibilityHighContrastDarkAqua] {
            let appearance = NSAppearance(named: name)!
            let under = Theme.resolved(.underPageBackgroundColor, in: appearance)
            let wash = Theme.resolved(NSColor(Theme.info.fill), in: appearance)
            let alpha = wash.alphaComponent
            let fill = NSColor(srgbRed: wash.redComponent * alpha + under.redComponent * (1 - alpha),
                               green: wash.greenComponent * alpha + under.greenComponent * (1 - alpha),
                               blue: wash.blueComponent * alpha + under.blueComponent * (1 - alpha), alpha: 1)
            let mark = Theme.resolved(NSColor(Theme.info.text), in: appearance)
            let ratio = Theme.contrast(mark, fill)
            try check(ratio >= 3, "the selected section's mark reaches 3:1 on its row in \(name.rawValue): \(ratio)")
        }
    }

    private static func theOrderIsPinned() throws {
        let titles = SettingsSection.listed().map(\.title)
        try check(titles == ["General", "Menu Bar", "Monitor", "Agents", "Clean", "Permissions", "Updates", "About & Support"],
                  "the sidebar lists General, Menu Bar, Monitor, Agents, Clean, Permissions, Updates, About & Support, got \(titles)")
        let withAlerts = SettingsSection.listed(hasAlerts: true).map(\.title)
        try check(withAlerts == ["General", "Menu Bar", "Monitor", "Alerts", "Agents", "Clean", "Permissions", "Updates", "About & Support"],
                  "with its alerts the app lists Alerts after Monitor, got \(withAlerts)")
        try check(SettingsSection.listed(hasAlerts: true) == SettingsSection.allCases, "no section is left out of the list")
    }

    private static func alertsFollowsBuildSwitch() throws {
        try check(!SettingsSection.listed(hasAlerts: false).contains(.alerts), "without alerts there is no Alerts section")
        try check(SettingsSection.listed(hasAlerts: true).contains(.alerts), "with alerts the list includes Alerts")
        try check(SettingsSection.listed(hasAlerts: false).count == SettingsSection.allCases.count - 1,
                  "Alerts is the section omitted when disabled")
    }

    private static func generalIsFirstAndTheDefault() throws {
        for alerts in [false, true] {
            try check(SettingsSection.listed(hasAlerts: alerts).first == .general, "General is first (alerts \(alerts))")
        }
        try check(SettingsSection.initial == .general, "the window opens on General")
    }

    private static func everySectionHasATitleAndASymbol() throws {
        for section in SettingsSection.allCases {
            try check(!section.title.isEmpty && !section.symbol.isEmpty, "\(section) has a title and a symbol")
        }
        try check(Set(SettingsSection.allCases.map(\.symbol)).count == SettingsSection.allCases.count, "no two sections share a symbol")
        try check(SettingsSection.agents.symbol == AppState.Screen.agents.icon, "Agents uses the main window's Agents symbol")
    }
}
