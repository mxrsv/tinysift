import Foundation
import TinyEngine

// The Monitor tab in grains (spec 2026-12-13-widget-board, D362, D363): what each tile's mark shows, and what the popovers under Ports,
// Battery, Network, Heat and Claude Code's unread limit say. Logic only, from readings the window already holds; only the energy under
// Battery is read for its popover, while it is open (`AppState.batteryWindowWanted`).
//
// Public API
//   BoardMonitorDetail                the tiles with a popover of their own
//   BoardMonitor.grained(_:facts:)    the tab's tiles with their marks and what a click opens
//   BoardDetailRow                    a popover's row: a picture, a name, a bar, a figure and its Quit
//   BoardPortsDetail, BoardBatteryDetail, BoardNetworkDetail, BoardHeatDetail, BoardClaudeWaitDetail

enum BoardMonitorDetail: String, Equatable, Sendable {
    case ports, battery, network, heat
}

extension BoardTileContent {
    /// What a tile draws under its words on the Monitor tab in grains.
    enum Grain: Equatable {
        case chart(LookLine, GrainTone)
        case dots(GrainDots, GrainTone)
        /// Limits with their share left, in thin bars.
        case limits([BoardAgents.Limit])
        /// The tool's open sessions, where its limits are not known.
        case sessions([BoardAgents.Session])
        case bare
    }

    /// The few words beside a figure in grains. The tile's caption then shows under the pointer and is still what VoiceOver says.
    struct Aside: Equatable {
        /// `of 24 GB`, `30-day left`.
        var words: String?
        /// A limit's reset (`Thu 12:36`), after a turning arrow, at the row's end.
        var resets: String?
        /// A limit's projected end (`out ~13:50`), in the reset's place.
        var runsOut: String?
        /// The rate up, beside the rate down.
        var up: String?
        /// On the charger: a bolt.
        var charges = false
    }
}

extension BoardMonitor {
    /// What the tab's marks need beyond the tiles themselves.
    struct Facts: Equatable {
        var memoryLine = LookLine.empty
        var batteryLine = LookLine.empty
        var networkLine = LookLine.empty
        var thermal = ThermalLevel.nominal
        var ports = PortsDisplay.loading
        var sessions: [BoardAgents.Session] = []
        /// On the charger, charging or held.
        var plugged = false
    }

    static let noLimits = "No limits yet"
    /// What brings them, whether or not Anthropic is asked too.
    static let limitsComeLater = "Reply in a terminal to see them."
    /// Each tile has a mark of its own: the same three dots stood for Sessions and Ports.
    static let sessionsGrainSymbol = "terminal"
    static let portsGrainSymbol = "cable.connector"
    static let networkGrainSymbol = "arrow.up.arrow.down"
    static let batterySettings = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!
    static let networkSettings = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!

