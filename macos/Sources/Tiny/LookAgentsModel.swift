import Foundation

// The Agents page's logic (LV-P1, LV-B4, LV-C4;
// the Agents section, owner items 16, 17, 20 and 36). Mock
// `nAgents` and `pageStatus`. Drawn by `LookAgentsPage`. A logic type: no view, so
// the native checks compile it.
//
// Public API
//   LookAgentsCounts(_ board)   working, idle and ended sessions as the summary's bar and legend read them, from the board's own rows
//   LookAgentsStatus.make       the toolbar's status after the name (LV-B4): one sentence from a state the page already knows
//   LookAgentsMenu              the page `⋯` items by title: `Turn off` and `Agents Settings…` (item 17)

/// The three counts of the summary's bar. They come from the Sessions model's rows, the same ones the panel lists, so the bar, the
/// legend and the rows cannot disagree (BM7).
struct LookAgentsCounts: Equatable {
    let working: Int
    let idle: Int
    let ended: Int

    init(working: Int, idle: Int, ended: Int) {
        self.working = working
        self.idle = idle
        self.ended = ended
    }

    /// Working sessions include those above one core: the pill counts them again in the row, the bar does not.
    init(_ board: AgentsBoardModel) {
        working = board.sessions.repos.reduce(0) { $0 + $1.working + $1.aboveOneCore }
        idle = board.sessions.repos.reduce(0) { $0 + $1.idle }
        ended = board.sessions.ended.count + board.sessions.moreEnded
    }

    var live: Int { working + idle }
    var spoken: String { "\(working) working, \(idle) idle, \(ended) ended" }
}

/// The Live sessions card's shape: one square per session, working first, then idle, then ended. At most `rows` rows of `perRow`
/// squares; past that the last place says `+N` for the sessions it leaves out. No session: three empty outlines.
enum LookAgentsSquares {
    enum Kind: Equatable { case working, idle, ended, empty }

    static let rows = 2
    static let emptyCount = 3

    /// The squares and the count the `+N` names (0: no `+N`).
    static func cells(_ counts: LookAgentsCounts, perRow: Int) -> (cells: [Kind], more: Int) {
        let all = Array(repeating: Kind.working, count: counts.working) + Array(repeating: .idle, count: counts.idle)
            + Array(repeating: .ended, count: counts.ended)
        if all.isEmpty { return (Array(repeating: .empty, count: emptyCount), 0) }
        let room = max(perRow, 1) * rows
        if all.count <= room { return (all, 0) }
        let shown = room - 1
        return (Array(all.prefix(shown)), all.count - shown)
    }

    /// How many squares of `side` with `gap` between them fit across `width`.
    static func perRow(width: Double, side: Double, gap: Double) -> Int {
        max(Int(((width + gap) / (side + gap)).rounded(.down)), 1)
    }
}

/// The page's status (LV-B4, owner item 36: the app's own words). The worst state wins: a window nearly spent, then a session above
/// one core, then a projected run-out; otherwise the page says it is fine, or says what it does not know.
enum LookAgentsStatus {
    static let off = "Agents are switched off"
    static let waiting = "Waiting for the next sample"
    static let noAgents = "No agents running"
    static let withinLimits = "All within limits"

    /// `board` is nil while every tool is off or the page is locked; `toolsOff` says which.
    static func make(_ board: AgentsBoardModel?, toolsOff: Bool) -> LookPageStatus? {
        if toolsOff { return LookPageStatus(.none, off) }
        guard let board, !board.locked else { return nil }
        if board.waiting { return LookPageStatus(.none, waiting) }
        let cards = board.limits.compactMap(\.card)
        if let low = cards.filter(\.isLow).min(by: { $0.percentLeft < $1.percentLeft }) {
            return LookPageStatus(.critical, "\(low.tool.displayName) limit nearly used")
        }
        if let card = board.card, card.warns { return LookPageStatus(.warning, "\(card.session.label) above one core") }
        if let sentence = board.verdict.sentence { return LookPageStatus(.warning, sentence.spoken) }
        if board.liveCount == 0 { return LookPageStatus(.none, noAgents) }
        // "All within limits" is a claim about limits: without a window read, the page only counts what runs.
        if !cards.isEmpty { return LookPageStatus(.ok, withinLimits) }
        return LookPageStatus(.none, board.liveCount == 1 ? "1 live session" : "\(board.liveCount) live sessions")
    }
}

/// The page `⋯` (owner item 17): `Turn off` for Claude Code's limits only while the tap is TinySift's own, and the way to the
/// Agents pane of Settings always.
enum LookAgentsMenu {
    static let turnOff = "Turn off Claude limits"
    static let settings = "Agents Settings…"

    /// Whether any limit window or tile offers `Turn off`.
    static func offersTurnOff(_ board: AgentsBoardModel?) -> Bool {
        board?.limits.contains { source in
            switch source {
            case .card(let card): card.removable
            case .tile(let tile): tile.removable
            }
        } ?? false
    }
}
