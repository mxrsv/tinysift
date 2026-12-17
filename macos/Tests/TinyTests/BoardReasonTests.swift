import Foundation
import TinyEngine

/// The board's errors and their reasons (spec 2026-12-13-widget-board, D150 to D153): a scan the person stops is no failure; a failed or
/// unavailable tile opens a popover with the state's own words and a way to try again, never a toast.
@MainActor enum BoardReasonTests {
    static func run() async throws {
        try await aStoppedScanIsNoFailure()
        try everyFailedTileOpensItsReason()
        try await aToolsReasonIsItsOwnFailure()
        try await smartCleansReasonScansAgainOnTheBoard()
        try await aListsReasonTriesAgain()
        try aLimitsReasonHasNoButton()
        print("PASS: 6 board reason checks (a stopped Large Files scan is no failure on its tile; every failed or unavailable tile opens its "
              + "reason, never a page or a toast, and is named Show why; a tool's reason is its own failure and Scan Again scans it in place; "
              + "Smart Clean's reason is its error, Scan Again scans on the board and Review Last Scan shows only with kept figures; "
              + "Applications' and Login Items' Try Again read again; a limit's reason has no button)")
    }

    private static let gigabyte: UInt64 = 1_000_000_000
    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func make(largeFiles: FakeLargeFilesEngine = FakeLargeFilesEngine(), clean: FakeCleanEngine = FakeCleanEngine(),
                             uninstall: FakeUninstallEngine? = nil, loginItems: FakeLoginItemsEngine? = nil) -> (AppState, () -> Void) {
        let suite = "tiny-board-reason-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let permissions = PermissionsState(defaults: defaults, probes: PermissionProbes(fullDiskAccess: { .observed("read") },
                                                                                       finderAutomation: { .observed("allowed") }),
                                           open: { _ in true })
        permissions.beginLaunch(offersWelcomeStep: false)
        let state = AppState(cleanEngine: clean, storageEngine: FakeStorageEngine(), largeFilesEngine: largeFiles, uninstallEngine: uninstall,
                             loginItemsEngine: loginItems, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults,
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

    /// Every tile that failed or reads `Unavailable` opens its reason under it (D150, D151): never a page, never D68's toast, and VoiceOver
    /// names the click `Show why`. A tile that reads fine keeps its own target; a limit still waiting for its first reading is no failure.
    private static func everyFailedTileOpensItsReason() throws {
        let kept = CleanLastScan(bytes: 9_000_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-86_400),
                                 cards: [CleanLastScan.Card(id: "xc", found: 9_000_000_000, ticked: 0)])
        let smart = [BoardClean(phase: .never, cards: [], lastScan: nil, pills: [:], failed: true, now: now).tiles[0],
                     BoardClean(phase: .results, cards: [], lastScan: kept, pills: ["xc": "Review first"], failed: true, now: now).tiles[0]]
        let lost = Dictionary(uniqueKeysWithValues: AppState.foundScreens.map { ($0, BoardTools.Found(page: .lost, kept: nil)) })
        let tools = BoardTools(listed: AppState.foundScreens + [.docker], found: lost, docker: .failed, largeFilesFloor: "100 MB", now: now).tiles
        let apps = BoardApps(installed: .failed, updates: nil, loginItemsOn: .failed).tiles
        let limits = BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0)], sessions: []).tiles
        let failing = smart + tools + apps + limits
        try check(failing.count == 2 + AppState.foundScreens.count + 1 + 2 + 1, "every failing tile is listed: \(failing.map(\.id))")
        for tile in failing {
            try check(tile.state == .unavailable || tile.dimmed || tile.state == .failed(nil), "\(tile.id) fails: \(tile.state)")
            try check(tile.target == .reason, "\(tile.id) opens its reason, not a page or a toast: \(String(describing: tile.target))")
            try check(tile.spoken.hasSuffix(BoardReason.showWhy), "\(tile.id) is named for what its click does: \(tile.spoken)")
        }
        try check(smart[1].graphic == .go && smart[1].figure != nil, "Smart Clean keeps its arrow and its dimmed figure")
        let fine = BoardApps(installed: .count(3), updates: nil, loginItemsOn: .reading).tiles
            + BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0, waiting: true),
                                   BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 50, share: 0.5)], sessions: []).tiles
        try check(fine.allSatisfy { $0.target != .reason && !$0.spoken.contains(BoardReason.showWhy) },
                  "a tile that reads fine, or waits, opens what it holds: \(fine.map { String(describing: $0.target) })")
        let menuBar = MenuBarBoard.agentTiles(limits: [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0)], sessions: [],
                                              warnings: ActiveWarnings(AttentionInputs()))
        try check(menuBar.first?.target == .screen(.agents), "the menu bar popover's limit keeps its Agents page: \(menuBar)")
    }

    /// A tool's reason is its own failure message, its button Scan Again; Scan Again runs that tool's scan in place and starts no Clean,
    /// and once it runs the tile no longer fails, so the popover has nothing left to say.
    private static func aToolsReasonIsItsOwnFailure() async throws {
        let engine = FakeLargeFilesEngine()
        let clean = FakeCleanEngine()
        let (state, cleanup) = make(largeFiles: engine, clean: clean)
        defer { cleanup() }
        await engine.failScan(FfiError.Unsupported(detail: "The disk went away"))
        await state.largeFiles.scan()?.value
        guard case .failed(let message) = state.largeFiles.phase, let tile = largeFilesTile(state) else {
            throw CheckFailure(message: "the scan failed: \(state.largeFiles.phase)")
        }
        let reason = state.boardReason(for: tile)
        try check(reason?.sentence == message && reason?.title == "Large Files" && reason?.glyph == tile.glyph,
                  "the sentence is the state's own failure: \(String(describing: reason))")
        try check(reason?.retry == .scan(.largeFiles) && reason?.retry?.title == BoardReason.scanAgain && reason?.reviewsLastScan == false,
                  "its one button is Scan Again")
        await engine.failScan(nil)
        await engine.use([file(1, bytes: 2 * gigabyte)])
        let before = await engine.calls.filter { $0 == "scan" }.count
        await state.boardRetry(.scan(.largeFiles))?.value
        let after = await engine.calls.filter { $0 == "scan" }.count
        let cleanCalls = await clean.callLog
        try check(after == before + 1 && state.largeFiles.phase == .found && state.screen == .overview,
                  "Scan Again scans Large Files once, on the board: \(before) → \(after), \(state.largeFiles.phase)")
        try check(!cleanCalls.contains { $0.hasPrefix("remove") || $0.hasPrefix("preview") }, "and starts no Clean: \(cleanCalls)")
        try check(largeFilesTile(state).map { state.boardReason(for: $0) } == .some(nil), "a tile that found its files has no reason")
    }

    /// Smart Clean's failed tile opens the same popover (D151): `CleanState.error`'s sentence, Scan Again on the board, and `Review Last
    /// Scan` only while the last figures stay dimmed on the tile.
    private static func smartCleansReasonScansAgainOnTheBoard() async throws {
        let engine = FakeCleanEngine()
        let (state, cleanup) = make(clean: engine)
        defer { cleanup() }
        await engine.useCategories([CleanTests.category("user-caches", candidates: [CleanTests.candidate("uc-1", size: 2_000_000_000, path: "/c/uc-1")])])
        await engine.failDiscover(with: FfiError.Unsupported(detail: "Could not read ~/Library/Group Containers"))
        await state.boardScanSmartClean()?.value
        let first = state.boardClean(now: now).tiles[0]
        let reason = state.boardReason(for: first)
        try check(state.clean.scanFailed && first.state == .failed(nil) && first.target == .reason, "the first scan failed: \(first)")
        try check(reason?.sentence == state.clean.error?.message && reason?.retry == .smartClean && reason?.reviewsLastScan == false,
                  "the sentence is Clean's error; with no figures kept there is nothing to review: \(String(describing: reason))")
        await engine.failDiscover(with: nil)
        let scans = await engine.callLog.filter { $0 == "discover" }.count
        await state.boardRetry(.smartClean)?.value
        let again = await engine.callLog.filter { $0 == "discover" }.count
        try check(again == scans + 1 && !state.clean.scanFailed && state.screen == .overview && state.boardSheet == nil,
                  "Scan Again scans on the board, opening nothing: \(scans) → \(again)")
        try check(state.boardReason(for: BoardTileContent(id: "smart-clean", label: "Smart Clean", glyph: first.glyph, width: .three,
                                                          state: .failed(nil), target: .reason)) == nil,
                  "a scan that no longer fails has no reason")
        await engine.failDiscover(with: FfiError.Unsupported(detail: "The disk went away"))
        await state.boardScanSmartClean()?.value
        let rescan = state.boardClean(now: now).tiles[0]
        try check(rescan.dimmed && rescan.figure != nil, "a failed rescan keeps the last figures dimmed: \(rescan)")
        try check(state.boardReason(for: rescan)?.reviewsLastScan == true, "Review Last Scan shows with the kept figures")
    }

    /// Applications and Login Items read `Unavailable` when their list could not be read: the reason is the list's own failure and Try
    /// Again reads it again.
    private static func aListsReasonTriesAgain() async throws {
        let marker = InFlightMarker(directory: FileManager.default.temporaryDirectory.appendingPathComponent("tiny-board-reason-\(UUID().uuidString)"))
        let uninstall = FakeUninstallEngine(marker: marker)
        let login = FakeLoginItemsEngine(items: [])
        let (state, cleanup) = make(uninstall: uninstall, loginItems: login)
        defer { cleanup() }
        await uninstall.failList(with: FfiError.Unsupported(detail: "The Applications folder could not be read"))
        await state.uninstall.list()?.value
        login.readError = .Unsupported(detail: "The login items could not be read")
        await state.loginItems.refresh()?.value
        let tiles = BoardApps(installed: .failed, updates: nil, loginItemsOn: .failed).tiles
        guard case .failed(let listed) = state.uninstall.listing, case .failed(let read) = state.loginItems.phase else {
            throw CheckFailure(message: "both lists failed: \(state.uninstall.listing), \(state.loginItems.phase)")
        }
        let applications = state.boardReason(for: tiles[0]), items = state.boardReason(for: tiles[1])
        try check(applications?.sentence == listed && applications?.retry == .applications && applications?.retry?.title == BoardReason.tryAgain,
                  "Applications says its list's failure, with Try Again: \(String(describing: applications))")
        try check(items?.sentence == read && items?.retry == .loginItems, "Login Items says its read's failure: \(String(describing: items))")
        await uninstall.failList(with: nil)
        login.readError = nil
        await state.boardRetry(.applications)?.value
        await state.boardRetry(.loginItems)?.value
        try check(state.boardReason(for: tiles[0]) == nil && state.boardReason(for: tiles[1]) == nil,
                  "Try Again read both again: \(state.uninstall.listing), \(state.loginItems.phase)")
    }

    /// A limit that reads `Unavailable` says why in new words (the code has none) and has no Try Again: its source is read on its own
    /// schedule (D150; inferred line "Polish round, group A").
    private static func aLimitsReasonHasNoButton() throws {
        let (state, cleanup) = make()
        defer { cleanup() }
        let tile = BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0)], sessions: []).tiles[0]
        let reason = state.boardReason(for: tile)
        try check(reason?.sentence == BoardReason.unreadableLimit(.codex) && reason?.retry == nil && reason?.reviewsLastScan == false
                  && reason?.title == "Codex", "the limit's reason: \(String(describing: reason))")
    }
}
