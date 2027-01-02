import Foundation
import TinyEngine

/// The lists kept across a relaunch (spec 2026-12-24-kept-lists-and-group-reasons, Part A; AC1 to AC6, AC9), over a temporary folder and
/// fake engines: nothing on this Mac is scanned, moved or cleaned.
@MainActor enum KeptListTests {
    private typealias T = CleanTests
    private typealias Screen = AppState.Screen
    private static let mb: UInt64 = 1_000_000

    static func run() async throws {
        try await xcodesBuildFilesKeepTheirOwnSize()
        try await everyToolsListComesBackAfterARelaunch()
        try await theKeptRowsStandWhileAScanRunsAndAfterItStopsOrFails()
        try await aStoppedFirstScanOfTheOtherToolsKeepsTheirLists()
        try await aStoppedRescanGivesAnOldListNoNewDate()
        try await aNewScanReplacesTheListAndAnEmptyOneDropsIt()
        try await staleDamagedAndForeignFilesAreDeleted()
        try await resetDeletesEveryListAndFigure()
        try await theFileHoldsOnlyWhatARowDrawsForThePersonAlone()
        try aProjectsRowCountsTheWorktreesItsFigureDoes()
        try theLargest500RowsStayInTheirOrder()
        try onlyAPathThatIsGoneIsLeftOut()
        try await aFigureWithNoListIsForgottenByAFailedScan()
        try await aLargeFilesRowNamesTheDayItsFileChanged()
        print("PASS: 14 kept list checks (Xcode's part of the Projects figure, a project's row counts its worktrees that are not locked, a stopped rescan gives an old list no new date, every tool's rows, order and figure after a relaunch with no engine called, the rows stand during a "
              + "scan and after a stop or a failure, a new scan replaces them and an empty one drops them, a stale, damaged or foreign file is "
              + "deleted, Reset deletes all and a later tick writes none back, the file's fields and its owner-only mode, the 500 largest in order, only a gone path is left out, "
              + "a figure with no list is forgotten by a failed scan, a Large Files row names the day its file changed)")
    }

    // MARK: Fixtures

    private final class Clock: @unchecked Sendable {
        var date = Date(timeIntervalSince1970: 1_800_000_000)
    }

    /// One Mac: its preferences and its folder outlive each `launch`, as they do the app.
    @MainActor private final class Rig {
        let suite = "tinysift-kept-lists-\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-kept-lists-\(UUID().uuidString)")
        let clock = Clock()
        let clean = FakeCleanEngine(), largeFiles = FakeLargeFilesEngine(), duplicates = FakeDuplicatesEngine()
        let browsers = FakeBrowsersEngine(report: BrowsersPageTests.report())
        let defaults: UserDefaults
        var store: KeptListStore { KeptListStore(directory: folder.appendingPathComponent(KeptListStore.folderName)) }

        init() { defaults = UserDefaults(suiteName: suite)! }

        func launch() -> AppState {
            let state = AppState(cleanEngine: clean, largeFilesEngine: largeFiles, duplicatesEngine: duplicates,
                                 worktreeEngine: FakeWorktreeEngine(list: FfiWorktreeList(gitMissing: nil, repos: []), sizes: []),
                                 browsersEngine: browsers, markerDirectory: folder.appendingPathComponent("markers"), cleanDefaults: defaults,
                                 now: { [clock] in clock.date }, settings: AppSettings(defaults: defaults))
            state.browsers.safariData = { .observed("readable") }
            state.keepLists(in: store)
            return state
        }

