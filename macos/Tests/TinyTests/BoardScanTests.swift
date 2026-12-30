import AppKit
import Foundation
import TinyEngine

/// Smart Clean's scan on the board (spec 2026-12-13-widget-board, D32, D34, D35): `Scan this Mac` scans in the Smart Clean sheet over
/// the board; while the first-scan question stands the sheet asks it first; the running scan's tile names the place and the count over a
/// white bar, and its arrow becomes Stop, which stops the scan.
@MainActor enum BoardScanTests {
    static func run() async throws {
        try theScanningTileShowsWhereItIs()
        try await scanThisMacStaysOnTheBoard()
        try await theFirstScanAsksFirst()
        try await aGrantInTheSessionScansOnTheBoard()
        try await stopEndsTheScan()
        try await aPressWhileBusyWaitsOnTheBoard()
        try await theKeptScanResumesWhereItWasAsked()
        try aHeldScanKeepsItsQuestion()
        try noPageOpensOnTheBoard()
        try await everyScanWayStaysOnTheBoard()
        print("PASS: 9 board scan checks (the scanning tile's place, count, bar and Stop; Scan stays on the board; the first scan asks; a grant in the session scans on the board; Stop; a busy press waits; the kept scan resumes on the board; no page opens on the board; every way to Smart Clean's scan stays on the board)")
    }

    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func theScanningTileShowsWhereItIs() throws {
        let line = SmartCleanScanLine(screen: nil, place: "Xcode", completed: 21, total: 37)
        let first = BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: [:], scan: line, now: now).smart
        try check(first.state == .scanning && first.captionText == "Scanning · Xcode · 21 of 37 places"
                  && first.shortCaption == "Scanning · 21 of 37 places", "the caption names the place and the count: \(first)")
        let font = NSFont.systemFont(ofSize: TypeScale.size(.micro)), room = BoardLayout.valueRoom(.wide) - BoardLayout.goButton - BoardLayout.gap
        try check(first.middleCaption == "Xcode · 21 of 37"
                  && (first.middleCaption! as NSString).size(withAttributes: [.font: font]).width <= room,
                  "where the words do not fit, the place and the count do, beside Stop: \(String(describing: first.middleCaption))")
        try check(first.progress == 21.0 / 37.0, "the bar fills by places checked")
        try check(first.graphic == .stop && first.target == .smartCleanStop && (!first.clicksOnButton || first.spoken.contains(BoardTileContent.stop)),
                  "the arrow becomes Stop, and the tile stops the scan")
        // D265: a click beside Stop leaves the scan running. (`SmartCleanScanListTests`: with D280 on it opens the sheet.)
        SmartCleanScanListSwitch.override = false
        defer { SmartCleanScanListSwitch.override = nil }
        try check(BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: [:], scan: line, now: now).smart.clicksOnButton,
                  "only the round Stop takes a click")
        let area = BoardLayout.buttonFrame(in: CGSize(width: first.width.points, height: BoardLayout.tileHeight))
        try check(area.width == BoardLayout.goButton && area.maxX == first.width.points - BoardLayout.tileSideInset
                  && area.maxY == BoardLayout.tileHeight - BoardLayout.tileInset, "and that is where it is drawn: \(area)")
        let waiting = BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: [:], now: now).smart
        try check(waiting.captionText == BoardTileContent.scanning && waiting.progress == 0 && waiting.graphic == .stop,
                  "before core's first count: Scanning… over an empty bar")
        let saved = CleanLastScan(bytes: 9_000_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-86_400),
                                  cards: [CleanLastScan.Card(id: "xc", found: 9_000_000_000, ticked: 0)])
        let again = BoardClean(phase: .scanning, cards: [], lastScan: saved, pills: [:], scan: line, now: now).smart
        try check(again.dimmed && again.graphic == .stop && again.progress == 21.0 / 37.0, "a rescan keeps its figure dimmed and shows the same")
        let done = BoardClean(phase: .never, cards: [], lastScan: nil, pills: [:], now: now).smart
        try check(done.progress == nil && done.graphic == .go && done.target == .smartCleanScan && !done.clicksOnButton, "no scan, no bar: the arrow scans")
    }

    private static func scanThisMacStaysOnTheBoard() async throws {
        let (state, engine, cleanup) = make(fullDisk: .observed("read"))
        defer { cleanup() }
        try check(!state.boardScanAsks, "with access observed nothing asks")
        state.screen = .overview
        try check(!state.boardRescans, "before any scan ⌘R does nothing: the first scan is the tile's own press")
        let scan = state.boardScanSmartClean()
        try check(!state.boardRescans, "nor while the scan runs")
        try check(state.screen == .overview && state.clean.phase == .scanning, "Scan this Mac scans and the window stays on the board")
        await scan?.value
        let log = await engine.callLog
        try check(log.filter { $0 == "discover" }.count == 1 && state.screen == .overview, "one scan, still on the board")
        try check(state.boardSheet?.kind == .review && !state.boardRescans, "the sheet shows the scan, and its own ⌘R takes the key")
        state.boardSheet = nil
        try check(state.boardRescans, "with results, ⌘R on the board scans again (D67, Kept)")
        state.openDiskSheet()
        try check(!state.boardRescans, "an open sheet takes the key")
    }

    private static func theFirstScanAsksFirst() async throws {
        let (state, engine, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        state.screen = .overview
        try check(state.boardScanAsks, "a skipped step leaves the first-scan question standing, so the press asks first")
        var scan: Task<Void, Never>?
        let ask = ScanAccessAsk.of(state.permissions, pending: .boardSmartClean) { scan = state.boardScanSmartClean() }
        try check(ask != nil, "the question has its pair")
        ask?.scanWithout()
        try check(!state.boardScanAsks && state.screen == .overview && state.clean.phase == .scanning,
                  "Scan Without It answers for good and scans on the board")
        await scan?.value
        let log = await engine.callLog
        try check(log.filter { $0 == "discover" }.count == 1, "it scans once")
    }

    /// B10 (owner's real-window walk, 2026-12-21): Scan this Mac, `Allow Full Disk Access`, the guide closed, access granted in System
    /// Settings with no relaunch, back in the app: the board scans by itself, once, and the tile asks nothing more.
    private static func aGrantInTheSessionScansOnTheBoard() async throws {
        final class Mac: @unchecked Sendable { var granted = false }
        let mac = Mac()
        let name = "tinysift-board-grant-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        }
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(fullDiskAccess: { mac.granted ? .observed("read") : .blocked("blocked") },
                                     finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let engine = FakeCleanEngine()
        let state = AppState(cleanEngine: engine, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults)
        state.screen = .overview
        let ask = ScanAccessAsk.of(state.permissions, pending: .boardSmartClean) { _ = state.boardScanSmartClean() }
        try check(ask != nil && state.boardScanAsks, "the first scan asks")
        ask?.allow()
        state.permissions.dismiss()
        try check(state.clean.phase != .scanning, "nothing scans before access")
        mac.granted = true
        // Held, or the fake scan can end while the same read still asks about Finder, before the check looks.
        await engine.holdDiscovery()
        await state.permissions.refreshOnActivation().value
        try check(state.screen == .overview && state.clean.phase == .scanning && state.permissions.sheet == nil && !state.boardScanAsks,
                  "back in the app with access, the board scans: \(state.clean.phase)")
        await engine.releaseDiscovery()
        for _ in 0..<200 where state.clean.phase == .scanning { try? await Task.sleep(for: .milliseconds(10)) }
        await state.permissions.refreshOnActivation().value
        let log = await engine.callLog
        try check(log.filter { $0 == "discover" }.count == 1, "it scans once: \(log)")
    }

    private static func stopEndsTheScan() async throws {
        let engine = FakeCleanEngine()
        await engine.holdDiscovery()
        await engine.stopHeldDiscoveryWhenCancelled()
        let (state, _, cleanup) = make(fullDisk: .observed("read"), engine: engine)
        defer { cleanup() }
        state.screen = .overview
        let scan = state.boardScanSmartClean()
        try check(state.boardClean(now: now).smart.target == .smartCleanStop, "while it scans the tile is Stop")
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
        try check(state.boardClean(now: now).smart.target == .smartCleanScan, "a narrower scan leaves Scan this Mac")
        try check(state.boardScanSmartClean() == nil && state.screen == .overview, "a press while it runs stays on the board")
        let tile = state.boardClean(now: now).smart
        try check(tile.caption == BoardClean.waitingToScan, "and the tile says it waits: \(tile)")
        await engine.releaseDiscovery()
        await other?.value
    }

    private static func theKeptScanResumesWhereItWasAsked() async throws {
        for pending in [PendingScan.boardSmartClean, .smartClean] {
            let (state, _, cleanup) = make(fullDisk: .observed("read"))
            defer { cleanup() }
            let scan = state.resumeScan(pending)
            try check(state.screen == .overview && state.clean.phase == .scanning && state.actions.notice == nil,
                      "with the board on, the relaunch scans on the board, with no toast (\(pending))")
            await scan?.value
        }
        // Access read on the way back to the app starts the scan by itself: it takes no other sheet's place.
        let (state, _, cleanup) = make(fullDisk: .observed("read"))
        defer { cleanup() }
        state.openDiskSheet()
        let scan = state.resumeScan(.boardSmartClean)
        try check(state.boardSheet == .disk && state.clean.phase == .scanning, "a sheet open meanwhile stays, and the tile shows the scan")
        await scan?.value
    }

    /// `Scan Without It` keeps its answer for good, so it is off, with the reason, while the scan it asks for could not start.
    private static func aHeldScanKeepsItsQuestion() throws {
        let (state, _, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        _ = state.boardScanSmartClean()
        func review(queues: Bool = false) -> BoardReview { BoardReview.make(clean: state.clean, busy: false, now: now, xcode: .absent, queues: queues) }
        try check(state.boardAsksInSheet && review().locked == nil, "nothing holds the scan: the question can be answered")
        state.clean.writeElsewhere = { true }
        try check(review().locked == state.clean.scanBlockedReason && review().locked != nil, "a write elsewhere holds it, and the sheet says why")
        try check(review(queues: true).locked == nil, "where the press queues the scan, it is not held")
    }

    /// D68: with the board on, no page opens; a page the board draws its own way opens that, and a page with no board drawing yet
    /// leaves the board and its sheet as they were, with a toast that names the page.
    private static func noPageOpensOnTheBoard() throws {
        let (state, _, cleanup) = make(fullDisk: .observed("read"))
        defer { cleanup() }
        // Large Files has its sheet: every way in opens it with no toast and no scan (D68, D94).
        state.openDiskSheet()
        state.boardFollow(.largeFiles)
        try check(state.screen == .overview && state.boardSheet == .largeFiles && state.boardTrail == [.disk] && state.actions.notice == nil
                  && state.largeFiles.phase == .idle && state.boardCrumb(now: Date()).map(\.steps) == [1],
                  "Find Large Files follows to the Large Files sheet, the disk sheet behind it for Back, and scans nothing: \(state.screen) \(String(describing: state.boardSheet))")
        state.boardBack()
        try check(state.boardSheet == .disk && state.boardTrail.isEmpty, "Back from Large Files returns to the disk sheet")
        state.boardFollow(.largeFiles)
        state.openLargeFiles()
        try check(state.boardSheet == .largeFiles && state.boardTrail.isEmpty, "a tile, Search or the menu bar starts a new trail (D154)")
        state.boardSheet = nil
        // So has Duplicates.
        state.screen = .duplicates
        try check(state.screen == .overview && state.boardSheet == .duplicates && state.boardTrail.isEmpty && state.actions.notice == nil
                  && state.duplicates.phase == .notScanned, "Duplicates opens its sheet, with no toast and no scan: \(String(describing: state.boardSheet))")
        state.boardSheet = nil
        // A page with no board drawing yet leaves the board as it was, with a toast that names the page.
        state.screen = .network
        try check(state.screen == .overview && state.boardSheet == nil && state.actions.notice == BoardNotYet.notice(.network)
                  && state.actions.notice?.text == "Network isn’t on the board yet.",
                  "a page with no sheet yet gets the toast: \(String(describing: state.actions.notice))")
        // Login Items has its sheet now (D201, D248): no toast.
        state.screen = .loginItems
        try check(state.screen == .overview && state.boardSheet == .loginItems && state.actions.notice == BoardNotYet.notice(.network),
                  "Login Items opens its sheet, never the toast")
        state.boardSheet = nil
        state.screen = .apps
        try check(state.screen == .overview && state.boardSheet == .applications && state.actions.notice == BoardNotYet.notice(.network),
                  "Applications, which the sidebar window draws inside Storage, opens its own sheet with no toast (track B)")
        state.boardSheet = nil
        try check(BoardNotYet.text(.apps) == "Applications isn’t on the board yet.", "Applications is still named as itself")
        // A page the board draws its own way opens that, never the toast: every way to Smart Clean (a notification, Search, a toast's
        // Review, the menu) opens the Review sheet, a card its own row, Storage the Startup disk sheet, CPU's and Memory's alerts their
        // popovers. Only a page with no board drawing yet keeps the toast.
        let shown = state.actions.notice
        state.openCleanReview()
        try check(state.screen == .overview && state.boardSheet == .review(.top) && state.actions.notice == shown,
                  "Smart Clean opens the Review sheet with no toast: \(String(describing: state.boardSheet)) \(String(describing: state.actions.notice))")
        state.boardSheet = nil
        state.openAlertTarget(.reviewSheet)
        try check(state.boardSheet == .review(.top) && state.actions.notice == shown, "a Smart Clean notification opens the Review sheet")
        state.openCleanReview(card: "browser-caches")
        try check(state.screen == .overview && state.boardSheet == .review(.group("browser-caches")) && state.actions.notice == shown,
                  "a card opens its own Review row, Browser Caches too (D80): \(String(describing: state.boardSheet))")
        state.screen = .storage
        try check(state.screen == .overview && state.boardSheet == .disk && state.actions.notice == shown,
                  "Storage opens the Startup disk sheet: \(String(describing: state.boardSheet))")
        state.openAlertTarget(.boardPopover(.cpu))
        try check(state.screen == .overview && state.boardPopoverAsked == .cpu && state.actions.notice == shown, "a CPU alert opens CPU's popover")
        state.boardPopoverAsked = nil
        state.openDiskSheet()
        state.screen = .cpu
        try check(state.screen == .overview && state.boardPopoverAsked == .cpu && state.boardSheet == nil && state.actions.notice == shown,
                  "Search's Open and the menu bar's app rows land on CPU's popover, not a toast (D67, Kept)")
        state.statsOpenRequest = StatsOpenRequest(screen: .memory, item: .group("com.example", process: nil))
        state.screen = .memory
        try check(state.boardPopoverAsked == .memory && state.statsOpenRequest == nil && state.actions.notice == shown,
                  "Memory too, and a request for a row the popover may not list is dropped")
        try check(BoardNotYet.text(.memory) == "Memory isn’t on the board yet.", "a toast names Memory as the board does, never RAM")
    }

    /// D68: with the board on, every way to Smart Clean's scan (Find space, the menu bar, the Review sheet) scans on the board, or asks
    /// the first-scan question in the sheet while the question stands; a relaunch's Storage scan starts nothing it could not show, and Large Files' opens its sheet.
    private static func everyScanWayStaysOnTheBoard() async throws {
        do {
            let (state, engine, cleanup) = make(fullDisk: .blocked("blocked"))
            defer { cleanup() }
            try check(state.findSpaceToClean() == nil && state.boardAsksInSheet && state.screen == .overview && state.actions.notice == nil,
                      "while the question stands, Find space asks in the Smart Clean sheet")
            let log = await engine.callLog
            try check(log.isEmpty, "and scans nothing")
        }
        do {
            let (state, _, cleanup) = make(fullDisk: .observed("read"))
            defer { cleanup() }
            let scan = state.findSpaceToClean()
            try check(state.screen == .overview && state.clean.phase == .scanning && state.actions.notice == nil && !state.boardAsksInSheet,
                      "Find space scans on the board, with no toast")
            await scan?.value
            try check(state.resumeScan(.storageHome) == nil && state.screen == .overview && state.storage.phase == .idle,
                      "a relaunch's Storage scan starts nothing the board cannot show")
            let large = state.resumeScan(.largeFilesHome)
            try check(state.screen == .overview && state.boardSheet == .largeFiles && state.largeFiles.isScanning,
                      "a relaunch's Large Files scan opens its sheet, which shows it")
            large?.cancel()
        }
    }

    private static func make(fullDisk: PermissionObservation, engine: FakeCleanEngine = FakeCleanEngine())
        -> (AppState, FakeCleanEngine, () -> Void) {
        let name = "tinysift-board-scan-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(
                fullDiskAccess: { fullDisk },
                finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let state = AppState(cleanEngine: engine, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults)
        return (state, engine, {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }
}
