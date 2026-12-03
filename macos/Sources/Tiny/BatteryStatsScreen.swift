import SwiftUI

/// The Battery screen of the menu bar release: a battery picture beside the level over time, and the apps using the most energy
/// since the Battery screen was last shown. Its figures come from the shared battery layer (`BatteryPage`, `BatteryApps`), which the
/// popover uses too.
struct BatteryStatsScreen: View {
    let state: AppState

    var body: some View {
        BatteryStatsPage(headline: state.batteryHeadline, drain: state.batteryDrain, record: state.machine?.record ?? MachineRecord(),
                         apps: state.batteryWindowApps, table: ResourceTable(state: state), actions: state.actions,
                         sampledAt: state.sampledAt, opened: state.groupSelection, listError: state.listError)
    }
}

/// Battery drawn from values, so scenes and the live screen share it. Without the app list (`apps` is `.hidden`) the top row fills
/// the screen and nothing is ranked.
struct BatteryStatsPage: View {
    let headline: BatteryHeadline?
    let drain: BatteryDrain
    let record: MachineRecord
    let apps: BatteryApps
    let table: ResourceTable
    let actions: ActionState
    let sampledAt: Date?
    var opened: String?
    var listError: String?
    @State var range = StatsRange.oneHour

    private static let topHeight: CGFloat = 214
    private static let pictureWidth: CGFloat = 272, compactPictureHeight: CGFloat = 176

    var body: some View {
        let facts = BatteryFacts(headline: headline, drain: drain)
        let chart = MachineChartModel(record: record, range: range, measure: .battery)
        StatsPageViewport { compact in
            VStack(spacing: Theme.Space.s3) {
                let layout = compact ? AnyLayout(VStackLayout(spacing: Theme.Space.s3)) : AnyLayout(HStackLayout(spacing: Theme.Space.s3))
                layout {
                    BatteryPictureTile(headline: headline)
                        .frame(width: compact ? nil : Self.pictureWidth, height: compact ? Self.compactPictureHeight : nil)
                    chartTile(facts: facts, chart: chart, compact: compact)
                }
                .frame(height: apps.drawsList ? (compact ? nil : Self.topHeight) : nil)
                if apps.drawsList {
                    ResourceTableView(page: .battery, table: table.ranked(by: apps.rows), actions: actions, sampledAt: sampledAt, opened: opened,
                                      listError: listError, emptyNote: apps.listNote, pending: apps.isPending)
                }
            }
        }
        .readingHue(.battery(low: headline?.isLow == true))
    }

    private func chartTile(facts: BatteryFacts, chart: MachineChartModel, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            header(facts)
            MachineChart(model: chart, top: 100, scale: ["0", "50%", "100%"], name: "Battery", range: range, format: ResourceFormat.percent)
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, minHeight: compact ? Self.topHeight : nil, maxHeight: compact ? Self.topHeight : .infinity)
        .statsSurface()
    }

    private func header(_ facts: BatteryFacts) -> some View {
        HStack(spacing: 22) {
            BatteryFact(label: facts.timeKey, value: facts.timeText, low: facts.isLow)
            if let drain = facts.drain { BatteryFact(label: "Drain", value: drain) }
            Spacer(minLength: 0)
            StatsRangeControl(selection: $range)
        }
        .foregroundStyle(Theme.text)
    }
}
