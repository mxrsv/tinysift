#if TINY_SNAPSHOTS
import Foundation
import TinyEngine

/// The Monitor tab in grains (spec 2026-12-13-widget-board, D362, D363) over fixture readings; nothing is sampled and every scene is a
/// render. `board-ports`, `board-battery`, `board-network`, `board-heat`: the busy board with that tile's popover open under it, a row
/// under the pointer with its Quit. `board-ports-worst`: more ports than fit, a long name, a process nobody may quit and one with no
/// reading. `board-ports-reach`: the same popover by who can reach each port (D374). `board-battery-waiting`: a low battery, its health unread and the energy still being measured. `board-claude-wait`: Claude
/// Code's limits not said yet over its sessions, and Anthropic's answer offered.
extension BoardFixture {
    /// A reading over `minutes`, from a shape between 0 and 1.
    static func line(minutes: Double = 60, _ shape: (Double) -> Double) -> LookLine {
        let steps = 240
        let samples = (0...steps).map { step -> (at: Date, value: Double) in
            let part = Double(step) / Double(steps)
            return (now.addingTimeInterval((part - 1) * minutes * 60), min(max(shape(part), 0), 1))
        }
        return LookLine(runs: [samples], span: minutes * 60, newest: now, ceiling: 1)
    }

    static let monitorFacts = BoardMonitor.Facts(
        memoryLine: line { 0.6 + 0.03 * sin($0 * 9) }, batteryLine: charge, networkLine: download, thermal: .nominal, ports: ports(portOwners), sessions: sessions)

    private static let charge = line(minutes: 360) { $0 < 0.3 ? 0.6 + $0 : $0 < 0.7 ? 0.98 : 0.98 - ($0 - 0.7) * 0.67 }
    private static let download = line { 0.12 + 0.75 * exp(-pow(($0 - 0.5) / 0.07, 2)) + 0.1 * abs(sin($0 * 23)) }
    private static let upload = line { 0.05 + 0.08 * abs(sin($0 * 17)) }

    private static let portOwners: [(port: UInt16, name: String, megabytes: UInt64?, locked: Bool)] = [
        (3000, "node", 412, false), (5173, "vite", 236, false), (5432, "postgres", 96, false), (6379, "redis-server", 14, false),
        (5000, "ControlCenter", 38, true), (7000, "ControlCenter", 38, true),
    ]

    private static func ports(_ owners: [(port: UInt16, name: String, megabytes: UInt64?, locked: Bool)]) -> PortsDisplay {
        .rows(owners.enumerated().map { index, owner in
            let pid = UInt32(96_001 + (owner.name == "ControlCenter" ? 900 : index))
            let process = FfiProcessInfo(pid: pid, name: owner.name, user: "me", isCurrentUser: true, parentPid: 1, startTime: UInt64(pid), cpuPercent: 1,
                                         cpuMeasured: true, memoryBytes: owner.megabytes.map { $0 << 20 }, executablePath: nil, cpuTimeNs: nil,
                                         responsiblePid: nil, responsibleStartTime: nil, role: nil, refusal: nil)
            return PortRow(port: owner.port, pid: pid, addresses: ["127.0.0.1"], process: process,
                           blockedReason: owner.locked ? "macOS needs this process." : nil)
        }, caveat: "Only ports your own account can see.")
    }

    private static func detailRow(_ id: String, _ name: String, _ path: String, _ share: Double, _ figure: String?) -> BoardDetailRow {
        BoardDetailRow(id: id, name: name, icon: .item(.app(bundlePath: path)), share: share, figure: figure, quits: true)
    }

    private static func monitorPopover(_ tile: String, _ content: BoardShownPopover.Content, pointed: String? = nil) -> BoardContent {
        var board = busy()
        board.shown = BoardShownPopover(tile: tile, content: content, pointedRow: pointed)
        return board
    }

    static func portsPopover() -> BoardContent {
        monitorPopover(BoardMonitor.portsID, .ports(BoardPortsDetail(ports(portOwners), groups: [], sessions: [])), pointed: "3000:96001")
    }

    static func manyPorts(_ count: Int) -> PortsDisplay {
        var owners = (0..<count).map { (port: UInt16(40_000 + $0), name: "node", megabytes: UInt64(20 + $0) as UInt64?, locked: false) }
        owners[0] = (65_535, "a-development-server-with-a-very-long-process-name", 12_800, false)
        owners[1] = (7000, "ControlCenter", nil, true)
        return ports(owners)
    }

    static func portsPopoverWorst() -> BoardContent {
        monitorPopover(BoardMonitor.portsID, .ports(BoardPortsDetail(manyPorts(62), groups: [], sessions: [])), pointed: "65535:96001")
    }

