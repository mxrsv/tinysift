import Foundation
import TinyEngine

/// What a reading card shows (NL-F11, NL-F20, NL-F25): its figure, one second line, its state, and its line. `figure` nil while the
/// reading warms up (`—`, NL-F80); `unavailable` when it could not be read (NL-F81), never zero.
struct LookReading: Equatable {
    var figure: String?
    var second: String?
    var severity = Severity.normal
    var unavailable = false
    var line = LookLine.empty

    /// The figure's text: `—` while warming up, `Unavailable` when it could not be read (DS14 by extension).
    var figureText: String { unavailable ? "Unavailable" : figure ?? "—" }

    /// What VoiceOver says for the card (NL-U52): label, figure, second line, and the state word while in a state.
    func spoken(_ label: String) -> String {
        var parts = [label, figureText]
        if let second, !unavailable { parts.append(second) }
        switch severity {
        case .normal: break
        case .warning: parts.append("Warning")
        case .critical: parts.append("Critical")
        }
        return parts.joined(separator: ", ")
    }
}

/// The new Overview's content (section 3.2), derived once from the board's inputs so a
/// scene and a check feed the same derivation the window does. Cleanup is `LookCleanup`. A logic type: no view.
struct LookOverviewModel {
    let cpu: LookReading
    let memory: LookReading
    let disk: LookReading
    let network: LookNetwork
    let storage: LookStorage?
    let agents: LookAgents
    let attention: LookAttention
    let history: LookHistory
    let range: LookRange
    /// The span every line draws and the axis labels name.
    let span: TimeInterval

    /// The lines whose first shared sample starts the axis: the lanes Overview draws, CPU and Memory (HN3).
    static let lanes: [LookHistory.Measure] = [.cpu, .memoryUsed]

    /// `inputs` are `AppState.overviewBoardInputs`; `day` the minutes kept across Quit; `range` is the pick, drawn as
    /// `LookRange.effective`; `sessions` the agent sessions the page's table lists (Active Agents counts the same list, current or
    /// last known, never `inputs.sessions`, which is nil while the window's sample is not current); `working` names the sessions at
    /// work (`AppState.workingAgentIDs`); `apps` and `system` are the Storage split's two read parts (nil while unread).
    init(_ inputs: OverviewBoardInputs, day: LookDayRecord = LookDayRecord(), range picked: LookRange, sessions: [AgentSession], working: Set<String>,
         apps: UInt64? = nil, system: UInt64? = nil) {
        let history = LookHistory(inputs.record, day: day)
        let range = LookRange.effective(picked, covered: history.covered)
        // One time axis for the lanes (LV-O1): every line spans the same stretch and cuts the same silences out of it, so a moment sits
        // at one x in all of them. It starts where CPU and memory were both first read (DS68: a short history fills the width; HN3
        // dropped the Network lane); the network's lines, which only the old look's card draws, are blank where they have no sample.
        let span = history.drawnSpan(for: range, sharedBy: Self.lanes)
        let silences = history.silences(last: span)
        let line = { (measure: LookHistory.Measure, ceiling: Double) in
            LookLine(runs: history.runs(last: span, of: measure), span: span, newest: history.newest, ceiling: ceiling, silences: silences)
        }
        self.history = history
        self.range = range
        self.span = span
        let usage = inputs.usage
        cpu = Self.cpu(usage, line: line(.cpu, 100))
        memory = Self.memory(usage, line: line(.memoryUsed, usage?.memoryTotalBytes.map { Double($0) } ?? 0))
        disk = Self.disk(inputs.disk, record: inputs.diskRecord, span: range.span, now: inputs.now)
        let downloads = history.runs(last: span, of: .download), uploads = history.runs(last: span, of: .upload)
        network = LookNetwork(usage: usage, unit: inputs.networkUnit, line: line(.download, LookLine.networkCeiling(downloads)),
                              downLane: line(.download, LookLine.networkCeiling(downloads + uploads)),
                              upLane: line(.upload, LookLine.networkCeiling(downloads + uploads)))
        storage = inputs.disk.flatMap { LookStorage($0, apps: apps, system: system) }
        agents = LookAgents(sessions: inputs.locked ? [] : sessions, tiles: inputs.limits, working: inputs.locked ? nil : working)
        attention = LookAttention(OverviewBoardModel.attention(inputs.attention, locked: inputs.locked))
    }

    /// CPU's line, 0 to 100% of the Mac (`[I 15]`); Overview and the CPU page draw the same one.
    static func cpuLine(_ history: LookHistory, span: TimeInterval) -> LookLine {
        LookLine(runs: history.runs(last: span, of: .cpu), span: span, newest: history.newest, ceiling: 100)
    }

