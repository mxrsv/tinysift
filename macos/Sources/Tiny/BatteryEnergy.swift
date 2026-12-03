import Foundation

/// What one surface remembers of the process energy counters between reads: the snapshot it ranks against and the last outcome.
/// It lives in memory only and is lost on Quit (R9). Every step returns a new value; nothing here reads a counter.
struct EnergyTracker: Equatable, Sendable {
    /// What the next read is ranked against. `nil` before the first read.
    let baseline: EnergySnapshot?
    /// What the surface shows until a later read replaces it. `nil` before the first read.
    let outcome: EnergyOutcome?

    static let empty = EnergyTracker(baseline: nil, outcome: nil)

    /// The window opened: its first read is the baseline, and the list says it is collecting.
    static func start(with current: EnergySnapshot) -> EnergyTracker { empty.opened(with: current) }

    /// The popover opened and read `current`. The first open only sets the baseline. A later open ranks the span since the
    /// baseline and makes `current` the new one, unless less than `minimumWindow` passed: two opens a few seconds apart rank
    /// noise, so the older baseline and the last outcome stay.
    func opened(with current: EnergySnapshot, minimumWindow: TimeInterval = BatteryPage.minimumWindow) -> EnergyTracker {
        ranked(against: current, advancing: true, minimumWindow: minimumWindow)
    }

    /// The window's sample tick read `current`. It ranks everything since the window opened, so the baseline never moves.
    func refreshed(with current: EnergySnapshot, minimumWindow: TimeInterval = BatteryPage.windowMinimum) -> EnergyTracker {
        ranked(against: current, advancing: false, minimumWindow: minimumWindow)
    }

    private func ranked(against current: EnergySnapshot, advancing: Bool, minimumWindow: TimeInterval) -> EnergyTracker {
        guard let baseline else {
            return EnergyTracker(baseline: current, outcome: ProcessEnergy.compare(baseline: nil, current: current))
        }
        guard current.uptime - baseline.uptime >= minimumWindow else { return self }
        return EnergyTracker(baseline: advancing ? current : baseline, outcome: ProcessEnergy.compare(baseline: baseline, current: current))
    }
}
