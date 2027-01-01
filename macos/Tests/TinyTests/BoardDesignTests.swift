import Foundation
import TinyEngine

/// The board's design round (spec 2026-12-13-widget-board, D297, D299 and D335): the Result sheet's disk bar never claims more than the disk grew by,
/// and a tool sheet's scan shows only what core reported. Every engine is a fake: nothing is scanned or cleaned.
@MainActor enum BoardDesignTests {
    static func run() async throws {
        try theBarNeedsTheDisksSize()
        try theGreenPartIsWhatTheDiskGrewBy()
        try aThinFreedPartStillShows()
        try projectsCountsWhatItFound()
        try largeFilesCountsItemsWithNoTotal()
        try duplicatesHasABarOnlyWhileItReads()
        try browsersCountsTheOneItReads()
        print("PASS: 7 board design checks (no bar without the disk's size, the green part is the smaller of freed and the disk's growth, a thin one still shows and the parts fill the bar; Projects' figure waits for something found, Large Files counts items with no bar, Duplicates' bar shows only while it reads, Browsers counts the one it reads)")
    }

    private static let gb: Int64 = 1_000_000_000

    private static func disk(before: Int64, now: Int64, capacity: Int64?, freed: UInt64) -> BoardResultDisk? {
        BoardResultDisk(space: LookSmartCleanFreeSpace(before: before, now: now, capacity: capacity), freed: freed)
    }

    private static func theBarNeedsTheDisksSize() throws {
        try check(disk(before: 40 * gb, now: 50 * gb, capacity: nil, freed: UInt64(10 * gb)) == nil, "no size, no bar")
        try check(disk(before: 40 * gb, now: 50 * gb, capacity: 30 * gb, freed: UInt64(10 * gb)) == nil, "a size under the free space is no size")
        try check(BoardResultDisk(space: nil, freed: 1) == nil, "no reading, no bar")
    }

    private static func theGreenPartIsWhatTheDiskGrewBy() throws {
        let all = try unwrap(disk(before: 40 * gb, now: 50 * gb, capacity: 500 * gb, freed: UInt64(10 * gb)))
        try check(all.used == 450 * gb && all.freed == 10 * gb && all.free == 40 * gb, "used, freed, free before: \(all)")
        try check(all.nowLine == "\(CleanCopy.bytes(UInt64(50 * gb))) free now" && all.wasLine == "was \(CleanCopy.bytes(UInt64(40 * gb)))", "\(all)")
        let held = try unwrap(disk(before: 40 * gb, now: 42 * gb, capacity: 500 * gb, freed: UInt64(10 * gb)))
        try check(held.freed == 2 * gb, "macOS still holds the rest: \(held)")
        let more = try unwrap(disk(before: 40 * gb, now: 60 * gb, capacity: 500 * gb, freed: UInt64(10 * gb)))
        try check(more.freed == 10 * gb && more.free == 50 * gb, "space something else gave back is not the run's: \(more)")
        let same = try unwrap(disk(before: 40 * gb, now: 40 * gb, capacity: 500 * gb, freed: UInt64(10 * gb)))
        try check(same.freed == 0 && same.wasLine == nil, "a disk that did not grow has no green and no was: \(same)")
        let shrank = try unwrap(disk(before: 40 * gb, now: 39 * gb, capacity: 500 * gb, freed: UInt64(10 * gb)))
        try check(shrank.freed == 0 && shrank.wasLine != nil, "nor one that shrank: \(shrank)")
    }

    private static func aThinFreedPartStillShows() throws {
        let thin = try unwrap(disk(before: 40 * gb, now: 41 * gb, capacity: 4_000 * gb, freed: UInt64(gb))).widths(in: 400, gap: 2)
        try check(thin.freed == BoardResultDisk.leastFreed, "never under its least width: \(thin)")
        try check(abs(thin.used + thin.freed + thin.free + 4 - 400) < 0.001, "the parts and two gaps fill the bar: \(thin)")
        let none = try unwrap(disk(before: 40 * gb, now: 40 * gb, capacity: 500 * gb, freed: UInt64(gb))).widths(in: 400, gap: 2)
        try check(none.freed == 0 && abs(none.used + none.free + 2 - 400) < 0.001, "no green, one gap: \(none)")
    }

