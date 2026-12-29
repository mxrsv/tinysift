import SwiftUI
import TinyEngine

// The Processes sheet's level (spec 2026-12-13-widget-board, D99, D219 to D223, D226): an app's, a background process's, a fold's or an
// agent session's detail, in place of the table with a crumb (`Processes › Google Chrome`) and Back (⌘[), never a side panel. It keeps
// every part of today's panel: its figures, the 5-minute strip, the process tree in its kind groups with each process's Quit, Force Quit
// and Copy PID, and Ports; Reveal in Finder, Force Quit and Quit (`Quit all N` on a fold) sit in the footer. Every action goes through
// `StatsDetailActions` and `AgentsDetailActions`, which only ask: `ActionState` shows `ConfirmDialog` before anything runs, and every
// Quit is bound to the PID plus start time it was read with.
//
// Public API
//   BoardProcessesLevelView(level:...)      the header, the figures, the list and the footer, from one `BoardProcessesLevel`
//   BoardProcessesAppLevelHost              an app's or process's level on the window's live reads
//   BoardProcessesSessionLevelHost          an agent session's level on the window's live reads

struct BoardProcessesLevelView: View {
    struct Actions {
        var close: () -> Void = {}
        /// One step back: the level first (D158).
        var back: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        var perform: (StatsDetailAction) -> Void = { _ in }
        var performLine: (StatsDetailLineAction, StatsDetailLine) -> Void = { _, _ in }
    }

    let level: BoardProcessesLevel
    let trail: [BoardCrumbStep]
    var ports: [UInt16] = []
    /// Why the ports could not be read (`AppState.listenersError`); nil when they could.
    var portsError: String?
    /// The group's 5-minute CPU series; drawn only while the sheet's measure is CPU.
    var cpuSeries: ResourceSeries?
    var initiallyOpen: Set<ProcessKindGroup.Key> = []
    var actions = Actions()
    @State private var open: Set<ProcessKindGroup.Key>?
    /// `[I 4]` (D219): the rows' order when the pointer entered the list; nil while it is outside, so a refresh never moves a row under it.
    @State private var held: ProcessDetailHeldOrder?
    @FocusState private var focus: String?

    var body: some View {
        let shown = level.holding(held)
        let expanded = ProcessKindGroups.expanded(open ?? initiallyOpen, in: shown.rows, key: \.id, count: { $0.source.count })
        VStack(alignment: .leading, spacing: 0) {
            header
            BoardToolList(ids: shown.rows.map { $0.id.rowID }, rows: shown.rows.count, focus: $focus, path: { _ in nil }, content: {
                figures
                processes(shown, expanded: expanded)
                portsSection
            })
            .onHover { inside in held = inside ? shown.order : nil }
            footer
        }
        // [I 5]: a group that shrank to one process, or left, closes for good.
        .onChange(of: level.model.rows.filter { $0.count > 1 }.map(\.key)) { _, openable in
            if let current = open { open = current.intersection(openable) }
        }
    }

    // MARK: Header

