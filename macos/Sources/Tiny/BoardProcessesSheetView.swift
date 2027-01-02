import AppKit
import SwiftUI
import TinyEngine

// The board's Processes sheet (spec 2026-12-13-widget-board, track B; D27, D53, D67, D99 to D101, D127, D218 to D227; renders "TinySift —
// Processes Sheet", "— Memory" and "— Detail"), drawn over the dimmed board, on the board sheet frame, header,
// crumb and 32 pt rows (`BoardToolSheet.swift`). It is not a tool sheet: no scan, no ticks, no footer on the table. The CPU and Memory
// popovers' `Show all processes` open it on their measure; a row opens its app's or session's level in place (`BoardProcessesLevelView`).
// Everything that acts goes through today's pages' calls: `StatsDetailActions`, `AgentsDetailActions` and `ActionState`'s `ConfirmDialog`.
//
// Public API
//   BoardProcessesTableView(...)      the header, the measure switch, the lane with its range, the breakdown, the filter and the table
//   BoardProcessesSegmented           the sheet's compact segmented control: CPU · Memory, 15m · 1h · 6h · 24h
//   BoardProcessesSheetHost(state:measure:)   the sheet on the window's live state; opening it starts nothing

/// What a scene sets before it draws the host: the filter, the kind, the sort, the row whose level is open and the kind groups open in it.
struct BoardProcessesInitial {
    var query = ""
    var tab: StatsCategory?
    /// Nil opens in the order chosen in Settings › Monitor.
    var sort: LookTableSort?
    /// The row (`LookTableRow.id`) whose level is open when the sheet appears.
    var open: String?
    var openGroups: Set<ProcessKindGroup.Key> = []
}

enum BoardProcessesLayout {
    static let lane: CGFloat = 110
    /// The filter field: 260 wide, as tall as the chips beside it (24; owner, 2026-12-19, over the render's 32), as the Applications sheet's is.
    static let filterWidth: CGFloat = 260
    static let sparkline = CGSize(width: 72, height: 16)
    static let cpuFigure: CGFloat = 60
    static let memoryFigure: CGFloat = 80
    /// A process under an open kind group is a line inside an open row, a kind group's row 32 (D222, D352).
    static let processRow = BoardLayout.sheetItemRow
    static let strip: CGFloat = 48
    static let indent: CGFloat = 14
    /// A process under an open kind group: its name one step (`s4`) in from the group's name, which follows the row's inset and picture.
    static let childLeading = BoardLayout.sheetRowInset + BoardLayout.sheetPicture + BoardLayout.sheetRowSpace + Theme.Space.s4
    /// The segmented control's track: its steps sit a hairline in from the capsule and from each other, each at least 40 pt wide.
    static let segmentInset: CGFloat = 2
    static let segmentMinWidth: CGFloat = 40
}

// MARK: Segmented control

/// A compact segmented control on the board's sheet frame: a 10% white capsule, the selected step the app's neutral pick (D365); a step that cannot be picked is dimmed and says why on hover.
struct BoardProcessesSegmented<ID: Hashable>: View {
    struct Item: Identifiable {
        let id: ID
        let title: String
        var enabled = true
        var help: String?
    }

    let items: [Item]
    let picked: ID
    /// The control's name for VoiceOver (`Measure`, `Range`).
    let label: String
    let pick: (ID) -> Void

