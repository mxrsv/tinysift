import SwiftUI
import TinyEngine

/// The six redrawn popover pages (UG-PO5): each a hero card with the page's total over a
/// list card, as the mock draws them (`MOCK?surface=pop2&ppage=all`). `PopoverPageContent` lays them in the frame's slot.

/// CPU: `34%`, `4.1 of 12 cores` and the last five minutes; Top apps by % of one core.
struct PopoverCPUPage<Action: View>: View {
    let readings: PopoverReadings
    let record: MachineRecord
    let list: [PopoverApp]?
    let rows: PopoverRowActions
    var scrolledToEnd = false
    @ViewBuilder var action: Action

    var body: some View {
        let severity = Severity.cpu(readings.cpu)
        PopoverHeroCard(symbol: "cpu", label: "CPU", word: PopoverWords.state(severity, on: .cpu)) {
            PopoverReadingFigure(reading: LookReading(figure: readings.cpu.map { ResourceFormat.percent($0) }, second: readings.coresLine,
                                                   severity: severity))
            PopoverLiveLine(line: PopoverLines.cpu(record), color: Theme.Look.data) { ResourceFormat.percent($0) }
        }
        PopoverListCard(title: "Top apps", caption: "% of one core", count: list?.count ?? 0, scrolledToEnd: scrolledToEnd, reveal: rows.reveal,
                        waiting: list == nil ? PopoverListWaiting.measuring : nil) {
            if let list { PopoverAppRows(apps: list, rows: rows) }
        } action: { action }
    }
}

/// RAM: used GB in the pressure's colour, the pressure word beside the title, the ring at the right and one row of part names under
/// it (FU60); the ring and the names light a part and show `LookTooltip` on hover (FU61, UG-PO11). Top apps by memory.
struct PopoverRAMPage<Action: View>: View {
    let readings: PopoverReadings
    let list: [PopoverApp]?
    let rows: PopoverRowActions
    @ViewBuilder var action: Action
    @State private var hover: PopoverPartHover?

    /// A scene forces a hover (AC-PO7).
    init(readings: PopoverReadings, list: [PopoverApp]?, rows: PopoverRowActions, hover: PopoverPartHover? = nil,
         @ViewBuilder action: () -> Action) {
        self.readings = readings
        self.list = list
        self.rows = rows
        self.action = action()
        _hover = State(initialValue: hover)
    }

    var body: some View {
        let severity = Severity.memory(readings.pressure)
        let word = readings.pressure.map { _ in (LookMemoryModel.word(severity), LookUsageTitle.color(severity)) }
        PopoverHeroCard(symbol: "memorychip", label: "Memory", word: word) {
            PopoverBreakdownHero(breakdown: readings.memoryBreakdown, hover: $hover) {
                PopoverReadingFigure(reading: LookReading(figure: readings.memoryFigure, second: readings.memoryLine, severity: severity))
            }
        }
        PopoverListCard(title: "Top apps", caption: "Memory", count: list?.count ?? 0, reveal: rows.reveal,
                        waiting: list == nil ? PopoverListWaiting.measuring : nil) {
            if let list { PopoverAppRows(apps: list, rows: rows) }
        } action: { action }
    }
}

/// Agents: working, sessions and idle; each limit with its bar, `%` and its reset only (FU62); `Turn on notifications` under the limits
/// (FU73); Repos; the worktrees line (FU66).
struct PopoverAgentsPage: View {
    let readings: PopoverReadings
    let actions: PopoverPageActions
    @Environment(\.appSettings) private var settings

