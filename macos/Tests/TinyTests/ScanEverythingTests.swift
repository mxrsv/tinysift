import Foundation
import TinyEngine

/// `Scan Everything` (spec 2026-12-13-widget-board, D285 to D288): one total with a shared path counted once, the tools' scans in turn, Stop, and the
/// sheet's words. The runs use scripted sources, and `FakeCleanEngine` where the app's state is needed: nothing here reads this Mac's files.
@MainActor enum ScanEverythingTests {
    static func run() async throws {
        defer { ScanEverythingSwitch.override = nil }
        ScanEverythingSwitch.override = true
        try aSharedFileCountsOnce()
        try aFolderCountsWithoutWhatIsAlreadyCounted()
        try aToolNeverLosesMoreThanItHolds()
        try theTwoCardsAddUp()
        try onlyTheScansOwnTicksAreCalledSafe()
        try theRunningRowsSayWhereEachToolStands()
        try await theScansRunInTurn()
        try await stopKeepsWhatFinished()
        try await aScanAlreadyRunningIsWaitedFor()
        try await theFirstPressAsksBeforeItScans()
        try await stopEndsSmartCleansScan()
        try offInAReleaseNothingOpens()
        print("PASS: 12 scan everything checks (a shared file counts once, folders, a tool's own figure is the most taken off, the cards add up, "
              + "what is called safe, the running rows, the order, Stop, a scan already running, the first scan's question, Smart Clean's Stop, the switch)")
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
        let sheet = BoardEverythingSheet.results(totals, missing: [.browsers: BoardEverythingSheet.didNotFinish], safe: true, finishedAt: now, now: now)
        let shown = try results(sheet)
        try check(sheet.caption == "scanned just now" && shown.total == CleanFigure.sizeText(57 * gb), "\(sheet)")
        try check(shown.rows.map(\.name) == ["Projects", "Large Files", "Smart Clean, not ticked", "Browsers"],
                  "largest first, then what has no size; a tool that found nothing is left out: \(shown.rows)")
        try check(shown.rows.last?.words == "Did not finish", "and why")
        let empty = try results(.results(ScanEverythingTotals([found(.projects, [])]), missing: [:], safe: true, finishedAt: now, now: now))
        try check(empty.total == nil && empty.rows.isEmpty && empty.ticked == nil && empty.toCheck == nil, "nothing found: \(empty)")
    }

    private static func onlyTheScansOwnTicksAreCalledSafe() throws {
        let totals = ScanEverythingTotals([found(.smartClean, [("/c", 900)], ticked: 900), found(.largeFiles, [("/m", 100)])])
        try check(totals.found.last?.ticked == 0, "a tool with personal files ticks nothing")
        let shown = try results(.results(totals, missing: [:], safe: false, finishedAt: now, now: now))
        try check(!shown.safe && shown.ticked != nil && shown.rows.map(\.tool) == [.largeFiles],
                  "a person's own ticks keep their figure and lose the word: \(shown)")
    }

    private static func theRunningRowsSayWhereEachToolStands() throws {
        let sheet = BoardEverythingSheet.scanning(steps: [.smartClean: .done, .projects: .held, .largeFiles: .running, .duplicates: .waiting, .browsers: .waiting],
                                                  figures: [.smartClean: "8.7 GB"], place: "18,420 checked", stopping: false)
        guard case .scanning(let rows) = sheet.content else { throw CheckFailure(message: "no rows: \(sheet)") }
        try check(sheet.caption == "scanning · 1 of 5 done", sheet.caption)
        try check(rows.map(\.detail) == ["Caches, logs, downloaded packages", "Another operation was running", "18,420 checked", "Next", "Waiting"],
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
        var holding: ScanEverythingTool?

        var sources: [ScanEverythingTool: ScanEverythingState.Source] {
            var made: [ScanEverythingTool: ScanEverythingState.Source] = [:]
            for tool in ScanEverythingTool.allCases {
                made[tool] = ScanEverythingState.Source(
                    isScanning: { self.scanning.contains(tool) },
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
                    finished: { !self.fails.contains(tool) })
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

    // MARK: The app's state

    private static func theFirstPressAsksBeforeItScans() async throws {
        let (state, engine, cleanup) = make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        state.openEverything()
        let log = await engine.callLog
        try check(state.boardSheet == .everything && state.boardScanAsks && state.everything.phase == .idle && log.isEmpty,
                  "the sheet opens on the question and nothing scans: \(log)")
    }

    private static func stopEndsSmartCleansScan() async throws {
        let engine = FakeCleanEngine()
        await engine.holdDiscovery()
        await engine.stopHeldDiscoveryWhenCancelled()
        let (state, _, cleanup) = make(fullDisk: .observed("read"), engine: engine)
        defer { cleanup() }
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

    private static func offInAReleaseNothingOpens() throws {
        ScanEverythingSwitch.override = false
        defer { ScanEverythingSwitch.override = true }
        let (state, _, cleanup) = make(fullDisk: .observed("read"))
        defer { cleanup() }
        state.openEverything()
        try check(state.boardSheet == nil && state.everything.phase == .idle && state.scanEverything() == nil, "off, the button's action does nothing")
    }

    private static func make(fullDisk: PermissionObservation, engine: FakeCleanEngine = FakeCleanEngine()) -> (AppState, FakeCleanEngine, () -> Void) {
        let name = "tinysift-everything-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(fullDiskAccess: { fullDisk }, finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let state = AppState(cleanEngine: engine, markerDirectory: directory, permissions: permissions, cleanDefaults: defaults)
        return (state, engine, {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }
}
