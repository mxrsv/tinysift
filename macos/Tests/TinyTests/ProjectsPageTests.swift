import Foundation
import TinyEngine

/// The Projects page (spec 2026-12-04-projects-page, AC2, AC3, AC7), on `FakeCleanEngine`: nothing is read from disk and nothing is
/// removed. The grouping core does is scripted; these checks are about what the page ticks, adds up and hands to Clean's one path.
@MainActor enum ProjectsPageTests {
    private typealias T = CleanTests
    private static let mb: UInt64 = 1_000_000
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: Int64 = 86_400

    static func run() async throws {
        try await onlyProvenSleepingOutputStartsTicked()
        try await everyFigureAddsUpTheTickedFolders()
        try await aRowClickTicksExactlyItsFoldersAndThePreviewListsThem()
        try await keptOutputCanNeverBeTicked()
        try await theSleepingFilterNamesTicksItHides()
        try await smartCleanDropsTheBuildOutputCardsWhileTheSwitchIsOn()
        try await aScanDuringSmartCleansScanRunsAtOnce()
        try await stopLeavesSmartCleansScan()
        try await aScanKeepsSmartCleansTicksAndTicksNoActiveProject()
        try await whatAnotherStateRemovedLeavesTheRows()
        try await aRunThatLeftSomethingSaysWhat()
        try await aCleanDropsWhatWentWithoutScanningAgain()
        try await aRunningCleanShowsItsCountAndStopEndsIt()
        try await ticksHoldStillWhileACleansPreviewLoads()
        try await aRescanKeepsTheListAndItsTicks()
        try await theScanAfterACleanThatThrewKeepsTheListWhenItFails()
        try wordsAreTheMocks()
        print("PASS: 15 Projects page checks (the scan after a Clean that threw keeps the list and its ticks when it fails too, a rescan stopped or failed at either half keeps the list with ticks that still work, ticks hold still while a Clean's preview loads, a run that left something says what, a Clean drops what went without scanning again, a running Clean shows its count and Stop ends it, only proven sleeping output starts ticked, hero, strip, sidebar and button add up the same folders, "
              + "a row click ticks exactly its folders and the preview lists them, kept output cannot be ticked, the filter names hidden ticks, "
              + "Smart Clean drops the build-output cards with the switch on, a scan during Smart Clean's runs at once, Stop is the page's own, rows drop what another state removed, the mock's words)")
    }

    // MARK: Fixtures

    private static func output(_ id: String?, _ kind: String, _ size: UInt64, kept: String? = nil, inUse: String? = nil, root: String) -> FfiProjectOutput {
        FfiProjectOutput(candidateId: id, path: "\(root)/\(kind)", kind: kind, sizeBytes: size * mb, keptReason: kept, inUseBy: inUse)
    }

    private static func project(_ name: String, daysAgo: Int64?, source: FfiActivitySource = .commit, sleeping: Bool, proven: Bool = true,
                                outputs: [(String?, String, UInt64)], kept: String? = nil) -> FfiProject {
        let root = "/Users/alice/Code/\(name)"
        let folders = outputs.map { output($0.0, $0.1, $0.2, kept: kept, root: root) }
        return FfiProject(root: root, name: name, gitRoot: proven ? root : nil, outputs: folders,
                          totalBytes: folders.filter { $0.keptReason == nil }.reduce(0) { $0 + $1.sizeBytes },
                          lastActivityAt: daysAgo.map { Int64(now.timeIntervalSince1970) - $0 * day }, activitySource: source,
                          sleeping: sleeping, activityProven: proven, linkedWorktree: false)
    }

