import Foundation
import TinyEngine

/// One process's CPU energy counter (`ri_energy_nj`), as the kernel reported it at one read. The counter only grows for a
/// process's life; it covers CPU energy and says nothing of the GPU, display or network (spec, Battery).
struct EnergyReading: Equatable, Sendable {
    /// `ri_proc_start_abstime`: a second guard against a reused PID that starts within the same second.
    let startAbstime: UInt64
    let nanojoules: UInt64
}

/// Every readable process at one moment. A process the kernel refused (other users' processes) is counted in `unreadable` and
/// is absent from `readings`: it is left out of any ranking, never ranked as zero (R9).
struct EnergySnapshot: Equatable, Sendable {
    /// Seconds on a clock that stops during sleep, as the counters do; only differences mean anything.
    let uptime: TimeInterval
    /// Unix seconds, to tell a process born after this snapshot from one this snapshot missed.
    let wall: TimeInterval
    let readings: [ProcessIdentity: EnergyReading]
    let unreadable: Int
}

/// What changed in the CPU energy counters between two snapshots, per process. Never summed across processes into a
/// machine figure: the readable processes summed to 1.4 W while the machine drew about 9.8 W (spec, Battery).
struct EnergyWindow: Equatable, Sendable {
    let deltas: [ProcessIdentity: UInt64]
    /// Seconds between the two snapshots. A short window ranks noise; the page decides how short is too short.
    let elapsed: TimeInterval
    let unreadable: Int
}

enum EnergyOutcome: Equatable, Sendable {
    /// No earlier snapshot: the first open, shown as `Apps show next time you open this.`
    case needsBaseline
    /// Nothing readable reported any energy: an Intel Mac or a counter that is not supported. It is not a quiet machine.
    case unavailable
    case window(EnergyWindow)
}

/// One row of the ranking. `ratio` is against the leader, which is the only scale the bars use: no watts, no percent of battery.
struct EnergyRank<Key: Hashable>: Equatable {
    let key: Key
    let place: Int
    let nanojoules: UInt64
    let ratio: Double
}

enum ProcessEnergy {
    /// A group must average at least this much CPU power over the window to be listed, so a quiet machine shows
    /// `No app is using much.` instead of three rows of noise. Not measured against Activity Monitor: it is the page's to tune.
    static let quietMilliwatts = 100.0

    /// `baseline` is the snapshot taken when the popover or window was last opened. The difference is taken per process,
    /// by PID and start time, before anything is grouped into apps.
    static func compare(baseline: EnergySnapshot?, current: EnergySnapshot) -> EnergyOutcome {
        guard current.readings.values.contains(where: { $0.nanojoules > 0 }) else { return .unavailable }
        guard let baseline, current.uptime > baseline.uptime else { return .needsBaseline }
        var deltas: [ProcessIdentity: UInt64] = [:]
        for (identity, reading) in current.readings {
            if let before = baseline.readings[identity], before.startAbstime == reading.startAbstime {
                // A counter that went backwards is not a negative amount: the process is dropped for this window.
                if reading.nanojoules >= before.nanojoules { deltas[identity] = reading.nanojoules - before.nanojoules }
            } else if Double(identity.startTime) >= baseline.wall.rounded(.down) {
                // Born after the baseline, so everything it spent was spent inside the window.
                deltas[identity] = reading.nanojoules
            }
            // Otherwise it was alive but unseen at the baseline: its earlier energy is unknown, so it has no delta.
        }
        return .window(EnergyWindow(deltas: deltas, elapsed: current.uptime - baseline.uptime, unreadable: current.unreadable))
    }
}

extension EnergyWindow {
    /// Ranks groups of processes (an app and its helpers) by the energy they spent. `groups` come from the existing app
    /// grouping; a member that was not ranked is left out of its group's sum, and a group with no ranked member is not listed.
    func rank<Key: Hashable>(groups: [(key: Key, members: [ProcessIdentity])], limit: Int,
                             quietMilliwatts: Double = ProcessEnergy.quietMilliwatts) -> [EnergyRank<Key>] {
        guard elapsed > 0, limit > 0 else { return [] }
        let totals: [(key: Key, nanojoules: UInt64)] = groups.compactMap { group in
            let spent = group.members.compactMap { deltas[$0] }
            guard !spent.isEmpty else { return nil }
            return (group.key, spent.reduce(0) { $0.addingReportingOverflow($1).overflow ? .max : $0 + $1 })
        }
        // nJ / s / 1e6 is mW.
        let floor = quietMilliwatts * elapsed * 1e6
        let listed = totals.enumerated()
            .filter { Double($0.element.nanojoules) >= floor && $0.element.nanojoules > 0 }
            .sorted { ($0.element.nanojoules, $1.offset) > ($1.element.nanojoules, $0.offset) }
            .prefix(limit)
        guard let leader = listed.first?.element.nanojoules else { return [] }
        return listed.enumerated().map { place, entry in
            EnergyRank(key: entry.element.key, place: place + 1, nanojoules: entry.element.nanojoules,
                       ratio: Double(entry.element.nanojoules) / Double(leader))
        }
    }
}
