import SwiftUI

// The Agents page's top row (mock 2026-12-06 agents-page-axis, decision 1): the Live sessions card and one card per tool's limits, equal
// cards in one row of three (one column while the repo panel is open). Every card has the same frame (`LookAgentsTopCard`): a 24 pt
// tile, the name and a quiet line under it, the key figure at the right, a shape, and a 12 pt footer. The Live sessions card's shape is
// one square per session, working, idle then ended, and its footer the legend; the count and the parts come from the Sessions model's
// rows (`LookAgentsCounts`), so the squares, the legend and the list cannot disagree.
//
// Public API
//   LookAgentsTopRow(counts:total:waiting:sources:compact:act:)   the row of cards
//   LookAgentsLayout                                              the page's measures, block-local

/// The page's measures: the Sessions list's columns and rows, the cards' tile and squares, the repo panel's width.
enum LookAgentsLayout {
    /// With Agent worktrees on (development builds) their card's column beside Sessions: tick, mark, branch, status and size.
    static let worktreesWidth: CGFloat = 400
    static let rowHeight = Theme.LookSize.tableRow
    static let headerHeight = Theme.Space.s6 + Theme.Space.s1
    /// A control's own hit area in a row: the expand chevron and the Review eye.
    static let hit: CGFloat = 32
    static let statusWidth: CGFloat = 176
    /// What the name and Status keep when the card is narrow, and the well width under which CPU · idle and RAM step aside.
    static let nameMinWidth: CGFloat = 120
    static let statusMinWidth: CGFloat = 132
    static let fullColumnsWidth: CGFloat = 580
    static let lastWidth: CGFloat = 84
    static let ramWidth: CGFloat = 72
    static let emptyHeight: CGFloat = 200
    static let limitsEmptyHeight: CGFloat = 96
    /// The cards' tile, and the Live sessions card's squares.
    static let tile = Theme.LookSize.sidebarTile
    static let square: CGFloat = 16
    /// The top row's cards per row, and with the panel open.
    static let cardColumns = 3
    /// The repo panel (mock `.panel`): narrower than the stats panel, so the list keeps its names beside it.
    static let panelWidth = Theme.LookSize.modalNarrow
}

/// The top row: the Live sessions card, then the limit cards and tiles, or the one box that says no limit is read yet (two columns wide).
struct LookAgentsTopRow: View {
    let counts: LookAgentsCounts
    let total: String
    let waiting: Bool
    let sources: [AgentsLimitSource]
    /// The repo panel is open: the cards stack in one column.
    let compact: Bool
    var act: ((AgentLimitTile.Action) -> Void)?

    private enum Item: Identifiable {
        /// One tool's windows, or one tile.
        case live, tool([AgentsLimitSource]), noLimits
        var id: String {
            switch self {
            case .live: "live"
            case .tool(let sources): sources.first?.id ?? ""
            case .noLimits: "none"
            }
        }
        var span: Int { if case .noLimits = self { 2 } else { 1 } }
    }

