#if TINY_SNAPSHOTS
import Foundation
import TinyEngine

/// Sample data for the Headroom screens' scenes, from the approved mock (`data.js`): the Developer screen after a scan, and one row per
/// state. Display only; nothing reads the Mac.
enum CleanRowsFixture {
    static let gb: UInt64 = 1_000_000_000

    /// The mock's startup disk: 494.38 GB, 48.38 GB free.
    static let disk = FfiDiskCapacity(name: "Macintosh HD - Data", mountPoint: "/", totalBytes: 494_380_000_000, availableBytes: 48_380_000_000)

    private static func row(_ id: String, _ state: CleanUnitState = .notScanned, on screen: CleanCatalog.Screen = .developer) -> CleanRowModel {
        let card = CleanCatalog.cards[screen]?.first { $0.id == id }
        return CleanRowModel(card: card!, screen: screen, state: state)
    }

    private static func results(_ id: String, _ gigabytes: Double, parts: [(Double, CleanBarPart.Strength)], canClean: Bool = true) -> CleanRowModel {
        var model = row(id, .results)
        model.bytes = UInt64(gigabytes * Double(gb))
        model.parts = parts.map { CleanBarPart(bytes: UInt64($0.0 * Double(gb)), strength: $0.1) }
        model.items = 3
        model.canClean = canClean
        return model
    }

    // MARK: Developer, after a scan

    /// The mock's six rows in the catalogue's order; the scene ranks them, as the app does.
    static func developer() -> [CleanRowModel] {
        [
            results("pkg", 13.69, parts: [(13.69, .full)]),
            results("out", 9.26, parts: [(9.26, .own)]),
            results("ed", 1.93, parts: [(1.93, .full)]),
            results("xc", 19.52, parts: [(8.8, .full), (6.1, .own), (3.2, .own), (1.42, .own)]),
            results("ai", 10.43, parts: [(0.6, .full), (9.83, .own)]),
            results("android-sdk", 2.08, parts: [(2.08, .own)]),
        ]
    }

    static let docker = CleanReportLine(name: "Docker", caption: "Images and build cache", bytes: 22_400_000_000, mark: .exact,
                                        revealPath: "/Users/alice/Library/Containers/com.docker.docker")

    /// The Developer screen's slice of the disk bar: what its own Clean removes (56.91 GB) over what the round button removes (25.02 GB).
    static func developerReading() -> HeadroomReading {
        .build(capacity: Int64(disk.totalBytes), freeNow: Int64(disk.availableBytes), screens: [.developer],
               ownBytes: [.developer: 56_910_000_000], round: [.developer: CleanBytesSplit(deleted: 25_020_000_000)])
    }

    // MARK: Every state

    static func states() -> [CleanRowModel] {
        var skipped = row("ed", .skipped)
        (skipped.skippedApp, skipped.skippedCount) = ("VS Code", 1)
        var cleaned = row("out", .results)
        cleaned.badge = .deleted
        var failed = row("downloads-old", .failed, on: .filesTrash)
        failed.failureReason = "the scan did not finish"
        return [
            results("pkg", 13.69, parts: [(13.69, .full)]), cleaned, skipped, row("xc", .scanning), row("ai", .waiting), row("android-sdk", .noPermission),
            failed, row("screenshots-old", .nothingFound, on: .filesTrash), row("mail-attachments", .notScanned, on: .filesTrash),
        ]
    }
}
#endif
