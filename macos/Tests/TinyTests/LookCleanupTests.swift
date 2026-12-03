import Foundation
import TinyEngine

/// Overview's Cleanup card (NL-F14, NL-F60 to NL-F66; AC-O4, AC-G6): its states, the one
/// figure "found" means on the screen, the scan's running figure, and that deriving the card never writes Smart Clean's state. Runs
/// against `FakeCleanEngine`; nothing is removed.
@MainActor enum LookCleanupTests {
    private typealias T = CleanTests

    static func run() async throws {
        try await statesFollowSmartClean()
        try await scanningCountsWhatCoreFound()
        try await theChipIsTheSidebarsFigure()
        try await derivingTheCardWritesNothing()
        try await aStoppedScanIsNoFailure()
        print("PASS: 5 Overview Cleanup checks (states, scanning figure so far, chip = sidebar after a scan and a relaunch, read-only, a stopped scan in Smart Clean's words and no failure)")
    }

    static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 900_000_000, path: "/c/a/one")]),
            T.category("browser-caches", candidates: [T.candidate("bc-1", size: 400_000_000, path: "/c/b/one")]),
            T.category("user-logs", candidates: [T.candidate("lg-1", size: 300_000_000, path: "/l/one")]),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [T.candidate("trash-1", risk: .destructive, size: 200_000_000, path: "/u/.Trash")],
                       comesBack: .notRecoverable),
        ]
    }

    private static func cleanup(_ clean: CleanState, failed: Bool = false, stopped: String? = nil, lastScan: CleanLastScan? = nil,
                                now: Date = Date()) -> LookCleanup {
        LookCleanup(layout: SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis), status: SmartCleanStatus.of(clean),
                    phase: clean.phase, failed: failed, stopped: stopped, lastScan: lastScan, scan: clean.scanTracker, now: now)
    }

    private static func statesFollowSmartClean() async throws {
        let (clean, engine, _, done) = T.make()
        defer { done() }
        let now = Date()
        try check(cleanup(clean).state == .notScanned(lastScan: nil), "opening Overview never scans: not scanned")
        let recent = CleanLastScan(bytes: 1_800_000_000, isLowerBound: true, finishedAt: now.addingTimeInterval(-3 * 86_400))
        guard case .notScanned(let line?) = cleanup(clean, lastScan: recent, now: now).state, line.hasPrefix("Last scan found ") && line.contains(CleanCopy.bytes(1_800_000_000) + "+"), line.hasSuffix("3 days ago.")
        else { throw CheckFailure(message: "a recent last scan is named with its bound: \(cleanup(clean, lastScan: recent, now: now).state)") }
        let stale = CleanLastScan(bytes: 1_800_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-9 * 86_400))
        try check(cleanup(clean, lastScan: stale, now: now).state == .notScanned(lastScan: nil), "a week-old result is not offered")
        try check(cleanup(clean, failed: true).state == .failed, "a scan that did not finish says so")
        let discoveries = await engine.discoveryCount
        try check(discoveries == 0, "nothing above started a scan")
        await engine.useCategories([])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(cleanup(clean).state == .nothing, "a scan that found nothing: Nothing to clean")
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let found = LookCleanup(clean: clean, now: now)
        try check(found.state == .found, "found: the four largest groups")
        let smartClean = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        // Every build draws look v2's Overview since 0.10.0: the rows are Smart Clean's ticked categories (owner item 8).
        let shown = smartClean.cards.filter { $0.availableBytes > 0 }
        try check(found.rows.map(\.id) == LookCleanup.tickedRows(cards: shown).map(\.id), "the ticked categories: \(found.rows.map(\.name))")
        for row in found.rows {
            try check(row.figure.text == smartClean.cards.first { $0.id == row.id }?.figure, "\(row.name) reads Smart Clean's own figure")
        }
        try check(LookCleanup.buttonTitle == "Review in Smart Clean", "one button, to Smart Clean")
    }

    /// NL-F61: `startScan` empties the discovery until the scan ends, so a figure summed from the cards reads zero for the whole scan;
    /// the card reads core's running figure, the one Smart Clean counts up.
    private static func scanningCountsWhatCoreFound() async throws {
        let (clean, engine, _, done) = T.make()
        defer { done() }
        await engine.useCategories(universe())
        await engine.holdDiscovery()
        let task = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        guard let operation = clean.operation else { throw CheckFailure(message: "a scan runs") }
        try check(LookCleanup(clean: clean, now: Date()).state == .scanning(soFar: CleanFigure.sizeText(0)), "before core reports: nothing yet")
        clean.receive(FfiProgress(operation: "scan", completed: 9, total: 37, message: "Browser caches", foundBytes: 1_200_000_000,
                                  category: "user-caches", currentCategory: "browser-caches"), for: operation)
        try check(clean.categories.isEmpty, "the discovery is empty while the scan runs")
        let card = LookCleanup(clean: clean, now: Date())
        try check(card.state == .scanning(soFar: CleanFigure.sizeText(1_200_000_000)), "the figure so far is core's: \(card.state)")
        try check(SmartCleanScanFigures(tracker: clean.scanTracker, startedAt: Date(), now: Date()).found == CleanFigure.sizeText(1_200_000_000),
                  "the same figure Smart Clean's scanning hero shows")
        await engine.releaseDiscovery()
        await task?.value
    }

    /// The chip, the sidebar's Smart Clean item and Smart Clean's round button say the same figure for a scan, after the scan and
    /// after a relaunch; the rows stay each card's own figure.
    private static func theChipIsTheSidebarsFigure() async throws {
        let engine = FakeCleanEngine()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-look-cleanup-\(UUID().uuidString)")
        let suite = "tinysift-look-cleanup"
        let defaults = try unwrap(UserDefaults(suiteName: suite), "defaults")
        defaults.removePersistentDomain(forName: suite)
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        await engine.useCategories(universe())
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let found = LookCleanup(clean: state.clean, now: Date())
        let sidebar = state.sidebarOutcome(of: state.cleanRow)?.words
        try check(found.state == .found && found.found != nil, "found, with a chip")
        try check(found.found == sidebar, "the chip is the sidebar's figure: \(found.found ?? "nil") vs \(sidebar ?? "nil")")
        let button = state.clean.roundButtonFigure(by: state.clean.selection, basis: state.clean.cachedHeadroomBasis)
        try check(state.clean.lastScan?.bytes == button.bytes, "and Smart Clean's round button's")
        let allCards = SmartCleanCards.make(clean: state.clean, basis: state.clean.cachedHeadroomBasis).cards.reduce(UInt64(0)) { $0 + $1.availableBytes }
        try check(button.bytes < allCards, "the fixture tells the two apart: Trash starts unticked, so the sum of every card is larger")
        state.stop()
        // A relaunch: no scan this session, the saved result.
        let relaunched = AppState(cleanEngine: FakeCleanEngine(), markerDirectory: directory, cleanDefaults: defaults)
        let kept = LookCleanup(clean: relaunched.clean, now: Date())
        let words = try unwrap(relaunched.sidebarOutcome(of: relaunched.cleanRow)?.words, "the sidebar's figure after a relaunch")
        guard case .notScanned(let line?) = kept.state else { throw CheckFailure(message: "after a relaunch: the last scan, \(kept.state)") }
        try check(line.hasPrefix("Last scan found \(words), "), "the last-scan line says the sidebar's figure: \(line)")
        try check(kept.found == words && words == found.found, "one figure for found before and after the relaunch")
        relaunched.stop()
    }

    /// AC-G6, NL-F60: deriving the card the way the window does changes nothing on Smart Clean, in every state: no scan, no tick, no
    /// scope, no preview, no clean. (`test-native.sh` keeps the card's files from calling any of `CleanState`'s functions.)
    private static func derivingTheCardWritesNothing() async throws {
        let (clean, engine, _, done) = T.make()
        defer { done() }
        func observe() async -> String {
            let calls = await engine.callLog, executed = await engine.executed, previews = await engine.previewRequests
            return "\(calls) \(executed) \(previews) \(clean.phase) \(clean.selection.sorted()) \(clean.selectionVersion) \(clean.discoveryVersion) "
                + "\(clean.cleanScope.map { $0.sorted() } ?? []) \(clean.reviewing) \(clean.lastScan.map(\.bytes) ?? 0) \(String(describing: clean.scopeLedger))"
        }
        func derive(_ label: String) async throws {
            let before = await observe()
            let card = LookCleanup(clean: clean, now: Date())
            _ = LookCleanup(clean: clean, now: Date().addingTimeInterval(86_400))
            let fields = Set(Mirror(reflecting: card).children.compactMap(\.label))
            try check(fields == ["state", "rows", "found"], "\(label): the card holds no selection, figure to clean or action: \(fields.sorted())")
            let after = await observe()
            try check(before == after, "\(label): deriving the card changed Smart Clean:\n\(before)\n\(after)")
        }
        try await derive("not scanned")
        await engine.useCategories(universe())
        await engine.holdDiscovery()
        let task = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        // The scan reaches the engine on its own task; wait until it is held there, so the snapshot before and after sees one state.
        for _ in 0..<200 where await engine.callLog.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try await derive("scanning")
        await engine.releaseDiscovery()
        await task?.value
        try await derive("found")
        let executed = await engine.executed, previews = await engine.previewRequests
        try check(executed.isEmpty && previews.isEmpty, "no preview and no cleanup ran")
        await engine.failDiscover(with: .Io(detail: "fixture"))
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try await derive("failed")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }
    /// The user stops a scan: Smart Clean says `Scan stopped. Nothing was changed.` and the sidebar's Smart Clean item shows no failure
    /// and keeps the last figure. Overview's card says the same, in the same words, with the last scan's line; only a scan that really
    /// failed reads as one on all three.
    private static func aStoppedScanIsNoFailure() async throws {
        let engine = FakeCleanEngine()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-look-cleanup-stop-\(UUID().uuidString)")
        let suite = "tinysift-look-cleanup-stop"
        let defaults = try unwrap(UserDefaults(suiteName: suite), "defaults")
        defaults.removePersistentDomain(forName: suite)
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        // A scan on an earlier launch left its figure; this launch's scan is stopped before it ends.
        await engine.useCategories(universe())
        let saved = CleanLastScan(bytes: 2_400_000_000, isLowerBound: true, finishedAt: Date().addingTimeInterval(-3_600))
        saved.save(to: defaults)
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        defer { state.stop() }
        await engine.holdDiscovery()
        let task = state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        await engine.failDiscover(with: .Cancelled)
        await engine.releaseDiscovery()
        await task?.value
        try check(state.clean.scanCancelled && state.clean.phase == .idle, "the scan was stopped before it found anything")
        let smartClean = try unwrap(state.clean.error?.message, "Smart Clean's notice line")
        try check(smartClean == "Scan stopped. Nothing was changed.", "Smart Clean's words for a stop: \(smartClean)")
        let sidebar = state.sidebarOutcome(of: state.cleanRow)
        try check(sidebar?.failed == false, "the sidebar shows no failure for a stop")
        let words = try unwrap(sidebar?.words, "the sidebar keeps the last figure")
        let card = LookCleanup(clean: state.clean, now: Date())
        guard case .stopped(let message, let line?) = card.state else { throw CheckFailure(message: "Overview reads a stop as \(card.state)") }
        try check(message == smartClean, "Overview says Smart Clean's words: \(message)")
        try check(line.hasPrefix("Last scan found \(words), "), "and the last scan as the sidebar shows it: \(line)")
        try check(card.state != .failed && card.found == words, "no failure on the card, one figure for found")

        // A scan that fails is a failure on the card and in the sidebar alike.
        await engine.failDiscover(with: .Busy)
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(!state.clean.scanCancelled && LookCleanup(clean: state.clean, now: Date()).state == .failed, "a failed scan reads as one")
        try check(state.sidebarOutcome(of: state.cleanRow)?.failed == true, "the sidebar shows the failure too")
        try check(cleanup(state.clean, stopped: smartClean).state == .stopped(message: smartClean, lastScan: nil), "a stop without a recent scan: the words alone")
    }
}