    var body: some View {
        let columns = compact ? 1 : LookAgentsLayout.cardColumns
        Grid(horizontalSpacing: LookFrame.gap, verticalSpacing: LookFrame.gap) {
            ForEach(Array(Self.rows(items, columns: columns).enumerated()), id: \.offset) { _, row in
                GridRow(alignment: .top) {
                    ForEach(row) { item in
                        card(item).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .gridCellColumns(min(item.span, columns))
                    }
                    // A short last row keeps its cards the width of the others.
                    let used = row.reduce(0) { $0 + min($1.span, columns) }
                    ForEach(0..<max(columns - used, 0), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                }
            }
        }
    }

    private var items: [Item] { [.live] + (sources.isEmpty ? [.noLimits] : AgentsLimitSource.byTool(sources).map(Item.tool)) }

    /// `items` cut into rows of `columns` places, an item taking its span.
    private static func rows(_ items: [Item], columns: Int) -> [[Item]] {
        var rows: [[Item]] = []
        var row: [Item] = []
        var used = 0
        for item in items {
            let span = min(item.span, columns)
            if used + span > columns { rows.append(row); row = []; used = 0 }
            row.append(item)
            used += span
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }

    @ViewBuilder private func card(_ item: Item) -> some View {
        switch item {
        case .live: LookAgentsLiveCard(counts: counts, total: total, waiting: waiting)
        case .tool(let sources):
            if case .tile(let tile) = sources.first {
                LookAgentsLimitTile(limit: tile, act: act)
            } else {
                LookAgentsLimitCard(windows: sources.compactMap(\.card))
            }
        case .noLimits: LookAgentsNoLimits()
        }
    }
}

/// The frame every top card shares: the tile, the name and its quiet line, the figure at the right, the shape and the footer.
struct LookAgentsTopCard<Tile: View, Figure: View, Shape: View, Footer: View>: View {
    let name: String
    let line: String?
    @ViewBuilder var tile: Tile
    @ViewBuilder var figure: Figure
    @ViewBuilder var shape: Shape
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .top, spacing: Theme.Space.s3) {
                tile.frame(width: LookAgentsLayout.tile, height: LookAgentsLayout.tile).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: name).font(.scaled(.base, .title)).foregroundStyle(Theme.Look.ink)
                    if let line { Text(verbatim: line).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
                }
                .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: Theme.Space.s2)
                figure
            }
            shape
            footer.font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
        }
        .padding(Theme.Space.s4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lookCard()
    }
}

/// Live sessions: the live count, one square per session (working, idle, ended in the dimmest tone; at most two rows, then `+N`) and
/// the legend. With nothing running, three empty outlines.
struct LookAgentsLiveCard: View {
    let counts: LookAgentsCounts
    let total: String
    let waiting: Bool
    @State private var width: CGFloat = 0

    /// Working sessions take the Agents page's one data tone (`ReadingHue.agents`), idle ones the neutral `idle`, ended ones the track.
    static var working: Color { ReadingHue.agents.color }
    static let title = "Live sessions"

    var body: some View {
        LookAgentsTopCard(name: Self.title, line: "Right now") {
            LookCategoryTile(symbol: StatsPagesSwitch.agentsSymbol, size: LookAgentsLayout.tile, radius: Theme.Radius.row)
        } figure: {
            Text(verbatim: total).font(Theme.number(.subfigure)).foregroundStyle(Theme.Look.ink).lineLimit(1).fixedSize()
        } shape: {
            squares
        } footer: {
            LookLegend(items: items, packed: true, summary: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.title)
        .accessibilityValue(waiting ? "Waiting for the next sample" : "\(total), \(counts.spoken)")
    }

    private var squares: some View {
        let gap = Theme.Space.s1
        let side = LookAgentsLayout.square
        let perRow = LookAgentsSquares.perRow(width: width, side: side, gap: gap)
        let layout = LookAgentsSquares.cells(waiting ? LookAgentsCounts(working: 0, idle: 0, ended: 0) : counts, perRow: perRow)
        return LookPackedRows(spacing: gap, lineSpacing: gap) {
            ForEach(Array(layout.cells.enumerated()), id: \.offset) { _, kind in square(kind) }
            if layout.more > 0 {
                Text(verbatim: "+\(layout.more)").font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.ink3).numerals()
                    .frame(height: side).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { GeometryReader { proxy in Color.clear.onAppear { width = proxy.size.width }.onChange(of: proxy.size.width) { width = $1 } } }
    }

    @ViewBuilder private func square(_ kind: LookAgentsSquares.Kind) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.small)
        let side = LookAgentsLayout.square
        switch kind {
        case .working: shape.fill(Self.working).frame(width: side, height: side)
        case .idle: shape.fill(Theme.Look.idle).frame(width: side, height: side)
        case .ended: shape.fill(Theme.Look.track).frame(width: side, height: side)
        case .empty: shape.strokeBorder(Theme.Look.border).frame(width: side, height: side)
        }
    }

    private var items: [LookLegend.Item] {
        [("Working", counts.working, Self.working), ("Idle", counts.idle, Theme.Look.idle), ("Ended", counts.ended, Theme.Look.track)].map {
            LookLegend.Item(name: $0.0, value: waiting ? PopoverReadings.unavailable : "\($0.1)", color: $0.2)
        }
    }
}
