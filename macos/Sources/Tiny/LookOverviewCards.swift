import SwiftUI

/// Overview's right column (NL-F14, NL-F15): Cleanup and Active Agents, drawn with the new look's shared blocks. The disk is the
/// Disk tile (`LookOverviewTiles`, NL-F13).

/// NL-F14, NL-F60 to NL-F66: read-only. The found total, the ticked categories with their sizes, and one button that
/// opens Smart Clean in every state. No tick box, no Clean, no Scan.
struct LookCleanupCard: View {
    let cleanup: LookCleanup
    var review: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                GlyphImage(AppState.Screen.smartClean.glyph, icon: .medium)
                Text("Cleanup").font(.scaled(.groupTitle, .title)).lineLimit(1).fixedSize()
                Spacer(minLength: 0)
                if cleanup.state == .found, let found = cleanup.found {
                    // Mock match, 2026-11-22; mock diff S14: the figure as plain text at the head's right (mock `.gh .num`,
                    // index.html:949); the words stay its VoiceOver label.
                    Text(found).font(.scaled(.base, .value)).numerals().lineLimit(1).fixedSize().accessibilityLabel("\(CleanSizeMark.spoken(written: found)) to clean")
                }
            }
            .frame(height: LookCleanupCard.headHeight)
            content
            // Mock Overview card, index.html:951: a `›` after the title.
            LookButton(title: LookCleanup.buttonTitle, symbol: "chevron.right", action: review)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Theme.Space.s2)
        }
        .padding(.horizontal, Theme.Space.s4).padding(.bottom, Theme.Space.s3)
        .lookCard()
    }

    @ViewBuilder private var content: some View {
        switch cleanup.state {
        case .notScanned(let line): note(line ?? "Not scanned yet")
        case .scanning(let soFar): note("Scanning… \(soFar) so far")
        case .failed: note("The scan did not finish.")
        case .stopped(let message, let line):
            VStack(alignment: .leading, spacing: 0) {
                note(message)
                if let line { note(line) }
            }
        case .cleaning: note("Cleaning…")
        case .nothing: note("Nothing to clean")
        case .found:
            // The rows are the ticked categories: a scan with nothing ticked says so (the card's button still opens Smart Clean).
            if cleanup.rows.isEmpty { note("Nothing selected") } else { VStack(spacing: 0) { ForEach(cleanup.rows) { row in rowView(row) } } }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).lineLimit(2).padding(.vertical, Theme.Space.s1)
    }

    private func rowView(_ row: LookCleanup.Row) -> some View {
        HStack(spacing: Theme.Space.s4) {
            // A category wears its tile; `+N more` is not one and keeps its symbol.
            Group {
                if row.id == LookCleanup.moreID {
                    Image(systemName: row.symbol).font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
                } else {
                    LookCategoryMark(category: row.id)
                }
            }
            .frame(width: Theme.LookSize.rowMark)
            Text(row.name).font(.scaled(.label, .text)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: Theme.Space.s2)
            MarkedFigureText(row.figure.measure, mark: row.figure.mark, quiet: Theme.Look.ink3).font(.scaled(.base)).numerals().lineLimit(1).fixedSize()
        }
        .frame(height: Theme.LookSize.cleanupRowLean)
        .accessibilityElement(children: .combine)
    }

    static let headHeight: CGFloat = 33
}

/// NL-F15, NL-F87: a row per running tool, its mark, name and sessions (with the window shown), and a bar with `N% left` only where a
/// limit is read.
struct LookAgentsCard: View {
    let agents: LookAgents
    /// Claude Code runs but no session of it is seen (`UnseenClaudeCheck`).
    var unseenClaude = false
    var setUp: () -> Void
    @Environment(\.reportProblem) private var reportProblem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: StatsPagesSwitch.nodesSymbol).font(.icon(.medium))
                Text("Active Agents").font(.scaled(.groupTitle, .title))
                Spacer(minLength: 0)
                if let working = agents.working { Text("\(working)").font(.scaled(.groupTitle)).numerals() }
            }
            .frame(height: LookAgentsCard.headHeight)
            if agents.rows.isEmpty, unseenClaude {
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    Text(Self.unseenClaudeLine).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
                    LookButton(title: Self.reportTitle, symbol: "chevron.right", action: reportProblem)
                }
                .padding(.vertical, Theme.Space.s1)
            } else if agents.rows.isEmpty {
                Text("No agents").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3).frame(height: Theme.LookSize.overviewAgentRow)
            }
            ForEach(agents.rows) { row in rowView(row) }
        }
        .padding(.horizontal, Theme.Space.s4).padding(.bottom, Theme.Space.s4)
        .lookCard()
    }

    private func rowView(_ row: LookAgents.Row) -> some View {
        HStack(spacing: LookAgentRow.spacing) {
            StatsRowIconView(icon: .agent(row.tool), size: Theme.LookSize.rowMark)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.tool.displayName).font(.scaled(.base)).lineLimit(1)
                Text(row.second).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            // Mock `.nag`, index.html:325: the name column takes what the bar and the figure leave (`minmax(0,1fr)`).
            .frame(minWidth: LookAgentRow.nameMinimum, idealWidth: LookAgentRow.nameWidth, maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            switch row.figure {
            case .left(let percent, let share, _, let severity):
                // Neutral whatever the state, which shows on the figure only (LV-C4, LV-C7).
                LookBar(share: share, color: severity == .normal ? Theme.Look.neutralMark : Theme.Look.ink2)
                    .frame(minWidth: LookAgentRow.barWidth, maxWidth: LookAgentRow.barWidth)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(percent)% left").font(.scaled(.base)).monospacedDigit().foregroundStyle(severity.lookInk).lineLimit(1)
                    if let window = row.window { Text(window).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1) }
                }
                .fixedSize()
            case .setUp:
                Spacer(minLength: 0)
                LookButton(title: "Set up", height: Theme.LookSize.smallControl, action: setUp)
            case .waiting:
                Spacer(minLength: 0)
                Text("Waiting for a reply").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            case .unavailable:
                Spacer(minLength: 0)
                Text("Unavailable").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            case .none:
                Spacer(minLength: 0)
            }
        }
        .frame(height: Theme.LookSize.overviewAgentRow)
        .accessibilityElement(children: .combine)
    }

    static let headHeight: CGFloat = 36.5
    static let unseenClaudeLine = "Claude Code is running, but TinySift can't see its sessions."
    static let reportTitle = "Report a Problem"
}