    /// Memory's line, 0 to the Mac's RAM (`[I 15]`); Overview and the Memory page draw the same one.
    static func memoryLine(_ history: LookHistory, span: TimeInterval, usage: FfiSystemUsage?) -> LookLine {
        LookLine(runs: history.runs(last: span, of: .memoryUsed), span: span, newest: history.newest,
                 ceiling: usage?.memoryTotalBytes.map { Double($0) } ?? 0)
    }

    /// NL-F11 CPU: percent of the whole Mac; `N of M cores` with N = percent × M ÷ 100, one decimal (`[I 13]`).
    static func cpu(_ usage: FfiSystemUsage?, line: LookLine) -> LookReading {
        guard let usage, !usage.cpuWarmingUp else { return LookReading(line: line) }
        guard let reading = usage.cpuPercent else { return LookReading(unavailable: true, line: line) }
        let percent = min(max(Double(reading), 0), 100)
        let cores = Int(usage.logicalCores ?? 0)
        let second = cores > 0 ? coresLine(percent: percent, cores: cores) : nil
        return LookReading(figure: ResourceFormat.percent(percent), second: second, severity: Severity.cpu(percent), line: line)
    }

    /// `4.1 of 12 cores`: the busy cores a percent of the Mac stands for (`[I 13]`); the popover's CPU page writes the same line.
    static func coresLine(percent: Double, cores: Int) -> String {
        "\(ResourceFormat.decimal(percent * Double(cores) / 100, digits: 1)) of \(cores) cores"
    }

    /// NL-F11 Memory: GB used, `P% of T GB` under it, as the Memory page writes it (owner, 2026-12-02); its state is macOS's
    /// pressure (NL-F06).
    static func memory(_ usage: FfiSystemUsage?, line: LookLine) -> LookReading {
        LookMemoryModel.reading(usage, line: line).0
    }

    /// NL-F11 Disk: (total − available) ÷ total, `X of Y GB` with X = total − available; Disk's line is `DiskRecord`'s (`[I 14]`).
    static func disk(_ capacity: FfiDiskCapacity?, record: DiskRecord, span: TimeInterval, now: Date) -> LookReading {
        guard let capacity, capacity.totalBytes > 0 else { return LookReading(unavailable: capacity != nil) }
        let total = capacity.totalBytes, used = total - min(capacity.availableBytes, total)
        let percent = Double(used) / Double(total) * 100
        return LookReading(figure: ResourceFormat.percent(percent),
                           second: "\(decimalGB(used)) of \(decimalGB(total)) GB",
                           severity: Severity.disk(usedBytes: used, totalBytes: total),
                           line: LookLine.disk(record, span: span, now: now, current: percent))
    }

    static let gibibyte = Double(1 << 30)

    static func gigabytes(_ bytes: Double, digits: Int = 1) -> String { ResourceFormat.decimal(bytes / gibibyte, digits: digits) }

    /// Disk sizes count as Finder does, 1000³ to a GB.
    static func decimalGB(_ bytes: UInt64) -> String { ResourceFormat.decimal(Double(bytes) / 1_000_000_000, digits: 0) }
}

/// Network's card (NL-F11): download and upload in the user's unit, the download's line.
struct LookNetwork: Equatable {
    let down: String?
    let up: String?
    let line: LookLine
    /// Look v2's lane (`LookOverviewTiles`): download solid and upload dashed over it, on one scale, the ceiling 1.15 × the peak of both.
    let downLane: LookLine
    let upLane: LookLine

    init(usage: FfiSystemUsage?, unit: NetworkSpeedUnit, line: LookLine, downLane: LookLine = .empty, upLane: LookLine = .empty) {
        let ready = usage.map { !$0.networkWarmingUp } ?? false
        let rates = ready ? usage?.network : nil
        down = rates.map { ResourceFormat.rate(Double($0.receivedBytesPerSecond), unit: unit) }
        up = rates.map { ResourceFormat.rate(Double($0.sentBytesPerSecond), unit: unit) }
        self.line = line
        self.downLane = downLane
        self.upLane = upLane
    }

    var spoken: String { "Network, download \(down ?? "unavailable"), upload \(up ?? "unavailable")" }
}

/// Active Agents (NL-F15, NL-F87, DS77, open question 4): a row per agent tool that is running, in the table of names' order, with its
/// count of sessions and how many of them work; a bar and `N% left` only for a tool whose limit the app reads, showing the window with
/// the least left, named under it. The title counts the sessions at work (`[I 26]`): the rows' working counts added up, so the figures
/// reconcile by reading (`3` over `2 sessions · 2 working` and `1 session · 1 working`). A tool with no limit to read (OpenCode) has
/// sessions and no bar; Claude Code before its limits are set up has the set-up action.
struct LookAgents: Equatable {
    struct Row: Equatable, Identifiable {
        enum Figure: Equatable {
            case left(percent: Int, share: Double, window: String, severity: Severity)
            /// Claude Code's limits are not set up yet: the app's set-up action takes the figure's place.
            case setUp
            case waiting
            case unavailable
            /// The tool has no limit the app reads: no bar.
            case none
        }