    static func grained(_ tiles: [BoardTileContent], facts: Facts) -> [BoardTileContent] {
        let marked = tiles.map { tile in
            var tile = tile
            // The icon and the name take no colour: it stands on the marks alone.
            switch tile.id {
            case "cpu":
                tile.glyph = .symbol("cpu")
                tile.aside = BoardTileContent.Aside()
                if case .chart(let line)? = tile.detail { tile.grain = .chart(line, .cpu) } else { tile.grain = .bare }
            case "memory":
                tile.glyph = .symbol("memorychip")
                tile.grain = chart(facts.memoryLine, .memory)
                // `77% of 24 GB`: the chart shows the share.
                tile.aside = BoardTileContent.Aside(words: tile.caption.flatMap { words in words.range(of: "of ").map { String(words[$0.lowerBound...]) } })
            case batteryID:
                tile.grain = chart(facts.batteryLine, tile.low ? .warning : .battery)
                // How long is left is worth its line; that it is plugged in is a bolt.
                if facts.plugged { tile.aside = BoardTileContent.Aside(charges: true) }
                tile.target = .detail(.battery)
            case networkID:
                tile.glyph = .symbol(networkGrainSymbol)
                tile.grain = chart(facts.networkLine, .network)
                if case .value(let rate) = tile.state, rate.hasSuffix(down), let up = tile.caption, up.hasSuffix(Self.up) {
                    tile.spokenFigure = rate
                    tile.state = .value(String(rate.dropLast(down.count)))
                    tile.aside = BoardTileContent.Aside(up: String(up.dropLast(Self.up.count)))
                }
                tile.target = .detail(.network)
            case heatID:
                tile.caption = BoardHeatDetail.short(facts.thermal)
                if !tile.low { tile.aside = BoardTileContent.Aside() }
                tile.grain = .dots(BoardHeatDetail.dots(facts.thermal), tile.low ? .warning : .heat)
                tile.target = .detail(.heat)
            case portsID:
                tile.glyph = .symbol(portsGrainSymbol)
                let count = BoardPortsDetail.count(facts.ports)
                tile.grain = count > 0 ? .dots(GrainDots(on: count, of: count), .ports) : .bare
                tile.aside = BoardTileContent.Aside()
                if count > 0 { tile.caption = BoardPortsDetail.holders(facts.ports) }
                tile.target = .detail(.ports)
            case "sessions":
                tile.glyph = .symbol(sessionsGrainSymbol)
                tile.aside = BoardTileContent.Aside()
                let working = facts.sessions.filter(\.working).count
                tile.grain = facts.sessions.isEmpty ? .bare : .dots(GrainDots(on: working, of: facts.sessions.count), .plain)
            default:
                guard let limit = tile.limit else { return tile }
                if limit.isOld { tile.low = false }
                if let window = limit.window {
                    tile.aside = BoardTileContent.Aside(words: "\(window.lowercased()) left", resets: limit.runsOut == nil ? limit.resets : nil,
                                                        runsOut: limit.runsOut.map { "out ~\($0)" })
                    if case .limits(let limits)? = tile.detail { tile.grain = .limits(limits) } else { tile.grain = .limits([limit]) }
                } else {
                    let own = facts.sessions.filter { $0.tool == limit.tool }
                    tile.grain = own.isEmpty ? .bare : .sessions(own)
                    if limit.awaitsReply {
                        tile.state = .value(noLimits)
                        tile.caption = limitsComeLater
                    }
                }
            }
            return tile
        }
        // What moves over time is wide, and the small ones share the last line.
        func rank(_ tile: BoardTileContent) -> Int {
            if tile.limit != nil { return 1 }
            return ["cpu": 0, "memory": 2, networkID: 3, batteryID: 4, heatID: 5, "sessions": 6, portsID: 7][tile.id] ?? 8
        }
        let ranked = marked.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
        return leading(ranked.map(\.element))
    }

    /// A figure's number and what stands small beside it. A rate under 1 KB/s is written `983 B/s`, as short as its neighbours.
    static func split(_ figure: String) -> (lead: String, number: String, unit: String)? {
        for (long, short) in [(" bytes/s", " B/s"), (" byte/s", " B/s")] {
            guard let range = figure.range(of: long) else { continue }
            return ("", String(figure[..<range.lowerBound]), short + figure[range.upperBound...])
        }
        return BoardFigure.split(figure)
    }

    /// The first place beside CPU goes to a limit with a reading, ahead of one not said yet: with two, neither has room for its sessions.
    private static func leading(_ tiles: [BoardTileContent]) -> [BoardTileContent] {
        guard let first = tiles.firstIndex(where: { $0.limit != nil }), tiles[first].limit?.window == nil,
              let full = tiles.firstIndex(where: { $0.limit?.window != nil }) else { return tiles }
        var tiles = tiles
        tiles.swapAt(first, full)
        return tiles
    }

    private static func chart(_ line: LookLine, _ tone: GrainTone) -> BoardTileContent.Grain { line.isEmpty ? .bare : .chart(line, tone) }
}

extension BoardAgents.Limit {
    /// Claude Code has not said its limits yet: they come with a reply, which may be days away.
    var awaitsReply: Bool { tool == .claudeCode && waiting && window == nil && offerHidesHints == nil }

