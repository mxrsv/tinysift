import CoreGraphics
import Foundation
import TinyEngine

/// The Monitor tab in grains and its tiles' own popovers (spec 2026-12-13-widget-board, D362, D363).
@MainActor enum MonitorGrainsTests {
    static func run() throws {
        try aColumnKeepsItsPeakAndAGapStaysEmpty()
        try aColumnFadesFromItsOwnTop()
        try looseGrainsNeverLeaveTheChart()
        try theGridFillsItsPlace()
        try aCountPastTheRowSaysHowManyMore()
        try offLeavesEveryTileAsItWas()
        try everyTileOpensSomething()
        try anUnsaidLimitSaysSoOverItsSessions()
        try theLargePlaceIsNeverEmpty()
        try theTabIsAsWideAsASheet()
        try aFigureStandsWithFewWords()
        try anOldLimitKeepsItsWordsAndLosesItsColour()
        try noTwoTilesShareAMark()
        try portsNameTheirHoldersAndLockWhatMayNotQuit()
        try aPortsQuitSaysWhatItStops()
        try aReusedPIDTakesNoAppsName()
        try batteryFallsOnlyWhileItDoes()
        try networkSaysWhatItMoved()
        try barsRunAgainstTheFirst()
        try popoversStayInTheWindow()
        print("PASS: 20 Monitor grain checks (the tab's width, the large place, few words, an old limit, marks of their own, peaks, gaps, shades, loose grains, the grid, dots, the switch off, what each tile opens, an unsaid limit, ports, their Quit and their owners, battery, network, the lists' bars, popovers inside the window)")
    }

    private static func point(_ x: Double, _ y: Double) -> LookLine.Point { LookLine.Point(x: x, y: y, at: Date(timeIntervalSince1970: x), value: y * 100) }

    private static func aColumnKeepsItsPeakAndAGapStaysEmpty() throws {
        let line = LookLine(runs: [[point(0, 0), point(0.04, 0.9), point(0.08, 0.1)], [point(0.55, 0.2), point(0.95, 0.6)]])
        let field = GrainField(line: line, columns: 10, rows: 10)
        try check(field.heights[0] == 9, "a short peak is kept: \(field.heights)")
        try check(field.heights[1...4].allSatisfy { $0 == nil }, "nothing recorded draws nothing: \(field.heights)")
        try check(field.heights[5...9].map { $0 ?? -1 } == [2, 3, 4, 5, 6], "two samples of one run fill what lies between: \(field.heights)")
        let quiet = GrainField(line: LookLine(runs: [[point(0, 0), point(1, 0)]]), columns: 4, rows: 6)
        try check(quiet.heights == [1, 1, 1, 1], "a reading at zero is one grain, not a gap: \(quiet.heights)")
        let slid = GrainField(line: LookLine(runs: [[point(0.26, 0.5), point(1, 0.5)]]), columns: 4, rows: 6)
        try check(slid.heights == [3, 3, 3, 3], "the step before the oldest reading is no gap: \(slid.heights)")
        let late = GrainField(line: LookLine(runs: [[point(0.51, 0.5), point(1, 0.5)]]), columns: 4, rows: 6)
        try check(late.heights == [nil, nil, 3, 3], "an hour that starts late stays empty before it: \(late.heights)")
        try check(GrainField(line: .empty, columns: 4, rows: 6).isEmpty && GrainField(line: line, columns: 0, rows: 0).heights.isEmpty, "no line, and no room")
        let full = GrainField(line: LookLine(runs: [[point(0, 1), point(1, 1)]]), columns: 3, rows: 5)
        try check(full.heights == [5, 5, 5], "a full column stops at the ceiling")
    }

    private static func aColumnFadesFromItsOwnTop() throws {
        let field = GrainField(line: LookLine(runs: [[point(0, 1), point(1, 1)]]), columns: 2, rows: 8)
        try check((0..<8).reversed().map { field.shade(row: $0, height: 8) } == [0, 0, 1, 1, 2, 2, 3, 3], "four shades down a full column")
        try check(field.shade(row: 0, height: 1) == 0, "a low column is as bright as a high one's top")
    }

