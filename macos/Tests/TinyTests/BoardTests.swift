import Foundation
import TinyEngine

/// The widget board's step 1 (spec 2026-12-13-widget-board): the geometry is the decided one
/// (AC4, D9, D10), and SYSTEM's tiles show only figures the readings produce, a state otherwise (D17, D18).
@MainActor enum BoardTests {
    static func run() throws {
        try tilesAreOneHeightAndFourWidths()
        try aStripHugsItsTiles()
        try systemShowsTheReadings()
        try systemShowsAStateBeforeAReading()
        try aTileSaysWhatItShows()
        try aSheetRisesWithinTheMotionDistance()
        try aCoveredWindowsClockRests()
        print("PASS: 7 board checks (100 pt tiles in four widths, hugging strips, SYSTEM's figures, states not zeros, spoken, sheet motion, a covered window's clock)")
    }

    /// A running clean redraws the board four times a second, but not in a window nobody can see.
    private static func aCoveredWindowsClockRests() throws {
        try check(WindowClock.step(0.25, visible: true) == 0.25, "on screen the clock keeps its pace")
        try check(WindowClock.step(0.25, visible: false) == WindowClock.hidden && WindowClock.hidden >= 3_600, "covered, it all but stops")
    }

    /// D74: a sheet's card rises into place no further than DESIGN.md's largest translate, and not at all under reduced motion; a
    /// new focus in the Review sheet keeps the sheet (no exit and entry), while another sheet replaces it.
    private static func aSheetRisesWithinTheMotionDistance() throws {
        let rise = BoardLayout.sheetRise(reduceMotion: false)
        try check(rise > 0 && rise <= Theme.Motion.distance, "a sheet rises at most `distance`: \(rise)")
        try check(BoardLayout.sheetRise(reduceMotion: true) == 0, "reduced motion: the sheet only fades")
        try check(BoardSheet.review(.top).kind == BoardSheet.review(.group("xcode")).kind, "a new focus keeps the Review sheet")
        try check(BoardSheet.disk.kind != BoardSheet.review(.top).kind, "the Review sheet replaces the disk sheet")
    }

    /// AC4, D9: every tile is 100 pt tall and 100, 210, 320 or 430 pt wide, each class n units and the n − 1 gaps between them.
    private static func tilesAreOneHeightAndFourWidths() throws {
        let classes: [BoardLayout.Width] = [.one, .two, .three, .four]
        try check(BoardLayout.tileHeight == 100, "a tile is 100 pt tall")
        try check(classes.map(\.points) == [100, 210, 320, 430], "the width classes: \(classes.map(\.points))")
        try check(BoardLayout.Width.two.points == 2 * BoardLayout.Width.one.points + BoardLayout.gap, "a 2x tile spans one gap")
        let system = BoardSystem(usage: usage(), capacity: disk(free: 69_500_000_000), sampling: false, awaitsDisk: false)
        try check(system.tiles.map(\.width) == [.one, .one] && system.disk.width == .three, "SYSTEM: CPU 1x, Memory 1x; STORAGE: Disk 3x (D258)")
        try check(system.tiles.map(\.label) == ["CPU", "Memory"], "two tiles, and no Pressure: \(system.tiles.map(\.label))")
    }

    /// D10: a strip's width is its tiles, the gaps between them and its padding; its radius is the tile's plus that padding.
    private static func aStripHugsItsTiles() throws {
        let tiles: CGFloat = 210 + 210 + 430, gaps: CGFloat = 2 * 10, padding: CGFloat = 2 * 10
        try check(BoardLayout.stripWidth([.two, .two, .four]) == tiles + gaps + padding, "a 2x, a 2x and a 4x tile make 890 pt")
        try check(BoardLayout.stripWidth([.three]) == 340, "a lone 3x tile and its padding")
        try check(BoardLayout.stripHeight == 120, "one tile tall and its padding")
        try check(Theme.Look.Board.stripRadius == Theme.Look.Board.tileRadius + BoardLayout.stripPadding, "strip radius = tile + padding")
    }

