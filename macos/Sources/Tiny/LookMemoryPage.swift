import AppKit
import SwiftUI

/// The Memory page (section 3.3), the screen's page: the toolbar with the pressure as its
/// status, the `Memory Usage` lane, then `Processes (by Memory)` beside the Breakdown bar and `Memory by Application`. Rows and areas
/// open the app's detail panel, as on Overview.
struct LookMemoryPage: View {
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
        // Cached per process sample so filter typing and selection do not re-rank groups or do linear row lookups.
        // Live 1-2 s `systemUsage` and history reads stay inside leaf subviews so `LookTable` does not diff on every totals tick.
        let (ranked, rowIndex) = state.rankedCache.ranked(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion, groups: state.groups, sessions: sessions)
        let rows = state.rankedCache.memoryRows(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion, groups: state.groups, sessions: sessions,
                                                totalBytes: state.memoryTotalBytes)
        lanePage(rows: rows, ranked: ranked, rowIndex: rowIndex, sessions: sessions)
        .statsDetailOverlay(isOpen: selection.isOpen) {
            if let opened = selection.opened {
                StatsDetailPanel(opened: opened, page: .memory, state: state, groups: ranked, onClose: dismiss)
            } else if let session = selection.session {
                AgentSessionDetailPanel(opened: session, state: state, onClose: dismiss)
            }
        }
        .statsQuitDrop(.live(drag, state: state, groups: { ranked }), panelOpen: selection.isOpen)
        .onExitCommand { if selection.isOpen { dismiss() } }
        .onAppear { if query.isEmpty { query = filterSeed } }
        .onDisappear { dismiss() }
    }

    private var sessions: [AgentSession] { state.readsAgents ? state.agentSessions : [] }

    /// The page (mock `nMemory`, `page=memory`): the toolbar with the pressure as its status and the page `⋯`, the Memory Usage lane with the
    /// table under it, and at the right the Breakdown as a stepped bar and `Memory by Application`. The pressure word left the card's
    /// title for the status; the table's search icon is the sidebar's field and ⌘F.
    private func lanePage(rows: [LookTableRow], ranked: [AppGroup], rowIndex: LookTableActions.Index, sessions: [AgentSession]) -> some View {
        LookLanePage(title: "Memory", menu: LookLaneLayout.menu { openSettings() }, lowerShare: LookOverviewLayout.tableShare) {
            LookMemoryStatusView(state: state)
        } controls: {
            LookRefreshButton(state: state)
            LookLiveRangeHeader(state: state, measures: [.memoryUsed])
        } lane: {
            LookMemoryLaneView(state: state)
        } table: {
            table(rows, ranked: ranked, rowIndex: rowIndex, sessions: sessions)
        } right: {
            LookMemoryBreakdownCard(state: state, apps: state.ramGroups, sessions: sessions)
            LookMemoryAreasCard(areas: LookMemoryAreas(rows), waiting: state.unsampledWords) { open($0, ranked: ranked, sessions: sessions) }
        }
    }

    private func table(_ allRows: [LookTableRow], ranked: [AppGroup], rowIndex: LookTableActions.Index, sessions: [AgentSession]) -> some View {
        let rows = tab.map { kind in allRows.filter { $0.category == kind } } ?? allRows
        let tabs = LookTableRows.tabs(allRows).map { LookSegmented<StatsCategory?>.Item(id: $0, title: $0?.title ?? "All") }
        let open = { (row: LookTableRow) in self.open(row.id, ranked: ranked, sessions: sessions) }
        // NL-F22, DS79: Process and Memory with its bar; no `⋯` and no footer, as the mock draws Memory's table. Its items sit on the
        // row's right-click instead.
        let columns = LookTableColumns(main: "Memory", last: nil, figureWidth: LookTableColumns.memoryFigureWidth,
                                       barColor: Theme.Look.part(0, of: .memory))
        // No search icon (owner batch item 4): Search is the sidebar's field and ⌘F.
        // UR-C1: every row, scrolling inside the card, no `N more`. UR-C2, UR-C3: the filter stands in the name's place, its prompt
        // carrying the count.
        let count = state.sampledAt == nil ? nil : state.processes.count
        return LookTable(title: LookProcessTableWords.title(by: "Memory", count: count), tabs: tabs, tab: tab, columns: columns, rows: rows,
                         maxRows: rows.count, selected: picked, panelOpen: selection.isOpen, waiting: state.unsampledWords, scrolls: true,
                         rowMenu: { rowIndex.menu(for: $0, open: open) }, pickTab: { tab = $0 },
                         filter: LookTableFilterOptions(text: $query, prompt: LookProcessTableWords.prompt(count: count)), pick: open,
                         select: { row in if selection.isOpen { open(row) } else { picked = row.id } },
                         quitPayload: { rowIndex.quitPayload(of: $0.id) },
                         footer: { EmptyView() })
    }

    /// A row or an area opens the detail panel on the row's own group, the id the table picks (`LookTableActions`); a session opens
    /// its session panel in place, as Agents draws it; one whose app has left drops the pick (NL-F89).
    private func open(_ id: String, ranked: [AppGroup], sessions: [AgentSession]) {
        picked = selection.choose(row: id, ranked: ranked, sessions: sessions, in: state)
    }

    private func dismiss() { selection.close(in: state) }
}