    var body: some View {
        let agents = readings.agents
        PopoverHeroCard(symbol: StatsPagesSwitch.agentsSymbol, label: "Agents") {
            PopoverFigure(figure: agents.map { String($0.working) }, unit: "working", second: readings.sessionsLine)
            PopoverLimits(limits: readings.limits, off: readings.limitsOff)
            if readings.asksNotifications {
                LookButtonFace(bare: true, lively: true, height: PopoverMetrics.control, font: .caption) {
                    HStack(spacing: Theme.Space.s2) {
                        Image(systemName: "bell").font(.icon(.small))
                        Text("Turn on notifications").lineLimit(1)
                    }
                }
                .modifier(LookActivation<Int>(enabled: true, action: actions.turnOnNotifications))
                .accessibilityElement(children: .ignore).accessibilityLabel("Turn on notifications").accessibilityAddTraits(.isButton)
                .padding(.leading, -Theme.Space.s3).padding(.top, Theme.Space.s1)
            }
        }
        let repos = agents?.repos ?? []
        PopoverListCard(title: "Repos", caption: "CPU now · idle for", count: repos.count) {
            if agents?.live == 0 {
                Text(AgentsPresentation.noSessions(on: settings.agentToolsOn)).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, Theme.Space.s6)
            }
            ForEach(repos) { repo in
                PopoverAppRow(icon: .tools(repo.tools), name: repo.name, detail: repo.words, figure: repo.lastText, dimmed: repo.dimmed,
                              label: "\(repo.name), \(repo.words), \(repo.lastSpoken)") { actions.openRepo(repo.id) }
            }
        } action: {
            if let worktrees = readings.worktreesLine {
                PopoverActionLine {
                    Image(systemName: "arrow.triangle.branch").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                    (Text(worktrees.lead).foregroundStyle(Theme.Look.ink) + Text(" · " + worktrees.rest).foregroundStyle(Theme.Look.ink3))
                        .font(.scaled(.caption, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: Theme.Space.s2)
                    LookButton(title: "Review", symbol: "chevron.right", height: PopoverMetrics.control, action: actions.openWorktrees)
                }
            }
        }
    }
}

/// The limit rows under Agents' figure: logo, window, bar, `%` and `Resets …` (FU62); a tool whose limits are off is one muted line.
struct PopoverLimits: View {
    let limits: [OverviewLimit]
    let off: [AgentTool]

    var body: some View {
        if !limits.isEmpty || !off.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Grid(alignment: .leading, horizontalSpacing: Theme.Space.s2, verticalSpacing: 0) {
                    ForEach(limits) { limit in row(limit) }
                }
                ForEach(off, id: \.self) { tool in
                    HStack(spacing: Theme.Space.s2) {
                        ToolLogo(tool: tool, size: Self.logo)
                        Text("\(tool.displayName) limits are off").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    }
                    .frame(height: Self.height)
                }
            }
            .padding(.top, Theme.Space.s2)
        }
    }

    private func row(_ limit: OverviewLimit) -> some View {
        let severity = limit.popoverSeverity
        return GridRow {
            ToolLogo(tool: limit.tool, size: Self.logo)
            Text(limit.window).font(.scaled(.body, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            LookBar(share: limit.share, color: severity == .normal ? Theme.Look.data : severity.lookInk, height: PopoverMetrics.bar)
                .frame(width: PopoverMetrics.limitBar)
            Text(limit.figure).font(.scaled(.body, weight: .medium)).monospacedDigit().foregroundStyle(severity.lookInk)
                .gridColumnAlignment(.trailing)
            Text(limit.popoverReset).font(.scaled(.caption)).monospacedDigit().foregroundStyle(Theme.Look.ink3).lineLimit(1)
                .gridColumnAlignment(.trailing)
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(limit.title), \(limit.percentLeft) percent left, \(limit.popoverReset)")
    }

    /// The window's agent row at 0.88; the logo a step under a list's.
    private static var height: CGFloat { Theme.LookSize.agentRow * PopoverMetrics.scale }
    private static var logo: CGFloat { PopoverMetrics.logo - Theme.Space.s1 / 2 }
}

/// Network: ↓ and ↑, the download line in the card; the Upload chart below, in the list's place (no per-app figure exists).
struct PopoverNetworkPage: View {
    let readings: PopoverReadings
    let record: MachineRecord

    var body: some View {
        let format = { (value: Double) in ResourceFormat.rate(value, unit: readings.networkUnit) }
        PopoverHeroCard(symbol: "arrow.up.arrow.down", label: "Network") {
            VStack(alignment: .leading, spacing: 0) {
                rate("arrow.down", readings.networkReceived.map { format(Double($0)) }, Theme.Look.data, spoken: "Download")
                rate("arrow.up", readings.networkSent.map { format(Double($0)) }, Theme.Look.disk, spoken: "Upload")
            }
            .padding(.top, Theme.Space.s1)
            PopoverLiveLine(line: PopoverLines.network(record, .download), color: Theme.Look.data, format: format)
        }
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                Text("Upload").font(.scaled(.heading, weight: .medium)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text("last 5 min").font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink3)
            }
            .padding(.horizontal, Theme.Space.s3 + PopoverMetrics.inset).frame(height: PopoverMetrics.listTitle)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.hairline).frame(height: 1).padding(.horizontal, PopoverMetrics.inset) }
            LookLineChart(line: PopoverLines.network(record, .upload), color: Theme.Look.disk, format: format)
                .padding(.horizontal, PopoverMetrics.heroSide).padding(.vertical, PopoverMetrics.heroVertical)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .lookCard()
    }

    private func rate(_ symbol: String, _ text: String?, _ color: Color, spoken: String) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: symbol).font(.icon(.medium, .title, today: .bold, lookV2: false)).foregroundStyle(color)
            Text(text ?? PopoverReadings.unavailable).font(.scaled(.heading, weight: .medium)).monospacedDigit().lineLimit(1)
                .foregroundStyle(text == nil ? Theme.Look.ink3 : Theme.Look.ink)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(spoken) \(text ?? "unavailable")")
    }
}

