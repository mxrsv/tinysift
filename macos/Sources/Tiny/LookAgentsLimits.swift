import SwiftUI

// The Agents page's limits (LV-C1, LV-C3, LV-C4, LV-C7; owner item 17 and contradiction C7; mock 2026-12-06 agents-page-axis, decision 2).
// One card per limit window in the top row (`LookAgentsTopRow`), in the frame the Live sessions card has: the tool's logo and name with
// the window under it, what is left, an 8 pt bar whose fill is that share (neutral, critical red at 10% left or less) over the hatched
// remainder, with the run-out marker, and the reset line as its footer (`Limit reached · resets …` at 0%). For a tool without figures
// the `Show Claude limits` / `Not now` offer, `Waiting` and `Unavailable`. A window at 10% left or less shows the state on its figure
// and its icon in red (C7: the same 10% is critical in `AttentionRules`). `Turn off` lives in the page `⋯`.
//
// Public API
//   LookAgentsLimitCard(card:)        one window
//   LookAgentsLimitTile(limit:act:)   a tool without figures
//   LookAgentsNoLimits()              the box while no limit is read

/// No limit is read yet: one box where the cards would be.
struct LookAgentsNoLimits: View {
    var body: some View {
        VStack(spacing: Theme.Space.s2) {
            Image(systemName: "gauge.with.dots.needle.33percent").font(.icon(.large)).accessibilityHidden(true)
            Text("No limits read yet").font(.scaled(.base))
        }
        .foregroundStyle(Theme.Look.ink2)
        .frame(maxWidth: .infinity, minHeight: LookAgentsLayout.limitsEmptyHeight)
        .padding(Theme.Space.s4)
        .frame(maxHeight: .infinity)
        .lookCard()
        .accessibilityElement(children: .combine)
    }
}

/// One limit window: the tool's mark and name with the window under it, what is left, the bar with the run-out marker and the reset
/// line. One VoiceOver element that reads the whole sentence.
struct LookAgentsLimitCard: View {
    let card: AgentsLimitCardModel

    var body: some View {
        LookAgentsTopCard(name: card.tool.displayName, line: card.windowTitle) {
            ToolLogo(tool: card.tool, size: LookAgentsLayout.tile, brand: true)
        } figure: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                if card.isLow { LookStateIcon(severity: .critical) }
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: String(card.percentLeft)).font(Theme.number(.subfigure)).foregroundStyle(figureTone)
                    Text(verbatim: AgentsLimitCardModel.figureUnit).font(.scaled(.base, .value)).foregroundStyle(card.isLow ? figureTone : Theme.Look.ink3)
                }
            }
            .lineLimit(1).fixedSize()
        } shape: {
            LimitBar(leftShare: card.share, tool: card.tool, low: card.isLow, neutral: true, marker: card.runOut == nil ? nil : card.share, style: .card)
        } footer: {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(verbatim: card.say).numerals().foregroundStyle(card.runOut == nil ? Theme.Look.ink3 : Theme.Look.critical)
                    .lineLimit(1).truncationMode(.tail).help(card.say)
                if let note = card.note { Text(note).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(card.spoken)
    }

    private var figureTone: Color { card.isLow ? Theme.Look.critical : Theme.Look.ink }
}

/// A tool whose limits are not figures yet: off (the offer), waiting for its next reply, or unreadable. It keeps the consent buttons
/// and the note of a failed change, in the place its card would be.
struct LookAgentsLimitTile: View {
    let limit: AgentLimitTile
    var act: ((AgentLimitTile.Action) -> Void)?

    var body: some View {
        LookAgentsTopCard(name: limit.tool.displayName, line: nil) {
            ToolLogo(tool: limit.tool, size: LookAgentsLayout.tile, brand: true)
        } figure: {
            EmptyView()
        } shape: {
            content
        } footer: {
            if let note = limit.note { Text(note).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(limit.spoken)
    }

    @ViewBuilder private var content: some View {
        switch limit.content {
        case .windows:
            EmptyView()
        case .unavailable:
            line("Unavailable")
        case .waiting:
            line("Waiting for \(limit.tool.displayName)'s next reply")
        case .offer(let collapsed, let hidesHints):
            if let act { offer(collapsed: collapsed, hidesHints: hidesHints, act: act) }
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
    }

    /// The one question TinySift asks before it touches Claude Code's settings (`ClaudeLimitsOffer`): after `Not now` only the button
    /// stays. Both buttons are quiet: the page's one filled button is its toolbar's, and this page has none (LV-B1).
    private func offer(collapsed: Bool, hidesHints: Bool, act: @escaping (AgentLimitTile.Action) -> Void) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if !collapsed { line(ClaudeLimitsOffer.question(hidesHints: hidesHints)) }
            HStack(spacing: Theme.Space.s2) {
                LookButton(title: "Show Claude limits") { act(.turnOn) }
                if !collapsed { LookButton(title: "Not now") { act(.notNow) } }
            }
        }
    }
}
