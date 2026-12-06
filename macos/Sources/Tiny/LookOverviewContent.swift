import SwiftUI

// The Overview page (LV-O1 to LV-O3, LV-B1, LV-B4, LV-C7; task 08;
// function list, the Overview section and owner items 1 to 10, 13 and 36). Mock
// `nOverview`: the page toolbar with the attention status as its button, the range control and `⋯`; then two
// columns. Left, flexible: CPU and Memory as two lanes on one time axis (no cards; no Network lane since HN3), then Top Processes.
// Right, 288 pt: Storage (the Disk figure lives here), Cleanup (Smart Clean's ticked categories) and Active Agents. The page has no filled
// button (LV-B1: it only shows). `LookOverviewPage` owns the detail panel, the Drop to quit zone and its tasks.
//
// Public API
//   LookOverviewContent(state:model:phase:cleanup:page:rows:openMonitorSettings:table:)   the toolbar and the columns
//   LookOverviewGridLayout                                                                      the page's measures, block-local

/// The mock's `.nct` grid: a flexible column and one of 288.
enum LookOverviewGridLayout {
    static let sideWidth: CGFloat = 288
    /// The lanes' charts (mock `.lanes`, 60 pt).
    static let chartHeight: CGFloat = 60
    /// Before the lanes are measured: two charts, their gaps and the axis.
    static let lanesEstimate: CGFloat = 2 * chartHeight + 2 * Theme.Space.s3 + Theme.Space.s6

    /// The table's height in a page `page` tall with `above` taken by the toolbar, the lanes and the margins: what is left, never less
    /// than three rows and `N more`, never more than eleven rows or than its rows need. It has no footer: `Open in Activity Monitor`
    /// lives in the page `⋯` and the count in the card's head (items 5 and 6).
    static func tableHeight(page: CGFloat, above: CGFloat, rows: Int) -> CGFloat {
        let least = LookTableLayout.height(rows: LookTableLayout.minimumRows, more: true, footer: 0)
        let shown = min(LookOverviewLayout.maxRows, max(rows, LookTableLayout.minimumRows))
        let most = LookTableLayout.height(rows: shown, more: rows > shown, footer: 0)
        return min(most, max(least, page - above))
    }
}

struct LookOverviewContent<Table: View>: View {
    let state: AppState
    /// The height the window gives the page (the panel under its titlebar).
    let page: CGFloat
    /// How many rows the table holds, for its height.
    let rows: Int
    let openMonitorSettings: () -> Void
    @ViewBuilder let table: Table
    @State private var lanesHeight = LookOverviewGridLayout.lanesEstimate

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LookOverviewToolbar(state: state, openMonitorSettings: openMonitorSettings)
                .padding(.horizontal, LookFrame.side).lookContentCap()
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: LookFrame.columns) {
                    VStack(alignment: .leading, spacing: LookFrame.gap) {
                        LookOverviewLanesView(state: state)
                            .padding(.leading, Theme.Space.s2)
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { lanesHeight = $0 }
                        table.frame(minHeight: LookOverviewGridLayout.tableHeight(page: page, above: above, rows: rows))
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                    LookOverviewSideColumn(state: state)
                        .frame(width: LookOverviewGridLayout.sideWidth, alignment: .top)
                }
                .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom).lookContentCap()
            }
            .scrollIndicators(.automatic).scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// What the toolbar and the page's margins take above the table: the lanes sit over it in the left column.
    private var above: CGFloat { LookToolbarLayout.drawn + lanesHeight + LookFrame.gap + LookFrame.bottom }
}

private struct LookOverviewToolbar: View {
    let state: AppState
    let openMonitorSettings: () -> Void

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let phase: OverviewPhase = state.systemUsage != nil ? .ready : state.sampledAt == nil && state.listError == nil ? .connecting : .unavailable
        let attention = LookAttention(OverviewBoardModel.attention(state.overviewAttentionInputs(now: now), locked: false))
        let action: (() -> Void)? = attention.first.map { first in { state.performOverview(first.action) } }
        let menu = [LookMenuItem(title: "Open in Activity Monitor") { LookActivityMonitor.open() },
                    LookMenuItem(title: "Monitor Settings…", action: openMonitorSettings)]
        LookPageToolbar(title: AppState.Screen.overview.title, status: LookOverviewStatus.make(attention: attention, phase: phase),
                        statusAction: action, menu: menu) {
            LookOverviewLiveRange(state: state)
        }
    }
}

private struct LookOverviewLiveRange: View {
    let state: AppState

    var body: some View {
        let history = state.machine?.lookHistory() ?? LookHistory(MachineRecord(), day: LookDayRecord())
        LookOverviewRange(state: state, history: history)
    }
}

private struct LookOverviewLanesView: View {
    let state: AppState

    var body: some View {
        let usage = state.systemUsage
        let totalBytes = usage?.memoryTotalBytes ?? 0
        let cached = state.machine?.overviewLanes(range: state.lookRange, totalBytes: totalBytes)
            ?? (cpu: LookLine.empty, memory: LookLine.empty, axis: [])
        let cpu = LookOverviewModel.cpu(usage, line: cached.cpu)
        let memory = LookOverviewModel.memory(usage, line: cached.memory)
        LookLaneChart(lanes: LookOverviewLanes.make(cpu: cpu, memory: memory, openCPU: { state.screen = .cpu }, openMemory: { state.screen = .memory }),
                      axis: cached.axis, chartHeight: LookOverviewGridLayout.chartHeight)
    }
}

private struct LookOverviewSideColumn: View {
    let state: AppState

    var body: some View {
        // Reads only Storage, Cleanup, and Agents state so 2 s `systemUsage` and 10 s history ticks do not invalidate this column.
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let disk = state.storage.diskCapacity ?? state.machine?.disk
        let apps = LookStorage.appsBytes(state.uninstall.apps) ?? state.lookStorage.savedAppsBytes
        let storage = disk.flatMap { LookStorage($0, apps: apps, system: state.lookStorage.systemBytes) }
        let diskSeverity: Severity = if let disk, disk.totalBytes > 0 {
            Severity.disk(usedBytes: disk.totalBytes - min(disk.availableBytes, disk.totalBytes), totalBytes: disk.totalBytes)
        } else {
            .normal
        }
        let sessions = state.readsAgents ? state.agentSessions : []
        let limits = state.agentLimits.tiles(at: now, offerCollapsed: state.claudeOfferCollapsed, note: state.claudeLimitsError)
        let agents = LookAgents(sessions: sessions, tiles: limits, working: state.workingAgentIDs)
        VStack(spacing: LookFrame.gap) {
            LookOverviewStorage(storage: storage, severity: diskSeverity, collecting: state.awaitsDiskReading)
            LookCleanupCard(cleanup: LookCleanup(clean: state.clean, now: now)) { state.openCleanReview() }
            LookAgentsCard(agents: agents) { state.openAgents(.limits) }
        }
    }
}

/// `Since HH:MM` in quiet text left of the range control, only while the history is shorter than the picked range (owner item 3).
struct LookOverviewRange: View {
    let state: AppState
    let history: LookHistory

    var body: some View {
        if let since = history.since(for: state.lookRange, measures: LookOverviewModel.lanes) {
            Text("Since \(since.formatted(date: .omitted, time: .shortened))").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        }
        LookRangeControl(range: Binding(get: { state.lookRange }, set: { state.lookRange = $0 }), covered: history.covered,
                         height: LookToolbarLayout.control)
    }
}