    /// A sleeping project, an active one, a sleeping one git could not prove, and one whose output git tracks (kept).
    private static func fixture() -> (projects: [FfiProject], categories: [FfiCleanCategory]) {
        let projects = [
            project("sleeper", daysAgo: 200, sleeping: true, outputs: [("s-node", "node_modules", 900), ("s-next", ".next", 100)]),
            project("busy", daysAgo: 3, sleeping: false, outputs: [("b-target", "target", 500)]),
            project("unproven", daysAgo: 300, source: .manifest, sleeping: true, proven: false, outputs: [("u-venv", ".venv", 300)]),
            project("tracked", daysAgo: 400, sleeping: false, outputs: [(nil, "dist", 50)], kept: "git tracks files inside it"),
        ]
        let categories = [
            T.category("node-modules", risk: .review, candidates: [
                T.candidate("s-node", risk: .review, size: 900 * mb, path: "/Users/alice/Code/sleeper/node_modules")]),
            T.category("build-folders", risk: .review, candidates: [
                T.candidate("s-next", risk: .review, size: 100 * mb, path: "/Users/alice/Code/sleeper/.next")]),
            T.category("rust-targets", risk: .review, candidates: [
                T.candidate("b-target", risk: .review, size: 500 * mb, path: "/Users/alice/Code/busy/target")]),
            T.category("python-caches", risk: .review, candidates: [
                T.candidate("u-venv", risk: .review, size: 300 * mb, path: "/Users/alice/Code/unproven/.venv")]),
        ]
        return (projects, categories)
    }

    private static func make() async -> (ProjectsState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        let (projects, categories) = fixture()
        await engine.useCategories(categories)
        await engine.useProjects(projects)
        let state = ProjectsState(engine: engine, clean: clean, actions: clean.actions, now: { now })
        await state.scan()?.value
        return (state, engine, cleanup)
    }

    private static func row(_ state: ProjectsState, _ name: String) -> ProjectsModel.Row {
        state.rows.first { $0.name == name }!
    }

    // MARK: Checks

    /// Independent page scans (IS1): a Projects scan pressed while Smart Clean's scan runs starts at once on the page's own state, never
    /// waits for or queues behind Smart Clean's, and groups and ticks when its own scan ends.
    private static func aScanDuringSmartCleansScanRunsAtOnce() async throws {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        defer {
            cleanup()
            UserDefaults.standard.removePersistentDomain(forName: "tinysift-projects-smart")
        }
        let (projects, categories) = fixture()
        await engine.useCategories(categories)
        await engine.useProjects(projects)
        let smartClean = CleanState(engine: engine, actions: clean.actions, defaults: UserDefaults(suiteName: "tinysift-projects-smart")!,
                                    now: { now }, recordsLastScan: false)
        let state = ProjectsState(engine: engine, clean: clean, actions: clean.actions, now: { now })
        await engine.holdDiscovery()
        let smart = smartClean.scan(categoryIDs: ["user-caches"])
        try check(smart != nil && smartClean.phase == .scanning, "Smart Clean's scan runs")
        let own = state.scan()
        try check(own != nil && state.isScanning && clean.phase == .scanning, "the page's own scan starts at once: \(state.phase)")
        try check(clean.queuedScanIDs.isEmpty && smartClean.queuedScanIDs.isEmpty, "nothing is queued")
        await engine.releaseDiscovery()
        await smart?.value
        await own?.value
        try check(state.phase == .ready, "then it is ready: \(state.phase)")
        try check(state.ticked == ["s-node", "s-next"], "and groups and ticks as a scan of its own: \(state.ticked.sorted())")
        try check(smartClean.selection.isDisjoint(with: state.ticked), "Smart Clean's ticks are not the page's")
    }

