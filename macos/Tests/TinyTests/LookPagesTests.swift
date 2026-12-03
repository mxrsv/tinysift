import AppKit
import Foundation
import TinyEngine

/// The new Memory and CPU pages (sections 3.3 and 3.4): each Breakdown from one list read,
/// adding up to its whole and never negative (AC-M2, AC-C2, AC-G8), the memory areas in proportion (AC-M4), the table's bar (AC-M3),
/// the CPU rows under the Mac's total with one scale for `Last 5 min` (AC-C3), `Top by CPU` (AC-C4), and the sidebar's `Memory`.
@MainActor enum LookPagesTests {
    static func run() throws {
        try memoryBreakdownAddsUpToTheRAM()
        try memoryAreasAreInProportion()
        try memoryRowsBarIsAShareOfTheRAM()
        try cpuBreakdownIsOneReadAndNeverNegative()
        try cpuRowsShareOneScaleAndTopThree()
        try theSidebarSaysMemoryWithTheNewLook()
        try everyCPURowRecordsItsLastFiveMinutes()
        try areasNeverCutTheirNameOrFigure()
        try topByCPUGivesTheNameItsRoom()
        try agentRowsFitTheirLines()
        print("PASS: 10 new Memory and CPU checks (row tiles keep room for name and figure, Top by CPU names fit at 1180 and 1440, agent rows fit at three sizes, Memory Breakdown sums, areas in proportion, memory bar, CPU Breakdown one read and never negative, one trend scale and top three, sidebar Memory, session and folded rows recorded)")
    }

    private static let gibibyte = Double(1 << 30)

