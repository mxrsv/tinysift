import AppKit
import SwiftUI

/// The new Overview (section 3.2), the screen's page: the toolbar
/// with the attention status, the range control and the page menu; CPU, Memory and Network as lanes on one time axis; then `Top
/// Processes` beside Storage, Cleanup and Active Agents (`LookOverviewContent`). It reads the board's inputs and acts through the app's
/// own paths: the detail panel for a row, Smart Clean's selection and confirmation for Cleanup.
struct LookOverviewPage: View {
    let state: AppState
    @State private var tab: StatsCategory?
    @State private var selection = StatsDetailSelection()
    /// The picked row (NL-F34, NL-F38): the app the table's `⋯` acts on, kept after its detail panel closes.
    @State private var picked: String?
    /// The row being dragged to `Drop to quit` (SP89).
    @State private var drag = QuitDragState()
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if OverviewDashboardSwitch.isOn { dashboard } else { grid }
    }

    /// The card dashboard (`OverviewDashboardSwitch`): an agent session's row opens its panel in place; nothing else opens one.
    private var dashboard: some View {
        LookOverviewDashboard(state: state, openSession: { _ = selection.choose(session: $0, in: state) }, openMonitorSettings: openMonitorSettings)
            .lookSurface(.panel)
            .statsDetailOverlay(isOpen: selection.isOpen) {
                if let session = selection.session {
                    AgentSessionDetailPanel(opened: session, state: state, onClose: dismiss)
                }
            }
            .onExitCommand { if selection.isOpen { dismiss() } }
            .onDisappear { dismiss() }
    }

    @ViewBuilder private var grid: some View {
        // Active Agents lists the sessions the table lists, each row with how many work; its title adds those up, the count the sidebar's
        // Agents item shows (`AppState.workingAgentCount`).
        let sessions = state.readsAgents ? state.agentSessions : []
        let apps = LookStorage.appsBytes(state.uninstall.apps)
        // Cached per process sample so 1-2 s totals ticks do not re-rank all groups or re-diff Top Processes.
        let (ranked, rowIndex) = state.rankedCache.ranked(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion, groups: state.groups, sessions: sessions)
        let allRows = state.rankedCache.overviewRows(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion, groups: state.groups, sessions: sessions,
                                                     cores: state.logicalCores)
        GeometryReader { geometry in
            LookOverviewContent(state: state, page: geometry.size.height, rows: tableRows(allRows),
                                openMonitorSettings: openMonitorSettings) {
                table(all: allRows, ranked: ranked, rowIndex: rowIndex, sessions: sessions)
            }
        }
        .lookSurface(.panel)
        .statsDetailOverlay(isOpen: selection.isOpen) {
            if let opened = selection.opened {
                StatsDetailPanel(opened: opened, page: .cpu, state: state, groups: ranked, onClose: dismiss)
            } else if let session = selection.session {
                AgentSessionDetailPanel(opened: session, state: state, onClose: dismiss)
            }
        }
        .statsQuitDrop(.live(drag, state: state, groups: { ranked }), panelOpen: selection.isOpen)
        .onExitCommand { if selection.isOpen { dismiss() } }
        // NL-F13: the Storage split's two parts, read off the main actor; the Applications list once a run, its total kept for the next.
        .task {
            state.lookStorage.refreshIfNeeded()
            state.uninstall.listIfNeeded()
        }
        // A list that answered Waiting (a write held core's gate) is asked again once the write ends, never in a loop.
        .task(id: state.overviewAppsRetry) { await state.retryAppsListForOverview() }
        .onChange(of: apps, initial: true) { state.lookStorage.remember(apps: apps) }
        .onDisappear { dismiss() }
    }

    // MARK: Blocks

    /// The table's rows under the picked tab.
    private func tableRows(_ all: [LookTableRow]) -> Int {
        tab.map { kind in all.filter { $0.category == kind } }?.count ?? all.count
    }

    /// Every row, scrolling inside the card like CPU and Memory (owner, 2026-12-06), no `N more`; the count is in the card's head, no search
    /// icon, no footer (owner items 4 and 6), and the page sizes it.
    /// `all` is `LookTableRows.byCPU` of `ranked`, built once a redraw in `body`.
    private func table(all: [LookTableRow], ranked: [AppGroup], rowIndex: LookTableActions.Index, sessions: [AgentSession]) -> some View {
        let rows = tab.map { kind in all.filter { $0.category == kind } } ?? all
        let tabs = LookTableRows.tabs(all).map { LookSegmented<StatsCategory?>.Item(id: $0, title: $0?.title ?? "All") }
        let open = { (row: LookTableRow) in self.open(row.id, ranked: ranked, sessions: sessions) }
        let processes = state.sampledAt == nil ? nil : state.processes.count
        return LookTable(title: "Top Processes", tabs: tabs, tab: tab, columns: LookTableColumns(main: "CPU", last: "Memory", barColor: Theme.Look.cpu), rows: rows,
                         maxRows: rows.count, selected: picked, panelOpen: selection.isOpen, scrolls: true,
                         menu: { rowIndex.menu(for: $0, open: open) },
                         pickTab: { tab = $0 }, search: nil,
                         count: processes.map { ResourceFormat.count($0) }, pick: open,
                         select: { row in if selection.isOpen { open(row) } else { picked = row.id } },
                         quitPayload: { rowIndex.quitPayload(of: $0.id) },
                         footer: { })
    }

    // MARK: Actions

    /// NL-F34: a row opens the detail panel on its own group, the id the table picks; an agent session opens its session panel in place.
    /// A row whose app has left since it was drawn drops the pick (NL-F89) instead of doing nothing.
    private func open(_ id: String, ranked: [AppGroup], sessions: [AgentSession]) {
        picked = selection.choose(row: id, ranked: ranked, sessions: sessions, in: state)
    }

    private func dismiss() { selection.close(in: state) }

    /// `[I 10]`: the page menu's one item, as Agents opens its own section.
    private func openMonitorSettings() {
        SettingsRoute.shared.section = .monitor
        openSettings()
    }
}