    /// The one crumb line (D158): where the person came from, then `Processes`, then this level in white; Close on its right. Under it the
    /// app's mark, its name and what it is.
    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .center, spacing: Theme.Space.s4) {
                BoardSheetCrumb(steps: crumbSteps, back: actions.back)
                Spacer(minLength: Theme.Space.s4)
                BoardSheetButton(symbol: "xmark", label: "Close", action: actions.close).keyboardShortcut(.cancelAction).help("Close")
            }
            HStack(spacing: Theme.Space.s3) {
                StatsRowIconView(icon: level.model.mark, size: BoardLayout.sheetButton)
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    HStack(spacing: Theme.Space.s2) {
                        Text(verbatim: level.title).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                            .truncationMode(.middle).mayCutOff().accessibilityAddTraits(.isHeader)
                        if let badge = level.model.badge {
                            Text(verbatim: badge).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).numerals().fixedSize()
                        }
                    }
                    Text(verbatim: level.model.kind).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
                }
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.top, BoardLayout.sheetInset - BoardLayout.handleTop - BoardLayout.handleHeight)
        .padding(.bottom, Theme.Space.s4)
    }

    private var crumbSteps: [BoardSheetCrumb.Step] {
        let before = BoardSheetCrumb.trail(trail, back: actions.trailBack)
        return before + [BoardSheetCrumb.Step(id: before.count, name: BoardProcessesSheet.title, open: actions.back),
                         BoardSheetCrumb.Step(id: before.count + 1, name: level.crumb, open: nil)]
    }

    // MARK: Figures

    /// Today's lead and stats (D219): CPU's lead in `% of one core` with `of this Mac` beside it (`CPUScale`); the stats of
    /// `ProcessDetailClustersModel.stats`, where `5 min` is the signed memory change; the 5-minute strip on CPU only.
    private var figures: some View {
        let model = level.model
        return VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(verbatim: model.figure).font(Theme.number(.title)).lineLimit(1).fixedSize()
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: model.unit).foregroundStyle(Theme.Look.Board.label)
                    if !model.figureMark.trail.isEmpty { Text(verbatim: model.figureMark.trail).foregroundStyle(Theme.Look.Board.caption) }
                }
                .font(.scaled(.label, .value)).lineLimit(1).fixedSize()
                if let scale = model.scale {
                    Text(verbatim: scale).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
                        .truncationMode(.tail).padding(.leading, Theme.Space.s1)
                }
            }
            .foregroundStyle(model.ended ? Theme.Look.Board.caption : Theme.Look.Board.value)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([model.figureMark.spokenLead, model.figure, model.unit, model.scale].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "))
            HStack(alignment: .top, spacing: Theme.Space.s4) {
                ForEach(model.stats.indices, id: \.self) { index in
                    let stat = model.stats[index]
                    VStack(alignment: .leading, spacing: Theme.Space.s1) {
                        Text(verbatim: stat.value).font(Theme.number(.subfigure)).lineLimit(1)
                            // A 5-minute growth at SP95's line says so in the board's warning orange, never red (red is irreversible).
                            .foregroundStyle(model.ended ? Theme.Look.Board.caption : stat.critical ? Theme.Look.Board.warning : Theme.Look.Board.value)
                        Text(verbatim: stat.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            if level.measure == .cpu, !model.ended, let cpuSeries {
                VStack(spacing: Theme.Space.s1) {
                    FiveMinuteStrip(series: cpuSeries, oneCore: true, height: BoardProcessesLayout.strip, insideCaptions: false)
                        .environment(\.readingHue, ReadingHue(base: ReadingHue.Pair(dark: Theme.Look.Board.cpuHex, light: Theme.Look.Board.cpuHex)))
                    HStack {
                        Text(verbatim: "5 min ago")
                        Spacer(minLength: Theme.Space.s2)
                        Text(verbatim: "Now")
                    }
                    .font(.scaled(.micro)).foregroundStyle(Theme.Look.Board.caption).accessibilityHidden(true)
                }
            }
            if let spends = model.spends {
                HStack {
                    Text(verbatim: "Spends").foregroundStyle(Theme.Look.Board.caption)
                    Spacer(minLength: Theme.Space.s2)
                    Text(verbatim: spends.text).foregroundStyle(spends.isLow ? Theme.Look.Board.warning : Theme.Look.Board.value)
                }
                .font(.scaled(.body)).accessibilityElement(children: .combine)
            }
        }
        .padding(.bottom, Theme.Space.s4)
    }

    // MARK: Processes

    private var figureWidth: CGFloat { BoardProcessesLayout.cpuFigure }

    private func processes(_ shown: BoardProcessesLevel, expanded: Set<ProcessKindGroup.Key>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: BoardLayout.sheetRowSpace) {
                Text(BoardProcessesSheet.processesHeading).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Space.s3)
                // The columns are CPU then Memory on every row, the sheet's measure first in the order of the rows (D223).
                Text(BoardProcessesSheet.cpuColumn).frame(width: figureWidth, alignment: .trailing)
                Text(BoardProcessesSheet.memoryColumn).frame(width: BoardProcessesLayout.memoryFigure, alignment: .trailing)
                Color.clear.frame(width: 2 * BoardLayout.rowButton + BoardLayout.sheetRowSpace + Theme.Space.s1, height: 1)
            }
            .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
            .padding(.bottom, Theme.Space.s1)
            // The heading starts on the level's left edge with its figures, strip and Ports; the column titles end where the rows' do.
            .padding(.trailing, BoardLayout.sheetRowInset)
            BoardRows(shown.rows) { row in rowView(row, expanded: expanded) }
        }
    }

    /// A kind group or one process, 28 pt (D90); a group opens its processes inside itself as 26 pt rows (D91, D222), none cut.
    private func rowView(_ row: BoardProcessesLevel.Row, expanded: Set<ProcessKindGroup.Key>) -> some View {
        let source = row.source
        let isOpen = expanded.contains(row.id)
        let figures = columns(cpu: row.cpu, memory: row.memory, line: source.count == 1 ? source.line : nil)
        return BoardToolRow(
            id: row.id.rowID, name: source.title, detail: source.count > 1 ? "×\(source.count)" : source.note,
            reason: source.line.map { "PID \($0.pid)" }.flatMap { $0 == source.title ? nil : $0 }, size: row.cpu.mark.write(row.cpu.text),
            sizeSpoken: "CPU \(row.cpu.spoken), memory \(row.memory.spoken)", reservesTick: false, open: isOpen, insetsDetails: false,
            columns: BoardToolRowColumns(sizeWidth: figureWidth), accessory: figures.accessory, indent: CGFloat(source.depth) * BoardProcessesLayout.indent,
            focus: $focus, actions: figures.actions,
            disclose: source.count > 1 ? { toggle(row.id, expanded: expanded) } : nil,
            picture: { picture(source.icon) }, hover: { EmptyView() },
            details: {
                VStack(spacing: 0) {
                    ForEach(row.children) { child in childRow(child) }
                }
                .padding(.vertical, Theme.Space.s1)
            })
        // The real process names (PD-U03), as today's panel's row says them.
        .help(source.tooltip)
    }

    private func toggle(_ key: ProcessKindGroup.Key, expanded: Set<ProcessKindGroup.Key>) {
        open = expanded.symmetricDifference([key])
    }

    /// The Memory column and the process's `⋯`, drawn after the CPU figure; the actions its menu holds, for the right-click and VoiceOver.
    private func columns(cpu: BoardProcessesLevel.Figure, memory: BoardProcessesLevel.Figure, line: StatsDetailLine?)
        -> (accessory: AnyView, actions: [BoardToolRowAction]) {
        let ended = level.model.ended
        let accessory = AnyView(
            HStack(spacing: BoardLayout.sheetRowSpace) {
                Text(verbatim: memory.mark.write(memory.text)).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                    .foregroundStyle(ended ? Theme.Look.Board.caption : Theme.Look.Board.value)
                    .frame(width: BoardProcessesLayout.memoryFigure, alignment: .trailing).accessibilityHidden(true)
                BoardProcessMenu(line: ended ? nil : line, perform: actions.performLine).padding(.leading, Theme.Space.s1)
            })
        let rowActions = (ended ? nil : line).map { line in line.actions.map { action in
            BoardToolRowAction(title: "\(action.title) \(line.name), PID \(line.pid)") { actions.performLine(action, line) }
        } } ?? []
        return (accessory, rowActions)
    }

    @ViewBuilder private func picture(_ icon: ProcessDetailRow.Icon) -> some View {
        switch icon {
        case .mark: StatsRowIconView(icon: level.model.mark, size: BoardLayout.sheetPicture)
        case .kind(let kind): Image(systemName: kind.symbol).font(.icon(.small)).foregroundStyle(Theme.Look.Board.label)
        case .process: Image(systemName: "apple.terminal").font(.icon(.small)).foregroundStyle(Theme.Look.Board.label)
        }
    }

    /// One process under an open group: its name, then `PID n`, its CPU and Memory in the columns of the rows above, its `⋯`.
    private func childRow(_ child: BoardProcessesLevel.Child) -> some View {
        let ended = level.model.ended
        return HStack(spacing: BoardLayout.sheetRowSpace) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(verbatim: child.line.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    .truncationMode(.middle).mayCutOff()
                Text(verbatim: "PID \(child.line.pid)").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
            }
            Spacer(minLength: Theme.Space.s2)
            Text(verbatim: child.cpu.mark.write(child.cpu.text)).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(ended ? Theme.Look.Board.caption : Theme.Look.Board.value).frame(width: figureWidth, alignment: .trailing)
            Text(verbatim: child.memory.mark.write(child.memory.text)).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(ended ? Theme.Look.Board.caption : Theme.Look.Board.value)
                .frame(width: BoardProcessesLayout.memoryFigure, alignment: .trailing)
            BoardProcessMenu(line: ended ? nil : child.line, perform: actions.performLine).padding(.leading, Theme.Space.s1)
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .padding(.leading, BoardProcessesLayout.childLeading)
        .padding(.trailing, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardProcessesLayout.processRow)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(child.line.name), PID \(child.line.pid), CPU \(child.cpu.spoken), memory \(child.memory.spoken)")
        .help("\(child.line.name)\nPID \(child.line.pid)")
    }

    // MARK: Ports

    @ViewBuilder private var portsSection: some View {
        if !level.model.ended, !ports.isEmpty || portsError != nil {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                Text(BoardProcessesSheet.portsHeading).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
                    .accessibilityAddTraits(.isHeader)
                if !ports.isEmpty {
                    HStack(spacing: Theme.Space.s2) { ForEach(ports, id: \.self) { PortChip(port: $0) } }
                } else if let portsError {
                    Text(verbatim: portsError).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, Theme.Space.s4)
        }
    }

    // MARK: Footer

    /// D219, D226: the quiet buttons at the left, Force Quit on the destructive fill then Quit on System Blue at the right; neither ends in
    /// `…`. An ended process says so and offers nothing; a protected one says why and offers only the quiet ones.
    private var footer: some View {
        let model = level.model
        return HStack(spacing: Theme.Space.s3) {
            if model.ended {
                note(StatsDetailPanelModel.endedNote)
            } else {
                ForEach(level.quiet, id: \.self) { action in
                    Group {
                        if action == .revealInFinder {
                            BoardFinderButton(size: BoardLayout.sheetButton) { actions.perform(action) }
                        } else {
                            BoardSheetButton(title: action.title) { actions.perform(action) }
                        }
                    }
                    .accessibilityLabel(BoardProcessesFooter.label(action, title: level.title))
                }
                if let refusal = model.refusal { note(refusal) }
            }
            Spacer(minLength: Theme.Space.s4)
            if !model.ended {
                if let force = level.forceQuit {
                    BoardDestructiveButton(title: force.title) { actions.perform(force) }
                        .accessibilityLabel(BoardProcessesFooter.label(force, title: level.title))
                }
                if let quit = level.quit {
                    BoardActionButton(title: quit.title) { actions.perform(quit) }
                        .accessibilityLabel(BoardProcessesFooter.label(quit, title: level.title))
                }
            }
        }
        // An ended process leaves only words: the footer keeps a button's height, so its rim does not move.
        .frame(minHeight: BoardLayout.sheetButton)
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
    }
}

