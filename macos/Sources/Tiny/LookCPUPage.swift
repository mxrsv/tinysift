import SwiftUI

/// The CPU page (section 3.4), the screen's page: the toolbar with the status, the `Usage`
/// lane, then `Processes (by CPU)` with each app's last five minutes beside the Breakdown bar and `Top by CPU`, at 2.11 : 1. No
/// `CPU Cores` card (DS38, open question 3).
struct LookCPUPage: View {
    let state: AppState
    @State private var tab: StatsCategory?
    @State private var selection = StatsDetailSelection()
    @State private var picked: String?
    /// What the table's filter field holds (UR-C2).
    @State private var query = ""
    @Environment(\.lookFilterSeed) private var filterSeed
    /// The row being dragged to `Drop to quit` (SP89).
    @State private var drag = QuitDragState()
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let sessions = sessions
        // Cached per process sample so filter typing and selection do not re-rank or rebuild 5-minute sparklines.
        // Live 1-2 s `systemUsage` and history reads stay inside leaf subviews so `LookTable` does not diff on every totals tick.
        let (ordered, rowIndex) = state.rankedCache.ranked(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion, groups: state.groups, sessions: sessions)
        let rows = state.rankedCache.cpuRows(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion, groups: state.groups, sessions: sessions,
                                             cores: state.logicalCores, history: state.history)
        lanePage(rows: rows, cores: state.logicalCores, ranked: ordered, rowIndex: rowIndex, sessions: sessions)
        .statsDetailOverlay(isOpen: selection.isOpen) {
            if let opened = selection.opened {
                StatsDetailPanel(opened: opened, page: .cpu, state: state, groups: ordered, onClose: dismiss)
            } else if let session = selection.session {
                AgentSessionDetailPanel(opened: session, state: state, onClose: dismiss)
            }
        }
        .statsQuitDrop(.live(drag, state: state, groups: { ordered }), panelOpen: selection.isOpen)
        .onExitCommand { if selection.isOpen { dismiss() } }
        .onAppear { if query.isEmpty { query = filterSeed } }
        .onDisappear { dismiss() }
        .onChange(of: state.statsOpenRequest, initial: true) { land() }
        .onChange(of: state.sampledAt != nil) { land() }
    }

    /// Search's ↵ or an Overview attention line sent the user to an app (SR4): its detail panel opens as a click on its row opens it.
    /// The request waits for the first sample; an app the sample no longer holds, with the process the request was made for, opens
    /// nothing and the request is taken.
    private func land() {
        guard state.sampledAt != nil, let request = state.takeStatsOpenRequest(for: .cpu) else { return }
        guard let group = request.item.group(in: state.groups) else { return }
        let sessions = sessions
        open(group.id, ranked: LookTableRows.ranked(groups: state.groups, sessions: sessions), sessions: sessions)
    }

    static let lowerShare: CGFloat = 2.11

    private var sessions: [AgentSession] { state.readsAgents ? state.agentSessions : [] }

    /// `Last 5 min` (`[I 37]`): each row's recorded CPU over the last five minutes (`ResourceHistory.appCPU`, kept per app at the list
    /// read's pace); a row with nothing recorded draws no line.
    static func series(_ groups: [AppGroup], history: ResourceHistory) -> [String: [Double]] {
        Dictionary(groups.compactMap { group in
            history.appCPU[group.id].map { (group.id, $0.samples.compactMap(\.completeValue)) }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// The page (mock `nCpu`, `page=cpu`): the toolbar with the status and the page `⋯`, the Usage lane with the table under it, and at the
    /// right the Breakdown as a stepped bar and `Top by CPU`. `Open in Activity Monitor` is in the page `⋯` and the table's count in its
    /// title row; the search icon is the sidebar's field and ⌘F.
    private func lanePage(rows: [LookTableRow], cores: Int, ranked: [AppGroup], rowIndex: LookTableActions.Index, sessions: [AgentSession]) -> some View {
        let breakdown = LookCPUModel.breakdown(rows, listCPU: state.listCPUPercent)
        let top = Array(rows.filter { $0.value > 0 }.prefix(LookCPUModel.topCount))
        return LookLanePage(title: "CPU", menu: LookLaneLayout.menu { openSettings() }, lowerShare: Self.lowerShare) {
            LookCPUStatusView(state: state)
        } controls: {
            LookRefreshButton(state: state)
            LookLiveRangeHeader(state: state, measures: [.cpu])
        } lane: {
            LookCPULaneView(state: state)
        } table: {
            table(rows, ranked: ranked, rowIndex: rowIndex, sessions: sessions)
        } right: {
            LookBreakdownBarCard(title: "Breakdown", whole: cores > 0 ? "\(cores) cores" : "", breakdown: breakdown,
                                 figure: { ResourceFormat.percent(Double($0.percent)) }, showsShare: false, ramp: .cpu)
            LookTopCard(title: "Top by CPU", rows: top, pick: { open($0.id, ranked: ranked, sessions: sessions) },
                        quitPayload: { rowIndex.quitPayload(of: $0.id) },
                        waiting: state.unsampledWords)
        }
    }

    @ViewBuilder private func table(_ allRows: [LookTableRow], ranked: [AppGroup], rowIndex: LookTableActions.Index, sessions: [AgentSession]) -> some View {
        let rows = tab.map { kind in allRows.filter { $0.category == kind } } ?? allRows
        let tabs = LookTableRows.tabs(allRows).map { LookSegmented<StatsCategory?>.Item(id: $0, title: $0?.title ?? "All") }
        let open = { (row: LookTableRow) in self.open(row.id, ranked: ranked, sessions: sessions) }
        let columns = LookTableColumns(main: "CPU", last: "Last 5 min", sortsLast: false, barColor: Theme.Look.cpu)
        let menu = { (row: LookTableRow?) in rowIndex.menu(for: row, open: open) }
        let select = { (row: LookTableRow) in if selection.isOpen { open(row) } else { picked = row.id } }
        let quit = { (row: LookTableRow) in rowIndex.quitPayload(of: row.id) }
        // UR-C1: every row, scrolling inside the card, no `N more`. UR-C2: the filter stands in the name's place.
        let count = state.sampledAt == nil ? nil : state.processes.count
        // The count is in the name, or the filter's prompt (UR-C3); `Open in Activity Monitor` is in the page `⋯`: no footer, no search icon.
        LookTable(title: LookProcessTableWords.title(by: "CPU", count: count), tabs: tabs, tab: tab, columns: columns, rows: rows,
                  maxRows: rows.count, selected: picked, panelOpen: selection.isOpen, waiting: state.unsampledWords, scrolls: true, menu: menu,
                  pickTab: { tab = $0 },
                  filter: LookTableFilterOptions(text: $query, prompt: LookProcessTableWords.prompt(count: count)), pick: open, select: select,
                  quitPayload: quit, footer: { EmptyView() })
    }

    /// A row opens the detail panel on its own group, the id the table picks (`LookTableActions`); a session opens its session panel in place; a row
    /// whose app has left drops the pick (NL-F89).
    private func open(_ id: String, ranked: [AppGroup], sessions: [AgentSession]) {
        picked = selection.choose(row: id, ranked: ranked, sessions: sessions, in: state)
    }

    private func dismiss() { selection.close(in: state) }
}

private struct LookCPUStatusView: View {
    let state: AppState

    var body: some View {
        let usage = LookOverviewModel.cpu(state.systemUsage, line: .empty)
        HStack(spacing: Theme.Space.s3) {
            LookStatusLine(status: LookRegionStatus.cpu(usage))
            // menubar-toasts T11: while the Mac is hot, CPU says so, since a hot Mac's toast opens here.
            if let heat = LookRegionStatus.heat(state.statsFacts.thermal.level) { LookStatusLine(status: heat) }
        }
    }
}

private struct LookCPULaneView: View {
    let state: AppState

    var body: some View {
        let cached = state.machine?.cpuLane(range: state.lookRange)
            ?? (line: LookLine.empty, span: LookRange.effective(state.lookRange, covered: 0).span)
        let usage = LookOverviewModel.cpu(state.systemUsage, line: cached.line)
        LookLaneChart(lanes: [LookRegionLanes.cpu(usage)],
                      axis: LookLaneAxis.relative(span: cached.span), chartHeight: LookLaneLayout.chartHeight)
    }
}

/// `Top by CPU` (NL-F28): the three apps using the most, each its logo, short name, bar and figure, as the table ranks them. A click
/// opens the app's detail, as a row does. The card is as tall as its rows and pads like the Breakdown beside it (mock `nCpu`).
struct LookTopCard: View {
    let title: String
    let rows: [LookTableRow]
    let pick: (LookTableRow) -> Void
    /// What dragging a row onto `Drop to quit` carries (SP89), as the table's rows carry.
    var quitPayload: ((LookTableRow) -> QuitDragPayload?)?
    /// Nothing was sampled yet (`AppState.unsampledWords`): the empty card says that, not that nothing uses the CPU.
    var waiting: String?

    var body: some View {
        let names = Dictionary(zip(rows.map(\.id), LookMemoryAreas.shortNames(rows.map(\.name))), uniquingKeysWith: { first, _ in first })
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.groupTitle, .title)).frame(height: LookCardMetrics.titleLine)
            if rows.isEmpty {
                // Mock `emptyBox`: the card keeps its height and says why it is empty.
                Text(waiting ?? "Nothing is using the CPU").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
                    .frame(maxWidth: .infinity, minHeight: Self.rowHeight * 3)
            }
            // Mock `.trow`, index.html:373: 32 tall, the name taking what the 44 pt bar and the 62 pt figure leave.
            VStack(spacing: Theme.Space.s1) {
                ForEach(rows) { row in
                    HStack(spacing: Theme.Space.s2) {
                        StatsRowIconView(icon: row.icon, size: Theme.LookSize.rowMark)
                        // A process's or an app's name: its length is not the app's to choose (`CutText.swift`).
                        Text(names[row.id] ?? row.name).font(.scaled(.base)).lineLimit(1).truncationMode(.tail).mayCutOff()
                            .frame(minWidth: LookTopRow.nameMinimum, idealWidth: LookTopRow.nameWidth, maxWidth: .infinity,
                                   alignment: .leading)
                            .layoutPriority(1)
                        LookBar(share: row.share, color: Theme.Look.cpu).frame(minWidth: Theme.LookSize.topBar, maxWidth: Theme.LookSize.topBar)
                        MarkedFigureText(row.figure ?? "—", mark: row.figureMark, quiet: Theme.Look.ink3).font(.scaled(.base)).numerals().lineLimit(1).fixedSize()
                            .frame(minWidth: Theme.LookSize.topFigure, alignment: .trailing)
                    }
                    .frame(height: Theme.LookSize.topRow)
                    .statsActivatable(cornerRadius: Theme.Radius.row) { pick(row) }
                    .keepsDetailPanelOpen()
                    .quitDraggable(quitPayload?(row))
                    // A name cut at its tail is whole in the help.
                    .help(row.name)
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(row.name), \(row.figure.map { [row.figureMark.spokenLead, $0].filter { !$0.isEmpty }.joined(separator: " ") } ?? "unavailable")")
                }
            }
        }
        .padding(.vertical, Theme.Space.s3).padding(.horizontal, Theme.Space.s4)
        .lookCard()
    }

    static let rowHeight: CGFloat = 35
}
