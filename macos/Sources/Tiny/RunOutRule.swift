import Foundation

/// What the run-out alert's rule says of one limit window (UG-A3). `unknown` changes no
/// episode: the readings neither show a run-out nor rule one out.
enum RunOutForecast: Equatable, Sendable {
    /// Projected to run out at least `RunOutRule.minimumLead` before the reset.
    case runsOut(LimitRunOut)
    /// The readings say it will not run out that early, or the window has reset.
    case wontRunOut
    /// Under `RunOutRule.minimumReadings` of readings (also just after a relaunch), or the limit is already spent, which the low-limit
    /// alert speaks for.
    case unknown

    /// The episode's reading: at its level, under it, or not known.
    var atLevel: Bool? {
        switch self {
        case .runsOut: true
        case .wontRunOut: false
        case .unknown: nil
        }
    }
}

/// The run-out alert's own rule (UG-A3), stricter than the window's forecast (`LimitHistory.runOut`, a 60-second pace span), which
/// stays as it is (UG-A8). The pace is the use over the last day up to now, or since the first reading while the window holds less: a
/// tool writes a reading only while it is used, so time without a reading is time without use, and a day-long span averages a working
/// day with its night, so neither an idle night nor the end of a working day flips a weekly window's projection.
enum RunOutRule {
    /// UG-A3: the first and the last reading of the window at least this far apart.
    static let minimumReadings: TimeInterval = 20 * 60
    /// UG-A3 `[I 1]`: the projected run-out at least this long before the reset.
    static let minimumLead: TimeInterval = 15 * 60
    /// The span the pace is measured over, once the readings reach back that far.
    static let paceSpan: TimeInterval = 24 * 60 * 60
    private static let fullPercent = 100.0

    /// `points` are one window's readings in this period, oldest first, as `LimitHistory.points(_:)` keeps them.
    static func forecast(_ points: [LimitPoint], resetsAt: Date, at now: Date) -> RunOutForecast {
        guard resetsAt > now else { return .wontRunOut }
        guard let first = points.first, let last = points.last, last.at.timeIntervalSince(first.at) >= minimumReadings else { return .unknown }
        guard last.used < fullPercent else { return .unknown }
        let end = max(now, last.at)
        let from = points.last { $0.at <= end.addingTimeInterval(-paceSpan) } ?? first
        let elapsed = end.timeIntervalSince(from.at)
        guard last.used > from.used, elapsed > 0 else { return .wontRunOut }
        let pace = (last.used - from.used) / elapsed
        let runsOutAt = end.addingTimeInterval((fullPercent - last.used) / pace)
        guard resetsAt.timeIntervalSince(runsOutAt) >= minimumLead else { return .wontRunOut }
        return .runsOut(LimitRunOut(runsOutAt: runsOutAt, resetsAt: resetsAt))
    }
}

extension LimitHistory {
    /// The newest reading of each window of the tools that are on (AL8), with the run-out rule's forecast of each: what the alerts read.
    func alertLimits(tools: Set<AgentTool>, at now: Date) -> [AlertReadings.Limit] {
        newest.filter { tools.contains($0.id.tool) }.map {
            AlertReadings.Limit(tool: $0.id.tool, minutes: $0.id.minutes, usedPercent: $0.point.used, resetsAt: $0.resetsAt,
                                forecast: RunOutRule.forecast(points($0.id), resetsAt: $0.resetsAt, at: now))
        }
    }
}

/// A run-out episode that has fired: its window and the reset that ends that window's period.
struct RunOutEpisode: Equatable, Sendable {
    let tool: AgentTool
    let minutes: Int
    let resetsAt: Date

    /// The episode's subject in `AlertEpisodes`, after the alert's name in its notification's id.
    var subject: String { "\(tool.rawValue).\(minutes)" }
}

/// The fired run-out episodes, kept across a relaunch (AC-A3): the limits history is in memory only, and the Codex log's tail can
/// rebuild a projection within a minute of launch, so without this the same episode would notify again after every relaunch. An
/// episode is kept until its window resets; it ends as any other does, after 10 minutes of "won't run out".
struct RunOutEpisodeStore {
    static let key = "alerts.runOutEpisodes"
    let defaults: UserDefaults

    private struct Stored: Codable {
        let tool: String
        let minutes: Int
        let resetsAt: Date
    }

    /// The episodes whose window has not reset by `now`.
    func load(at now: Date) -> [RunOutEpisode] {
        guard let data = defaults.data(forKey: Self.key), let stored = try? JSONDecoder().decode([Stored].self, from: data) else { return [] }
        return stored.compactMap { item in
            AgentTool(rawValue: item.tool).map { RunOutEpisode(tool: $0, minutes: item.minutes, resetsAt: item.resetsAt) }
        }.filter { $0.resetsAt > now }
    }

    func save(_ episodes: [RunOutEpisode]) {
        let stored = episodes.map { Stored(tool: $0.tool.rawValue, minutes: $0.minutes, resetsAt: $0.resetsAt) }
        if stored.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