extension ProcessKindGroup.Key {
    /// The row's id for focus and the arrow keys.
    var rowID: String {
        switch self {
        case .app: "app"
        case .kind(let kind): "kind-\(kind)"
        case .process(let identity): "process-\(identity.pid)-\(identity.startTime)"
        }
    }
}

/// A process's `⋯` (SP88): Quit, Force Quit and Copy PID, always shown on a live process; a process core refuses says why and offers Copy
/// PID only. The app's own line, an ended process and a protected one's Quit have none.
private struct BoardProcessMenu: View {
    let line: StatsDetailLine?
    let perform: (StatsDetailLineAction, StatsDetailLine) -> Void

    var body: some View {
        if let line, line.isLive, !line.actions.isEmpty {
            // The shared boxed `⋯` at the row button's size: a borderless `Menu` drops its label's circle and 20 pt frame, which moved
            // this row's figures off the columns of the rows without one.
            let refusal = line.refusal.map { [LookMenuItem(title: $0, enabled: false, action: {})] } ?? []
            LookMenuButton(items: refusal + line.actions.map { action in LookMenuItem(title: action.title) { perform(action, line) } },
                           label: "Actions for \(line.name), PID \(line.pid)", boxed: true, height: BoardLayout.rowButton,
                           icon: .micro)
                .help("Actions for \(line.name), PID \(line.pid)")
        } else {
            Color.clear.frame(width: BoardLayout.rowButton, height: BoardLayout.rowButton)
        }
    }
}