/// `Since HH:MM` and the range control, shared by Overview, Memory and CPU (NL-F01 to NL-F03).
struct LookRangeHeader: View {
    let state: AppState
    let history: LookHistory
    /// The lines the page draws: `Since` names where the first of them starts.
    let measures: [LookHistory.Measure]

    var body: some View {
        if let since = history.since(for: state.lookRange, measures: measures) {
            LookSince(date: since)
        }
        LookRangeControl(range: Binding(get: { state.lookRange }, set: { state.lookRange = $0 }), covered: history.covered)
    }
}

/// Reads `machine` history inside its own body so the enclosing page's table does not re-evaluate on 1-2 s history ticks.
struct LookLiveRangeHeader: View {
    let state: AppState
    let measures: [LookHistory.Measure]

    var body: some View {
        let history = state.machine?.lookHistory() ?? LookHistory(MachineRecord(), day: LookDayRecord())
        LookRangeHeader(state: state, history: history, measures: measures)
    }
}

/// Overview's proportions (NL-U10).
enum LookOverviewLayout {
    static let networkShare: CGFloat = 1.23
    static let tableShare: CGFloat = 1.743
    /// At most eleven rows (`[I 17]`); the table shows the whole rows that fit its height.
    static let maxRows = 11
}

/// Children side by side at fixed shares of the width (the mock's `fr` columns): nothing reflows as the window changes (NL-U23).
struct LookColumns: Layout {
    let shares: [CGFloat]
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = self.widths(proposal.width ?? 0, count: subviews.count)
        let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: proposal.height)).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: proposal.height ?? height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(bounds.width, count: subviews.count)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    private func widths(_ total: CGFloat, count: Int) -> [CGFloat] {
        let used = Array(shares.prefix(count))
        let sum = used.reduce(0, +)
        let free = max(0, total - spacing * CGFloat(max(count - 1, 0)))
        return used.map { sum > 0 ? free * $0 / sum : 0 }
    }
}

/// NL-F16: the attention line in the subtitle's place, with its one action and `+N more`.
struct LookAttentionLine: View {
    let attention: LookAttention
    let perform: (AttentionAction) -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: attention.first == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.icon(.small)).foregroundStyle(attention.first == nil ? Theme.Look.ok : attention.severity.lookInk)
            Text(attention.text).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
            if let first = attention.first {
                LookButton(title: first.action.title, height: Theme.LookSize.smallControl) { perform(first.action) }
            }
            if attention.more > 0 { Text("+\(attention.more) more").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The `⋯` page menu (NL-F04, `[I 10]`): the boxed `LookMenuButton`, reachable with Tab like every control.
struct LookPageMenu: View {
    let items: [(String, () -> Void)]

    var body: some View {
        LookMenuButton(items: items.map { LookMenuItem(title: $0.0, action: $0.1) }, label: "More", boxed: true)
    }
}

/// `Open in Activity Monitor` (NL-F35, `[I 20]`): launches Activity Monitor; it selects nothing there.
enum LookActivityMonitor {
    static let bundleID = "com.apple.ActivityMonitor"

    @MainActor static func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
