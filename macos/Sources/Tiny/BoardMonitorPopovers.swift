import AppKit
import SwiftUI

// The popovers under the Monitor tab's tiles (spec 2026-12-13-widget-board, D363): each on one solid surface, its groups told apart by room,
// with a fill only on its buttons and the row under the pointer.
//
// Public API
//   BoardMonitorDetailHost          Ports, Battery, Network or Heat on the window's live state
//   BoardClaudeWaitHost             Claude Code's limit before it has said any
//   Board…PopoverView(detail:...)   each popover from plain values, which a scene draws

private struct MonitorPopoverPanel<Content: View>: View {
    let glyph: BoardTileContent.Glyph
    let title: String
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.Grain.inset) {
            HStack(spacing: Theme.Space.s2) {
                BoardGlyph(glyph: glyph).frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
                Text(title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Space.s2)
                BoardSheetButton(symbol: "xmark", label: "Close \(title) details", size: BoardLayout.Popover.close, filled: false, action: close)
                    .padding(.trailing, -Theme.Space.s2)
            }
            // The figure stands right under the name, closer than the groups after it.
            .padding(.bottom, -Theme.Space.s3)
            content()
        }
        .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
        .padding(BoardLayout.Grain.inset)
        .frame(width: BoardLayout.Popover.width, alignment: .leading)
        .monitorPopoverSurface()
        .environment(\.colorScheme, .dark)
    }
}

private struct MonitorFigure: View {
    let figure: String?
    /// The figure is on its way, so its place is held.
    var loading = false
    let caption: String?
    var warning: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            if let figure {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                    GrainTileFace.text(figure, step: .figure)
                    if let warning {
                        Label(warning, systemImage: "exclamationmark.triangle").font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.Grain.warning)
                    }
                }
            } else if loading {
                LoadingFigure(step: .figure, width: BoardLayout.Loading.tallFigure).accessibilityElement(children: .ignore)
                    .accessibilityLabel(LookRegionStatus.collecting)
            } else {
                Text(LookRegionStatus.unavailable).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value)
            }
            if let caption { Text(caption).monospacedDigit().fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// `6 h ago` and `Now` under a chart.
private struct MonitorAxis: View {
    let labels: [String]

    var body: some View {
        if labels.count == 2 {
            HStack {
                Text(labels[0])
                Spacer(minLength: 0)
                Text(labels[1])
            }
            .font(.scaled(.micro))
        }
    }
}

/// A quiet name and its figure on one line: `Health 91 %`.
private struct MonitorFact: View {
    let name: String
    let value: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Text(name)
            GrainTileFace.text(value ?? BoardPopoverRow.unread, step: .lead)
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value ?? "unavailable")")
    }
}

private struct MonitorButton: View {
    let title: String
    var primary = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous)
        Text(title).font(.scaled(.body, .value)).foregroundStyle(primary ? Theme.Look.Board.onAction : Theme.Look.Board.value).lineLimit(1)
            .frame(maxWidth: .infinity).frame(height: BoardLayout.Grain.button)
            .background(primary ? Theme.Look.Board.action : hovering ? Theme.Look.Board.Grain.raisedHover : Theme.Look.Board.Grain.raised, in: shape)
            .contentShape(shape)
            .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, action: action)
            .handCursor()
            .onHover { hovering = $0 }
            .accessibilityAddTraits(.isButton)
    }
}

/// A row's ground, its Quit under the pointer or with keyboard focus, and the same Quit for VoiceOver.
private struct MonitorRow<Lead: View, Trail: View>: View {
    let spoken: String
    /// The Quit's own words, and what it does; nil for a row that offers none.
    let quit: (title: String, spoken: String, action: () -> Void)?
    /// Opens the row in the browser, before its Quit; nil for a row with no page.
    var browse: (spoken: String, action: () -> Void)?
    var pointed = false
    @ViewBuilder let lead: () -> Lead
    @ViewBuilder let trail: () -> Trail
    @State private var hovering = false
    @State private var quitFocused = false
    @State private var browseFocused = false

