import Foundation
import TinyEngine

/// The Storage list's pure parts: row folding and flags, the disk strip's split, size words.
enum StorageRowsTests {
    static func run() throws {
        try cellsFoldSmallEntriesAndKeepLowerBounds()
        try cellsMarkOnlyUnopenedFoldersOpaque()
        try foldedTotalsSaturate()
        try stripScalesRowsIntoTheDisk()
        try sizeWordsNeverClaimZeroOrExactness()
        try trimmedUnknownEntriesKeepLowerBounds()
        try everyEntryIsListedForASearchAndTheOpenedGroup()
        print("PASS: 7 storage list checks (folding, opaque rows, saturating totals, disk strip, size words, every entry for a search)")
    }

    /// Apparent sizes of sparse files can reach 2^63 bytes; a sum past UInt64 must stop at the maximum, as Rust's does, not trap.
    private static func foldedTotalsSaturate() throws {
        let root = StorageTests.node("/r", .max, directory: true, children: [StorageTests.dir("/r/big", .max / 2), StorageTests.dir("/r/tiny", 1)],
                                     omittedCount: 1, omittedBytes: .max)
        let report = FfiStorageReport(root: root, filesScanned: 1, skippedPaths: [], skippedCount: 0, depthLimitedCount: 0,
                                      otherVolumeCount: 0, incomplete: false)
        guard case .group(let count, let bytes)? = StorageRows.cells(for: report).last?.kind else { throw CheckFailure(message: "a grouped cell") }
        try check(count == 2 && bytes == .max, "folded and omitted bytes saturate")
    }

    private static func cellsFoldSmallEntriesAndKeepLowerBounds() throws {
        let tiny = StorageTests.dir("/r/tiny", 1)
        var locked = StorageTests.dir("/r/locked-inside", 2)
        locked.unreadable = true
        let report = StorageTests.report("/r", children: [StorageTests.dir("/r/small", 300), StorageTests.dir("/r/big", 9_000), tiny, locked],
                                         omittedCount: 5, omittedBytes: 600)
        let cells = StorageRows.cells(for: report)
        try check(cells.map(\.id) == ["/r/big", "/r/small", "/r/locked-inside", "\u{0}smaller-items"], "largest first, small complete entries grouped")
        try check(cells.compactMap(\.rank) == [0, 1, 2], "coloured ranks follow size order")
        guard case .group(let count, let bytes)? = cells.last?.kind else { throw CheckFailure(message: "a grouped cell") }
        try check(count == 6 && bytes == 601, "the group counts omitted entries plus folded ones")
        try check(cells[2].lowerBound && !cells[2].opaque && cells[2].canScanInside, "a folder with unreadable contents stays a scannable lower bound")
        let many = StorageTests.report("/m", children: (0..<50).map { StorageTests.dir("/m/\($0)", 100) })
        let folded = StorageRows.cells(for: many)
        try check(folded.count == StorageRows.maxRows + 1, "at most maxRows entries plus the group")
        var deep = StorageTests.dir("/m/deep", 1)
        deep.depthLimited = true
        let crowded = StorageRows.cells(for: StorageTests.report("/m", children: (0..<12).map { StorageTests.dir("/m/\($0)", 100) } + [deep]))
        try check(crowded.last?.lowerBound == true && crowded.last.map(StorageText.size)?.hasPrefix("at least") == true,
                  "a lower bound folded past the row limit makes the group read at least")
        let empty = StorageRows.cells(for: StorageTests.report("/e", children: []))
        try check(empty.isEmpty, "an empty folder has no cells")
    }

    /// A search looks through every entry of the folder, and the opened grouped row lists them (audit U7, 2026-11-24): a folder past
    /// the row limit is found by name, where the folded rows alone said `No matches`.
    private static func everyEntryIsListedForASearchAndTheOpenedGroup() throws {
        let children = (0..<12).map { StorageTests.dir("/m/d\($0)", UInt64(1_000 - $0)) } + [StorageTests.dir("/m/Music", 500)]
        let report = StorageTests.report("/m", children: children, omittedCount: 3, omittedBytes: 30)
        let folded = StorageRows.cells(for: report), every = StorageRows.everyCell(for: report)
        try check(LookStorageList.rows(folded, sort: .size, query: "music").isEmpty, "the folded rows do not hold the thirteenth folder")
        try check(LookStorageList.rows(every, sort: .size, query: "music").map(\.name) == ["Music"], "a search finds it among every entry")
        try check(every.filter { $0.node != nil }.count == 13 && StorageRows.foldsEntries(report), "the opened group lists every entry")
        let foldedRanks = Dictionary(uniqueKeysWithValues: folded.compactMap { cell in cell.node.map { ($0.path, cell.rank) } })
        try check(every.allSatisfy { cell in cell.node.map { cell.rank == (foldedRanks[$0.path] ?? nil) } ?? true },
                  "a row keeps the rank, so the hue, it has folded; an entry that was grouped has none")
        guard case .group(let count, let bytes)? = every.last?.kind else { throw CheckFailure(message: "what the report left out stays grouped") }
        try check(count == 3 && bytes == 30, "the group left is only what the report left out: \(count), \(bytes)")
        let whole = StorageTests.report("/w", children: [StorageTests.dir("/w/a", 900), StorageTests.dir("/w/b", 800)], omittedCount: 2, omittedBytes: 5)
        try check(!StorageRows.foldsEntries(whole), "a group of only omitted entries has nothing to open")
    }

