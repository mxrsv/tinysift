import Foundation
import TinyEngine

/// Smart Clean's scan on the board (spec 2026-12-13-widget-board, D32, D34, D35): `Scan this Mac` scans in place and the window stays on
/// the board; while the first-scan question stands the tile asks it first; the running scan's tile names the place and the count over a
/// white bar, and its arrow becomes Stop, which stops the scan.
@MainActor enum BoardScanTests {
    static func run() async throws {
        try theScanningTileShowsWhereItIs()
        try await scanThisMacStaysOnTheBoard()
        try await theFirstScanAsksOnTheTile()
        try await stopEndsTheScan()
        try await aPressWhileBusyWaitsOnTheBoard()
        try await theKeptScanResumesWhereItWasAsked()
        print("PASS: 6 board scan checks (the scanning tile's place, count, bar and Stop; Scan stays on the board; the first scan asks; Stop; a busy press waits; the kept scan resumes where it was asked)")
    }

    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func theScanningTileShowsWhereItIs() throws {
        let line = SmartCleanScanLine(screen: nil, place: "Xcode", completed: 21, total: 37)
        let first = BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: [:], scan: line, now: now).tiles[0]
        try check(first.state == .scanning && first.captionText == "Scanning · Xcode · 21 of 37 places"
                  && first.shortCaption == "Scanning · 21 of 37 places", "the caption names the place and the count: \(first)")
        try check(first.progress == 21.0 / 37.0, "the bar fills by places checked")
        try check(first.graphic == .stop && first.target == .smartCleanStop && first.spoken.contains(BoardTileContent.stop),
                  "the arrow becomes Stop, and the tile stops the scan")
        let waiting = BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: [:], now: now).tiles[0]
        try check(waiting.captionText == BoardTileContent.scanning && waiting.progress == 0 && waiting.graphic == .stop,
                  "before core's first count: Scanning… over an empty bar")
        let saved = CleanLastScan(bytes: 9_000_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-86_400),
                                  cards: [CleanLastScan.Card(id: "xc", found: 9_000_000_000, ticked: 0)])
        let again = BoardClean(phase: .scanning, cards: [], lastScan: saved, pills: [:], scan: line, now: now).tiles[0]
        try check(again.dimmed && again.graphic == .stop && again.progress == 21.0 / 37.0, "a rescan keeps its figure dimmed and shows the same")
        let done = BoardClean(phase: .never, cards: [], lastScan: nil, pills: [:], now: now).tiles[0]
        try check(done.progress == nil && done.graphic == .go && done.target == .smartCleanScan, "no scan, no bar: the arrow scans")
    }

    private static func scanThisMacStaysOnTheBoard() async throws {
        let (state, engine, cleanup) = make(fullDisk: .observed("read"))
        defer { cleanup() }
        try check(!state.boardScanAsks, "with access observed nothing asks")
        state.screen = .overview
        let scan = state.boardScanSmartClean()
        try check(state.screen == .overview && state.clean.phase == .scanning, "Scan this Mac scans and the window stays on the board")
        await scan?.value
        let log = await engine.callLog
        try check(log.filter { $0 == "discover" }.count == 1 && state.screen == .overview, "one scan, still on the board")
    }

    private static func theFirstScanAsksOnTheTile() async throws {
        let (state, engine, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        state.screen = .overview
        try check(state.boardScanAsks, "a skipped step leaves the first-scan question standing, so the tile asks first")
        var scan: Task<Void, Never>?
        let ask = ScanAccessAsk.of(state.permissions, pending: .boardSmartClean) { scan = state.boardScanSmartClean() }
        try check(ask != nil, "the popover has its pair")
        ask?.scanWithout()
        try check(!state.boardScanAsks && state.screen == .overview && state.clean.phase == .scanning,
                  "Scan Without It answers for good and scans on the board")
        await scan?.value
        let log = await engine.callLog
        try check(log.filter { $0 == "discover" }.count == 1, "it scans once")
    }

    private static func stopEndsTheScan() async throws {
        let engine = FakeCleanEngine()
        await engine.holdDiscovery()
        await engine.stopHeldDiscoveryWhenCancelled()
        let (state, _, cleanup) = make(fullDisk: .observed("read"), engine: engine)
        defer { cleanup() }
        state.screen = .overview
        let scan = state.boardScanSmartClean()
        try check(state.boardClean(now: now).tiles[0].target == .smartCleanStop, "while it scans the tile is Stop")
        state.boardStopSmartClean()
        await engine.releaseDiscovery()
        await scan?.value
        try check(state.clean.phase != .scanning && state.screen == .overview, "Stop ends the scan and stays on the board")
    }

    private static func aPressWhileBusyWaitsOnTheBoard() async throws {
        let engine = FakeCleanEngine()
        await engine.holdDiscovery()
        let (state, _, cleanup) = make(fullDisk: .observed("read"), engine: engine)
        defer { cleanup() }
        state.screen = .overview
        // A card page's scan of one place runs: Smart Clean still says Scan this Mac.
        let other = state.clean.scan(categoryIDs: [SmartCleanPlaces.scanIDs[0]])
        try check(state.boardClean(now: now).tiles[0].target == .smartCleanScan, "a narrower scan leaves Scan this Mac")
        try check(state.boardScanSmartClean() == nil && state.screen == .overview, "a press while it runs stays on the board")
        let tile = state.boardClean(now: now).tiles[0]
        try check(tile.caption == BoardClean.waitingToScan, "and the tile says it waits: \(tile)")
        await engine.releaseDiscovery()
        await other?.value
    }

    private static func theKeptScanResumesWhereItWasAsked() async throws {
        let previous = WidgetBoardSwitch.override
        defer { WidgetBoardSwitch.override = previous }
        WidgetBoardSwitch.override = true
        do {
            let (state, _, cleanup) = make(fullDisk: .observed("read"))
            defer { cleanup() }
            let scan = state.resumeScan(.boardSmartClean)
            try check(state.screen == .overview && state.clean.phase == .scanning, "asked on the board, the relaunch scans on the board")
            await scan?.value
        }
        do {
            let (state, _, cleanup) = make(fullDisk: .observed("read"))
            defer { cleanup() }
            let scan = state.resumeScan(.smartClean)
            try check(state.screen == .smartClean, "asked on Smart Clean's page, the relaunch reopens that page")
            await scan?.value
        }
        try check(PermissionCopy.steps(.fullDiskAccess, resumes: .boardSmartClean).last?.contains("returns to the board") == true,
                  "the guide says where it returns")
    }

    private static func make(fullDisk: PermissionObservation, engine: FakeCleanEngine = FakeCleanEngine())
        -> (AppState, FakeCleanEngine, () -> Void) {
        let name = "tinysift-board-scan-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let permissions = PermissionsState(defaults: defaults, probes: PermissionProbes(fullDiskAccess: { fullDisk },
                                                                                       finderAutomation: { .observed("allowed") }),
                                           open: { _ in true })
        permissions.beginLaunch(offersWelcomeStep: false)
        let state = AppState(cleanEngine: engine, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults)
        return (state, engine, {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }
}
