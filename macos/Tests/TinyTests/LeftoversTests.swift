import Foundation
import TinyEngine

/// The Applications sheet's Leftovers list (`LeftoversState`, `LeftoversCopy`): containers are read only with Full Disk Access and again
/// once it comes, a write elsewhere holds the scan, Stop ends it without a new one starting, a failure waits for a press, a closed sheet forgets its list, the sheet
/// offers the list and counts it, a running scan holds the writes elsewhere, and a row's words. A move runs once, only for ticked apps of the confirmed list.
@MainActor enum LeftoversTests {
    static func run() async throws {
        try await containersWaitForFullDiskAccess()
        try await aWriteElsewhereHoldsTheScan()
        try await stopEndsTheScanAndNoneFollows()
        try await aFailureWaitsForAPress()
        try await aClosedSheetForgetsTheList()
        try await theSheetOffersTheList()
        try await aRunningScanHoldsWritesElsewhere()
        try theWordsOfARow()
        try await nothingStartsTickedAndAHeldAppNeverIs()
        try await onlyAConfirmedListMovesAndOnce()
        try await aRefusalSaysSoAndReadsAgain()
        try await anExpiredListIsReadAgain()
        try await anUnknownResultIsNeverASuccess()
        try await aSheetThatGoesDuringAMoveLosesNothing()
        try await aHeldAnswerSaysWhy()
        try theWordsOfAMove()
        try await theTileKeepsTheLastTotal()
        try theTileSaysWhereTheListStands()
        print("PASS: 18 leftovers checks (containers only with Full Disk Access and again once it comes, held by a write, Stop with no new scan, a failure kept until a press, a closed sheet forgetting its list, the segments and their counts, a running scan named to other writes, a row's words, nothing ticked at the start and no tick on a held app, one move per confirmed list, a refusal that says why, an expired list read again, an unknown result, a sheet gone during a move, a held answer that says why, a move's words, the last total kept for the tile and gone after a reset, the tile's words)")
    }

    private static let app = FfiGoneApp(appId: "g1-0", bundleId: "com.acme.Paint", name: nil, paths: ["/Users/a/Library/Containers/com.acme.Paint"], sizeBytes: 2_000_000,
                                        lastChangedAt: 1_773_446_400, heldBy: nil)

    private static let kept = FfiGoneApp(appId: "g1-1", bundleId: "org.held.Draw", name: nil, paths: ["/Users/a/Library/Containers/org.held.Draw"], sizeBytes: 5,
                                         lastChangedAt: 1_773_446_400, heldBy: .kept(ruleId: "r1", rulePath: "/Users/a/Library/Containers/org.held.Draw"))

    private static let shown = FfiUnsureLeftovers(name: "Draw", bundleId: "com.acme.Draw", paths: ["/Users/a/Library/Caches/com.acme.Draw"], sizeBytes: 7,
                                                  lastChangedAt: 1_773_446_400, why: .vendorPresent(vendor: "acme"))

