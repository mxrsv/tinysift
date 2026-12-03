import Foundation

/// The line between working and idle: 5% of one core (AG2). Whether a session is on the working side is `AgentIdleTracker.isWorking`,
/// which averages the last minute (SP44).
enum AgentWork {
    static let threshold = 5.0

    /// One sample's CPU against the line; an unmeasured CPU is never counted as working.
    static func isBusy(_ session: AgentSession) -> Bool { (session.usage.cpuPercent ?? 0) >= threshold }
}

/// Whether each live session is working, and how long each idle one has been idle, as the window saw it (AG2, AG5). Working is the mean
/// of a session's CPU readings over the last 60 s against `AgentWork.threshold`, so one sample never moves a session (SP44). Nothing on the Mac says when a session last worked, so this
/// counts samples the window took: a session seen going from working to idle is idle since that sample (exact); one first seen idle,
/// or still idle after the window was hidden or the Mac slept, is idle since at least that sample (a lower bound, never more than was
/// watched). In memory only, and only while the Agents region is on (AC-S11).
struct AgentIdleTracker: Equatable, Sendable {
    /// What is known of one idle session.
    struct Span: Equatable, Sendable {
        let since: Date
        /// `false`: the session may have been idle for longer than the window has watched.
        let exact: Bool

        func length(at date: Date) -> TimeInterval { max(date.timeIntervalSince(since), 0) }
    }

    /// A longer silence than this between two samples is a gap: the window was hidden, or the Mac slept.
    static var gap: TimeInterval { ResourceSeries.gapThreshold }
    /// How far back the average reaches.
    static let averageWindow: TimeInterval = 60

    /// One CPU reading of one session, in percent of one core; an unmeasured CPU is 0, never working.
    private struct Reading: Equatable, Sendable {
        let at: Date
        let cpu: Double
    }

    private enum Phase: Equatable, Sendable {
        case working
        case idle(Span)
    }

    private var phases: [String: Phase] = [:]
    private var readings: [String: [Reading]] = [:]
    private var newest: Date?

    init() {}

    /// A tracker that already holds these idle spans, for a scene or a check that cannot wait hours for them.
    init(idle spans: [String: Span]) {
        phases = spans.mapValues { .idle($0) }
    }

    /// Records one current window sample. A timestamp at or before the newest is ignored. Sessions gone from the sample are forgotten, and a
    /// gap starts every average over, as it does every idle time.
    mutating func observe(_ sessions: [AgentSession], at date: Date) {
        if let newest, date <= newest { return }
        let afterGap = newest.map { date.timeIntervalSince($0) > Self.gap } ?? false
        newest = date
        var nextReadings: [String: [Reading]] = [:]
        var next: [String: Phase] = [:]
        for session in sessions {
            let recent = (afterGap ? [] : readings[session.id] ?? []).filter { date.timeIntervalSince($0.at) <= Self.averageWindow }
            let all = recent + [Reading(at: date, cpu: session.usage.cpuPercent ?? 0)]
            nextReadings[session.id] = all
            if Self.mean(all) >= AgentWork.threshold {
                next[session.id] = .working
                continue
            }
            switch phases[session.id] {
            case .idle(let span) where !afterGap: next[session.id] = .idle(span)
            case .working where !afterGap: next[session.id] = .idle(Span(since: date, exact: true))
            default: next[session.id] = .idle(Span(since: date, exact: false))
            }
        }
        readings = nextReadings
        phases = next
    }

    /// Whether the session is working: its readings of the last minute average 5% of one core or more. One this tracker has no readings
    /// for (a sample it did not see, the region off) is judged on its CPU now.
    func isWorking(_ session: AgentSession) -> Bool {
        guard let list = readings[session.id], !list.isEmpty else { return AgentWork.isBusy(session) }
        return Self.mean(list) >= AgentWork.threshold
    }

    private static func mean(_ list: [Reading]) -> Double { list.reduce(0) { $0 + $1.cpu } / Double(list.count) }

    /// The idle span of a session, or `nil` when it is working or was never seen.
    func span(_ id: String) -> Span? {
        if case .idle(let span)? = phases[id] { span } else { nil }
    }

    /// What the page shows for one idle time: `1h 10m`, `5 min` with a floor mark (`5 min+`) while it is a lower bound, and nothing before a minute is known.
    static func reading(_ span: Span?, at date: Date) -> (figure: String, mark: CleanSizeMark)? {
        guard let span else { return nil }
        let length = span.length(at: date)
        if span.exact { return (AgentsFormat.span(length), .exact) }
        return length < 60 ? nil : (AgentsFormat.span(length), .atLeast)
    }
}
