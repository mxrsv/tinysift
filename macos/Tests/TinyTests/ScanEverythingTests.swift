import Foundation
import TinyEngine

/// `Scan Everything` (spec 2026-12-13-widget-board, D285 to D288): one total with a shared path counted once, the tools' scans in turn, Stop, and the
/// sheet's words. The runs use scripted sources, and `FakeCleanEngine` where the app's state is needed: nothing here reads this Mac's files.
@MainActor enum ScanEverythingTests {
    static func run() async throws {
        try aSharedFileCountsOnce()
        try aFolderCountsWithoutWhatIsAlreadyCounted()
        try aToolNeverLosesMoreThanItHolds()
        try theTwoCardsAddUp()
        try onlyTheScansOwnTicksAreCalledSafe()
        try await whatDoesNotComeBackIsNotCalledSafe()
        try theRunningRowsSayWhereEachToolStands()
        try await theScansRunInTurn()
        try await stopKeepsWhatFinished()
        try await aScanAlreadyRunningIsWaitedFor()
        try await aPartsScanIsNotTheTools()
        try await theFirstPressAsksBeforeItScans()
        try await stopEndsSmartCleansScan()
        try await aToolsOwnScanSpeaksForIt()
        try await stopCancelsOnlyAScan()
        try await aFolderScanEndsFirst()
        try await aFolderWithAScanStays()
        try whatCouldNotBeReadIsSaid()
        try await skippedOpenAppsAreSaid()
        try await openAppsJoinTheFigureOfItsTile()
        try await anOpenBrowserCountsOnce()
        try await aLateScanTakesNoSheetsPlace()
        try await smartCleansUnreadFolderIsSaid()
        print("PASS: 23 scan everything checks (a shared file counts once, folders, a tool's own figure is the most taken off, the cards add up, "
              + "what is called safe and what may not come back, the running rows, the order, Stop, a scan already running, a scan of one row only, the first scan's question, Smart Clean's Stop, a tool's own scan since, a Clean left alone, a folder's scan ends first, a folder kept while it scans, unread folders, open apps skipped, open apps counted as on the tile, an open browser once, a late scan over another sheet)")
    }

    private static func found(_ tool: ScanEverythingTool, _ items: [(String, UInt64)], bytes: UInt64? = nil, mark: CleanSizeMark = .exact,
                              ticked: UInt64 = 0) -> ScanEverythingFound {
        ScanEverythingFound(tool: tool, bytes: bytes ?? items.reduce(UInt64(0)) { $0 + $1.1 }, mark: mark, ticked: ticked,
                            items: items.map { ScanEverythingFound.Item(path: $0.0, bytes: $0.1) })
    }

    // MARK: One total

    private static func aSharedFileCountsOnce() throws {
        let totals = ScanEverythingTotals([found(.duplicates, [("/Users/me/Movies/b.mov", 200)]),
                                           found(.largeFiles, [("/Users/me/Movies/a.mov", 200), ("/Users/me/Movies/b.mov", 200)])])
        try check(totals.total == 400, "both copies are Large Files', so Duplicates adds nothing: \(totals)")
        try check(totals.shared == [.init(first: .largeFiles, second: .duplicates, bytes: 200)], "and the sheet can say where: \(totals.shared)")
        try check(BoardEverythingSheet.footnote(totals)?.hasSuffix(" is in both Large Files and Duplicates. The total counts it once.") == true,
                  "in words: \(BoardEverythingSheet.footnote(totals) ?? "nil")")
        let apart = ScanEverythingTotals([found(.largeFiles, [("/Users/me/a", 200)]), found(.duplicates, [("/Users/me/ab", 50)])])
        try check(apart.total == 250 && apart.shared.isEmpty && BoardEverythingSheet.footnote(apart) == nil,
                  "a name that only starts the same is another file: \(apart)")
    }

    private static func aFolderCountsWithoutWhatIsAlreadyCounted() throws {
        let inside = ScanEverythingTotals([found(.smartClean, [("/Users/me/Library/Caches/Chrome/", 1_000)]),
                                           found(.browsers, [("/Users/me/Library/Caches/Chrome/Default/Cache", 300)])])
        try check(inside.total == 1_000 && inside.sharedBytes == 300, "an item inside a counted folder adds nothing: \(inside)")
        let around = ScanEverythingTotals([found(.smartClean, [("/p/app/node_modules", 400), ("/p/app/dist", 100)]),
                                           found(.projects, [("/p/app", 900)]),
                                           found(.largeFiles, [("/p/app/clip.mov", 250)])])
        try check(around.total == 900, "a folder around counted items adds only the rest, and what is in it is counted with it: \(around)")
        try check(around.shared.map(\.bytes) == [500, 250] && around.shared.last?.first == .projects, "each overlap is named by who counted it: \(around.shared)")
        try check(BoardEverythingSheet.footnote(around)?.contains("in more than one of these") == true, "several overlaps are said as one")
        let same = ScanEverythingTotals([found(.projects, [("/p/app", 900), ("/p/app/packages/web", 100)], bytes: 1_000)])
        try check(same.total == 1_000 && same.shared.isEmpty, "one tool's own figure stands as its sheet says it")
    }