    private static func process(_ pid: UInt32, _ name: String, path: String?, cpu: Float, memoryGiB: Double, parent: UInt32 = 1) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu, cpuMeasured: true,
                       memoryBytes: UInt64(memoryGiB * gibibyte), executablePath: path, refusal: nil)
    }

    private static func usage(cpu: Float, usedGiB: Double, wiredGiB: Double = 2.9, compressedGiB: Double = 1.3) -> FfiSystemUsage {
        var usage = OverviewBoardFixtureValues.usage(cpu: cpu, cores: 12)
        usage.memoryUsedBytes = UInt64(usedGiB * gibibyte)
        usage.memoryAppsBytes = UInt64((usedGiB - wiredGiB - compressedGiB) * gibibyte)
        usage.memoryWiredBytes = UInt64(wiredGiB * gibibyte)
        usage.memoryCompressedBytes = UInt64(compressedGiB * gibibyte)
        return usage
    }

    private static let rows = [
        process(10, "Code", path: "/Applications/Code.app/Contents/MacOS/Code", cpu: 456, memoryGiB: 6.1),
        process(11, "Chrome", path: "/Applications/Chrome.app/Contents/MacOS/Chrome", cpu: 192, memoryGiB: 2.7),
        process(12, "Discord", path: "/Applications/Discord.app/Contents/MacOS/Discord", cpu: 84, memoryGiB: 1.1),
        process(13, "Slack", path: "/Applications/Slack.app/Contents/MacOS/Slack", cpu: 36, memoryGiB: 0.6),
        process(14, "Notion", path: "/Applications/Notion.app/Contents/MacOS/Notion", cpu: 12, memoryGiB: 0.2),
        process(15, "Spotify", path: "/Applications/Spotify.app/Contents/MacOS/Spotify", cpu: 12, memoryGiB: 0.2),
        process(16, "WindowServer", path: "/System/Library/WindowServer", cpu: 72, memoryGiB: 0.9),
    ]

    private static var groups: [AppGroup] { AppGroups.make(rows, catalog: [:]) }

    private static func ranked(by sort: AppState.Sort) -> [AppGroup] { AppState.sortedGroups(LookTableRows.ranked(groups: groups, sessions: []), sort: sort) }

    // MARK: Memory

    private static func memory(_ usage: FfiSystemUsage) -> LookMemoryModel {
        LookMemoryModel(usage: usage, history: LookHistory(MachineRecord()), range: .quarter, ranked: ranked(by: .memory), apps: groups, sessions: [])
    }

    private static func memoryBreakdownAddsUpToTheRAM() throws {
        let model = memory(usage(cpu: 36, usedGiB: 14.8))
        let breakdown = try unwrap(model.breakdown, "a Breakdown")
        try check(abs(breakdown.parts.reduce(0) { $0 + $1.value } - 24) < 1e-6, "the parts and Free add up to the Mac's 24 GB")
        try check(breakdown.parts.allSatisfy { $0.value >= 0 }, "no part is negative")
        try check(breakdown.parts.last?.name == "Free" && abs((breakdown.parts.last?.value ?? 0) - (24 - 14.8)) < 1e-6, "Free = total − used")
        try check(!breakdown.parts.contains { $0.name == "Compressed" } && breakdown.parts.contains { $0.name == "macOS" }, "Compressed reads inside macOS")
        try check(!breakdown.parts.contains { $0.name == "System" }, "never `System` for a kind (spec section 2)")
        try check(model.whole == "(24 GB)" && model.usage.second == "\(ResourceFormat.percent(14.8 / 24 * 100)) of 24 GB", "the card's total and second line")
        // Apps reading more than what is used (footprints count shared and compressed pages) shrink together; nothing goes negative.
        let tight = try unwrap(memory(usage(cpu: 36, usedGiB: 6, wiredGiB: 1, compressedGiB: 1)).breakdown, "a tight Breakdown")
        try check(abs(tight.parts.filter { !$0.isRest }.reduce(0) { $0 + $1.value } - 6) < 1e-6 && tight.parts.allSatisfy { $0.value >= 0 },
                  "scaled to what is used: \(tight.parts.map(\.value))")
        try check(memory(usage(cpu: 36, usedGiB: 14.8)).pressure == .normal && LookMemoryModel.word(.normal) == "Normal", "the pressure word")
        var unread = usage(cpu: 36, usedGiB: 14.8)
        unread.memoryUsedBytes = nil
        try check(memory(unread).usage.figureText == "Unavailable", "an unreadable reading says so, never 0 GB")
    }

    private static func memoryAreasAreInProportion() throws {
        let areas = memory(usage(cpu: 36, usedGiB: 14.8)).areas
        try check(areas.wide.map(\.name) == ["Code", "Chrome"] && areas.row.map(\.name) == ["Discord", "WindowServer", "Other"],
                  "the two largest wide, then the third, the fourth and Other: \(areas.wide.map(\.name)) \(areas.row.map(\.name))")
        let other = try unwrap(areas.row.last, "Other")
        try check(abs(other.bytes - 1.0 * gibibyte) < 1e3, "Other is every other row's memory: \(other.bytes / gibibyte)")
        // Areas are drawn as their share of the whole (AC-M4): two areas' sizes are in the ratio of their figures.
        try check(abs(areas.wide[0].bytes / areas.wide[1].bytes - 6.1 / 2.7) < 1e-6 && abs(areas.total - (6.1 + 2.7 + 1.1 + 0.9 + 1.0) * gibibyte) < 1e3,
                  "in proportion to their figures")
        try check(areas.wide.map(\.slot) == [0, 1] && areas.row.map(\.slot) == [2, 3, nil], "fills area-1 to area-4, `well` for Other")
    }

    private static func memoryRowsBarIsAShareOfTheRAM() throws {
        let model = memory(usage(cpu: 36, usedGiB: 14.8))
        let code = try unwrap(model.rows.first, "Code first")
        try check(code.name == "Code" && abs((code.share ?? 0) - 6.1 / 24) < 1e-6, "the bar is the app's memory ÷ total RAM")
        try check(LookTableColumns(main: "Memory", last: nil).last == nil, "Process and Memory only: no Compressed column (DS79)")
    }

    // MARK: CPU

    private static func cpuBreakdownIsOneReadAndNeverNegative() throws {
        let model = LookCPUModel(usage: usage(cpu: 36, usedGiB: 14.8), listCPU: 36, history: LookHistory(MachineRecord()), range: .quarter,
                                 ranked: ranked(by: .cpu), sessions: [], series: [:])
        let breakdown = try unwrap(model.breakdown, "a Breakdown")
        try check(abs(breakdown.parts.reduce(0) { $0 + $1.value } - 100) < 1e-6, "the parts and Idle add up to 100% of the Mac")
        try check(breakdown.parts.last.map { $0.name == "Idle" && abs($0.value - 64) < 1e-6 } == true, "Idle = 100 − the list read's CPU")
        // AC-C2: the Mac's total fell below what the apps read between two reads; the parts shrink, none goes negative.
        let spike = try unwrap(LookCPUModel.breakdown(model.rows, listCPU: 20), "a Breakdown in a spike")
        try check(spike.parts.allSatisfy { $0.value >= 0 } && abs(spike.parts.reduce(0) { $0 + $1.value } - 100) < 1e-6,
                  "no part negative when the total falls below the apps' sum: \(spike.parts.map(\.value))")
        try check(LookCPUModel.breakdown(model.rows, listCPU: nil) == nil, "no list read: a grey ring, never a guess")
    }

    private static func cpuRowsShareOneScaleAndTopThree() throws {
        let ranked = ranked(by: .cpu)
        let series = Dictionary(uniqueKeysWithValues: ranked.prefix(2).enumerated().map { index, group in (group.id, index == 0 ? [100.0, 456] : [50.0, 192]) })
        let model = LookCPUModel(usage: usage(cpu: 36, usedGiB: 14.8), listCPU: 36, history: LookHistory(MachineRecord()), range: .quarter,
                                 ranked: ranked, sessions: [], series: series)
        guard case .trend(let first) = model.rows[0].last, case .trend(let second) = model.rows[1].last else {
            throw CheckFailure(message: "the CPU page's last column is `Last 5 min`")
        }
        try check(first == [100.0 / 456, 1] && second == [50.0 / 456, 192.0 / 456], "every row on one scale, the highest value any row reached")
        guard case .trend(let none) = model.rows[2].last else { throw CheckFailure(message: "a row without a record") }
        try check(none.isEmpty, "a row with nothing recorded draws no line, never a flat zero")
        try check(model.top.map(\.name) == ["Code", "Chrome", "Discord"], "Top by CPU: the table's first three: \(model.top.map(\.name))")
        try check(model.rows.allSatisfy { ($0.share ?? 0) <= 1 } && abs((model.rows[0].share ?? 0) - 456.0 / 12 / 100) < 1e-6,
                  "a row's bar is its share of the Mac, never above it")
    }

    private static func theSidebarSaysMemoryWithTheNewLook() throws {
        let state = AppState()
        try check(state.title(of: .memory) == "Memory", "with the new Memory page, the sidebar says `Memory` ([I 3])")
    }

    private static func everyCPURowRecordsItsLastFiveMinutes() throws {
        let claude = process(30, "claude", path: nil, cpu: 50, memoryGiB: 0.5)
        let snapshot = FfiProcessSnapshot(processes: rows + [claude], sampledAt: 1_763_000_000, cpuMeasured: true,
                                          systemUsage: usage(cpu: 36, usedGiB: 14.8))
        let state = AppState()
        state.apply(snapshot)
        let keys = Set(state.history.appCPU.keys)
        try check(keys.contains("agent:30:30") && keys.contains("name:WindowServer"),
                  "an agent session's row and a folded background row have a series: \(keys.sorted())")
    }

    // MARK: Room for text (the reviewer's 1180 × 760 renders)

    private static let body = NSFont.systemFont(ofSize: TypeScale.size(.body))
    private static let bodySemibold = NSFont.systemFont(ofSize: TypeScale.size(.body), weight: .semibold)
    private static let micro = NSFont.systemFont(ofSize: TypeScale.size(.micro))

    private static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// A tile of the areas' row is never narrower than its name and figure need inside its padding; in proportion otherwise; when the
    /// floors do not fit, the smallest app joins `Other` (the mock: four apps, then Other).
    private static func areasNeverCutTheirNameOrFigure() throws {
        let row = { (id: String, gib: Double) in
            LookTableRow(id: id, name: id, processes: 1, icon: .none, category: .apps, figure: ResourceFormat.bytes(gib * gibibyte), share: nil,
                         last: .text(nil), value: gib * gibibyte, lastValue: nil)
        }
        let areas = LookMemoryAreas([row("Visual Studio Code", 6.1), row("Google Chrome", 2.7), row("Claude Code", 1.9), row("Discord", 1.1),
                                     row("WindowServer", 0.94), row("Telegram", 0.6), row("Codex", 0.49), row("Notion", 0.23)])
        let padding = 2 * Theme.Space.s3
        try check(LookMemoryAreas.tileFloor >= Double(width("Discord", bodySemibold) + padding)
                  && LookMemoryAreas.tileFloor >= Double(width("1,1 GB", body) + padding), "the floor holds a short name and its figure")
        let gap = Double(Theme.Space.s1)
        // The row's widths at 1024, 1180 and 1440 (the scenes' inner card widths), and wider.
        for total in [237.0, 266, 294, 380] {
            let tiles = areas.fittedRow(width: total, gap: gap)
            try check(tiles.map(\.area.name) == ["Claude Code", "Discord", "Other"], "\(total) pt: the third, the fourth and Other")
            try check(tiles.allSatisfy { $0.width >= LookMemoryAreas.tileFloor - 1e-9 }, "\(total) pt: no tile under the floor: \(tiles.map(\.width))")
            try check(abs(tiles.reduce(0) { $0 + $1.width } + gap * 2 - total) < 1e-6, "\(total) pt: the tiles fill the row")
            let free = tiles.filter { $0.width > LookMemoryAreas.tileFloor + 1e-9 }
            if free.count == 2 {
                try check(abs(free[0].width / free[1].width - free[0].area.bytes / free[1].area.bytes) < 1e-6, "\(total) pt: in proportion otherwise")
            }
        }
        let narrow = areas.fittedRow(width: 150, gap: gap)
        try check(narrow.map(\.area.name) == ["Claude Code", "Other"], "too narrow for three: Discord joins Other: \(narrow.map(\.area.name))")
        try check(abs((narrow.last?.area.bytes ?? 0) - (areas.row[1].bytes + areas.row[2].bytes)) < 1, "Other takes Discord's memory")
    }

    /// `Top by CPU` at 1180 × 760 and 1440 × 850: the card's inner width leaves `Visual Studio Code` its whole name (the renders had
    /// `Visual Studi…` in a card with room).
    private static func topByCPUGivesTheNameItsRoom() throws {
        for inner in [254.0, 337] {
            try check(LookTopRow.nameRoom(in: inner) >= width("Visual Studio Code", body), "\(inner) pt: the name fits: \(LookTopRow.nameRoom(in: inner))")
        }
        try check(LookTopRow.figureWidth >= width("100,0%", body), "the figure column holds 100,0%")
        try check(LookTopRow.nameRoom(in: 204) >= LookTopRow.nameMinimum, "at 1024 × 640 the name keeps its minimum; the bar gives first")
    }

    /// Active Agents: the name and its `6 sessions · 0 working` line fit the mock's row height. The name takes the rest of the row beside
    /// the bar and the figure, so no width is checked.
    private static func agentRowsFitTheirLines() throws {
        let lines = NSLayoutManager()
        let height = lines.defaultLineHeight(for: body) + lines.defaultLineHeight(for: micro)
        try check(height <= Theme.LookSize.agentRow, "two lines fit the mock's row height: \(height) of \(Theme.LookSize.agentRow)")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }
}