        let tool: AgentTool
        let sessions: Int
        /// How many of `sessions` work; nil when the title shows no count.
        let working: Int?
        let figure: Figure
        var id: AgentTool { tool }

        /// `2 sessions · 1 working`; `2 sessions` while no count is shown.
        var second: String {
            let count = "\(sessions) session\(sessions == 1 ? "" : "s")"
            return working.map { "\(count) · \($0) working" } ?? count
        }

        /// The shown window's name, under `N% left`.
        var window: String? {
            if case .left(_, _, let window, _) = figure { return window }
            return nil
        }
    }

    let rows: [Row]
    /// Working sessions, the rows' `working` added up; nil when the sample is not current.
    let working: Int?

    /// A tool at or under this share left reads as a warning (`[I 27]`).
    static let warningLeft = 20.0

    /// `sessions` are the live agent sessions (the tools switched on); `tiles` the limit reads of the tools that are on; `working` the ids
    /// of the sessions at work (`AppState.workingAgentIDs`), nil when no count is shown.
    init(sessions: [AgentSession], tiles: [AgentLimitTile], working: Set<String>?) {
        let rows = AgentTool.names.map(\.tool).compactMap { tool -> Row? in
            let own = sessions.filter { $0.tool == tool }
            guard !own.isEmpty else { return nil }
            return Row(tool: tool, sessions: own.count, working: working.map { ids in own.filter { ids.contains($0.id) }.count },
                       figure: tiles.first { $0.tool == tool }.map(Self.figure) ?? .none)
        }
        self.rows = rows
        self.working = working.map { _ in rows.reduce(0) { $0 + ($1.working ?? 0) } }
    }

    private static func figure(_ tile: AgentLimitTile) -> Row.Figure {
        switch tile.content {
        case .windows(let windows):
            guard let least = windows.min(by: { $0.percentLeft < $1.percentLeft }) else { return .unavailable }
            let severity: Severity = least.percentLeft <= AttentionRules.lowLimit ? .critical : least.percentLeft <= warningLeft ? .warning : .normal
            return .left(percent: Int(least.leftShare * 100 + 0.5), share: least.leftShare, window: least.label, severity: severity)
        case .unavailable: return .unavailable
        case .offer: return .setUp
        case .waiting: return .waiting
        }
    }
}

/// The attention line in the subtitle's place (NL-F16, `[I 28]`): the highest job's line, its one action and `+N more`; `Nothing
/// needs you` when all is fine.
struct LookAttention: Equatable {
    let first: AttentionLine?
    let more: Int

    init(_ lines: [AttentionLine]) {
        first = lines.first
        more = max(0, lines.count - 1)
    }

    var severity: Severity {
        switch first?.mark {
        case nil: .normal
        case .hot: .critical
        case .severity(let severity): severity
        case .tool, .group: .warning
        }
    }

    /// One sentence: a reading's state word (`Getting full`, a label elsewhere) goes on lower case after its subject
    /// (`Startup disk getting full`).
    var text: String {
        guard let first else { return "Nothing needs you" }
        guard case .severity = first.mark, let initial = first.fact.first else { return "\(first.subject) \(first.fact)" }
        return "\(first.subject) \(initial.lowercased())\(first.fact.dropFirst())"
    }
}

/// A row of Active Agents (NL-F15): mark, name over its sessions and window, bar, `N% left`. The name column keeps its width before the
/// bar gives up room down to `barMinimum`, so neither line is cut at the narrowest width the row gets; both lines fit the mock's row height. The view lays the
/// row out with these values; the checks measure the lines against them.
enum LookAgentRow {
    static let spacing = Theme.Space.s3
    static let nameMinimum: CGFloat = 52
    static let nameWidth: CGFloat = 112
    static let barMinimum: CGFloat = 36
    /// Look v2 (mock `.nag` grid `20px minmax(0,1fr) 34px 66px`, index.html:325): the bar's width. The figure keeps its own width, not
    /// the mock's 66: at the narrowest width the name column needs the room for `2 sessions · 2 working`.
    static let barWidth: CGFloat = 34

    /// The name column's width in a row `width` wide (the card's inner width) with a figure `figure` wide.
    static func nameRoom(in width: CGFloat, figure: CGFloat) -> CGFloat {
        min(nameWidth, max(nameMinimum, width - Theme.LookSize.rowMark - 3 * spacing - barMinimum - figure))
    }
}
