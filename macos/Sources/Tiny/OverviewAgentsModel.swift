import Foundation
import TinyEngine

/// One limit window on Overview's Agents column (OV8): the tool, its window, what is left of it and when it resets.
struct OverviewLimit: Equatable, Identifiable {
    let tool: AgentTool
    /// `5-hour`, `Weekly`.
    let window: String
    /// 0 to 100 as the tool reports it, rounded to the figure shown.
    let percentLeft: Int
    /// The filled share of the bar: what is left.
    let share: Double
    /// `resets 14:30`, `resets Mon 09:00`.
    let resets: String
    /// 10% or less left (BL7): the figure and the bar turn red.
    let isLow: Bool

    var id: String { "\(tool.rawValue)-\(window)" }
    var title: String { "\(tool.displayName) · \(window)" }

    init(tool: AgentTool, window: AgentLimitWindow, now: Date, locale: Locale = .autoupdatingCurrent) {
        self.tool = tool
        self.window = window.label
        percentLeft = Int(window.percentText) ?? 0
        share = window.leftShare
        resets = window.resetsAt.map { "resets \(Self.clock($0, now: now, locale: locale))" } ?? "resets in \(window.resetsIn)"
        isLow = window.percentLeft <= AttentionRules.lowLimit
    }

    /// The reset time of day; with its weekday when it is not today.
    static func clock(_ date: Date, now: Date, calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent) -> String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).locale(locale)
        return calendar.isDate(date, inSameDayAs: now)
            ? date.formatted(style.hour().minute()) : date.formatted(style.weekday(.abbreviated).hour().minute())
    }

    /// The figure alone, `62%` (BL12); the spoken label and the sentences keep the word "left", so a bare number never says which way it runs.
    var figure: String { "\(percentLeft)%" }
    var spoken: String { "\(title), \(percentLeft) percent left, \(resets)" }
}

/// One block of Overview's Agents column: a limit window with figures, or the tile of a tool's consent and reading states (off,
/// waiting, not updating, unavailable), which keep working here (OV8).
enum OverviewLimitSource: Identifiable {
    case limit(OverviewLimit)
    case tile(AgentLimitTile)

    var id: String {
        switch self {
        case .limit(let limit): limit.id
        case .tile(let tile): "tile-\(tile.tool.rawValue)"
        }
    }

    /// A tool with figures becomes one block per window, so the column splits its height between windows; any other tile stays a tile.
    static func sources(_ tiles: [AgentLimitTile], now: Date, locale: Locale = .autoupdatingCurrent) -> [OverviewLimitSource] {
        tiles.flatMap { tile -> [OverviewLimitSource] in
            guard case .windows(let windows) = tile.content else { return [.tile(tile)] }
            return windows.map { .limit(OverviewLimit(tool: tile.tool, window: $0, now: now, locale: locale)) }
        }
    }

    var limit: OverviewLimit? {
        if case .limit(let limit) = self { limit } else { nil }
    }
}

/// The sessions summary under the limits (OV8): how many are live, how much of the machine they use, and the heaviest.
struct OverviewSessions: Equatable {
    struct Heaviest: Equatable {
        let tool: AgentTool
        let label: String
        /// Percent of one core.
        let cpu: Int
    }

    let count: Int
    /// The cores' worth they use, summed from the sessions' CPU; `nil` when none could be measured.
    let cores: Double?
    let heaviest: Heaviest?

    init(_ sessions: [AgentSession]) {
        count = sessions.count
        let measured = sessions.compactMap { session in session.usage.cpuPercent.map { (session, $0) } }
        cores = measured.isEmpty ? nil : measured.reduce(0) { $0 + $1.1 } / 100
        heaviest = measured.max { $0.1 < $1.1 }.map { Heaviest(tool: $0.0.tool, label: $0.0.label, cpu: Int($0.1.rounded())) }
    }

    /// `1.3 cores`.
    var coresText: String? { cores.map { "\(ResourceFormat.decimal($0, digits: 1)) cores" } }

    /// `sessions · 1.3 cores` after the count.
    var rest: String {
        let noun = count == 1 ? "session" : "sessions"
        return [noun, coresText].compactMap { $0 }.joined(separator: " · ")
    }
}

/// The sentence that stands in for `Needs attention` when nothing does (OV1, SP24): generated from the data, never a claim the data
/// cannot back.
enum OverviewSentence {
    /// `Mac is fine.` first; then the agents' cores, and the first tool's shortest limit, each only when it is known.
    static func make(sessions: OverviewSessions?, limit: OverviewLimit?) -> VerdictLine {
        var runs = [VerdictRun.strong("Mac is fine.")]
        let cores = sessions.flatMap { $0.count > 0 ? $0.coresText : nil }
        if let cores { runs += [.plain(" Agents are using "), .strong(cores)] }
        if let limit {
            // A non-breaking hyphen keeps `5-hour` on one line.
            runs += [.plain(cores == nil ? " " : "; "), .plain("\(limit.tool.sentenceName)'s \(limit.window.replacing("-", with: "\u{2011}")) limit has "),
                     .strong("\(limit.percentLeft)% left")]
        }
        // `Mac is fine.` already ends its sentence.
        if runs.count > 1 { runs.append(.plain(".")) }
        return VerdictLine(runs)
    }
}

extension AgentTool {
    /// The name a sentence uses before `'s`.
    var sentenceName: String {
        switch self {
        case .claudeCode: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .openCode: "OpenCode"
        }
    }
}