        func useEverything() async {
            await largeFiles.use([KeptListTests.file("old.dmg", "installers", 900), KeptListTests.file("talk.mov", "only_copy", 2_000, exact: false)])
            await duplicates.use([
                DuplicatesTests.Spec(id: "film", kind: "video", megabytes: 4_000, paths: ["/Users/alice/Movies/film.mov", "/Users/alice/Downloads/film.mov"]),
                DuplicatesTests.Spec(id: "scan", kind: "document", megabytes: 20, paths: ["/Users/alice/Documents/scan.pdf", "/Users/alice/Desktop/scan.pdf"]),
            ])
            await clean.useCategories(BrowsersPageTests.categories() + [
                T.category("node-modules", risk: .review, candidates: [T.candidate("s-node", risk: .review, size: 900 * KeptListTests.mb, path: "/Users/alice/Code/shop/node_modules")]),
            ])
            let output = FfiProjectOutput(candidateId: "s-node", path: "/Users/alice/Code/shop/node_modules", kind: "node_modules",
                                          sizeBytes: 900 * KeptListTests.mb, keptReason: nil, inUseBy: "node")
            await clean.useProjects([FfiProject(root: "/Users/alice/Code/shop", name: "shop", gitRoot: "/Users/alice/Code/shop", outputs: [output],
                                                totalBytes: output.sizeBytes, lastActivityAt: nil, activitySource: .commit, sleeping: true,
                                                activityProven: true, linkedWorktree: false)])
        }

        func scanEverything(_ state: AppState) async {
            await state.largeFiles.scan()?.value
            await state.duplicates.scan()?.value
            await state.projects.scan()?.value
            await state.browsers.scan()?.value
            state.recordFound()
        }

        func end() {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    nonisolated private static func file(_ name: String, _ group: String, _ megabytes: UInt64, exact: Bool = true) -> FfiLargeFile {
        FfiLargeFile(id: "l1-\(name)", path: "/Users/alice/Downloads/\(name)", name: name, group: group, reason: "not changed for 90 days",
                     freesBytes: megabytes * 1_000_000, freesIsExact: exact, matchedAppPath: nil)
    }

    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    // MARK: Checks

    /// AC1, AC2: the same rows, order and total in a new state over the same folder, which asked no engine for anything.
    private static func everyToolsListComesBackAfterARelaunch() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        let first = rig.launch()
        await rig.scanEverything(first)
        let calls = await rig.largeFiles.calls, compared = await rig.duplicates.calls, scans = await rig.browsers.scans
        rig.clock.date += 86_400
        let second = rig.launch()
        for screen in AppState.foundScreens {
            let before = try require(first.keptList(screen, now: rig.clock.date), "\(screen.rawValue) keeps its list")
            let after = try require(second.keptList(screen, now: rig.clock.date), "\(screen.rawValue) shows it after a relaunch")
            try check(before == after && !after.rows.isEmpty, "\(screen.rawValue): the same rows in the same order: \(after.rows)")
            let figure = try require(second.foundTotals[screen.rawValue], "\(screen.rawValue)'s figure")
            try check(after.rows.reduce(UInt64(0)) { $0 + $1.bytes } == figure.bytes && after.finishedAt == figure.finishedAt,
                      "\(screen.rawValue): the rows are the tile's figure: \(after.rows.map(\.bytes)) for \(figure.bytes)")
        }
        let files = try require(second.keptLists[Screen.largeFiles.rawValue], "Large Files' list")
        try check(files.sections().map(\.group) == ["Installers", "May be your only copy"] && files.rows.map(\.mark) == [.exact, .upTo],
                  "under the sheet's headings, a ceiling still marked: \(files.rows)")
        try check(KeptList.size(files.rows[1]).hasPrefix("up to"), "and written so: \(KeptList.size(files.rows[1]))")
        try check(second.keptLists[Screen.projects.rawValue]?.rows.first?.path == "/Users/alice/Code/shop", "a project's row is its folder")
        try check(first.projects.rows.first?.detail.contains("in use by node") == true
                  && second.keptLists[Screen.projects.rawValue]?.rows.first?.reason?.contains("in use") == false,
                  "what a process held during the scan is not kept as if it still were")
        let callsAfter = await rig.largeFiles.calls, comparedAfter = await rig.duplicates.calls, scansAfter = await rig.browsers.scans
        try check(callsAfter == calls && comparedAfter == compared && scansAfter == scans, "a kept list asks no engine for anything")
        try check(second.largeFiles.phase == .idle && second.duplicates.phase == .notScanned && second.projects.ticked.isEmpty,
                  "and leaves the pages unscanned, with nothing ticked")
    }

