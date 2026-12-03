import SwiftUI

// The Agents page's limits (LV-P1, LV-C1, LV-C3, LV-C4, LV-C7;
// owner item 17 and contradiction C7). Mock,
// `nAgents` `.nag`: the right column, one entry per limit window with the tool's mark, the share left and a neutral bar; nothing at
// all but an empty box when no limit is read. Kept from the app, each in its limit card: the reset line as the card's second
// line, the run-out marker on the bar, and for a tool without figures the `Show Claude limits` / `Not now` offer, `Waiting` and
// `Unavailable`. A window at 10% left or less shows the state on its figure and its icon in red (C7: the same 10% is critical in
// `AttentionRules`); the bar keeps its neutral fill. `Turn off` lives in the page `⋯`.
//
// Public API
//   LookAgentsLimits(sources:act:)   the column of limit cards, tiles and, with none, the empty box

struct LookAgentsLimits: View {
    let sources: [AgentsLimitSource]
    var act: ((AgentLimitTile.Action) -> Void)?

    var body: some View {
        if sources.isEmpty {
            VStack(spacing: Theme.Space.s2) {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.icon(.large)).accessibilityHidden(true)
                Text("No limits read yet").font(.scaled(.base))
            }
            .foregroundStyle(Theme.Look.ink2)
            .frame(maxWidth: .infinity, minHeight: LookAgentsLayout.limitsEmptyHeight)
            .padding(Theme.Space.s3)
            .lookCard()
            .accessibilityElement(children: .combine)
        } else {
            VStack(spacing: LookFrame.gap) {
                ForEach(sources) { source in
                    switch source {
                    case .card(let card): LookAgentsLimitCard(card: card)
                    case .tile(let tile): LookAgentsLimitTile(limit: tile, act: act)
                    }
                }
            }
        }
    }
}

/// One limit window: the tool's mark and name with the window under it, what is left, the neutral bar with the run-out marker and
/// the reset line. One VoiceOver element that reads the whole sentence.
struct LookAgentsLimitCard: View {
    let card: AgentsLimitCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s2) {
                ToolLogo(tool: card.tool, size: Theme.LookSize.logo, brand: true).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(card.tool.displayName).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink)
                    Text(card.windowTitle).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                }
                .lineLimit(1)
                Spacer(minLength: Theme.Space.s2)
                if card.isLow { LookStateIcon(severity: .critical) }
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: String(card.percentLeft)).font(Theme.number(.subfigure)).foregroundStyle(figureTone)
                    Text(verbatim: AgentsLimitCardModel.figureUnit).font(.scaled(.base, .value)).foregroundStyle(card.isLow ? figureTone : Theme.Look.ink3)
                }
                .lineLimit(1).fixedSize()
            }
            LimitBar(leftShare: card.share, tool: card.tool, neutral: true, marker: card.runOut == nil ? nil : card.share, style: .card)
            Text(verbatim: card.say).font(.scaled(.caption)).numerals().foregroundStyle(card.runOut == nil ? Theme.Look.ink3 : Theme.Look.critical)
                .lineLimit(1).truncationMode(.tail).help(card.say)
            if let note = card.note {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Space.s3)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .lookCard()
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
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s2) {
                ToolLogo(tool: limit.tool, size: Theme.LookSize.logo, brand: true).accessibilityHidden(true)
                Text(limit.tool.displayName).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink)
            }
            content
            if let note = limit.note {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Theme.Space.s3)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .lookCard()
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