    private static func aToolNeverLosesMoreThanItHolds() throws {
        let totals = ScanEverythingTotals([found(.smartClean, [("/p/a", 500)]), found(.largeFiles, [("/p/a/x", 400)], bytes: 100)])
        try check(totals.total == 500 && totals.sharedBytes == 100, "\(totals)")
        let none = ScanEverythingTotals([])
        try check(none.total == 0 && none.toCheck == 0 && none.mark == .exact, "nothing found is zero")
        let floor = ScanEverythingTotals([found(.projects, [("/p/a", 5)]), found(.browsers, [("/p/b", 5)], mark: .atLeast)])
        try check(floor.mark == .atLeast, "a floor in one part makes the total a floor")
    }

    private static func results(_ sheet: BoardEverythingSheet) throws -> BoardEverythingSheet.Results {
        guard case .results(let results) = sheet.content else { throw CheckFailure(message: "the sheet shows no results: \(sheet)") }
        return results
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func theTwoCardsAddUp() throws {
        let gb: UInt64 = 1_000_000_000
        let totals = ScanEverythingTotals([found(.smartClean, [("/c", 9 * gb), ("/d/old.dmg", gb)], ticked: 9 * gb),
                                           found(.projects, [("/p", 45 * gb)]), found(.largeFiles, [("/d/old.dmg", gb), ("/m", 2 * gb)])])
        try check(totals.total == 57 * gb && totals.ticked == 9 * gb && totals.toCheck == 48 * gb, "\(totals)")
        let sheet = BoardEverythingSheet.results(totals, missing: [.browsers: BoardEverythingSheet.didNotFinish], ticks: .safe, finishedAt: now, now: now)
        let shown = try results(sheet)
        try check(sheet.caption == "scanned 4 of 5 · just now" && shown.total == CleanFigure.amount(57 * gb, mark: .atLeast), "\(sheet)")
        try check(shown.toCheck?.hasSuffix("+") == true && shown.ticked?.hasSuffix("+") == false && shown.notes == [BoardEverythingSheet.missingLine],
                  "a tool with no size leaves the total and what to check a floor, and it is said: \(shown)")
        try check(shown.rows.map(\.name) == ["Projects", "Large Files", "Smart Clean, not ticked", "Browsers"],
                  "largest first, then what has no size; a tool that found nothing is left out: \(shown.rows)")
        try check(shown.rows.last?.words == "Did not finish", "and why")
        let empty = try results(.results(ScanEverythingTotals([found(.projects, [])]), missing: [:], ticks: .safe, finishedAt: now, now: now))
        try check(empty.total == nil && empty.rows.isEmpty && empty.ticked == nil && empty.toCheck == nil && empty.notes.isEmpty, "nothing found: \(empty)")
    }

    private static func onlyTheScansOwnTicksAreCalledSafe() throws {
        let totals = ScanEverythingTotals([found(.smartClean, [("/c", 900)], ticked: 900), found(.largeFiles, [("/m", 100)])])
        try check(totals.found.last?.ticked == 0, "a tool with personal files ticks nothing")
        let shown = try results(.results(totals, missing: [:], ticks: .chosen, finishedAt: now, now: now))
        try check(shown.ticks == .chosen && shown.ticked != nil && shown.rows.map(\.tool) == [.largeFiles],
                  "a person's own ticks keep their figure and lose the word: \(shown)")
    }

    /// A scan also ticks what only a person brings back (old Codex releases): in the card that is not `Apps and tools make these again`.
    private static func whatDoesNotComeBackIsNotCalledSafe() async throws {
        let rig = make(fullDisk: .observed("read")), state = rig.state
        defer { rig.end() }
        let cache = CleanTests.category("user-caches", candidates: [CleanTests.candidate("uc-1", size: 100, path: "/c/uc-1")])
        let codex = CleanTests.category("codex-releases", candidates: [CleanTests.candidate("old", size: 50, path: "/c/old")], comesBack: .redownload)
        await rig.clean.useCategories([cache, codex])
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(state.clean.selection == ["uc-1", "old"] && state.smartCleanTicks == .scanned, "an old release does not: \(state.smartCleanTicks)")
        let ticks = BoardEverythingSheet.Ticks.scanned
        try check(ticks.title == BoardEverythingSheet.chosenTitle && ticks.line == BoardEverythingSheet.scannedLine, "and the card says so")
        state.clean.toggle(candidate: "old")
        try check(state.smartCleanTicks == .safe, "without it the caches are safe: \(state.smartCleanTicks)")
    }

    private static func theRunningRowsSayWhereEachToolStands() throws {
        let sheet = BoardEverythingSheet.scanning(steps: [.smartClean: .done, .projects: .held, .largeFiles: .running, .duplicates: .waiting, .browsers: .waiting],
                                                  figures: [.smartClean: "8.7 GB"], places: [.largeFiles: "18,420 checked"], stopping: false)
        guard case .scanning(let rows) = sheet.content else { throw CheckFailure(message: "no rows: \(sheet)") }
        try check(sheet.caption == "scanning · 1 of 5 done", sheet.caption)
        try check(rows.map(\.detail) == ["Caches, logs, downloaded packages", "Could not start", "18,420 checked", "Next", "Waiting"],
                  "\(rows.map(\.detail))")
        try check(rows.map(\.figure) == ["8.7 GB", nil, nil, nil, nil], "only a finished tool has a size: \(rows)")
        try check(BoardEverythingSheet.button(phase: .idle, ended: 0) == "Scan Everything"
                  && BoardEverythingSheet.button(phase: .running, ended: 2) == "Scanning · 2 of 5"
                  && BoardEverythingSheet.button(phase: .ended, ended: 5) == "Scan Results", "the top bar's button follows")
    }

    // MARK: The run

    /// Scripted tools: each logs its start, and one can hold until it is let go.
    @MainActor private final class Tools {
        var log: [String] = []
        var refuses: Set<ScanEverythingTool> = []
        var fails: Set<ScanEverythingTool> = []
        var scanning: Set<ScanEverythingTool> = []
        /// The scan in `scanning` looks at a part of the tool only.
        var partial: Set<ScanEverythingTool> = []
        var holding: ScanEverythingTool?
        /// The held tool's scan has ended, though its task goes on.
        var scanEnded = false

        var sources: [ScanEverythingTool: ScanEverythingState.Source] {
            var made: [ScanEverythingTool: ScanEverythingState.Source] = [:]
            for tool in ScanEverythingTool.allCases {
                made[tool] = ScanEverythingState.Source(
                    isScanning: { self.scanning.contains(tool) || (self.holding == tool && self.log.contains(tool.rawValue) && !self.scanEnded) },
                    start: {
                        guard !self.refuses.contains(tool) else { return nil }
                        self.log.append(tool.rawValue)
                        return Task { while self.holding == tool { try? await Task.sleep(for: .milliseconds(2)) } }
                    },
                    cancel: {
                        self.log.append("cancel \(tool.rawValue)")
                        self.fails.insert(tool)
                        self.holding = nil
                    },
                    finished: { !self.fails.contains(tool) },
                    scansAll: { !self.partial.contains(tool) })
            }
            return made
        }
    }

    private static func wait(_ what: String, until done: () -> Bool) async throws {
        for _ in 0..<500 where !done() { try? await Task.sleep(for: .milliseconds(2)) }
        try check(done(), what)
    }

    private static func theScansRunInTurn() async throws {
        let tools = Tools(), state = ScanEverythingState(now: { now })
        tools.refuses = [.projects]
        tools.fails = [.duplicates]
        let run = state.start(tools.sources)
        try check(state.phase == .running && state.start(tools.sources) == nil, "a second press starts nothing")
        await run?.value
        try check(tools.log == ["smartClean", "largeFiles", "duplicates", "browsers"], "in order, past one that cannot start: \(tools.log)")
        try check(state.steps == [.smartClean: .done, .projects: .held, .largeFiles: .done, .duplicates: .unfinished, .browsers: .done]
                  && state.phase == .ended && state.finishedAt == now && state.doneCount == 3, "\(state.steps)")
    }

    private static func stopKeepsWhatFinished() async throws {
        let tools = Tools(), state = ScanEverythingState()
        tools.holding = .projects
        let run = state.start(tools.sources)
        try await wait("Projects runs") { state.steps[.projects] == .running && tools.log.contains("projects") }
        state.stop()
        try check(state.stopping, "the sheet says it is stopping")
        await run?.value
        try check(tools.log == ["smartClean", "projects", "cancel projects"], "Stop ends the running scan and starts no other: \(tools.log)")
        try check(state.steps[.smartClean] == .done && state.steps[.projects] == .unfinished && state.steps[.browsers] == .unfinished
                  && !state.stopping && state.phase == .ended, "what finished stays: \(state.steps)")
    }

    private static func aScanAlreadyRunningIsWaitedFor() async throws {
        let tools = Tools(), state = ScanEverythingState(pace: .milliseconds(2))
        tools.scanning = [.smartClean]
        tools.holding = .projects
        let run = state.start(tools.sources)
        try await wait("Smart Clean's row runs") { state.steps[.smartClean] == .running }
        try check(tools.log.isEmpty, "its scan is not started twice: \(tools.log)")
        tools.scanning = []
        try await wait("Projects follows") { tools.log == ["projects"] }
        try check(state.steps[.smartClean] == .done, "and its result counts")
        state.stop()
        await run?.value
        let other = Tools(), second = ScanEverythingState(pace: .milliseconds(2))
        other.scanning = [.smartClean]
        let stopped = second.start(other.sources)
        try await wait("the other run waits") { second.steps[.smartClean] == .running }
        second.stop()
        await stopped?.value
        try check(other.log.isEmpty && other.scanning == [.smartClean], "Stop leaves alone a scan it did not start: \(other.log)")
    }

    /// Empty Trash scans the Trash row alone: this run waits for it, then scans the whole of Smart Clean.
    private static func aPartsScanIsNotTheTools() async throws {
        let tools = Tools(), state = ScanEverythingState(pace: .milliseconds(2))
        tools.scanning = [.smartClean]
        tools.partial = [.smartClean]
        let run = state.start(tools.sources)
        try await wait("Smart Clean's row runs") { state.steps[.smartClean] == .running }
        try check(tools.log.isEmpty, "the part's scan ends first: \(tools.log)")
        tools.scanning = []
        await run?.value
        try check(tools.log.first == "smartClean" && state.steps[.smartClean] == .done, "then the whole is scanned: \(tools.log)")

        let engine = FakeCleanEngine()
        await engine.holdDiscovery()
        let rig = make(fullDisk: .observed("read"), engine: engine), app = rig.state
        defer { rig.end() }
        let trash = app.clean.scan(categoryIDs: ["trash"])
        try check(trash != nil && app.clean.phase == .scanning, "the Trash row scans")
        let everything = app.scanEverything()
        try await wait("Smart Clean's turn") { app.everythingStep(.smartClean) == .running }
        await engine.releaseDiscovery()
        await trash?.value
        await everything?.value
        let whole = await engine.requestedOptions.contains { Set($0.categories).isSuperset(of: SmartCleanPlaces.scanSet) }
        try check(whole && app.everythingStep(.smartClean) == .done, "and Smart Clean's own places after it")
    }

    // MARK: The app's state

    private static func theFirstPressAsksBeforeItScans() async throws {
        let rig = make(fullDisk: .blocked("blocked")), state = rig.state
        defer { rig.end() }
        state.openEverything()
        let log = await rig.clean.callLog
        try check(state.boardSheet == .everything && state.boardScanAsks && state.everything.phase == .idle && log.isEmpty,
                  "the sheet opens on the question and nothing scans: \(log)")
    }

    private static func stopEndsSmartCleansScan() async throws {
        let engine = FakeCleanEngine()
        await engine.holdDiscovery()
        await engine.stopHeldDiscoveryWhenCancelled()
        let rig = make(fullDisk: .observed("read"), engine: engine), state = rig.state
        defer { rig.end() }
        state.openEverything()
        try await wait("Smart Clean scans") { state.clean.phase == .scanning }
        try check(state.boardSheet == .everything && state.everything.phase == .running, "the sheet shows the run")
        state.boardSheet = nil
        try check(state.everything.phase == .running && state.clean.phase == .scanning, "closing the sheet leaves it running")
        state.everything.stop()
        await engine.releaseDiscovery()
        try await wait("the run ends") { state.everything.phase == .ended }
        try check(state.clean.phase != .scanning && !state.projects.isScanning && !state.largeFiles.isScanning && !state.duplicates.isScanning,
                  "nothing scans after Stop")
        state.openEverything()
        try check(state.everything.phase == .ended && state.boardSheet == .everything, "the next press shows the results and scans nothing")
        let shown = try results(state.boardEverything(now: Date()))
        try check(shown.total == nil && shown.rows.count == 5 && shown.rows.allSatisfy { $0.words == "Did not finish" }, "\(shown)")
        state.boardFollow(.projects)
        try check(state.boardCrumb(now: Date()).map(\.name) == ["Everything"], "a row's sheet leads back")
    }

    /// The five scans end to end, then Large Files' own Scan Again: its row never keeps a figure its sheet no longer shows.
    private static func aToolsOwnScanSpeaksForIt() async throws {
        let rig = make(fullDisk: .observed("read")), state = rig.state
        defer { rig.end() }
        let film = "/Users/alice/Downloads/film.mov"
        await rig.largeFiles.use([FfiLargeFile(id: "l1-film", path: film, name: "film.mov", group: "installers", reason: "not changed for 90 days",
                                               freesBytes: 4_000_000_000, freesIsExact: true, matchedAppPath: nil)])
        await rig.duplicates.use([DuplicatesTests.Spec(id: "film", kind: "video", megabytes: 4_000, paths: ["/Users/alice/Movies/film.mov", film])])
        await state.scanEverything()?.value
        let steps = ScanEverythingTool.allCases.map { state.everythingStep($0) }
        try check(steps == Array(repeating: .done, count: 5), "all five finish: \(steps)")
        let sheet = try results(state.boardEverything(now: Date()))
        try check(sheet.footnote?.contains("both Large Files and Duplicates") == true, "the film counts once: \(sheet)")
        let again = state.largeFiles.scan(in: nil)
        try check(state.everythingStep(.largeFiles) == .running, "its own Scan Again shows as a scan")
        let during = try results(state.boardEverything(now: Date()))
        try check(during.rows.last?.words == "Scanning…", "with no size: \(during.rows)")
        state.largeFiles.cancel()
        // D289: Stop gives the earlier list back, and with it this run's own size.
        try check(state.everythingStep(.largeFiles) == .done && state.everythingFound(.largeFiles, items: false)?.bytes == 4_000_000_000,
                  "stopped, it has the size from before again, never 0 KB")
        await again?.value
        await state.largeFiles.scan(in: nil)?.value
        try check(state.everythingStep(.largeFiles) == .done, "and a scan that finishes counts again")
    }

    /// A tool whose scan has ended may be running a Clean the person confirmed: its Cancel would end that.
    private static func stopCancelsOnlyAScan() async throws {
        let tools = Tools(), state = ScanEverythingState()
        tools.holding = .projects
        tools.scanEnded = true
        let run = state.start(tools.sources)
        try await wait("Projects' task still goes on") { tools.log.contains("projects") }
        state.stop()
        tools.holding = nil
        await run?.value
        try check(tools.log == ["smartClean", "projects"] && state.steps[.projects] == .done && state.steps[.largeFiles] == .unfinished,
                  "nothing is cancelled and nothing else starts: \(tools.log) \(state.steps)")
    }

    /// Smart Clean scanning one folder: that scan ends, then the whole home's runs. Stop pressed in between starts none, and an earlier
    /// result does not pass for this run's.
    private static func aFolderScanEndsFirst() async throws {
        let engine = FakeFolderCleanEngine()
        let rig = make(fullDisk: .observed("read"), engine: engine.home, base: engine), state = rig.state
        defer { rig.end() }
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        for stops in [true, false] {
            await engine.folder.holdDiscovery()
            await engine.folder.stopHeldDiscoveryWhenCancelled()
            let folder = state.openSmartClean(folder: FolderScopeTests.folderPath, fromStorage: false)
            try check(folder != nil && state.smartCleanFolderScanning, "the folder scans")
            // Cancelled before it reaches core it would end at once, and nothing would be left to wait for.
            let reached = stops ? 1 : 2
            for _ in 0..<500 where await engine.roots.count < reached { try? await Task.sleep(for: .milliseconds(2)) }
            let roots = await engine.roots.count
            try check(roots == reached, "the folder's scan reaches core: \(roots)")
            let run = state.scanEverything()
            try await wait("Smart Clean's turn") { state.smartCleanFolder == nil }
            try check(state.everythingStep(.smartClean) == .running, "it waits for the folder's scan to end")
            if stops { state.everything.stop() }
            // The scan may be held only now: released until it has ended.
            while state.smartCleanFolderScanning {
                await engine.folder.releaseDiscovery()
                try await Task.sleep(for: .milliseconds(2))
            }
            await run?.value
            let scans = await engine.home.callLog.filter { $0 == "discover" }.count
            try check(state.everythingStep(.smartClean) == (stops ? .unfinished : .done), "stops \(stops): \(state.everythingStep(.smartClean))")
            try check(stops ? scans == 1 : scans >= 2, "stops \(stops): \(scans) whole-home scans")
        }
    }

    private static func aFolderWithAScanStays() async throws {
        let rig = make(fullDisk: .observed("read")), state = rig.state
        defer { rig.end() }
        let scan = state.openLargeFiles(folder: FolderScopeTests.folderPath, fromStorage: false)
        state.openFromEverything(.largeFiles)
        try check(state.largeFilesFolder?.files.isScanning == true, "a row leaves a folder's scan running")
        await scan?.value
        state.openFromEverything(.largeFiles)
        try check(state.largeFilesFolder == nil, "and shows the whole home once nothing stands in the folder")
    }

    /// A group that found something and could not read a folder: Smart Clean's own sheet warns, so this one does.
    private static func smartCleansUnreadFolderIsSaid() async throws {
        let rig = make(fullDisk: .observed("read")), state = rig.state
        defer { rig.end() }
        let read = CleanTests.category("user-caches", candidates: [CleanTests.candidate("uc-1", size: 100, path: "/c/uc-1")])
        var partly = read
        partly.unreadable = [FfiUnreadablePath(path: "/x", entries: 1, detail: "denied")]
        let refused = FfiRefusedPath(path: "/Users/alice/Library/Group Containers/group.net.acme/Library/Caches", reason: "it could not be read (denied)")
        let leftOut = CleanTests.category("group-caches", refused: [refused])
        let sandboxed = CleanTests.candidate("sb-1", risk: .review, size: 100, path: "/Users/alice/Library/Containers/com.acme.a/Data/Library/Caches/a")
        let mixed = CleanTests.category("sandbox-caches", candidates: [sandboxed],
                                        refused: [FfiRefusedPath(path: "/Users/alice/Library/Containers/com.acme.b/Data/Library/Caches", reason: "no process list")])
        var unsure = read, recent = read
        unsure.locked = [FfiLockedCache(path: "/c/store", reason: .unknown(detail: "no list"), sizeBytes: 50)]
        recent.locked = [FfiLockedCache(path: "/c/store", reason: .usedRecently, sizeBytes: 50)]
        let cases: [(String, [FfiCleanCategory], Bool, Bool)] = [
            ("a cache's safety check gave no answer", [unsure], true, true), ("a cache was used a moment ago", [recent], true, false),
            ("all of it was read", [read], true, false), ("a folder in it was not", [partly], true, true),
            ("an app's data was left out", [read, leftOut], true, true), ("an app's data was left out of a group with rows", [mixed], true, true),
            ("sandboxed apps were not scanned", [read], false, true)]
        for (what, categories, containers, unread) in cases {
            state.clean.readsContainers = { containers }
            await rig.clean.useCategories(categories)
            await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            try check(state.everythingFound(.smartClean, items: false)?.unread == unread, what)
        }
        for unchecked in [[], ["/Users/alice/film"]] {
            await rig.largeFiles.leaveUnchecked(unchecked)
            await state.largeFiles.scan(in: nil)?.value
            try check(state.everythingFound(.largeFiles, items: false)?.unread == !unchecked.isEmpty, "projects git could not check: \(unchecked)")
        }
    }

    /// `FoundMoreSwitch`: Smart Clean's figure is its tile's, open apps' caches included, so nothing says they were left out of it.
    private static func openAppsJoinTheFigureOfItsTile() async throws {
        FoundMoreSwitch.override = true
        defer { FoundMoreSwitch.override = nil }
        let rig = make(fullDisk: .observed("read")), state = rig.state
        defer { rig.end() }
        var caches = CleanTests.category("user-caches", candidates: [CleanTests.candidate("uc-1", size: 100, path: "/c/uc-1")])
        caches.held = [FfiHeldCache(path: "/c/Google", process: "Google Chrome", sizeBytes: 50)]
        var browsers = CleanTests.category("browser-caches")
        browsers.held = [FfiHeldCache(path: "/c/Google/Chrome", process: "Google Chrome", sizeBytes: 40)]
        let store = CleanTests.category("pnpm", desktop: .removeWithTool, candidates: [CleanTests.candidate("pn-1", size: 900, path: "/u/store")])
        await rig.clean.useCategories([caches, browsers, store])
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        guard let part = state.everythingFound(.smartClean, items: true) else { throw CheckFailure(message: "no figure") }
        try check(part.bytes == 150 && part.bytes == state.boardClean(now: Date()).foundBytes && part.ticked == 100, "the tile's figure: \(part)")
        try check(!part.skipsOpenApps && Set(part.items.map(\.path)) == ["/c/uc-1", "/c/Google", "/c/Google/Chrome"], "\(part)")
        try check(state.smartCleanTicks == .safe, "the scan's own ticks")
        state.clean.toggle(card: FoundMore.pnpmID)
        try check(state.smartCleanTicks == .chosen, "a store is ticked by the person alone")
        FoundMoreSwitch.override = false
        try check(state.everythingFound(.smartClean, items: false)?.skipsOpenApps == true, "off, they are skipped as before")
    }

    /// Browsers says what an open browser's caches hold with no path: Smart Clean counts the same folders, so the total takes them once.
    private static func anOpenBrowserCountsOnce() async throws {
        defer { FoundMoreSwitch.override = nil }
        let megabyte: UInt64 = 1_000_000
        for on in [true, false] {
            FoundMoreSwitch.override = on
            let rig = make(fullDisk: .observed("read"), browsers: BrowsersPageTests.report(chromeRunning: true)), state = rig.state
            defer { rig.end() }
            var browsers = CleanTests.category("browser-caches", status: .appRunning(app: "Google Chrome"))
            browsers.held = [FfiHeldCache(path: "/c/Google/Chrome", process: "Google Chrome", sizeBytes: 160 * megabyte)]
            await rig.clean.useCategories([CleanTests.category("npm", candidates: [CleanTests.candidate("npm-1", size: megabyte, path: "/u/.npm")]), browsers])
            await state.scanEverything()?.value
            let parts = [ScanEverythingTool.smartClean, .browsers].compactMap { state.everythingFound($0, items: true) }
            try check(parts.map(\.bytes) == [on ? 161 * megabyte : megabyte, 150 * megabyte], "switch \(on): \(parts)")
            let totals = ScanEverythingTotals(parts)
            try check(totals.total == (on ? 161 : 151) * megabyte && totals.sharedBytes == (on ? 150 * megabyte : 0), "switch \(on): \(totals)")
        }
    }

    /// Something open keeps its caches: the sheet says they were skipped, and no figure changes for it.
    private static func skippedOpenAppsAreSaid() async throws {
        let rig = make(fullDisk: .observed("read")), state = rig.state
        defer { rig.end() }
        let read = CleanTests.category("user-caches", candidates: [CleanTests.candidate("uc-1", size: 100, path: "/c/uc-1")])
        var partly = read
        partly.held = [FfiHeldCache(path: "/c/chrome", process: "Google Chrome", sizeBytes: 50)]
        var headless = read
        headless.locked = [FfiLockedCache(path: "/c/headless", reason: .headlessChromeRunning, sizeBytes: 50)]
        for (what, category, skips) in [("nothing is open", read, false), ("an app holds a folder", partly, true),
                                        ("headless Chrome runs over its folder", headless, true),
                                        ("an app holds the group", CleanTests.category("user-caches", status: .appRunning(app: "Google Chrome")), true)] {
            await rig.clean.useCategories([category])
            await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            let part = state.everythingFound(.smartClean, items: false)
            try check(part?.skipsOpenApps == skips && part?.mark == .exact, "\(what): \(String(describing: part))")
        }
        // Projects' own scan passes over Xcode's build files the same way.
        for (what, status, skips) in [("Xcode is closed", FfiCategoryStatus.found, false), ("Xcode is open", .appRunning(app: "Xcode"), true)] {
            await rig.clean.useCategories([CleanTests.category("xcode-derived", status: status)])
            await state.projects.scan()?.value
            let part = state.everythingFound(.projects, items: false)
            try check(part?.skipsOpenApps == skips && part?.mark == .exact, "\(what): \(String(describing: part))")
        }
        let empty = try results(.results(ScanEverythingTotals([ScanEverythingFound(tool: .smartClean, bytes: 0, skipsOpenApps: true)]), missing: [:],
                                         ticks: .safe, finishedAt: now, now: now))
        try check(empty.notes == [BoardEverythingSheet.openAppsLine] && empty.total == nil, "nothing found is not said without it")
    }

    /// Access observed long after the press starts the scan and leaves the sheet the person opened meanwhile.
    private static func aLateScanTakesNoSheetsPlace() async throws {
        let rig = make(fullDisk: .observed("read")), state = rig.state
        defer { rig.end() }
        state.boardSheet = .disk
        let scan = state.resumeScan(.everything)
        try check(scan != nil && state.boardSheet == .disk, "the open sheet stays")
        await scan?.value
        state.boardSheet = nil
        let again = state.resumeScan(.everything)
        try check(state.boardSheet == .everything, "with none open, it shows itself")
        await again?.value
    }

    private static func whatCouldNotBeReadIsSaid() throws {
        var part = found(.largeFiles, [("/m", 2_000_000_000)])
        part.unread = true
        let shown = try results(.results(ScanEverythingTotals([part]), missing: [:], ticks: .safe, finishedAt: now, now: now))
        try check(shown.notes == [BoardEverythingSheet.unreadLine] && shown.total?.hasSuffix("+") == true, "the total is a floor: \(shown)")
        let empty = try results(.results(ScanEverythingTotals([ScanEverythingFound(tool: .duplicates, bytes: 0, unread: true)]), missing: [:], ticks: .safe,
                                         finishedAt: now, now: now))
        try check(empty.notes == [BoardEverythingSheet.unreadLine] && empty.total == nil, "and nothing found is not said without it")
        let measuring = ScanEverythingTotals([found(.largeFiles, [("/m", 5)]), found(.projects, [], mark: .atLeast)])
        try check(measuring.mark == .atLeast, "worktrees with no size yet leave the total a floor")
        let sheet = BoardEverythingSheet.results(measuring, missing: [:], ticks: .safe, finishedAt: now, now: now)
        let whole = try results(sheet)
        try check(whole.notes == [BoardEverythingSheet.floorLine] && sheet.caption == "scanned just now", "a + is always explained: \(sheet)")
        let ceiling = ScanEverythingTotals([found(.smartClean, [("/c", 9)], mark: .upTo), found(.browsers, [("/b", 5)], mark: .atLeast)])
        let mixed = try results(.results(ceiling, missing: [:], ticks: .safe, finishedAt: now, now: now))
        try check(mixed.notes == [BoardEverythingSheet.floorLine], "a row's + is explained when the total reads about: \(mixed)")
        let hidden = ScanEverythingTotals([found(.smartClean, [("/c", 9)], mark: .upTo), found(.projects, [], mark: .atLeast)])
        let worded = try results(.results(hidden, missing: [:], ticks: .safe, finishedAt: now, now: now))
        try check(worded.notes == [BoardEverythingSheet.unknownLine], "no + is explained where none stands: \(worded)")
        // Smart Clean all ticked has no row, and an app that is open made only its found figure a floor.
        let rowless = ScanEverythingTotals([found(.smartClean, [("/c", 9)], mark: .atLeast, ticked: 9), found(.largeFiles, [("/b", 5)], mark: .upTo)])
        let about = try results(.results(rowless, missing: [:], ticks: .safe, finishedAt: now, now: now))
        try check(about.notes == [BoardEverythingSheet.unknownLine], "nor where the total reads about and no row has one: \(about)")
        let unsized = try results(.results(ScanEverythingTotals([found(.projects, [], mark: .atLeast)]), missing: [:], ticks: .safe, finishedAt: now, now: now))
        try check(unsized.total == nil && unsized.notes == [BoardEverythingSheet.unknownLine], "nothing found is not said flat while sizes are unknown: \(unsized)")
        let stopped = BoardEverythingSheet.results(ScanEverythingTotals([]), missing: [.smartClean: "", .projects: "", .largeFiles: "", .duplicates: "", .browsers: ""],
                                                   ticks: .safe, finishedAt: now, now: now)
        let none = try results(stopped)
        try check(none.noTotal == BoardEverythingSheet.nothingFinished && stopped.caption == "scanned 0 of 5 · just now", "no tool finished: \(stopped)")
        let some = try results(.results(ScanEverythingTotals([found(.smartClean, [])]), missing: [.browsers: ""], ticks: .safe, finishedAt: now, now: now))
        try check(some.total == nil && some.noTotal == BoardEverythingSheet.nothingYet, "one finished and found nothing: \(some)")
    }

    /// Every tool's engine is a fake: whatever Stop does, nothing here can scan this Mac.
    @MainActor private struct Rig {
        let state: AppState
        let clean: FakeCleanEngine
        let largeFiles: FakeLargeFilesEngine
        let duplicates: FakeDuplicatesEngine
        let end: () -> Void
    }

    private static func make(fullDisk: PermissionObservation, engine: FakeCleanEngine = FakeCleanEngine(), base: (any CleanEngine)? = nil,
                             browsers: FfiBrowsersReport = BrowsersPageTests.report()) -> Rig {
        let name = "tinysift-everything-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(fullDiskAccess: { fullDisk }, finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let largeFiles = FakeLargeFilesEngine(), duplicates = FakeDuplicatesEngine()
        let state = AppState(cleanEngine: base ?? engine, largeFilesEngine: largeFiles, duplicatesEngine: duplicates,
                             worktreeEngine: FakeWorktreeEngine(list: FfiWorktreeList(gitMissing: nil, repos: []), sizes: []),
                             browsersEngine: FakeBrowsersEngine(report: browsers), markerDirectory: directory,
                             permissions: permissions, cleanDefaults: defaults)
        state.browsers.safariData = { .observed("readable") }
        return Rig(state: state, clean: engine, largeFiles: largeFiles, duplicates: duplicates, end: {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }
}