    private static func systemShowsTheReadings() throws {
        let system = BoardSystem(usage: usage(), capacity: disk(free: 69_500_000_000), sampling: false, awaitsDisk: false)
        try check(system.cpu.figure == ResourceFormat.percent(36) && system.cpu.caption == LookOverviewModel.coresLine(percent: 36, cores: 12),
                  "CPU: the percent and the busy cores: \(system.cpu)")
        try check(system.cpu.glyph == .ring(.cpu, level: 0.36), "CPU's ring shows the same level")
        try check(system.memory.figure == "\(ResourceFormat.decimal(14.8, digits: 1)) GB", "Memory leads with the amount in use (D253): \(system.memory)")
        try check(system.memory.caption == "\(ResourceFormat.percent(14.8 / 24 * 100)) of 24 GB", "then its share of the whole: \(system.memory.caption ?? "nil")")
        guard case .ring(.memory, let level?) = system.memory.glyph else { return try check(false, "Memory keeps its ring: \(system.memory.glyph)") }
        try check(abs(level - 14.8 / 24) < 0.001, "at the share the caption says: \(level)")
        let gb = { (value: Double) in ResourceFormat.decimal(value, digits: 1) + " GB" }
        try check(system.disk.figure == "\(gb(69.5)) free", "free space leads: \(system.disk)")
        try check(system.disk.caption == "of \(gb(494.4))", "of the whole disk, rounded as the free figure (rule 6)")
        try check(BoardSystem.size(400_000_000) == "400 MB" && BoardSystem.size(2_345_000_000_000) == ResourceFormat.decimal(2.3, digits: 1) + " TB",
                  "MB under 1 GB, one decimal in TB")
        try check(system.disk.graphic == .dots(used: 43), "one dot per 2% of the disk, from the same reading: \(String(describing: system.disk.graphic))")
        try check(BoardLayout.usedDots(used: 1, total: 494_384_795_648) == 1 && BoardLayout.usedDots(used: 0, total: 10) == 0,
                  "any space used shows a dot; none shows none")
        // D259: the disk warns from the level the menu bar's Disk warns at, with its triangle alone (D366).
        let total = 494_384_795_648.0
        func low(_ used: Double) -> BoardTileContent { BoardSystem.disk(disk(free: UInt64(total * (1 - used))), missing: .warming) }
        try check(system.disk.low && system.disk.lead && !low(0.84).low && low(0.86).low, "low from 85% used, and the board's lead figure")
        try check(!low(0.95).lowFigure, "its figure stays white")
        try check(low(0.95).spoken.hasSuffix(", warning"), "VoiceOver says so: \(low(0.95).spoken)")
    }

    /// D17: no reading yet is a state, never a zero; a reading that failed says Unavailable.
    private static func systemShowsAStateBeforeAReading() throws {
        let first = BoardSystem(usage: nil, capacity: nil, sampling: true, awaitsDisk: true)
        try check((first.tiles + [first.disk]).allSatisfy { $0.state == .warming && $0.figure == nil }, "before the first sample every tile is collecting")
        try check(first.cpu.captionText == LookRegionStatus.collecting, "in the app's words")
        try check(first.cpu.glyph == .ring(.cpu, level: nil), "and a ring with no level, not an empty one")
        var warming = usage()
        warming.cpuWarmingUp = true
        try check(BoardSystem(usage: warming, capacity: nil, sampling: false, awaitsDisk: true).cpu.state == .warming,
                  "CPU waits for its second sample")
        let failed = BoardSystem(usage: nil, capacity: nil, sampling: false, awaitsDisk: false)
        try check((failed.tiles + [failed.disk]).allSatisfy { $0.state == .unavailable && $0.captionText == LookRegionStatus.unavailable }, "a failed read says Unavailable")
        var unread = usage()
        unread.memoryUsedBytes = nil
        let partial = BoardSystem(usage: unread, capacity: disk(free: 0), sampling: false, awaitsDisk: false)
        try check(partial.memory.state == .unavailable, "an unread part is Unavailable, not 0 GB")
        try check(partial.disk.figure == "0 MB free" && partial.disk.graphic == .dots(used: 50), "a full disk is a real 0")
    }

    private static func aTileSaysWhatItShows() throws {
        let system = BoardSystem(usage: usage(), capacity: disk(free: 69_500_000_000), sampling: false, awaitsDisk: false)
        try check(system.disk.spoken == "Disk, \(system.disk.figure ?? ""), \(system.disk.caption ?? ""), warning", "label, value, caption, and that it runs low: \(system.disk.spoken)")
        let failed = BoardTileContent(id: "b", label: "Browsers", glyph: .symbol("globe"), width: .one, state: .failed("4"))
        try check(failed.dimmed && failed.captionText == BoardTileContent.scanFailed && failed.spoken == "Browsers, last 4, Scan failed",
                  "a failed scan keeps its last figure, dimmed: \(failed.spoken)")
        var never = BoardTileContent(id: "d", label: "Duplicates", glyph: .symbol("doc.on.doc"), width: .one, state: .neverScanned)
        never.caption = BoardTools.door(BoardTools.notScannedYet)
        try check(never.figure == nil && never.spoken == "Duplicates, Not scanned yet",
                  "a door says its name and its caption, never Scan (D251): \(never.spoken)")
    }

    private static func usage() -> FfiSystemUsage {
        let gib = Double(1 << 30)
        return FfiSystemUsage(cpuPercent: 36, cpuWarmingUp: false, memoryUsedBytes: UInt64(14.8 * gib), memoryTotalBytes: 24 << 30,
                              memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil,
                              logicalCores: 12, loadAverage: nil, swapUsedBytes: 0, swapTotalBytes: 0, memoryPressure: .normal,
                              network: nil, networkWarmingUp: true)
    }

    private static func disk(free: UInt64) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_384_795_648, availableBytes: free)
    }
}
