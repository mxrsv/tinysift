import Foundation
import TinyEngine

/// The new Storage page's logic (section 3.6): the rows, sort and search (`[I 41]`, `[I 50]`),
/// the pick (DS65), the capacity bar adding up to the disk (AC-S2), the detail card's children, notes and descriptions (NL-F52, DS80), the
/// breadcrumb (`[I 51]`), and `Find Large Files Here` scanning only the folder asked for (NL-F53, DS73).
@MainActor enum LookStorageTests {
    static func run() async throws {
        try rowsSortSearchAndPick()
        try capacityBeforeAScanIsUsedAndAvailable()
        try capacityAfterAScanAddsUpToTheDisk()
        try barWidthsStayInsideTheBar()
        try detailNamesThreeChildrenAndTheRest()
        try detailNotesAndDescriptions()
        try crumbsOpenOnlyBelowTheScannedFolder()
        try largeFilesHereOnlyInsideTheHome()
        try await largeFilesScanKeepsItsFolder()
        // Look v2 region storage
        try regionColumnTitlesSortAndTheGroupStaysLast()
        try regionOnlyTheLargestFoldersTakeAHue()
        try regionBarFoldsTheRestAndAddsUpToTheDisk()
        try regionStatusIsTheDisksState()
        // End of look v2 region storage
        print("PASS: 13 new Storage checks (rows by size or name with the group last, search drops the group, pick never the group, capacity before a scan, bar adds up to the disk with Outside Home or Rest of the disk, bar widths, three children and Other, notes and folder descriptions, breadcrumb, Find Large Files Here inside the home, Large Files keeps its folder; look v2: column titles sort, four folder hues, the bar folds the rest and adds up, the status is the disk's state)")
    }

    private static let home = "/Users/me"
    private static let gigabyte: UInt64 = 1_000_000_000

    private static func dir(_ path: String, _ gb: Double, children: [FfiSpaceNode] = [], omitted: UInt64 = 0) -> FfiSpaceNode {
        StorageTests.node(path, UInt64(gb * Double(gigabyte)), directory: true, children: children, omittedCount: omitted)
    }

    private static func file(_ path: String, _ gb: Double) -> FfiSpaceNode { StorageTests.file(path, UInt64(gb * Double(gigabyte))) }

    private static var homeReport: FfiStorageReport {
        StorageTests.report(home, children: [
            dir("\(home)/Library", 60, children: [dir("\(home)/Library/Caches", 20), dir("\(home)/Library/Application Support", 30),
                                                 dir("\(home)/Library/Containers", 6), dir("\(home)/Library/Logs", 4)], omitted: 0),
            dir("\(home)/Documents", 25), file("\(home)/backup.zip", 10), dir("\(home)/zeta", 5),
        ], omittedCount: 40, omittedBytes: 100_000)
    }