    /// A session's server and an app's reachable from the network, and four more on this Mac only.
    static func portsPopoverReach() -> BoardContent {
        func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, megabytes: UInt64 = 1, path: String? = nil) -> FfiProcessInfo {
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: 1, cpuMeasured: true,
                           memoryBytes: megabytes << 20, executablePath: path, cpuTimeNs: nil, responsiblePid: nil, responsibleStartTime: nil, role: nil, refusal: nil)
        }
        func row(_ port: UInt16, _ process: FfiProcessInfo, _ address: String = "127.0.0.1") -> PortRow {
            PortRow(port: port, pid: process.pid, addresses: [address], process: process, blockedReason: nil)
        }
        let claude = process(97_001, "claude"), codex = process(97_002, "codex")
        let landing = process(97_003, "node", parent: claude.pid, megabytes: 412), winch = process(97_004, "node", parent: codex.pid, megabytes: 236)
        let editor = process(97_005, "Code Helper (Plugin)", megabytes: 188, path: "/Applications/Visual Studio Code.app/Contents/Code Helper"), site = process(97_006, "node", megabytes: 142)
        let rows = [row(3000, landing, "*"), row(4321, site), row(5173, winch), row(5432, process(97_007, "postgres", megabytes: 96)),
                    row(6379, process(97_008, "redis-server", megabytes: 14)), row(8081, editor, "*")]
        let sessions = AgentSessions.make([claude, codex, landing, winch], workingDirectories: [claude.pid: "/Users/me/dev/landing", codex.pid: "/Users/me/dev/winch"])
        let code = AppGroup(id: "code", name: "VS Code", bundlePath: "/Applications/Visual Studio Code.app", members: [editor])
        let reach = PortReach(folders: [site.pid: "/Users/me/dev/tinycore", editor.pid: "/Users/me/dev/winch"], home: "/Users/me")
        return monitorPopover(BoardMonitor.portsID, .ports(BoardPortsDetail(.rows(rows, caveat: "Only ports your own account can see."), groups: [code],
                                                                            sessions: sessions, reach: reach)), pointed: "3000:\(landing.pid)")
    }

    private static func batteryDetail(percent: Int, state: BatteryPowerState, minutes: Int, drain: Double, health: BatteryHealth?, waits: Bool) -> BoardBatteryDetail {
        let apps: [(String, String, Double)] = [("Safari", "/Applications/Safari.app", 1), ("Music", "/System/Applications/Music.app", 0.7),
                                                ("Mail", "/System/Applications/Mail.app", 0.4), ("Notes", "/System/Applications/Notes.app", 0.1)]
        let rows = apps.enumerated().map { index, app in
            BatteryAppRow(id: .group(app.0), name: app.0, icon: .app(bundlePath: app.1), tool: nil, place: index + 1, ratio: app.2, cpuPercent: nil)
        }
        return BoardBatteryDetail(.reading(BatteryReading(percent: percent, state: state, minutes: minutes)), drain: drain, line: charge, span: 360 * 60,
                                  health: health, apps: waits ? .collecting : .ranked(rows))
    }

    static func batteryPopover() -> BoardContent {
        monitorPopover(BoardMonitor.batteryID, .battery(batteryDetail(percent: 78, state: .onBattery, minutes: 192, drain: 14,
                                                                      health: BatteryHealth(percent: 91, cycles: 412), waits: false)), pointed: "Safari")
    }

    static func batteryPopoverWaiting() -> BoardContent {
        monitorPopover(BoardMonitor.batteryID, .battery(batteryDetail(percent: 4, state: .low, minutes: 9, drain: 60, health: nil, waits: true)))
    }

    static func networkPopover() -> BoardContent {
        var usage = popoverUsage()
        usage.network = FfiNetworkThroughput(receivedBytesPerSecond: 2_400_000, sentBytesPerSecond: 120_000)
        usage.networkWarmingUp = false
        return monitorPopover(BoardMonitor.networkID, .network(BoardNetworkDetail(
            usage: usage, sampling: false, unit: .bytes, lines: BoardNetworkDetail.Lines(down: download, up: upload, span: 3600),
            totals: OverviewNetwork.Totals(received: 1_800_000_000, sent: 120_000_000, span: 6 * 3600))))
    }

    static func heatPopover() -> BoardContent {
        let rows = [detailRow("xcode", "Xcode", "/Applications/Xcode.app", 1, percent(84)), detailRow("safari", "Safari", "/Applications/Safari.app", 0.44, percent(37)),
                    BoardDetailRow(id: "s1", name: "tinysift", icon: .tool(.claudeCode), share: 0.26, figure: percent(22), quits: false),
                    detailRow("mail", "Mail", "/System/Applications/Mail.app", 0.07, percent(6)),
                    detailRow("music", "Music", "/System/Applications/Music.app", 0.02, percent(2))]
        return monitorPopover(BoardMonitor.heatID, .heat(BoardHeatDetail(level: .nominal, rows: rows, waiting: nil)), pointed: "xcode")
    }

    static func claudeWaitPopover() -> BoardContent {
        var board = busy()
        board.agents = BoardAgents(limits: [BoardAgents.Limit(tool: .claudeCode, window: nil, percentLeft: 0, share: 0, waiting: true),
                                            BoardAgents.Limit(tool: .codex, window: "30-day", percentLeft: 10, share: 0.1, resets: "Thu 12:36", age: "7d ago")])
        board.windows = []
        board.shown = BoardShownPopover(tile: board.agents.tiles[0].id, content: .claude(BoardClaudeWaitDetail(
            offersAsk: true, note: nil, sessions: monitorFacts.sessions.filter { $0.tool == .claudeCode })))
        return board
    }
}
#endif
