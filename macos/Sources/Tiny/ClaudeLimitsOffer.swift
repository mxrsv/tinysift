import SwiftUI

/// The one question TinySift asks before it touches Claude Code's settings. After `Not now` only the button stays. A user
/// with no status line is told that Claude Code hides its footer hints, `esc to interrupt` among them, once one is set.
struct ClaudeLimitsOffer: View {
    let collapsed: Bool
    let hidesHints: Bool
    let act: (AgentLimitTile.Action) -> Void

    /// The question, for the Agents page's look v2 tile too (`LookAgentsLimitTile`): one text, two skins.
    static func question(hidesHints: Bool) -> String {
        hidesHints
            ? "Show your 5-hour and weekly limits. TinySift adds a small status line to Claude Code and saves four numbers, never your chats. Claude Code then hides its footer hints, such as esc to interrupt, while a status line is set."
            : "Show your 5-hour and weekly limits. TinySift adds a small step to Claude Code's status line, keeps yours working, and saves four numbers, never your chats."
    }

    private var question: String { Self.question(hidesHints: hidesHints) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if !collapsed {
                Text(question).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.Space.s2) {
                Button("Show Claude limits") { act(.turnOn) }.buttonStyle(PillButtonStyle(tone: .primary))
                if !collapsed { Button("Not now") { act(.notNow) }.buttonStyle(PillButtonStyle(tone: .secondary)) }
            }
        }
        .padding(.horizontal, 6).padding(.vertical, Theme.Space.s1)
    }
}
