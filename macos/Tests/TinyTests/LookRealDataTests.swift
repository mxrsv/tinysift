import Foundation
import TinyEngine

/// The new look on data shaped like the 2026-11-16 real-window captures, not the tidy fixture (
/// verification log): about forty groups in no order, with ties and zeros and an app that arrives late; six Claude Code sessions, two in
/// one folder; a window whose sample is not current; a run that began 40 s ago after earlier runs whose launch minutes lack CPU. Each
/// check failed on the code the captures came from.
@MainActor enum LookRealDataTests {
    static func run() throws {
        try tablesReadInTheOrderOfTheirFigures()
        try aHeldTableKeepsPlacesNotFigures()
        try activeAgentsListsTheSessionsTheTableLists()
        try aLineStartsAtItsFirstReadSample()
        try aRunsFirstMinuteWaitsForCPU()
        try breakdownsAddUpToExactly100()
        try theRealPageSmallThings()
        print(
            "PASS: 3 real-shaped data checks (tables in figure order with ties, zeros and a late app, every row kept; a held table keeps its places with live figures, drops a quit app without moving the pick, appends a new app, holds under focus and the menu, shows a picked sort at once; Active Agents lists the table's sessions when the sample is not current; lines start at their first read sample; a run's first minute waits for CPU; Breakdowns add up to exactly 100 with 0% parts in macOS; attention in one sentence, repeated tools named by session, a second area tall enough for its name, row tiles as wide as their text)"
        )
    }

    private static let gibibyte = Double(1 << 30)
    private static let english = Locale(identifier: "en_US")
    private static let claude = NSHomeDirectory() + "/.local/bin/claude"

    /// A group as the list reads it: its processes, its CPU in percent of one core, its memory in GiB, a session's folder.
    private struct Shape {
        let name: String
        let path: String
        let count: Int
        let cpu: Double
        let memory: Double
        var folder: String?

        init(_ name: String, _ path: String, _ count: Int, _ cpu: Double, _ memory: Double, _ folder: String? = nil) {
            (self.name, self.path, self.count, self.cpu, self.memory, self.folder) = (name, path, count, cpu, memory, folder)
        }
    }