    /// Read a day ago or more (`AgentLimitWindow.ageText`): its bar is gray and it does not warn, as an old scan does not (D353).
    var isOld: Bool { age?.hasSuffix("d ago") ?? false }

    /// The colour of its bar.
    var grainTone: GrainTone { isOld ? .quiet : isLow ? .warning : .plain }
}

/// One row of a Monitor popover.
struct BoardDetailRow: Equatable, Identifiable {
    let id: String
    let name: String
    let icon: StatsRowIcon
    /// The bar's length, 0 to 1; nil where the reading is missing, which draws no bar.
    let share: Double?
    /// Nil in a list that ranks without a figure (energy); `—` when unread, never zero.
    var figure: String?
    let quits: Bool

    /// The first rows of CPU's page that are apps or agent sessions, their bars against the first.
    static func top(_ rows: [LookTableRow], sessions: Set<String>, own: String = BoardPopoverRow.ownBundle) -> [BoardDetailRow] {
        let shown = rows.filter { $0.category == .apps || $0.category == .agents }.prefix(BoardPopoverRow.count)
        let most = shown.map(\.value).max() ?? 0
        return shown.map { row in
            BoardDetailRow(id: row.id, name: row.name, icon: row.icon, share: row.figure != nil && most > 0 ? min(max(row.value / most, 0), 1) : nil,
                           figure: row.figure.map { row.figureMark.write($0) } ?? BoardPopoverRow.unread,
                           quits: !sessions.contains(row.id) && !BoardPopoverRow.isThisApp(row.icon, own: own))
        }
    }
}

/// Ports: each open port, who holds it, and that process's Quit.
struct BoardPortsDetail: Equatable {
    struct Row: Equatable, Identifiable {
        let id: String
        let port: String
        let name: String
        /// The agent session's folder the process belongs to, or the project it runs in (D374).
        let folder: String?
        let icon: StatsRowIcon
        let memory: String
        /// Against the largest in the list; nil when unread.
        let share: Double?
        /// Why there is no Quit; nil where the row has one.
        let locked: String?
        /// Who a Quit stops, where the row names its app instead.
        var process: String?
        /// What the port serves, for the browser (D374).
        var page: URL?

        var quitLabel: String { "Quit \(process ?? name) on port \(port)" }
        var spoken: String {
            [["Port \(port)", name, folder, memory == BoardPopoverRow.unread ? "memory unavailable" : memory].compactMap { $0 }.joined(separator: ", "), locked]
                .compactMap { $0 }.joined(separator: ". ")
        }
    }

    /// The ports other machines can reach, and those only this Mac can (D374).
    struct Section: Equatable, Identifiable {
        let title: String
        let rows: [Row]
        var id: String { title }
    }

    let figure: String?
    let caption: String?
    let rows: [Row]
    /// The same rows in their groups; empty while `PortReachSwitch` is off.
    var sections: [Section] = []
    /// Core's own words on what the list cannot see: an empty list never means every port is free.
    let caveat: String?
    let loading: Bool

