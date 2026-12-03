import SwiftUI
import TinyEngine

/// The Battery page: the cell with the level and the power state, and under it the apps that spent the most CPU energy since the
/// popover was last opened. Rank only, no watts and no share of the battery (R9). The list area keeps one height, so the cell does
/// not move when the apps arrive.
struct PopoverBatteryPage: View {
    let readings: PopoverReadings
    let actions: PopoverActions

    private static let cell = CGSize(width: 236, height: 96)
    private static let scopeHeight: CGFloat = 14
    private static var listHeight: CGFloat { 1 + 9 + scopeHeight + 4 + CGFloat(PopoverReadings.appRows) * PopoverRow<EmptyView>.height }

    var body: some View {
        let list = readings.batteryList
        VStack(spacing: 0) {
            hero.frame(maxWidth: .infinity, maxHeight: .infinity)
            if list != .noList {
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 9)
                    content(of: list)
                }
                .frame(maxWidth: .infinity, minHeight: Self.listHeight, maxHeight: Self.listHeight, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hero: some View {
        VStack(spacing: 10) {
            BatteryCell(headline: readings.battery, size: Self.cell, outerRadius: 22)
            BatteryStateLine(headline: readings.battery, words: readings.battery?.line)
        }
        .padding(.bottom, Theme.Space.s3)
    }

    @ViewBuilder private func content(of list: PopoverBatteryList) -> some View {
        switch list {
        case .noList, .blank:
            EmptyView()
        case .note(let text):
            Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).padding(.top, 6)
        case .rows(let rows):
            Text(BatteryApps.Surface.popover.scope).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                .frame(height: Self.scopeHeight).padding(.bottom, Theme.Space.s1).accessibilityHidden(true)
            ForEach(rows) { row in
                PopoverRow(icon: Self.icon(of: row), name: row.name,
                           label: "\(row.name), \(Int((row.ratio * 100).rounded()))% of the top app", open: { open(row) }) {
                    MeterBar(fraction: row.ratio).frame(width: 64)
                }
            }
        }
    }

    /// A session shows its tool's `>_` mark, an app its own icon, a background process nothing.
    static func icon(of row: BatteryAppRow) -> StatsRowIcon {
        if let tool = row.tool { return .agent(tool) }
        if let source = row.icon { return .item(source) }
        return .none
    }

    /// An app opens Battery in the window and asks for its row; the row is chosen once the window's own ranking lists it, after
    /// its first `BatteryPage.minimumWindow`, and never if it spent nothing since. A session opens Agents on it.
    private func open(_ row: BatteryAppRow) {
        switch row.id {
        case .group(let id): actions.openApp(id, .battery)
        case .session(let id): actions.openSession(id)
        case .agents: actions.open(.battery)
        }
    }
}