// MARK: Hosts

/// An app's, background process's or fold's level on the window's live reads: today's `StatsDetailPanel`, built in the sheet's frame.
struct BoardProcessesAppLevelHost: View {
    let state: AppState
    let opened: AppGroup
    let ranked: [AppGroup]
    let measure: BoardPopoverKind
    let trail: [BoardCrumbStep]
    var initiallyOpen: Set<ProcessKindGroup.Key> = []
    var actions: BoardProcessesLevelView.Actions

    var body: some View {
        let bound = RAMGroupActions.main(of: opened)?.identity
        // The group that holds the bound process now: its lines follow it into a fold that formed or broke (SP86); its figures are the
        // panel's own PID reads where it has them (SP96).
        let current = bound.flatMap { id in ranked.first { $0.members.contains { $0.identity == id } } }.map { state.withDetailReads($0) }
        let shown = current ?? opened
        let page: PopoverLead = measure == .cpu ? .cpu : .memory
        let total = state.systemUsage?.memoryTotalBytes
        let cpu = state.cpuSeries(of: shown), memory = state.memorySeries(of: shown)
        let panel = StatsDetailPanelModel.make(opened: opened, current: current, page: page, cpu: cpu, memory: memory, totalMemory: total,
                                               ports: RAMGroupActions.ports(of: shown, in: state), live: state.detailProcesses)
        let model = ProcessDetailClustersModel.app(panel, group: shown, roles: state.detailRoles, cpu: cpu, memory: memory, totalMemory: total,
                                                   browser: BrowserBundle.isBrowser(shown.bundlePath), cores: Int(state.systemUsage?.logicalCores ?? 0))
        let readings = Dictionary(shown.members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let level = BoardProcessesLevel(model: model, readings: readings, measure: measure, crumb: shown.name)
        var wired = actions
        wired.perform = { StatsDetailActions.perform($0, opened: opened, current: current, state: state) }
        wired.performLine = { StatsDetailActions.perform($0, line: $1, state: state) }
        return BoardProcessesLevelView(level: level, trail: trail, ports: model.ports, portsError: state.listenersError, cpuSeries: cpu,
                                       initiallyOpen: initiallyOpen, actions: wired)
            .id(model.bound)
    }
}

/// An agent session's level (D220): today's `AgentSessionDetailPanel` in the sheet's frame, with the last live copy kept so a session that
/// ends while it is open says so, and the level closing when the board has nothing to show (Agents off, waiting for a sample).
struct BoardProcessesSessionLevelHost: View {
    let state: AppState
    let opened: AgentSession
    let measure: BoardPopoverKind
    let trail: [BoardCrumbStep]
    var initiallyOpen: Set<ProcessKindGroup.Key> = []
    var actions: BoardProcessesLevelView.Actions
    @State private var lastLive: AgentSession?
    @State private var keep = AgentsPanelKeep()

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let board = AgentsBoardModel(state.agentsBoardInputs(held: nil, locked: false, now: now))
        let panel = keep.shown(fresh: state.agentsSessionPanel(board, opened: lastLive ?? opened, now: now), waiting: board.waiting)
        let closes = AgentsPanelKeep.closes(open: .session(opened.id), shown: panel, waiting: board.waiting)
        Group {
            if let panel { levelView(panel) }
        }
        .onChange(of: state.sampledAt) {
            if let live = state.agentSessions.first(where: { $0.id == opened.id }) { lastLive = live }
        }
        .onChange(of: opened.id) {
            lastLive = nil
            keep.reset()
        }
        .onChange(of: closes, initial: true) { if closes { actions.back() } }
    }

    private func levelView(_ panel: AgentsDetailPanelModel) -> BoardProcessesLevelView {
        let session = state.withDetailReads(state.agentSessions.first { $0.id == opened.id } ?? lastLive ?? opened)
        let model = ProcessDetailClustersModel.session(panel, session: session, live: state.detailProcesses,
                                                       totalMemory: state.systemUsage?.memoryTotalBytes)
        let alive = Dictionary(state.detailProcesses.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let readings = Dictionary(session.members.map { ($0.identity, alive[$0.identity] ?? $0) }, uniquingKeysWith: { first, _ in first })
        let level = BoardProcessesLevel(model: model, readings: readings, measure: .cpu, crumb: "\(session.tool.displayName) · \(session.label)")
        var wired = actions
        wired.perform = { AgentsDetailActions.perform($0, panel: panel, state: state) }
        wired.performLine = { AgentsDetailActions.perform($0, line: $1, panel: panel, state: state) }
        return BoardProcessesLevelView(level: level, trail: trail, ports: model.ports, portsError: state.listenersError,
                                       cpuSeries: state.cpuSeries(of: session.usage), initiallyOpen: initiallyOpen, actions: wired)
    }
}
