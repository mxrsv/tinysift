import Foundation
import TinyEngine

/// The board's errors and their reasons (spec 2026-12-13-widget-board, D150 to D153): a scan the person stops is no failure; a failed or
/// unavailable tile opens a popover with the state's own words and a way to try again, never a toast.
@MainActor enum BoardReasonTests {
    static func run() async throws {
        try await aStoppedScanIsNoFailure()
        print("PASS: 1 board reason check (a stopped Large Files scan is no failure on its tile)")
    }

    private static let gigabyte: UInt64 = 1_000_000_000
    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func make(largeFiles: FakeLargeFilesEngine = FakeLargeFilesEngine()) -> (AppState, () -> Void) {
        let suite = "tiny-board-reason-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let state = AppState(storageEngine: FakeStorageEngine(), largeFilesEngine: largeFiles, markerDirectory: directory, cleanDefaults: defaults,
                             now: { now }, settings: AppSettings(defaults: defaults))
        return (state, {
            UserDefaults.standard.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        })
    }

    private static func file(_ index: Int, bytes: UInt64) -> FfiLargeFile {
        FfiLargeFile(id: "l1-\(index)", path: "/Users/alice/Downloads/big-\(index).dmg", name: "big \(index)", group: "installers",
                     reason: "installed", freesBytes: bytes, freesIsExact: true, matchedAppPath: nil)
    }

    private static func largeFilesTile(_ state: AppState) -> BoardTileContent? {
        let found = Dictionary(uniqueKeysWithValues: AppState.foundScreens.map {
            ($0, BoardTools.Found(page: state.pageFound($0), kept: state.foundTotals[$0.rawValue]))
        })
        return BoardTools(listed: [.largeFiles], found: found, docker: nil, largeFilesFloor: "100 MB", now: now).tiles
            .first { $0.id == AppState.Screen.largeFiles.rawValue }
    }

    /// A Large Files scan the person stops keeps no result and is no failure: its tile reads as before a scan (the gray `Scan` pill and
    /// its words), never the orange `Scan failed` (D38) a reason popover would then explain (D150). The sidebar keeps its own rule: a
    /// stopped scan leaves the row blank and forgets the kept total (sidebar-figures S2).
    private static func aStoppedScanIsNoFailure() async throws {
        let engine = FakeLargeFilesEngine()
        let (state, cleanup) = make(largeFiles: engine)
        defer { cleanup() }
        await engine.use([file(1, bytes: 3 * gigabyte)])
        await state.largeFiles.scan()?.value
        state.recordFound()
        await engine.failScan(FfiError.Cancelled)
        await state.largeFiles.scan()?.value
        state.recordFound()
        try check(state.largeFiles.phase == .cancelled, "the scan was stopped: \(state.largeFiles.phase)")
        let tile = largeFilesTile(state)
        try check(tile?.state == .neverScanned && tile?.captionText == "over 100 MB",
                  "a stopped scan's tile reads as before a scan, not Scan failed: \(String(describing: tile))")
        try check(state.sidebarValue(of: .largeFiles) == nil && state.foundTotals[AppState.Screen.largeFiles.rawValue] == nil,
                  "the sidebar's row stays blank and the kept total is forgotten")
        await engine.failScan(FfiError.Unsupported(detail: "The disk went away"))
        await state.largeFiles.scan()?.value
        try check(largeFilesTile(state)?.state == .failed(nil), "a scan that fails still reads Scan failed")
    }
}
