import Foundation
import TinyEngine

/// CA1: the days chosen in Settings reach every scan, draw the same idle line the core draws, and a result sorted by another number is discarded.
@MainActor enum CleanIdleDaysTests {
    private typealias T = CleanTests

    /// 2026-11-05 12:00 UTC, a whole second.
    private static let now = Date(timeIntervalSince1970: 1_793_880_000)
    private static let day: Int64 = 86_400
    private static func seconds(_ age: Int64) -> Int64 { Int64(now.timeIntervalSince1970) - age }

    static func run() async throws {
        try await everyScanCarriesTheChosenDays()
        try labelRuleDrawsCoresLine()
        try await aChangedNumberDiscardsTheResult()
        try await aRemovedProjectFolderDiscardsTheResult()
        try await theStoresChangeDiscardsTheResult()
        try await aChangedNumberForgetsTheLastScan()
        try await theAppReadsTheSettingsStore()
        try await aScreensScanAgainClearsTheChange()
        print(
            "PASS: 8 clean idle-day checks (a project folder removed since the scan discards its results, every scan passes 7, 14 or 30 and nothing else, the app's state reads the settings store, in use up to and including N days and idle after, a changed number discards the result in either direction and while a scan runs, the store's change reaches Clean, a changed number forgets the last-scan figure, a card screen's Scan again rescans every category scanned with the old number and clears the change)"
        )
    }

    private static func project(_ id: String, age: Int64) -> FfiCleanCandidate {
        T.candidate(id, path: "/p/\(id)/node_modules", evidence: [.manifestModified(file: "package.json", at: seconds(age)), .lastCommit(at: seconds(age + 5 * day))])
    }

    /// The build output Swift still sorts by the days: core gives the rest its answer (`FfiCleanOptions.quietWorktrees`).
    private static func environment(_ id: String, age: Int64) -> FfiCleanCandidate {
        T.candidate(id, path: "/p/\(id)/.venv", evidence: [.manifestModified(file: "pyproject.toml", at: seconds(age)), .venvMarker])
    }

