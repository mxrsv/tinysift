import Foundation
import TinyEngine

/// The shared detail popover's contents (stats pages PO1–PO5): the opening page decides what leads, the busiest or largest three
/// processes follow, a process core refuses or that ended offers no Quit, and a popover stays bound to the PID plus start time
/// it was opened for.
enum PopoverContentTests {
    static func run() throws {
        try thePageDecidesWhatLeads()
        try childrenAreTheTopThreeByThePagesMeasure()
        try aRefusedOrEndedProcessOffersNoQuit()
        try aPopoverStaysBoundToItsProcess()
        try aSessionShowsItsBranchCostAndTree()
        try aRepoOffersEndForItsIdleSessions()
        print("PASS: 5 popover content checks (lead per page, top three, refused and ended, bound identity, session, repo)")
    }

    private static let mebibyte: UInt64 = 1 << 20

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float?, memory: UInt64?, path: String? = nil,
                                start: UInt64? = nil, refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: start ?? UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: refusal)
    }

    /// Chrome: five processes, 31% CPU, the main one first by start time.
    private static var chrome: AppGroup {
        AppGroup(id: "chrome", name: "Google Chrome", bundlePath: "/Applications/Google Chrome.app", members: [
            process(812, "Google Chrome", cpu: 5, memory: 900 * mebibyte, path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"),
            process(820, "Google Chrome Helper (GPU)", parent: 812, cpu: 14, memory: 300 * mebibyte),
            process(830, "Google Chrome Helper (Renderer)", parent: 812, cpu: 9, memory: 1_400 * mebibyte),
            process(840, "Google Chrome Helper", parent: 812, cpu: 2, memory: 100 * mebibyte),
            process(850, "Google Chrome Helper (Renderer)", parent: 812, cpu: 1, memory: 800 * mebibyte),
        ])
    }

    private static func series(_ values: [Double]) -> ResourceSeries {
        var series = ResourceSeries()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        for (index, value) in values.enumerated() { series.append(value, at: start.addingTimeInterval(Double(index) * 2)) }
        return series
    }

    private static func thePageDecidesWhatLeads() throws {
        let cpu = ProcessPopoverModel.make(chrome, lead: .cpu, cpu: series([20, 96, 31]), memory: nil, totalMemory: 64 << 30,
                                           parent: "launchd (1)", ports: [])
        try check(cpu.figure == "31" && cpu.unit == "% CPU", "on CPU, CPU now leads")
        try check(cpu.stats.map(\.label) == ["5-min peak"] && cpu.stats.first?.value == "96%", "then its 5-minute peak, alone")
        try check(cpu.other.label == "Memory", "memory follows in one line")
        let ram = ProcessPopoverModel.make(chrome, lead: .memory, cpu: series([20, 96, 31]), memory: nil, totalMemory: 64 << 30,
                                           parent: "launchd (1)", ports: [])
        try check(ram.unit == "GB" && ram.stats.map(\.label) == ["5 min", "Of total"], "on RAM, memory leads with its change and share")
        try check(ram.stats.first?.value == "—", "a change without five minutes of samples is not invented")
        try check(ram.other.label == "CPU" && ram.other.value.hasSuffix("peak 96% in 5 min"), "CPU follows in one line with its peak")
        try check(cpu.kind == "App · 5 processes" && cpu.facts.map(\.label) == ["Parent", "Path"], "an app's kind and facts")
        try check(cpu.facts.last?.value == .path("/Applications/Google Chrome.app"), "the path is the bundle, never arguments")
        let served = ProcessPopoverModel.make(chrome, lead: .cpu, cpu: nil, memory: nil, totalMemory: nil, parent: nil, ports: [8080, 3000])
        try check(served.facts.last?.value == .ports([3000, 8080]) && served.stats.first?.value == "—", "ports as chips; no series, no peak")
    }

    private static func childrenAreTheTopThreeByThePagesMeasure() throws {
        let cpu = ProcessPopoverModel.make(chrome, lead: .cpu, cpu: nil, memory: nil, totalMemory: nil, parent: nil, ports: [])
        try check(cpu.children.map(\.name) == ["Google Chrome Helper (GPU)", "Google Chrome Helper (Renderer)", "Google Chrome"],
                  "on CPU, the three busiest")
        try check(cpu.moreChildren == 2, "then how many more")
        let ram = ProcessPopoverModel.make(chrome, lead: .memory, cpu: nil, memory: nil, totalMemory: nil, parent: nil, ports: [])
        try check(ram.children.first?.name == "Google Chrome Helper (Renderer)" && ram.children[1].name == "Google Chrome",
                  "on RAM, the three largest")
        let lone = AppGroup(id: "daemon", name: "daemon", bundlePath: nil, members: [process(30, "daemon", cpu: 5, memory: 10, path: "/usr/sbin/daemon")])
        let single = ProcessPopoverModel.make(lone, lead: .cpu, cpu: nil, memory: nil, totalMemory: nil, parent: nil, ports: [])
        try check(single.children.isEmpty && single.kind == "Background process", "one process lists no children")
    }

    private static func aRefusedOrEndedProcessOffersNoQuit() throws {
        let app = ProcessPopoverModel.make(chrome, lead: .cpu, cpu: nil, memory: nil, totalMemory: nil, parent: nil, ports: [])
        try check(app.actions == DetailPopoverActions(primary: .quit, menu: [.forceQuit, .revealInFinder, .copyPID]), "an app: Quit…, then the menu")
        let launchd = AppGroup(id: "launchd", name: "launchd", bundlePath: nil,
                               members: [process(1, "launchd", parent: 0, cpu: 1, memory: 10, path: "/sbin/launchd", refusal: .systemProcess)])
        let refused = ProcessPopoverModel.make(launchd, lead: .cpu, cpu: nil, memory: nil, totalMemory: nil, parent: nil, ports: [])
        try check(refused.actions.primary == nil && !refused.actions.menu.contains(.forceQuit), "core's refusal hides Quit and Force Quit")
        try check(refused.actions.menu == [.revealInFinder, .copyPID], "what is left is read-only")
        let ended = ProcessPopoverModel.make(chrome, lead: .cpu, cpu: nil, memory: nil, totalMemory: nil, parent: nil, ports: [], ended: true)
        try check(ended.actions == DetailPopoverActions.none, "an ended process offers nothing")
        try check(PopoverAction.forceQuit.isDestructive && !PopoverAction.quit.isDestructive && PopoverAction.endAll(3).title == "End All 3 Idle…",
                  "Force Quit is the destructive item")
    }

    private static func aPopoverStaysBoundToItsProcess() throws {
        let model = ProcessPopoverModel.make(chrome, lead: .cpu, cpu: nil, memory: nil, totalMemory: nil, parent: nil, ports: [])
        let identity = try require(model.identity)
        try check(identity == ProcessIdentity(pid: 812, startTime: 812), "bound to the group's oldest process, PID and start time")
        try check(PopoverBinding.live(identity, in: chrome.members)?.pid == 812, "found while it runs")
        let reused = [process(812, "Google Chrome", cpu: 5, memory: 10, start: 9_999)]
        try check(PopoverBinding.live(identity, in: reused) == nil, "a reused PID is not the same process")
        try check(PopoverBinding.live(identity, in: []) == nil, "an ended process is gone")
    }

    private static func session(directory: String = "/dev/tinysift") -> AgentSession {
        let rows = [process(1, "launchd", parent: 0, cpu: 0, memory: 1), process(60, "zsh", cpu: 0, memory: 1),
                    process(61, "claude", parent: 60, cpu: 61, memory: 2_150 * mebibyte, path: "/bin/claude"),
                    process(62, "node", parent: 61, cpu: 22, memory: 210 * mebibyte), process(63, "swift-build", parent: 61, cpu: 12, memory: 160 * mebibyte),
                    process(64, "swift-frontend", parent: 63, cpu: 17, memory: 40 * mebibyte)]
        return AgentSessions.make(rows, workingDirectories: [61: directory])[0]
    }

    private static func aSessionShowsItsBranchCostAndTree() throws {
        let now = Date(timeIntervalSince1970: 61 + 46 * 60)
        let limit = PopoverLimit(name: "Claude Code 5-hour", percentLeft: 7)
        let model = SessionPopoverModel.make(session(), branch: "feature-x", now: now, cpuTimeNs: 38 * 60_000_000_000, limit: limit,
                                             parent: "zsh (60)", ports: [52_993, 3001])
        try check(model.subtitle == "Claude Code · tinysift · feature-x", "tool, repo and a branch other than main")
        try check(SessionPopoverModel.make(session(), branch: "main", now: now, cpuTimeNs: nil, limit: nil, parent: nil, ports: []).subtitle
                  == "Claude Code · tinysift", "main is not named")
        try check(model.figure == "112" && model.stats.map(\.value) == ["46 min", "38 CPU-min"], "CPU now, ran and cost")
        try check(limit.text == "Claude Code 5-hour · 7% left" && limit.isLow, "the limit it spends, low at 10% or less")
        try check(model.tree.map(\.name) == ["claude", "node", "swift-build", "swift-frontend"] && model.tree.map(\.depth) == [0, 1, 1, 2],
                  "the whole tree, each process under its parent")
        try check(model.facts.map(\.label) == ["PID", "Parent", "Folder", "Ports"] && model.facts.last?.value == .ports([3001, 52_993]),
                  "PID, parent, folder and ports")
        try check(model.actions == DetailPopoverActions(primary: .quit, menu: [.forceQuit, .openFolder, .copyPath]), "Quit…, then the menu")
        try check(SessionPopoverModel.make(session(), branch: nil, now: now, cpuTimeNs: nil, limit: nil, parent: nil, ports: []).stats.last?.value
                  == PopoverReadings.unavailable, "a cost core has not read is unavailable, never zero")
        try check(model.identity == ProcessIdentity(pid: 61, startTime: 61), "bound to the session's root")
    }

    private static func aRepoOffersEndForItsIdleSessions() throws {
        let idle = session()
        let one = RepoPopoverModel.make(repo: "tinysift", sessions: [idle], idle: [idle.id: 47 * 60], limit: nil)
        try check(one.subtitle == "1 idle session" && one.actions.primary == .endSession, "one session: End session…")
        try check(one.stats.first?.value == "47 min" && one.sessions.first?.value.hasPrefix("Idle 47 min") == true, "how long it has been idle")
        let many = RepoPopoverModel.make(repo: "tinysift", sessions: [idle, idle], idle: [:], limit: nil)
        try check(many.actions.primary == .endAll(2) && many.subtitle == "2 idle sessions", "several: End all N…")
        try check(many.stats.first?.value == "—" && many.sessions.first?.value.hasPrefix(PopoverReadings.unavailable) == true,
                  "an idle time nobody recorded is not guessed")
        try check(many.actions.menu == [.openFolder, .copyPath] && many.tools == [.claudeCode], "the folder actions and the tools' logos")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "a popover fixture has no value") }
        return value
    }
}
