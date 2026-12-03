import Foundation

/// How long each app, background group and agent session has stayed at or above one core, counted only over samples the window took
/// (DA8; BL7, CP2, AG4). A sample under the line, with no CPU reading, or after a gap restarts
/// the count, and a hidden window is a gap, so a streak never covers time nobody watched.
struct OverCoreStreaks: Equatable, Sendable {
    /// One core's worth, in percent of one core, as the lists show it.
    static let threshold = 100.0
    /// A longer silence than this between two samples breaks every streak: the window was hidden, or the Mac slept.
    static var gap: TimeInterval { ResourceSeries.gapThreshold }

    /// What one sample says about one subject.
    struct Reading: Equatable, Sendable {
        let subject: OverCoreStreak.Subject
        let name: String
        /// Percent of one core; `nil` when it could not be measured, which is never counted as over.
        let cpu: Double?
    }

    private struct Run: Equatable, Sendable {
        let subject: OverCoreStreak.Subject
        var name: String
        let since: Date
        var last: Date
    }

    private var runs: [String: Run] = [:]
    private var newest: Date?

    /// Records one window sample. A timestamp at or before the newest is ignored; a clock stepped back by more than `gap` starts over.
    mutating func observe(_ readings: [Reading], at date: Date) {
        if let newest {
            if abs(date.timeIntervalSince(newest)) > Self.gap { runs = [:] }
            else if date <= newest { return }
        }
        newest = date
        var next: [String: Run] = [:]
        for reading in readings {
            guard let cpu = reading.cpu, cpu >= Self.threshold else { continue }
            let key = Self.key(reading.subject)
            next[key] = Run(subject: reading.subject, name: reading.name, since: runs[key]?.since ?? date, last: date)
        }
        runs = next
    }

    /// The window was hidden: nobody watched the time until its next sample, which a 25 s pace's gap rule alone would bridge.
    mutating func restart() { runs = [:] }

    /// The running streaks, longest first, in the shape the attention rules read.
    var streaks: [OverCoreStreak] {
        runs.values.sorted { ($0.since, Self.key($0.subject)) < ($1.since, Self.key($1.subject)) }
            .map { OverCoreStreak(subject: $0.subject, name: $0.name, seconds: $0.last.timeIntervalSince($0.since)) }
    }

    private static func key(_ subject: OverCoreStreak.Subject) -> String {
        switch subject {
        case .group(let id): "group:\(id)"
        case .session(let id, _): "session:\(id)"
        }
    }
}
