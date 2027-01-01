import Foundation
import TinyEngine

/// The widget board's step 3 (spec 2026-12-13-widget-board, AC8): CPU and Memory open popovers; a row's
/// Quit asks through the window's own confirmation (`AppQuitControl`, D27); Memory's three parts add up to the used figure (D53); the CPU
/// caption's peak, the load and the top five apps. Fakes only: the quit never signals an app and the resolver never reads running apps.
@MainActor enum BoardPopoverTests {
    static func run() async throws {
        try systemTilesOpenTheirPopovers()
        try memorysThreePartsAddUp()
        try cpuSaysItsPeakAndLoad()
        try theTopFiveAreAppsAndSessions()
        try await quitAsksThroughTheConfirmation()
        print("PASS: 5 board popover checks (CPU and Memory open popovers; Memory's three parts add up; CPU's peak, load and chip; the top five apps; Quit asks through the window's confirmation)")
    }

    private static let gibibyte = Double(1 << 30)

    private static func usage(cpu: Float? = 36, split: Bool = true, swapGiB: Double = 0, brand: String? = " Apple M4 Pro ",
                              load: FfiLoadAverage? = FfiLoadAverage(one: 3.24, five: 2.8, fifteen: 2.5)) -> FfiSystemUsage {
        let used = UInt64(14.8 * gibibyte), apps = UInt64(10.3 * gibibyte), compressed = UInt64(1.9 * gibibyte)
        return FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: cpu == nil, memoryUsedBytes: used, memoryTotalBytes: 24 << 30,
                              memoryAppsBytes: split ? apps : nil, memoryWiredBytes: split ? used - apps - compressed : nil,
                              memoryCompressedBytes: split ? compressed : nil, cpuCores: [], cpuBrand: brand, logicalCores: 12, loadAverage: load,
                              swapUsedBytes: UInt64(swapGiB * gibibyte), swapTotalBytes: swapGiB > 0 ? UInt64(8 * gibibyte) : 0,
                              memoryPressure: .normal, network: nil, networkWarmingUp: true)
    }

    /// D27, D31: CPU opens CPU's popover, Memory Memory's; the disk opens its sheet.
    private static func systemTilesOpenTheirPopovers() throws {
        let system = BoardSystem(usage: usage(), capacity: nil, sampling: false, awaitsDisk: true)
        try check(system.tiles.map(\.target) == [.popover(.cpu), .popover(.memory)] && system.disk.target == .diskSheet,
                  "CPU, Memory, the disk sheet: \(system.tiles.map(\.target))")
        try check(BoardPopoverKind.cpu.page == .cpu && BoardPopoverKind.memory.page == .memory, "Show all processes opens the page that lists them")
    }

    /// D53, AC8: apps, compressed and macOS (the wired memory), in that order, add up to the used figure; no split, no bar.
    private static func memorysThreePartsAddUp() throws {
        let reading = usage(swapGiB: 1.2)
        let memory = BoardMemoryPopover(usage: reading, sampling: false, rows: [], waiting: nil)
        try check(memory.parts.map(\.category) == [.apps, .compressed, .macOS], "three parts in the bar's order: \(memory.parts.map(\.category))")
        try check(memory.partsTotal == reading.memoryUsedBytes, "the parts add up to the used figure: \(memory.partsTotal)")
        try check(memory.parts[2].bytes == reading.memoryWiredBytes, "macOS is the wired memory")
        try check(memory.parts.map(\.title) == ["Apps", "Compressed", "macOS"], "the legend's words")
        try check(memory.tile.figure == "\(ResourceFormat.decimal(14.8, digits: 1)) GB" && memory.caption == "\(memory.tile.caption ?? "") · \(OverviewRAM.text(UInt64(1.2 * gibibyte))) swap",
                  "the figure, then its share of the whole and the swap: \(memory.caption ?? "nil")")
        try check(memory.pressure == "Pressure: Normal", "the pressure word beside the title")
        let noSwap = BoardMemoryPopover(usage: usage(), sampling: false, rows: [], waiting: nil)
        try check(noSwap.caption?.hasSuffix(" · no swap in use") == true, "no swap says so: \(noSwap.caption ?? "nil")")
        let unsplit = BoardMemoryPopover(usage: usage(split: false), sampling: false, rows: [], waiting: nil)
        try check(unsplit.parts.isEmpty && unsplit.spokenParts.isEmpty, "no split from macOS, no bar")
        let unread = BoardMemoryPopover(usage: nil, sampling: true, rows: [], waiting: LookRegionStatus.collecting)
        try check(unread.tile.figure == nil && unread.caption == nil && unread.parts.isEmpty, "before the first sample: no figure, no caption")
    }

    /// D27: `4.3 of 12 cores · peak 82% in the last hour`, the load to one decimal, the chip's name trimmed, the line's two ends.
    private static func cpuSaysItsPeakAndLoad() throws {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let samples = (0...360).map { step in (at: now.addingTimeInterval(Double(step - 360) * 10), value: step == 120 ? 82.4 : 30.0) }
        let line = LookLine(runs: [samples], span: 3600, newest: now, ceiling: 100)
        let cpu = BoardCPUPopover(usage: usage(), sampling: false, line: line, span: 3600, rows: [], waiting: nil)
        try check(cpu.tile.figure == "36%", "the figure is the tile's")
        try check(cpu.caption == "\(cpu.tile.caption ?? "") · peak \(ResourceFormat.percent(82.4)) in the last hour", "the peak joins the caption: \(cpu.caption ?? "nil")")
        try check(cpu.load == "Load " + [3.24, 2.8, 2.5].map { ResourceFormat.decimal($0, digits: 1) }.joined(separator: " / "),
                  "the 1, 5 and 15 minute load: \(cpu.load ?? "nil")")
        try check(cpu.chip == "Apple M4 Pro", "the chip's name, trimmed")
        try check(cpu.axis == ["60 min ago", "Now"], "the line's two ends: \(cpu.axis)")
        try check(BoardCPUPopover.within(12 * 60) == "in the last 12 min", "a younger record says its minutes")
        let warming = BoardCPUPopover(usage: usage(cpu: nil, brand: nil, load: nil), sampling: true, line: .empty, span: 0, rows: [],
                                      waiting: LookRegionStatus.collecting)
        try check(warming.tile.figure == nil && warming.tile.captionText == LookRegionStatus.collecting && warming.caption == nil,
                  "warming up: the tile's words, no caption")
        try check(warming.chip == nil && warming.load == nil && warming.axis.isEmpty, "nothing read, nothing written")
        try check(warming.chartNote == LookRegionStatus.collecting && cpu.chartNote == nil, "the empty chart collects; a line has no words")
        let failed = BoardCPUPopover(usage: nil, sampling: false, line: .empty, span: 0, rows: [], waiting: nil)
        try check(failed.chartNote == LookRegionStatus.unavailable, "readings that failed say Unavailable, as the tile does (D38): \(failed.chartNote ?? "nil")")
    }

    private static func row(_ id: String, _ category: StatsCategory, figure: String? = "1.0%") -> LookTableRow {
        LookTableRow(id: id, name: id, processes: 1, icon: .none, category: category, figure: figure, share: nil, last: .text(nil), value: 1)
    }

    /// D27: the first five of the page's rows that are apps or agent sessions; a session has no Quit; an unread figure reads `—`.
    private static func theTopFiveAreAppsAndSessions() throws {
        let rows = [row("WindowServer", .macOS), row("Xcode", .apps), row("session", .agents), row("node", .tools), row("Safari", .apps, figure: nil),
                    row("Mail", .apps), row("Music", .apps), row("Notes", .apps)]
        let top = BoardPopoverRow.top(rows, sessions: ["session"])
        try check(top.map(\.id) == ["Xcode", "session", "Safari", "Mail", "Music"], "apps and sessions only, five: \(top.map(\.id))")
        try check(top.map(\.quits) == [true, false, true, true, true], "a session shows no Quit")
        let own = LookTableRow(id: "own", name: "TinySift", processes: 1, icon: .item(.app(bundlePath: "/Applications/TinySift.app")), category: .apps,
                               figure: "1.0%", share: nil, last: .text(nil), value: 1)
        try check(BoardPopoverRow.top([own], sessions: [], own: "/Applications/TinySift.app").map(\.quits) == [false]
            && BoardPopoverRow.top([own], sessions: [], own: "/Applications/Other.app").map(\.quits) == [true], "TinySift offers no Quit of itself")
        try check(top[2].figure == BoardPopoverRow.unread, "an unread figure is a dash, never zero")
    }

    /// AC8: a row's Quit opens the app's own confirmation through `ActionState`; Cancel sends nothing; a row whose app left does nothing.
    private static func quitAsksThroughTheConfirmation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        var asked: [AppQuitTarget] = []
        let actions = ActionState(terminate: Recorder(result: .exited).terminate, quitApp: { asked.append($0); return .exited },
                                  marker: InFlightMarker(directory: directory))
        let target = AppQuitTarget(name: "Discord", bundlePath: "/Applications/Discord.app", pid: 100, launchDate: Date(timeIntervalSince1970: 1))
        let groups = [AppGroup(id: "discord", name: "Discord", bundlePath: "/Applications/Discord.app", members: [])]
        let task = Task { await BoardPopoverQuit.quit("discord", groups: groups, actions: actions, resolve: { _ in .ready(target) }) }
        var turns = 0
        while actions.pending == nil, turns < 1_000 {
            await Task.yield()
            turns += 1
        }
        let expected = ActionCopy.request(app: target)
        guard let pending = actions.pending else { throw CheckFailure(message: "Quit opened no question") }
        try check(pending.title == expected.title && pending.confirmLabel == expected.confirmLabel && pending.target == .app(target)
                  && pending.asker == .window, "the window's own Quit question: \(pending.title)")
        actions.cancel()
        let result = await task.value
        try check(result == .declined && asked.isEmpty, "Cancel sends nothing")
        let gone = await BoardPopoverQuit.quit("left", groups: groups, actions: actions, resolve: { _ in .ready(target) })
        try check(gone == nil && actions.pending == nil && asked.isEmpty, "an app that left is not asked about")
    }
}
