import Foundation

extension LimitWindowID {
    /// The history key of a window a tile names by its label. Labels come from `AgentLimitWindow.label(minutes:)`, which this inverts:
    /// `5-hour`, `Weekly`, `30-day` and `N min`; a label that is none of them has no key, so it gets no run-out rather than a wrong one.
    init?(tool: AgentTool, label: String) {
        let minutes: Int?
        switch label {
        case AgentLimitWindow.label(minutes: 300): minutes = 300
        case AgentLimitWindow.label(minutes: 10080): minutes = 10080
        case AgentLimitWindow.label(minutes: 43200): minutes = 43200
        default: minutes = label.hasSuffix(" min") ? Int(label.dropLast(4)) : nil
        }
        guard let minutes else { return nil }
        self.init(tool: tool, minutes: minutes)
    }
}

/// One limit window's card (AG3): the tool's logo and the window, what is left (red at 10% or less), the bar with a marker where use is
/// projected to run out, and one line under it.
struct AgentsLimitCardModel: Identifiable, Equatable {
    let tool: AgentTool
    /// `5-hour`, `Weekly`.
    let label: String
    /// 0 to 100 as the tool reports it, rounded to the figure shown.
    let percentLeft: Int
    /// The filled share of the bar: what is left, which is also where a projected run-out is marked.
    let share: Double
    let isLow: Bool
    /// Only with two or more readings in the window and use rising (DA4): otherwise no marker and no sentence.
    let runOut: LimitRunOut?
    /// `Out ~14:10 · resets 14:30`, or `Resets Mon 09:00`, with the reading's age once it is old enough to be doubted.
    let say: String
    /// The tool's tap is TinySift's own, so its first card offers `Turn off` (kept from `LimitTile`).
    let removable: Bool
    /// Why the last change to Claude's setup changed nothing: on the tool's first card, so a failed `Turn off` from the page `⋯` shows
    /// where the limits are, never nowhere.
    var note: String?

    var id: String { "\(tool.rawValue)-\(label)" }
    var windowTitle: String { "\(label) limit" }

    /// The figure's unit (BL12): `%`, without the word "left", which `spoken` keeps.
    static let figureUnit = "%"
    var spoken: String { "\(tool.displayName), \(windowTitle), \(percentLeft) percent left. \(say)" + (note.map { ". \($0)" } ?? "") }

    init(tool: AgentTool, window: AgentLimitWindow, runOut: LimitRunOut?, removable: Bool, now: Date, locale: Locale) {
        self.tool = tool
        label = window.label
        percentLeft = Int(window.percentText) ?? 0
        share = window.leftShare
        isLow = window.percentLeft <= AttentionRules.lowLimit
        self.runOut = runOut
        self.removable = removable
        let resets = window.resetsAt.map { OverviewLimit.clock($0, now: now, locale: locale) } ?? "in \(window.resetsIn)"
        // A window with nothing left says so first: its reset is when the tool works again.
        let line = runOut.map { "Out ~\(OverviewLimit.clock($0.runsOutAt, now: now, locale: locale)) · resets \(resets)" }
            ?? (percentLeft == 0 ? "Limit reached · resets \(resets)" : "Resets \(resets)")
        say = line + (window.age.map { " · \($0)" } ?? "")
    }
}

/// One cell of the limits row: a window's card, or the tile of a tool's consent and reading states (off, waiting, not updating,
/// unavailable), which keep working here (AG3).
enum AgentsLimitSource: Identifiable {
    case card(AgentsLimitCardModel)
    case tile(AgentLimitTile)

    var id: String {
        switch self {
        case .card(let card): card.id
        case .tile(let tile): "tile-\(tile.tool.rawValue)"
        }
    }

    var card: AgentsLimitCardModel? {
        if case .card(let card) = self { card } else { nil }
    }

    /// The top row's cards: every window of one tool in one group, in the order given, and each tile alone. A card per window left a
    /// tool with two windows pushing the row of three onto a second, mostly empty line.
    static func byTool(_ sources: [AgentsLimitSource]) -> [[AgentsLimitSource]] {
        sources.reduce(into: []) { groups, source in
            if let card = source.card, groups.last?.first?.card?.tool == card.tool {
                groups[groups.count - 1].append(source)
            } else {
                groups.append([source])
            }
        }
    }

    /// A tool with figures becomes one source per window; any other tile stays a tile. A window's run-out comes from `history`.
    static func sources(_ tiles: [AgentLimitTile], history: LimitHistory, now: Date, locale: Locale) -> [AgentsLimitSource] {
        tiles.flatMap { tile -> [AgentsLimitSource] in
            guard case .windows(let windows) = tile.content else { return [.tile(tile)] }
            return windows.enumerated().map { index, window in
                let runOut = LimitWindowID(tool: tile.tool, label: window.label).flatMap { history.runOut($0, at: now) }
                var card = AgentsLimitCardModel(tool: tile.tool, window: window, runOut: runOut, removable: tile.removable && index == 0,
                                                now: now, locale: locale)
                card.note = index == 0 ? tile.note : nil
                return .card(card)
            }
        }
    }
}

/// The verdict's one sentence while a limit is projected to run out before it resets (AG2): the earliest one, with the time and how
/// long before the reset. Never written without a projection.
enum AgentsRunwaySentence {
    static func make(_ sources: [AgentsLimitSource], now: Date, locale: Locale) -> VerdictLine? {
        let projected = sources.compactMap(\.card).compactMap { card in card.runOut.map { (card, $0) } }
        guard let (card, runOut) = projected.min(by: { $0.1.runsOutAt < $1.1.runsOutAt }) else { return nil }
        // A non-breaking hyphen keeps `5-hour` on one line.
        let window = card.label.replacing("-", with: "\u{2011}").lowercased()
        return VerdictLine([
            .plain("\(card.tool.displayName)’s \(window) limit runs out around "),
            .strong(OverviewLimit.clock(runOut.runsOutAt, now: now, locale: locale)), .plain(", "),
            .strong(early(runOut.earlyBy)), .plain(" before it resets."),
        ])
    }

    /// `20 minutes`, `1 minute`, `1h 20m`.
    static func early(_ seconds: TimeInterval) -> String {
        let minutes = max(Int((seconds / 60).rounded()), 1)
        if minutes < 60 { return "\(minutes) \(minutes == 1 ? "minute" : "minutes")" }
        return AgentsFormat.span(seconds)
    }
}
