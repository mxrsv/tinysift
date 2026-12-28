import Foundation
import TinyEngine

/// Duplicates (spec tiny-cli 2026-12-04-duplicates-page): the page scans on a click only, lists groups largest first each with a
/// keeper and its reason and nothing ticked (AC5), switches keepers through core's figures, ticks per group and per copy with clone
/// families together, filters by kind with Select all on the chip shown, words the confirmation with the keepers and the hero's figure
/// (AC6), reports skipped groups after a move, puts copies back with Undo, keeps the list on Stop and keeps a folder's list apart (R1).
/// A fake engine answers; nothing touches the filesystem except the check's own temp folders.
@MainActor enum DuplicatesTests {
    private static let megabyte: UInt64 = 1_000_000

    static func run() async throws {
        try await nothingScansOnInit()
        try await everyGroupHasAKeeperAndNothingStartsTicked()
        try await switchingTheKeeperLeavesTheOldKeeperUnticked()
        try await groupAndCopyTicks()
        try await aCloneFamilyOutsideTheKeeperTicksTogether()
        try await chipsSelectAllAndHiddenTicks()
        try await theConfirmationListsTheKeepersAndTheHeroFigure()
        try await aMoveReportsSkippedGroupsAndUndoPutsCopiesBack()
        try await stopKeepsThePreviousList()
        try await aRescanKeepsTheListToLookAt()
        try await scanFailuresAndEmptyResults()
        try await aFolderScanKeepsTheHomeList()
        print(
            "PASS: 11 Duplicates checks (the sidebar row shows a scan and a failure while another page is open, no scan on init, keeper and reason before any tick, keeper switch leaves the old keeper unticked, group and copy ticks, clone family together, chips with Select all and hidden ticks, confirmation keepers and figure, skipped groups and Undo, Stop keeps the list and Undo waits for core, a rescan keeps the list to look at, busy and empty, folder scope)"
        )
    }

    // MARK: Fixtures

    /// A group of `copies` files of `megabytes` each; `clones` are member indexes of one APFS clone family; `kind` is core's word.
    struct Spec: Sendable {
        let id: String
        let kind: String
        let megabytes: UInt64
        let paths: [String]
        var keeper = 0
        var reason = "oldest_copy"
        var clones: Set<Int> = []
        var exact = true
    }

    nonisolated static func member(_ spec: Spec, _ index: Int) -> String { "\(spec.id)-m\(index)" }

    private static func spec(_ id: String, _ kind: String, _ megabytes: UInt64, copies: Int = 2) -> Spec {
        let ext = ["photo": "heic", "video": "mov", "document": "pdf", "archive": "zip"][kind] ?? "bin"
        return Spec(id: id, kind: kind, megabytes: megabytes,
                    paths: (0..<copies).map { "/Users/alice/\($0 == 0 ? "Documents" : "Downloads/Copy \($0)")/\(id).\(ext)" })
    }

    private struct Rig {
        let state: DuplicatesState
        let actions: ActionState
        let engine: FakeDuplicatesEngine
        let cleanup: () -> Void
    }