    /// A state with a guard of its own, whose marker folder is made only by a move.
    private static func made(_ engine: FakeLeftoversEngine, actions: ActionState? = nil, now: @escaping () -> Date = Date.init) -> LeftoversState {
        LeftoversState(engine: engine, actions: actions ?? guardOfItsOwn(FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-leftovers-none")),
                       now: now)
    }

    private static func guardOfItsOwn(_ directory: URL) -> ActionState {
        ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
    }

    /// Runs `body` with a guard whose marker folder is removed after it.
    private static func withGuard(_ body: (ActionState, InFlightMarker) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-leftovers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(guardOfItsOwn(directory), InFlightMarker(directory: directory))
    }

    private static func nothingStartsTickedAndAHeldAppNeverIs() async throws {
        let looking = made(FakeLeftoversEngine(.success([app])))
        await looking.scan()?.value
        looking.toggle(app)
        try check(looking.selection.isEmpty && !looking.canMove, "a list read without containers is only for looking")
        let state = made(FakeLeftoversEngine(.success([app, kept])))
        state.readsContainers = { true }
        await state.scan()?.value
        try check(state.selection.isEmpty && !state.canMove && state.requestMove() == nil, "nothing starts ticked")
        state.toggle(kept)
        try check(state.selection.isEmpty, "an app a kept path holds has no tick")
        state.toggle(app)
        try check(state.selected == [app] && state.canMove, "a ticked app can move")
        state.scanElsewhere = { "Storage is scanning" }
        try check(!state.canMove && state.moveHeld != nil, "not while another scan runs")
    }

    private static func onlyAConfirmedListMovesAndOnce() async throws {
        try await withGuard { actions, marker in
            let engine = FakeLeftoversEngine(.success([app, kept])), state = made(engine, actions: actions)
            state.readsContainers = { true }
            await state.scan()?.value
            state.toggle(app)
            try check(state.requestMove() != nil && !state.canMove && state.scanHeld != nil, "one question at a time, and no new scan under it")
            try check(state.finishConfirmation(false, listingId: "g1") == nil, "Cancel moves nothing")
            try check(state.requestMove() != nil && state.finishConfirmation(true, listingId: "other") == nil, "nor does another list's answer")
            let task = state.finishConfirmation(true, listingId: "g1")
            try check(state.isMoving && actions.isRunning && marker.pending.count == 1, "a move holds the shared guard and leaves a marker")
            try check(state.finishConfirmation(true, listingId: "g1") == nil, "one answer runs once")
            state.leave()
            try check(state.isMoving, "a closed sheet does not drop a move")
            await task?.value
            let moves = await engine.moves
            try check(moves == [["g1-0"]], "only the ticked app was named: \(moves)")
            guard case .moved(let report?) = state.phase else { throw CheckFailure(message: "the report shows: \(state.phase)") }
            try check(report.movedCount == 1 && !actions.isRunning && marker.pending.isEmpty && !state.needsScan, "and the guard is free")
            state.done()
            try check(state.needsScan && state.selection.isEmpty, "Done reads the list again")
        }
    }

    private static func aRefusalSaysSoAndReadsAgain() async throws {
        try await withGuard { actions, _ in
            for (error, kept) in [(FfiError.Busy, true), (.PreviewInvalid(detail: "used"), false), (.ProtectionChanged, false)] {
                let engine = FakeLeftoversEngine(.success([app]), move: .failure(error), holdsRereads: true), state = made(engine, actions: actions)
                state.readsContainers = { true }
                await state.scan()?.value
                state.toggle(app)
                _ = state.requestMove()
                await state.finishConfirmation(true, listingId: "g1")?.value
                try check(state.message?.isEmpty == false && !actions.isRunning, "\(error): it says why")
                try check(state.selection.isEmpty != kept && state.isScanning != kept, "\(error): the ticks stay only while the list can still be used")
                state.stop()
            }
        }
    }

    private static func anExpiredListIsReadAgain() async throws {
        var clock = Date(timeIntervalSince1970: 1_000)
        let engine = FakeLeftoversEngine(.success([app])), state = made(engine, now: { clock })
        state.readsContainers = { true }
        await state.scan()?.value
        state.toggle(app)
        clock.addTimeInterval(900)
        try check(state.requestMove() == nil && state.message == LeftoversCopy.expired && state.isScanning, "too old: read again, nothing asked")
        let moves = await engine.moves
        try check(moves.isEmpty, "and nothing moved")
    }

    private static func anUnknownResultIsNeverASuccess() async throws {
        try await withGuard { actions, _ in
            let engine = FakeLeftoversEngine(.success([app]), move: .failure(CheckFailure(message: "bridge"))), state = made(engine, actions: actions)
            state.readsContainers = { true }
            await state.scan()?.value
            state.toggle(app)
            _ = state.requestMove()
            await state.finishConfirmation(true, listingId: "g1")?.value
            try check(state.phase == .moved(nil) && actions.notice?.tone == .unknown, "the result is unknown, and a notice stays")
        }
    }

    private static func aSheetThatGoesDuringAMoveLosesNothing() async throws {
        try await withGuard { actions, marker in
            @MainActor func sheet(_ leftovers: LeftoversState) -> BoardApplicationsSheet {
                BoardApplicationsSheet(uninstall: UninstallState(engine: FakeUninstallEngine(marker: marker), actions: actions),
                                       cask: CaskState(engine: FakeCaskEngine(marker: marker), actions: actions), actions: actions,
                                       leftovers: leftovers, measuring: { false }, resolveQuit: { _, _ in .unavailable("no quit here") })
            }
            for (move, scans) in [(Result<Void, any Error>.success(()), 1), (.failure(FfiError.UninstallRefused(refusal: .claimsUnknown)), 1),
                                  (.failure(FfiError.Busy), 1)] {
                let engine = FakeLeftoversEngine(.success([app]), move: move), state = made(engine, actions: actions)
                state.readsContainers = { true }
                try check(sheet(state).segment == .installed, "a sheet starts on the installed apps")
                await state.scan()?.value
                state.toggle(app)
                _ = state.requestMove()
                let task = state.finishConfirmation(true, listingId: "g1")
                state.leave()
                try check(sheet(state).shownLeftovers === state, "the next sheet opens on the move")
                await task?.value
                let asked = await engine.asked.count
                try check(asked == scans && state.selection.isEmpty == (state.phase == .idle), "no scan runs with no sheet")
                if case .success = move {
                    try check(sheet(state).shownLeftovers === state, "and on its report")
                } else {
                    try check(state.phase == .idle && state.needsScan && state.message != nil, "a refusal is kept, its old list is not")
                    try check(sheet(state).shownLeftovers === state, "and the next sheet opens on it")
                    await state.scan(keepingMessage: true)?.value
                    try check(state.message != nil && !state.holdsSheet, "which shows it with the new list")
                }
            }
        }
    }

    private static func aHeldAnswerSaysWhy() async throws {
        let engine = FakeLeftoversEngine(.success([app])), state = made(engine)
        var access = true
        state.readsContainers = { access }
        await state.scan()?.value
        state.toggle(app)
        _ = state.requestMove()
        access = false
        try check(state.finishConfirmation(true, listingId: "g1") == nil && state.message?.isEmpty == false && !state.canMove,
                  "Full Disk Access went off under the question: nothing moves, and it says why")
        let moves = await engine.moves
        try check(moves.isEmpty, "and core was not asked")
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    private static func theTileKeepsTheLastTotal() async throws {
        let suite = "tinysift-leftovers-\(UUID().uuidString)", defaults = try require(UserDefaults(suiteName: suite), "defaults of its own")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        func launch(_ engine: FakeLeftoversEngine = FakeLeftoversEngine(.success([]))) -> AppState {
            AppState(leftoversEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        }
        let state = launch(), id = BoardApps.leftoversID, now = Date()
        func list(_ apps: [FfiGoneApp], unread: [String] = [], unidentified: [String] = []) -> FfiGoneApps {
            FfiGoneApps(listingId: "g1", apps: apps, unsure: [], unreadPlaces: unread, unidentifiedApps: unidentified,
                        movable: unread.isEmpty && unidentified.isEmpty, expiresInSeconds: 600)
        }
        func report(moved: UInt64, skipped: UInt64 = 0) -> FfiUninstallReport {
            FfiUninstallReport(results: [], bytesSelected: moved, bytesMovedToTrash: moved, movedCount: 1, failedCount: 0,
                               skippedCount: skipped, notAttemptedCount: 0, stopped: nil)
        }
        for (move, left) in [(Result<Void, any Error>.success(()), app.sizeBytes - 1), (.failure(CheckFailure(message: "bridge")), nil)] {
            let real = launch(FakeLeftoversEngine(.success([app, kept]), move: move))
            real.leftovers.readsContainers = { true }
            await real.leftovers.scan()?.value
            try check(real.foundTotals[id]?.bytes == app.sizeBytes, "a scan leaves its total on the tile")
            real.leftovers.toggle(app)
            _ = real.leftovers.requestMove()
            await real.leftovers.finishConfirmation(true, listingId: "g1")?.value
            try check(real.foundTotals[id]?.bytes == left, "a move changes it: \(String(describing: real.foundTotals[id]))")
        }
        state.recordLeftovers(list([app, kept]), containers: true, at: now)
        try check(state.foundTotals[id]?.bytes == app.sizeBytes && state.foundTotals[id]?.mark == .exact && state.leftoversListed == .apps,
                  "the total is what a tick can take, without a kept app's")
        try check(launch().foundTotals[id] == state.foundTotals[id] && launch().leftoversListed == nil, "a relaunch keeps it, as an earlier scan's")
        state.leftovers.onMoved(report(moved: app.sizeBytes - 1))
        try check(state.foundTotals[id]?.bytes == 1 && state.foundTotals[id]?.finishedAt == now, "a move takes its bytes off and keeps the scan's date")
        state.leftoversMoved(report(moved: 0, skipped: 1))
        try check(state.foundTotals[id]?.mark == .upTo, "an item skipped since its app is back makes the rest a ceiling")
        state.leftovers.onMoved(nil)
        try check(state.foundTotals[id] == nil, "an unknown result leaves no total")
        state.recordLeftovers(list([app], unread: ["/Users/a/Library/Caches"]), containers: true, at: now)
        try check(state.foundTotals[id]?.mark == .atLeast, "a folder nobody read makes it a floor")
        state.recordLeftovers(list([app], unidentified: ["Odd"]), containers: true, at: now)
        try check(state.foundTotals[id]?.mark == .upTo, "an app nobody identified may own some of it")
        state.recordLeftovers(list([]), containers: false, at: now)
        try check(state.foundTotals[id] == nil && state.leftoversListed == .needsAccess, "nothing without Full Disk Access is no zero")
        state.recordLeftovers(list([]), containers: true, at: now)
        try check(state.foundTotals[id]?.bytes == 0 && state.leftoversListed == .nothing, "nothing in a whole scan is")
        state.keepLists(in: KeptListStore(directory: directory.appendingPathComponent("lists")))
        state.forgetKeptLists()
        try check(state.foundTotals[id] != nil, "left-out folders changed, which this list does not read")
        state.forgetLeftovers()
        try check(state.foundTotals[id] == nil && state.leftoversListed == nil && launch().foundTotals[id] == nil, "Reset all settings forgets it")
    }

    private static func theTileSaysWhereTheListStands() throws {
        let now = Date(timeIntervalSince1970: 1_797_000_000), day: TimeInterval = 86_400
        func tile(_ bytes: UInt64?, age: TimeInterval = 0, listed: BoardApps.Leftovers.Listed? = nil,
                  floor: Bool = false) throws -> BoardTileContent {
            let kept = bytes.map { CleanLastScan(bytes: $0, isLowerBound: floor, finishedAt: now.addingTimeInterval(-age)) }
            let apps = BoardApps(installed: .reading, updates: nil, loginItemsOn: .reading, leftovers: .init(kept: kept, listed: listed, now: now))
            return try require(apps.manage.first, "the Leftovers tile")
        }
        let never = try tile(nil), locked = try tile(nil, listed: .needsAccess)
        try check(never.state == .neverScanned && never.caption == "Not scanned yet" && locked.caption == "Needs access", "a door says where it stands")
        let fresh = try tile(1_200_000_000, listed: .apps)
        try check(fresh.figure != nil && !fresh.dimmed && fresh.caption == BoardApps.ofRemovedApps, "this launch's figure: \(fresh)")
        for old in [try tile(1_200_000_000, age: 2 * day), try tile(1_200_000_000, age: 2 * day, listed: .apps)] {
            try check(old.figure == fresh.figure && old.dimmed && old.captionDates && old.caption == "2 days ago", "an older one is gray and dated: \(old)")
        }
        let stale = try tile(5, age: 8 * day), none = try tile(0, listed: .nothing)
        let onlyShown = try tile(0, listed: .apps), earlier = try tile(0, age: day)
        try check(stale.caption == "Scanned 8 days ago" && stale.figure == nil, "past 7 days it is a door")
        try check(none.state == .nothing && none.captionText == BoardApps.noLeftovers, "nothing was left")
        let partly = try tile(0, listed: .nothing, floor: true)
        try check(partly.figure?.hasSuffix(CleanSizeMark.trailMark) == true, "a folder nobody read is not nothing")
        try check(onlyShown.captionText == BoardClean.nothing, "what is only shown is not called nothing")
        let open = try tile(0, age: 5 * day, listed: .nothing)
        try check(open.caption == "Scanned 5 days ago", "nor an old one while the app stays open")
        try check(earlier.caption == "Scanned 1 day ago", "an earlier launch's zero may no longer be true (D353)")
        try check(LeftoversCopy.caption(empty: false).hasSuffix("Nothing is selected for you.") && !LeftoversCopy.caption(empty: true).contains("selected"),
                  "an empty list has nothing to select")
    }

    private static func theWordsOfAMove() throws {
        try check(LeftoversCopy.outcome(.skipped(reason: .changed, detail: nil)).contains("may be back") && LeftoversCopy.outcome(.movedToTrash) == UninstallCopy.outcome(.movedToTrash),
                  "an app that is back is not called a changed file")
        let copy = LeftoversCopy.confirmation([app])
        try check(copy.title.contains("com.acme.Paint") && copy.paths == app.paths && copy.pathsMore == nil && !copy.isDestructive, "it names the app and its paths")
        let many = LeftoversCopy.confirmation(Array(repeating: app, count: 8))
        try check(many.paths.count == 6 && many.pathsMore == "and 2 more", "a long list says how many it leaves out")
        try check(LeftoversCopy.selection([], of: 4) == "0 of 4" && LeftoversCopy.selection([app], of: 4).hasPrefix("1 of 4 · "), "the footer counts")
        try check(LeftoversCopy.reportTitle(nil) == "Result unknown", "no report is no success")
    }

    private static func containersWaitForFullDiskAccess() async throws {
        let engine = FakeLeftoversEngine(.success([app])), state = made(engine)
        var access = false
        state.readsContainers = { access }
        try check(state.needsScan && state.found == nil, "the list scans on its own the first time")
        await state.scan()?.value
        var asked = await engine.asked
        try check(asked == [false] && state.found?.apps == [app], "no container is read without Full Disk Access")
        try check(!state.needsScan, "and the same scan is not repeated")
        access = true
        try check(state.needsScan, "Full Disk Access calls for another scan")
        await state.scan()?.value
        asked = await engine.asked
        try check(asked == [false, true] && !state.needsScan, "which reads the containers, once")
    }

    private static func aWriteElsewhereHoldsTheScan() async throws {
        let engine = FakeLeftoversEngine(.success([])), state = made(engine)
        var write: String? = "Clean"
        state.writeElsewhere = { write }
        try check(state.scan() == nil && !state.needsScan && state.scanHeld == RunningScan.waitFor("Clean"), "held, and it says by what")
        write = nil
        try check(state.needsScan, "it scans once the write is over")
    }

    private static func stopEndsTheScanAndNoneFollows() async throws {
        let engine = FakeLeftoversEngine(.waitsForStop), state = made(engine)
        let task = state.scan()
        try check(state.isScanning && state.scan() == nil, "one scan at a time")
        state.stop()
        await task?.value
        try check(state.phase == .stopped && !state.needsScan && state.scanHeld == nil, "stopped until Scan Again: \(state.phase)")
    }

    private static func aFailureWaitsForAPress() async throws {
        let state = made(FakeLeftoversEngine(.failure(.Operation(detail: "Spotlight lists no apps"))))
        await state.scan()?.value
        guard case .failed = state.phase else { throw CheckFailure(message: "the failure shows: \(state.phase)") }
        try check(!state.needsScan && state.found == nil, "no list and no retry on its own")
    }

    private static func aClosedSheetForgetsTheList() async throws {
        let state = made(FakeLeftoversEngine(.success([app])))
        await state.scan()?.value
        state.leave()
        try check(state.found == nil && state.needsScan, "the next sheet scans again")
        let running = made(FakeLeftoversEngine(.waitsForStop)), task = running.scan()
        running.leave()
        await task?.value
        try check(running.phase == .idle && running.needsScan, "a scan nobody waits for ends, and the next sheet starts its own")
    }

    private static func theSheetOffersTheList() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-leftovers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = InFlightMarker(directory: directory), actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        let leftovers = made(FakeLeftoversEngine(.success([app]), unsure: [shown]))
        let sheet = BoardApplicationsSheet(uninstall: UninstallState(engine: FakeUninstallEngine(marker: marker), actions: actions),
                                           cask: CaskState(engine: FakeCaskEngine(marker: marker), actions: actions), actions: actions,
                                           leftovers: leftovers, measuring: { false }, resolveQuit: { _, _ in .unavailable("no quit here") })
        try check(sheet.offersLeftovers && sheet.shownLeftovers == nil, "the sheet offers the list and starts on the installed apps")
        sheet.segment = .leftovers
        try check(sheet.shownLeftovers === leftovers && sheet.count(.leftovers) == nil && sheet.count(.installed) == nil, "no count before a list")
        await leftovers.scan()?.value
        await sheet.uninstall.list()?.value
        try check(sheet.count(.leftovers) == 2 && sheet.count(.installed) == 2, "each segment counts its own list, what is only shown too")
    }

    private static func aRunningScanHoldsWritesElsewhere() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-leftovers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = AppState(leftoversEngine: FakeLeftoversEngine(.waitsForStop), markerDirectory: directory)
        let task = state.leftovers.scan()
        try check(state.runningScans == [.leftovers] && state.uninstall.scanElsewhere() == RunningScan.leftovers.holdsUp,
                  "an uninstall waits for it by name")
        state.leftovers.stop()
        await task?.value
        try check(state.runningScans.isEmpty, "and is free once it ends")
    }

    private static func theWordsOfARow() throws {
        try check(LeftoversCopy.reason(app).hasPrefix("1 item · last changed "), "one item")
        var two = app
        two.paths.append("/Users/a/Library/Preferences/com.acme.Paint.plist")
        try check(LeftoversCopy.reason(two).hasPrefix("2 items · "), "a preference file is an item, not a folder")
        try check(LeftoversCopy.title(app) == "Paint" && LeftoversCopy.spoken(app).hasPrefix("Paint, com.acme.Paint, "),
                  "an app nothing names goes by its identifier without the maker's prefix, and VoiceOver says it whole")
        var other = app
        other.appId = "other"
        other.bundleId = "com.other.paint"
        try check(LeftoversCopy.title(app, among: [app, other]) == "com.acme.Paint" && LeftoversCopy.title(other, among: [app, other]) == "com.other.paint",
                  "two that would read the same go by their whole identifier")
        two.name = "Paint"
        try check(LeftoversCopy.title(two) == "Paint" && LeftoversCopy.reason(two).hasPrefix("2 items · "), "a named one says its name")
        other.name = "Paint"
        try check(LeftoversCopy.reason(two, among: [two, other]).hasPrefix("com.acme.Paint · 2 items · "), "and its identifier beside another of that name")
        try check(LeftoversCopy.confirmation([two]).title.contains("“Paint”") && LeftoversCopy.summary([two]).contains("Paint left"),
                  "and is asked about by its name")
        try check(LeftoversCopy.confirmation([app]).title.contains("“com.acme.Paint”") && LeftoversCopy.summary([app]).contains("com.acme.Paint left"),
                  "one nothing names is asked about by its whole identifier")
        var unsure = shown
        try check(LeftoversCopy.reason(unsure) == "Other Acme apps are installed", "what is only shown says why")
        unsure.name = "com.acme.Draw"
        try check(LeftoversCopy.title(unsure) == "Draw" && LeftoversCopy.spoken(unsure).hasPrefix("Draw, com.acme.Draw, "), "its identifier reads as a name")
        unsure.why = .nameOnly
        try check(LeftoversCopy.reason(unsure).hasPrefix("Matches by name only · last changed "), "a folder with no app says so")
        unsure.why = .holdsDocuments
        try check(LeftoversCopy.reason(unsure) == "May hold documents you made", "a gone app with documents is only shown for them")
        try check(LeftoversCopy.unidentified(["Odd"]).hasPrefix("“Odd” could not") && LeftoversCopy.unidentified(["Odd", "Old"]).hasPrefix("2 installed apps"),
                  "an app with no identifier is named")
        try check(LeftoversCopy.place(two.paths[1]) == "Preferences/com.acme.Paint.plist", "a path is named by its place")
    }
}

private actor FakeLeftoversEngine: LeftoversEngine {
    enum Answer { case success([FfiGoneApp]), failure(FfiError), waitsForStop }

    private(set) var asked: [Bool] = []
    private(set) var moves: [[String]] = []
    private let answer: Answer
    private let move: Result<Void, any Error>
    private let unsure: [FfiUnsureLeftovers]
    /// Every listing after the first runs until it is stopped, so a check sees the reread that a refusal started.
    private let holdsRereads: Bool

    init(_ answer: Answer, move: Result<Void, any Error> = .success(()), unsure: [FfiUnsureLeftovers] = [], holdsRereads: Bool = false) {
        self.holdsRereads = holdsRereads
        self.unsure = unsure
        self.answer = answer
        self.move = move
    }

    func uninstallMoveLeftovers(_ listingId: String, appIds: [String], token: CancellationToken,
                                progress: any ProgressListener) async throws -> FfiUninstallReport {
        moves.append(appIds)
        try move.get()
        let results = appIds.map { FfiUninstallItemResult(itemId: $0, path: "/Users/a/Library/\($0)", kind: .leftover, sizeBytes: 1, outcome: .movedToTrash) }
        return FfiUninstallReport(results: results, bytesSelected: 1, bytesMovedToTrash: 1, movedCount: UInt64(results.count), failedCount: 0,
                                  skippedCount: 0, notAttemptedCount: 0, stopped: nil)
    }

    func uninstallGoneApps(withContainers: Bool, token: CancellationToken) async throws -> FfiGoneApps {
        asked.append(withContainers)
        while holdsRereads, asked.count > 1, !token.isCancelled() { try await Task.sleep(for: .milliseconds(2)) }
        switch answer {
        case .success(let apps): return FfiGoneApps(listingId: "g1", apps: apps, unsure: unsure, unreadPlaces: [], unidentifiedApps: [], movable: withContainers,
                                                       expiresInSeconds: 900)
        case .failure(let error): throw error
        case .waitsForStop:
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(2)) }
            throw FfiError.Cancelled
        }
    }
}
