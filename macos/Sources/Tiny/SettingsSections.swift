import Foundation

/// The sections of the Settings window: their order, titles and symbols, and which of them a build lists.
/// Pure: nothing here draws.
enum SettingsSection: String, CaseIterable, Hashable {
    /// Declaration order is sidebar order.
    case general = "General", menuBar = "Menu Bar", monitor = "Monitor", alerts = "Alerts", agents = "Agents", clean = "Clean",
         permissions = "Permissions", updates = "Updates", about = "About & Support"

    /// The window opens here unless something outside asks for another section.
    static let initial = SettingsSection.general

    var title: String { rawValue }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .menuBar: "menubar.rectangle"
        case .monitor: "gauge.with.dots.needle.33percent"
        case .alerts: "bell"
        case .agents: StatsPagesSwitch.agentsSymbol
        case .clean: "trash"
        case .permissions: "lock.shield"
        case .updates: "arrow.triangle.2.circlepath"
        case .about: "questionmark.circle"
        }
    }

    /// The sections a build lists, in order. Alerts appears only where the app has its alerts (`AlertsSwitch`).
    /// Menu Bar stays in every build for the item's readings and Opens on; where the popover's tabs are fixed
    /// (`NewPopoverSwitch`, UG-PO2) the page drops only its Popover pages group.
    static func listed(hasAlerts: Bool = false, hasPopoverOrder: Bool = true) -> [SettingsSection] {
        allCases.filter { ($0 != .alerts || hasAlerts) && ($0 != .menuBar || hasPopoverOrder) }
    }
}