    /// `reach` groups the ports by who can reach them and names their projects (D374); nil draws one list.
    init(_ ports: PortsDisplay, groups: [AppGroup], sessions: [AgentSession], reach: PortReach? = nil) {
        loading = ports == .loading
        switch ports {
        case .loading:
            figure = nil
            caption = nil
            rows = []
            caveat = nil
        case .failed(let message):
            figure = nil
            caption = message
            rows = []
            caveat = nil
        case .empty(let words):
            figure = "0 \(BoardFigure.open)"
            caption = nil
            rows = []
            caveat = words
        case .rows(let open, let words):
            figure = "\(Self.count(ports)) \(BoardFigure.open)"
            caption = reach == nil ? Self.holders(ports).map { "Held by \($0)" } : Self.reached(open)
            let most = open.compactMap { $0.process?.memoryBytes }.max() ?? 0
            rows = open.map { row in
                let memory = row.process?.memoryBytes
                // An app found through the process itself, so a reused PID never lends its name to another.
                let session = row.process.flatMap { process in sessions.first { $0.members.contains { $0.identity == process.identity } } }
                let app = row.process.flatMap { process in groups.first { $0.bundlePath != nil && $0.members.contains { $0.identity == process.identity } } }
                let icon: StatsRowIcon = if let session { .tool(session.tool) } else if let path = app?.bundlePath { .item(.app(bundlePath: path)) }
                    else { .item(.symbol(row.blockedReason == nil ? "terminal" : "gearshape")) }
                // A server started in a terminal belongs to the terminal's group and keeps its own name.
                let holds = app?.bundlePath.flatMap { path in row.process.map { PortReach.isOwn($0, of: path) } } ?? false
                let named = reach != nil && session == nil && holds ? app?.name : nil
                let project = reach?.project(of: row).map { ($0 as NSString).lastPathComponent }
                return Row(id: row.id, port: "\(row.port)", name: named ?? row.ownerName, folder: session?.label ?? project, icon: icon,
                           memory: memory.map { ResourceFormat.bytes(Double($0)) } ?? BoardPopoverRow.unread,
                           share: memory.flatMap { most > 0 ? Double($0) / Double(most) : nil }, locked: row.blockedReason,
                           process: named == nil ? nil : row.ownerName, page: reach == nil ? nil : PortReach.page(row, in: open))
            }
            if reach != nil {
                let reachable = Set(open.filter(PortReach.isOpen).map(\.id))
                sections = [Section(title: "Open to your network", rows: rows.filter { reachable.contains($0.id) }),
                            Section(title: "This Mac only", rows: rows.filter { !reachable.contains($0.id) })].filter { !$0.rows.isEmpty }
            }
            caveat = words
        }
    }

    /// The question before a port's process is asked to quit. It names every port the process holds and what it belongs to: a name and a
    /// PID do not tell two `node`s apart. Nil where the list no longer holds the row, or the process may not quit.
    static func quitRequest(_ id: String, in ports: PortsDisplay, groups: [AppGroup], sessions: [AgentSession], reach: PortReach? = nil) -> ActionRequest? {
        guard case .rows(let rows, _) = ports, let row = rows.first(where: { $0.id == id }), row.blockedReason == nil, let process = row.process else { return nil }
        let held = Set(rows.filter { $0.process?.identity == process.identity }.map(\.port)).sorted().map { "\($0)" }
        let names = held.count > 4 ? held.prefix(4) + ["\(held.count - 4) more"] : held
        let list = names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        let session = sessions.first { $0.members.contains { $0.identity == process.identity } }
        let app = groups.first { $0.bundlePath != nil && $0.members.contains { $0.identity == process.identity } }
        let owner = session.map { "It is part of the \($0.tool.displayName) session “\($0.label)”." } ?? app.map { "It is part of \($0.name)." }
        let runs = session == nil ? reach.flatMap { reach in reach.project(of: row).map { "It runs in \(reach.short($0))." } } : nil
        let message = ["PID \(process.pid) holds port\(held.count == 1 ? "" : "s") \(list).", owner, runs, "Unsaved work in it may be lost."]
        return ActionRequest(target: .process(process, .graceful), title: "Quit “\(process.name)” on port \(row.port)?",
                             message: message.compactMap { $0 }.joined(separator: " "), confirmLabel: "Quit", isDestructive: false,
                             summary: "Quit \(ActionCopy.label(process))")
    }

    /// The row's process quit or changed since the list was read.
    static let gone = ActionNotice(tone: .info, text: "That port changed since this list was read. Nothing was sent.")

    /// A port two processes hold is one open port.
    static func count(_ ports: PortsDisplay) -> Int {
        guard case .rows(let rows, _) = ports else { return 0 }
        return Set(rows.map(\.port)).count
    }

    /// `2 can be reached from your network`; a port with one holder open and another not counts once.
    static func reached(_ rows: [PortRow]) -> String {
        let open = Set(rows.filter(PortReach.isOpen).map(\.port)).count
        if open > 0 { return "\(open) can be reached from your network" }
        return Set(rows.map(\.port)).count == 1 ? "Only this Mac can reach it" : "Only this Mac can reach them"
    }