    var body: some View {
        let lit = hovering || pointed
        HStack(spacing: Theme.Space.s2) {
            lead()
            // With two buttons on the row, the name gets every point it can.
            Spacer(minLength: browse == nil ? Theme.Space.s2 : 0)
            HStack(spacing: 0) {
                if quit != nil || browse != nil { controls }
                HStack(spacing: Theme.Space.s2) { trail() }
            }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: BoardLayout.Popover.row)
        .background(lit ? Theme.Look.Board.Grain.raised : Color.clear, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityActions {
            if let browse { Button(browse.spoken, action: browse.action) }
            if let quit { Button(quit.spoken, action: quit.action) }
        }
    }

    private var controls: some View {
        let shown = hovering || pointed || quitFocused || browseFocused
        return HStack(spacing: Theme.Space.s1) {
            if let browse { globe(browse) }
            if let quit {
                Text(quit.title).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
                    .background(quitFocused ? Theme.Look.Board.quitFillHover : Theme.Look.Board.quitFill, in: Capsule())
                    .contentShape(Capsule())
                    .statsActivatable(cornerRadius: BoardLayout.Popover.row / 2, focusShown: { quitFocused = $0 }, action: quit.action)
                    .handCursor()
                    .help(quit.spoken)
            }
        }
        .opacity(shown ? 1 : 0)
        // At rest it takes no room, so the name keeps the row; it stays in place for the keyboard.
        .fixedSize()
        .padding(.trailing, Theme.Space.s2)
        .frame(width: shown ? nil : 0, alignment: .trailing)
        .accessibilityHidden(true)
    }

    private func globe(_ browse: (spoken: String, action: () -> Void)) -> some View {
        Image(systemName: "globe").font(.icon(.small)).foregroundStyle(Theme.Look.Board.value)
            .frame(width: BoardLayout.Grain.browse, height: BoardLayout.Grain.browse)
            .background(browseFocused ? Theme.Look.Board.quitFillHover : Color.clear, in: Circle())
            .contentShape(Circle())
            .statsActivatable(cornerRadius: BoardLayout.Grain.browse / 2, focusShown: { browseFocused = $0 }, action: browse.action)
            .handCursor()
            .help(browse.spoken)
    }
}

/// Apps and agent sessions with their bars: what uses the most energy, what works the Mac hardest.
private struct MonitorAppList: View {
    let title: String
    /// What the rows' figures count, at the heading's end.
    var unit: String?
    let rows: [BoardDetailRow]
    let waiting: Bool
    let note: String?
    let tone: GrainTone
    var bar = BoardLayout.Grain.rowBar
    var pointedRow: String?
    let quit: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(title).font(.scaled(.caption, .value)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let unit { Text(unit).font(.scaled(.caption)) }
            }
            if rows.isEmpty, waiting {
                VStack(spacing: 0) {
                    ForEach(0..<LoadingShapes.rows, id: \.self) { LoadingRow(index: $0, picture: BoardLayout.Popover.rowIcon, height: BoardLayout.Popover.row) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(LookRegionStatus.collecting)
            } else if rows.isEmpty {
                Text(note ?? "No apps running").frame(height: BoardLayout.Popover.row)
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        MonitorRow(spoken: [row.name, row.figure].compactMap { $0 }.joined(separator: ", "),
                                   quit: row.quits ? (AppQuitLabel.bare, AppQuitLabel.spoken(for: row.name), { quit(row.id) }) : nil,
                                   pointed: pointedRow == row.id) {
                            StatsRowIconView(icon: row.icon, size: BoardLayout.Popover.rowIcon)
                            // An app's or a session's name is not the app's to choose (`CutText.swift`).
                            Text(row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
                        } trail: {
                            if let share = row.share { GrainBar(share: share, tone: tone).frame(width: bar) }
                            if let figure = row.figure {
                                Text(figure).font(.scaled(.label, .value)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
                                    .frame(minWidth: BoardLayout.Grain.portColumn, alignment: .trailing)
                            }
                        }
                    }
                }
                .padding(.horizontal, -Theme.Space.s2)
            }
        }
    }
}

// MARK: The popovers

struct BoardPortsPopoverView: View {
    let detail: BoardPortsDetail
    var pointedRow: String?
    var close: () -> Void = {}
    var quit: (String) -> Void = { _ in }
    var browse: (URL) -> Void = { _ in }

