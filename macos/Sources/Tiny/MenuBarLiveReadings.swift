import SwiftUI

/// What Settings › Menu Bar reads of the running app beyond the settings store (BR10): the newest value of any reading, whether the
/// startup disk is almost full, and whether this Mac has a battery. The page draws its rows and its Preview from these, so they show
/// what the status item draws. Without it (a scene or check with no app behind it) the values are empty and a row shows a dash.
struct MenuBarLiveReadings: @unchecked Sendable {
    var hasBattery = NavigationSections.macHasBattery
    var values: @MainActor ([MenuBarReading]) -> [MenuBarReadingValue] = { _ in [] }
    var diskAlmostFull: @MainActor () -> Bool = { false }
    /// Tells the status item the order of a Readings drag in progress, or `nil` when it ends (BR8): the item follows the held order too.
    var hold: @MainActor ([MenuBarReading]?) -> Void = { _ in }
    /// The menu bar's appearance; `nil` follows the system's.
    var menuBarLight: Bool?

    static let none = MenuBarLiveReadings()

    /// The running app's: the source the status item draws from.
    @MainActor init(source: MenuBarReadingsSource) {
        values = { [weak source] in source?.values(of: $0) ?? [] }
        diskAlmostFull = { [weak source] in source?.diskAlmostFull ?? false }
        hold = { [weak source] in source?.heldOrder = $0 }
    }

    init(hasBattery: Bool = NavigationSections.macHasBattery, values: @escaping @MainActor ([MenuBarReading]) -> [MenuBarReadingValue] = { _ in [] },
         diskAlmostFull: Bool = false, menuBarLight: Bool? = nil) {
        self.hasBattery = hasBattery
        self.values = values
        self.diskAlmostFull = { diskAlmostFull }
        self.menuBarLight = menuBarLight
    }

    /// The system's menu bar is light: Light appearance, which has no `AppleInterfaceStyle` (Auto follows the system's own).
    static var systemMenuBarIsLight: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") != "Dark" }
}

private struct MenuBarLiveReadingsKey: EnvironmentKey { static let defaultValue = MenuBarLiveReadings.none }

extension EnvironmentValues {
    var menuBarLive: MenuBarLiveReadings {
        get { self[MenuBarLiveReadingsKey.self] }
        set { self[MenuBarLiveReadingsKey.self] = newValue }
    }
}
