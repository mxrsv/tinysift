import Foundation

/// What the Battery screen asks of `AppState`, kept apart from its views so the checks compile it. Process energy is read only
/// while the screen is on a window that reads and the battery is listed (R9, criteria 11 and 17).
extension AppState {
    /// The one case that reads process energy for the window: the Battery screen, or the board's Battery popover while it is open. Hiding the
    /// window, sleeping, leaving the screen, closing the popover or losing the battery all end it.
    var batteryWindowWanted: Bool { (screen == .battery || boardBatteryOpen != nil) && windowReads && batteryListed }

    /// Follows `batteryWindowWanted`: the window's energy baseline starts when it turns true and is dropped when it turns false, so
    /// "since you opened Battery" never spans time the screen was not visible.
    func syncBatteryWindow() {
        if batteryWindowWanted { startBatteryWindow() } else { stopBatteryWindow() }
    }

    /// The Battery screen is open on a Mac whose battery is not listed (it never answered, or stopped answering).
    var batteryScreenStranded: Bool { screen == .battery && !batteryListed }

    /// A stranded Battery screen has nothing to show and would read nothing: back to Overview.
    func leaveBatteryIfUnlisted() {
        if batteryScreenStranded { screen = .overview }
    }
}

extension BatteryApps {
    /// The ranked rows; none for every other outcome.
    var rows: [BatteryAppRow] {
        if case .ranked(let rows) = self { rows } else { [] }
    }
}

