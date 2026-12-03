import Foundation

/// What the Battery screen asks of `AppState`, kept apart from its views so the checks compile it. Process energy is read only
/// while the screen is on a window that reads and the battery is listed (R9, criteria 11 and 17).
extension AppState {
    /// The one case that reads process energy for the window. Hiding the window, sleeping, leaving the screen or losing the battery
    /// all end it.
    var batteryWindowWanted: Bool { screen == .battery && windowReads && batteryListed }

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

    /// `.hidden` draws no list at all (the owner may turn the list off before this merges, criterion 16).
    var drawsList: Bool { self != .hidden }

    /// The list is on its way: the window's first seconds, or a sample about to arrive. Quiet, unavailable and first open are answers.
    var isPending: Bool { self == .collecting || self == .waiting }

    /// The words where the rows would be, from the shared copy. `.waiting` has none: it is a sample about to arrive, and neither
    /// "quiet" nor "collecting" is true of it. `.firstOpen` only reaches the popover, and keeps its own words wherever it is shown.
    var listNote: String? {
        switch self {
        case .collecting: BatteryScreenCopy.collecting
        case .firstOpen: BatteryPage.firstOpenCopy
        case .quiet: BatteryPage.quietCopy
        case .unavailable: BatteryPage.unavailableCopy
        case .ranked, .waiting, .hidden: nil
        }
    }
}

enum BatteryScreenCopy {
    /// The window ranks only once `BatteryPage.windowMinimum` seconds have passed since it opened.
    static var collecting: String { "Apps show after \(Int(BatteryPage.windowMinimum)) seconds." }
}

/// The chart tile's facts, worded by the shared layer and only laid out here (R2).
struct BatteryFacts: Equatable {
    let timeKey: String
    /// A dash when macOS has no estimate, and on the charger with nothing to charge.
    let timeText: String
    /// `nil` leaves `Drain` out: off battery there is nothing draining.
    let drain: String?
    let isLow: Bool

    init(headline: BatteryHeadline?, drain: BatteryDrain) {
        timeKey = headline?.timeKey ?? "Time left"
        timeText = headline?.timeText ?? PopoverReadings.unavailable
        self.drain = drain.text
        isLow = headline?.isLow == true
    }
}
