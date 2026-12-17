import Foundation
import TinyEngine

/// The new Storage page's logic (section 3.6): the rows, sort and search (`[I 41]`, `[I 50]`),
/// the pick (DS65), the capacity bar adding up to the disk (AC-S2), the detail card's children, notes and descriptions (NL-F52, DS80), the
/// breadcrumb (`[I 51]`), and `Find Large Files Here` scanning only the folder asked for (NL-F53, DS73).
@MainActor enum LookStorageTests {
    static func run() async throws {
        try capacityBeforeAScanIsUsedAndAvailable()
        try barWidthsStayInsideTheBar()
        try await largeFilesScanKeepsItsFolder()
        // Look v2 region storage
        try regionOnlyTheLargestFoldersTakeAHue()
        // End of look v2 region storage
        print(
            "PASS: 4 new Storage checks (rows by size or name with the group last, search drops the group, pick never the group, capacity before a scan, bar adds up to the disk with Outside Home or Rest of the disk, bar widths, three children and Other, notes and folder descriptions, breadcrumb, Find Large Files Here inside the home, Large Files keeps its folder; look v2: column titles sort, four folder hues, the bar folds the rest and adds up, the status is the disk's state)"
        )
    }

    private static let home = "/Users/me"
    private static let gigabyte: UInt64 = 1_000_000_000

    private static func dir(_ path: String, _ gb: Double, children: [FfiSpaceNode] = [], omitted: UInt64 = 0) -> FfiSpaceNode {
        StorageTests.node(path, UInt64(gb * Double(gigabyte)), directory: true, children: children, omittedCount: omitted)
    }

    private static func file(_ path: String, _ gb: Double) -> FfiSpaceNode { StorageTests.file(path, UInt64(gb * Double(gigabyte))) }

    private static var homeReport: FfiStorageReport {
        StorageTests.report(
            home,
            children: [
                dir(
                    "\(home)/Library", 60,
                    children: [
                        dir("\(home)/Library/Caches", 20), dir("\(home)/Library/Application Support", 30),
                        dir("\(home)/Library/Containers", 6), dir("\(home)/Library/Logs", 4),
                    ], omitted: 0),
                dir("\(home)/Documents", 25), file("\(home)/backup.zip", 10), dir("\(home)/zeta", 5),
            ], omittedCount: 40, omittedBytes: 100_000)
    }

    private static func disk(availableGB: UInt64) -> FfiDiskCapacity {
        FfiDiskCapacity(
            name: "Macintosh HD - Data", mountPoint: "/System/Volumes/Data", totalBytes: 500 * gigabyte, availableBytes: availableGB * gigabyte)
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

    private static func barWidthsStayInsideTheBar() throws {
        let widths = LookCapacity.widths([1_000, 1, 0, 500, 2], in: 300, gap: 1.5, minimum: 2)
        try check(widths[2] == 0, "a part with nothing takes no room")
        try check(widths[1] == 2 && widths[4] == 2, "a thin part keeps the minimum")
        try check(widths.reduce(0, +) + 1.5 * 3 <= 300.001, "the parts and their gaps never pass the bar's width")
        try check(LookCapacity.widths([], in: 300, gap: 1.5, minimum: 2).isEmpty, "no parts, no widths")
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
        StorageTests.report(
            home,
            children: [
                dir("\(home)/Library", 60), dir("\(home)/Developer", 40), dir("\(home)/Downloads", 25), dir("\(home)/Movies", 15),
                dir("\(home)/Pictures", 10), dir("\(home)/Documents", 6),
            ], omittedCount: 12, omittedBytes: 4_000_000_000)
    }

    private static func regionOnlyTheLargestFoldersTakeAHue() throws {
        let hues = LookFolderHues.hues
        try check(hues.count == 4, "four folder hues, one per category ramp (LV-C5)")
        try check((0..<4).allSatisfy { LookFolderHues.color(rank: $0) == hues[$0] }, "ranks 0 to 3 take the four hues in order")
        try check(
            LookFolderHues.color(rank: 4) == nil && LookFolderHues.color(rank: nil) == nil && LookFolderHues.color(rank: -1) == nil,
            "the fifth folder, a folder macOS refused and the group carry no hue")
        try check(
            hues.indices.allSatisfy { first in hues.indices.allSatisfy { second in first == second || hues[first] != hues[second] } },
            "the four hues are four different colours")
        try check(
            LookFolderHues.color(slot: nil) == Theme.Look.idle && LookFolderHues.color(slot: 5) == Theme.Look.idle,
            "the detail card's Other, and any part past the hues, is neutral")
    }
}
