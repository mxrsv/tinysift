import SwiftUI

/// Which way a reading moved.
enum ChangeDirection: Equatable, Sendable {
    case rising, falling, steady

    /// The sign of a change; zero or an unreadable change is steady.
    init(delta: Double) {
        guard delta.isFinite, delta != 0 else {
            self = .steady
            return
        }
        self = delta > 0 ? .rising : .falling
    }
}

/// What a change means for the user (BL5, SP30): good, bad, or only a direction.
enum ChangeMeaning: Equatable, Sendable {
    case good, bad, neutral
}

/// The readings the stats pages show a change of. Which way is good belongs to the reading, never to the arrow.
enum ChangeMeasure: Equatable, Sendable {
    /// CPU load: rising is bad, easing is good.
    case cpuLoad
    /// Free space on the startup disk: falling is bad, growing is good.
    case diskFree
    /// Swap in use: rising is bad.
    case swap
    /// Memory an app, a group or the Mac holds: growing is bad, shrinking is good.
    case memory
    /// Network's ↓ and ↑ name a direction, never good or bad.
    case network

    func meaning(of direction: ChangeDirection) -> ChangeMeaning {
        switch (self, direction) {
        case (_, .steady), (.network, _): .neutral
        case (.diskFree, .rising), (.cpuLoad, .falling), (.swap, .falling), (.memory, .falling): .good
        case (.diskFree, .falling), (.cpuLoad, .rising), (.swap, .rising), (.memory, .rising): .bad
        }
    }
}

/// A change arrow (BL5): green when the change is good, red when it is bad, neutral otherwise, and always spoken as its
/// direction so colour is never the only signal.
struct ChangeArrow: Equatable, Sendable {
    let measure: ChangeMeasure
    let direction: ChangeDirection

    init(_ measure: ChangeMeasure, _ direction: ChangeDirection) {
        self.measure = measure
        self.direction = direction
    }

    init(_ measure: ChangeMeasure, delta: Double) { self.init(measure, ChangeDirection(delta: delta)) }

    var meaning: ChangeMeaning { measure.meaning(of: direction) }

    /// `↑` or `↓`; a steady reading draws no arrow.
    var symbol: String {
        switch direction {
        case .rising: "↑"
        case .falling: "↓"
        case .steady: ""
        }
    }

    /// What VoiceOver says in place of the arrow.
    var spoken: String {
        switch direction {
        case .rising: "rising"
        case .falling: "falling"
        case .steady: "steady"
        }
    }

    var color: Color {
        switch meaning {
        case .good: Theme.Look.ok
        case .bad: Theme.Look.critical
        case .neutral: Theme.Look.ink2
        }
    }

    /// The arrow alone in its colour, to put before a word in another colour (`↑ Load rising`).
    var text: Text { Text(verbatim: symbol).foregroundColor(color) }

    /// A whole change line in the arrow's colour (`↑ 0.4 GB in 1 h`); steady text keeps the neutral colour.
    func line(_ rest: String) -> Text { Text(verbatim: symbol.isEmpty ? rest : "\(symbol) \(rest)").foregroundColor(color) }
}

/// The CPU load's direction (OV3, CP1): the 1-minute load average against the 15-minute one. Within 10% of the 15-minute
/// load is steady (spec open question 5, settled by SP42), so a small wobble does not flip the word.
enum LoadTrend: Equatable, Sendable {
    case rising, easing, steady

    static let steadyBand = 0.10

    /// `nil` when either average is unreadable.
    init?(one: Double, fifteen: Double) {
        guard one.isFinite, fifteen.isFinite, one >= 0, fifteen >= 0 else { return nil }
        if one == fifteen || abs(one - fifteen) < Self.steadyBand * fifteen {
            self = .steady
        } else {
            self = one > fifteen ? .rising : .easing
        }
    }

    var arrow: ChangeArrow {
        switch self {
        case .rising: ChangeArrow(.cpuLoad, .rising)
        case .easing: ChangeArrow(.cpuLoad, .falling)
        case .steady: ChangeArrow(.cpuLoad, .steady)
        }
    }

    var word: String {
        switch self {
        case .rising: "Load rising"
        case .easing: "Load easing"
        case .steady: "Load steady"
        }
    }
}