    private static func looseGrainsNeverLeaveTheChart() throws {
        let field = GrainField(line: LookLine(runs: [[point(0, 0.5), point(1, 0.5)]]), columns: 6, rows: 8)
        try check(field.loose.map(\.column) == [3, 4, 5] && field.loose.allSatisfy { $0.row > 3 && $0.row < 8 }, "over the newest columns: \(field.loose)")
        try check(GrainField(line: LookLine(runs: [[point(0, 1), point(1, 1)]]), columns: 6, rows: 8).loose.isEmpty, "none over a full column")
        try check(GrainField(line: .empty, columns: 6, rows: 8).loose.isEmpty, "none where nothing was read")
    }

    private static func theGridFillsItsPlace() throws {
        let grid = GrainGrid(size: CGSize(width: 101, height: 30), pitch: 4)
        let first = grid.frame(column: 0, row: 0), last = grid.frame(column: grid.columns - 1, row: grid.rows - 1)
        try check(first.minX == 0 && abs(first.maxY - 30) < 0.001 && abs(last.maxX - 101) < 0.001 && abs(last.minY) < 0.001, "from edge to edge: \(first) \(last)")
        try check(grid.frame(column: 0, row: 0, hangs: true).minY == 0, "a hanging column starts under its ceiling")
        let none = GrainGrid(size: .zero, pitch: 4)
        try check(none.columns == 0 && none.rows == 0, "no room, no grain")
    }

    private static func aCountPastTheRowSaysHowManyMore() throws {
        try check(GrainDots(on: 2, of: 6).lit == 2 && GrainDots(on: 2, of: 6).more == nil, "each dot is one")
        let many = GrainDots(on: 128, of: 128)
        try check(many.shown == 8 && many.lit == 8 && many.more == "+120", "the rest in words: \(many)")
        try check(GrainDots(on: 5, of: 3).lit == 3, "never more lit than there are")
        try check(BoardHeatDetail.dots(.nominal) == GrainDots(on: 1, of: 4) && BoardHeatDetail.dots(.critical) == GrainDots(on: 4, of: 4), "macOS's four states")
    }

    // MARK: Tiles

    private static let line = LookLine(runs: [[point(0, 0.2), point(1, 0.6)]])

    private static func tiles(limits: [BoardAgents.Limit] = []) -> [BoardTileContent] {
        let system = [BoardSystem.cpu(nil, missing: .warming), BoardSystem.memory(nil, missing: .warming)].map { tile in
            var tile = tile
            tile.target = .popover(tile.id == "cpu" ? .cpu : .memory)
            return tile
        } + [BoardMonitor.battery(.reading(BatteryReading(percent: 78, state: .onBattery, minutes: 192))), BoardMonitor.heat(.nominal)].compactMap { $0 }
        return BoardGrid.monitor(system: system, limits: BoardAgents.limitTiles(limits, tab: false),
                                 activity: [BoardMonitor.sessions(sessions), BoardMonitor.network(nil, unit: .bytes, line: line, sampling: false), BoardMonitor.ports(ports)],
                                 cpuLine: line, windows: limits)
    }

    private static let sessions = [BoardAgents.Session(id: "a", tool: .claudeCode, label: "tinysift", cpu: 90, working: true),
                                   BoardAgents.Session(id: "b", tool: .codex, label: "winch", cpu: nil)]

