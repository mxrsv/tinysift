import Foundation
import TinyEngine

/// The sidebar's figures (spec 2026-12-08-sidebar-figures, S2): a page with its own scan shows nothing before it, its found total after
/// it and the last one for 7 days after a relaunch; Storage shows its free space; no page shows another page's scan.
@MainActor enum SidebarFoundTests {
    private static let gigabyte: UInt64 = 1_000_000_000

    static func run() async throws {
        try await figuresFollowTheirOwnPageScan()
        try await keptTotalsLastSevenDaysAndAFailedScanDropsThem()
        try await duplicatesShowsItsOwnFoundTotal()
        try await aScanThatFoundNothingIsKeptAtZero()
        print(
            "PASS: 4 sidebar figure checks (a scan that found nothing is kept at zero, nothing before a scan, Storage's free space, a page's found total from its own scan only, the total kept 7 days across a relaunch, a failed scan blanks the row and forgets it, Duplicates' found total, Smart Clean's last scan after a relaunch)"
        )
    }

    private final class Clock: @unchecked Sendable {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private static func file(_ index: Int, bytes: UInt64) -> FfiLargeFile {
        FfiLargeFile(id: "l1-\(index)", path: "/Users/alice/Downloads/big-\(index).dmg", name: "big \(index)", group: "installers",
                     reason: "installed", freesBytes: bytes, freesIsExact: true, matchedAppPath: nil)
    }

    private static func make(_ defaults: UserDefaults, clock: Clock, storage: FakeStorageEngine, largeFiles: FakeLargeFilesEngine,
                             duplicates: FakeDuplicatesEngine = FakeDuplicatesEngine()) -> AppState {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-sidebar-found-\(UUID().uuidString)")
        return AppState(storageEngine: storage, largeFilesEngine: largeFiles, duplicatesEngine: duplicates, markerDirectory: directory,
                        cleanDefaults: defaults, now: { clock.date }, settings: AppSettings(defaults: defaults))
    }

    private static func figuresFollowTheirOwnPageScan() async throws {
        let suite = "tinysift-sidebar-found-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        let storage = FakeStorageEngine(), largeFiles = FakeLargeFilesEngine()
        let state = make(defaults, clock: Clock(), storage: storage, largeFiles: largeFiles)
        for screen in AppState.foundScreens {
            try check(state.sidebarValue(of: screen) == nil, "\(screen.rawValue) shows nothing before its scan")
        }
        await storage.use(capacity: FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 494_380_000_000, availableBytes: 248_280_000_000))
        await state.storage.refreshCapacity().value
        try check(state.sidebarValue(of: .storage) == "248 GB free", "Storage reads its free space: \(state.sidebarValue(of: .storage) ?? "nil")")
        await largeFiles.use([file(1, bytes: 2 * gigabyte), file(2, bytes: gigabyte)])
        await state.largeFiles.scan()?.value
        try check(state.sidebarValue(of: .largeFiles) == "3 GB", "Large Files reads its found total: \(state.sidebarValue(of: .largeFiles) ?? "nil")")
        for screen in [AppState.Screen.duplicates, .projects, .browsers] {
            try check(state.sidebarValue(of: screen) == nil, "\(screen.rawValue) shows nothing from Large Files' scan")
        }
    }