    private static func make(_ specs: [Spec]) async -> Rig {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-duplicates-\(UUID().uuidString)")
        let engine = FakeDuplicatesEngine()
        await engine.use(specs)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited },
                                  marker: InFlightMarker(directory: folder.appendingPathComponent("markers")))
        let state = DuplicatesState(engine: engine, actions: actions)
        return Rig(state: state, actions: actions, engine: engine, cleanup: { try? FileManager.default.removeItem(at: folder) })
    }

    // MARK: Checks

    private static func nothingScansOnInit() async throws {
        let rig = await make([spec("g1", "video", 900)])
        defer { rig.cleanup() }
        await Task.yield()
        let calls = await rig.engine.calls
        try check(rig.state.phase == .notScanned && rig.state.groups.isEmpty && calls.isEmpty, "a new state is not scanned and asks core nothing")
    }

    private static func everyGroupHasAKeeperAndNothingStartsTicked() async throws {
        var small = spec("small", "document", 5, copies: 3)
        small.reason = "not_in_downloads_or_backup"
        let rig = await make([small, spec("big", "video", 900), spec("mid", "photo", 40)])
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        let state = rig.state
        try check(state.phase == .results, "a scan with groups shows them")
        try check(state.groups.map(\.id) == ["big", "mid", "small"], "largest first by what the extra copies free: \(state.groups.map(\.id))")
        for group in state.groups {
            try check(group.keeperMember != nil && !group.reason.isEmpty, "\(group.id) names its keeper and why before any tick (AC5)")
            try check(group.tick == .off && group.picked.isEmpty, "\(group.id) starts unticked (R6)")
        }
        try check(state.group("small")?.reason == "not in Downloads, Desktop or a backup folder", "core's K1 reason in the page's words")
        try check(state.group("big")?.reason == "oldest copy", "and the oldest copy")
        try check(DuplicatesKeepReason.words("original_name") == "original name", "a copy's name names the original")
        try check(DuplicatesKeepReason.words("shares_space_outside") == "shares its space with a file elsewhere", "and a copy that holds the space")
        try check(state.heroLabel == DuplicatesCopy.foundLabel
                  && state.heroFigure.bytes == (900 + 40 + 2 * 5) * megabyte, "with nothing ticked the hero is what the scan found")
        try check(!state.canMove && state.moveLabel == DuplicatesCopy.moveDisabled, "Move to Trash… waits for a tick")
        let progress = state.progress
        try check(progress.stage == .reading && progress.checked == 4_210 && progress.candidates == 12 && progress.read == 300 && progress.toRead == 300,
                  "the three stages' figures come from core's progress (R10): \(progress)")
    }

    private static func switchingTheKeeperLeavesTheOldKeeperUnticked() async throws {
        let video = spec("v", "video", 900, copies: 3)
        let rig = await make([video])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        let old = member(video, 0), next = member(video, 2)
        state.toggleGroup("v")
        try check(state.group("v")?.picked == [member(video, 1), next], "the group's tick takes every copy but the keeper")
        await state.makeKeeper(next, in: "v")?.value
        let group = try unwrap(state.group("v"))
        try check(group.keeper == next && group.reason == DuplicatesKeepReason.yourPick, "the new keeper reads `your pick` (R5)")
        try check(!group.picked.contains(old) && !group.picked.contains(next), "neither the old nor the new keeper is ticked")
        try check(group.picked == [member(video, 1)] && group.tick == .mixed, "the other ticks stay; the old keeper waits for its own tick")
        try check(group.figures.tickable(old), "the old keeper is an ordinary copy now")
        state.toggleCopy(old, in: "v")
        try check(state.group("v")?.tick == .on, "ticking it on purpose completes the group")
        state.toggleCopy(next, in: "v")
        try check(state.group("v")?.picked.contains(next) == false, "the keeper can never be ticked")
        let asked = await rig.engine.evaluations
        try check(asked.count == 1 && asked[0].keeperId == next && Set(asked[0].memberIds) == [old, member(video, 1)],
                  "core is asked for the figures with the new keeper and every other copy")
        state.show(.photo)
        state.show(nil)
        try check(state.group("v")?.keeper == next, "the pick survives a filter change")
    }

    private static func groupAndCopyTicks() async throws {
        var clones = spec("c", "photo", 50, copies: 3)
        clones.clones = [0, 1]  // member 1 is a clone of the keeper: it frees nothing
        let rig = await make([clones])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        let locked = member(clones, 1), free = member(clones, 2)
        try check(state.group("c")?.tickable == [free], "a clone of the keeper cannot be ticked (R4)")
        state.toggleCopy(locked, in: "c")
        try check(state.group("c")?.isTicked == false, "a copy that frees nothing does not tick")
        state.toggleCopy(free, in: "c")
        try check(state.group("c")?.tick == .on && state.tickedFigure.bytes == 50 * megabyte, "the one free copy ticks the group: 50 MB")
        state.toggleCopy(free, in: "c")
        try check(state.group("c")?.tick == .off, "a group with every copy unticked is unticked")

        let three = spec("t", "video", 100, copies: 3)
        let more = await make([three])
        defer { more.cleanup() }
        await more.state.scan()?.value
        more.state.toggleGroup("t")
        more.state.toggleCopy(member(three, 1), in: "t")
        try check(more.state.group("t")?.tick == .mixed && more.state.tickedFigure.bytes == 100 * megabyte, "one copy unticked: mixed, one copy's figure")
        more.state.toggleGroup("t")
        try check(more.state.group("t")?.tick == .off, "the row's tick on a mixed group clears it")
    }

    private static func aCloneFamilyOutsideTheKeeperTicksTogether() async throws {
        var family = spec("f", "archive", 200, copies: 3)
        family.clones = [1, 2]  // the keeper (0) is outside: the two free one copy only together
        let rig = await make([family])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        let group = try unwrap(state.group("f"))
        try check(group.figures.together == [member(family, 1), member(family, 2)] && group.figures.alone(member(family, 1)) == 0,
                  "each clone reads 0 MB alone")
        state.toggleCopy(member(family, 1), in: "f")
        try check(state.group("f")?.picked == [member(family, 1), member(family, 2)], "one clone ticks its family")
        try check(state.tickedFigure.bytes == 200 * megabyte, "and together they free one copy: \(state.tickedFigure.bytes)")
        state.toggleCopy(member(family, 2), in: "f")
        try check(state.group("f")?.isTicked == false, "unticking one unticks the family")
    }

    private static func chipsSelectAllAndHiddenTicks() async throws {
        let rig = await make([spec("v1", "video", 900), spec("v2", "video", 500), spec("p1", "photo", 30), spec("d1", "document", 10)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        try check(state.chips == [nil, .photo, .video, .document], "All, then each kind found, in the chips' order")
        try check(state.count(of: nil) == 4 && state.count(of: .video) == 2, "chip counts")
        state.toggleGroup("p1")
        state.show(.video)
        try check(state.visibleGroups.map(\.id) == ["v1", "v2"] && state.selectAllLabel == "Select all video", "the chip filters; Select all names it")
        try check(state.hiddenTicked(.photo) == 1 && state.hiddenTicked(.document) == 0 && state.hiddenTicked(.video) == 0,
                  "a hidden chip says how many ticked groups sit behind it")
        state.toggleSelectAll()
        try check(state.group("v1")?.tick == .on && state.group("v2")?.tick == .on && state.group("d1")?.isTicked == false,
                  "Select all ticks only the groups the chip shows")
        try check(state.tickedGroups.count == 3 && state.heroFigure.bytes == (900 + 500 + 30) * megabyte
                  && state.heroLabel == DuplicatesCopy.selectedLabel, "the hero and Move count every ticked group, hidden ones too")
        try check(state.moveLabel == DuplicatesCopy.move(state.tickedFigure.text), "Move names the figure")
        state.toggleSelectAll()
        try check(state.group("v1")?.isTicked == false && state.group("p1")?.isTicked == true, "a second Select all clears only the shown groups")
        state.show(nil)
        try check(state.hiddenTicked(.photo) == 0, "on All no chip hides anything")
    }

    private static func theConfirmationListsTheKeepersAndTheHeroFigure() async throws {
        var inexact = spec("b", "video", 700, copies: 3)
        inexact.exact = false
        let rig = await make([spec("a", "video", 900), inexact, spec("c", "photo", 20)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("a")
        state.toggleGroup("b")
        await state.makeKeeper(member(inexact, 1), in: "b")?.value
        state.toggleCopy(member(inexact, 0), in: "b")
        var shown: ConfirmationCopy?
        var previewID: String?
        await state.requestMove { copy, id in shown = copy; previewID = id }?.value
        let copy = try unwrap(shown)
        let hero = state.heroFigure
        try check(hero.bytes == (900 + 2 * 700) * megabyte && !hero.isExact && hero.mark == .upTo, "an inexact group makes the hero `up to`")
        try check(state.phase == .confirming, "the confirmation is open")
        try check(copy.title == DuplicatesCopy.confirmTitle(state.tickedCopies) && state.tickedCopies == 3, "it counts the ticked copies (AC6)")
        try check(copy.message == DuplicatesCopy.confirmMessage(figure: hero.text, groups: 2), "its size is the hero's figure (AC6): \(copy.message)")
        let keepers = [try unwrap(state.group("a")?.keeperMember?.path), try unwrap(state.group("b")?.keeperMember?.path)]
        try check(copy.paths.sorted() == keepers.sorted() && copy.pathsMore == nil, "it lists each group's keeper (AC6, R8)")
        try check(copy.note == DuplicatesCopy.confirmNote(suggested: 1, picked: 1), "one keeps the suggested copy, one the user's pick")
        state.finishConfirmation(false, previewId: try unwrap(previewID))
        try check(state.phase == .results && state.tickedGroups.count == 2, "Cancel spends nothing and keeps the ticks")
        let moves = await rig.engine.moveRequests
        try check(moves.isEmpty, "nothing moved")

        let many = await make((0..<7).map { spec("m\($0)", "document", UInt64(10 + $0)) })
        defer { many.cleanup() }
        await many.state.scan()?.value
        many.state.toggleSelectAll()
        var seven: ConfirmationCopy?
        await many.state.requestMove { copy, _ in seven = copy }?.value
        try check(seven?.paths.count == 5 && seven?.pathsMore == DuplicatesCopy.andMore(2), "five keepers, then `and 2 more`")
    }

    private static func aMoveReportsSkippedGroupsAndUndoPutsCopiesBack() async throws {
        let a = spec("a", "video", 900), b = spec("b", "video", 500, copies: 3), c = spec("c", "photo", 30)
        let rig = await make([a, b, c])
        defer { rig.cleanup() }
        let state = rig.state
        await rig.engine.keeperChanges(in: "b")
        await state.scan()?.value
        state.toggleGroup("a")
        state.toggleGroup("b")
        var previewID: String?
        await state.requestMove { _, id in previewID = id }?.value
        await state.finishConfirmation(true, previewId: try unwrap(previewID))?.value
        try check(state.phase == .done, "the run ends in done")
        let run = try unwrap(state.lastRun)
        try check(run.movedCopies == 1 && run.movedGroups == 1 && run.freed.bytes == 900 * megabyte, "one copy of one group moved")
        try check(run.skipped == [DuplicatesSkippedGroup(groupID: "b", name: "b.mov", copies: 2, reason: .keeperChanged)],
                  "the group whose keeper changed is reported per group with core's reason: \(run.skipped)")
        try check(state.problem?.contains("the copy that stays changed after the scan") == true, "in words")
        try check(state.groups.map(\.id) == ["b", "c"], "a moved group leaves; the skipped one is listed first")
        try check(state.tickedGroups.isEmpty, "after a run nothing is ticked")
        state.toggleGroup("c")
        try check(state.tickedGroups.isEmpty, "and the list is read-only")
        let moves = await rig.engine.moveRequests
        try check(moves.count == 1, "the preview ran once")

        await state.undo()?.value
        try check(state.groups.map(\.id) == ["b", "a", "c"] && state.phase == .results, "Undo lists the copy again, largest first")
        try check(state.group("a")?.members.count == 2 && state.lastRun == nil, "with both files, and Undo is spent")
        try check(state.notice == DuplicatesCopy.undone(1, stayed: 0), "and says so")
    }

    private static func stopKeepsThePreviousList() async throws {
        let rig = await make([spec("a", "video", 900)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        await rig.engine.stallScans()
        let rescan = state.scan()
        try check(state.phase == .scanning && state.groups.map(\.id) == ["a"], "a scan keeps the list on screen until it answers")
        state.cancel()
        try check(state.phase == .results && state.scanBlocked && state.scanInCore != nil, "and holds core's slot until core has ended the scan")
        await rescan?.value
        try check(state.phase == .results && state.groups.map(\.id) == ["a"] && !state.scanBlocked, "Stop puts the previous list back (R10)")
        // Stop that reaches core after it finished: core holds only the new list, so the page shows that one.
        await rig.engine.resumeScans()
        await rig.engine.use([spec("b", "photo", 40)])
        await rig.engine.finishDespiteStop()
        let late = state.scan()
        state.cancel()
        await late?.value
        try check(state.phase == .results && state.groups.map(\.id) == ["b"] && !state.scanBlocked, "the page shows the list core holds: \(state.groups.map(\.id))")
        let fresh = await make([spec("a", "video", 900)])
        defer { fresh.cleanup() }
        await fresh.engine.stallScans()
        let first = fresh.state.scan()
        fresh.state.cancel()
        await first?.value
        try check(fresh.state.phase == .notScanned, "a first scan stopped goes back to not scanned")
    }

    /// D291: while a scan runs again the sheet keeps the earlier groups to look at, with their ticks locked; a failure keeps them too.
    private static func aRescanKeepsTheListToLookAt() async throws {
        let rig = await make([spec("a", "video", 900)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("a")
        await rig.engine.stallScans()
        let rescan = state.scan()
        try check(state.keepsList && BoardDuplicatesSheet.lists(state) && state.rescan?.words.hasPrefix("Scanning again") == true, "the groups stay under one line")
        state.toggleGroup("a")
        let sheet = BoardDuplicatesSheet.make(page: state, folder: nil, now: Date())
        try check(state.group("a")?.isTicked == true && !state.canMove && sheet.footerWords == CleanCopy.waitForScan && !sheet.caption.contains("scanning"),
                  "ticked as they were, and the footer says what Move waits for: \(sheet.caption), \(sheet.footerWords)")
        state.cancel()
        await rescan?.value
        try check(state.phase == .results && !state.keepsList && state.canMove, "Stop gives the list back to act on")
        await rig.engine.resumeScans()
        await rig.engine.failScan(.Unsupported(detail: "The disk went away"))
        await state.scan()?.value
        try check(state.phase == .results && state.groups.map(\.id) == ["a"] && state.problem?.hasPrefix(LargeFilesState.rescanFailed("")) == true,
                  "a failed scan keeps the list and says so: \(state.phase)")
    }

    private static func scanFailuresAndEmptyResults() async throws {
        let empty = await make([])
        defer { empty.cleanup() }
        await empty.engine.shareGroups(3)
        await empty.state.scan()?.value
        try check(empty.state.phase == .empty && empty.state.sharedGroups == 3, "nothing to list is the empty state, with the shared count")
        let busy = await make([spec("a", "video", 900)])
        defer { busy.cleanup() }
        await busy.engine.failScan(.Busy)
        await busy.state.scan()?.value
        try check(busy.state.phase == .failed(message: DuplicatesCopy.busyMessage), "a busy core is said in words")
    }

    private static func aFolderScanKeepsTheHomeList() async throws {
        let domain = "tinysift-duplicates-folder-\(UUID().uuidString)"
        let store = try unwrap(UserDefaults(suiteName: domain))
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
        defer {
            store.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: markers)
        }
        let engine = FakeDuplicatesEngine()
        await engine.use([spec("h", "video", 900)])
        let state = AppState(duplicatesEngine: engine, markerDirectory: markers, cleanDefaults: store)
        await state.duplicates.scan(in: nil)?.value
        state.duplicates.toggleGroup("h")
        let folderPath = NSHomeDirectory() + "/dev"
        try check(state.openDuplicates(folder: "/Volumes/Work", fromStorage: false) == nil, "a folder outside the home scans nothing")
        await state.openDuplicates(folder: folderPath, fromStorage: true)?.value
        let folder = try unwrap(state.duplicatesFolder)
        try check(state.boardSheet == .duplicates && folder.state.root == folderPath && folder.fromStorage, "the entry opens the folder in the Duplicates sheet")
        let roots = await engine.scanRoots
        try check(roots == [nil, folderPath], "core is asked for the folder: \(roots)")
        try check(state.duplicates.groups.map(\.id) == ["h"] && state.duplicates.group("h")?.isTicked == true && state.duplicates.root == nil,
                  "the whole home's list and ticks are as they were (R1)")
        state.leaveDuplicatesFolder()
        await state.folderDiscard?.value
        let discards = await engine.discards
        try check(state.duplicatesFolder == nil && discards == 1, "✕ forgets the folder's list in core")
    }

    private static func unwrap<V>(_ value: V?, _ what: String = "a value") throws -> V {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }
}

/// Core's Duplicates calls with scripted groups. Figures follow core's rules: a copy frees one copy's size; a clone of the keeper frees
/// nothing and is locked; clones whose keeper is outside their family free one copy only together. Nothing is moved.
actor FakeDuplicatesEngine: DuplicatesEngine {
    private var specs: [DuplicatesTests.Spec] = []
    private var shared: UInt64 = 0
    private var scanError: FfiError?
    private var stalls = false
    private var keeperChangedGroups: Set<String> = []
    private var evaluateError: FfiError?
    private var previews: [String: FfiDuplicatesPreview] = [:]
    private var previewCount = 0
    private var lastMove: [FfiDuplicatePreviewItem] = []
    /// Groups whose moved copy has a second link that stays: a copy with a link in the Trash and one out of it, as a hard-linked copy.
    private var partlyMoved: Set<String> = []
    /// Core's rule: a copy any of whose links reached the Trash is gone, and a selection naming it is refused.
    private var gone: Set<String> = []
    private(set) var calls: [String] = []
    private(set) var scanRoots: [String?] = []
    private(set) var evaluations: [FfiDuplicatesSelection] = []
    private(set) var moveRequests: [String] = []
    private(set) var discards = 0

    func use(_ specs: [DuplicatesTests.Spec]) { self.specs = specs }
    func shareGroups(_ count: UInt64) { shared = count }
    func failScan(_ error: FfiError) { scanError = error }
    func failEvaluate(_ error: FfiError) { evaluateError = error }
    /// The next scans wait for Stop.
    func stallScans() { stalls = true }
    func resumeScans() { stalls = false }
    private var finishesDespiteStop = false
    /// The next scans have finished in core when Stop reaches them.
    func finishDespiteStop() { finishesDespiteStop = true }
    /// The keeper of `group` changes before the move: every copy of it is skipped as core's must_remain check does.
    func keeperChanges(in group: String) { keeperChangedGroups.insert(group) }
    func movesOnlyOneLink(in group: String) { partlyMoved.insert(group) }

    private func bytes(_ spec: DuplicatesTests.Spec) -> UInt64 { spec.megabytes * 1_000_000 }

    /// Each member's figure and the group's, for `keeper` with `picked` going.
    private func figures(_ spec: DuplicatesTests.Spec, keeper: Int, picked: Set<Int>) -> (members: [FfiDuplicateMemberFigure], frees: UInt64) {
        let family = spec.clones
        var members: [FfiDuplicateMemberFigure] = []
        for index in spec.paths.indices {
            let id = DuplicatesTests.member(spec, index)
            if index == keeper { members.append(FfiDuplicateMemberFigure(memberId: id, freesBytes: 0, lock: nil)); continue }
            if family.contains(index) {
                let lock: FfiDuplicateLock? = family.contains(keeper) ? .sharesBlocksWithKept : nil
                members.append(FfiDuplicateMemberFigure(memberId: id, freesBytes: 0, lock: lock))
            } else {
                members.append(FfiDuplicateMemberFigure(memberId: id, freesBytes: bytes(spec), lock: nil))
            }
        }
        var frees = UInt64(picked.filter { $0 != keeper && !family.contains($0) }.count) * bytes(spec)
        if !family.isEmpty, !family.contains(keeper), family.isSubset(of: picked) { frees += bytes(spec) }
        return (members, frees)
    }

    private func index(_ spec: DuplicatesTests.Spec, _ member: String) -> Int? {
        spec.paths.indices.first { DuplicatesTests.member(spec, $0) == member }
    }

    func duplicatesScan(root: String?, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesScan {
        calls.append("scan")
        scanRoots.append(root)
        func report(_ operation: String, _ completed: UInt64, _ total: UInt64?) {
            progress.onProgress(progress: FfiProgress(operation: operation, completed: completed, total: total, message: "", foundBytes: nil,
                                                      category: nil, currentCategory: nil))
        }
        report("list", 4_210, nil)
        report("compare", 0, 12)
        report("read", 300, 300)
        repeat {
            try await Task.sleep(nanoseconds: 20_000_000)
            if token.isCancelled(), !finishesDespiteStop { throw FfiError.Cancelled }
        } while stalls
        if let scanError { throw scanError }
        let groups = specs.map { spec in
            let figure = figures(spec, keeper: spec.keeper, picked: Set(spec.paths.indices))
            return FfiDuplicateGroup(
                id: spec.id, bytes: bytes(spec), kind: spec.kind,
                members: spec.paths.indices.map { index in
                    FfiDuplicateMember(id: DuplicatesTests.member(spec, index), path: spec.paths[index], otherLinks: [], created: nil, modified: nil,
                                       freesBytes: figure.members[index].freesBytes, lock: figure.members[index].lock)
                },
                keeperId: DuplicatesTests.member(spec, spec.keeper), keepReason: spec.reason, freesBytes: figure.frees, freesIsExact: spec.exact)
        }
        return FfiDuplicatesScan(scanId: "d1", groups: groups, sharedGroupCount: shared, unreadableFolders: [], unreadFiles: [],
                                 filesChecked: 4_210, bytesRead: 300)
    }

    func duplicatesEvaluate(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesEvaluation {
        calls.append("evaluate")
        if let evaluateError { throw evaluateError }
        evaluations.append(contentsOf: selections)
        var groups: [FfiDuplicateGroupEvaluation] = []
        for selection in selections {
            guard let spec = specs.first(where: { $0.id == selection.groupId }), let keeper = index(spec, selection.keeperId) else {
                throw FfiError.PreviewInvalid(detail: "unknown group")
            }
            let figure = figures(spec, keeper: keeper, picked: Set(selection.memberIds.compactMap { index(spec, $0) }))
            groups.append(FfiDuplicateGroupEvaluation(groupId: spec.id, freesBytes: figure.frees, freesIsExact: spec.exact, members: figure.members))
        }
        return FfiDuplicatesEvaluation(freesBytes: groups.reduce(0) { $0 + $1.freesBytes }, freesIsExact: groups.allSatisfy(\.freesIsExact),
                                       groups: groups)
    }

    func duplicatesPreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesPreview {
        calls.append("preview")
        var items: [FfiDuplicatePreviewItem] = []
        var keepers: [FfiDuplicateKeeper] = []
        var frees: UInt64 = 0
        var exact = true
        for selection in selections {
            guard let spec = specs.first(where: { $0.id == selection.groupId }), let keeper = index(spec, selection.keeperId) else {
                throw FfiError.PreviewInvalid(detail: "unknown group")
            }
            if gone.contains("\(spec.id)/\(selection.keeperId)") || selection.memberIds.contains(where: { gone.contains("\(spec.id)/\($0)") }) {
                throw FfiError.PreviewInvalid(detail: "a copy of the group is gone")
            }
            for id in selection.memberIds {
                guard let at = index(spec, id) else { continue }
                items.append(FfiDuplicatePreviewItem(groupId: spec.id, memberId: id, path: spec.paths[at], otherLinks: []))
            }
            keepers.append(FfiDuplicateKeeper(groupId: spec.id, memberId: selection.keeperId, path: spec.paths[keeper],
                                              suggested: keeper == spec.keeper))
            frees += figures(spec, keeper: keeper, picked: Set(selection.memberIds.compactMap { index(spec, $0) })).frees
            exact = exact && spec.exact
        }
        previewCount += 1
        let preview = FfiDuplicatesPreview(previewId: "dp\(previewCount)", items: items, keepers: keepers, heldIds: [], freesBytes: frees,
                                           freesIsExact: exact, expiresInSeconds: 900)
        previews[preview.previewId] = preview
        return preview
    }

    func duplicatesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesMoveReport {
        calls.append("move")
        moveRequests.append(previewId)
        guard let preview = previews.removeValue(forKey: previewId) else { throw FfiError.PreviewInvalid(detail: "spent") }
        var results: [FfiDuplicateMoveResult] = []
        var moved: [FfiDuplicatePreviewItem] = []
        var bytes: UInt64 = 0
        for item in preview.items {
            let size = specs.first { $0.id == item.groupId }.map { $0.megabytes * 1_000_000 } ?? 0
            if keeperChangedGroups.contains(item.groupId) {
                results.append(FfiDuplicateMoveResult(groupId: item.groupId, memberId: item.memberId, path: item.path,
                                                      outcome: .skipped(reason: .keeperChanged, detail: nil), cause: .changedSinceScan,
                                                      rawError: nil, bytesMoved: 0, bytesMovedIsUpperBound: false, trashedPath: nil))
            } else {
                moved.append(item)
                gone.insert("\(item.groupId)/\(item.memberId)")
                if partlyMoved.contains(item.groupId) {
                    results.append(FfiDuplicateMoveResult(groupId: item.groupId, memberId: item.memberId, path: item.path + ".link",
                                                          outcome: .skipped(reason: .changed, detail: nil), cause: .changedSinceScan,
                                                          rawError: nil, bytesMoved: 0, bytesMovedIsUpperBound: false, trashedPath: nil))
                }
                bytes += size
                results.append(FfiDuplicateMoveResult(groupId: item.groupId, memberId: item.memberId, path: item.path, outcome: .movedToTrash,
                                                      cause: nil, rawError: nil, bytesMoved: size, bytesMovedIsUpperBound: false,
                                                      trashedPath: "/Users/alice/.Trash/\(item.memberId)"))
            }
        }
        // Core replaces its Undo only with a move that left something in the Trash.
        if !moved.isEmpty { lastMove = moved }
        let skipped = UInt64(results.count - moved.count)
        return FfiDuplicatesMoveReport(moveId: moved.isEmpty ? nil : "dm1", results: results, bytesMovedToTrash: bytes,
                                       bytesMovedIsUpperBound: false, movedCount: UInt64(moved.count), failedCount: 0, skippedCount: skipped,
                                       notAttemptedCount: 0, stopped: nil)
    }

    /// An Undo leaves this group's copies in the Trash.
    private var undoLeaves: String?
    func leaveInTrash(group id: String) { undoLeaves = id }

    func duplicatesUndo(_ moveId: String) async throws -> FfiDuplicatesUndoReport {
        calls.append("undo")
        let results = lastMove.map {
            FfiDuplicateUndoResult(groupId: $0.groupId, memberId: $0.memberId, path: $0.path,
                                   outcome: $0.groupId == undoLeaves ? .originalExists : .restored)
        }
        for item in lastMove where item.groupId != undoLeaves { gone.remove("\(item.groupId)/\(item.memberId)") }
        lastMove = []
        return FfiDuplicatesUndoReport(results: results, restoredCount: UInt64(results.filter { $0.outcome == .restored }.count))
    }

    // MARK: Share Space

    private var sharePreviews: [String: FfiDuplicatesSharePreview] = [:]
    /// What `duplicatesShare` answers for a copy (`group/member`), in place of a clean share.
    private var shareOutcomes: [String: (outcome: FfiShareOutcome, replaced: Bool)] = [:]
    private var freedNow: (UInt64) -> UInt64? = { $0 }
    private var hardLinked: Set<String> = []
    private var shareError: FfiError?
    private var stallsShare = false
    private var interrupted: [FfiInterruptedShare] = []
    private(set) var shareRequests: [String] = []

    func answerShare(_ copy: String, _ outcome: FfiShareOutcome, replaced: Bool = false) { shareOutcomes[copy] = (outcome, replaced) }
    func measureFreed(_ freed: @escaping @Sendable (UInt64) -> UInt64?) { freedNow = freed }
    func hardLink(_ members: Set<String>) { hardLinked = members }
    func failShare(_ error: FfiError?) { shareError = error }
    /// The next run reports its first copy done and waits for Stop, which leaves the rest untouched.
    func stallShare() { stallsShare = true }
    func leave(_ files: [FfiInterruptedShare]) { interrupted = files }

    func duplicatesSharePreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesSharePreview {
        let kept = selections.map { FfiDuplicatesSelection(groupId: $0.groupId, keeperId: $0.keeperId, memberIds: $0.memberIds.filter { !hardLinked.contains($0) }) }
        let move = try await duplicatesPreview(kept)
        calls[calls.count - 1] = "sharePreview"
        previews[move.previewId] = nil
        let preview = FfiDuplicatesSharePreview(previewId: move.previewId, items: move.items, keepers: move.keepers, heldIds: [],
                                                hardLinkedIds: selections.flatMap(\.memberIds).filter(hardLinked.contains), sharesBytes: move.freesBytes,
                                                sharesIsExact: move.freesIsExact, expiresInSeconds: 900)
        sharePreviews[preview.previewId] = preview
        return preview
    }

    func duplicatesShare(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesShareReport {
        calls.append("share")
        shareRequests.append(previewId)
        guard let preview = sharePreviews.removeValue(forKey: previewId) else { throw FfiError.PreviewInvalid(detail: "spent") }
        if let shareError { throw shareError }
        var reached = preview.items.count
        if stallsShare {
            progress.onProgress(progress: FfiProgress(operation: "share", completed: 1, total: UInt64(preview.items.count), message: "", foundBytes: nil,
                                                      category: nil, currentCategory: nil))
            while !token.isCancelled() { try await Task.sleep(nanoseconds: 5_000_000) }
            reached = 1
        }
        let results = preview.items.enumerated().map { index, item -> FfiDuplicateShareResult in
            let key = "\(item.groupId)/\(item.memberId)"
            let answer: (outcome: FfiShareOutcome, replaced: Bool) = index >= reached ? (.notAttempted, false) : shareOutcomes[key] ?? (.shared, true)
            if answer.replaced { gone.insert(key) }
            let size = specs.first { $0.id == item.groupId }.map { $0.megabytes * 1_000_000 } ?? 0
            return FfiDuplicateShareResult(groupId: item.groupId, memberId: item.memberId, path: item.path, outcome: answer.outcome, replaced: answer.replaced,
                                           bytesShared: answer.replaced ? size : 0)
        }
        let bytes = results.reduce(UInt64(0)) { $0 + $1.bytesShared }
        let shared = UInt64(results.filter { $0.outcome == .shared }.count), missed = UInt64(results.filter { $0.outcome == .notAttempted }.count)
        return FfiDuplicatesShareReport(results: results, bytesShared: bytes, bytesFreedNow: freedNow(bytes), sharedCount: shared, failedCount: 0,
                                        skippedCount: UInt64(results.count) - shared - missed, notAttemptedCount: missed, stopped: missed > 0 ? .cancelled : nil)
    }

    func duplicatesInterruptedShares() async throws -> [FfiInterruptedShare] { interrupted }

    func duplicatesDiscardFolder() async { discards += 1 }
}
