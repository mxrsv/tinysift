import Foundation

/// Which session the Agents page's one warning card is for, and how long it stays after the session drops under a core (AG4, SP50-SP52).
/// A streak breaks on one sample under one core (DA8), so the card is held for a minute after its streak breaks, as long as SP44's
/// average takes to change a verdict; a card that left and came back with every blip is the flicker SP44 removes. In memory only, and
/// only while the Agents region is on (AC-S11).
struct AgentWarningCardHold: Equatable, Sendable {
    /// What the card shows of its session: the streak that put it there.
    struct Held: Equatable, Sendable {
        let sessionID: String
        /// How long the session had been above one core when it was last seen above it.
        let seconds: TimeInterval
        let lastAbove: Date
    }

    /// A session earns the card after this long above one core.
    static let streakNeeded: TimeInterval = 5 * 60
    /// The card outlasts its streak by this long.
    static let hold: TimeInterval = 60

    private(set) var held: Held?
    private var newest: Date?

    init() {}

    /// Records one current window sample's session streaks. A timestamp at or before the newest is ignored. The longest streak of 5 min
    /// or more takes the card (a streak only grows, so two sessions do not swap on CPU blips); the card's own session keeps it, with
    /// whatever streak it has, while a minute has not passed since it was last above one core.
    mutating func observe(_ streaks: [OverCoreStreak], at date: Date) {
        if let newest, date <= newest { return }
        newest = date
        var sessions: [(id: String, seconds: TimeInterval)] = []
        for streak in streaks {
            if case .session(let id, _) = streak.subject { sessions.append((id, streak.seconds)) }
        }
        if let earned = sessions.filter({ $0.seconds >= Self.streakNeeded }).max(by: { $0.seconds < $1.seconds }) {
            held = Held(sessionID: earned.id, seconds: earned.seconds, lastAbove: date)
        } else if let current = held {
            if let again = sessions.first(where: { $0.id == current.sessionID }) {
                held = Held(sessionID: current.sessionID, seconds: again.seconds, lastAbove: date)
            } else if date.timeIntervalSince(current.lastAbove) > Self.hold {
                held = nil
            }
        }
    }
}