    var body: some View {
        MonitorPopoverPanel(glyph: .symbol(BoardMonitor.portsGrainSymbol), title: "Ports", close: close) {
            MonitorFigure(figure: detail.figure, loading: detail.loading, caption: detail.caption)
            if !detail.rows.isEmpty { list }
            if let caveat = detail.caveat { Text(caveat).font(.scaled(.caption)).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var list: some View {
        let shown = CGFloat(min(detail.rows.count, BoardLayout.Grain.portRows))
        let height = BoardLayout.Popover.row * shown + BoardLayout.Grain.portHeading * CGFloat(detail.sections.count)
        return LazyVStack(spacing: 0) {
            if detail.sections.isEmpty { ForEach(detail.rows) { row($0) } }
            ForEach(detail.sections) { section in
                heading(section.title)
                ForEach(section.rows) { row($0) }
            }
        }
        .lookTableScroll(rows: detail.rows.count, barInInset: true)
        .frame(height: height)
        .padding(.horizontal, -Theme.Space.s2)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.scaled(.caption, .value)).accessibilityAddTraits(.isHeader)
            .padding(.horizontal, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: BoardLayout.Grain.portHeading, alignment: .bottom)
    }

    private func row(_ row: BoardPortsDetail.Row) -> some View {
        MonitorRow(spoken: row.spoken, quit: row.locked == nil ? ("Quit…", row.quitLabel, { quit(row.id) }) : nil,
                   browse: row.page.map { page in ("Open port \(row.port) in the browser", { browse(page) }) }, pointed: pointedRow == row.id) {
            Text(row.port).font(.scaled(.label, .title)).numerals().foregroundStyle(Theme.Look.Board.value).fixedSize()
                .frame(width: BoardLayout.Grain.portColumn, alignment: .leading)
            StatsRowIconView(icon: row.icon, size: BoardLayout.Popover.rowIcon)
            // A process's and a folder's names are not the app's to choose (`CutText.swift`).
            (Text(row.name).foregroundColor(Theme.Look.Board.value) + Text(row.folder.map { " \($0)" } ?? "").foregroundColor(Theme.Look.Board.caption))
                .font(.scaled(.label)).lineLimit(1).mayCutOff()
                .help(row.folder.map { "\(row.name) \($0)" } ?? row.name)
        } trail: {
            if let locked = row.locked { Image(systemName: "lock").font(.icon(.micro)).help(locked) }
            // The groups leave the bar out, and the column that lines the bars up: the globe and the Quit take their room.
            if detail.sections.isEmpty, let share = row.share { GrainBar(share: share, tone: .memory).frame(width: BoardLayout.Grain.rowBar) }
            Text(row.memory).font(.scaled(.label)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
                .frame(minWidth: detail.sections.isEmpty ? BoardLayout.Loading.tallCaption : nil, alignment: .trailing)
        }
    }
}

struct BoardBatteryPopoverView: View {
    let detail: BoardBatteryDetail
    var pointedRow: String?
    var close: () -> Void = {}
    var quit: (String) -> Void = { _ in }
    var showAll: () -> Void = {}
    var settings: () -> Void = {}

    var body: some View {
        MonitorPopoverPanel(glyph: .symbol(AppState.Screen.battery.icon), title: AppState.Screen.battery.title, close: close) {
            MonitorFigure(figure: detail.figure, caption: detail.caption, warning: detail.low ? "Running low" : nil)
            if !detail.line.isEmpty {
                VStack(spacing: Theme.Space.s1) {
                    GrainChart(line: detail.line, tone: detail.low ? .warning : .battery, pitch: BoardLayout.Grain.popoverPitch).equatable()
                        .frame(height: BoardLayout.Grain.popoverChart)
                    MonitorAxis(labels: detail.axis)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(detail.trend)
            }
            if detail.health != nil || detail.cycles != nil {
                HStack(spacing: Theme.Space.s6) {
                    MonitorFact(name: "Health", value: detail.health)
                    MonitorFact(name: "Cycles", value: detail.cycles)
                }
            }
            MonitorAppList(title: detail.listTitle, unit: detail.unit, rows: detail.rows, waiting: detail.waiting, note: detail.note, tone: .battery,
                           bar: BoardLayout.Grain.energyBar, pointedRow: pointedRow, quit: quit)
            HStack(spacing: Theme.Space.s2) {
                MonitorButton(title: "All processes", action: showAll)
                MonitorButton(title: "Battery Settings", action: settings)
            }
        }
    }
}

struct BoardNetworkPopoverView: View {
    let detail: BoardNetworkDetail
    var close: () -> Void = {}
    var activityMonitor: () -> Void = {}
    var settings: () -> Void = {}

    var body: some View {
        MonitorPopoverPanel(glyph: .symbol(BoardMonitor.networkGrainSymbol), title: AppState.Screen.network.title, close: close) {
            MonitorFigure(figure: detail.tile.figure, loading: detail.tile.loads, caption: detail.caption)
            if !detail.lines.isEmpty {
                VStack(spacing: Theme.Space.s1) {
                    VStack(spacing: BoardLayout.Grain.floor) {
                        // One height and one scale for both: a grain stands for as much up as down.
                        GrainChart(line: detail.lines.down, tone: .network, pitch: BoardLayout.Grain.popoverPitch).equatable()
                            .frame(height: BoardLayout.Grain.wayChart)
                        GrainChart(line: detail.lines.up, tone: .quiet, pitch: BoardLayout.Grain.popoverPitch, hangs: true).equatable()
                            .frame(height: BoardLayout.Grain.wayChart)
                    }
                    MonitorAxis(labels: detail.axis)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Download over upload since \(detail.axis.first ?? "TinySift opened")")
            }
            if let received = detail.received, let sent = detail.sent, let window = detail.window {
                HStack(spacing: Theme.Space.s6) {
                    MonitorFact(name: "Down, \(window)", value: received)
                    MonitorFact(name: "Up", value: sent)
                }
            }
            HStack(spacing: Theme.Space.s2) {
                MonitorButton(title: "Activity Monitor", action: activityMonitor)
                MonitorButton(title: "Network Settings", action: settings)
            }
        }
    }
}

struct BoardHeatPopoverView: View {
    let detail: BoardHeatDetail
    var pointedRow: String?
    var close: () -> Void = {}
    var quit: (String) -> Void = { _ in }
    var showAll: () -> Void = {}
    var activityMonitor: () -> Void = {}

    var body: some View {
        MonitorPopoverPanel(glyph: .symbol(BoardMonitor.heatSymbol), title: "Heat", close: close) {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                MonitorFigure(figure: detail.level.word, caption: detail.sentence)
                GrainDotRow(dots: BoardHeatDetail.dots(detail.level), tone: detail.warns ? .warning : .heat)
            }
            MonitorAppList(title: "Working this Mac hardest", rows: detail.rows, waiting: LoadingShapes.replaces(detail.waiting), note: detail.waiting,
                           tone: .cpu, pointedRow: pointedRow, quit: quit)
            HStack(spacing: Theme.Space.s2) {
                MonitorButton(title: "All processes", action: showAll)
                MonitorButton(title: "Activity Monitor", action: activityMonitor)
            }
        }
    }
}

struct BoardClaudeWaitPopoverView: View {
    let detail: BoardClaudeWaitDetail
    var close: () -> Void = {}
    var ask: () -> Void = {}
    var settings: () -> Void = {}

    var body: some View {
        MonitorPopoverPanel(glyph: .tool(.claudeCode), title: AgentTool.claudeCode.displayName, close: close) {
            MonitorFigure(figure: BoardMonitor.noLimits, caption: BoardClaudeWaitDetail.explanation)
            if let note = detail.note { Text(note).fixedSize(horizontal: false, vertical: true) }
            if !detail.sessions.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    ForEach(detail.sessions.prefix(BoardPopoverRow.count), id: \.id) { GrainSessionRow(session: $0) }
                }
            }
            if !detail.offersAsk {
                Text(BoardClaudeWaitDetail.asking).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    Text(BoardClaudeWaitDetail.askTitle).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value)
                    // What is sent and where, over the button that sends it.
                    Text(BoardClaudeWaitDetail.askNote).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: Theme.Space.s2) {
                if detail.offersAsk { MonitorButton(title: BoardClaudeWaitDetail.ask, primary: true, action: ask) }
                MonitorButton(title: BoardClaudeWaitDetail.settings, action: settings)
            }
        }
    }
}

// MARK: On the window's state

/// Each redraws with the readings it shows while it is open, and builds nothing while it is shut. A button closes its popover first.
struct BoardMonitorDetailHost: View {
    let state: AppState
    let detail: BoardMonitorDetail
    let close: () -> Void
    /// This opening of Battery's popover: one closing late never stops the readings of the one opened after it.
    @State private var opening = UUID()

