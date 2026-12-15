import Foundation
import TinyEngine

/// The widget board's step 1 (spec 2026-12-13-widget-board): the switch is off in a release (AC1), the geometry is the decided one
/// (AC4, D9, D10), and SYSTEM's tiles show only figures the readings produce, a state otherwise (D17, D18).
@MainActor enum BoardTests {
    static func run() throws {
        try theSwitchIsOffInARelease()
        try tilesAreOneHeightAndFourWidths()
        try aStripHugsItsTiles()
        try systemShowsTheReadings()
        try systemShowsAStateBeforeAReading()
        try aTileSaysWhatItShows()
        try aSheetRisesWithinTheMotionDistance()
        print("PASS: 7 board checks (switch off in a release, 100 pt tiles in four widths, hugging strips, SYSTEM's figures, states not zeros, spoken, sheet motion)")
    }

    /// AC1: the checks compile without TINY_SNAPSHOTS, as `--distribution` does, so this binary is the release path.
    private static func theSwitchIsOffInARelease() throws {
        defer { WidgetBoardSwitch.override = nil }
        WidgetBoardSwitch.override = nil
        try check(!WidgetBoardSwitch.isOn, "a release keeps the sidebar window")
        WidgetBoardSwitch.override = true
        try check(WidgetBoardSwitch.isOn, "a check can turn the board on")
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
        try check(BoardLayout.tileHeight == 100, "a tile is 100 pt tall")
        try check(BoardLayout.Width.allCases.map(\.points) == [100, 210, 320, 430], "four width classes: \(BoardLayout.Width.allCases.map(\.points))")
        try check(BoardLayout.Width.two.points == 2 * BoardLayout.Width.one.points + BoardLayout.gap, "a 2x tile spans one gap")
        let system = BoardSystem(usage: usage(), capacity: disk(free: 69_500_000_000), sampling: false, awaitsDisk: false)
        try check(system.tiles.map(\.width) == [.one, .one, .two, .four], "SYSTEM: CPU 1x, Memory 1x, Pressure 2x, Startup disk 4x")
    }

    /// D10: a strip's width is its tiles, the gaps between them and its padding; its radius is the tile's plus that padding.
    private static func aStripHugsItsTiles() throws {
        let tiles: CGFloat = 100 + 100 + 210 + 430, gaps: CGFloat = 3 * 10, padding: CGFloat = 2 * 10
        try check(BoardLayout.stripWidth([.one, .one, .two, .four]) == tiles + gaps + padding, "SYSTEM's strip is 890 pt")
        try check(BoardLayout.stripWidth([.three]) == 340, "a lone 3x tile and its padding")
        try check(BoardLayout.stripHeight == 120, "one tile tall and its padding")
        try check(Theme.Look.Board.stripRadius == Theme.Look.Board.tileRadius + BoardLayout.stripPadding, "strip radius = tile + padding")
        try check(BoardLayout.stripWidth([.one, .one, .two, .four]) + 2 * BoardLayout.stripGap <= WindowLayout.previous.minimumWidth,
                  "SYSTEM fits the window's minimum width")
    }

    private static func systemShowsTheReadings() throws {
        let system = BoardSystem(usage: usage(), capacity: disk(free: 69_500_000_000), sampling: false, awaitsDisk: false)
        try check(system.cpu.figure == ResourceFormat.percent(36) && system.cpu.caption == LookOverviewModel.coresLine(percent: 36, cores: 12),
                  "CPU: the percent and the busy cores: \(system.cpu)")
        try check(system.cpu.glyph == .ring(.cpu, level: 0.36), "CPU's ring shows the same level")
        try check(system.memory.figure == ResourceFormat.percent(14.8 / 24 * 100), "Memory leads with the used share: \(system.memory)")
        try check(system.memory.caption == "\(ResourceFormat.decimal(14.8, digits: 1)) of 24 GB", "then used of total: \(system.memory.caption ?? "nil")")
        try check(system.pressure.figure == "Normal" && system.pressure.caption == "No swap in use", "Pressure's word and swap: \(system.pressure)")
        let gb = { (value: Double) in ResourceFormat.decimal(value, digits: 1) + " GB" }
        try check(system.disk.figure == "\(gb(69.5)) free", "free space leads: \(system.disk)")
        try check(system.disk.caption == "of \(gb(494.4))", "of the whole disk, rounded as the free figure (rule 6)")
        try check(BoardSystem.size(400_000_000) == "400 MB" && BoardSystem.size(2_345_000_000_000) == ResourceFormat.decimal(2.3, digits: 1) + " TB",
                  "MB under 1 GB, one decimal in TB")
        try check(system.disk.graphic == .dots(used: 86), "one dot per hundredth of the disk, from the same reading: \(String(describing: system.disk.graphic))")
        try check(BoardLayout.usedDots(used: 1, total: 494_384_795_648) == 1 && BoardLayout.usedDots(used: 0, total: 10) == 0,
                  "any space used shows a dot; none shows none")
    }

    /// D17: no reading yet is a state, never a zero; a reading that failed says Unavailable.
    private static func systemShowsAStateBeforeAReading() throws {
        let first = BoardSystem(usage: nil, capacity: nil, sampling: true, awaitsDisk: true)
        try check(first.tiles.allSatisfy { $0.state == .warming && $0.figure == nil }, "before the first sample every tile is collecting")
        try check(first.cpu.captionText == LookRegionStatus.collecting, "in the app's words")
        try check(first.cpu.glyph == .ring(.cpu, level: nil), "and a ring with no level, not an empty one")
        var warming = usage()
        warming.cpuWarmingUp = true
        try check(BoardSystem(usage: warming, capacity: nil, sampling: false, awaitsDisk: true).cpu.state == .warming,
                  "CPU waits for its second sample")
        let failed = BoardSystem(usage: nil, capacity: nil, sampling: false, awaitsDisk: false)
        try check(failed.tiles.allSatisfy { $0.state == .unavailable && $0.captionText == LookRegionStatus.unavailable }, "a failed read says Unavailable")
        var unread = usage()
        unread.memoryUsedBytes = nil
        unread.memoryPressure = nil
        let partial = BoardSystem(usage: unread, capacity: disk(free: 0), sampling: false, awaitsDisk: false)
        try check(partial.memory.state == .unavailable && partial.pressure.state == .unavailable, "an unread part is Unavailable, not 0%")
        try check(partial.disk.figure == "0 MB free" && partial.disk.graphic == .dots(used: 100), "a full disk is a real 0")
    }

    private static func aTileSaysWhatItShows() throws {
        let system = BoardSystem(usage: usage(), capacity: disk(free: 69_500_000_000), sampling: false, awaitsDisk: false)
        try check(system.disk.spoken == "Startup disk, \(system.disk.figure ?? ""), \(system.disk.caption ?? "")", "label, value, caption: \(system.disk.spoken)")
        let failed = BoardTileContent(id: "b", label: "Browsers", glyph: .symbol("globe"), width: .one, state: .failed("4"))
        try check(failed.dimmed && failed.captionText == BoardTileContent.scanFailed && failed.spoken == "Browsers, last 4, Scan failed",
                  "a failed scan keeps its last figure, dimmed: \(failed.spoken)")
        let never = BoardTileContent(id: "d", label: "Duplicates", glyph: .symbol("doc.on.doc"), width: .one, state: .neverScanned)
        try check(never.figure == nil && never.spoken == "Duplicates, Scan", "never scanned offers Scan: \(never.spoken)")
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
