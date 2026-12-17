
import Foundation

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
        if let hot = board.hotSession { return LookPageStatus(.warning, "\(hot.label) above one core") }
        if let sentence = board.verdict.sentence { return LookPageStatus(.warning, sentence.spoken) }
        if board.liveCount == 0 { return LookPageStatus(.none, noAgents) }
        // "All within limits" is a claim about limits: without a window read, the page only counts what runs.
        if !cards.isEmpty { return LookPageStatus(.ok, withinLimits) }
        return LookPageStatus(.none, board.liveCount == 1 ? "1 live session" : "\(board.liveCount) live sessions")
    }
}