    var body: some View {
        switch detail {
        case .ports:
            let sessions = state.readsAgents ? state.agentSessions : []
            BoardPortsPopoverView(detail: BoardPortsDetail(state.ports, groups: state.groups, sessions: sessions, reach: reach), close: close, quit: quitPort,
                                  browse: open)
        case .battery:
            let lane = state.machine?.batteryLane() ?? (line: LookLine.empty, span: 0)
            let running = Set(state.groups.map(\.id))
            let percent: Int? = if case .reading(let reading)? = state.machine?.battery { reading.percent } else { nil }
            let charge = state.appHistory.flatMap { AppHistoryCharge($0.record, percent: percent, running: running, now: Date()) }
            let model = BoardBatteryDetail(state.machine?.battery, drain: state.machine.flatMap { OverviewBatteryDrain.percentPerHour($0.record) },
                                           line: lane.line, span: lane.span, health: state.statsFacts.batteryHealth, apps: state.batteryWindowApps, charge: charge)
            BoardBatteryPopoverView(detail: model, close: close, quit: quitApp, showAll: showAll) { open(BoardMonitor.batterySettings) }
                // Energy is read only while someone looks at it (R9): `ProcessesView` follows `batteryWindowWanted`.
                .onAppear {
                    // Ranked from this opening on, never the order of an earlier one.
                    state.stopBatteryWindow()
                    state.batteryWindowKept = nil
                    state.boardBatteryOpen = opening
                    state.syncBatteryWindow()
                    state.refreshBatteryHealth()
                }
                .onDisappear { if state.boardBatteryOpen == opening { state.boardBatteryOpen = nil } }
        case .network:
            let model = BoardNetworkDetail(usage: state.systemUsage, sampling: state.sampledAt == nil && state.listError == nil, unit: state.settings.networkUnit,
                                           lines: state.machine?.networkLines() ?? BoardNetworkDetail.Lines(), totals: state.machine.flatMap { OverviewNetwork.totals($0.record) })
            BoardNetworkPopoverView(detail: model, close: close, activityMonitor: activityMonitor) { open(BoardMonitor.networkSettings) }
        case .heat:
            let sessions = state.readsAgents ? state.agentSessions : []
            let rows = state.rankedCache.overviewRows(groupsVersion: state.groupsVersion, sessionsVersion: state.sessionsVersion,
                                                      groups: state.groups, sessions: sessions, cores: state.logicalCores)
            let model = BoardHeatDetail(level: state.statsFacts.thermal.level, rows: BoardDetailRow.top(rows, sessions: Set(sessions.map(\.usage.id))),
                                        waiting: state.unsampledWords)
            BoardHeatPopoverView(detail: model, close: close, quit: quitApp, showAll: showAll, activityMonitor: activityMonitor)
        }
    }