/// Disk: free GB in the state's colour, `of N GB · P% used`, Used and Free with the legend; Largest apps once Applications has listed;
/// `Review cleanup`, the page's one filled button (it opens Smart Clean, never cleans here).
struct PopoverDiskPage: View {
    let readings: PopoverReadings
    let list: [PopoverApp]?
    let rows: PopoverRowActions
    let actions: PopoverPageActions
    @State private var lit: String?

    var body: some View {
        let severity = readings.diskSeverity
        PopoverHeroCard(symbol: "internaldrive", label: "Disk", word: PopoverWords.state(severity, on: .storage), disk: true) {
            HStack(alignment: .top) {
                PopoverFigure(figure: readings.diskFreeFigure.map { "\($0) GB" }, unit: "free", second: readings.diskLine, color: severity.lookInk)
                Spacer(minLength: 0)
                if readings.diskScanning { SidebarRunningMark().padding(.top, Theme.Space.s2).accessibilityLabel("Scanning") }
            }
            // Before a reading the bar is its track and the legend keeps its room, so the list under the card does not move.
            let shown = segments ?? Self.waiting
            LookStackedBar(segments: shown, swatch: .dot, lit: $lit).frame(height: PopoverMetrics.stackedBar).padding(.top, Theme.Space.s3)
                .allowsHitTesting(segments != nil)
            LookLegend(items: shown.map { LookLegend.Item(name: $0.name, value: $0.value, color: $0.legend ?? $0.color) }, lit: $lit)
                .padding(.top, Theme.Space.s2).opacity(segments == nil ? 0 : 1)
        }
        // The card stands from the first open, so the page does not change shape when Applications has listed.
        PopoverListCard(title: "Largest apps", caption: "without their data", count: list?.count ?? 0,
                        waiting: list == nil && readings.largestNote == nil ? PopoverListWaiting.listing : nil) {
            if let list {
                PopoverAppRows(apps: list, rows: rows)
            } else if let note = readings.largestNote {
                PopoverListNote(text: note)
            }
        } action: { cleanup }
    }