private struct LookMemoryStatusView: View {
    let state: AppState

    var body: some View {
        let (usage, pressure) = LookMemoryModel.reading(state.systemUsage, line: .empty)
        LookStatusLine(status: LookRegionStatus.memory(usage, pressure: pressure))
    }
}

private struct LookMemoryLaneView: View {
    let state: AppState

    var body: some View {
        let totalBytes = state.systemUsage?.memoryTotalBytes ?? 0
        let cached = state.machine?.memoryLane(range: state.lookRange, totalBytes: totalBytes)
            ?? (line: LookLine.empty, span: LookRange.effective(state.lookRange, covered: 0).span)
        let (usage, _) = LookMemoryModel.reading(state.systemUsage, line: cached.line)
        LookLaneChart(lanes: [LookRegionLanes.memory(usage)],
                      axis: LookLaneAxis.relative(span: cached.span),
                      chartHeight: LookLaneLayout.chartHeight)
    }
}

private struct LookMemoryBreakdownCard: View {
    let state: AppState
    let apps: [AppGroup]
    let sessions: [AgentSession]

    var body: some View {
        let usage = state.systemUsage
        let totalGiB = usage?.memoryTotalBytes.map { Double($0) / LookOverviewModel.gibibyte }
        let whole = totalGiB.map { "\(ResourceFormat.decimal($0, digits: 0)) GB" } ?? ""
        let composition = OverviewRAM(usage: usage).flatMap { RAMComposition(ram: $0, apps: apps, agents: RAMAgents(sessions: sessions)) }
        let breakdown = totalGiB.flatMap { LookBreakdown.memory(composition?.split, totalGiB: $0) }
        LookBreakdownBarCard(title: "Breakdown", whole: whole, breakdown: breakdown,
                             figure: { "\(ResourceFormat.decimal($0.value, digits: 1)) GB" }, ramp: .memory)
    }
}

