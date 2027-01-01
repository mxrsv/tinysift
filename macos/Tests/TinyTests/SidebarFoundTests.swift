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
        try await largeFilesCountsOnlyWhatItCanMove()
        try await anOldLargeFilesTotalIsDroppedOnce()
        try await aStoppedRescanKeepsTheTotalsDate()
        try await browsersMacOSKeepsPrivateLeaveNothingKept()
        print(
            "PASS: 8 sidebar figure checks (a Browsers scan that could read nothing keeps no total, a stopped rescan keeps the date of the scan whose list came back, Large Files counts only what it can move, a total kept by an older version is dropped once, a scan that found nothing is kept at zero, nothing before a scan, Storage's free space, a page's found total from its own scan only, the total kept 7 days across a relaunch, a failed scan blanks the row and forgets it, Duplicates' found total, Smart Clean's last scan after a relaunch)"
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

    /// The tile added virtual machines, which only their app can remove, and named the sheet's size filter without following it.
    private static func largeFilesCountsOnlyWhatItCanMove() async throws {
        let suite = "tinysift-sidebar-found-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let clock = Clock(), largeFiles = FakeLargeFilesEngine()
        let state = make(UserDefaults(suiteName: suite)!, clock: clock, storage: FakeStorageEngine(), largeFiles: largeFiles)
        let machine = FfiLargeFile(id: "vm", path: "/Users/alice/Parallels/linux.pvm", name: "linux", group: LargeFilesGroup.elsewhere.rawValue,
                                   reason: "Remove it in Parallels Desktop, not here", freesBytes: 46 * gigabyte, freesIsExact: true, matchedAppPath: nil,
                                   kind: "Virtual machine", lens: "virtual_machine")
        let film = FfiLargeFile(id: "film", path: "/Users/alice/Movies/film.mov", name: "film", group: LargeFilesGroup.onlyCopy.rawValue,
                                reason: "Video", freesBytes: 200_000_000, freesIsExact: true, matchedAppPath: nil, lens: "video")
        await largeFiles.use([machine, file(1, bytes: 1_800_000_000), film])
        await state.largeFiles.scan()?.value
        state.recordFound()
        let sheet = state.largeFiles.summary.total
        for filtered in [false, true] {
            if filtered { state.largeFiles.setSizeFilter(gigabyte) }
            try check(state.pageFound(.largeFiles) == .found(FoundTotal(bytes: 2 * gigabyte, mark: .exact)),
                      "the machine is not in the tile, and a filter does not change it")
            try check(state.largeFiles.floorShort == "100\u{00A0}MB", "the caption names the scan's floor: \(state.largeFiles.floorShort)")
        }
        try check(sheet == state.largeFiles.foundTotal && state.foundTotals[AppState.Screen.largeFiles.rawValue]?.bytes == 2 * gigabyte,
                  "the sheet, the tile and the kept total say the same")
        await largeFiles.use([machine])
        await state.largeFiles.scan()?.value
        try check(state.pageFound(.largeFiles) == .found(nil), "with only a machine there is nothing to clean here")
    }

    /// 0.17.0 kept a Large Files total with virtual machines in it: it goes once, and no other page's does.
    private static func anOldLargeFilesTotalIsDroppedOnce() async throws {
        let suite = "tinysift-sidebar-found-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        let clock = Clock(), storage = FakeStorageEngine(), largeFiles = FakeLargeFilesEngine()
        let kept = CleanLastScan(bytes: 48 * gigabyte, isLowerBound: false, finishedAt: clock.date)
        SidebarFoundStore.save([AppState.Screen.largeFiles.rawValue: kept, AppState.Screen.duplicates.rawValue: kept], to: defaults)
        let updated = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles)
        try check(updated.sidebarValue(of: .largeFiles) == nil && updated.sidebarValue(of: .duplicates) == "48 GB",
                  "only the Large Files total is dropped")
        await largeFiles.use([file(1, bytes: 2 * gigabyte)])
        await updated.largeFiles.scan()?.value
        updated.recordFound()
        let relaunched = make(defaults, clock: clock, storage: storage, largeFiles: largeFiles)
        try check(relaunched.sidebarValue(of: .largeFiles) == "2 GB", "a total kept since stays")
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

    /// Widget-board D289: Stop gives the earlier list back, so its kept total keeps that scan's date, never the time of Stop.
    private static func aStoppedRescanKeepsTheTotalsDate() async throws {
        let suite = "tinysift-sidebar-found-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let clock = Clock(), largeFiles = FakeLargeFilesEngine(), duplicates = FakeDuplicatesEngine()
        await largeFiles.use([file(1, bytes: 3 * gigabyte)])
        await duplicates.use([
            DuplicatesTests.Spec(id: "film", kind: "video", megabytes: 4_000, paths: ["/Users/alice/Movies/film.mov", "/Users/alice/Downloads/film.mov"]),
        ])
        let state = make(UserDefaults(suiteName: suite)!, clock: clock, storage: FakeStorageEngine(), largeFiles: largeFiles, duplicates: duplicates)
        await state.largeFiles.scan()?.value
        await state.duplicates.scan()?.value
        state.recordFound()
        let scannedAt = clock.date
        clock.date = scannedAt.addingTimeInterval(18 * 60 * 60)
        let rescans = [state.largeFiles.scan(), state.duplicates.scan()]
        state.recordFound()
        state.largeFiles.cancel()
        state.duplicates.cancel()
        state.recordFound()
        for rescan in rescans { await rescan?.value }
        for screen in [AppState.Screen.largeFiles, .duplicates] {
            try check(state.foundTotals[screen.rawValue]?.finishedAt == scannedAt,
                      "\(screen.rawValue) keeps its scan's date: \(String(describing: state.foundTotals[screen.rawValue]))")
        }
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

    /// Widget-board D332: a zero kept from a scan macOS let read nothing said `Nothing to clean` after a relaunch.
    private static func browsersMacOSKeepsPrivateLeaveNothingKept() async throws {
        let suite = "tinysift-sidebar-found-\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        SidebarFoundStore.save([AppState.Screen.browsers.rawValue: CleanLastScan(bytes: gigabyte, isLowerBound: false, finishedAt: Date())], to: defaults)
        let safari = BrowsersPageTests.report(safariIssue: .permissionDenied).browsers.filter { $0.kind == .safari }
        let browsers = FakeBrowsersEngine(report: FfiBrowsersReport(generation: 8, browsers: safari))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-sidebar-found-\(UUID().uuidString)")
        let state = AppState(cleanEngine: FakeCleanEngine(), browsersEngine: browsers, markerDirectory: directory, cleanDefaults: defaults,
                             settings: AppSettings(defaults: defaults))
        state.browsers.safariData = { .blocked("fixture") }
        await state.browsers.scan()?.value
        state.recordFound()
        try check(state.pageFound(.browsers) == .needsAccess, "\(state.pageFound(.browsers))")
        try check(state.foundTotals[AppState.Screen.browsers.rawValue] == nil && SidebarFoundStore.load(from: defaults)[AppState.Screen.browsers.rawValue] == nil,
                  "neither a zero nor the older figure stays")
        let everything = state.everythingFound(.browsers, items: false)
        try check(everything?.unread == true && everything?.mark == .atLeast, "Scan Everything says some could not be read, never an exact 0 KB")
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
        try check(tile?.state == .neverScanned && tile?.captionText == "Scanned 2 days ago",
                  "after a relaunch the tile says when it ran, not that nothing is there now (D353): \(String(describing: tile))")
    }
}