    /// Used and Free, as the window's Storage card draws them until the split is read (FU56).
    private var segments: [LookStackedBar.Segment]? {
        guard let used = readings.diskUsed, let free = readings.diskFree, let total = readings.diskTotal, total > 0 else { return nil }
        let whole = Double(total)
        return [LookStackedBar.Segment(name: "Used", value: "\(LookOverviewModel.decimalGB(used)) GB", share: Double(used) / whole, color: Theme.Look.data),
                LookStackedBar.Segment(name: "Free", value: "\(LookOverviewModel.decimalGB(free)) GB", share: Double(free) / whole,
                                       color: Theme.Look.restBar, legend: Theme.Look.rest)]
    }

    private static let waiting = [LookStackedBar.Segment(name: "Used", value: PopoverReadings.unavailable, share: 1, color: Theme.Look.track)]

    private var cleanup: some View {
        PopoverActionLine {
            if let total = readings.cleanTotal {
                Image(systemName: "trash").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                Text(total + " · last scan").font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                    .accessibilityLabel((readings.cleanTotalSpoken ?? total) + ", last scan")
            }
            Spacer(minLength: Theme.Space.s2)
            LookButton(title: "Review cleanup", kind: .filled, symbol: "chevron.right", height: PopoverMetrics.control, action: actions.reviewCleanup)
        }
    }
}

/// Battery: charge, power state and time left, the bar; the apps that spent the most CPU energy since the popover last opened, rank
/// only (R9, `[I 13]`).
struct PopoverBatteryContent<Action: View>: View {
    let readings: PopoverReadings
    let actions: PopoverPageActions
    var picked: ResourceRowID?
    /// A click picks the row (plan task 09) and a double-click opens it; `nil`, a click opens it.
    var pick: ((BatteryAppRow) -> Void)?
    @ViewBuilder var action: Action

    var body: some View {
        let battery = readings.battery
        let severity = battery?.isLow == true ? Severity.critical : .normal
        PopoverHeroCard(symbol: "battery.100", label: "Battery") {
            PopoverReadingFigure(reading: LookReading(figure: battery?.percent.map { "\($0)%" }, second: battery?.line, severity: severity))
            LookBar(share: battery?.percent.map { Double($0) / 100 } ?? 0, color: severity == .normal ? Theme.Look.data : severity.lookInk,
                    height: PopoverMetrics.stackedBar)
                .padding(.top, Theme.Space.s3)
        }
        switch readings.energyList {
        case .noList:
            Spacer(minLength: 0)
        case .blank:
            PopoverListCard(title: "CPU energy", caption: "since last open", count: 0, waiting: PopoverListWaiting.measuring) {
                EmptyView()
            } action: { EmptyView() }
        case .note(let text):
            PopoverListCard(title: "CPU energy", caption: "since last open", count: 0) { PopoverListNote(text: text) } action: { EmptyView() }
        case .rows(let rows):
            PopoverListCard(title: "CPU energy", caption: "since last open", count: rows.count, reveal: picked.map(AnyHashable.init)) {
                ForEach(rows) { row in
                    PopoverAppRow(icon: PopoverBatteryPage.icon(of: row), name: row.name, picked: row.id == picked,
                                  label: "\(row.name), place \(row.place)", open: pick.map { _ in { open(row) } }) {
                        if let pick { pick(row) } else { open(row) }
                    }
                    .id(AnyHashable(row.id))
                }
            } action: { action }
        }
    }

    /// An app opens Battery on its row; a session opens Agents on it.
    private func open(_ row: BatteryAppRow) {
        actions.open(row.id, on: .battery)
    }
}

/// A hero's line chart at its foot, as the reading card draws it.
struct PopoverLiveLine: View {
    let line: LookLine
    let color: Color
    let format: (Double) -> String

    var body: some View {
        LookLineChart(line: line, color: color, format: format)
            .frame(height: PopoverMetrics.chart).padding(.horizontal, -Theme.Space.s2).padding(.top, Theme.Space.s2)
    }
}

/// A state word beside a hero's label: none while normal.
enum PopoverWords {
    static func state(_ severity: Severity, on screen: AppState.Screen) -> (text: String, color: Color)? {
        severity == .normal ? nil : (severity.word(for: screen), severity.lookInk)
    }
}
