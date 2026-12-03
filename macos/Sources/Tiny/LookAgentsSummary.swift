import SwiftUI

// The Agents page's summary (LV-P1, LV-C1, LV-C2, LV-C5; owner item 18). Look v2 mock
// `nAgents` `.sum`: the label with its icon, the
// live count at hero size, a stepped bar of working, idle and ended sessions, and its legend. No card: the summary sits on the page,
// as the mock's. The bar and legend share their hover (`LookStackedBar`, `LookLegend`); the count and the three parts come from the
// Sessions model's rows (`LookAgentsCounts`), so the bar, the legend and the list cannot disagree.
//
// Public API
//   LookAgentsSummary(counts:total:unit:waiting:)   the block; `total` is the verdict's figure (`—` while the board waits)
//   LookAgentsLayout                                the page's measures, block-local (the mock's columns and rows)

/// The page's measures: the mock's `.nct` grid (a flexible column and one of 288), a session row at the tables' 34 pt, the column
/// widths of the Sessions list, and the least height of an empty box.
enum LookAgentsLayout {
    static let sideWidth: CGFloat = 288
    /// With Agent worktrees under the limits (development builds) the column is as wide as the card's rows need: tick, mark, branch,
    /// status and size.
    static let sideWidthWithWorktrees: CGFloat = 400
    static let rowHeight = Theme.LookSize.tableRow
    static let headerHeight = Theme.Space.s6 + Theme.Space.s1
    static let statusWidth: CGFloat = 132
    static let lastWidth: CGFloat = 84
    static let legendWidth: CGFloat = 264
    static let emptyHeight: CGFloat = 200
    static let limitsEmptyHeight: CGFloat = 150
    /// A repo row's tool marks: room for two side by side, so names align whatever the tools.
    static let marksWidth = Theme.LookSize.logo * 2 + Theme.Space.s1
}

struct LookAgentsSummary: View {
    let counts: LookAgentsCounts
    let total: String
    let unit: String
    let waiting: Bool
    @State private var lit: String?

    /// Working sessions take the Agents page's one data tone (`ReadingHue.agents`: the mock's `--work` while the tokens region is on),
    /// idle ones the neutral `idle`, ended ones the track (mock `--idle`, `--track`); no state colour, no blue (LV-C3, LV-C4).
    static var working: Color { ReadingHue.agents.color }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: StatsPagesSwitch.agentsSymbol).font(.icon(.small)).accessibilityHidden(true)
                    Text(Self.title(unit)).font(.scaled(.caption))
                }
                .foregroundStyle(Theme.Look.ink3)
                Text(total).font(Theme.number(.hero)).foregroundStyle(Theme.Look.ink).lineLimit(1)
            }
            bar
            LookLegend(items: items, lit: $lit).frame(maxWidth: LookAgentsLayout.legendWidth, alignment: .leading)
        }
        .padding(.leading, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.title(unit))
        .accessibilityValue(waiting ? "Waiting for the next sample" : "\(total), \(counts.spoken)")
    }

    /// `live sessions` → `Live sessions`.
    static func title(_ unit: String) -> String { unit.prefix(1).uppercased() + unit.dropFirst() }

    /// Waiting or nothing running: the whole bar is the track, as the mock's empty bar.
    @ViewBuilder private var bar: some View {
        let segments = self.segments
        Group {
            if segments.allSatisfy({ $0.share == 0 }) {
                RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.Look.track)
            } else {
                LookStackedBar(segments: segments, swatch: .dot, lit: $lit, gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
            }
        }
        .frame(height: Theme.LookSize.storageBar)
    }

    private var tones: [(name: String, count: Int, tone: Color)] {
        [("Working", counts.working, Self.working), ("Idle", counts.idle, Theme.Look.idle), ("Ended", counts.ended, Theme.Look.track)]
    }

    private var segments: [LookStackedBar.Segment] {
        let whole = Double(waiting ? 0 : counts.working + counts.idle + counts.ended)
        return tones.map { part in
            LookStackedBar.Segment(name: part.name, value: "\(part.count)", share: whole > 0 ? Double(part.count) / whole : 0, color: part.tone)
        }
    }

    private var items: [LookLegend.Item] {
        tones.map { LookLegend.Item(name: $0.name, value: waiting ? PopoverReadings.unavailable : "\($0.count)", color: $0.tone) }
    }
}