    private static func process(_ pid: UInt32, _ name: String, start: UInt64 = 7, memory: UInt64? = 100 << 20) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: start, cpuPercent: 1, cpuMeasured: true, memoryBytes: memory,
                       executablePath: nil, cpuTimeNs: nil, responsiblePid: nil, responsibleStartTime: nil, role: nil, refusal: nil)
    }

    private static let ports = PortsDisplay.rows([
        PortRow(port: 3000, pid: 10, addresses: ["127.0.0.1"], process: process(10, "node", memory: 400 << 20), blockedReason: nil),
        PortRow(port: 3001, pid: 10, addresses: ["127.0.0.1"], process: process(10, "node", memory: 400 << 20), blockedReason: nil),
        PortRow(port: 5000, pid: 11, addresses: ["*"], process: process(11, "ControlCenter"), blockedReason: "macOS needs it."),
        PortRow(port: 5000, pid: 12, addresses: ["*"], process: nil, blockedReason: "Not in the sample."),
    ], caveat: "Only your own.")

    private static var facts: BoardMonitor.Facts {
        BoardMonitor.Facts(memoryLine: line, batteryLine: line, networkLine: line, thermal: .nominal, ports: ports, sessions: sessions)
    }

    private static func offLeavesEveryTileAsItWas() throws {
        let plain = tiles()
        try check(BoardMonitor.grained(plain, facts: facts, on: false) == plain, "with the switch off nothing changes")
        MonitorGrainsSwitch.override = nil
        try check(!DevFlags(built: false, defaults: nil).isOn(.monitorGrains), "a distribution build compiles it off")
    }

    private static func everyTileOpensSomething() throws {
        let limits = [BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 50, share: 0.5)]
        let shown = BoardGrid.place(BoardMonitor.grained(tiles(limits: limits), facts: facts, on: true)).map(\.tile)
        for tile in shown { try check(tile.target != nil && tile.grain != nil, "\(tile.id) opens nothing or has no mark") }
        func tile(_ id: String) -> BoardTileContent? { shown.first { $0.id == id } }
        try check(tile(BoardMonitor.portsID)?.target == .detail(.ports) && tile(BoardMonitor.portsID)?.caption == "3 processes", "Ports: \(String(describing: tile(BoardMonitor.portsID)))")
        try check(tile(BoardMonitor.portsID)?.grain == .dots(GrainDots(on: 3, of: 3), .ports), "a port two processes hold is one dot")
        try check(tile(BoardMonitor.heatID)?.target == .detail(.heat) && tile(BoardMonitor.heatID)?.caption == "Not slowed", "Heat")
        try check(tile("sessions")?.grain == .dots(GrainDots(on: 1, of: 2), .plain), "one of two works")
        try check(tile("limit-claude")?.grain == nil || tile("limit-claude")?.limit != nil, "a limit keeps its own popover")
        var low = facts
        low.thermal = .serious
        let hot = BoardMonitor.grained([BoardMonitor.heat(.serious)], facts: low, on: true)[0]
        try check(hot.grain == .dots(GrainDots(on: 3, of: 4), .warning), "a hot Mac takes the warning colour")
    }

    private static func anUnsaidLimitSaysSoOverItsSessions() throws {
        let waiting = BoardAgents.Limit(tool: .claudeCode, window: nil, percentLeft: 0, share: 0, waiting: true)
        let tile = BoardMonitor.grained(tiles(limits: [waiting]), facts: facts, on: true).first { $0.limit != nil }
        try check(tile?.figure == BoardMonitor.noLimits && tile?.captionText == BoardMonitor.limitsComeLater, "it says there is none yet: \(String(describing: tile))")
        try check(tile?.grain == .sessions([sessions[0]]), "over the tool's own sessions")
        let unreadable = BoardAgents.Limit(tool: .claudeCode, window: nil, percentLeft: 0, share: 0)
        let unread = BoardMonitor.grained(tiles(limits: [unreadable]), facts: facts, on: true).first { $0.limit != nil }
        try check(unread?.state == .unavailable && !unreadable.awaitsReply, "a limit that could not be read is no `not yet`")
    }

    private static func theLargePlaceIsNeverEmpty() throws {
        let waiting = BoardAgents.Limit(tool: .claudeCode, window: nil, percentLeft: 0, share: 0, waiting: true)
        let codex = BoardAgents.Limit(tool: .codex, window: "30-day", percentLeft: 10, share: 0.1, age: "9d ago")
        var none = facts
        none.sessions = []
        func placed(_ limits: [BoardAgents.Limit], _ facts: BoardMonitor.Facts, on: Bool = true) -> [BoardGrid.Placed] {
            BoardGrid.place(BoardMonitor.grained(tiles(limits: limits), facts: facts, on: on))
        }
        func full(_ tiles: [BoardGrid.Placed]) -> Bool { tiles.reduce(0) { $0 + $1.cell.width * $1.cell.height } % BoardGrid.columns == 0 }
        func tall(_ tiles: [BoardGrid.Placed]) -> [AgentTool] { tiles.filter { $0.cell.height > 1 }.compactMap { $0.tile.limit?.tool } }
        let two = placed([waiting, codex], none)
        try check(tall(two).isEmpty && two.compactMap { $0.tile.limit?.tool } == [.codex, .claudeCode], "two limits are a row each, the one with a reading first")
        try check(placed([waiting, codex], facts).compactMap { $0.tile.limit?.tool } == [.codex, .claudeCode], "with open sessions too")
        try check(two.filter { $0.cell.width == 2 }.map(\.tile.id).filter { !$0.hasPrefix("limit") } == ["cpu", "memory", BoardMonitor.networkID], "charts are wide")
        try check(two.allSatisfy { $0.cell.row + $0.cell.height <= BoardGrid.rows } && full(two), "the window holds them with no hole")
        try check(tall(placed([codex], none)) == [.codex] && tall(placed([waiting], facts)) == [.claudeCode], "one alone with something to show is large")
        let alone = placed([waiting], none)
        try check(tall(alone).isEmpty && full(alone), "one with nothing to show is a row high")
        try check(tall(placed([waiting, codex], none, on: false)) == [.claudeCode], "nothing moves with the switch off")
    }

    private static func theTabIsAsWideAsASheet() throws {
        let placed = BoardGrid.place(BoardMonitor.grained(tiles(), facts: facts, on: true)), plain = BoardGrid.place(tiles())
        func size(_ placed: [BoardGrid.Placed]) -> CGSize { placed.reduce(CGRect.zero) { $0.union($1.frame) }.size }
        let scale = BoardTileSize.large.scale
        try check((size(placed).width + 2 * BoardLayout.stripPadding) * scale == BoardLayout.Grain.strip && BoardLayout.Grain.strip == BoardLayout.sheetWidth, "\(size(placed))")
        try check(BoardLayout.Grain.strip + 2 * BoardLayout.Grain.margin <= BoardLayout.Tabs.width, "whole in the smallest window")
        try check(placed.allSatisfy { $0.tile.points == $0.frame.width }, "each tile draws the width of its cells")
        try check(size(plain).width == BoardLayout.Width.four.points && size(plain).height == size(placed).height, "no other tab, and not with the switch off")
        let room = CGSize(width: BoardLayout.Tabs.width, height: 900)
        try check(BoardLayout.Search.results(in: room, width: BoardLayout.Grain.strip).width == BoardLayout.Grain.strip, "Search opens as wide")
    }

    private static func aFigureStandsWithFewWords() throws {
        var held = facts
        held.plugged = true
        var memory = BoardSystem.memory(nil, missing: .warming)
        memory.state = .value("18.5 GB")
        memory.caption = "77% of 24 GB"
        var network = BoardMonitor.network(nil, unit: .bytes, line: line, sampling: false)
        network.state = .value("9 KB/s down")
        network.caption = "95 KB/s up"
        let codex = BoardAgents.Limit(tool: .codex, window: "30-day", percentLeft: 10, share: 0.1, resets: "Thu 12:36")
        let late = BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 10, share: 0.1, resets: "15:30", runsOut: "13:50")
        func aside(_ tile: BoardTileContent?, _ facts: BoardMonitor.Facts) -> BoardTileContent.Aside? { tile.flatMap { BoardMonitor.grained([$0], facts: facts, on: true)[0].aside } }
        try check(aside(memory, facts)?.words == "of 24 GB", "Memory keeps its whole")
        let rates = BoardMonitor.grained([network], facts: facts, on: true)[0]
        func small(_ figure: String) -> [String]? { BoardMonitor.split(figure).map { [$0.lead, $0.number, $0.unit] } }
        try check(small("983 bytes/s") == ["", "983", " B/s"] && small("1 byte/s down") == ["", "1", " B/s down"] && small("9 KB/s") == ["", "9", " KB/s"],
                  "a slow rate's unit is as small as any")
        try check(rates.figure == "9 KB/s" && rates.aside?.up == "95 KB/s" && rates.spoken == "Network, 9 KB/s down, 95 KB/s up", "both rates: \(rates.spoken)")
        let tries = GrainRowTry.all([.figure, .title, .subfigure])
        try check(Set(tries).count == tries.count && tries.first?.whole == true && tries.last?.whole == false, "two tries with one id stop the app: \(tries)")
        let battery = BoardMonitor.battery(.reading(BatteryReading(percent: 80, state: .pluggedNotCharging, minutes: nil)))
        try check(aside(battery, held)?.charges == true && aside(battery, facts) == nil, "a bolt on the charger, else the time left on its line")
        try check(BoardMonitor.plugged(.reading(BatteryReading(percent: 80, state: .charging, minutes: 9))) && !BoardMonitor.plugged(.absent), "what counts as plugged")
        try check(aside(BoardAgents.limitTiles([codex], tab: false).first, facts) == BoardTileContent.Aside(words: "30-day left", resets: "Thu 12:36"), "a limit's window and reset")
        try check(aside(BoardAgents.limitTiles([late], tab: false).first, facts)?.runsOut == "out ~13:50", "its end, where that comes first")
        var hot = facts
        hot.thermal = .serious
        try check(aside(BoardMonitor.heat(.nominal), facts) != nil && aside(BoardMonitor.heat(.serious), hot) == nil, "Heat says more only when macOS slows the Mac")
    }

    private static func anOldLimitKeepsItsWordsAndLosesItsColour() throws {
        func tone(_ age: String?, left: Int = 10) -> GrainTone {
            BoardAgents.Limit(tool: .codex, window: "30-day", percentLeft: left, share: Double(left) / 100, age: age).grainTone
        }
        try check(tone("9d ago") == .quiet && tone("1d ago", left: 60) == .quiet, "a day old or more is gray")
        func warns(_ age: String?) -> Bool {
            let limit = BoardAgents.Limit(tool: .codex, window: "30-day", percentLeft: 10, share: 0.1, age: age)
            return BoardMonitor.grained(BoardAgents.limitTiles([limit], tab: false), facts: facts, on: true)[0].low
        }
        try check(!warns("9d ago") && warns("2h ago"), "and does not warn, aloud either")
        try check(tone("23h ago") == .warning && tone(nil) == .warning && tone(nil, left: 60) == .plain, "a younger one warns as before")
    }

    private static func noTwoTilesShareAMark() throws {
        let symbols = BoardMonitor.grained(tiles(), facts: facts, on: true).compactMap { tile -> String? in
            if case .symbol(let name) = tile.glyph { name } else { nil }
        }
        try check(Set(symbols).count == symbols.count && symbols.count == tiles().count, "\(symbols)")
    }

    // MARK: Popovers

    private static func portsNameTheirHoldersAndLockWhatMayNotQuit() throws {
        let detail = BoardPortsDetail(ports, groups: [], sessions: [])
        try check(detail.figure == "3 open" && detail.caption == "Held by 3 processes" && detail.caveat == "Only your own.", "\(detail)")
        try check(detail.rows.map { $0.locked == nil } == [true, true, false, false], "only what may quit offers it")
        try check(detail.rows[0].share == 1 && detail.rows[2].share == 0.25 && detail.rows[3].share == nil && detail.rows[3].memory == BoardPopoverRow.unread,
                  "an unread size is no zero")
        try check(BoardPortsDetail(.empty(caveat: "Only your own."), groups: [], sessions: []).caveat == "Only your own.", "an empty list still says what it cannot see")
        let failed = BoardPortsDetail(.failed("lsof failed"), groups: [], sessions: [])
        try check(failed.figure == nil && !failed.loading && failed.caption == "lsof failed", "a failed read says why")
    }

    private static func aPortsQuitSaysWhatItStops() throws {
        let dev = AppGroup(id: "y", name: "Dev", bundlePath: "/Applications/Dev.app", members: [process(10, "node")])
        let asked = BoardPortsDetail.quitRequest("3001:10", in: ports, groups: [dev], sessions: [])
        try check(asked?.title == "Quit “node” on port 3001?" && asked?.target == .process(process(10, "node", memory: 400 << 20), .graceful), "\(String(describing: asked))")
        try check(asked?.message == "PID 10 holds ports 3000 and 3001. It is part of Dev. Unsaved work in it may be lost.", asked?.message ?? "none")
        let many = PortsDisplay.rows((3000..<3006).map { PortRow(port: UInt16($0), pid: 10, addresses: [], process: process(10, "node"), blockedReason: nil) }, caveat: "")
        let six = BoardPortsDetail.quitRequest("3002:10", in: many, groups: [], sessions: [])
        try check(six?.message == "PID 10 holds ports 3000, 3001, 3002, 3003 and 2 more. Unsaved work in it may be lost.", six?.message ?? "none")
        try check(BoardPortsDetail.quitRequest("5000:11", in: ports, groups: [], sessions: []) == nil, "a refused process is never asked")
        try check(BoardPortsDetail.quitRequest("9999:10", in: ports, groups: [], sessions: []) == nil
            && BoardPortsDetail.quitRequest("3001:10", in: .loading, groups: [], sessions: []) == nil, "a row that left the list asks nothing")
    }

    private static func aReusedPIDTakesNoAppsName() throws {
        let old = AppGroup(id: "x", name: "Xcode", bundlePath: "/Applications/Xcode.app", members: [process(10, "node", start: 3)])
        let same = AppGroup(id: "y", name: "Dev", bundlePath: "/Applications/Dev.app", members: [process(10, "node")])
        func icon(_ groups: [AppGroup]) -> StatsRowIcon { BoardPortsDetail(ports, groups: groups, sessions: []).rows[0].icon }
        try check(icon([old]) == .item(.symbol("terminal")), "another start time is another process")
        try check(icon([same]) == .item(.app(bundlePath: "/Applications/Dev.app")), "the same process takes its app's icon")
    }

    private static func batteryFallsOnlyWhileItDoes() throws {
        func detail(_ state: BatteryPowerState, minutes: Int? = 18, apps: BatteryApps = .collecting) -> BoardBatteryDetail {
            BoardBatteryDetail(.reading(BatteryReading(percent: 19, state: state, minutes: minutes)), drain: 60, line: line, span: 6 * 3600,
                               health: BatteryHealth(percent: 91, cycles: nil), apps: apps)
        }
        try check(detail(.onBattery).caption == "18m left · falling 60% per hour" && detail(.onBattery).axis == ["6 h ago", "Now"], "\(detail(.onBattery))")
        try check(detail(.charging).caption == "18m to full", "a charging battery is not falling: \(detail(.charging).caption)")
        try check(detail(.low).low && detail(.onBattery).health == "91%" && detail(.onBattery).cycles == nil, "health and cycles are read apart")
        try check(detail(.onBattery).waiting && detail(.onBattery, apps: .quiet).note != nil && !detail(.onBattery, apps: .quiet).waiting, "waiting is no empty list")
        let rows = [BatteryAppRow(id: .group("g"), name: "Mail", icon: .app(bundlePath: "/Mail.app"), tool: nil, place: 1, ratio: 1, cpuPercent: nil),
                    BatteryAppRow(id: .group("d"), name: "mds", icon: nil, tool: nil, place: 3, ratio: 0.2, cpuPercent: nil),
                    BatteryAppRow(id: .session("s"), name: "tinysift", icon: nil, tool: .codex, place: 2, ratio: 0.5, cpuPercent: nil)]
        try check(detail(.onBattery, apps: .ranked(rows)).rows.map(\.quits) == [true, false, false], "a background process and a session have no Quit here")
        let own = BoardBatteryDetail(.reading(BatteryReading(percent: 19, state: .onBattery, minutes: nil)), drain: nil, line: line, span: 3600, health: nil,
                                     apps: .ranked(rows), own: "/Mail.app")
        try check(own.rows.first?.quits == false, "TinySift offers no Quit of itself")
        try check(detail(.onBattery).trend == "Battery charge from 20% to 60% since 6 h ago", detail(.onBattery).trend)
        try check(BoardBatteryDetail(.unreadable, drain: nil, line: .empty, span: 0, health: nil, apps: .unavailable).figure == nil, "an unread battery has no figure")
    }

    private static func networkSaysWhatItMoved() throws {
        let totals = OverviewNetwork.Totals(received: 1_800_000_000, sent: 120_000_000, span: 6 * 3600)
        let detail = BoardNetworkDetail(usage: nil, sampling: false, unit: .bytes, lines: BoardNetworkDetail.Lines(down: line, up: line, span: 3600), totals: totals)
        try check(detail.tile.state == .unavailable && detail.window == "last 6 h" && detail.received != nil && detail.axis == ["60 min ago", "Now"], "\(detail)")
        let none = BoardNetworkDetail(usage: nil, sampling: true, unit: .bytes, lines: BoardNetworkDetail.Lines(), totals: nil)
        try check(none.received == nil && none.caption == nil && none.tile.state == .warming, "nothing counted is not zero")
    }

    private static func popoversStayInTheWindow() throws {
        let scale = BoardTileSize.large.scale
        for width in 1...2 {
            for column in 0...(BoardGrid.columns - width) {
                let frame = BoardGrid.frame(BoardGrid.Cell(column: column, row: 0, width: width, height: 1), unit: BoardLayout.Grain.unit)
                let anchor = BoardGrid.popoverAnchor(frame, scale: scale)
                let middle = BoardLayout.Grain.margin + (BoardLayout.stripPadding + frame.minX) * scale + anchor.midX
                let half = BoardLayout.Popover.width / 2 + BoardLayout.Popover.shadow
                let window = BoardLayout.Grain.strip + 2 * BoardLayout.Grain.margin
                try check(middle - half >= -0.01 && middle + half <= window + 0.01, "column \(column), \(width) wide: \(middle)")
                try check(anchor.width > 2 * BoardLayout.Popover.arrow * 0.9 && anchor.minX >= 0 && anchor.maxX <= frame.width * scale + 0.01 && anchor.height == frame.height * scale,
                          "the anchor is a part of its tile: \(anchor)")
                if width == 2 { try check(abs(anchor.width - frame.width * scale) < 0.01, "a wide tile hangs its popover from its middle: \(anchor)") }
            }
        }
    }

    private static func barsRunAgainstTheFirst() throws {
        func row(_ id: String, _ value: Double, figure: String?) -> LookTableRow {
            LookTableRow(id: id, name: id, processes: 1, icon: .none, category: .apps, figure: figure, share: nil, last: .text(nil), value: value)
        }
        let rows = BoardDetailRow.top([row("a", 80, figure: "80%"), row("b", 20, figure: "20%"), row("c", -1, figure: nil)], sessions: ["b"])
        try check(rows.map(\.share) == [1, 0.25, nil] && rows[2].figure == BoardPopoverRow.unread, "\(rows)")
        try check(rows.map(\.quits) == [true, false, true], "a session is quit in its own list")
        let own = LookTableRow(id: "own", name: "TinySift", processes: 1, icon: .item(.app(bundlePath: "/TinySift.app")), category: .apps, figure: "9%",
                               share: nil, last: .text(nil), value: 9)
        try check(BoardDetailRow.top([own], sessions: [], own: "/TinySift.app").map(\.quits) == [false], "TinySift offers no Quit of itself")
    }
}