    private static func projectsCountsWhatItFound() throws {
        let start = BoardToolScan.projects(tracker: nil, grouping: false)
        try check(start.figure == nil && start.words == SmartCleanScanList.nothingYet && start.detail == nil && start.share == 0, "\(start)")
        var tracker = SmartCleanScanTracker(total: 5)
        tracker.observe(FfiProgress(operation: "scan", completed: 2, total: 5, message: "Xcode", foundBytes: 3_000_000_000, category: nil, currentCategory: nil))
        let mid = BoardToolScan.projects(tracker: tracker, grouping: false)
        try check(mid.detail == "2 of 5 kinds of build output" && mid.share == 0.4, "\(mid)")
        try check(mid.figure == tracker.foundBytes.map(CleanFigure.sizeText), "the figure is core's: \(mid)")
        try check(BoardToolScan.projects(tracker: tracker, grouping: true).detail == "Sorting by project", "the grouping after it")
    }

    private static func largeFilesCountsItemsWithNoTotal() throws {
        let marker = BoardToolScan.largeFiles(checked: 1, folder: nil)
        try check(marker.figure == nil && marker.words == BoardToolScan.starting && marker.title == "Scanning your home folder", "\(marker)")
        let mid = BoardToolScan.largeFiles(checked: 41_203, folder: "Movies")
        try check(mid.figure == LargeFilesCopy.count(41_203) && mid.words == BoardToolScan.checkedWords && mid.share == nil && mid.title == "Scanning Movies", "\(mid)")
    }

    private static func duplicatesHasABarOnlyWhileItReads() throws {
        try check(BoardToolScan.duplicates(DuplicatesProgress()).figure == nil, "nothing listed yet")
        let comparing = BoardToolScan.duplicates(DuplicatesProgress(stage: .comparing, checked: 900, candidates: 40))
        try check(comparing.figure == DuplicatesCopy.count(900) && comparing.share == nil && comparing.detail?.contains("to compare") == true, "\(comparing)")
        let reading = BoardToolScan.duplicates(DuplicatesProgress(stage: .reading, checked: 900, candidates: 40, read: 25, toRead: 100))
        try check(reading.share == 0.25, "\(reading)")
        try check(BoardToolScan.duplicates(DuplicatesProgress(stage: .reading, read: 0, toRead: 0)).share == 0, "nothing to read divides by nothing")
    }

    private static func browsersCountsTheOneItReads() throws {
        let found = [BrowserFound(name: "Chrome", bundleID: "c"), BrowserFound(name: "Brave", bundleID: "b"), BrowserFound(name: "Arc", bundleID: "a")]
        let mid = BoardToolScan.browsers(found: found, reading: "Brave")
        try check(mid.title == "Scanning Brave" && mid.figure == "2 of 3" && mid.words == "browsers", "\(mid)")
        try check(abs((mid.share ?? 0) - 1.0 / 3) < 0.001, "one is read: \(mid)")
        let start = BoardToolScan.browsers(found: [], reading: nil)
        try check(start.figure == nil && start.share == 0, "\(start)")
        let unlisted = BoardToolScan.browsers(found: found, reading: "Vivaldi")
        try check(unlisted.title == "Scanning Vivaldi" && unlisted.figure == nil && unlisted.share == nil && unlisted.words == BoardToolScan.countless, "\(unlisted)")
    }

    private static func unwrap(_ disk: BoardResultDisk?) throws -> BoardResultDisk {
        try check(disk != nil, "the bar is missing")
        return disk!
    }
}