    /// `6 processes`, `1 process`; nil with none.
    static func holders(_ ports: PortsDisplay) -> String? {
        guard case .rows(let rows, _) = ports else { return nil }
        let count = Set(rows.map(\.pid)).count
        return count == 1 ? "1 process" : "\(count) processes"
    }
}

/// Battery: the charge over the last six hours, its health, and what uses the most energy since the popover opened.
struct BoardBatteryDetail: Equatable {
    let figure: String?
    let caption: String
    let low: Bool
    let line: LookLine
    let axis: [String]
    let health: String?
    let cycles: String?
    let rows: [BoardDetailRow]
    /// What the rows' place says when there is none; nil while they are on their way.
    let note: String?
    let waiting: Bool
    /// The list's heading, and what its figures are a share of where it has some.
    let listTitle: String
    let unit: String?

    /// `charge` is the app history's stretch since the Mac was unplugged (D372); without it the apps rank since the popover opened.
    init(_ availability: BatteryAvailability?, drain: Double?, line: LookLine, span: TimeInterval, health: BatteryHealth?, apps: BatteryApps,
         charge: AppHistoryCharge? = nil, own: String = BoardPopoverRow.ownBundle) {
        let reading = OverviewBattery(availability: availability, health: nil)
        figure = reading?.percent.map { "\($0)%" }
        low = reading?.isLow ?? false
        let state = if case .reading(let power)? = availability, power.minutes == nil { reading?.stateWord } else { reading?.timeLine }
        let falls = reading?.state == .onBattery || reading?.state == .low
        // The record's newest minute can still say battery when the charger is already in.
        let charge = falls ? charge : nil
        let now = [state ?? LookRegionStatus.unavailable, falls ? drain.map(Self.falling) : nil].compactMap { $0 }.joined(separator: " · ")
        // A line of its own: beside the other two it would break in its middle.
        caption = [now, charge?.unplugged].compactMap { $0 }.joined(separator: "\n")
        // One reading draws no line; the hours the recorder holds still do.
        let charts = charge.map { $0.line.runs.joined().count > 1 } ?? false
        self.line = charts ? charge?.line ?? line : line
        axis = charts ? charge?.axis ?? [] : Self.axis(line, span: span)
        listTitle = charge?.title ?? "Using the most energy"
        unit = charge == nil ? nil : AppHistoryCharge.unit
        self.health = health?.percent.map { "\($0)%" }
        cycles = health?.cycles.map { "\($0)" }
        if let charge {
            rows = charge.rows
            waiting = false
            note = nil
            return
        }
        rows = apps.rows.prefix(BoardPopoverRow.count).map { row in
            var id = "", quits = false
            switch row.id {
            // A background process has no bundle, so there is nothing to ask to quit (`AppQuit`).
            case .group(let group): (id, quits) = (group, row.icon.map { !BoardPopoverRow.isThisApp(.item($0), own: own) } ?? false)
            case .session(let session): id = session
            case .agents: id = "agents"
            }
            let icon: StatsRowIcon = row.tool.map { .tool($0) } ?? row.icon.map { .item($0) } ?? .item(.symbol("gearshape"))
            return BoardDetailRow(id: id, name: row.name, icon: icon, share: row.ratio, quits: quits)
        }
        waiting = apps == .waiting || apps == .collecting
        note = switch apps {
        case .quiet: "Nothing is using much energy"
        case .unavailable: "This Mac doesn’t report energy by app"
        case .hidden, .waiting, .collecting, .ranked: nil
        }
    }

    /// The chart in words: where the charge was and where it is.
    var trend: String {
        let values = line.runs.joined().map(\.value)
        guard let first = values.first, let last = values.last else { return "Battery charge" }
        return "Battery charge from \(Int(first.rounded()))% to \(Int(last.rounded()))% since \(axis.first.map { $0.prefix(1).lowercased() + $0.dropFirst() } ?? "TinySift opened")"
    }

