import SwiftUI

/// The frame Memory and CPU share (NL-U11, NL-U12): the header with `Since`, the range control and the page menu; a top row of two
/// cards, 150 pt tall, split 1.07 : 1; then the table beside its right card, taking the rest of the window's height so the table shows
/// the whole rows that fit (at most eleven, at least three; the page scrolls only under that). Each page brings its cards.
struct LookDetailPage<Usage: View, Breakdown: View, Table: View, Side: View>: View {
    let title: String
    let state: AppState
    let history: LookHistory
    /// The line the usage card draws, for `Since`.
    let measure: LookHistory.Measure
    /// The lower row's split: 1.743 : 1 on Memory, 2.11 : 1 on CPU.
    let lowerShare: CGFloat
    /// The table's footer height: CPU's `N processes` line; Memory has none.
    var footer: CGFloat = 0
    @ViewBuilder var usage: Usage
    @ViewBuilder var breakdown: Breakdown
    @ViewBuilder var table: Table
    @ViewBuilder var side: Side
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    LookPageHeader(title: title) {
                        EmptyView()
                    } controls: {
                        LookRefreshButton(state: state)
                        LookRangeHeader(state: state, history: history, measures: [measure])
                        LookPageMenu(items: [("Monitor Settings…", openMonitorSettings)])
                    }
                    LookColumns(shares: [Self.topShare, 1], spacing: LookFrame.gap) {
                        usage
                        breakdown
                    }
                    .frame(height: LookUsageCard<EmptyView>.height)
                    LookColumns(shares: [lowerShare, 1], spacing: LookFrame.columns) {
                        table
                        side
                    }
                    .frame(height: Self.lowerHeight(page: geometry.size.height, footer: footer))
                    .padding(.top, LookFrame.gap)
                }
                .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
            }
            .scrollIndicators(.automatic)
        }
        .lookSurface(.panel)
    }

    static var topShare: CGFloat { 1.07 }

    /// The lower row takes what the window leaves under the header and the top row, never less than a table of three rows and never
    /// more than one of eleven: at 1440 × 850 the space below stays empty (NL-U41).
    static func lowerHeight(page: CGFloat, footer: CGFloat) -> CGFloat {
        let above = LookPageHeader<EmptyView, EmptyView>.drawnHeight(Theme.LookSize.header) + LookUsageCard<EmptyView>.height + LookFrame.gap + LookFrame.bottom
        let least = LookTableLayout.height(rows: LookTableLayout.minimumRows, more: true, footer: footer)
        let most = LookTableLayout.height(rows: LookOverviewLayout.maxRows, more: true, footer: footer)
        return min(most, max(least, page - above))
    }

    /// `[I 10]`: the page menu's one item.
    private func openMonitorSettings() {
        SettingsRoute.shared.section = .monitor
        openSettings()
    }
}

/// A usage card's title (NL-F20, NL-F25): the name, and on Memory the pressure word small beside it with its dot; on CPU the state icon
/// while in a state.
struct LookUsageTitle: View {
    let title: String
    var pressure: Severity?
    var severity = Severity.normal

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.groupTitle, .title)).lineLimit(1)
            if let pressure {
                HStack(spacing: Theme.Space.s1) {
                    Circle().fill(Self.color(pressure)).frame(width: LookLegend.dot, height: LookLegend.dot)
                    Text(LookMemoryModel.word(pressure)).font(.scaled(.base, .value))
                }
                .foregroundStyle(Self.color(pressure))
                .padding(.leading, Theme.Space.s1)
            }
            LookStateIcon(severity: severity)
        }
    }

    /// `ok` green for Normal (`[I 30]`), else the state's colour.
    static func color(_ severity: Severity) -> Color { severity == .normal ? Theme.Look.ok : severity.lookInk }
}
