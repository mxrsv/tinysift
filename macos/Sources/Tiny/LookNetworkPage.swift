import SwiftUI
import TinyEngine

// The Network page: toolbar with traffic status and range (5m, 1h, 6h); Download and Upload as two lanes on one clock,
// each with its figure, peak and line chart, with gaps shown as seams. Drawn from values (`usage`, `record`) so scenes
// and the window share it.
//
// Public API
//   LookNetworkPage(usage:record:)     the page; the range is local and not kept (default 1h)
//   LookNetworkLayout.chartHeight(page:)   each lane's chart height

struct LookNetworkPage: View {
    let usage: FfiSystemUsage?
    let record: MachineRecord
    @State private var range = StatsRange.oneHour
    @Environment(\.appSettings) private var settings

    var body: some View {
        let unit = settings.networkUnit
        let model = LookNetworkModel(usage: usage, record: record, range: range, unit: unit)
        GeometryReader { geometry in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    LookPageToolbar(title: "Network", status: model.status) {
                        StatsRangeControl(selection: $range, height: LookToolbarLayout.control)
                    }
                    LookLaneChart(lanes: LookRegionLanes.network(model) { ResourceFormat.rate($0, unit: unit) }, axis: model.axis,
                                  chartHeight: LookNetworkLayout.chartHeight(page: geometry.size.height))
                        .padding(.leading, Theme.Space.s2)
                }
                .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom).lookContentCap()
            }
            .scrollIndicators(.automatic)
        }
        .lookSurface(.panel)
    }
}

enum LookNetworkLayout {
    /// The mock's lane height (`h: 236`); at the window's least the lanes shrink to `least` before the page scrolls.
    static let most: CGFloat = 236
    static let least: CGFloat = 90
    /// The labels under the lanes and the gap between the two lanes.
    static let axis = Theme.Space.s5
    static let between = Theme.Space.s3

    static func chartHeight(page: CGFloat) -> CGFloat {
        let room = page - LookToolbarLayout.drawn - LookFrame.bottom - axis - 2 * between
        return min(most, max(least, room / 2))
    }
}
