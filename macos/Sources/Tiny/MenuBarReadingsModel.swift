import Foundation

/// What the menu bar item shows (BR7): the logo alone, or the readings with no logo.
enum MenuBarStyle: String, CaseIterable, Sendable {
    case logo, numbers

    /// `Numbers & Graphs` as it was stored until 2026-11-23, when the item stopped drawing graphs.
    private static let storedGraphs = "graphs"

    /// The style a stored name stands for. A Mac that chose `Numbers & Graphs` keeps its readings, as `Numbers`.
    init?(stored: String) {
        self.init(rawValue: stored == Self.storedGraphs ? Self.numbers.rawValue : stored)
    }

    /// What the card on the Menu Bar page calls it.
    var title: String {
        switch self {
        case .logo: "Logo"
        case .numbers: "Numbers"
        }
    }
}

/// One of the seven readings the menu bar item can show (BR1). The case order is the default order of the rows.
enum MenuBarReading: String, CaseIterable, Sendable {
    case cpu, ram, network, freeDisk, agentLimit, battery, thermal

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .ram: "Memory"
        case .network: "Network"
        case .freeDisk: "Free disk"
        case .agentLimit: "Agent limit"
        case .battery: "Battery"
        case .thermal: "Heat"
        }
    }

    /// Other words people type for it in search.
    var searchWords: [String] {
        switch self {
        case .ram: ["ram"]
        case .thermal: ["thermal", "temperature"]
        case .cpu, .network, .freeDisk, .agentLimit, .battery: []
        }
    }

    /// The reading's short tag (BR2, SE-46), drawn over the value until 2026-12-15 and not drawn since (M25). Network has none and
    /// Agent limit's is the window's name, which comes with the reading (`MenuBarReadingValue.label`).
    var label: String? {
        switch self {
        case .cpu: "CPU"
        case .ram: "MEMORY"
        case .freeDisk: "FREE"
        case .battery: "BAT"
        case .thermal: "HEAT"
        case .network, .agentLimit: nil
        }
    }

    /// The whole-machine reading (`MachineEngine.machineUsage`) the live figure comes from, at `Update readings every` (BR3).
    var needsLiveUsage: Bool { self == .cpu || self == .ram || self == .network }
}

/// The pure rules of Settings › Menu Bar (BR1, BR2, BR8): which readings exist on this Mac, which the item shows, which switches
/// work. It holds values only; `AppSettings` stores them and the views and the status item read it.
struct MenuBarReadingsModel: Equatable, Sendable {
    /// At most this many readings are on (SE-42).
    static let limit = 2

    var style: MenuBarStyle
    /// Every reading, in the user's order.
    var order: [MenuBarReading]
    /// The switches that are on, whether or not this Mac has the reading.
    var on: Set<MenuBarReading>
    var hasBattery: Bool

    init(style: MenuBarStyle = .logo, order: [MenuBarReading] = MenuBarReading.allCases, on: Set<MenuBarReading> = [],
         hasBattery: Bool) {
        self.style = style
        self.order = order
        self.on = on
        self.hasBattery = hasBattery
    }

    /// The rows Settings lists, in the user's order: Battery only on a Mac that has one.
    var available: [MenuBarReading] { order.filter { $0 != .battery || hasBattery } }

    /// The readings that are on and exist here, in order. This is what `n of 2` counts.
    var onAvailable: [MenuBarReading] { available.filter(on.contains) }

    /// What the item draws: nothing in `Logo`, else the readings on and available, in the rows' order, two at most (BR8).
    var shownInItem: [MenuBarReading] { style == .logo ? [] : Array(onAvailable.prefix(Self.limit)) }

    /// `n of 2` at the end of the Readings heading (SE-51): how many of this Mac's readings are on.
    var countText: String { "\(onAvailable.count) of \(Self.limit)" }

    /// The one line over the rows while they are inert (BR1).
    static let inertNote = "Choose Numbers to show readings."

    /// While the style is `Logo` the rows are dimmed and inert, their choices kept (BR1).
    var rowsInert: Bool { style == .logo }

    /// Whether a row's switch works: one that is on can go off unless it is the last one on while `Numbers` shows it; one that
    /// is off can go on only while fewer than two are on (SE-43).
    func canSwitch(_ reading: MenuBarReading) -> Bool {
        guard available.contains(reading) else { return false }
        if on.contains(reading) { return !(style != .logo && onAvailable.count <= 1) }
        return onAvailable.count < Self.limit
    }

    /// The switches after `reading` goes on or off; the same switches when that switch does not work.
    func switching(_ reading: MenuBarReading, on makeOn: Bool) -> Set<MenuBarReading> {
        guard canSwitch(reading), on.contains(reading) != makeOn else { return on }
        // Readings this Mac lacks are dropped on a write, so they never take a place from a reading that exists.
        let current = Set(onAvailable)
        return makeOn ? current.union([reading]) : current.subtracting([reading])
    }

    /// The switches after choosing `style`: `Numbers` with none on turns on the first two rows that exist here (SE-48). Any other
    /// choice keeps the switches.
    func choosing(_ style: MenuBarStyle) -> Set<MenuBarReading> {
        guard style != .logo, onAvailable.isEmpty else { return on }
        return Set(available.prefix(Self.limit))
    }
}