    var body: some View {
        HStack(spacing: BoardProcessesLayout.segmentInset) {
            ForEach(items) { item in
                BoardProcessesSegment(item: item, selected: item.id == picked) { pick(item.id) }
            }
        }
        .padding(BoardProcessesLayout.segmentInset)
        .frame(height: BoardLayout.sheetChip)
        .background(Theme.Look.Board.button, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

private struct BoardProcessesSegment<ID: Hashable>: View {
    let item: BoardProcessesSegmented<ID>.Item
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    var body: some View {
        let face = Text(item.title).font(.scaled(.body, .value)).lineLimit(1).fixedSize()
            .foregroundStyle(selected ? Theme.Look.ink : item.enabled ? Theme.Look.Board.value : Theme.Look.Board.caption)
            .padding(.horizontal, Theme.Space.s3)
            .frame(minWidth: BoardProcessesLayout.segmentMinWidth, maxHeight: .infinity)
            .background(selected ? Theme.Look.pickStep(material) : (hovering && item.enabled ? Theme.Look.Board.buttonHover : .clear), in: Capsule())
            .contentShape(Capsule())
        // Keyboard focus is the app's tint (`statsActivatable`, DESIGN.md: no focus ring), so a focused step shows; a held step takes none.
        Group {
            if item.enabled {
                face.statsActivatable(cornerRadius: BoardLayout.sheetChip / 2, action: action).handCursor()
            } else {
                face
            }
        }
        .onHover { hovering = $0 }
        .help(item.help ?? "")
        .accessibilityPress { if item.enabled { action() } }
        .accessibilityLabel(item.title)
        .accessibilityHint(item.enabled ? "" : item.help ?? "")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: Header buttons

/// The `⋯` of the sheet's header (D221): Open in Activity Monitor and Monitor Settings…, as today's CPU and Memory pages' `⋯` holds them.
/// The shared boxed `⋯`, as the Applications sheet's header draws it: a borderless `Menu` drops its label's circle and size.
private struct BoardProcessesMenu: View {
    let activityMonitor: () -> Void
    let monitorSettings: () -> Void

    var body: some View {
        LookMenuButton(items: [LookMenuItem(title: "Open in Activity Monitor", action: activityMonitor),
                               LookMenuItem(title: "Monitor Settings…", action: monitorSettings)],
                       label: "More", boxed: true, height: BoardLayout.sheetButton)
            .help("More")
    }
}

/// The destructive face (D226): Force Quit on `Theme.destructiveFill`, a white label, the footer's 28 pt capsule.
struct BoardDestructiveButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.onFill).lineLimit(1).fixedSize()
                .padding(.horizontal, Theme.Space.s4)
                .frame(height: BoardLayout.sheetButton)
                .background(hovering ? Theme.destructivePressed : Theme.destructiveFill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.handPlain)
        .onHover { hovering = $0 }
    }
}

// MARK: Lane

/// The lane (D218): the figure and its caption at the left, the range control at the right, the chart across the sheet's width, its
/// axis under it. The range control and its `Since` keep their place on both measures, so switching moves nothing.
private struct BoardProcessesLaneView: View {
    let kind: BoardPopoverKind
    let lane: BoardProcessesLane
    let range: LookRange
    let covered: TimeInterval
    let pickRange: (LookRange) -> Void

    private var tone: Color { kind == .cpu ? Theme.Look.Board.cpu : Theme.Look.Board.memory }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    if LoadingShapes.replaces(lane.figure) {
                        LoadingFigure(step: .figure, width: BoardLayout.Loading.tallFigure)
                            .accessibilityElement(children: .ignore).accessibilityLabel(lane.figure)
                    } else {
                        Text(lane.figure)
                            .font(lane.isState ? .scaled(.lead, .title) : Theme.number(.figure))
                            .foregroundStyle(lane.isState ? Theme.Look.Board.caption : Theme.Look.Board.value).lineLimit(1).fixedSize()
                    }
                    if let caption = lane.caption {
                        Text(caption).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
                            .truncationMode(.tail)
                    }
                    if let heat = lane.heat {
                        (Text("Thermal state ").foregroundStyle(Theme.Look.Board.caption)
                            + Text(heat.word).fontWeight(.semibold).foregroundStyle(heat.severity.lookInk))
                            .font(.scaled(.label)).lineLimit(1)
                    }
                }
                Spacer(minLength: Theme.Space.s3)
                BoardProcessesSegmented(items: LookRange.allCases.map { step in
                    BoardProcessesSegmented<LookRange>.Item(id: step, title: step.title, enabled: step.isOpen(covered: covered),
                                                            help: step.isOpen(covered: covered) ? nil : step.opensAfter)
                }, picked: LookRange.effective(range, covered: covered), label: "Range", pick: pickRange)
            }
            ZStack {
                LookLineChart(line: lane.line, color: tone, format: { kind == .cpu ? ResourceFormat.percent($0) : ResourceFormat.bytes($0) })
                if LoadingShapes.replaces(lane.note) {
                    LoadingShape(height: BoardLayout.Loading.chartLine)
                } else if let note = lane.note {
                    Text(note).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                }
            }
            .frame(height: BoardProcessesLayout.lane)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(BoardProcessesSheet.columnTitle(kind)) over the last \(range.title)\(lane.note.map { ", \($0)" } ?? "")")
            if !lane.axis.isEmpty {
                LookAxisLabels {
                    ForEach(Array(lane.axis.enumerated()), id: \.offset) { _, label in
                        Text(label).font(.scaled(.micro)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).fixedSize()
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }
}

// MARK: Breakdown

/// The Breakdown (D218, D101, D224): one 8 pt bar of the parts in solid tints, 2 pt apart, and a one-line legend. A row's hover lights its
/// part and a part's hover lights its rows (DESIGN.md › Board).
private struct BoardProcessesBreakdownView: View {
    let kind: BoardPopoverKind
    let breakdown: BoardProcessesBreakdown
    /// The first reading is on its way (D356): a shape in the legend's line.
    let loads: Bool
    @Binding var lit: StatsCategory?

    private func tone(_ part: BoardProcessesBreakdown.Part) -> Color {
        guard let tint = part.tint else { return Theme.Look.Board.barTrack }
        let tones = kind == .cpu ? Theme.Look.Board.cpuParts : Theme.Look.Board.memoryParts
        return tones[min(tint, tones.count - 1)]
    }

    /// The part a hovered row lights: its kind's.
    private func isLit(_ part: BoardProcessesBreakdown.Part) -> Bool { lit == nil || part.category == lit }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            GeometryReader { geometry in
                let drawn = breakdown.parts.filter { $0.share > 0 }
                let room = max(0, geometry.size.width - BoardLayout.Popover.partsGap * CGFloat(max(drawn.count - 1, 0)))
                HStack(spacing: BoardLayout.Popover.partsGap) {
                    ForEach(drawn) { part in
                        tone(part).frame(width: room * CGFloat(min(max(part.share, 0), 1)))
                            .opacity(isLit(part) ? 1 : LookRing.dim)
                            .onHover { inside in lit = BoardProcessesSheet.lighting(lit, part: part.category, inside: inside) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Look.Board.barTrack)
            }
            .frame(height: BoardLayout.Popover.partsBar)
            .clipShape(Capsule())
            if !breakdown.parts.isEmpty {
                HStack(spacing: Theme.Space.s4) {
                    ForEach(breakdown.parts) { part in
                        HStack(spacing: Theme.Space.s2) {
                            swatch(part)
                            (Text(part.name).foregroundStyle(Theme.Look.Board.caption) + Text(" \(part.figure)").foregroundStyle(Theme.Look.Board.value))
                                .font(.scaled(.caption)).monospacedDigit().lineLimit(1)
                        }
                        .opacity(isLit(part) ? 1 : LookRing.dim)
                        .contentShape(Rectangle())
                        .onHover { inside in lit = BoardProcessesSheet.lighting(lit, part: part.category, inside: inside) }
                    }
                    Spacer(minLength: 0)
                }
            } else if loads {
                LoadingFigure(step: .caption, width: BoardLayout.Loading.name)
            } else {
                // An empty bar says why in words, not only to VoiceOver (before the first sample, or no split from macOS).
                Text(BoardProcessesSheet.noBreakdown).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(loads ? LookRegionStatus.collecting : breakdown.parts.isEmpty ? BoardProcessesSheet.noBreakdown : "Breakdown: \(breakdown.spoken)")
    }

    /// An 8 pt dot in the part's tint; the rest (idle, free) is outlined, since its fill is the track's (D224).
    @ViewBuilder private func swatch(_ part: BoardProcessesBreakdown.Part) -> some View {
        if part.tint == nil {
            Circle().strokeBorder(Theme.Look.Board.label, lineWidth: 1).frame(width: BoardLayout.Popover.swatch, height: BoardLayout.Popover.swatch)
        } else {
            Circle().fill(tone(part)).frame(width: BoardLayout.Popover.swatch, height: BoardLayout.Popover.swatch)
        }
    }
}

// MARK: Table

/// The table's own sheet body: everything under the header scrolls with the rows, as the Startup disk sheet's summary does.
struct BoardProcessesTableView: View {
    struct Actions {
        var close: () -> Void = {}
        var refresh: () -> Void = {}
        var activityMonitor: () -> Void = {}
        var monitorSettings: () -> Void = {}
        var pickMeasure: (BoardPopoverKind) -> Void = { _ in }
        var pickRange: (LookRange) -> Void = { _ in }
        var open: (LookTableRow) -> Void = { _ in }
        /// A row's right-click and accessibility actions: View Details and Reveal in Finder (D225).
        var menu: (LookTableRow) -> [BoardToolRowAction] = { _ in [] }
        var trailBack: (Int) -> Void = { _ in }
    }

    let kind: BoardPopoverKind
    let caption: String
    let refreshTip: String
    let lane: BoardProcessesLane
    let range: LookRange
    let covered: TimeInterval
    let breakdown: BoardProcessesBreakdown
    let chips: [BoardToolChip]
    /// The rows drawn, filtered and sorted; `empty` says why there are none.
    let rows: [LookTableRow]
    let empty: BoardProcessesSheet.Empty?
    let sort: LookTableSort
    @Binding var query: String
    @Binding var lit: StatsCategory?
    /// The rows keep their order while the pointer is inside them (`LookRowHold`'s rule): the ids at entry; nil outside.
    @Binding var held: [String]?
    @State private var pointerInside = false
    /// The row under the pointer, so a pointer moving to the next row of the same kind keeps its part lit whichever hover ends first.
    @State private var hoveredRow: String?
    var trail: [BoardCrumbStep] = []
    var actions = Actions()
    var pickTab: (StatsCategory?) -> Void = { _ in }
    var pickSort: (LookTableSort.Key) -> Void = { _ in }
    @FocusState.Binding var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A blank keeps the caption's line, so the sheet does not move when the first sample comes.
            BoardToolHeader(title: BoardProcessesSheet.title, caption: LoadingShapes.replaces(caption) ? " " : caption, offersScan: false, scanAgain: {}, stop: {}, close: actions.close,
                            trail: trail, trailBack: actions.trailBack) {
                BoardSheetButton(symbol: "arrow.clockwise", label: "Refresh", action: actions.refresh)
                    .keyboardShortcut("r", modifiers: .command)
                    .help(refreshTip)
                BoardProcessesMenu(activityMonitor: actions.activityMonitor, monitorSettings: actions.monitorSettings)
            }
            BoardToolList(ids: rows.map(\.id), rows: rows.count, lazy: true, focus: $focus, path: { _ in nil }, content: {
                controls
                tableRows
            })
            // The rows keep their order while the pointer is inside the list (`LookRowHold`'s rule).
            .onHover { inside in
                pointerInside = inside
                held = inside ? rows.map(\.id) : nil
            }
            // A filter, a chip or a sort lets the old order go; with the pointer still inside, the new order is held at once.
            .onChange(of: held) { _, now in if now == nil, pointerInside { held = rows.map(\.id) } }
        }
    }

    /// Everything above the rows: the measure's switch, the lane, the breakdown, the filter and the column titles.
    @ViewBuilder private var controls: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            BoardProcessesSegmented(items: BoardProcessesSheet.measures().map { .init(id: $0.kind, title: $0.title) }, picked: kind,
                                    label: "Measure", pick: actions.pickMeasure)
                .fixedSize()
            BoardProcessesLaneView(kind: kind, lane: lane, range: range, covered: covered, pickRange: actions.pickRange)
            BoardProcessesBreakdownView(kind: kind, breakdown: breakdown, loads: breakdown.parts.isEmpty && LoadingShapes.replaces(lane.figure), lit: $lit)
            HStack(alignment: .top, spacing: Theme.Space.s3) {
                filterField
                BoardToolChips(chips: chips) { id in pickTab(BoardProcessesSheet.tab(forChip: id)) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            columnTitles
        }
        .padding(.bottom, Theme.Space.s1)
    }

    private var filterField: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: "magnifyingglass").font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption).accessibilityHidden(true)
            TextField("", text: $query, prompt: Text(BoardProcessesSheet.filterPrompt).foregroundStyle(Theme.Look.Board.caption))
                .textFieldStyle(.plain).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                .accessibilityLabel(BoardProcessesSheet.filterPrompt)
        }
        .padding(.horizontal, Theme.Space.s3)
        .frame(width: BoardProcessesLayout.filterWidth, height: BoardLayout.sheetChip)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }

    private var figureWidth: CGFloat { kind == .cpu ? BoardProcessesLayout.cpuFigure : BoardProcessesLayout.memoryFigure }

    /// The column titles over the rows' columns: Process, the measure (sorted, with its direction) and `Last 5 min` on CPU.
    private var columnTitles: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            sortTitle(BoardProcessesSheet.processColumn, key: .name).padding(.leading, BoardLayout.sheetPicture + BoardLayout.sheetRowSpace)
            Spacer(minLength: Theme.Space.s3)
            sortTitle(BoardProcessesSheet.columnTitle(kind), key: .main).frame(width: figureWidth, alignment: .trailing)
            if kind == .cpu {
                sortTitle(BoardProcessesSheet.lastColumn, key: .last).frame(width: BoardProcessesLayout.sparkline.width, alignment: .leading)
            }
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
    }

    private func sortTitle(_ title: String, key: LookTableSort.Key) -> some View {
        let sorted = sort.key == key
        return Button { pickSort(key) } label: {
            HStack(spacing: Theme.Space.s1) {
                Text(title).font(.scaled(.caption)).foregroundStyle(sorted ? Theme.Look.Board.value : Theme.Look.Board.caption).lineLimit(1).fixedSize()
                if sorted {
                    Image(systemName: sort.ascending ? "chevron.up" : "chevron.down").font(.icon(.micro, .value))
                        .foregroundStyle(Theme.Look.Board.value).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.handPlain)
        .help(BoardProcessesSheet.sortHelp(title: title, sorted: sorted, ascending: sort.ascending))
        .accessibilityLabel(BoardProcessesSheet.sortHelp(title: title, sorted: sorted, ascending: sort.ascending))
        .accessibilityAddTraits(sorted ? .isSelected : [])
    }

    @ViewBuilder private var tableRows: some View {
        if let empty, LoadingShapes.replaces(empty.text) {
            VStack(spacing: 0) {
                ForEach(0..<LoadingShapes.rows, id: \.self) { index in
                    LoadingRow(index: index, picture: BoardLayout.sheetPicture, height: BoardLayout.sheetRow, gap: BoardLayout.sheetRowSpace)
                }
            }
            .padding(.horizontal, BoardLayout.sheetRowInset)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(empty.text)
        } else if let empty {
            Text(empty.text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).frame(maxWidth: .infinity, minHeight: BoardLayout.sheetRow)
        }
        // Direct children of the list's lazy stack, so a long table builds only the rows that scroll into view.
        BoardRows(rows) { row in processRow(row) }
    }

    private func processRow(_ row: LookTableRow) -> some View {
        let figure = row.figure.map { row.figureMark.write($0) } ?? "—"
        let sparkline: AnyView? = if case .trend(let values) = row.last {
            AnyView(LookTrend(values: values, color: Theme.Look.Board.cpu)
                .frame(width: BoardProcessesLayout.sparkline.width, height: BoardProcessesLayout.sparkline.height)
                .accessibilityHidden(true))
        } else { nil }
        return BoardToolRow(id: row.id, name: row.name, reason: BoardProcessesSheet.subline(row), size: figure,
                            sizeSpoken: [row.figureMark.spokenLead, row.figure ?? "unavailable"].filter { !$0.isEmpty }.joined(separator: " "),
                            reservesTick: false, columns: BoardToolRowColumns(sizeWidth: figureWidth), accessory: sparkline,
                            lit: lit != nil && BoardProcessesSheet.part(of: row.category, measure: kind) == lit, focus: $focus,
                            actions: actions.menu(row), disclose: { actions.open(row) },
                            picture: { StatsRowIconView(icon: row.icon, size: BoardLayout.sheetPicture) },
                            hover: { EmptyView() }, details: { EmptyView() })
            .onHover { inside in
                let part = BoardProcessesSheet.part(of: row.category, measure: kind)
                if inside {
                    hoveredRow = row.id
                    lit = BoardProcessesSheet.lighting(lit, part: part, inside: true)
                } else if hoveredRow == row.id {
                    hoveredRow = nil
                    lit = BoardProcessesSheet.lighting(lit, part: part, inside: false)
                }
            }
    }
}

// MARK: Host

/// The sheet on the window's live state. It reads what the window already holds (the process list, the machine record, the panel's own
/// reads) and starts nothing; Refresh reads the process list again, as the pages' Refresh does.
struct BoardProcessesSheetHost: View {
    let state: AppState
    let measure: BoardPopoverKind
    @State private var query: String
    @State private var tab: StatsCategory?
    @State private var sort: LookTableSort
    @State private var selection = StatsDetailSelection()
    @State private var lit: StatsCategory?
    @State private var held: [String]?
    @State private var opens: String?
    @State private var openGroups: Set<ProcessKindGroup.Key>
    @FocusState private var focus: String?
    @Environment(\.windowVisible) private var windowVisible

    init(state: AppState, measure: BoardPopoverKind, initial: BoardProcessesInitial = BoardProcessesInitial()) {
        self.state = state
        self.measure = measure
        _query = State(initialValue: initial.query)
        _tab = State(initialValue: initial.tab)
        _sort = State(initialValue: initial.sort ?? state.settings.openingProcessSort)
        _opens = State(initialValue: initial.open)
        _openGroups = State(initialValue: initial.openGroups)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: WindowClock.step(5, visible: windowVisible))) { context in
            BoardSheetFrame(close: close) { content(now: context.date) }
        }
        .onDisappear { selection.close(in: state) }
    }

    private func close() {
        selection.close(in: state)
        state.boardSheet = nil
    }

    private var sessions: [AgentSession] { state.readsAgents ? state.agentSessions : [] }

    @ViewBuilder private func content(now: Date) -> some View {
        let (ranked, index) = state.rankedCache.ranked(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion,
                                                       groups: state.groups, sessions: sessions)
        if let opened = selection.opened {
            BoardProcessesAppLevelHost(state: state, opened: opened, ranked: ranked, measure: measure, trail: state.boardCrumb(now: now),
                                       initiallyOpen: openGroups, actions: levelActions)
        } else if let session = selection.session {
            BoardProcessesSessionLevelHost(state: state, opened: session, measure: measure, trail: state.boardCrumb(now: now),
                                           initiallyOpen: openGroups, actions: levelActions)
        } else {
            table(index: index, ranked: ranked, now: now)
        }
    }

    private var levelActions: BoardProcessesLevelView.Actions {
        BoardProcessesLevelView.Actions(close: close, back: { selection.close(in: state) },
                                        trailBack: { steps in
                                            selection.close(in: state)
                                            state.boardBack(steps: steps)
                                        })
    }

    private func table(index: LookTableActions.Index, ranked: [AppGroup], now: Date) -> some View {
        let all = BoardProcessesSheet.withTrendSort(measure == .cpu ? state.rankedCache.cpuRows(
            groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion, groups: state.groups, sessions: sessions,
            cores: state.logicalCores, history: state.history) : state.rankedCache.memoryRows(
            groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion, groups: state.groups, sessions: sessions,
            totalBytes: state.memoryTotalBytes))
        let waiting = state.unsampledWords
        let sorted = BoardProcessesSheet.shown(all, tab: tab, query: query, sort: sort)
        let rows = held.map { ProcessKindGroups.holding(sorted, key: \.id, order: $0) } ?? sorted
        let history = state.machine?.lookHistory() ?? LookHistory(MachineRecord(), day: LookDayRecord())
        let laneData = measure == .cpu ? state.machine?.cpuLane(range: state.lookRange)
            : state.machine?.memoryLane(range: state.lookRange, totalBytes: state.systemUsage?.memoryTotalBytes ?? 0)
        let fallback = (line: LookLine.empty, span: LookRange.effective(state.lookRange, covered: 0).span)
        let drawn = laneData ?? fallback
        let since = history.since(for: state.lookRange, measures: [measure == .cpu ? .cpu : .memoryUsed])
        let lane = BoardProcessesLane.make(measure, usage: state.systemUsage, sampling: state.sampledAt == nil && state.listError == nil,
                                           line: drawn.line, span: drawn.span, since: since, thermal: state.statsFacts.thermal.level)
        let breakdown = measure == .cpu ? BoardProcessesBreakdown.cpu(LookCPUModel.breakdown(all, listCPU: state.listCPUPercent))
            : BoardProcessesBreakdown.memory(usage: state.systemUsage)
        let count = state.sampledAt == nil ? nil : state.processes.count
        return BoardProcessesTableView(
            kind: measure, caption: BoardProcessesSheet.caption(count: count, sampledAt: state.sampledAt, now: now, waiting: waiting),
            refreshTip: LookProcessTableWords.refreshTip(sampledAt: state.sampledAt, now: now), lane: lane, range: state.lookRange,
            covered: history.covered, breakdown: breakdown, chips: BoardProcessesSheet.chips(all, tab: tab), rows: rows,
            empty: BoardProcessesSheet.empty(shown: rows, all: all, tab: tab, query: query, waiting: waiting), sort: sort, query: $query, lit: $lit,
            held: $held, trail: state.boardCrumb(now: now),
            actions: BoardProcessesTableView.Actions(
                close: close, refresh: { state.requestRefresh() }, activityMonitor: { LookActivityMonitor.open() },
                monitorSettings: { state.showSettings(.monitor) },
                pickMeasure: pickMeasure, pickRange: { state.lookRange = $0 }, open: { open($0, ranked: ranked) },
                menu: { row in menu(row, index: index, ranked: ranked) }, trailBack: { state.boardBack(steps: $0) }),
            pickTab: { tab = $0; held = nil }, pickSort: { sort = sort.picking($0); held = nil }, focus: $focus)
            .onChange(of: query) { held = nil }
            .onAppear { openInitial(ranked: ranked) }
    }

    /// A measure's switch moves within the open sheet (`BoardSheet.processes`); Memory has no `Last 5 min` to sort by.
    private func pickMeasure(_ next: BoardPopoverKind) {
        guard next != measure else { return }
        if next == .memory, sort.key == .last { sort = .main }
        held = nil
        state.boardSheet = .processes(next)
    }

    private func open(_ row: LookTableRow, ranked: [AppGroup]) {
        _ = selection.choose(row: row.id, ranked: ranked, sessions: sessions, in: state)
        held = nil
    }

    private func openInitial(ranked: [AppGroup]) {
        guard let id = opens else { return }
        opens = nil
        _ = selection.choose(row: id, ranked: ranked, sessions: sessions, in: state)
    }

    /// View Details and Reveal in Finder (D225), the items today's tables hold (`LookTableActions.Index.menu`); a row whose app left offers
    /// neither.
    private func menu(_ row: LookTableRow, index: LookTableActions.Index, ranked: [AppGroup]) -> [BoardToolRowAction] {
        index.menu(for: row, open: { open($0, ranked: ranked) }).filter(\.enabled).map { item in BoardToolRowAction(title: item.title, run: item.action) }
    }
}