    private var reach: PortReach? { PortReachSwitch.isOn ? PortReach(folders: state.listenerFolders) : nil }

    private func quitApp(_ id: String) {
        close()
        Task {
            if await BoardPopoverQuit.quit(id, groups: state.groups, actions: state.actions) == nil {
                state.actions.post(PopoverAppQuit.gone("That app"))
            }
        }
    }

    /// The row as the list stands now, not as it was drawn: a port that changed hands meanwhile quits nothing. The app asks first.
    private func quitPort(_ id: String) {
        close()
        guard let request = BoardPortsDetail.quitRequest(id, in: state.ports, groups: state.groups, sessions: state.readsAgents ? state.agentSessions : [],
                                                         reach: reach) else {
            return state.actions.post(BoardPortsDetail.gone)
        }
        state.actions.request(request)
    }

    private func showAll() {
        close()
        state.openProcessesSheet(.cpu)
    }

    private func activityMonitor() {
        close()
        LookActivityMonitor.open()
    }

    private func open(_ page: URL) {
        close()
        NSWorkspace.shared.open(page)
    }
}

struct BoardClaudeWaitHost: View {
    let state: AppState
    let limit: BoardAgents.Limit
    let close: () -> Void

    var body: some View {
        let sessions = (state.readsAgents && state.sessionsRead ? state.boardSessions : []).filter { $0.tool == limit.tool }
        BoardClaudeWaitPopoverView(detail: BoardClaudeWaitDetail(offersAsk: !state.settings.asksClaudeServer, note: limit.note, sessions: sessions), close: close, ask: {
            // It stays open: its words turn to what happens now, so a request with no answer does not look like nothing happened.
            // The same setting as Settings › Agents', turned on by the person's own press beside the words that say what is sent (S11).
            state.settings.asksClaudeServer = true
            Task { await state.refreshLimits() }
        }, settings: {
            close()
            state.showSettings(.agents)
        })
    }
}
