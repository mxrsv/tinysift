import Foundation

/// One limit window of one tool: the unit a history is kept for.
struct LimitWindowID: Hashable, Sendable {
    let tool: AgentTool
    /// The window's length, as `AgentLimitReading.Window.minutes`.
    let minutes: Int
}

/// What a tool said about a window at one moment.
struct LimitPoint: Equatable, Sendable {
    let at: Date
    /// 0 to 100 as the tool reports it.
    let used: Double
}

/// Where a window is projected to run out before it resets (AG3's marker and AG2's sentence).
struct LimitRunOut: Equatable, Sendable {
    let runsOutAt: Date
    let resetsAt: Date

    /// How long before the reset the limit is spent.
    var earlyBy: TimeInterval { resetsAt.timeIntervalSince(runsOutAt) }
}

/// Every distinct reading the app has seen of each limit window, from its start until its reset, in memory only
/// (DA4; AG2, AG3). A run-out projection needs two readings in one window with use rising;
/// from one reading, or with use flat or falling, there is no projection and nothing is invented.
struct LimitHistory: Equatable, Sendable {
    /// A tool restates a window's reset time by a few seconds from one reading to the next (Codex logs, observed: 1793793325 to
    /// 1793793330 within one window), so two reset times closer than this are one window; a later one is the next period.
    static let sameWindowTolerance: TimeInterval = 60
    /// Bounds a window collecting readings every few minutes for a week.
    static let maximumPoints = 1_000
    /// Under this much time between the first and the last reading, a one-point step is noise, not a pace.
    static let minimumPaceSpan: TimeInterval = 60
    private static let fullPercent = 100.0

    private struct Window: Equatable, Sendable {
        var resetsAt: Date
        var points: [LimitPoint]
    }

    private var windows: [LimitWindowID: Window] = [:]

    /// The readings kept for a window in the current period, oldest first.
    func points(_ id: LimitWindowID) -> [LimitPoint] { windows[id]?.points ?? [] }

    /// The newest reading of every window kept, with the window's reset time, by tool and then length: what the alerts read (AL6).
    var newest: [(id: LimitWindowID, point: LimitPoint, resetsAt: Date)] {
        windows.compactMap { id, window in window.points.last.map { (id: id, point: $0, resetsAt: window.resetsAt) } }
            .sorted { ($0.id.tool.rawValue, $0.id.minutes) < ($1.id.tool.rawValue, $1.id.minutes) }
    }

    /// Drops every reading kept for `tool`'s windows.
    mutating func forget(_ tool: AgentTool) {
        windows = windows.filter { $0.key.tool != tool }
    }

    mutating func record(_ readings: [AgentLimitReading]) {
        for reading in readings.sorted(by: { $0.readAt < $1.readAt }) { record(reading) }
    }

    /// Each window of the reading joins its tool's window of the same period. A reading of the next period starts that window over
    /// (the old one reset); one of an older period, arriving late, is dropped; one already seen (same time) adds nothing.
    mutating func record(_ reading: AgentLimitReading) {
        for window in reading.windows {
            let id = LimitWindowID(tool: reading.tool, minutes: window.minutes)
            let point = LimitPoint(at: reading.readAt, used: window.usedPercent)
            guard var current = windows[id] else {
                windows[id] = Window(resetsAt: window.resetsAt, points: [point])
                continue
            }
            let shift = window.resetsAt.timeIntervalSince(current.resetsAt)
            if shift > Self.sameWindowTolerance {
                windows[id] = Window(resetsAt: window.resetsAt, points: [point])
            } else if shift >= -Self.sameWindowTolerance, !current.points.contains(where: { $0.at == point.at }) {
                current.resetsAt = max(current.resetsAt, window.resetsAt)
                current.points.insert(point, at: current.points.firstIndex { $0.at > point.at } ?? current.points.endIndex)
                current.points = Array(current.points.suffix(Self.maximumPoints))
                windows[id] = current
            }
        }
    }

    /// When the window is projected to run out at the pace it has used so far, if that is before it resets. `nil` with fewer than two
    /// readings, with use not rising, with the limit already spent, after the reset, or when the projected moment has already
    /// passed without a reading showing it (the pace did not hold).
    func runOut(_ id: LimitWindowID, at now: Date) -> LimitRunOut? {
        guard let window = windows[id], window.resetsAt > now, window.points.count >= 2,
              let first = window.points.first, let last = window.points.last,
              last.used > first.used, last.used < Self.fullPercent else { return nil }
        let span = last.at.timeIntervalSince(first.at)
        guard span >= Self.minimumPaceSpan else { return nil }
        let pace = (last.used - first.used) / span
        let runsOutAt = last.at.addingTimeInterval((Self.fullPercent - last.used) / pace)
        guard runsOutAt > now, runsOutAt < window.resetsAt else { return nil }
        return LimitRunOut(runsOutAt: runsOutAt, resetsAt: window.resetsAt)
    }
}

extension AttentionLimit {
    /// One window of a reading, as the attention rules read it: `5-hour`, 7% left, `14:30`.
    init(tool: AgentTool, window: AgentLimitReading.Window) {
        self.init(tool: tool, window: AgentLimitWindow.label(minutes: window.minutes), percentLeft: 100 - window.usedPercent,
                  resets: window.resetsAt.formatted(date: .omitted, time: .shortened))
    }
}

extension AgentLimitReading {
    /// The windows still in force, for `AttentionInputs.limits`.
    func attentionLimits(at now: Date) -> [AttentionLimit] {
        (current(at: now)?.windows ?? []).map { AttentionLimit(tool: tool, window: $0) }
    }
}