    private static func make() async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        await engine.useCategories([T.category("node-modules", candidates: [project("p", age: 10 * day)]),
                                    T.category("rust-targets", candidates: [project("r", age: 10 * day)]),
                                    T.category("python-caches", candidates: [environment("e", age: 10 * day)])])
        return (clean, engine, cleanup)
    }

    private static func everyScanCarriesTheChosenDays() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        await clean.scan()?.value
        var options = await engine.requestedOptions
        try check(options.last?.buildOutputSafeDays == 7, "the default is 7")
        var expected = CleanState.options
        expected.categories = []
        expected.quietWorktrees = true
        expected.measureHeld = true
        expected.webAppProfiles = true
        expected.appContainers = true
        expected.everyPnpmStore = true
        expected.headlessChrome = true
        expected.usedSimulatorRuntimes = true
        expected.npxPackages = true
        try check(options.last == expected, "the other options are the ones the scan always had")
        var chosen = 14
        clean.buildOutputIdleDays = { chosen }
        for days in [7, 14, 30] {
            chosen = days
            await clean.scan()?.value
            await clean.startScan(request: ["node-modules"])?.value
            options = await engine.requestedOptions
            try check(options.suffix(2).allSatisfy { $0.buildOutputSafeDays == UInt64(days) }, "a full and a scoped scan pass \(days)")
        }
        for refused in [0, 6, 10, -7, 365] {
            chosen = refused
            await clean.scan()?.value
            options = await engine.requestedOptions
            try check(options.last?.buildOutputSafeDays == 7, "\(refused) never reaches core: 7 goes instead")
        }
    }

    private static func labelRuleDrawsCoresLine() throws {
        let category = T.category("python-caches", candidates: [])
        for days in [7, 14, 30] {
            let line = Int64(days) * day
            func fact(_ age: Int64) -> String {
                CleanReviewPanesModel.fact(of: environment("x", age: age), in: category, now: now, idleDays: days)
            }
            try check(fact(line - 1).hasPrefix("In use"), "\(days) days less a second is in use")
            try check(fact(line).hasPrefix("In use"), "exactly \(days) days is still in use, as core says: \(fact(line))")
            try check(fact(line + 1) == "Idle for \(days) days", "\(days) days and a second is idle: \(fact(line + 1))")
            try check(fact(line + day) == "Idle for \(days + 1) days", "\(days + 1) days is idle")
            try check(fact(-day).hasPrefix("In use"), "a date in the future is in use")
        }
        try check(CleanReviewPanesModel.fact(of: environment("x", age: 10 * day), in: category, now: now, idleDays: 7) == "Idle for 10 days"
                  && CleanReviewPanesModel.fact(of: environment("x", age: 10 * day), in: category, now: now, idleDays: 14).hasPrefix("In use"),
                  "the same project is idle at 7 and in use at 14")
    }

    /// Taking a folder off the project folders lets nothing found in it be cleaned; adding one changes no result.
    private static func aRemovedProjectFolderDiscardsTheResult() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        var folders = ["/u/Desktop/work"]
        clean.projectFolders = { folders }
        await clean.scan()?.value
        let started = clean.selection
        try check(!started.isEmpty && clean.lastScan != nil, "a first scan ticks")
        folders.append("/u/other")
        clean.idleDaysChanged()
        try check(clean.error == nil && clean.canReview, "an added folder discards nothing")
        folders = ["/u/other"]
        clean.idleDaysChanged()
        try check(clean.selection.isEmpty && clean.error?.needsRescan == true && !clean.canReview && clean.requestPreview() == nil, "a removed one does")
        folders = ["/u/Desktop/work", "/u/other"]
        clean.idleDaysChanged()
        try check(clean.error?.needsRescan == true && clean.selection.isEmpty, "adding it back does not undo that")
        clean.toggle(category: "user-caches")
        clean.idleDaysChanged()
        try check(!clean.canReview && clean.selection.isEmpty, "nor does the end of a scan that failed")
        await clean.scan(categoryIDs: ["user-caches"])?.value
        try check(clean.error == nil && clean.staleIdleDayIDs.isEmpty, "any scan reads everything again without it")
        try check(clean.selection == started, "and starts every group anew, none as if the person cleared it: \(clean.selection.sorted())")
        folders = ["/u/Desktop/work", "/u/other", "/u/new"]
        clean.idleDaysChanged()
        folders.removeLast()
        clean.projectFolderRemoved()
        try check(clean.lastScan != nil && clean.error == nil, "a folder added and removed with no scan between changes nothing")
        folders = []
        clean.projectFolderRemoved()
        try check(clean.lastScan == nil, "the kept figure held it too")
        let (partly, _, end) = await make()
        defer { end() }
        await partly.scan()?.value
        let kept = partly.lastScan
        try check(kept != nil, "a scan of an earlier session")
        let name = "tinysift-removed-folder-" + UUID().uuidString, defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        kept?.save(to: defaults)
        let later = CleanState(engine: FakeCleanEngine(), actions: partly.actions, defaults: defaults, now: { now })
        await later.scan(categoryIDs: ["user-logs"])?.value
        try check(later.lastScan != nil, "a scan of one category keeps it")
        later.projectFolderRemoved()
        try check(later.lastScan == nil, "it may count the folder, whatever this session scanned")
    }

    /// CA1: a result sorted by another number is never cleanable, whichever way the number moves.
    private static func aChangedNumberDiscardsTheResult() async throws {
        func fact(_ clean: CleanState) -> String? { CleanReviewPanesModel(clean: clean, screen: .developer).items(in: "python-caches").first?.fact }
        for (scanned, later) in [(7, 30), (30, 7)] {
            let (clean, _, cleanup) = await make()
            defer { cleanup() }
            var chosen = scanned
            clean.buildOutputIdleDays = { chosen }
            await clean.scan()?.value
            try check(!clean.selection.isEmpty && clean.canReview && clean.canChangeIdleDays, "scanned at \(scanned): something is ticked and the row is open")
            clean.idleDaysChanged()
            try check(clean.error == nil && !clean.selection.isEmpty, "the same number discards nothing")
            chosen = later
            clean.idleDaysChanged()
            try check(clean.selection.isEmpty && clean.selectedCandidates.isEmpty, "moving \(scanned) to \(later) leaves no item of the old result selected")
            try check(clean.phase == .ready && clean.error?.needsRescan == true, "and the state asks for a scan")
            try check(!clean.canReview && !clean.canConfirmPreview && clean.requestPreview() == nil && clean.preview == nil, "nothing of it can be reviewed or cleaned")
            clean.toggle(category: "node-modules")
            try check(!clean.canReview && clean.requestPreview() == nil, "a tick that still lands on the old rows cannot be cleaned either")
            await clean.scan()?.value
            try check(clean.error == nil && clean.canReview && clean.idleDays(for: "node-modules") == later,
                      "a new scan applies \(later) and Clean works again")
            if later == 30 { try check(fact(clean)?.hasPrefix("In use") == true, "at 30 the 10-day-old project is in use") }
        }
        // A number moved while a scan runs (only `Reset…` can) is answered when the scan ends; the row itself is off meanwhile.
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        var chosen = 7
        clean.buildOutputIdleDays = { chosen }
        let scan = clean.scan()
        try check(!clean.canChangeIdleDays, "the row is off while a scan runs")
        chosen = 30
        clean.idleDaysChanged()
        try check(clean.phase == .scanning, "a change during a scan does nothing at once")
        await scan?.value
        try check(clean.selection.isEmpty && clean.error?.needsRescan == true && !clean.canReview, "the result of that scan is discarded when it ends")
        // No result, nothing to discard.
        let (empty, _, emptyCleanup) = await make()
        defer { emptyCleanup() }
        empty.idleDaysChanged()
        try check(empty.phase == .idle && empty.error == nil && empty.canChangeIdleDays, "with no result a change does nothing")
    }

    /// The wiring `AppState` makes: the store's change reaches Clean's results, and `Reset…` is a change too.
    private static func theStoresChangeDiscardsTheResult() async throws {
        let name = "tinysift-idle-days-discard-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let engine = FakeCleanEngine()
        await engine.useCategories([T.category("node-modules", candidates: [project("p", age: 10 * day)])])
        let settings = AppSettings(defaults: defaults)
        let app = AppState(cleanEngine: engine, cleanDefaults: defaults, now: { now }, settings: settings)
        func settle(_ done: () -> Bool) async { for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) } }
        // 7 to 30 by the row, then 30 back to 7 by `Reset…`: each moves the number Clean's result was scanned with.
        for (start, change) in [(7, { settings.buildOutputIdleDays = 30 }), (30, { settings.reset() })] {
            settings.buildOutputIdleDays = start
            await app.clean.scan()?.value
            try check(!app.clean.selection.isEmpty && app.clean.error == nil, "a result is held, scanned at \(start)")
            change()
            await settle { app.clean.error != nil }
            try check(app.clean.selection.isEmpty && app.clean.error?.needsRescan == true && !app.clean.canReview,
                      "the store's change from \(start) reaches Clean without any view")
        }
    }

    /// CA1: the last-scan figure (kept across launches) was computed under one number, so a real change of the number forgets it.
    private static func aChangedNumberForgetsTheLastScan() async throws {
        let name = "tinysift-idle-days-lastscan-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let engine = FakeCleanEngine()
        await engine.useCategories([T.category("node-modules", candidates: [project("p", age: 10 * day)])])
        let settings = AppSettings(defaults: defaults)
        func settle(_ done: () -> Bool) async { for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) } }
        func relaunch() -> AppState { AppState(cleanEngine: engine, cleanDefaults: defaults, now: { now }, settings: settings) }

        var app = relaunch()
        await app.clean.scan()?.value
        try check(app.clean.lastScan != nil && CleanLastScan.load(from: defaults) != nil, "a scan leaves its figure, in memory and saved")
        await app.clean.scan()?.value
        settings.buildOutputIdleDays = 7
        try await Task.sleep(for: .milliseconds(50))
        try check(app.clean.lastScan != nil, "a scan that finishes with the number unchanged keeps its figure")

        settings.buildOutputIdleDays = 30
        await settle { app.clean.lastScan == nil }
        try check(app.clean.lastScan == nil && CleanLastScan.load(from: defaults) == nil && relaunch().clean.lastScan == nil,
                  "with a result held, a change forgets the figure, and a new state on the same defaults loads none")

        // After a relaunch nothing is held, but the saved figure is still there to forget.
        settings.buildOutputIdleDays = 7
        await settle { settings.buildOutputIdleDays == 7 }
        CleanLastScan(bytes: 9, isLowerBound: false, finishedAt: now).save(to: defaults)
        app = relaunch()
        try check(app.clean.discovery == nil && app.clean.lastScan != nil, "a relaunch holds no result but loads the saved figure")
        settings.buildOutputIdleDays = 14
        await settle { app.clean.lastScan == nil }
        try check(app.clean.lastScan == nil && CleanLastScan.load(from: defaults) == nil, "with no result held, a change forgets the saved figure too")

        // `Reset…` is a change like any other.
        await app.clean.scan()?.value
        try check(app.clean.lastScan != nil, "a scan at 14 leaves a figure")
        settings.reset()
        await settle { app.clean.lastScan == nil }
        try check(app.clean.lastScan == nil && CleanLastScan.load(from: defaults) == nil, "`Reset…` moving the number forgets the figure")

        // A scan under way when the number moves: the figure it writes under the old number does not survive it.
        let inner = "tinysift-idle-days-midscan-" + UUID().uuidString
        let store = UserDefaults(suiteName: inner)!
        defer { store.removePersistentDomain(forName: inner) }
        let (running, runningEngine, _, runningCleanup) = T.make(now: { now }, defaults: store)
        defer { runningCleanup() }
        await runningEngine.useCategories([T.category("node-modules", candidates: [project("p", age: 10 * day)])])
        let scan = running.scan()
        running.idleDaysSettingChanged()
        await scan?.value
        try check(running.lastScan == nil && CleanLastScan.load(from: store) == nil, "a scan under way when the number moves leaves no figure")
    }

    /// CA1 with the card screens: a screen's `Scan again` scans that screen only, yet a Smart Clean scan stamped every screen with the old
    /// number. The press must also rescan those, or its own finish raises the change again and wipes the ticks it just set.
    private static func aScreensScanAgainClearsTheChange() async throws {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        defer { cleanup() }
        clean.overlapPartners = [:]
        await engine.useCategories([T.category("user-caches", candidates: [T.candidate("c", path: "/c/one")]),
                                    T.category("node-modules", candidates: [project("p", age: 10 * day)])])
        var chosen = 7
        clean.buildOutputIdleDays = { chosen }
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.error == nil && !clean.selection.isEmpty, "Smart Clean's scan at 7 holds a result")
        chosen = 14
        clean.idleDaysSettingChanged()
        try check(clean.error?.needsRescan == true, "the change asks for a scan")
        await clean.scanAll(screen: .developer)?.value
        let asked = Set(await engine.requestedOptions.last?.categories ?? [])
        try check(asked.isSuperset(of: ["user-caches", "node-modules"]), "the Developer screen's Scan again also asks for Caches, scanned at 7: \(asked.sorted())")
        try check(clean.error == nil && clean.idleDays(for: "user-caches") == 14 && clean.idleDays(for: "node-modules") == 14,
                  "the press clears the change and every result carries 14: \(clean.error?.message ?? "no error")")
        try check(!clean.selection.isEmpty && clean.canReview, "the ticks it set survive its own finish")
        await clean.scan(screen: .developer, requesting: ["node-modules"])?.value
        let later = await engine.requestedOptions.last?.categories ?? []
        try check(later == ["node-modules"], "with nothing stale a scan asks for what it was asked: \(later)")
    }

    /// The wiring `AppState` makes: a scan reads the store it was given, and a value the store refuses leaves the last one in force.
    private static func theAppReadsTheSettingsStore() async throws {
        let name = "tinysift-idle-days-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let engine = FakeCleanEngine()
        await engine.useCategories([T.category("node-modules", candidates: [project("p", age: 10 * day)])])
        let settings = AppSettings(defaults: defaults)
        let app = AppState(cleanEngine: engine, cleanDefaults: defaults, now: { now }, settings: settings)
        await app.clean.scan()?.value
        var sent = await engine.requestedOptions.last?.buildOutputSafeDays
        try check(sent == 7, "the store's default is 7")
        for days in [14, 30] {
            settings.buildOutputIdleDays = days
            await app.clean.scan()?.value
            sent = await engine.requestedOptions.last?.buildOutputSafeDays
            try check(sent == UInt64(days), "the store at \(days) reaches the scan")
        }
        settings.buildOutputIdleDays = 10
        await app.clean.scan()?.value
        sent = await engine.requestedOptions.last?.buildOutputSafeDays
        try check(
            settings.buildOutputIdleDays == 30 && sent == 30,
            "10 days is refused by the store and 30 still goes out")
    }
}