    private static let shapes: [Shape] = [
        Shape("Rex Server", "/Applications/Rex Server.app/Contents/MacOS/Rex Server", 13, 0.4, 0.11),
        Shape("BiomeAgent", "/System/Library/PrivateFrameworks/BiomeStreams.framework/Support/BiomeAgent", 1, 3.6, 0.03),
        Shape("VTDecoderXPCService", "/System/Library/Frameworks/VideoToolbox.framework/XPCServices/VTDecoderXPCService", 6, 0, 0.56),
        Shape("claude", claude, 8, 2.4, 0.66, "tinysift"),
        Shape("Google Chrome", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", 52, 36, 4.92),
        Shape("TinySift Dev", "/Applications/TinySift Dev.app/Contents/MacOS/Tiny", 2, 10.8, 0.2),
        Shape("proactived", "/usr/libexec/proactived", 1, 0, 0.05),
        Shape("claude", claude, 5, 1.2, 0.55, "weather-api"),
        Shape("ContextStoreAgent", "/usr/libexec/ContextStoreAgent", 1, 1.2, 0.04),
        Shape("WindowManager", "/System/Library/CoreServices/WindowManager.app/Contents/MacOS/WindowManager", 1, 2.4, 0.09),
        Shape("ControlCenter", "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", 3, 3.6, 0.12),
        Shape("replayd", "/usr/libexec/replayd", 1, 2.4, 0.02),
        Shape("claude", claude, 6, 2.4, 0.62, "tinysift"),
        Shape("Rex Beta", "/Applications/Rex Beta.app/Contents/MacOS/Rex Beta", 3, 1.2, 0.43),
        Shape("TokenTracker", "/Applications/TokenTracker.app/Contents/MacOS/TokenTracker", 7, 4.8, 0.4),
        Shape("Code", "/Applications/Visual Studio Code.app/Contents/MacOS/Electron", 10, 2.4, 0.37),
        Shape("claude", claude, 5, 0, 0.56, "weather-api"),
        Shape("loginwindow", "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow", 1, 2.4, 0.17),
        Shape("iconservicesagent", "/System/Library/CoreServices/iconservicesagent", 2, 3.6, 0.04),
        Shape("tccd", "/System/Library/PrivateFrameworks/TCC.framework/Support/tccd", 2, 0, 0.006),
        Shape("duetexpertd", "/usr/libexec/duetexpertd", 1, 19.2, 0.02),
        Shape("claude", claude, 5, 0, 0.45, "weather-api"),
        Shape("cfprefsd", "/usr/sbin/cfprefsd", 16, 0, 0.011),
        Shape("WindowServer", "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer", 1, 18, 0.6),
        Shape("claude", claude, 4, 1.2, 0.47, "tinysift"),
        Shape("Slack", "/Applications/Slack.app/Contents/MacOS/Slack", 4, 0, 0.3),
        Shape("Xcode", "/Applications/Xcode.app/Contents/MacOS/Xcode", 1, 60, 1.2),
    ] + (0..<14).map { index in Shape("agentd\(index)", "/usr/libexec/agentd\(index)", 1, index % 3 == 0 ? 1.2 : 0, 0.01) }

    /// The processes of `shapes`, in the given order, and the session roots' folders.
    private static func processes(_ shapes: [Shape]) -> (rows: [FfiProcessInfo], folders: [UInt32: String]) {
        var rows: [FfiProcessInfo] = [], folders: [UInt32: String] = [:]
        var pid: UInt32 = 2000
        for shape in shapes {
            let parent = pid
            if let folder = shape.folder { folders[pid] = NSHomeDirectory() + "/Developer/" + folder }
            for member in 0..<shape.count {
                rows.append(FfiProcessInfo(pid: pid, name: member == 0 ? shape.name : "\(shape.name) Helper", user: "me", isCurrentUser: true,
                                           parentPid: member == 0 ? 1 : parent, startTime: 1_763_000_000 + UInt64(pid),
                                           cpuPercent: Float(shape.cpu / Double(shape.count)), cpuMeasured: true,
                                           memoryBytes: UInt64(shape.memory * gibibyte / Double(shape.count)),
                                           executablePath: member == 0 ? shape.path : (shape.path as NSString).deletingLastPathComponent + "/\(shape.name) Helper",
                                           refusal: nil))
                pid += 1
            }
        }
        return (rows, folders)
    }

    private static func table(_ shapes: [Shape]) -> (groups: [AppGroup], sessions: [AgentSession]) {
        let read = processes(shapes)
        let sessions = AgentSessions.make(read.rows, workingDirectories: read.folders)
        return (LookTableRows.ranked(groups: AppGroups.make(read.rows, catalog: [:]), sessions: sessions), sessions)
    }

    /// The captures read 3.0, 0.3, 0.9, 0.0, 0.1 under `CPU ⌄` and 4.92 GB, 112.8 MB, 577.1 MB under `Memory ⌄`: the order was
    /// `OverviewRanking`'s smoothed value with a 1.25 × lead, not the figure, and it kept 24 rows. Now the column and the order agree.
    private static func tablesReadInTheOrderOfTheirFigures() throws {
        let (groups, sessions) = table(shapes)
        let cpu = LookTableRows.byCPU(groups, sessions: sessions, cores: 12, locale: english)
        let shown = cpu.compactMap { $0.figure.flatMap { Double($0.replacingOccurrences(of: "%", with: "")) } }
        try check(shown.count == cpu.count && zip(shown, shown.dropFirst()).allSatisfy { $0 >= $1 }, "CPU rows read in order: \(shown)")
        try check(cpu.count == groups.count && cpu.count > 24, "every row is in the table, not the first 24: \(cpu.count) of \(groups.count)")
        try check(cpu.first?.name == "Xcode", "an app absent from earlier reads takes its place by its figure: \(cpu.first?.name ?? "none")")
        let zeros = cpu.filter { $0.figure == "0.0%" }.map(\.name)
        try check(zeros == zeros.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, "rows that read the same figure sit by name: \(zeros)")
        let reversed = LookTableRows.byCPU(Array(groups.reversed()), sessions: sessions, cores: 12, locale: english)
        try check(reversed.map(\.id) == cpu.map(\.id), "the order does not depend on the order the list arrived in")
        let memory = LookTableRows.byMemory(Array(groups.reversed()), sessions: sessions, totalBytes: 24 << 30)
        try check(zip(memory, memory.dropFirst()).allSatisfy { $0.value >= $1.value }, "Memory rows read in order: \(memory.prefix(6).map(\.figure))")
        let model = LookCPUModel(usage: OverviewBoardFixtureValues.usage(cpu: 23, cores: 12), listCPU: 23, history: LookHistory(MachineRecord()),
                                 range: .quarter, ranked: groups, sessions: sessions, series: [:])
        try check(model.top.map(\.id) == Array(model.rows.prefix(3)).map(\.id), "Top by CPU is the table's first three")
    }

    /// NL-F59, AC-G4 (logic half), pre-mortem 7: the hold as the table drives it, on the forty real-shaped rows. While held, a list read
    /// that re-sorts everything changes figures and bars but no place; an app that quits leaves without the pick moving to the app that
    /// takes its place; an app that arrives waits at the end; the order catches up only when the pointer, the keyboard focus and the `⋯`
    /// menu have all let go; a sort the user picks shows at once.
    private static func aHeldTableKeepsPlacesNotFigures() throws {
        let (groups, sessions) = table(shapes)
        let first = LookTableRows.byCPU(groups, sessions: sessions, cores: 12, locale: english)
        // The next read 25 s later: Xcode idles, Slack and two daemons spike, Rex Beta quits, Zoom starts above everyone. Same PIDs.
        let next = shapes.map { shape -> Shape in
            switch shape.name {
            case "Xcode": Shape(shape.name, shape.path, shape.count, 0, shape.memory)
            case "Slack": Shape(shape.name, shape.path, shape.count, 48, shape.memory)
            case "agentd3", "agentd4": Shape(shape.name, shape.path, shape.count, 30, shape.memory)
            default: shape
            }
        } + [Shape("zoom.us", "/Applications/zoom.us.app/Contents/MacOS/zoom.us", 3, 90, 0.5)]
        let read = table(next)
        let rexBeta = try unwrap(first.first { $0.name == "Rex Beta" }, "Rex Beta").id
        let second = LookTableRows.byCPU(read.groups.filter { $0.id != rexBeta }, sessions: read.sessions, cores: 12, locale: english)
        let ids = { (rows: [LookTableRow]) in rows.map(\.id) }
        try check(ids(second) != ids(first).filter { $0 != rexBeta }, "the next read re-sorts: the case is real")

        // Nothing holds: the table shows the ranking.
        try check(ids(LookRowOrder.shown(second, hold: LookRowHold())) == ids(second), "without a hold the new order shows at once")

        // The pointer enters with nothing picked: the first row (Xcode) is drawn picked.
        let entered = LookRowHold().adding(.pointer, shown: ids(first))
        try check(entered.picked(nil, in: ids(first)) == first.first?.id && first.first?.name == "Xcode", "the first row is drawn picked")
        let held = LookRowOrder.shown(second, hold: entered)
        let zoom = try unwrap(second.first { $0.name == "zoom.us" }, "zoom.us")
        try check(ids(held) == ids(first).filter { $0 != rexBeta } + [zoom.id], "places hold; Rex Beta leaves; zoom.us waits at the end")
        let slack = try unwrap(held.first { $0.name == "Slack" }, "Slack")
        try check(slack == second.first { $0.id == slack.id } && slack.figure == "4.0%", "Slack's figure and bar are the new read's: \(slack.figure ?? "—")")
        try check(held.first { $0.name == "Xcode" }?.figure == "0.0%", "Xcode stays in its place reading its new 0.0%")
        try check(entered.picked(nil, in: ids(held)) == first.first?.id, "the drawn pick stays on Xcode, not on the new first by figure")

        // The picked app quits while held: its row goes, and nothing else turns picked, neither the row that closes up nor the first.
        let code = try unwrap(first.first { $0.name == "Visual Studio Code" || $0.name == "Code" }, "VS Code").id
        let withoutCode = ids(held).filter { $0 != code }
        try check(entered.picked(code, in: ids(held)) == code, "a picked app is drawn picked wherever it sits")
        try check(entered.picked(code, in: withoutCode) == nil, "the picked app quit: the pick lands on no other app")
        let xcode = try unwrap(first.first?.id, "Xcode")
        try check(entered.picked(nil, in: ids(held).filter { $0 != xcode }) == nil, "the first row quit: the default pick does not slide down")

        // The `⋯` menu opens with the pointer in the table, then the pointer leaves over the menu: still held until the menu closes.
        let menu = entered.adding(.menu, shown: ids(held)).removing(.pointer)
        try check(ids(LookRowOrder.shown(second, hold: menu)) == ids(held), "the menu still holds the order")
        let released = menu.removing(.menu)
        try check(!released.isHolding && ids(LookRowOrder.shown(second, hold: released)) == ids(second), "the menu closes: the order catches up")
        try check(released.picked(nil, in: ids(second)) == zoom.id, "with nothing picked, the first row again")

        // Keyboard focus on a row holds alone, and joins a pointer hold without retaking its order.
        let focused = LookRowHold().adding(.focus, shown: ids(first))
        try check(ids(LookRowOrder.shown(second, hold: focused)) == ids(held), "a focused row holds the order")
        try check(focused.adding(.pointer, shown: ids(second)).order == ids(first), "the pointer joining a hold keeps the order it began with")
        try check(!focused.removing(.focus).isHolding, "focus leaves the table: the hold ends")

        // A sort the user picks under the pointer shows at once and holds from there.
        let byName = ids(LookTableSort.main.picking(.name).apply(to: second))
        let sorted = entered.retaking(byName)
        try check(ids(LookRowOrder.shown(second, hold: sorted)) == byName && sorted.reasons == [.pointer], "the picked sort shows under the pointer")
        try check(LookRowHold().retaking(byName) == LookRowHold(), "with no hold a sort needs no retake")
    }

    // MARK: 1. Order

    // MARK: 2. Active Agents

    /// The capture read `0` and `No agents` beside six sessions in the table: the card took `inputs.sessions`, nil while the window's
    /// sample is not current, and the table took the live list.
    private static func activeAgentsListsTheSessionsTheTableLists() throws {
        let (groups, sessions) = table(shapes)
        try check(sessions.count == 6 && Set(sessions.map(\.label)).count == 6, "six sessions, two in one folder told apart: \(sessions.map(\.label))")
        let inputs = OverviewBoardInputs(usage: OverviewBoardFixtureValues.usage(cpu: 23, cores: 12), now: Date())
        try check(inputs.sessions == nil, "the board's own sessions are nil, as when the window's sample is not current")
        let model = LookOverviewModel(inputs, range: .quarter, sessions: sessions, working: [])
        try check(model.agents.rows.map(\.tool) == [.claudeCode] && model.agents.rows.first?.sessions == 6,
                  "one row for Claude Code with its six sessions: \(model.agents.rows.map { "\($0.tool) \($0.sessions)" })")
        let tableAgents = LookTableRows.byCPU(groups, sessions: sessions, cores: 12).filter { $0.category == .agents }.count
        try check(tableAgents == model.agents.rows.reduce(0) { $0 + $1.sessions }, "the card counts the sessions the table lists")
    }

    /// The captures drew CPU and Network as stubs at the right with `Since 19:48`, Memory across the width: every line started at the
    /// oldest sample of any measure, and the samples at each launch have memory but no CPU or network.
    private static func aLineStartsAtItsFirstReadSample() throws {
        let now = Date(timeIntervalSince1970: 1_763_300_000)
        let runStart = now.addingTimeInterval(-40)
        var day = LookDayRecord()
        for minutes in [11, 10, 9, 7, 6, 5, 3, 2] {
            let launch = [11, 7, 3].contains(minutes)
            day.append(LookDaySample(at: runStart.addingTimeInterval(-Double(minutes) * 60), cpu: launch ? nil : 15, memoryUsed: 16 * gibibyte,
                                     networkReceived: launch ? nil : 200_000))
        }
        var record = MachineRecord()
        for index in 0...4 {
            record.append(MachineSample(at: runStart.addingTimeInterval(Double(index) * 10), cpu: index == 0 ? nil : 15, memoryUsed: 16 << 30,
                                        networkReceived: index == 0 ? nil : 4000))
        }
        let history = LookHistory(record, day: day)
        let cpuStart = runStart.addingTimeInterval(-10 * 60), memoryStart = runStart.addingTimeInterval(-11 * 60)
        try check(history.start(for: .quarter, of: .cpu) == cpuStart && history.start(for: .quarter, of: .memoryUsed) == memoryStart,
                  "each line starts at its own first read sample")
        // Overview's lanes share one time axis: they start where all three were first read, and `Since` names that.
        try check(history.since(for: .quarter, measures: [.cpu, .memoryUsed, .download]) == cpuStart, "Since names where the lanes start")
        var inputs = OverviewBoardInputs(usage: OverviewBoardFixtureValues.usage(cpu: 15, cores: 12), now: now)
        inputs.record = record
        let model = LookOverviewModel(inputs, day: day, range: .quarter, sessions: [], working: [])
        for (name, line) in [("CPU", model.cpu.line), ("Memory", model.memory.line), ("Network", model.network.line)] {
            try check(line.runs.first?.first?.x == 0 && line.live?.x == 1, "\(name) spans the card's width: \(line.runs.map { $0.map(\.x) })")
        }
        let page = LookCPUModel(usage: OverviewBoardFixtureValues.usage(cpu: 15, cores: 12), listCPU: 15, history: history, range: .quarter,
                                ranked: [], sessions: [], series: [:])
        try check(page.usage.line.runs.first?.first?.x == 0 && page.usage.line.live?.x == 1, "the CPU page's Usage line spans its width")
    }

    // MARK: 3. Lines

    /// The day file on the test Mac had a CPU-less minute at every launch: the first tick rolled a minute from one warming-up sample.
    private static func aRunsFirstMinuteWaitsForCPU() throws {
        let start = Date(timeIntervalSince1970: 1_763_300_000)
        var day = LookDayRecord(samples: [LookDaySample(at: start.addingTimeInterval(-3600), cpu: 12, memoryUsed: 1, networkReceived: 1)])
        var record = MachineRecord()
        record.append(MachineSample(at: start, cpu: nil, memoryUsed: 8 << 30))
        try check(!day.roll(record, now: start), "the launch tick writes no minute")
        for second in stride(from: 10.0, through: 60, by: 10) { record.append(MachineSample(at: start.addingTimeInterval(second), cpu: 20, memoryUsed: 8 << 30)) }
        try check(day.roll(record, now: start.addingTimeInterval(60)) && day.samples.last?.cpu != nil, "a minute later the minute has CPU")
    }

    /// The capture read Apps 6, Agents 1, macOS 17, Idle 77: 101, each part rounded on its own.
    private static func breakdownsAddUpToExactly100() throws {
        let rows = [(StatsCategory.apps, 5.6), (.agents, 0.6), (.tools, 0.3)].enumerated().map { index, part in
            LookTableRow(id: "\(index)", name: "\(index)", processes: 1, icon: .none, category: part.0, figure: nil, share: nil, last: .text(nil), value: part.1)
        }
        let cpu = try unwrap(LookCPUModel.breakdown(rows, listCPU: 22.8), "a CPU Breakdown")
        try check(cpu.parts.reduce(0) { $0 + $1.percent } == 100, "the parts read 100: \(cpu.parts.map { "\($0.name) \($0.percent)" })")
        try check(cpu.parts.last?.percent == 100 - cpu.parts.dropLast().reduce(0) { $0 + $1.percent }, "Idle reads 100 less what the parts read")
        try check(cpu.parts.map(\.name) == ["Apps", "Agents", "macOS", "Idle"], "always the same four rows: \(cpu.parts.map(\.name))")
        try check(abs(cpu.parts.reduce(0) { $0 + $1.value } - 100) < 1e-9 && abs((cpu.parts.last?.value ?? 0) - 77.2) < 1e-4, "Idle stays 100 − 22.8 (a Float read)")
        // The render's case: Agents at 0.6% that the rounding leaves at 0 keeps its row at 0%: the list never changes length.
        let agentsRows = [(StatsCategory.apps, 9.7), (.agents, 0.6)].enumerated().map { index, part in
            LookTableRow(id: "\(index)", name: "\(index)", processes: 1, icon: .none, category: part.0, figure: nil, share: nil, last: .text(nil), value: part.1)
        }
        let rounded = try unwrap(LookCPUModel.breakdown(agentsRows, listCPU: 23), "a CPU Breakdown")
        try check(rounded.parts.map(\.name) == ["Apps", "Agents", "macOS", "Idle"] && rounded.parts.reduce(0) { $0 + $1.percent } == 100,
                  "four rows and 100% after rounding: \(rounded.parts.map { "\($0.name) \($0.percent)" })")
        let split = try unwrap(StatsSplit(parts: [(.apps, 6.3), (.agents, 2.0), (.tools, 0.1), (.compressed, 3.1)], total: 16.6, remainder: .macOS), "a split")
        let memory = try unwrap(LookBreakdown.memory(split, totalGiB: 24), "a Memory Breakdown")
        try check(memory.parts.reduce(0) { $0 + $1.percent } == 100 && memory.parts.map(\.name) == ["Apps", "Agents", "macOS", "Free"],
                  "Memory's shares read 100 in four fixed rows: \(memory.parts.map { "\($0.name) \($0.percent)" })")
        try check(abs((memory.parts.last?.value ?? 0) - 7.4) < 1e-9, "Free stays total − used")
    }

    // MARK: 5. Breakdown

    // MARK: 8. Small things

    private static func theRealPageSmallThings() throws {
        let disk = AttentionLine(mark: .severity(.warning), subject: "Startup disk", fact: Severity.warning.word(for: .storage), action: .findSpace)
        try check(LookAttention([disk]).text == "Startup disk getting full", "one sentence: \(LookAttention([disk]).text)")
        let (groups, sessions) = table(shapes)
        let rows = LookTableRows.byMemory(groups, sessions: sessions, totalBytes: 24 << 30)
        let areas = LookMemoryAreas(rows)
        let names = (areas.wide + areas.row).map(\.name)
        try check(Set(names).count == names.count, "no two areas read the same name: \(names)")
        try check(LookMemoryAreas.shortNames(["Claude Code · tinysift (2)", "Claude Code · tinysift", "Google Chrome"]) == ["tinysift (2)", "tinysift", "Google Chrome"],
                  "a repeated tool is named by its session")
        let measured = { (area: LookMemoryAreas.Area) in Double(max(area.name.count, area.figure.count)) * 8 + 24 }
        let tiles = areas.fittedRow(width: 266, gap: 4, floor: measured)
        try check(!tiles.isEmpty && tiles.allSatisfy { $0.width >= measured($0.area) - 1e-9 }, "no row tile is narrower than its text: \(tiles.map { "\($0.area.name) \(Int($0.width))" })")
        let bands = areas.bandHeights(height: 520, floor: 44)
        try check(bands.count == 3 && bands.allSatisfy { $0 >= 44 - 1e-9 } && abs(bands.reduce(0, +) - 520) < 1e-6,
                  "with one app far ahead, the second area is still tall enough for its name: \(bands)")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }
}
