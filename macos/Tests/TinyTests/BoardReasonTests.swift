import AppKit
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
        try aHeldControlSaysWhyOnItsSheet()
        try aToolsScanShowsItsWordsAndCount()
        try await theReviewSheetScansAsTheTileDoes()
        try aRefusedReadNamesTheFolderAndItsPermission()
        try anOpenSheetRingsItsOwnTile()
        print("PASS: 11 board reason checks (a stopped Large Files scan is no failure on its tile; every failed or unavailable tile opens its "
              + "reason, never a page or a toast, and is named Show why; a tool's reason is its own failure and Scan Again scans it in place; "
              + "Smart Clean's reason is its scan's own error, Scan Again scans on the board and Review Last Scan shows only with kept figures; "
              + "Applications' and Login Items' Try Again read again, through Busy; a held Scan Again says why; a limit's reason has no button; a held control's reason in the Review "
              + "footer and the disk sheet's status; a tool's scan shows its words and count, its 1x tile the count alone; the Review sheet "
              + "scans with the tile's words, count and bar; a read macOS refused names the folder, and Full Disk Access only where it "
              + "helps; an open sheet rings its own tile)")
    }

    /// A refused read is a permission, never `Not supported` (spec 0.17, T1). Full Disk Access is offered only for a folder in the home
    /// that macOS refused; a refusal that names no read keeps its own words.
    private static func aRefusedReadNamesTheFolderAndItsPermission() throws {
        let home = "/Users/alice", refused = "Operation not permitted (os error 1)"
        let inHome = "macOS didn’t let TinySift read ~/Library/Group Containers. Allow Full Disk Access, then scan again."
        for detail in ["failed to read /Users/alice/Library/Group Containers: \(refused)", "Could not read ~/Library/Group Containers: Operation not permitted"] {
            let said = PermissionCopy.readRefusal(detail, home: home)
            try check(said == inHome, "a home folder names the way to allow it: \(said ?? "nil")")
        }
        try check(PermissionCopy.readRefusal("failed to read /Applications: \(refused)", home: home) == "macOS didn’t let TinySift read /Applications.",
                  "outside the home Full Disk Access is no promise")
        try check(PermissionCopy.readRefusal("failed to read /Users/alice/x: Permission denied (os error 13)", home: home) == "macOS didn’t let TinySift read ~/x.",
                  "nor for a file's own mode")
        for detail in [refused, "could not signal 412: \(refused)", "could not read the file: \(refused)", "failed to read /p: No such file or directory"] {
            try check(PermissionCopy.readRefusal(detail, home: home) == nil, "not a refused folder: \(detail)")
        }
        let said = ActionCopy.describe(FfiError.Unsupported(detail: "Could not read ~/Library: Operation not permitted"))
        try check(!said.contains("Not supported") && ActionCopy.describe(FfiError.Unsupported(detail: "x")) == "Not supported: x",
                  "only what the app does not support says so: \(said)")
    }

    /// The board behind a sheet rings the tile the sheet belongs to (spec 0.17, T2), by the ids the strips give their tiles.
    private static func anOpenSheetRingsItsOwnTile() throws {
        let derived = BoardTools(listed: AppState.foundScreens, found: [:], docker: nil, largeFilesFloor: "100 MB", now: now)
        let tools = derived.tiles.map(\.id)
        for (sheet, screen) in [(BoardSheet.largeFiles, AppState.Screen.largeFiles), (.duplicates, .duplicates), (.projects, .projects), (.browsers, .browsers)] {
            try check(sheet.tiles == [screen.rawValue] && tools.contains(screen.rawValue), "\(screen.rawValue): \(sheet.tiles), \(tools)")
        }
        let apps = BoardApps(installed: .count(1), updates: nil, loginItemsOn: .count(1)).tiles.map(\.id)
        // Updates is one of the Applications sheet's two doors: the sheet rings its own tile alone.
        try check(BoardSheet.applications.tiles.union(BoardSheet.loginItems.tiles) == Set(apps).subtracting(["updates"]), "APPS: \(apps)")
        try check(BoardSheet.review(.top).tiles == ["smart-clean"] && BoardSheet.review(.group("xc")).tiles == ["smart-clean"], "Smart Clean, wherever it opened")
        let agents = [BoardAgents.sessionsTile([BoardAgents.Session(id: "a", tool: .codex, label: "a", cpu: 1)]).id]
        try check(agents.allSatisfy(BoardSheet.agents.tiles.contains), "the Sessions tile: \(agents)")
    }

    private static let gigabyte: UInt64 = 1_000_000_000
    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func make(largeFiles: FakeLargeFilesEngine = FakeLargeFilesEngine(), clean: FakeCleanEngine = FakeCleanEngine(),
                             uninstall: FakeUninstallEngine? = nil, loginItems: FakeLoginItemsEngine? = nil) -> (AppState, () -> Void) {
        let suite = "tinysift-board-reason-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(
                fullDiskAccess: { .observed("read") },
                finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let state = AppState(
            cleanEngine: clean, storageEngine: FakeStorageEngine(), largeFilesEngine: largeFiles, uninstallEngine: uninstall,
            loginItemsEngine: loginItems, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults,
            now: { now }, settings: AppSettings(defaults: defaults))
        return (
            state,
            {
                UserDefaults.standard.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: directory)
            }
        )
    }

    private static func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw CheckFailure(message: "the flow never reached the state the check waits for")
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

    /// A first Large Files scan the person stops keeps no result and is no failure: its tile reads as before a scan (the gray `Scan` pill and
    /// its words), never the orange `Scan failed` (D38) a reason popover would then explain (D150). The sidebar keeps its own rule: a
    /// stopped scan leaves the row blank and forgets the kept total (sidebar-figures S2). Over a finished list, a stopped scan changes
    /// nothing: the tile, the row and the kept total read that list, with its own date.
    private static func aStoppedScanIsNoFailure() async throws {
        let engine = FakeLargeFilesEngine()
        let (state, cleanup) = make(largeFiles: engine)
        defer { cleanup() }
        await engine.use([file(1, bytes: 3 * gigabyte)])
        await engine.failScan(FfiError.Cancelled)
        await state.largeFiles.scan()?.value
        state.recordFound()
        try check(state.largeFiles.phase == .cancelled, "the scan was stopped: \(state.largeFiles.phase)")
        let tile = largeFilesTile(state)
        try check(tile?.state == .neverScanned && tile?.captionText == BoardTools.scanStopped,
                  "a stopped scan's tile is a door again and says so, not Scan failed (D251): \(String(describing: tile))")
        try check(state.sidebarValue(of: .largeFiles) == nil && state.foundTotals[AppState.Screen.largeFiles.rawValue] == nil,
                  "the sidebar's row stays blank and the kept total is forgotten")
        await engine.failScan(FfiError.Unsupported(detail: "The disk went away"))
        await state.largeFiles.scan()?.value
        try check(largeFilesTile(state)?.state == .failed(nil), "a scan that fails still reads Scan failed")
        await engine.failScan(nil)
        await state.largeFiles.scan()?.value
        state.recordFound()
        let kept = state.foundTotals[AppState.Screen.largeFiles.rawValue], figure = largeFilesTile(state)?.figure
        await engine.failScan(FfiError.Cancelled)
        let rescan = state.largeFiles.scan()
        state.recordFound()
        await rescan?.value
        state.recordFound()
        try check(state.largeFiles.phase == .found && figure != nil && largeFilesTile(state)?.figure == figure,
                  "a stopped rescan's tile keeps the earlier figure: \(state.largeFiles.phase)")
        try check(kept != nil && state.foundTotals[AppState.Screen.largeFiles.rawValue] == kept,
                  "and the kept total keeps its size and its date: \(String(describing: kept))")
    }

    /// Every tile that failed or reads `Unavailable` opens its reason under it (D150, D151): never a page, never D68's toast, and VoiceOver
    /// names the click `Show why`. A tile that reads fine keeps its own target; a limit still waiting for its first reading is no failure.
    private static func everyFailedTileOpensItsReason() throws {
        let kept = CleanLastScan(bytes: 9_000_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-86_400),
                                 cards: [CleanLastScan.Card(id: "xc", found: 9_000_000_000, ticked: 0)])
        let smart = [BoardClean(phase: .never, cards: [], lastScan: nil, pills: [:], failed: true, now: now).smart,
                     BoardClean(phase: .results, cards: [], lastScan: kept, pills: ["xc": "Review first"], failed: true, now: now).smart]
        let lost = Dictionary(uniqueKeysWithValues: AppState.foundScreens.map { ($0, BoardTools.Found(page: .lost, kept: nil)) })
        let derived = BoardTools(listed: AppState.foundScreens + [.docker], found: lost, docker: .failed, largeFilesFloor: "100 MB", now: now)
        let tools = derived.tiles
        let allApps = BoardApps(installed: .failed, updates: nil, loginItemsOn: .failed, outdated: .failed).tiles
        // A failed update check is said by the Applications sheet, which its tile opens.
        let updates = allApps.filter { $0.id == "updates" }, apps = allApps.filter { $0.id != "updates" }
        try check(updates.count == 1 && updates[0].state == .unavailable && updates[0].target == .screen(.apps), "Updates opens the sheet that says why: \(updates)")
        let limits = BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0)]).tiles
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
                                   BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 50, share: 0.5)]).tiles
        try check(fine.allSatisfy { $0.target != .reason && !$0.spoken.contains(BoardReason.showWhy) },
                  "a tile that reads fine, or waits, opens what it holds: \(fine.map { String(describing: $0.target) })")
        let menuBar = MenuBarBoard.limitsRow(limits: [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0)], sessions: [],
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
        try check(reason?.retry == .scan(.largeFiles) && reason?.retry?.title == BoardReason.scanAgain && reason?.reviewsLastScan == false
                  && reason?.held == nil, "its one button is Scan Again, free to press")
        // A held Scan Again says why and stays off, never a press that closes the popover and changes nothing.
        let action = UUID()
        guard state.actions.beginTracked(action, summary: "Quit Safari") else { throw CheckFailure(message: "the action never started") }
        let held = state.boardReason(for: tile)
        let pressed = state.boardRetry(.scan(.largeFiles))
        state.actions.endTracked(action)
        try check(held?.held == CleanCopy.waitForAction && pressed == nil && state.largeFiles.phase == .failed(message: message),
                  "a running action holds Scan Again, in words: \(String(describing: held?.held))")
        try check(state.boardReason(for: tile)?.held == nil, "the hold ends with the action")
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
        let first = state.boardClean(now: now).smart
        let reason = state.boardReason(for: first)
        try check(state.clean.scanFailed && first.state == .failed(nil) && first.target == .reason, "the first scan failed: \(first)")
        try check(reason?.sentence == state.clean.error?.message && reason?.retry == .smartClean && reason?.reviewsLastScan == false,
                  "the sentence is Clean's error; with no figures kept there is nothing to review: \(String(describing: reason))")
        await engine.failDiscover(with: nil)
        let scans = await engine.callLog.filter { $0 == "discover" }.count
        await state.boardRetry(.smartClean)?.value
        let again = await engine.callLog.filter { $0 == "discover" }.count
        try check(again == scans + 1 && !state.clean.scanFailed && state.screen == .overview && state.boardSheet?.kind == .review,
                  "Scan Again scans in the Smart Clean sheet: \(scans) → \(again)")
        try check(state.boardReason(for: BoardTileContent(id: "smart-clean", label: "Smart Clean", glyph: first.glyph, width: .three,
                                                          state: .failed(nil), target: .reason)) == nil,
                  "a scan that no longer fails has no reason")
        await engine.failDiscover(with: FfiError.Unsupported(detail: "The disk went away"))
        await state.boardScanSmartClean()?.value
        let rescan = state.boardClean(now: now).smart
        try check(rescan.dimmed && rescan.figure != nil, "a failed rescan keeps the last figures dimmed: \(rescan)")
        try check(state.boardReason(for: rescan)?.reviewsLastScan == true, "Review Last Scan shows with the kept figures")
        // A later refusal replaces Clean's shared error; the popover still says why the scan failed, never the refusal.
        let scanWords = state.clean.error?.message
        let wired = state.clean.scanElsewhere
        state.clean.scanElsewhere = { RunningScan.largeFiles.holdsUp }
        _ = state.clean.requestMove()
        state.clean.scanElsewhere = wired
        try check(state.clean.error?.message != scanWords && state.boardReason(for: rescan)?.sentence == scanWords,
                  "the reason is the scan's own failure, not a later refusal: \(String(describing: state.boardReason(for: rescan)?.sentence))")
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
        let applications = state.boardReason(for: tiles[0]), items = tiles.first { $0.id == "login-items" }.flatMap { state.boardReason(for: $0) }
        try check(applications?.sentence == listed && applications?.retry == .applications && applications?.retry?.title == BoardReason.tryAgain,
                  "Applications says its list's failure, with Try Again: \(String(describing: applications))")
        try check(items?.sentence == read && items?.retry == .loginItems, "Login Items says its read's failure: \(String(describing: items))")
        // Core answers Busy: the list waits, and Try Again keeps reading until it lists, as the launch read does.
        await uninstall.failList(with: FfiError.Busy)
        let retry = state.boardRetry(.applications)
        try await until { state.uninstall.isWaitingToList }
        await uninstall.failList(with: nil)
        await retry?.value
        guard case .loaded = state.uninstall.listing else {
            throw CheckFailure(message: "a Busy read is read again until it lists: \(state.uninstall.listing)")
        }
        await uninstall.failList(with: FfiError.Unsupported(detail: "The Applications folder could not be read"))
        await state.uninstall.list()?.value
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
        let tile = BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0)]).tiles[0]
        let reason = state.boardReason(for: tile)
        try check(reason?.sentence == BoardReason.unreadableLimit(.codex) && reason?.retry == nil && reason?.reviewsLastScan == false
                  && reason?.title == "Codex", "the limit's reason: \(String(describing: reason))")
    }

    /// D152: a disabled control's reason is in words on its sheet. The Review footer's words become Clean's hold, then Scan Again's lock,
    /// else the split or `Nothing selected`; while Smart Clean scans with nothing to list they say the scan must finish. The disk sheet's
    /// status line adds a held Measure's reason after its own words.
    private static func aHeldControlSaysWhyOnItsSheet() throws {
        var review = BoardReview(body: .groups, subtitle: "18.3 GB selected of 39.92 GB found", rows: [])
        review.footer = "12.1 GB to the Trash"
        try check(review.footerWords == "12.1 GB to the Trash", "nothing held: the split")
        review.locked = CleanReviewPanelModel.lockedReason
        try check(review.footerWords == CleanReviewPanelModel.lockedReason, "Scan Again's lock: \(review.footerWords)")
        review.cleanHeld = "Large Files is scanning. \(CleanCopy.waitForIt)"
        try check(review.footerWords == review.cleanHeld, "Clean's hold comes first: \(review.footerWords)")
        let empty = BoardReview(body: .groups, subtitle: "", rows: [])
        try check(empty.footerWords == BoardReview.nothingSelected, "nothing held, nothing ticked: Nothing selected")
        var scanning = BoardReview(body: .scanning, subtitle: BoardTileContent.scanning, rows: [])
        scanning.locked = CleanReviewPanelModel.lockedReason
        try check(scanning.footerWords == CleanCopy.waitForScan, "a scan with nothing to list: \(scanning.footerWords)")

        let measured = BoardDiskSheet.Inputs(diskName: "Macintosh HD", report: DiskBreakdownTests.report(),
                                             measuredAt: now.addingTimeInterval(-2 * 86_400), now: now)
        let plain = BoardDiskSheet(inputs: measured, apps: LookDiskApps { _ in nil })
        var heldInputs = measured
        heldInputs.measureHeld = RunningScan.waitFor("the uninstall")
        let held = BoardDiskSheet(inputs: heldInputs, apps: LookDiskApps { _ in nil })
        try check(held.status == "\(plain.status) · \(RunningScan.waitFor("the uninstall"))" && held.measure == .again,
                  "the status line adds the held reason after its own words: \(held.status)")
        var never = BoardDiskSheet.Inputs(diskName: "Macintosh HD", now: now)
        never.measureHeld = RunningScan.waitFor("the uninstall")
        try check(BoardDiskSheet(inputs: never, apps: LookDiskApps { _ in nil }).status == "Not measured yet · \(RunningScan.waitFor("the uninstall"))",
                  "before any measurement too")
    }

    /// D153: a tool's scan shows its words and count as its caption, under its dimmed last figure, with no bar (the code knows no total)
    /// and no Stop; a 1x tile falls back to the count alone (build line (1)); a scan that reports no count says its words alone.
    private static func aToolsScanShowsItsWordsAndCount() throws {
        let kept = CleanLastScan(bytes: 12_100_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-86_400))
        let derived = BoardTools(listed: [.largeFiles, .duplicates, .projects],
                                 found: [.largeFiles: BoardTools.Found(page: .scanning, kept: kept, checked: 41_203),
                                         .duplicates: BoardTools.Found(page: .scanning, kept: nil, checked: 0),
                                         .projects: BoardTools.Found(page: .scanning, kept: nil)],
                                 docker: nil, largeFilesFloor: "100 MB", now: now)
        let tools = derived.tiles
        let checked = LargeFilesCopy.checked(41_203)
        try check(tools.map(\.id) == [AppState.Screen.projects, .largeFiles, .duplicates].map(\.rawValue), "CLEAN's order: \(tools.map(\.id))")
        try check(tools[1].dimmed && tools[1].captionText == "Scanning · \(checked)" && tools[1].shortCaption == checked,
                  "the dimmed figure over its words and count, the count alone as the short form: \(tools[1])")
        try check(tools.allSatisfy { $0.progress == nil && $0.graphic != .stop }, "no bar and no Stop on a tool's tile")
        try check(tools[2].state == .scanning && tools[2].captionText == BoardTileContent.scanning && tools[2].shortCaption == nil,
                  "before its first count, its words alone")
        try check(tools[0].captionText == BoardTileContent.scanning, "a scan that reports no count says its words alone")
        let micro = NSFont.systemFont(ofSize: TypeScale.size(.micro))
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: micro]).width }
        let room = BoardLayout.valueRoom(.one)
        let widest = [99_999, 999_999, 1_999_999, 99_999_999, 999_999_999].map { BoardTools.checkedShort($0) }
        try check(widest.allSatisfy { width($0) < room },
                  "the count alone fits a 1x tile: \(widest.map { "\($0) \(Int(width($0)))" }) of \(Int(room)) pt")
        try check(BoardTools.checkedShort(41_203) == checked, "under 100,000, the count as the page writes it")
    }

    /// D153: the Review sheet's body while Smart Clean scans with nothing to list is its tile's picture: the same words and count, and the
    /// bar at the same share, never a bare spinner.
    private static func theReviewSheetScansAsTheTileDoes() async throws {
        let engine = FakeCleanEngine()
        let (state, cleanup) = make(clean: engine)
        defer { cleanup() }
        await engine.holdDiscovery()
        let scan = state.boardScanSmartClean()
        try await until { state.clean.phase == .scanning }
        let review = BoardReview.make(clean: state.clean, busy: false, now: now)
        let tile = state.boardClean(now: now).smart
        try check(review.body == .scanning && review.scanning, "the first scan has nothing to list: \(review.body)")
        try check(review.scanWords == tile.captionText && review.scanShare == tile.progress,
                  "the sheet's words and bar are the tile's: \(review.scanWords) \(review.scanShare), \(String(describing: tile.captionText)) "
                  + "\(String(describing: tile.progress))")
        try check(review.footerWords == CleanCopy.waitForScan, "the footer says the scan must finish")
        await engine.releaseDiscovery()
        await scan?.value
    }
}