/// `Memory by Application` (NL-F23, NL-F39, AC-M4): the largest app alone, then two to a row, each in proportion to its memory; every
/// area carries its name and size at its foot. Hovering an area names it with its figure and share; a click opens the app's detail.
struct LookMemoryAreasCard: View {
    let areas: LookMemoryAreas
    /// Nothing was sampled yet (`AppState.unsampledWords`): the empty card says that, not that no app uses memory.
    var waiting: String?
    let open: (String) -> Void
    @State private var hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text("Memory by Application").font(.scaled(.groupTitle, .title)).frame(height: LookCardMetrics.titleLine)
            GeometryReader { geometry in
                bandedAreas(geometry.size)
            }
            .frame(height: Self.areasHeight)
            .overlay {
                if areas.wide.isEmpty && areas.row.isEmpty {
                    Text(waiting ?? "No apps are using memory").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
                }
            }
        }
        .padding(.vertical, Theme.Space.s3).padding(.horizontal, Theme.Space.s4)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel("Memory by Application")
    }

    /// Mock `.tm`, index.html:1319-1321: the largest alone, then two to a row, each row as tall as its areas' bytes.
    private func bandedAreas(_ size: CGSize) -> some View {
        let gap = Theme.LookSize.treemapGap
        let bands = areas.bands
        let heights = areas.heights(of: bands, height: max(0, size.height - gap * Double(max(bands.count - 1, 0))), floor: textRoom)
        return VStack(spacing: gap) {
            ForEach(Array(bands.enumerated()), id: \.offset) { index, band in
                HStack(spacing: gap) {
                    ForEach(LookMemoryAreas.tilesFitting(band, width: size.width, gap: gap, floor: Self.textFloor)) { tile($0.area).frame(width: $0.width) }
                }
                .frame(height: heights[index])
            }
        }
        .lookTooltipFade(hovered != nil, reduceMotion: reduceMotion)
    }

    private func tile(_ area: LookMemoryAreas.Area) -> some View {
        // `Other` is a remainder: `idle` (mock `.tmt.oth`).
        let other = Theme.Look.idle
        let fill = area.slot.map { Theme.Look.areas[$0 % Theme.Look.areas.count] } ?? (top: other, bottom: other)
        let share = ResourceFormat.percent(area.bytes / max(areas.total, 1) * 100)
        return GeometryReader { geometry in
            let text = geometry.size.height >= textRoom && geometry.size.width >= Self.textWidth
            // Mock `.tmt`, index.html:378-380: the name and its size on one line at the tile's foot, the size under the name
            // when the tile is too narrow for both. The app's logo leads the name (owner, 2026-12-02: a tile that names an app
            // shows its logo).
            if text {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.LookSize.captionGap) { tileName(area); tileFigure(area) }
                    VStack(alignment: .leading, spacing: 0) { tileName(area); tileFigure(area) }
                }
                .padding(Theme.Space.s2)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottomLeading)
            }
        }
        .background(LinearGradient(colors: [fill.top, fill.bottom], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .opacity(hovered == nil || hovered == area.id ? 1 : LookRing.dim)
        .overlay(alignment: .top) {
            if hovered == area.id {
                LookTooltip(swatch: fill.top, name: area.name, figure: area.figure, detail: share)
                    .alignmentGuide(.top) { $0[.bottom] + LookTooltipPlacement.gap }
            }
        }
        .zIndex(hovered == area.id ? 1 : 0)
        .onHover { hovered = $0 ? area.id : (hovered == area.id ? nil : hovered) }
        // An app's area opens its detail; `Other` has nothing to open.
        .modifier(LookActivation<Int>(enabled: area.slot != nil, keepsPanel: true) { open(area.id) })
        .accessibilityElement(children: .ignore).accessibilityLabel("\(area.name), \(area.figure), \(share)")
    }

    private func tileName(_ area: LookMemoryAreas.Area) -> some View {
        HStack(spacing: Theme.Space.s2) {
            StatsRowIconView(icon: area.icon, size: Self.logo)
            // An app's or a process's name: its length is not the app's to choose (`CutText.swift`).
            Text(area.name).font(.scaled(.base, .text)).lineLimit(1).truncationMode(.tail).mayCutOff()
        }
    }

    private func tileFigure(_ area: LookMemoryAreas.Area) -> some View {
        Text(area.figure).font(.scaled(.caption)).numerals().foregroundStyle(Theme.Look.ink2).lineLimit(1)
    }

    /// What a row tile needs for its name and figure, unclipped, inside its padding.
    static func textFloor(_ area: LookMemoryAreas.Area) -> Double {
        let name = NSFont.systemFont(ofSize: TypeScale.size(.body), weight: TypeScale.appKitWeight(.text))
        // The figure draws with `.monospacedDigit()`, wider than proportional digits.
        let figure = NSFont.monospacedDigitSystemFont(ofSize: TypeScale.size(.body), weight: TypeScale.Weight.text.appKit)
        let widest = max((area.name as NSString).size(withAttributes: [.font: name]).width + logo + Theme.Space.s2,
                         (area.figure as NSString).size(withAttributes: [.font: figure]).width)
        return Double(ceil(widest) + 2 * Theme.Space.s3)
    }

    /// The areas' height under the title (mock `.tm`, 238 pt).
    static let areasHeight: CGFloat = 238
    /// A band is tall enough for its name and figure on two lines inside the padding (1024 pt window, `Claude Code` in the row).
    static let textRoomV2: CGFloat = {
        let line = NSLayoutManager().defaultLineHeight(for: NSFont.systemFont(ofSize: TypeScale.size(.body), weight: TypeScale.appKitWeight(.text)))
        return ceil(2 * Theme.Space.s3 + 2 * line + Theme.Space.s1)
    }()
    private var textRoom: CGFloat { Self.textRoomV2 }
    static let textWidth: CGFloat = 30
    /// The logo's side, the table rows' mark.
    static let logo = LookTableLayout.logo
}
