import SwiftUI

/// The Sessions panel's measures, the mock's: the empty panel's least height, a row and its last column, the `more ended` line, an
/// ended row's dimming.
private enum AgentsSessionsMetrics {
    static let emptyMinimumHeight: CGFloat = 60
    static let rowHeight: CGFloat = 30
    static let lastColumnWidth: CGFloat = 56
    /// A repo row opens with the logo of each tool in it: two marks side by side at most, in a slot of that width so names align.
    static let markSize: CGFloat = 14
    static let markGap: CGFloat = 3
    static let marksWidth: CGFloat = markSize * 2 + markGap
    static let moreEndedHeight: CGFloat = 28
    static let endedOpacity = 0.7
    static let columns = 2
    static let columnGap: CGFloat = 36
}

/// The Sessions panel (AG5, SP45): `about X GB back` and `End idle sessions…` in its header, then one row per repo, two to a line, in
/// the held order, and the ended sessions after them, dimmed. A repo row opens its detail panel; a change of state only changes the row's
/// words, in place and at once (SP52). Rows never expand (SP37).
struct AgentsSessionsPanel: View {
    let model: AgentsSessionsModel
    let waiting: Bool
    let endIdle: () -> Void
    /// The repo whose panel is open: its row stays highlighted.
    let isOpen: (AgentsSessionRow) -> Bool
    let open: (AgentsSessionRow) -> Void
    /// Beside Agent worktrees the panel takes the row's height and its rows scroll inside it; alone it is as tall as its rows.
    var fills = false

    var body: some View {
        StatsCard {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                HStack(spacing: Theme.Space.s3) {
                    StatsLabelChip(text: "Sessions")
                    Spacer(minLength: 0)
                    if let back = model.back {
                        Text(verbatim: back).font(.scaled(.caption)).monospacedDigit().foregroundStyle(Theme.Look.ink2)
                    }
                    Button("End idle sessions…", action: endIdle).buttonStyle(PillButtonStyle()).disabled(!model.canEnd)
                }
                if model.cells.isEmpty {
                    Text(verbatim: waiting ? "" : "No sessions").font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                        .frame(maxWidth: .infinity, minHeight: AgentsSessionsMetrics.emptyMinimumHeight)
                } else if fills {
                    ScrollView(.vertical) { grid }.scrollBounceBehavior(.basedOnSize)
                } else {
                    grid
                }
            }
            .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
        }
        .fixedSize(horizontal: false, vertical: !fills)
    }

    /// Row by row, as the mock's grid fills: the first repo and the second share a line.
    private var grid: some View {
        let cells = model.cells, columns = AgentsSessionsMetrics.columns
        let rows = stride(from: 0, to: cells.count, by: columns).map { Array(cells[$0..<min($0 + columns, cells.count)]) }
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: AgentsSessionsMetrics.columnGap) {
                    ForEach(0..<columns, id: \.self) { column in
                        if rows[row].indices.contains(column) { cell(rows[row][column]) } else {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
                .overlay(alignment: .top) { if row > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) } }
            }
            if model.moreEnded > 0 {
                Text(verbatim: "+\(model.moreEnded) more ended").font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, minHeight: AgentsSessionsMetrics.moreEndedHeight, alignment: .trailing)
            }
        }
    }

    @ViewBuilder private func cell(_ cell: AgentsSessionCell) -> some View {
        switch cell {
        case .repo(let row):
            AgentsSessionRowView(row: row, isOpen: isOpen(row), open: { open(row) }).quitDraggable(.repo(row.id))
        case .ended(let row): AgentsEndedRowView(row: row)
        }
    }
}

private struct AgentsSessionRowView: View {
    /// Agents' orchid on its page (AG8).
    @Environment(\.readingHue) private var hue
    let row: AgentsSessionRow
    let isOpen: Bool
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            HStack(spacing: AgentsSessionsMetrics.markGap) {
                ForEach(row.tools, id: \.self) { ToolLogo(tool: $0, size: AgentsSessionsMetrics.markSize, brand: true) }
            }
            .frame(width: AgentsSessionsMetrics.marksWidth, alignment: .leading).opacity(row.dimmed ? 0.7 : 1).accessibilityHidden(true)
            Text(verbatim: row.name).font(.scaled(.body, weight: row.dimmed ? .medium : .semibold)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(row.dimmed ? Theme.Look.ink2 : Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            words
            Text(verbatim: row.lastText).font(.scaled(.caption, weight: row.dimmed ? .regular : .semibold)).monospacedDigit()
                .foregroundStyle(row.dimmed ? Theme.textMuted : Theme.text).lineLimit(1)
                .frame(width: AgentsSessionsMetrics.lastColumnWidth, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Space.s1)
        .frame(height: AgentsSessionsMetrics.rowHeight)
        .background(hovering || isOpen ? (isOpen ? Theme.Selection.pickRow : Theme.Soft.hover) : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.row, action: open)
        .keepsDetailPanelOpen()
        .accessibilityElement(children: .ignore).accessibilityLabel(row.spoken)
        .accessibilityAddTraits(isOpen ? [.isSelected, .isButton] : .isButton)
        .accessibilityAction(.default, open)
    }

    /// The warning pill for sessions above one core, then the counts: a dot leads a repo with a working session.
    private var words: some View {
        HStack(spacing: 6) {
            if let pill = row.pillText { StatusPill(pill, symbol: "exclamationmark.triangle", tone: Theme.warning) }
            if !row.words.isEmpty {
                if row.working > 0 { Circle().fill(hue.data).frame(width: 7, height: 7) }
                Text(verbatim: row.words).font(.scaled(.caption)).foregroundStyle(row.dimmed ? Theme.textMuted : Theme.text).lineLimit(1)
            }
        }
        .fixedSize()
    }
}

private struct AgentsEndedRowView: View {
    let row: AgentsEndedRow

    var body: some View {
        HStack(spacing: 9) {
            Text(verbatim: row.name).font(.scaled(.body)).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "ended").font(.scaled(.caption)).lineLimit(1)
            Text(verbatim: row.when).font(.scaled(.caption)).monospacedDigit().lineLimit(1)
                .frame(width: AgentsSessionsMetrics.lastColumnWidth, alignment: .trailing)
        }
        .foregroundStyle(Theme.textMuted)
        .padding(.horizontal, Theme.Space.s1).frame(height: AgentsSessionsMetrics.rowHeight)
        .opacity(AgentsSessionsMetrics.endedOpacity)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(row.name), ended \(row.when)")
    }
}
