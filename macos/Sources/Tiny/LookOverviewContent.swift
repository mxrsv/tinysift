import SwiftUI

// The Overview page (LV-O1 to LV-O3, LV-B1, LV-B4, LV-C7; spec 2026-12-05-visual-axis-fixes, direction B). The page toolbar with the
// attention status as its pill, the range control and `⋯`; then one three-column grid: CPU, Memory and Disk as three readings in a row
// (the Disk tile carries the warning and links to Storage), then Top Processes across the first two columns with Cleanup and Active
// Agents in the third, under the Disk tile. `LookOverviewPage` owns the detail panel, the Drop to quit zone and its tasks.
//
// Public API
//   LookOverviewContent(state:page:rows:openMonitorSettings:table:)   the toolbar and the grid
//   LookOverviewGridLayout                                            the page's measures, block-local

/// The page's measures.
enum LookOverviewGridLayout {
    static let sideWidth: CGFloat = 288

    /// The table's height in a page `page` tall with `above` taken by the toolbar, the readings row and the margins: what is left, never less
    /// than three rows, never more than its rows need. The table scrolls inside it, so a long list never grows the page. It has no footer: `Open in Activity Monitor`
    /// lives in the page `⋯` and the count in the card's head (items 5 and 6).
    static func tableHeight(page: CGFloat, above: CGFloat, rows: Int) -> CGFloat {
        let least = LookTableLayout.height(rows: LookTableLayout.minimumRows, more: false, footer: 0)
        let most = LookTableLayout.height(rows: max(rows, LookTableLayout.minimumRows), more: false, footer: 0)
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
    @State private var tilesHeight = LookOverviewTileLayout.estimate

    var body: some View {
        LookOverviewScrollPage(state: state, openMonitorSettings: openMonitorSettings) {
            VStack(alignment: .leading, spacing: LookFrame.gap) {
                LookOverviewGrid(spans: [1, 1, 1], spacing: LookFrame.columns) {
                    LookOverviewMetricTile(state: state, metric: .cpu)
                    LookOverviewMetricTile(state: state, metric: .memory)
                    LookOverviewDiskTileHost(state: state)
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { tilesHeight = $0 }
                LookOverviewGrid(spans: [2, 1], spacing: LookFrame.columns) {
                    table.frame(minHeight: LookOverviewGridLayout.tableHeight(page: page, above: above, rows: rows))
                    LookOverviewSideColumn(state: state)
                }
            }
        }
    }

    /// What the toolbar and the page's margins take above the table: the readings row sits over it.
    private var above: CGFloat { LookToolbarLayout.drawn + tilesHeight + LookFrame.gap + LookFrame.bottom }
}

/// The Overview page's frame, shared by today's grid and the card dashboard (`OverviewDashboardSwitch`): the toolbar over one vertical
/// scroll, the content padded and capped. `maxWidth` is the widest the padded content grows; it is centred in a wider window.
struct LookOverviewScrollPage<Content: View>: View {
    let state: AppState
    var showsRange = true
    var maxWidth = LookFrame.contentCap + 2 * LookFrame.side
    let openMonitorSettings: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LookOverviewToolbar(state: state, showsRange: showsRange, openMonitorSettings: openMonitorSettings)
                .padding(.horizontal, LookFrame.side).frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
            ScrollView(.vertical) {
                content
                    .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
                    .frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.automatic).scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct LookOverviewToolbar: View {
    let state: AppState
    /// The 15m/1h/6h/24h control: the card dashboard leaves it out (its sparklines show the last 15 minutes).
    var showsRange = true
    let openMonitorSettings: () -> Void

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let phase: OverviewPhase = state.systemUsage != nil ? .ready : state.sampledAt == nil && state.listError == nil ? .connecting : .unavailable
        let attention = LookAttention(OverviewBoardModel.attention(state.overviewAttentionInputs(now: now), locked: false))
        let action: (() -> Void)? = attention.first.map { first in { state.performOverview(first.action) } }
        let menu = [LookMenuItem(title: "Open in Activity Monitor") { LookActivityMonitor.open() },
                    LookMenuItem(title: "Monitor Settings…", action: openMonitorSettings)]
        let status = LookOverviewStatus.make(attention: attention, phase: phase)
        LookPageToolbar(title: AppState.Screen.overview.title, menu: menu) {
            LookOverviewStatusPill(attention: attention, status: status, action: action)
        } controls: {
            if showsRange { LookOverviewLiveRange(state: state) }
        }
    }
}

/// The toolbar's status: a warning or critical line is a pill (the line triangle and the words on the state's wash, the popover's
/// warning pill) that opens what it names; anything else is the plain mark and sentence.
private struct LookOverviewStatusPill: View {
    let attention: LookAttention
    let status: LookPageStatus
    let action: (() -> Void)?

    var body: some View {
        if attention.first != nil {
            PopoverWarningPill(text: status.text, severity: attention.severity)
                .modifier(LookActivation<Int>(enabled: action != nil, cornerRadius: Theme.Radius.control, action: action ?? {}))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([status.mark.spoken, status.text].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAddTraits(.isButton)
        } else {
            LookStatusLine(status: status, action: action)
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

/// CPU's or Memory's tile: its reading and line from the machine's record, the tile opens its page.
private struct LookOverviewMetricTile: View {
    enum Metric { case cpu, memory }

    let state: AppState
    let metric: Metric

    var body: some View {
        let usage = state.systemUsage
        let totalBytes = usage?.memoryTotalBytes ?? 0
        let cached = state.machine?.overviewLanes(range: state.lookRange, totalBytes: totalBytes)
            ?? (cpu: LookLine.empty, memory: LookLine.empty, axis: [])
        switch metric {
        case .cpu:
            LookOverviewReadingTile(name: "CPU", symbol: "cpu", reading: LookOverviewModel.cpu(usage, line: cached.cpu), tone: Theme.Look.cpu,
                                    format: { ResourceFormat.percent($0) }, open: { state.screen = .cpu })
        case .memory:
            LookOverviewReadingTile(name: "Memory", symbol: "memorychip", reading: LookOverviewModel.memory(usage, line: cached.memory),
                                    tone: Theme.Look.memory, format: { ResourceFormat.bytes($0) }, open: { state.screen = .memory })
        }
    }
}

/// The Disk tile with its reads: Storage's split (Apps and System once read) and the disk's state. Reads only Storage state so 2 s
/// `systemUsage` and 10 s history ticks do not invalidate it.
private struct LookOverviewDiskTileHost: View {
    let state: AppState

    var body: some View {
        let disk = state.storage.diskCapacity ?? state.machine?.disk
        let apps = LookStorage.appsBytes(state.uninstall.apps) ?? state.lookStorage.savedAppsBytes
        let storage = disk.flatMap { LookStorage($0, apps: apps, system: state.lookStorage.systemBytes) }
        let severity: Severity = if let disk, disk.totalBytes > 0 {
            Severity.disk(usedBytes: disk.totalBytes - min(disk.availableBytes, disk.totalBytes), totalBytes: disk.totalBytes)
        } else {
            .normal
        }
        LookOverviewDiskTile(storage: storage, severity: severity, collecting: state.awaitsDiskReading) { state.screen = .storage }
    }
}

private struct LookOverviewSideColumn: View {
    let state: AppState

    var body: some View {
        // Reads only Cleanup and Agents state so 2 s `systemUsage` and 10 s history ticks do not invalidate this column.
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let sessions = state.readsAgents ? state.agentSessions : []
        let limits = state.agentLimits.tiles(at: now, offerCollapsed: state.claudeOfferCollapsed, note: state.claudeLimitsError)
        let agents = LookAgents(sessions: sessions, tiles: limits, working: state.workingAgentIDs)
        VStack(spacing: LookFrame.gap) {
            LookCleanupCard(cleanup: LookCleanup(clean: state.clean, now: now)) { state.openCleanReview() }
            LookAgentsCard(agents: agents, unseenClaude: state.unseenClaude.warns) { state.openAgents(.limits) }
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
