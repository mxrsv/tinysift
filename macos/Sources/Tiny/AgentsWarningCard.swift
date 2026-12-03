import SwiftUI
import TinyEngine

/// The one warning card (AG4, SP50): a session that stayed above one core for 5 minutes or more, full width, between the limit cards and
/// the Sessions panel. Its name opens the session's detail panel (PO3). It comes and goes with the page's 200 ms fade; there is no empty tile in
/// its place (SP45).
struct AgentsWarningCard: View {
    let card: AgentsWarningCardModel
    /// The session's panel is open: its name stays highlighted.
    let isOpen: Bool
    let open: () -> Void
    let quit: () -> Void
    let forceQuit: () -> Void

    private static var markSize: CGFloat { 32 }
    private static var treeRowHeight: CGFloat { 24 }
    private static var columnGap: CGFloat { 32 }
    /// An ended session's card keeps its place, dimmed; a tool's mark sits on a faint wash of its own colour.
    private static var endedOpacity: Double { 0.6 }
    private static var markWash: Double { 0.14 }

    var body: some View {
        StatsCard {
            HStack(alignment: .top, spacing: Self.columnGap) {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    Spacer(minLength: 0)
                    footer
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                tree.frame(maxWidth: .infinity)
            }
        }
        .opacity(card.phase == .ended ? Self.endedOpacity : 1)
        // The session's card: a click on it keeps that session's panel open.
        .keepsDetailPanelOpen()
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            ToolLogo(tool: card.session.tool, size: 18)
                .frame(width: Self.markSize, height: Self.markSize)
                .background(card.session.tool.tone.mark.opacity(Self.markWash), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.Hairline.border))
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(verbatim: card.session.label).font(.scaled(.lead)).lineLimit(1).truncationMode(.middle)
                    .background(isOpen ? Theme.Selection.pickRow : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .statsActivatable(cornerRadius: 5, action: open)
                    .accessibilityLabel(card.spoken).accessibilityHint("Opens the session")
                status
            }
            Spacer(minLength: Theme.Space.s2)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(verbatim: card.cpu).font(.scaled(.total, .title)).numerals().tracking(-0.75)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: "%").foregroundStyle(Theme.Look.ink2)
                    if !card.cpuMark.trail.isEmpty { Text(verbatim: card.cpuMark.trail).foregroundStyle(Theme.Look.ink3) }
                }
                .font(.scaled(.lead, weight: .semibold))
            }
            .lineLimit(1).fixedSize()
        }
    }

    /// The warning pill while the session is held over the line; plain words with a grey dot for a card its panel keeps.
    @ViewBuilder private var status: some View {
        if card.cpuWarns {
            StatusPill(card.status, symbol: "exclamationmark.triangle", tone: Theme.warning)
        } else {
            HStack(spacing: 7) {
                Circle().fill(Theme.textMuted).frame(width: 8, height: 8)
                Text(verbatim: card.status).foregroundStyle(Theme.Look.ink2)
            }
            .font(.scaled(.caption)).lineLimit(1)
        }
    }

    private var tree: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: card.session.tool.displayName)
                Spacer(minLength: 0)
                Text(verbatim: "CPU")
            }
            .font(.scaled(.micro)).foregroundStyle(Theme.textMuted).frame(height: 20)
            ForEach(card.tree.indices, id: \.self) { index in
                let row = card.tree[index]
                HStack {
                    Text(verbatim: row.name).fontWeight(row.depth == 0 ? .semibold : .regular)
                        .foregroundStyle(row.depth == 0 ? Theme.text : Theme.Look.ink2)
                        .padding(.leading, row.depth == 0 ? 0 : 12).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: Theme.Space.s2)
                    Text(verbatim: row.cpu).numerals().lineLimit(1)
                }
                .font(.scaled(.body)).frame(height: Self.treeRowHeight)
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            }
            if card.moreProcesses > 0 {
                Text(verbatim: "+\(card.moreProcesses) more").font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, minHeight: Self.treeRowHeight, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.s2) {
            ForEach(card.ports, id: \.self) { PortChip(port: $0) }
            Spacer(minLength: 0)
            if card.phase != .ended {
                let canQuit = !AgentsEnd.eligible([card.session]).isEmpty
                Button("Quit…", action: quit).buttonStyle(PillButtonStyle()).disabled(!canQuit)
                    .accessibilityLabel("Quit \(card.session.label)")
                Menu {
                    Button("Force Quit…", role: .destructive, action: forceQuit).disabled(!canQuit)
                } label: { MoreMenuLabel() }
                    .moreMenuStyle().accessibilityLabel("More actions for \(card.session.label)")
            }
        }
    }
}