    private static func trimmedUnknownEntriesKeepLowerBounds() throws {
        for depthLimited in [false, true] {
            // Core trimmed the unreadable/deep child: no listed child carries its flag or bytes.
            var report = StorageTests.report("/r", children: [StorageTests.dir("/r/readable", 100)],
                                             omittedCount: 1, omittedBytes: 0, incomplete: true)
            report.root.unreadable = !depthLimited
            report.root.depthLimited = depthLimited
            let group = StorageRows.cells(for: report).last!
            try check(group.lowerBound && group.bytes == 0 && StorageText.size(of: group).hasPrefix("at least"),
                      "a trimmed unknown group never claims an exact zero")
        }
    }

    private static func cellsMarkOnlyUnopenedFoldersOpaque() throws {
        var mail = StorageTests.dir("/r/Mail", 0)
        mail.unreadable = true
        var deep = StorageTests.dir("/r/sdk", 500)
        deep.depthLimited = true
        var report = StorageTests.report("/r", children: [StorageTests.dir("/r/a", 1_000), mail, deep, StorageTests.file("/r/f.iso", 400)])
        report.skippedPaths = ["/r/Mail"]
        let cells = StorageRows.cells(for: report)
        let byID = Dictionary(uniqueKeysWithValues: cells.map { ($0.id, $0) })
        try check(byID["/r/Mail"]?.opaque == true && byID["/r/Mail"]?.isNeutral == true && byID["/r/Mail"]?.canScanInside == false,
                  "a folder that failed to open is neutral and cannot be scanned inside")
        try check(byID["/r/sdk"]?.isNeutral == false && byID["/r/sdk"]?.lowerBound == true && byID["/r/sdk"]?.canScanInside == true,
                  "a too-deep folder keeps its colour, says at least and can be scanned")
        try check(byID["/r/f.iso"]?.canScanInside == false, "a file cannot be scanned inside")
    }

    private static func stripScalesRowsIntoTheDisk() throws {
        let report = StorageTests.report("/r", children: [StorageTests.dir("/r/a", 600), StorageTests.dir("/r/b", 300)], omittedCount: 1,
                                         omittedBytes: 100)
        let cells = StorageRows.cells(for: report)
        let disk = HeroFigures.Storage.Disk(folderBytes: 500, otherUsedBytes: 200, freeBytes: 300, totalBytes: 1_000)
        let strip = StorageStrip(cells: cells, disk: disk)
        try check(strip.rows.map(\.weight) == [300, 150, 50] && strip.otherBytes == 200 && strip.freeBytes == 300,
                  "rows larger than the folder's clamped share scale into it; outside and free come from the disk")
        let fits = StorageStrip(cells: cells, disk: HeroFigures.Storage.Disk(folderBytes: 2_000, otherUsedBytes: 0, freeBytes: 0, totalBytes: 2_000))
        try check(fits.rows.map(\.weight) == [600, 300, 100], "rows that fit keep their bytes")
        let bare = StorageStrip(cells: cells, disk: nil)
        try check(bare.rows.map(\.weight) == [600, 300, 100] && bare.otherBytes == 0 && bare.freeBytes == 0, "no disk reading: the rows alone")
        try check(StorageStrip(cells: [], disk: disk).rows.isEmpty, "an empty folder has no row segments")
    }

    private static func sizeWordsNeverClaimZeroOrExactness() throws {
        var mail = StorageTests.dir("/r/Mail", 0)
        mail.unreadable = true
        var report = StorageTests.report("/r", children: [StorageTests.dir("/r/a", 2_000_000_000), mail])
        report.skippedPaths = ["/r/Mail"]
        let cells = StorageRows.cells(for: report)
        try check(StorageText.size(of: cells[0]) == ResourceFormat.fileBytes(2_000_000_000), "an exact size is a plain figure")
        try check(StorageText.size(of: cells[1]) == "Could not be read", "an unopened folder never reads as zero")
        try check(StorageText.share(1, of: 1_000) == "<1%" && StorageText.share(5, of: 0) == "—", "tiny shares and empty parents")
        try check(StorageText.split("84.2 GB") == ("84.2", "GB") && StorageText.split("12").unit.isEmpty, "number and unit split")
    }
}