    private static func disk(availableGB: UInt64) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD - Data", mountPoint: "/System/Volumes/Data", totalBytes: 500 * gigabyte, availableBytes: availableGB * gigabyte)
    }

    private static func rowsSortSearchAndPick() throws {
        let cells = StorageRows.cells(for: homeReport)
        let bySize = LookStorageList.rows(cells, sort: .size, query: "")
        try check(bySize.map(\.name) == ["Library", "Documents", "backup.zip", "zeta", "40 smaller items"], "by size, the group last")
        let byName = LookStorageList.rows(cells, sort: .name, query: "")
        try check(byName.map(\.name) == ["backup.zip", "Documents", "Library", "zeta", "40 smaller items"], "by name, the group still last")
        try check(byName.first { $0.name == "Library" }?.rank == 0, "a row keeps its size rank, so its hue, whatever the sort")
        let found = LookStorageList.rows(cells, sort: .size, query: "  doc ")
        try check(found.map(\.name) == ["Documents"], "a search keeps the entries whose name holds it and no group")
        try check(LookStorageList.picked(nil, in: bySize)?.name == "Library", "nothing picked: the first row")
        try check(LookStorageList.picked("\(home)/zeta", in: bySize)?.name == "zeta", "a listed pick stays")
        try check(LookStorageList.picked("\u{0}smaller-items", in: bySize)?.name == "Library", "the group is never picked")
        try check(LookStorageList.picked("\(home)/zeta", in: found)?.name == "Documents", "a pick the search hides falls back to the first match")
        try check(LookStorageList.pickable(bySize).count == 4, "the arrow keys move among entries only")
    }

    private static func capacityBeforeAScanIsUsedAndAvailable() throws {
        let before = LookCapacity(capacity: .available(disk(availableGB: 248)), report: nil, cells: [], sameVolume: true, home: home)
        try check(before.number == "248" && before.unit == "GB available" && before.total == "of 500 GB", "available of the total, no scan needed")
        try check(before.segments.map(\.kind) == [.used, .available], "one grey used part, then what is available")
        try check(before.segments.reduce(0) { $0 + $1.weight } == Double(500 * gigabyte), "the two parts are the disk")
        try check(LookCapacity(capacity: .unknown, report: nil, cells: [], sameVolume: false).number == "—", "not read yet")
        let unread = LookCapacity(capacity: .unavailable, report: nil, cells: [], sameVolume: false)
        try check(unread.number == "Unavailable" && unread.segments.isEmpty, "a disk that cannot be read is never zero")
        let full = LookCapacity(capacity: .available(disk(availableGB: 20)), report: nil, cells: [], sameVolume: true)
        try check(full.severity == .critical, "a nearly full disk is in its state (`[I 48]`)")
    }

    private static func capacityAfterAScanAddsUpToTheDisk() throws {
        let cells = StorageRows.cells(for: homeReport)
        let after = LookCapacity(capacity: .available(disk(availableGB: 248)), report: homeReport, cells: cells, sameVolume: true, home: home)
        let sum = after.segments.reduce(0) { $0 + $1.weight }
        try check(abs(sum - Double(500 * gigabyte)) < 1, "the rows, the rest of the used space and what is available add up to the disk (AC-S2)")
        try check(after.segments.last?.kind == .available && after.segments.contains { $0.kind == .smaller }, "a hatched group and the available part")
        let outside = after.segments.first { $0.kind == .outside }
        try check(outside?.name == "Outside Home" && outside?.label == "Outside Home", "Home's rest is Outside Home, named inside when wide")
        let other = StorageTests.report("/Volumes/Data/work", children: [dir("/Volumes/Data/work/a", 3)])
        let elsewhere = LookCapacity(capacity: .available(disk(availableGB: 248)), report: other, cells: StorageRows.cells(for: other),
                                     sameVolume: true, home: home)
        try check(elsewhere.segments.contains { $0.name == "Rest of the disk" }, "another root's rest is Rest of the disk")
        let notOnDisk = LookCapacity(capacity: .available(disk(availableGB: 248)), report: other, cells: StorageRows.cells(for: other),
                                     sameVolume: false, home: home)
        try check(notOnDisk.unit == "GB in work" && notOnDisk.total == nil && !notOnDisk.segments.contains { $0.kind == .available },
                  "a folder on another volume shows its own total over its rows")
    }

    private static func barWidthsStayInsideTheBar() throws {
        let widths = LookCapacity.widths([1_000, 1, 0, 500, 2], in: 300, gap: 1.5, minimum: 2)
        try check(widths[2] == 0, "a part with nothing takes no room")
        try check(widths[1] == 2 && widths[4] == 2, "a thin part keeps the minimum")
        try check(widths.reduce(0, +) + 1.5 * 3 <= 300.001, "the parts and their gaps never pass the bar's width")
        try check(LookCapacity.widths([], in: 300, gap: 1.5, minimum: 2).isEmpty, "no parts, no widths")
    }

    private static func detailNamesThreeChildrenAndTheRest() throws {
        let cells = StorageRows.cells(for: homeReport)
        guard let library = cells.first(where: { $0.name == "Library" }), let detail = LookFolderDetail(library, home: home) else {
            throw CheckFailure(message: "Library's detail")
        }
        try check(detail.parts.map(\.name) == ["Application Support", "Caches", "Containers", "Other (1 item)"], "the three largest, then the rest")
        try check(detail.parts.map(\.slot) == [0, 1, 2, nil], "a hue each, the rest in well")
        try check(detail.parts.last?.bytes == 4 * gigabyte, "the rest is the folder less the three named")
        try check(detail.whole == 60 * gigabyte, "the parts add up to the folder")
        try check(detail.description == LookFolderNotes.inHome["Library"], "a known folder carries its line")
        guard let zip = cells.first(where: { $0.name == "backup.zip" }), let fileDetail = LookFolderDetail(zip, home: home) else {
            throw CheckFailure(message: "the file's detail")
        }
        try check(!fileDetail.isDirectory && fileDetail.parts.isEmpty && fileDetail.description == nil, "a file shows no children and no line")
        try check(cells.last.flatMap { LookFolderDetail($0, home: home) } == nil, "the group has no detail")
    }

    private static func detailNotesAndDescriptions() throws {
        let empty = StorageTests.report("\(home)/x", children: [dir("\(home)/x/empty", 0), dir("\(home)/x/files", 2, children: [file("\(home)/x/files/a.mov", 2)]),
                                                               dir("\(home)/x/trimmed", 3, omitted: 12)])
        let cells = StorageRows.cells(for: empty)
        let detail = { (name: String) in cells.first { $0.name == name }.flatMap { LookFolderDetail($0, home: home) } }
        try check(detail("files")?.note == "Only files inside, no folders." && detail("files")?.parts.isEmpty == true, "only files: the line, no bar")
        try check(detail("trimmed")?.parts.map(\.name) == ["12 folders and files"] && detail("trimmed")?.parts.first?.slot == nil,
                  "children the scan did not keep are one unnamed part")
        let zero = LookFolderDetail(StorageCell(kind: .entry(dir("\(home)/x/empty", 0)), rank: 0, lowerBound: false, opaque: false), home: home)
        try check(zero?.note == "This folder is empty.", "an empty folder says so")
        var locked = dir("\(home)/Library/Mail", 0)
        locked.unreadable = true
        let opaque = LookFolderDetail(StorageCell(kind: .entry(locked), rank: nil, lowerBound: true, opaque: true), home: home)
        try check(opaque?.size == "Could not be read" && opaque?.lowerBound == false && opaque?.locked == true && opaque?.parts.isEmpty == true,
                  "a folder macOS refused reads `Could not be read`, never zero")
        try check(LookFolderNotes.text(for: "\(home)/Downloads", home: home) == "Files you downloaded. Safe to sort through by hand.", "Downloads")
        try check(LookFolderNotes.text(for: "/Applications", home: home) != nil, "a known folder outside the home")
        try check(LookFolderNotes.text(for: "\(home)/Projects/thing", home: home) == nil, "an unknown folder has no line (DS80)")
        try check(LookFolderNotes.text(for: home, home: home) != nil, "the home itself")
    }

    private static func crumbsOpenOnlyBelowTheScannedFolder() throws {
        let trail = LookCrumb.trail(root: home, current: "\(home)/Library/Caches", disk: "Macintosh HD", home: home)
        try check(trail.map(\.name) == ["Macintosh HD", "Users", "me", "Library", "Caches"], "the disk, the folders above, the folder shown")
        try check(trail.map(\.kind) == [.disk, .folder, .home, .folder, .folder], "the disk and the home have their marks")
        try check(trail.map(\.opens) == [false, false, true, true, false], "only the scanned folder down to the one above the shown opens")
        try check(trail.last?.current == true && trail.filter(\.current).count == 1, "one current step")
        let volume = LookCrumb.trail(root: "/Volumes/Backup/work", current: "/Volumes/Backup/work", disk: "Macintosh HD", home: home)
        try check(volume.map(\.name) == ["Backup", "work"] && volume.first?.kind == .volume, "a volume starts its own trail")
        try check(LookCrumb.trail(root: "/", current: "/", disk: "Macintosh HD", home: home).map(\.current) == [true], "the disk alone")
    }

    private static func largeFilesHereOnlyInsideTheHome() throws {
        let inside = StorageCell(kind: .entry(dir("\(home)/Documents", 1)), rank: 0, lowerBound: false, opaque: false)
        let outside = StorageCell(kind: .entry(dir("/Applications", 1)), rank: 0, lowerBound: false, opaque: false)
        let lookalike = StorageCell(kind: .entry(dir("\(home)2/Documents", 1)), rank: 0, lowerBound: false, opaque: false)
        let aFile = StorageCell(kind: .entry(file("\(home)/a.zip", 1)), rank: 0, lowerBound: false, opaque: false)
        let refused = StorageCell(kind: .entry(dir("\(home)/Library/Mail", 0)), rank: nil, lowerBound: true, opaque: true)
        try check(LookStorageList.findsLargeFiles(in: inside, home: home), "a folder inside the home")
        try check(!LookStorageList.findsLargeFiles(in: outside, home: home), "never outside it: core refuses that root")
        try check(!LookStorageList.findsLargeFiles(in: lookalike, home: home), "a folder whose path only starts like the home's is outside")
        try check(!LookStorageList.findsLargeFiles(in: aFile, home: home) && !LookStorageList.findsLargeFiles(in: refused, home: home),
                  "not a file, not a folder macOS refused")
    }

    /// NL-F53: `Find Large Files Here` scans that folder only; Scan Again keeps it; the whole home again clears it.
    private static func largeFilesScanKeepsItsFolder() async throws {
        let engine = FakeLargeFilesEngine()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-look-storage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let state = LargeFilesState(engine: engine, actions: actions)
        let documents = NSHomeDirectory() + "/Documents"
        await state.scan(in: documents)?.value
        try check(state.root == documents, "the folder is kept for the page to name")
        await state.scan()?.value
        await state.scan(in: nil)?.value
        await state.scan(in: NSHomeDirectory())?.value
        let asked = await engine.scanRoots
        try check(asked == [documents, documents, nil, nil], "the folder, Scan Again on it, then the whole home (the home itself is the whole scan)")
        try check(state.root == nil, "back to the whole home")
    }

    // Look v2 region storage (LV-C4, LV-C5, LV-B4; functions items 22 and 36)

    private static var sixFolders: FfiStorageReport {
        StorageTests.report(home, children: [
            dir("\(home)/Library", 60), dir("\(home)/Developer", 40), dir("\(home)/Downloads", 25), dir("\(home)/Movies", 15),
            dir("\(home)/Pictures", 10), dir("\(home)/Documents", 6),
        ], omittedCount: 12, omittedBytes: 4_000_000_000)
    }

    private static func regionColumnTitlesSortAndTheGroupStaysLast() throws {
        let cells = StorageRows.cells(for: homeReport)
        var order = LookStorageOrder()
        try check(LookStorageList.rows(cells, order: order, query: "").map(\.name) == ["Library", "Documents", "backup.zip", "zeta", "40 smaller items"],
                  "Size, largest first, is where the page starts")
        order = order.picking(.size)
        try check(LookStorageList.rows(cells, order: order, query: "").map(\.name) == ["zeta", "backup.zip", "Documents", "Library", "40 smaller items"],
                  "a second click on Size turns it round, the group still last")
        order = order.picking(.name)
        try check(order == LookStorageOrder(key: .name, ascending: true), "another column starts with Name A to Z")
        try check(LookStorageList.rows(cells, order: order, query: "").map(\.name) == ["backup.zip", "Documents", "Library", "zeta", "40 smaller items"],
                  "Name A to Z")
        order = order.picking(.name)
        try check(LookStorageList.rows(cells, order: order, query: "").map(\.name) == ["zeta", "Library", "Documents", "backup.zip", "40 smaller items"],
                  "a second click on Name turns it round")
        try check(order.picking(.size) == LookStorageOrder(key: .size, ascending: false), "Size starts largest first")
        try check(LookStorageList.rows(cells, order: order, query: "doc").map(\.name) == ["Documents"], "a search still drops the group")
        try check(LookStorageList.rows(cells, order: order, query: "").first { $0.name == "Library" }?.rank == 0, "a row keeps its rank, so its hue, in any order")
    }

    private static func regionOnlyTheLargestFoldersTakeAHue() throws {
        let hues = LookFolderHues.hues
        try check(hues.count == 4, "four folder hues, one per category ramp (LV-C5)")
        try check((0..<4).allSatisfy { LookFolderHues.color(rank: $0) == hues[$0] }, "ranks 0 to 3 take the four hues in order")
        try check(LookFolderHues.color(rank: 4) == nil && LookFolderHues.color(rank: nil) == nil && LookFolderHues.color(rank: -1) == nil,
                  "the fifth folder, a folder macOS refused and the group carry no hue")
        try check(hues.indices.allSatisfy { first in hues.indices.allSatisfy { second in first == second || hues[first] != hues[second] } },
                  "the four hues are four different colours")
        try check(LookFolderHues.color(slot: nil) == Theme.Look.idle && LookFolderHues.color(slot: 5) == Theme.Look.idle,
                  "the detail card's Other, and any part past the hues, is neutral")
    }

    private static func regionBarFoldsTheRestAndAddsUpToTheDisk() throws {
        let report = sixFolders
        let cells = StorageRows.cells(for: report)
        let capacity = LookCapacity(capacity: .available(disk(availableGB: 248)), report: report, cells: cells, sameVolume: true, home: home)
        let bar = LookFolderBar(capacity)
        let folders = bar.parts.filter(\.isFolder)
        try check(folders.map(\.name) == ["Library", "Developer", "Downloads", "Movies"], "the four largest folders are tinted")
        try check(folders.map(\.color) == LookFolderHues.hues, "each in the hue its row's dot has")
        guard let other = bar.parts.first(where: { $0.name == LookFolderBar.otherName }) else { throw CheckFailure(message: "Other items here") }
        try check(abs(other.weight - 20_000_000_000) < 1, "Pictures, Documents and the smaller items fold into Other items here")
        try check(other.color == Theme.Look.idle && !other.hatched, "Other is neutral")
        try check(bar.legend.map(\.name) == [LookFolderBar.otherName, "Outside Home", "Available"], "the legend holds what no row below names")
        try check(bar.parts.first { $0.name == "Outside Home" }?.hatched == true, "the used space outside the folder is hatched")
        try check(bar.parts.last?.color == Theme.Look.track, "what is available is the track, never a state colour (LV-C4)")
        try check(abs(bar.whole - Double(500 * gigabyte)) < 1, "the parts add up to the disk")
        try check(other.members.contains { $0.hasSuffix("/Pictures") } && other.members.contains { $0.hasSuffix("/Documents") },
                  "Other items here stands for the folders past the hues")
        let before = LookFolderBar(LookCapacity(capacity: .available(disk(availableGB: 248)), report: nil, cells: [], sameVolume: true))
        try check(before.parts.map(\.name) == ["Used", "Available"] && before.legend.count == 2, "before a scan: Used and Available")
        let empty = LookFolderBar(LookCapacity(capacity: .unavailable, report: nil, cells: [], sameVolume: false))
        try check(empty.parts.isEmpty && empty.whole == 0, "a disk that cannot be read draws no parts")
    }

    private static func regionStatusIsTheDisksState() throws {
        func status(_ availableGB: UInt64) -> LookPageStatus? {
            LookStorageStatus.of(LookCapacity(capacity: .available(disk(availableGB: availableGB)), report: nil, cells: [], sameVolume: true))
        }
        try check(status(248) == LookPageStatus(.ok, "Normal"), "plenty of space: a green check and Normal")
        try check(status(20) == LookPageStatus(.critical, "Almost full"), "nearly full: red, in the app's words")
        let other = StorageTests.report("/Volumes/Data/work", children: [dir("/Volumes/Data/work/a", 3)])
        let folder = LookCapacity(capacity: .available(disk(availableGB: 20)), report: other, cells: StorageRows.cells(for: other), sameVolume: false, home: home)
        try check(LookStorageStatus.of(folder) == nil, "a folder on another volume says nothing of the disk")
        try check(LookStorageStatus.of(LookCapacity(capacity: .unknown, report: nil, cells: [], sameVolume: false)) == nil, "a disk not read yet says nothing")
    }
}
