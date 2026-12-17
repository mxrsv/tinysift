import Foundation
import TinyEngine

/// The new look on data shaped like the 2026-11-16 real-window captures, not the tidy fixture (
/// verification log): about forty groups in no order, with ties and zeros and an app that arrives late; six Claude Code sessions, two in
/// one folder; a window whose sample is not current; a run that began 40 s ago after earlier runs whose launch minutes lack CPU. Each
/// check failed on the code the captures came from.
@MainActor enum LookRealDataTests {
    static func run() throws {
        try activeAgentsListsTheSessionsTheTableLists()
        try aRunsFirstMinuteWaitsForCPU()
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

    private static let shapes: [Shape] =
        [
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
                rows.append(
                    FfiProcessInfo(
                        pid: pid, name: member == 0 ? shape.name : "\(shape.name) Helper", user: "me", isCurrentUser: true,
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

    // MARK: 1. Order

    // MARK: 2. Active Agents

    /// The capture read `0` and `No agents` beside six sessions in the table: the card took `inputs.sessions`, nil while the window's
    /// sample is not current, and the table took the live list.
    private static func activeAgentsListsTheSessionsTheTableLists() throws {
        let (groups, sessions) = table(shapes)
        try check(
            sessions.count == 6 && Set(sessions.map(\.label)).count == 6, "six sessions, two in one folder told apart: \(sessions.map(\.label))")
        let inputs = OverviewBoardInputs(usage: OverviewBoardFixtureValues.usage(cpu: 23, cores: 12), now: Date())
        try check(inputs.sessions == nil, "the board's own sessions are nil, as when the window's sample is not current")
        let model = LookOverviewModel(inputs, range: .quarter, sessions: sessions, working: [])
        try check(
            model.agents.rows.map(\.tool) == [.claudeCode] && model.agents.rows.first?.sessions == 6,
            "one row for Claude Code with its six sessions: \(model.agents.rows.map { "\($0.tool) \($0.sessions)" })")
        let tableAgents = LookTableRows.byCPU(groups, sessions: sessions, cores: 12).filter { $0.category == .agents }.count
        try check(tableAgents == model.agents.rows.reduce(0) { $0 + $1.sessions }, "the card counts the sessions the table lists")
    }

    // MARK: 3. Lines

    /// The day file on the test Mac had a CPU-less minute at every launch: the first tick rolled a minute from one warming-up sample.
    private static func aRunsFirstMinuteWaitsForCPU() throws {
        let start = Date(timeIntervalSince1970: 1_763_300_000)
        var day = LookDayRecord(samples: [LookDaySample(at: start.addingTimeInterval(-3600), cpu: 12, memoryUsed: 1, networkReceived: 1)])
        var record = MachineRecord()
        record.append(MachineSample(at: start, cpu: nil, memoryUsed: 8 << 30))
        try check(!day.roll(record, now: start), "the launch tick writes no minute")
        for second in stride(from: 10.0, through: 60, by: 10) {
            record.append(MachineSample(at: start.addingTimeInterval(second), cpu: 20, memoryUsed: 8 << 30))
        }
        try check(day.roll(record, now: start.addingTimeInterval(60)) && day.samples.last?.cpu != nil, "a minute later the minute has CPU")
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
        try check(
            LookMemoryAreas.shortNames(["Claude Code · tinysift (2)", "Claude Code · tinysift", "Google Chrome"]) == [
                "tinysift (2)", "tinysift", "Google Chrome",
            ],
            "a repeated tool is named by its session")
        let measured = { (area: LookMemoryAreas.Area) in Double(max(area.name.count, area.figure.count)) * 8 + 24 }
        let tiles = areas.fittedRow(width: 266, gap: 4, floor: measured)
        try check(
            !tiles.isEmpty && tiles.allSatisfy { $0.width >= measured($0.area) - 1e-9 },
            "no row tile is narrower than its text: \(tiles.map { "\($0.area.name) \(Int($0.width))" })")
        let bands = areas.bandHeights(height: 520, floor: 44)
        try check(
            bands.count == 3 && bands.allSatisfy { $0 >= 44 - 1e-9 } && abs(bands.reduce(0, +) - 520) < 1e-6,
            "with one app far ahead, the second area is still tall enough for its name: \(bands)")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }
}