    /// AC3, D3: the rows and the figure stay while a new scan runs, and after one that was stopped or failed, across another relaunch too.
    private static func theKeptRowsStandWhileAScanRunsAndAfterItStopsOrFails() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        await rig.scanEverything(rig.launch())
        let state = rig.launch()
        let kept = try require(state.keptList(.largeFiles, now: rig.clock.date), "the kept list")
        for error in [FfiError.Cancelled, FfiError.Operation(detail: "disk")] {
            await rig.largeFiles.failScan(error)
            let scan = state.largeFiles.scan()
            state.recordFound()
            try check(state.largeFiles.phase == .scanning && state.keptList(.largeFiles, now: rig.clock.date) == kept, "it stands during the scan")
            await scan?.value
            state.recordFound()
            try check(state.keptList(.largeFiles, now: rig.clock.date) == kept && state.foundTotals[Screen.largeFiles.rawValue] != nil,
                      "and after \(error), with its figure")
            try check(rig.launch().keptList(.largeFiles, now: rig.clock.date) == kept, "and after the next relaunch")
        }
    }

    /// Duplicates goes back to `.notScanned` when its first scan is stopped: that is no discarded list.
    private static func aStoppedFirstScanOfTheOtherToolsKeepsTheirLists() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        await rig.scanEverything(rig.launch())
        let state = rig.launch()
        await rig.duplicates.stallScans()
        let scan = state.duplicates.scan()
        state.recordFound()
        state.duplicates.cancel()
        await scan?.value
        state.recordFound()
        try check(state.duplicates.phase == .notScanned, "stopped before any list: \(state.duplicates.phase)")
        try check(state.keptList(.duplicates, now: rig.clock.date) != nil && state.foundTotals[Screen.duplicates.rawValue] != nil,
                  "the last list and its figure stay")
    }

    /// A list lives 7 days from its scan: a rescan stopped on day 6 leaves it dated day 0 (a move takes its date from the same place, not tried here).
    private static func aStoppedRescanGivesAnOldListNoNewDate() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        let state = rig.launch()
        await rig.scanEverything(state)
        let scannedAt = rig.clock.date
        rig.clock.date += 6 * 86_400
        await rig.duplicates.stallScans()
        let scan = state.duplicates.scan()
        state.recordFound()
        state.duplicates.cancel()
        await scan?.value
        state.recordFound()
        try check(state.duplicates.phase == .results, "back on its list: \(state.duplicates.phase)")
        try check(state.keptLists[Screen.duplicates.rawValue]?.finishedAt == scannedAt && state.foundTotals[Screen.duplicates.rawValue]?.finishedAt == scannedAt,
                  "the list and its figure keep the scan's time")
    }

    private static func aNewScanReplacesTheListAndAnEmptyOneDropsIt() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        let state = rig.launch()
        await rig.scanEverything(state)
        await rig.largeFiles.use([file("new.zip", "only_copy", 300)])
        rig.clock.date += 60
        let scan = state.largeFiles.scan()
        state.recordFound()
        await scan?.value
        state.recordFound()
        let list = try require(state.keptList(.largeFiles, now: rig.clock.date), "the new list")
        try check(list.rows.map(\.name) == ["new.zip"] && list.finishedAt == rig.clock.date, "the new scan's rows and time: \(list)")
        await rig.largeFiles.use([])
        let empty = state.largeFiles.scan()
        state.recordFound()
        await empty?.value
        state.recordFound()
        try check(state.keptList(.largeFiles, now: rig.clock.date) == nil && !exists(rig.store.file(.largeFiles)), "nothing found keeps no list")
        try check(state.foundTotals[Screen.largeFiles.rawValue]?.bytes == 0, "the tile still says so")
    }

    /// AC4: 7 days old (at launch, and while the app stays open), damaged, another version, or another scan than the figure's.
    private static func staleDamagedAndForeignFilesAreDeleted() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        let state = rig.launch()
        await rig.scanEverything(state)
        let url = rig.store.file(.largeFiles)
        let good = try Data(contentsOf: url)
        let list = try require(state.keptLists[Screen.largeFiles.rawValue], "the list")
        func refused(_ data: Data, _ why: String) throws {
            try data.write(to: url)
            try check(rig.launch().keptLists[Screen.largeFiles.rawValue] == nil && !exists(url), "\(why) is deleted and not shown")
        }
        try refused(Data("{".utf8), "a damaged file")
        var other = try require(try JSONSerialization.jsonObject(with: good) as? [String: Any], "a JSON object")
        other["version"] = KeptList.currentVersion + 1
        try refused(try JSONSerialization.data(withJSONObject: other), "another version's")
        try refused(try JSONEncoder().encode(KeptList(rows: list.rows, finishedAt: list.finishedAt.addingTimeInterval(-60))), "another scan's")
        try good.write(to: url)
        try check(rig.launch().keptLists[Screen.largeFiles.rawValue] == list, "the good file still reads")
        rig.clock.date = list.finishedAt.addingTimeInterval(CleanLastScan.freshFor)
        try check(state.keptList(.largeFiles, now: rig.clock.date) == nil, "at 7 days the open app no longer shows it")
        state.expireKeptLists()
        for screen in AppState.foundScreens { try check(!exists(rig.store.file(screen)), "and deletes \(screen.rawValue)'s file") }
        try good.write(to: url)
        try check(rig.launch().keptLists.isEmpty && !exists(url), "a launch after 7 days deletes it too")
    }

    private static func resetDeletesEveryListAndFigure() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        await rig.scanEverything(rig.launch())
        let state = rig.launch()
        try check(state.keptLists.count == AppState.foundScreens.count, "four lists before Reset")
        state.forgetKeptLists()
        for screen in AppState.foundScreens {
            try check(state.keptLists[screen.rawValue] == nil && state.foundTotals[screen.rawValue] == nil && !exists(rig.store.file(screen)),
                      "\(screen.rawValue)'s list, figure and file are gone")
        }
        try check(rig.launch().foundTotals.isEmpty, "after a relaunch too")
        // Reset over a list this session scanned: a later change of the page must not write it back; a new scan does.
        await rig.scanEverything(state)
        try check(state.keptLists.count == AppState.foundScreens.count, "scanned again, four lists")
        state.forgetKeptLists()
        let group = try require(state.duplicates.groups.first, "a Duplicates group")
        state.duplicates.toggleGroup(group.id)
        state.recordFound()
        for screen in AppState.foundScreens {
            try check(state.foundTotals[screen.rawValue] == nil && !exists(rig.store.file(screen)), "\(screen.rawValue) stays deleted after a tick")
        }
        rig.clock.date += 60
        let scan = state.duplicates.scan()
        state.recordFound()
        await scan?.value
        state.recordFound()
        try check(exists(rig.store.file(.duplicates)) && !exists(rig.store.file(.largeFiles)), "a new scan keeps its own list again")
        // Reset while a scan runs over a list, then Stop: the list is back on the page, and nothing of it is stored again.
        await rig.scanEverything(state)
        let stopped = state.largeFiles.scan()
        state.recordFound()
        state.forgetKeptLists()
        state.largeFiles.cancel()
        await stopped?.value
        state.recordFound()
        try check(state.largeFiles.phase == .found && state.foundTotals[Screen.largeFiles.rawValue] == nil && !exists(rig.store.file(.largeFiles)),
                  "a list Stop gives back after Reset stays deleted")
        try check(AppSettings.resetCopy(namesLook: false).message.contains("The lists kept from your last scans are deleted."), "Reset's question says so")
    }

    /// AC5: only the fields the spec names; a browser's list holds no account and no path.
    private static func theFileHoldsOnlyWhatARowDrawsForThePersonAlone() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        await rig.scanEverything(rig.launch())
        let allowed: Set<String> = ["id", "name", "reason", "path", "bytes", "mark", "group"]
        for screen in AppState.foundScreens {
            let url = rig.store.file(screen)
            let object = try require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], "a JSON object")
            try check(Set(object.keys) == ["version", "finishedAt", "rows", "cut"], "\(screen.rawValue): \(object.keys.sorted())")
            let rows = try require(object["rows"] as? [[String: Any]], "rows")
            try check(rows.allSatisfy { Set($0.keys).isSubset(of: allowed) }, "\(screen.rawValue)'s rows hold only what they draw")
            let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
            try check(mode == 0o600, "\(screen.rawValue)'s file is the person's alone: \(String(describing: mode))")
        }
        let folder = try FileManager.default.attributesOfItem(atPath: rig.store.directory.path)[.posixPermissions] as? Int
        try check(folder == 0o700, "and so is the folder: \(String(describing: folder))")
        let values = try rig.store.directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        try check(values.isExcludedFromBackup == true, "left out of backups")
        let browsers = try String(contentsOf: rig.store.file(.browsers), encoding: .utf8)
        try check(!browsers.contains("me@example.com") && !browsers.contains("\"path\""), "no account and no path of a browser: \(browsers)")
    }

    /// Behavior 4: a row holds what the tile's figure does. Worktrees that can be ticked count, a locked or unmeasured one does not, and
    /// the largest row comes first with them in it.
    private static func aProjectsRowCountsTheWorktreesItsFigureDoes() throws {
        func worktree(_ id: String, _ bytes: UInt64?, locked: Bool = false) -> ProjectsModel.WorktreeRow {
            ProjectsModel.WorktreeRow(id: id, project: "p", repo: "p", title: id, tool: nil, status: "", lockReason: locked ? "Used today" : nil,
                                      bytes: bytes, locked: locked, unmeasurable: false, ticked: false)
        }
        func project(_ name: String, _ bytes: UInt64, _ worktrees: [ProjectsModel.WorktreeRow]) -> ProjectsModel.Row {
            ProjectsModel.Row(id: "/c/\(name)", name: name, detail: "~/c/\(name)", keptDetail: "~/c/\(name)", when: "", mark: .sleeping, kinds: "", bytes: bytes, tickedBytes: 0,
                              tick: .off, candidateIDs: [], worktrees: worktrees, sleeping: true)
        }
        let rows = KeptList.rows(of: [
            project("plain", 500, []),
            project("both", 300, [worktree("a", 400), worktree("b", 200), worktree("c", 9_000, locked: true), worktree("d", nil)]),
            project("trees", 0, [worktree("e", 100)]),
            project("locked", 0, [worktree("f", 700, locked: true)]),
        ])
        try check(rows.map(\.name) == ["both", "plain", "trees"] && rows.map(\.bytes) == [900, 500, 100] && rows.map(\.id) == [0, 1, 2],
                  "what each could take, largest first: \(rows)")
        try check(rows.map(\.reason) == ["~/c/both · 2 worktrees", "~/c/plain", "~/c/trees · 1 worktree"], "and how many are in it: \(rows.map(\.reason))")
    }

    private static func xcodesBuildFilesKeepTheirOwnSize() async throws {
        let rig = Rig()
        defer { rig.end() }
        let first = rig.launch()
        try check(first.xcodeBuildLine(xcode: .installed) == .init(bytes: nil, scanned: false) && first.xcodeBuildLine(xcode: .absent) == nil,
                  "a line before any scan, none without Xcode")
        let node = T.category("node-modules", risk: .review,
                              candidates: [T.candidate("n", risk: .review, size: 900, path: "/Users/alice/Code/shop/node_modules")])
        let derived = T.category("xcode-derived",
                                 candidates: [T.candidate("d", size: 3_400, path: "/Users/alice/Library/Developer/Xcode/DerivedData/Shop-a")])
        await rig.clean.useCategories([node, derived])
        let outputs = [("n", UInt64(900)), ("d", 3_400)].map {
            FfiProjectOutput(candidateId: $0.0, path: "/Users/alice/\($0.0)", kind: $0.0, sizeBytes: $0.1, keptReason: nil, inUseBy: nil)
        }
        await rig.clean.useProjects([FfiProject(root: "/Users/alice/Code/shop", name: "shop", gitRoot: nil, outputs: outputs, totalBytes: 4_300,
                                                lastActivityAt: nil, activitySource: .commit, sleeping: true, activityProven: true, linkedWorktree: false)])
        await first.projects.scan()?.value
        first.recordFound()
        try check(first.foundTotals[Screen.projects.rawValue]?.bytes == 4_300 && first.xcodeBuildLine(xcode: .installed) == .init(bytes: 3_400, scanned: true),
                  "its part of what Projects found: \(String(describing: first.xcodeBuildLine(xcode: .installed)))")
        rig.clock.date += 86_400
        try check(rig.launch().xcodeBuildLine(xcode: .installed)?.bytes == 3_400, "a relaunch keeps it")
        rig.clock.date += 7 * 86_400
        try check(rig.launch().xcodeBuildLine(xcode: .installed) == .init(bytes: nil, scanned: true), "past 7 days it has no size")
        for status in [FfiCategoryStatus.appRunning(app: "Xcode"), .unavailable(reason: "pgrep"), .failed(detail: "boom")] {
            let busy = rig.launch()
            await rig.clean.useCategories([node, derived])
            await busy.projects.scan()?.value
            busy.recordFound()
            try check(busy.xcodeBuildLine(xcode: .installed)?.bytes == 3_400, "scanned again, it has one")
            await rig.clean.useCategories([node, T.category("xcode-derived", status: status)])
            await busy.projects.scan()?.value
            busy.recordFound()
            try check(busy.xcodeBuildLine(xcode: .installed) == .init(bytes: nil, scanned: true), "a scan that read none: no size, still a line (\(status))")
        }
        first.forgetKeptLists()
        try check(first.xcodeBuildLine(xcode: .installed) == .init(bytes: nil, scanned: false) && rig.launch().foundTotals.isEmpty, "Reset forgets it")
    }

    private static func theLargest500RowsStayInTheirOrder() throws {
        // Sizes rise to the middle and fall again, so the largest are neither the first nor the last rows.
        let rows = (0..<700).map { KeptList.Row(id: $0, name: "f\($0)", bytes: UInt64($0 < 350 ? $0 : 700 - $0) + 1) }
        let list = KeptList(rows: rows, finishedAt: Date())
        try check(list.cut && list.rows.count == KeptList.limit, "500 of 700: \(list.rows.count)")
        try check(list.rows.map(\.id) == list.rows.map(\.id).sorted(), "in the sheet's order")
        let left = Set(rows.map(\.id)).subtracting(list.rows.map(\.id))
        let smallestKept = list.rows.map(\.bytes).min() ?? 0
        try check(rows.filter { left.contains($0.id) }.allSatisfy { $0.bytes <= smallestKept }, "none left out is larger than one kept")
        let whole = KeptList(rows: Array(rows.prefix(KeptList.limit)), finishedAt: Date())
        try check(!whole.cut && whole.rows.count == KeptList.limit, "500 rows are all of them")
    }

    /// AC6: a missing file goes; a link to nowhere and a path in a folder that may not be read stay.
    private static func onlyAPathThatIsGoneIsLeftOut() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent("tiny-kept-gone-\(UUID().uuidString)")
        let closed = folder.appendingPathComponent("closed")
        try manager.createDirectory(at: closed, withIntermediateDirectories: true)
        defer {
            try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed.path)
            try? manager.removeItem(at: folder)
        }
        let here = folder.appendingPathComponent("here"), link = folder.appendingPathComponent("link")
        let missing = folder.appendingPathComponent("missing"), refused = closed.appendingPathComponent("inside")
        try Data("x".utf8).write(to: here)
        try Data("x".utf8).write(to: refused)
        try manager.createSymbolicLink(at: link, withDestinationURL: folder.appendingPathComponent("nowhere"))
        try manager.setAttributes([.posixPermissions: 0o000], ofItemAtPath: closed.path)
        let paths = [here, link, missing, refused].map(\.path)
        let gone = KeptList.gone(paths)
        try check(gone == [missing.path], "only the missing file: \(gone)")
        let rows = paths.enumerated().map { KeptList.Row(id: $0.offset, name: "row", path: $0.element, bytes: 1) } + [KeptList.Row(id: 9, name: "profile", bytes: 1)]
        let shown = KeptList(rows: rows, finishedAt: Date()).sections(without: gone).flatMap(\.rows)
        try check(shown.map(\.id) == [0, 1, 3, 9], "its row is left out, one with no path stays: \(shown.map(\.id))")
    }

    /// A figure with no list behind it, as an update from an app that kept none has: the sheet has nothing to show, and a failed scan forgets
    /// the figure, while one that failed over this session's own list gives that list back (D289).
    private static func aFigureWithNoListIsForgottenByAFailedScan() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        let state = rig.launch()
        await rig.scanEverything(state)
        rig.store.remove(.largeFiles)
        await rig.largeFiles.failScan(FfiError.Cancelled)
        await state.largeFiles.scan()?.value
        state.recordFound()
        try check(state.foundTotals[Screen.largeFiles.rawValue] != nil, "a stopped scan gives this session's list back with its figure (D289)")
        rig.store.remove(.largeFiles)
        let next = rig.launch()
        try check(next.foundTotals[Screen.largeFiles.rawValue] != nil && next.keptList(.largeFiles, now: rig.clock.date) == nil, "a figure, no list")
        await next.largeFiles.scan()?.value
        next.recordFound()
        try check(next.foundTotals[Screen.largeFiles.rawValue] == nil, "with no list to give back it forgets the figure")
    }

    /// Core's age counts from the scan: a kept row names the day, so a list read days later never says a file changed today.
    private static func aLargeFilesRowNamesTheDayItsFileChanged() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useEverything()
        let changed = Int64(rig.clock.date.timeIntervalSince1970) - 3_600
        let day = Date(timeIntervalSince1970: TimeInterval(changed)).formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))
        var film = file("film.mov", "only_copy", 2_000)
        film.reason = "Video from example.com · changed today"
        film.lastChanged = changed
        await rig.largeFiles.use([film])
        let state = rig.launch()
        await rig.scanEverything(state)
        let row = try require(rig.launch().keptList(.largeFiles, now: rig.clock.date)?.rows.first, "the kept row")
        try check(row.reason == "Video from example.com · changed \(day)", "the day, not today: \(String(describing: row.reason))")
        for reason in ["AI model · changed 1 day ago", "Video · changed 40 days ago"] {
            let lead = reason.components(separatedBy: " · ")[0]
            try check(KeptList.lasting(reason, changed: changed) == "\(lead) · changed \(day)", reason)
            try check(KeptList.lasting(reason, changed: nil) == reason, "with no date known the sentence stays")
        }
        for reason in ["Video in project web-film · git has no copy", "Archive · not changed for 120 days", "Frees nothing: UTM uses the same 8 GB"] {
            try check(KeptList.lasting(reason, changed: changed) == reason, "a sentence with no age from the scan stays: \(reason)")
        }
    }
}