    /// `falling 14% per hour`.
    static func falling(_ rate: Double) -> String {
        let pace = OverviewBatteryDrain.text(rate)
        return "falling " + pace.prefix(1).lowercased() + pace.dropFirst()
    }

    /// The two ends under a chart: `6 h ago` (or less while the record is younger) and `Now`.
    static func axis(_ line: LookLine, span: TimeInterval) -> [String] {
        let labels = line.isEmpty ? [] : LookOverviewAxis.labels(span: span)
        return labels.count >= 2 ? [labels[0], labels[labels.count - 1]] : []
    }
}

/// Network: the rate now, the last hour both ways on one scale, and what moved.
struct BoardNetworkDetail: Equatable {
    /// The last hour's two lines, both against one ceiling, so their heights compare.
    struct Lines: Equatable {
        var down = LookLine.empty
        var up = LookLine.empty
        var span: TimeInterval = 0

        var isEmpty: Bool { down.isEmpty && up.isEmpty }
    }

    let tile: BoardTileContent
    let caption: String?
    let lines: Lines
    let axis: [String]
    let received: String?
    let sent: String?
    /// `last 6 h`, the record's real span.
    let window: String?

    init(usage: FfiSystemUsage?, sampling: Bool, unit: NetworkSpeedUnit, lines: Lines, totals: OverviewNetwork.Totals?) {
        tile = BoardMonitor.network(usage, unit: unit, line: .empty, sampling: sampling)
        self.lines = lines
        axis = BoardBatteryDetail.axis(lines.down.isEmpty ? lines.up : lines.down, span: lines.span)
        let peak = lines.down.runs.joined().map(\.value).max().map { "peak \(ResourceFormat.rate($0, unit: unit)) \(BoardCPUPopover.within(lines.span))" }
        let words = [tile.caption, peak].compactMap { $0 }.joined(separator: " · ")
        caption = words.isEmpty ? nil : words
        received = totals.map { ResourceFormat.fileBytes($0.received) }
        sent = totals.map { ResourceFormat.fileBytes($0.sent) }
        window = totals.map { "last \(OverviewNetwork.spanText($0.span))" }
    }
}

/// Heat: macOS's thermal state in a sentence, and what works the Mac hardest.
struct BoardHeatDetail: Equatable {
    let level: ThermalLevel
    let rows: [BoardDetailRow]
    let waiting: String?

    var warns: Bool { level >= .serious }
    var sentence: String {
        switch level {
        case .nominal: "macOS isn’t slowing this Mac down."
        case .fair: "Warmer than usual. macOS isn’t slowing this Mac down."
        case .serious: "This Mac is hot, so macOS may slow it down."
        case .critical: "This Mac is very hot, so macOS slows it down."
        }
    }

    /// The same in a small tile's line.
    static func short(_ level: ThermalLevel) -> String {
        switch level {
        case .nominal: "Not slowed"
        case .fair: "A bit warm"
        case .serious: "May slow down"
        case .critical: "Slowing down"
        }
    }

    /// One dot for each of macOS's four states, up to this one.
    static func dots(_ level: ThermalLevel) -> GrainDots { GrainDots(on: level.rawValue + 1, of: ThermalLevel.critical.rawValue + 1) }
}

/// Claude Code's limits before it has said any: where they come from, and Anthropic's answer where that is turned off.
struct BoardClaudeWaitDetail: Equatable {
    /// `ClaudeServerAsk`'s setting is off, so its button has something to turn on.
    let offersAsk: Bool
    /// What went wrong last, when something did.
    let note: String?
    var sessions: [BoardAgents.Session] = []

    static let explanation = "Claude Code shares them when it replies in a terminal, not in its desktop app."
    /// In place of the button once the setting is on. True whether nothing was sent (no sign-in), nothing came back or a refusal did.
    static let asking = "TinySift tries Anthropic too. No limits from it yet."
    static let askTitle = "Ask Anthropic instead"
    static let ask = "Ask Anthropic"
    static let settings = "Agents Settings"
    static let askNote = "Sends your Claude Code sign-in token to api.anthropic.com, at most every 3 minutes."
}