    /// D291: a scan has two halves, and the first one gives every folder a new ID. Stopped or failed while git is read, the list stays with
    /// its ticks on the IDs core knows now, so Clean can still take them; a folder that is gone leaves it.
    private static func aRescanKeepsTheListAndItsTicks() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.toggle(row: row(state, "busy"))
        state.toggle(folder: "s-next")
        try check(state.ticked == ["s-node", "b-target"], "the ticks before: \(state.ticked.sorted())")
        // The first half: core still holds the earlier list, so nothing is read or ticked anew.
        await engine.failDiscover(with: .Unsupported(detail: "The disk went away"))
        await state.scan()?.value
        try check(state.phase == .ready && state.ticked == ["s-node", "b-target"] && state.problem?.hasPrefix(LargeFilesState.rescanFailed("")) == true,
                  "a scan that fails keeps the ticks and says so: \(state.ticked.sorted()), \(String(describing: state.problem))")
        await engine.failDiscover(with: nil)
        await engine.stopHeldDiscoveryWhenCancelled()
        let early = state.scan()
        state.cancel()
        await early?.value
        let groupings = await engine.callLog.filter { $0 == "projects" }.count
        try check(state.phase == .ready && state.ticked == ["s-node", "b-target"] && state.problem == nil && groupings == 1,
                  "Stop keeps them and reads no git after it: \(state.ticked.sorted()), \(groupings)")
        // Core's next discovery: the same folders under new IDs, `.venv` gone, and one folder that was not there.
        func next(_ round: String) -> [FfiCleanCategory] {
            fixture().categories.map { category in
                var category = category
                category.candidates = category.candidates.filter { $0.id != "u-venv" }.map { item in
                    var item = item
                    item.id = "\(round)-\(item.id)"
                    if round == "d4", item.id == "d4-s-node" { item.risk = .destructive }
                    return item
                }
                if category.id == "rust-targets" {
                    category.candidates.append(T.candidate("\(round)-new", risk: .review, size: 5 * mb, path: "/Users/alice/Code/new/target"))
                }
                return category
            }
        }
        await engine.useCategories(next("d2"))
        await engine.holdProjects(true)
        let stopped = state.scan()
        try check(state.keepsList && state.ticked == ["s-node", "b-target"] && state.ticksLocked && state.cleanHeld == CleanCopy.waitForScan,
                  "the list stays with its ticks, to look at only")
        // The second grouping: the first was the setup's scan.
        for _ in 0..<400 where await engine.callLog.filter({ $0 == "projects" }).count < 2 { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.isScanning && state.ticked == ["s-node", "b-target"], "also while git is read: \(state.ticked.sorted())")
        state.cancel()
        await stopped?.value
        try check(state.phase == .ready && state.ticked == ["d2-s-node", "d2-b-target"], "Stop keeps the ticks, on core's new IDs: \(state.ticked.sorted())")
        try check(!state.projects.contains { $0.name == "unproven" } && state.projects.contains { $0.name == "tracked" }, "without the folder that is gone")
        try check(state.cleanHeld == nil && state.clean.selection.isDisjoint(with: ["d2-new"]), "and Clean can take them, never one the list does not show")
        await engine.holdProjects(false)
        await engine.useCategories(next("d3"))
        await engine.failProjects(.Unsupported(detail: "git went away"))
        await state.scan()?.value
        try check(state.phase == .ready && state.ticked == ["d3-s-node", "d3-b-target"] && state.problem?.hasPrefix(LargeFilesState.rescanFailed("")) == true,
                  "a failure keeps them too and says so: \(state.ticked.sorted()), \(String(describing: state.problem))")
        await engine.useCategories(next("d4"))
        await state.scan()?.value
        try check(state.ticked == ["d4-b-target"], "a folder that needs more care now comes back unticked, as in any rescan: \(state.ticked.sorted())")
    }

    /// D291: a Clean that threw scans again by itself. When that scan fails too, the list stays with its ticks: it is not
    /// grouped again as if it were new.
    private static func theScanAfterACleanThatThrewKeepsTheListWhenItFails() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.toggle(folder: "s-next")
        await engine.failExecute(with: .PreviewInvalid(detail: "expired"))
        await engine.failDiscover(with: .Unsupported(detail: "The disk went away"))
        let discovers = await engine.callLog.filter { $0 == "discover" }.count
        state.requestClean { _, decide in decide(true) }
        for _ in 0..<400 where state.problem?.contains(LargeFilesState.rescanFailed("")) != true { try await Task.sleep(for: .milliseconds(5)) }
        let log = await engine.callLog
        try check(log.filter { $0 == "discover" }.count == discovers + 1, "the Clean that threw scans again")
        try check(state.phase == .ready && state.ticked == ["s-node"] && !state.keepsList, "the list is back with its ticks: \(state.ticked.sorted())")
        try check(log.filter { $0 == "projects" }.count == 1, "and the earlier folders are not grouped again as new")
    }

    /// Stop on the page stops only its own scan: Smart Clean's scan runs on and ends with its results.
    private static func stopLeavesSmartCleansScan() async throws {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        defer {
            cleanup()
            UserDefaults.standard.removePersistentDomain(forName: "tinysift-projects-smart")
        }
        let (projects, categories) = fixture()
        await engine.useCategories(categories)
        await engine.useProjects(projects)
        await engine.stopHeldDiscoveryWhenCancelled()
        let smartClean = CleanState(engine: engine, actions: clean.actions, defaults: UserDefaults(suiteName: "tinysift-projects-smart")!,
                                    now: { now }, recordsLastScan: false)
        let state = ProjectsState(engine: engine, clean: clean, actions: clean.actions, now: { now })
        await engine.holdDiscovery()
        let smart = smartClean.scan(categoryIDs: ["user-caches"])
        let own = state.scan()
        state.cancel()
        try check(smartClean.phase == .scanning, "Stop leaves Smart Clean's scan running")
        await engine.releaseDiscovery()
        await smart?.value
        await own?.value
        try check(smartClean.error == nil && smartClean.discovery != nil, "Smart Clean's scan ends with its results")
        try check(!state.isScanning && state.ticked.isEmpty, "the stopped page neither scans nor ticks: \(state.phase)")
    }

    /// What another state's run removed (Smart Clean's folder state on a project) leaves the rows and totals at once (IS1): a project
    /// left with no folder goes, another keeps only what is still there.
    private static func whatAnotherStateRemovedLeavesTheRows() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        let before = state.totals
        state.clean.removedElsewhere(paths: ["/Users/alice/Code/sleeper/node_modules", "/Users/alice/Code/busy/target"])
        try check(!state.projects.contains { $0.name == "busy" }, "a project with nothing left goes")
        let sleeper = state.projects.first { $0.name == "sleeper" }
        try check(sleeper?.outputs.map(\.kind) == [".next"] && sleeper?.totalBytes == 100 * mb, "the other keeps what is still there")
        try check(state.totals.pickedOutputBytes == before.pickedOutputBytes - 900 * mb, "the button's figure drops the gone folder")
    }

    /// A Projects scan is a scoped hand scan: Smart Clean's ticks stay, and with no sleeping project nothing of the page is ticked, now
    /// or once a Clean surface opens (before, it cleared Smart Clean's ticks and left Clean's start to tick every project's output later).
    private static func aScanKeepsSmartCleansTicksAndTicksNoActiveProject() async throws {
        let (clean, engine, _, cleanup) = T.make(now: { now })
        defer { cleanup() }
        let (projects, categories) = fixture()
        let awake = projects.filter { !$0.sleeping }
        let cache = T.category("user-caches", candidates: [T.candidate("cache", size: 40 * mb, path: "/Users/alice/Library/Caches/app")])
        await engine.useCategories(categories + [cache])
        await engine.useProjects(awake)
        let state = ProjectsState(engine: engine, clean: clean, actions: clean.actions, now: { now })
        await clean.scan(categoryIDs: ["user-caches"])?.value
        clean.setTicks(of: ["cache"], to: ["cache"])
        try check(clean.selection.contains("cache"), "Smart Clean has a tick")
        await state.scan()?.value
        clean.applyDeferredStart()
        try check(clean.selection.contains("cache"), "a Projects scan keeps Smart Clean's tick: \(clean.selection.sorted())")
        try check(state.ticked.isEmpty && clean.selection == ["cache"], "and ticks no active project's output: \(clean.selection.sorted())")
    }

    /// AC2, D5: a scan ticks proven sleeping output and nothing else, whatever Clean's own start would have ticked.
    private static func onlyProvenSleepingOutputStartsTicked() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        try check(state.phase == .ready, "the scan ends ready: \(state.phase)")
        try check(state.ticked == ["s-node", "s-next"], "only the proven sleeping project's folders are ticked: \(state.ticked.sorted())")
        try check(row(state, "sleeper").tick == .on, "its row is on")
        try check(row(state, "busy").tick == .off, "an active project starts off")
        try check(row(state, "unproven").tick == .off, "a project git could not prove starts off, even when flagged sleeping")
        try check(row(state, "unproven").mark == .unproven, "and its dot says it was not checked")
        try check(state.rows.map(\.name) == ["sleeper", "busy", "unproven", "tracked"], "rows keep core's order (largest first)")
    }

    /// AC3: the hero, the strip, the sidebar mark and the Clean button name the same folders.
    private static func everyFigureAddsUpTheTickedFolders() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        let totals = state.totals
        try check(totals.pickedBytes == 1000 * mb && totals.pickedProjects == 1, "hero: 1 GB over one project: \(totals)")
        try check(totals.staysBytes == 800 * mb, "strip: what stays is the other cleanable output: \(totals.staysBytes)")
        try check(state.scope.bytes == totals.pickedBytes, "the button's scope is the same sum: \(state.scope.bytes)")
        try check(state.scope.candidateIDs == ["s-node", "s-next"], "and the same folders: \(state.scope.candidateIDs.sorted())")
        state.toggle(row: row(state, "busy"))
        try check(state.totals.pickedBytes == 1500 * mb && state.scope.bytes == 1500 * mb, "a tick moves every figure together")
        try check(state.totals.cleanableProjects == 3, "the kept project has nothing to clean: \(state.totals.cleanableProjects)")
    }

    /// AC2, AC3: a click ticks exactly the project's cleanable folders; Clean previews exactly the ticked ones.
    private static func aRowClickTicksExactlyItsFoldersAndThePreviewListsThem() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.toggle(row: row(state, "busy"))
        try check(state.ticked == ["s-node", "s-next", "b-target"], "the click added the project's folder: \(state.ticked.sorted())")
        state.toggle(row: row(state, "sleeper"))
        try check(state.ticked == ["b-target"], "a click on a ticked row clears all of its folders: \(state.ticked.sorted())")
        state.toggle(folder: "s-next")
        try check(row(state, "sleeper").tick == .mixed, "one of two folders is a mixed row")
        try check(state.cleanHeld == nil, "Clean is allowed with something ticked: \(state.cleanHeld ?? "nil")")
        state.requestClean { _, decide in decide(false) }
        for _ in 0..<400 where await engine.previewRequests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        let asked = await engine.previewRequests.last
        try check(asked.map(Set.init) == ["b-target", "s-next"], "the preview lists exactly the ticked folders: \(asked ?? [])")
        for _ in 0..<400 where state.clean.pendingConfirmation != nil || state.clean.previewLoading { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.ticked == ["b-target", "s-next"], "a cancelled Clean puts the ticks back as they were: \(state.ticked.sorted())")
    }

    /// Release 0.17 B11, the same cause on this page: a folder unticked while a Clean's preview loads dropped that preview, no dialog
    /// appeared, and the press put the ticks from before it back, so the folder was ticked again for the next Clean. The ticks now lock
    /// while the preview loads, as they do while the Clean runs, and the dialog takes exactly what is ticked on screen.
    private static func ticksHoldStillWhileACleansPreviewLoads() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        // A ticked project the Sleeping filter hides, so the status line's Clear has something to clear.
        state.toggle(row: row(state, "busy"))
        state.setFilter(.sleeping)
        let before = state.ticked
        try check(before == ["s-node", "s-next", "b-target"], "the ticks before the press: \(before.sorted())")
        let asked = await engine.previewRequests.count
        await engine.holdPreviews()
        var shown = false
        state.requestClean { _, decide in shown = true; decide(false) }
        for _ in 0..<400 where await engine.heldPreviewCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.clean.previewLoading && state.ticksLocked, "the preview is loading and the ticks show they wait")
        state.toggle(folder: "s-next")
        state.toggle(row: row(state, "sleeper"))
        state.clearHidden()
        try check(state.ticked == before, "no tick changes while the preview loads: \(state.ticked.sorted())")
        await engine.releasePreviews()
        for _ in 0..<400 where !shown { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<400 where state.clean.pendingConfirmation != nil || state.clean.previewLoading { try await Task.sleep(for: .milliseconds(5)) }
        let previews = await engine.previewRequests.dropFirst(asked)
        try check(shown && previews.count == 1 && previews.last.map(Set.init) == before, "one dialog, of the ticks on screen: \(Array(previews))")
        try check(state.ticked == before && !state.ticksLocked, "Cancel leaves the ticks as they were, unlocked: \(state.ticked.sorted())")
        state.clearHidden()
        try check(state.ticked == ["s-node", "s-next"], "Clear works again: \(state.ticked.sorted())")
    }

    /// Status audit 2026-12-11: the hero said `Cleaned` and nothing else, even when the run left folders behind. What the run could not
    /// remove now stands under the hero, one sentence per cause in Smart Clean's words.
    private static func aRunThatLeftSomethingSaysWhat() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        let held = FfiRemovalResult(candidateId: "s-node", categoryId: "node-modules", path: "/Users/alice/Code/sleeper/node_modules",
                                    sizeBytes: 900 * mb, outcome: .failed(reason: .deleteFailed, detail: "Resource busy", sourceStillPresent: true),
                                    extent: .notRemoved, bytesFreed: 0, bytesLeft: 900 * mb, cause: .inUse)
        let gone = FfiRemovalResult(candidateId: "s-next", categoryId: "build-folders", path: "/Users/alice/Code/sleeper/.next",
                                    sizeBytes: 100 * mb, outcome: .movedToTrash, extent: .movedToTrash, bytesFreed: 0, bytesLeft: 0, cause: nil)
        await engine.answerRemoval(with: FfiRemovalReport(results: [held, gone], bytesSelected: 1_000 * mb, bytesFreed: 0, bytesFreedIsUpperBound: false,
                                                          bytesMovedToTrash: 100 * mb, deletedCount: 0, movedCount: 1, failedCount: 1, skippedCount: 0,
                                                          notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false))
        try check(state.ticked == ["s-node", "s-next"], "the sleeping project's folders are ticked: \(state.ticked.sorted())")
        state.requestClean { _, decide in decide(true) }
        for _ in 0..<400 where !state.cleaning { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<400 where state.cleaning { try await Task.sleep(for: .milliseconds(5)) }
        let left = CleanFailureGroup(kind: .inUse, count: 1, bytes: 900 * mb, paths: ["/Users/alice/Code/sleeper/node_modules"]).sentence
        try check(state.cleanedBytes == 100 * mb, "the hero counts what moved: \(state.cleanedBytes ?? 0)")
        try check(state.problem == left, "what stayed is said, as Smart Clean says it: \(state.problem ?? "nil")")
    }

    /// Owner 2026-12-11: every Clean scanned the five categories again and the page fell back to `Scanning…`. The run's report already
    /// names what went, so the rows drop exactly that, keep what failed, and no scan starts.
    private static func aCleanDropsWhatWentWithoutScanningAgain() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        let held = FfiRemovalResult(candidateId: "s-node", categoryId: "node-modules", path: "/Users/alice/Code/sleeper/node_modules",
                                    sizeBytes: 900 * mb, outcome: .failed(reason: .deleteFailed, detail: "Resource busy", sourceStillPresent: true),
                                    extent: .notRemoved, bytesFreed: 0, bytesLeft: 900 * mb, cause: .inUse)
        let gone = FfiRemovalResult(candidateId: "s-next", categoryId: "build-folders", path: "/Users/alice/Code/sleeper/.next",
                                    sizeBytes: 100 * mb, outcome: .movedToTrash, extent: .movedToTrash, bytesFreed: 0, bytesLeft: 0, cause: nil)
        await engine.answerRemoval(with: FfiRemovalReport(results: [held, gone], bytesSelected: 1_000 * mb, bytesFreed: 0, bytesFreedIsUpperBound: false,
                                                          bytesMovedToTrash: 100 * mb, deletedCount: 0, movedCount: 1, failedCount: 1, skippedCount: 0,
                                                          notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false))
        let scans = await engine.discoveryCount
        state.requestClean { _, decide in decide(true) }
        for _ in 0..<400 where !state.cleaning { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<400 where state.cleaning { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(50))
        let after = await engine.discoveryCount
        try check(after == scans, "no scan after the Clean: \(after - scans) ran")
        try check(state.phase == .ready && !state.isScanning, "the page stays on its list: \(state.phase)")
        let sleeper = state.projects.first { $0.root == "/Users/alice/Code/sleeper" }
        try check(sleeper?.outputs.map(\.kind) == ["node_modules"], "the moved folder left the row, the held one stayed: \(sleeper?.outputs.map(\.kind) ?? [])")
        try check(sleeper?.totalBytes == 900 * mb, "the row adds up what is left: \(sleeper?.totalBytes ?? 0)")
        try check(state.rows.contains { $0.name == "busy" }, "projects the Clean did not touch stay as they were")
    }

    /// Status audit 2026-12-11: a running Clean said only `Cleaning…` on its button, with no count and no Stop. The page now floats the
    /// run's count with Stop, which ends the build output's run where it is.
    private static func aRunningCleanShowsItsCountAndStopEndsIt() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.streamRemoval(pausingAfter: 1)
        try check(state.runNotice == nil, "no notice before a Clean")
        state.requestClean { _, decide in decide(true) }
        for _ in 0..<400 where !(await engine.streamPaused) { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<400 where state.runNotice?.title != "\(CleanCopy.cleaning) 0 of 2" { try await Task.sleep(for: .milliseconds(5)) }
        let running = state.runNotice
        try check(running?.title == "\(CleanCopy.cleaning) 0 of 2" && running?.canStop == true, "the run's count with Stop: \(String(describing: running))")
        state.stopClean()
        try check(state.runNotice?.stopTitle == PageCleanRunNotice.stopping && state.runNotice?.canStop == false, "Stop reads Stopping… once pressed")
        await engine.resumeStream()
        for _ in 0..<400 where state.cleaning { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.clean.report?.stopped == .cancelled && state.runNotice == nil && !state.stopping,
                  "the run ended where Stop found it, and the notice is gone")
    }

    /// AC2: output git tracks has no candidate, so no click reaches it.
    private static func keptOutputCanNeverBeTicked() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        let kept = row(state, "tracked")
        try check(kept.tick == .disabled && kept.mark == .kept && kept.candidateIDs.isEmpty, "a kept row has nothing to tick: \(kept)")
        try check(kept.detail.contains("Kept: git tracks files inside it"), "and says why: \(kept.detail)")
        let before = state.ticked
        state.toggle(row: kept)
        try check(state.ticked == before, "a click on it changes nothing")
    }

    /// D2: ticks a filter hides are counted aloud, so Clean never takes what the list does not show.
    private static func theSleepingFilterNamesTicksItHides() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        state.toggle(row: row(state, "busy"))
        state.setFilter(.sleeping)
        try check(state.rows.map(\.name) == ["sleeper", "unproven"], "the filter shows the sleeping projects: \(state.rows.map(\.name))")
        try check(state.hiddenPicks == 1, "one ticked project is hidden by it: \(state.hiddenPicks)")
        try check(state.scope.candidateIDs.contains("b-target"), "and Clean still takes it, which the page said")
    }

    /// AC7: while the page is on, Smart Clean neither lists nor scans the folders a project owns.
    private static func smartCleanDropsTheBuildOutputCardsWhileTheSwitchIsOn() async throws {
        defer { ProjectsPageSwitch.override = nil }
        ProjectsPageSwitch.override = false
        let off = CleanCatalog.smartCards.map(\.card.id)
        try check(off.contains("out") && off.contains("recent"), "switch off: Project Output and Recent Projects are cards: \(off)")
        try check(SmartCleanPlaces.scanIDs.contains("xcode-derived"), "switch off: DerivedData is scanned")
        ProjectsPageSwitch.override = true
        let on = CleanCatalog.smartCards
        try check(!on.map(\.card.id).contains("out") && !on.map(\.card.id).contains("recent"), "switch on: both cards are gone")
        try check(on.first { $0.card.id == "xc" }?.card.categoryIDs.contains("xcode-derived") == false, "the Xcode card lost DerivedData only")
        try check(on.first { $0.card.id == "xc" }?.card.categoryIDs.contains("xcode-archives") == true, "and kept its archives")
        try check(Set(SmartCleanPlaces.scanIDs).isDisjoint(with: ProjectsPageSwitch.categoryIDs), "Smart Clean scans none of the five categories")
        try check(Set(NavigationSections.listed).contains(.projects), "the sidebar lists Projects")
        ProjectsPageSwitch.override = false
        try check(!NavigationSections.listed.contains(.projects), "and does not with the switch off")
    }

    private static func wordsAreTheMocks() throws {
        try check(ProjectsModel.age(days: 0) == "Today" && ProjectsModel.age(days: 1) == "Yesterday", "today and yesterday")
        try check(ProjectsModel.age(days: 9) == "9 days ago" && ProjectsModel.age(days: 21) == "3 weeks ago", "days and weeks")
        try check(ProjectsModel.age(days: 200) == "7 months ago" && ProjectsModel.age(days: 400) == "1 year ago", "months and a year")
        try check(ProjectsModel.abbreviate("/Users/alice/Code/x", home: "/Users/alice") == "~/Code/x", "the home folder is a tilde")
        try check(ProjectsModel.initialTicks([]) .isEmpty, "nothing found ticks nothing")
        var hard = project("game", daysAgo: 200, sleeping: true, outputs: [("hard", "Library", 900), ("easy", "node_modules", 100)])
        hard.outputs[0].unticked = .hardToRestore
        try check(ProjectsModel.initialTicks([hard]) == ["easy"], "a folder core never ticks stays unticked in a sleeping project")
        var folders = ProjectsModel.folders(hard, ticked: ["easy"])
        try check(folders.map(\.note) == ["Slow or hard to get back", "comes back with npm install"] && folders.map(\.leftToYou) == [true, false],
                  "it says why instead of how it comes back: \(folders.map(\.note))")
        hard.outputs[0].inUseBy = "Unity"
        folders = ProjectsModel.folders(hard, ticked: [])
        try check(folders[0].note == "In use by Unity" && !folders[0].leftToYou, "a running process is the nearer reason: \(folders[0].note)")
        try check(Set([FfiUntickedReason.editedInside, .hardToRestore, .jobMayNeedIt].map(ProjectsModel.whyUnticked)).count == 3, "each reason has its own words")
    }
}