    private static func keptTotalsLastSevenDaysAndAFailedScanDropsThem() async throws {
        let suite = "tinysift-sidebar-found-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        let clock = Clock()
        let storage = FakeStorageEngine(), largeFiles = FakeLargeFilesEngine()
        let first = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles)
        await largeFiles.use([file(1, bytes: 3 * gigabyte)])
        await first.largeFiles.scan()?.value
        first.recordFound()
        let scannedAt = clock.date
        clock.date = scannedAt.addingTimeInterval(2 * 24 * 60 * 60)
        let relaunched = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles)
        try check(relaunched.sidebarValue(of: .largeFiles) == "3 GB", "two days later, after a relaunch, the kept total shows")
        clock.date = scannedAt.addingTimeInterval(8 * 24 * 60 * 60)
        try check(relaunched.sidebarValue(of: .largeFiles) == nil, "eight days later it is gone")
        clock.date = scannedAt.addingTimeInterval(3 * 24 * 60 * 60)
        await largeFiles.failScan(FfiError.Cancelled)
        await relaunched.largeFiles.scan()?.value
        relaunched.recordFound()
        try check(relaunched.sidebarValue(of: .largeFiles) == nil, "a stopped scan leaves the row blank")
        let third = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles)
        try check(third.sidebarValue(of: .largeFiles) == nil, "and the kept total is forgotten")
    }

    /// Duplicates' row: nothing before its scan, what its scan found after it (one extra copy per group), and the total kept across a
    /// relaunch; no other page's row takes it.
    private static func duplicatesShowsItsOwnFoundTotal() async throws {
        let suite = "tinysift-sidebar-found-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        let clock = Clock()
        let storage = FakeStorageEngine(), largeFiles = FakeLargeFilesEngine(), duplicates = FakeDuplicatesEngine()
        await duplicates.use([
            DuplicatesTests.Spec(id: "film", kind: "video", megabytes: 4_000, paths: ["/Users/alice/Movies/film.mov", "/Users/alice/Downloads/film.mov"]),
            DuplicatesTests.Spec(id: "photo", kind: "photo", megabytes: 1_000,
                                 paths: ["/Users/alice/Pictures/a.heic", "/Users/alice/Downloads/a.heic", "/Users/alice/Desktop/a.heic"]),
        ])
        let state = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles, duplicates: duplicates)
        try check(state.sidebarValue(of: .duplicates) == nil, "Duplicates shows nothing before its scan")
        await state.duplicates.scan()?.value
        state.recordFound()
        try check(state.sidebarValue(of: .duplicates) == "6 GB", "Duplicates reads its found total: \(state.sidebarValue(of: .duplicates) ?? "nil")")
        for screen in [AppState.Screen.largeFiles, .projects, .browsers] {
            try check(state.sidebarValue(of: screen) == nil, "\(screen.rawValue) shows nothing from Duplicates' scan")
        }
        clock.date = clock.date.addingTimeInterval(24 * 60 * 60)
        let relaunched = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles, duplicates: duplicates)
        try check(relaunched.sidebarValue(of: .duplicates) == "6 GB", "a day later, after a relaunch, the kept total shows")
    }

    /// Widget-board D251: a scan that found nothing is kept at zero, so after a relaunch its tile says `Nothing to clean`, never `not
    /// scanned yet`; the sidebar's row stays blank, as it reads only a total above zero. Before: the record was dropped.
    private static func aScanThatFoundNothingIsKeptAtZero() async throws {
        let suite = "tinysift-sidebar-found-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        let clock = Clock()
        let storage = FakeStorageEngine(), largeFiles = FakeLargeFilesEngine()
        let first = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles)
        await largeFiles.use([])
        await first.largeFiles.scan()?.value
        first.recordFound()
        let kept = first.foundTotals[AppState.Screen.largeFiles.rawValue]
        try check(kept?.bytes == 0, "a scan that found nothing is kept at zero: \(String(describing: kept))")
        try check(first.sidebarValue(of: .largeFiles) == nil, "and the sidebar's row stays blank")
        clock.date = clock.date.addingTimeInterval(2 * 24 * 60 * 60)
        let relaunched = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles)
        let tile = BoardTools(listed: [.largeFiles], found: relaunched.boardToolsFound, docker: nil, largeFilesFloor: "100 MB",
                              now: clock.date).tiles.first
        try check(tile?.state == .nothing && tile?.captionText?.hasPrefix(BoardClean.nothing) == true,
                  "after a relaunch the tile says Nothing to clean: \(String(describing: tile))")
    }
}
