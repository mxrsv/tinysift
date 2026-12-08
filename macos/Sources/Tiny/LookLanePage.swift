import SwiftUI

// The frame CPU and Memory share in look v2 (LV-P1, LV-B1, LV-B4, LV-O3;
// items 3, 4, 6 and 13). Mock, `nCpu` and `nMemory`: the
// page's toolbar (name and status, `Since` and the range, the page `⋯`), then two columns. At the left one big lane on its time axis with
// the process table under it; at the right the Breakdown and a second card. No filled button: these pages only show. Each page brings its
// lane, table and right column.
//
// Public API
//   LookLanePage(title:status:menu:lowerShare:controls:lane:table:right:)   the frame; the table takes the height the window leaves
//   LookLaneLayout.menu(openSettings:)                                      the page `⋯`: Open in Activity Monitor, Monitor Settings…
//   LookLaneLayout.chartHeight, .laneHeight, .tableHeight(page:)            the lane's chart and block, and the table's height

struct LookLanePage<Status: View, Controls: View, Lane: View, Table: View, Right: View>: View {
    let title: String
    var menu: [LookMenuItem] = []
    /// The table's width against the right column's: 2.11 : 1 on CPU, 1.743 : 1 on Memory.
    let lowerShare: CGFloat
    @ViewBuilder var status: Status
    @ViewBuilder var controls: Controls
    @ViewBuilder var lane: Lane
    @ViewBuilder var table: Table
    @ViewBuilder var right: Right

    var body: some View {
        GeometryReader { geometry in
            // The toolbar stays above the scroll, as Agents' does: the range and the `⋯` never scroll away. The sizes still read the
            // whole page, whose height holds the toolbar.
            VStack(alignment: .leading, spacing: 0) {
                LookPageToolbar(title: title, menu: menu) { status } controls: { controls }
                    .padding(.horizontal, LookFrame.side).lookContentCap()
                ScrollView(.vertical) {
                    LookColumns(shares: [lowerShare, 1], spacing: LookFrame.columns) {
                        VStack(alignment: .leading, spacing: LookFrame.gap) {
                            lane.padding(.leading, Theme.Space.s2).frame(height: LookLaneLayout.laneHeight, alignment: .top)
                            table.frame(height: LookLaneLayout.tableHeight(page: geometry.size.height))
                        }
                        VStack(spacing: LookFrame.gap) { right }
                    }
                    .frame(height: LookLaneLayout.columnsHeight(page: geometry.size.height))
                    .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom).lookContentCap()
                }
                .scrollIndicators(.automatic)
            }
        }
        .lookSurface(.panel)
    }
}

extension LookLanePage where Status == LookStatusLine {
    init(title: String, status: LookPageStatus?, menu: [LookMenuItem] = [], lowerShare: CGFloat,
         @ViewBuilder controls: () -> Controls, @ViewBuilder lane: () -> Lane,
         @ViewBuilder table: () -> Table, @ViewBuilder right: () -> Right) {
        self.title = title
        self.menu = menu
        self.lowerShare = lowerShare
        self.status = LookStatusLine(status: status)
        self.controls = controls()
        self.lane = lane()
        self.table = table()
        self.right = right()
    }
}

/// The frame's heights and its `⋯`, apart from the generic view so a caller and the checks name them without its parameters.
enum LookLaneLayout {
    /// The big lane's chart (mock `bigLane` `h: 104`) and the time labels under it.
    static let chartHeight: CGFloat = 104
    static let laneHeight = chartHeight + Theme.Space.s3 + Theme.Space.s5

    /// The table takes what the window leaves under the toolbar and the lane, never less than three rows with `N more` and never more
    /// than eleven: in a tall, wide window the space below stays empty.
    static func tableHeight(page: CGFloat) -> CGFloat {
        let above = LookToolbarLayout.drawn + laneHeight + LookFrame.gap + LookFrame.bottom
        let least = LookTableLayout.height(rows: LookTableLayout.minimumRows, more: true, footer: 0)
        let most = LookTableLayout.height(rows: LookOverviewLayout.maxRows, more: true, footer: 0)
        return min(most, max(least, page - above))
    }

    static func columnsHeight(page: CGFloat) -> CGFloat { laneHeight + LookFrame.gap + tableHeight(page: page) }

    /// The page `⋯` (owner batch item 6): Activity Monitor, and Monitor's settings under the app's own name for the item.
    @MainActor static func menu(openSettings: @escaping () -> Void) -> [LookMenuItem] {
        [LookMenuItem(title: "Open in Activity Monitor") { LookActivityMonitor.open() },
         LookMenuItem(title: "Monitor Settings…") {
             SettingsRoute.shared.section = .monitor
             openSettings()
         }]
    }
}
