import Foundation
import TinyEngine

/// The Disk tile's coloured bar (spec 2026-12-13-widget-board, D323): the live reading split as the last measurement found it, the names
/// of the largest parts, the week's change, and the same colours in the Disk sheet.
@MainActor enum BoardDiskBarTests {
    static func run() throws {
        try theBarSplitsTheLiveReading()
        try beforeAMeasurementItIsOnePiece()
        try theWeeksChangeNeedsADayAndAGigabyte()
        try theSplitSaysItsAge()
        try theTileTakesItInPlaceOfTheDots()
        try theSheetTakesTheSameColours()
        print("PASS: 6 disk bar checks (the split's age, the live reading split by the measurement, one piece before it, the week's change, in place of the dots, the sheet's colours)")
    }

    private static let now = Date(timeIntervalSince1970: 1_797_000_000)
    private static let day: TimeInterval = 86_400

    private static func capacity(freeGB: Double) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_400_000_000, availableBytes: UInt64(freeGB * 1e9))
    }

    private static func bar(freeGB: Double = 41.2, report: FfiDiskBreakdown? = DiskBreakdownTests.report(), record: DiskRecord = DiskRecord()) -> BoardDiskBar {
        BoardDiskBar(capacity: capacity(freeGB: freeGB), report: report, record: record, now: now)
    }

    private static func theBarSplitsTheLiveReading() throws {
        let report = DiskBreakdownTests.report()
        for free in [0, 41.2, 300] {
            let bar = bar(freeGB: free)
            let left = bar.parts.first { $0.fill == .free }?.share ?? 0
            try check(abs(bar.parts.reduce(0) { $0 + $1.share } - 1) < 1e-9 && abs(left - free / 494.4) < 1e-9,
                      "the parts fill the bar and free is the figure's, however old the measurement: \(bar.parts)")
        }
        let parts = bar().parts
        func share(_ group: FfiDiskGroup) -> Double { parts.first { $0.fill == .group(group) }?.share ?? 0 }
        try check(share(.documents) > 0 && abs(share(.developer) / share(.documents) - 96.3 / 71.2) < 1e-6, "split as measured: \(parts)")
        try check(parts.dropLast().last?.fill == .hatched && parts.last?.fill == .free, "Not measured, then free, close it")
        let sizes = report.groups.map { (LookDiskGroups.name($0.group), $0.bytes) } + [(BoardDiskSheet.notMeasured, report.notMeasuredBytes)]
        let names = bar().legend.map(\.name)
        try check(Set(names) == Set(sizes.sorted { $0.1 > $1.1 }.prefix(4).map(\.0)) && names.contains(BoardDiskSheet.notMeasured),
                  "the four largest are named, Not measured among them: \(names)")
        try check(names == parts.map(\.name).filter(names.contains), "in the bar's order")
    }

    private static func beforeAMeasurementItIsOnePiece() throws {
        let bar = bar(report: nil)
        try check(bar.parts.map(\.name) == ["Used", BoardDiskSheet.freeName] && bar.legend.isEmpty, "used, then free, with no names: \(bar)")
        try check(bar.spoken.isEmpty, "and nothing more to say")
        var empty = DiskBreakdownTests.report()
        empty.groups = []
        try check(self.bar(report: empty).legend.map(\.name) == [BoardDiskSheet.notMeasured], "a measurement that read nothing names only the gap")
        empty.notMeasuredBytes = 0
        try check(self.bar(report: empty).parts.map(\.name) == bar.parts.map(\.name), "and one with no bytes at all is one piece again")
    }

    /// D353: the figure is read now and the split is not, so the split says when it was measured, gray from a day on.
    private static func theSplitSaysItsAge() throws {
        func bar(_ ago: TimeInterval, report: FfiDiskBreakdown? = DiskBreakdownTests.report()) -> BoardDiskBar {
            BoardDiskBar(capacity: capacity(freeGB: 41.2), report: report, measuredAt: now.addingTimeInterval(-ago), record: DiskRecord(), now: now)
        }
        try check(bar(3 * 3600).age == "3 hours ago" && !bar(3 * 3600).old, "today's measurement: \(bar(3 * 3600))")
        var two = bar(2 * day + 60)
        try check(two.age == "2 days ago" && two.old && two.spoken.last == "measured 2 days ago", "an old one is gray and said: \(two.spoken)")
        two.measuring = "Measuring…"
        try check(!two.spoken.contains("measured 2 days ago"), "a running measurement speaks for itself")
        try check(bar(2 * day, report: nil).age == nil && !bar(2 * day, report: nil).old, "no split, no age")
    }

    private static func record(_ samples: [(daysAgo: Double, freeGB: Double)]) -> DiskRecord {
        DiskRecord(normalizing: samples.map { DiskSample(at: now.addingTimeInterval(-$0.daysAgo * day), free: UInt64($0.freeGB * 1e9), total: 494_400_000_000) })
    }

    private static func theWeeksChangeNeedsADayAndAGigabyte() throws {
        func change(_ samples: [(Double, Double)], freeGB: Double = 41.2) -> String? { bar(freeGB: freeGB, record: record(samples)).change }
        let size = BoardSystem.size
        try check(change([(6.9, 59.8), (1, 45)]) == "\(size(18_600_000_000)) used this week", "from the oldest sample of the week: \(change([(6.9, 59.8), (1, 45)]) ?? "nil")")
        try check(change([(6.9, 59.8)], freeGB: 80) == "\(size(20_200_000_000)) freed this week", "a clean shows in it at once, on the tile's own figure")
        try check(change([(3, 50)]) == "\(size(8_800_000_000)) used in 3 days" && change([(1, 50)]) == "\(size(8_800_000_000)) used in a day", "a shorter record says how long")
        try check(change([(0.5, 80)]) == nil && change([(6.9, 41.9)]) == nil && change([]) == nil, "nothing under a day or a gigabyte")
        try check(change([(-3, 90)]) == nil, "a sample dated ahead (the clock was set back) is no span")
        try check(change([(30, 90)]) == nil, "a sample from before the week, with the app closed since, is no week")
    }

    private static func theTileTakesItInPlaceOfTheDots() throws {
        func disk(_ bar: BoardDiskBar?, measuring: BoardRun? = nil) -> BoardTileContent {
            BoardSystem(usage: nil, capacity: capacity(freeGB: 41.2), sampling: false, awaitsDisk: false, measuring: measuring, diskBar: bar).disk
        }
        let tile = disk(bar(record: record([(6.9, 59.8)]))), plain = disk(nil)
        try check(tile.diskBar != nil && tile.graphic == nil && plain.graphic != nil && plain.diskBar == nil, "the bar or the dots, never both")
        try check(tile.figure == plain.figure && tile.caption == plain.caption && tile.low == plain.low, "the same reading")
        try check(tile.spoken.contains("\(BoardSystem.size(18_600_000_000)) more used this week") && tile.spoken.contains("mostly System Data") && tile.spoken.contains(", \(BoardDiskSheet.notMeasured)"), "VoiceOver says the change and the largest: \(tile.spoken)")
        let run = BoardRun.measuring(nil, share: nil), measuring = disk(bar(), measuring: run)
        try check(measuring.diskBar?.measuring == run.caption && measuring.caption == plain.caption && measuring.progress == nil,
                  "a measurement says so in the names' place: \(measuring)")
        try check(BoardSystem(usage: nil, capacity: nil, sampling: true, awaitsDisk: true, diskBar: bar()).disk.diskBar == nil, "no reading, no bar")
    }

    private static func theSheetTakesTheSameColours() throws {
        var inputs = BoardDiskSheet.Inputs(diskName: "Macintosh HD", report: DiskBreakdownTests.report(), measuredAt: now, now: now)
        inputs.coloured = true
        let sheet = BoardDiskSheet(inputs: inputs)
        try check(sheet.parts.filter { $0.fill != .free }.map(\.fill) == bar().parts.filter { $0.fill != .free }.map(\.fill), "the tile's parts, in its order: \(sheet.parts)")
        guard case .rows(let rows) = sheet.body else { throw CheckFailure(message: "rows expected") }
        try check(rows.allSatisfy { row in sheet.parts.first { $0.name == row.part }?.fill == row.fill }, "a row's swatch is its part's colour")
    }
}
