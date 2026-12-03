import Foundation
import TinyEngine

/// Large Files (LV-L4 to LV-L6, section 5; plan task 10, acceptance A7): the scan asks core's
/// floor and the page filters its own list; the size filter moves groups 3 and 4 only; a kind chip's count is the rows it then shows and
/// group 5 shows only under every kind and Virtual machines; a pick a filter hides stays a pick, the toolbar says so and Move to Trash
/// takes it, so the figure on the control is what it takes; the strip sums groups 1 to 4 whatever kind is shown; the toolbar status and
/// the floating notice; an unpacked archive's and a download's facts. A fake engine answers; nothing touches the filesystem.
@MainActor enum LargeFilesFilterTests {
    private static let megabyte: UInt64 = 1_000_000
    private static let sizes = FfiLargeFilesSizeFilters(floorBytes: 100 * megabyte, choicesBytes: [100 * megabyte, 500 * megabyte, 1_000 * megabyte],
                                                        defaultBytes: 500 * megabyte)

    static func run() async throws {
        try await theScanAsksTheFloorAndTheSizeFilterMovesGroupsThreeAndFourOnly()
        try await chipsCountTheRowsTheyShowAndGroupFiveShowsOnlyUnderVirtualMachines()
        try await aHiddenPickIsStillAPickAndMoveTakesWhatTheToolbarSays()
        try await theStripIgnoresTheKindAndGroupFive()
        try await theStatusAndTheNoticeSayWhatHappened()
        try await theNoticeSaysWhenFinderIsOff()
        try copiesOfArchivesAndDownloadsNameTheirFacts()
        try await aFileThatFreesNothingFollowsTheSizeFilterWhenTheWalkFoundIt()
        try await aMoveOfHiddenPicksNamesThemFirst()
        try await aCopyPickedWithWhatMustStayIsNamedBeforeAnythingIsAsked()
        try await aNewScanShowsEveryKindAndKeepsTheSize()
        try theChipRowKeepsOneHeightWithThePanelOpenOrClosed()
        try await allAndTheSizeChipFollowTheFilters()
        print("PASS: 13 Large Files filter checks (the notice with Finder switched off and after a refused Empty Trash, the chip row keeps one height with the panel open or closed, scan at core's floor, size filter on groups 3 and 4 and in look v2 on the walk's frees-nothing rows, chip counts equal the rows shown with group 5 only under Virtual machines, hidden picks stay picks and Move takes the toolbar's figure, the strip ignores kind and group 5, toolbar status and floating notice, archive and download facts, a walk's frees-nothing row follows the size filter, the confirmation names hidden picks first, a copy picked with what stays is named, a new scan resets the kind and keeps the size)")
    }

    // MARK: Fixtures

    private static func row(_ id: String, _ group: LargeFilesGroup, _ megabytes: UInt64, lens: String, app: String? = nil) -> FfiLargeFile {
        FfiLargeFile(id: id, path: "/Users/alice/Documents/\(id).bin", name: id, group: group.rawValue, reason: "\(group.title) reason",
                     freesBytes: megabytes * megabyte, freesIsExact: true, matchedAppPath: nil, kind: group == .elsewhere ? "Virtual machine" : nil,
                     appName: app, lens: lens)
    }

    /// Installers 2 (one 150 MB), Only copy 2 (300 MB audio under the default filter, 900 MB video), Other 1 (1.5 GB virtual disk),
    /// Remove these elsewhere 2 (a machine and a recording).
    private static let found: [FfiLargeFile] = [
        row("i1", .installers, 800, lens: "installer"), row("i2", .installers, 150, lens: "installer"),
        row("o1", .onlyCopy, 900, lens: "video"), row("o2", .onlyCopy, 300, lens: "audio"),
        row("x1", .otherLarge, 1_500, lens: "virtual_machine"),
        row("e1", .elsewhere, 32_000, lens: "virtual_machine", app: "UTM"), row("e2", .elsewhere, 2_000, lens: "video", app: "Cap"),
    ]

    private static func make(_ files: [FfiLargeFile] = found) async -> (LargeFilesState, FakeLargeFilesEngine, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-large-filter-\(UUID().uuidString)")
        let engine = FakeLargeFilesEngine()
        await engine.use(files)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited },
                                  marker: InFlightMarker(directory: folder.appendingPathComponent("markers")))
        let state = LargeFilesState(engine: engine, actions: actions, sizes: sizes)
        state.runRecorder.store = CleanRunReportStore(directory: folder.appendingPathComponent("runs"))
        state.runRecorder.readFreeSpace = { 100 }
        state.runRecorder.settleDelay = .milliseconds(1)
        await state.scan()?.value
        return (state, engine, folder)
    }

    private static func shown(_ state: LargeFilesState) -> [String] { state.sections.flatMap(\.files).map(\.id) }

    // MARK: Checks

    private static func theScanAsksTheFloorAndTheSizeFilterMovesGroupsThreeAndFourOnly() async throws {
        let (state, engine, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        let minimums = await engine.scanMinimums
        try check(minimums == [100 * megabyte], "the scan asks core's floor, so a filter change keeps the picks: \(minimums)")
        try check(state.filter.minBytes == 500 * megabyte && state.filter.kind == nil, "the page starts at core's default size and every kind")
        try check(shown(state) == ["i1", "i2", "o1", "x1", "e1", "e2"], "at 500 MB the 300 MB audio file of group 3 is hidden; the 150 MB installer stays")
        try check(state.files.map(\.id) == ["i1", "i2", "o1", "x1", "e1", "e2"], "the list holds the rows of the default size")
        state.setSizeFilter(100 * megabyte)
        try check(shown(state).contains("o2"), "at 100 MB it shows")
        state.setSizeFilter(1_000 * megabyte)
        try check(shown(state) == ["i1", "i2", "x1", "e1", "e2"], "at 1 GB groups 3 and 4 lose what is smaller; Installers and group 5 keep theirs")
        state.setSizeFilter(42)
        try check(state.filter.minBytes == 1_000 * megabyte, "a size that is not one of core's choices changes nothing")
    }

    private static func chipsCountTheRowsTheyShowAndGroupFiveShowsOnlyUnderVirtualMachines() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        for kind in LargeFilesLens.allCases {
            let count = state.filter.count(of: kind, in: state.found)
            state.showKind(kind)
            try check(count == shown(state).count, "\(kind.name): the chip's \(count) is the rows the list shows: \(shown(state))")
        }
        state.showKind(.video)
        try check(shown(state) == ["o1"], "under Video group 5's recording is hidden: group 5 shows only under every kind and Virtual machines")
        state.showKind(.virtualMachine)
        try check(shown(state) == ["x1", "e1"], "under Virtual machines the loose disk of group 4 and group 5's machine show")
        try check(!LargeFilesFilter.machinesListedOnly(state.found, minBytes: state.filter.minBytes),
                  "with a movable virtual disk in the list the chip does not say listed only")
        try check(LargeFilesFilter.machinesListedOnly(state.found.filter { $0.id != "x1" }, minBytes: state.filter.minBytes),
                  "with machines in group 5 alone it does")
        state.toggleDetails("x1")
        state.showKind(.audio)
        try check(state.focusedID == nil && state.sections.isEmpty, "a filter that hides the open row closes the panel; no audio at 500 MB")
        state.showAll()
        try check(state.filter.kind == nil && state.filter.minBytes == 500 * megabyte && !state.sections.isEmpty,
                  "Show all returns every kind and keeps the size while that lists something")
        let (small, _, smallFolder) = await make([row("o2", .onlyCopy, 300, lens: "audio")])
        defer { try? FileManager.default.removeItem(at: smallFolder) }
        try check(small.sections.isEmpty && !small.found.isEmpty, "a 300 MB file alone lists nothing at 500 MB")
        small.showAll()
        try check(small.filter.minBytes == 100 * megabyte && shown(small) == ["o2"], "Show all over an empty list lowers the size to core's floor")
    }

    private static func aHiddenPickIsStillAPickAndMoveTakesWhatTheToolbarSays() async throws {
        let (state, engine, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        state.toggle("i1")
        state.toggle("o1")
        state.showKind(.video)
        let line = state.pickLine
        try check(line.text == "2 picked · 1 hidden by filter" && line.hidden == 1, "the toolbar names the pick the filter hides: \(String(describing: line.text))")
        try check(line.figureText == "2 picked · \(LargeFilesFigure(files: state.pickedFiles).text)", "its hover carries the figure: \(line.figureText)")
        try check(state.pickedFiles.map(\.id) == ["i1", "o1"], "the hidden pick is still a pick")
        state.toggle("i1")
        try check(state.isPicked("i1"), "a row the list does not show cannot be unpicked by accident")
        var asked: (ConfirmationCopy, String)?
        await state.requestMove { asked = ($0, $1) }?.value
        let previews = await engine.previewRequests
        try check(previews == [["i1", "o1"]], "Move to Trash previews every pick, shown or not: \(previews)")
        try check(asked?.0.title == "Move 2 files to the Trash?" && asked?.0.message.contains("i1") == true,
                  "the confirmation lists the hidden pick by name: \(String(describing: asked?.0.message))")
        let lines = asked?.0.message.components(separatedBy: "\n") ?? []
        try check(lines.first == "i1 · \(LargeFilesFigure(bytes: 800 * megabyte, isExact: true).text) · hidden by filter" && lines.dropFirst().first?.hasPrefix("o1 · ") == true,
                  "the hidden pick comes first and says it is hidden, though the shown one is larger: \(lines)")
        try check(asked?.0.message.contains("1 of these is hidden by the current filter.") == true, "a sentence counts the hidden picks")
        let previewed = LargeFilesFigure(bytes: (800 + 900) * megabyte, isExact: true).text
        try check(line.figureText.hasSuffix(previewed), "the toolbar's figure is the preview's: \(line.figureText) vs \(previewed)")
        if let asked { state.finishConfirmation(false, previewId: asked.1) }
        // Show brings every pick back into view: every kind, and a size filter low enough for them.
        state.setSizeFilter(1_000 * megabyte)
        state.showAll()
        try check(state.filter.kind == nil && state.filter.minBytes == 500 * megabyte && state.pickLine.hidden == nil,
                  "Show lowers the size filter to the choice that shows every pick: \(state.filter)")
        state.clearPicks()
        try check(state.picked.isEmpty && state.pickLine.text == nil, "Clear clears hidden picks too")
    }

    private static func theStripIgnoresTheKindAndGroupFive() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        let all = state.summary
        try check(all.files == 4 && all.total.bytes == (800 + 150 + 900 + 1_500) * megabyte, "groups 1 to 4 at 500 MB; group 5 frees nothing from here: \(all)")
        state.showKind(.audio)
        try check(state.summary == all, "a kind chip never moves the figure above the list")
        state.setSizeFilter(100 * megabyte)
        try check(state.summary.files == 5, "the size filter does: the 300 MB audio file joins the total")
    }

    private static func theStatusAndTheNoticeSayWhatHappened() async throws {
        let (state, engine, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        try check(LargeFilesPageStatus.of(state) == LookPageStatus(.none, "Review before moving") && LargeFilesToast.of(state) == nil,
                  "a list to review, no notice")
        state.toggle("i1")
        state.toggle("i2")
        await engine.answerMove(FfiLargeFilesMoveReport(
            moveId: "lm1",
            results: [FfiLargeFileMoveResult(fileId: "i1", path: found[0].path, outcome: .movedToTrash, cause: nil, rawError: nil, bytesMoved: 800 * megabyte,
                                             bytesMovedIsUpperBound: false, trashedPath: "/Users/alice/.Trash/i1.bin"),
                      FfiLargeFileMoveResult(fileId: "i2", path: found[1].path, outcome: .failed(reason: .trashFailed, detail: "busy", sourceStillPresent: true), cause: .inUse, rawError: nil, bytesMoved: 0,
                                             bytesMovedIsUpperBound: false, trashedPath: nil)],
            bytesMovedToTrash: 800 * megabyte, bytesMovedIsUpperBound: false, movedCount: 1, failedCount: 1, skippedCount: 0, notAttemptedCount: 0,
            stopped: nil))
        var previewId: String?
        await state.requestMove { previewId = $1 }?.value
        if let previewId { await state.finishConfirmation(true, previewId: previewId)?.value }
        let toast = LargeFilesToast.of(state)
        try check(toast?.title == "1 file in the Trash · frees \(LargeFilesFigure(bytes: 800 * megabyte, isExact: true).text) once it is emptied",
                  "the notice leads with what moved: \(String(describing: toast))")
        try check(toast?.detail == "1 stayed where it was · i2: It is in use." && toast?.mark == .warning,
                  "what stayed and why is its second line (owner item 32): \(String(describing: toast?.detail))")
        try check(LargeFilesPageStatus.of(state) == LookPageStatus(.ok, "Moved to the Trash"), "the title says the move happened")
        state.dismissNotice()
        try check(LargeFilesToast.of(state) == nil && state.lastMove == nil && LargeFilesPageStatus.of(state).text == "Review before moving",
                  "closing the notice takes its Undo and problem with it")
    }

    /// R4: with Finder switched off the move's notice says so and offers the Automation pane
    /// where Empty Trash was; after a refused Empty Trash it says the Trash wasn't emptied; access granted brings Empty Trash back.
    private static func theNoticeSaysWhenFinderIsOff() async throws {
        let (state, engine, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        state.toggle("i1")
        await engine.answerMove(FfiLargeFilesMoveReport(
            moveId: "lm2",
            results: [FfiLargeFileMoveResult(fileId: "i1", path: found[0].path, outcome: .movedToTrash, cause: nil, rawError: nil, bytesMoved: 800 * megabyte,
                                             bytesMovedIsUpperBound: false, trashedPath: "/Users/alice/.Trash/i1.bin")],
            bytesMovedToTrash: 800 * megabyte, bytesMovedIsUpperBound: false, movedCount: 1, failedCount: 0, skippedCount: 0, notAttemptedCount: 0,
            stopped: nil))
        var previewId: String?
        await state.requestMove { previewId = $1 }?.value
        if let previewId { await state.finishConfirmation(true, previewId: previewId)?.value }
        let asked = LargeFilesToast.of(state, finder: .notVerified("not asked"))
        try check(asked?.finderOff == false && asked?.detail == LargeFilesToast.undoLine, "Finder never asked: Empty Trash as today")
        let off = LargeFilesToast.of(state, finder: .blocked("off"))
        try check(off?.finderOff == true && off?.detail == "macOS has turned off TinySift’s control of Finder.",
                  "Finder off: the reason replaces the Undo line: \(String(describing: off?.detail))")
        state.noteEmptyTrashRefused()
        let refused = LargeFilesToast.of(state, finder: .blocked("off"))
        try check(refused?.title == "The Trash wasn’t emptied: macOS hasn’t let TinySift ask Finder to empty it." && refused?.finderOff == true
                    && refused?.mark == .warning && state.canUndo, "a refused run keeps the notice, its Undo and the way to the pane")
        await engine.failUndo(.Io(detail: "The Trash is busy"))
        await state.undo()?.value
        let undoFailed = LargeFilesToast.of(state, finder: .blocked("off"))
        try check(state.problem != nil && undoFailed?.detail == state.problem,
                  "a failed Undo shows under the refusal, never hidden: \(String(describing: undoFailed))")
        let granted = LargeFilesToast.of(state, finder: .observed("allowed"))
        try check(granted?.finderOff == false && granted?.title.contains("in the Trash") == true, "access granted: Empty Trash again")
        try check(!LargeFilesTrash.finderRefused(nil), "no run, no refusal")
        state.dismissNotice()
        try check(!state.emptyTrashRefused && LargeFilesToast.of(state, finder: .blocked("off")) == nil, "closing the notice forgets it")
    }

    private static func copiesOfArchivesAndDownloadsNameTheirFacts() throws {
        let archive = FfiLargeFile(id: "a", path: "/Users/alice/Downloads/Projects-2025.zip", name: "Projects-2025", group: "copies",
                                   reason: "Its contents sit unpacked beside it in Projects-2025", freesBytes: 1_310 * megabyte, freesIsExact: true,
                                   matchedAppPath: nil, lens: "archive", extractedPath: "/Users/alice/Downloads/Projects-2025", extractedEntries: 1_204)
        let details = LargeFilesDetails(file: archive, modified: nil)
        try check(details.kind == "Archive · .zip", "an archive copy is an archive, not a video: \(details.kind)")
        try check(details.goes == "Projects-2025.zip" && details.stays == "Projects-2025 · \(1_204.formatted()) items",
                  "Goes and Stays name the archive and its unpacked folder: \(String(describing: details.stays))")
        try check(details.ifRemoved.hasPrefix("Projects-2025 stays"), "removing it keeps the folder: \(details.ifRemoved)")
        let download = FfiLargeFile(id: "d", path: "/Users/alice/Downloads/ubuntu.iso", name: "ubuntu", group: "only_copy",
                                    reason: "Disk image from ubuntu.com · changed 3 days ago", freesBytes: 2_400 * megabyte, freesIsExact: true,
                                    matchedAppPath: nil, lens: "installer", downloadedFrom: "ubuntu.com")
        try check(LargeFilesDetails(file: download, modified: nil).from == "ubuntu.com", "the panel's From is core's host")
        try check(LargeFilesLens(file: download) == .installer && LargeFilesLens(file: row("z", .otherLarge, 600, lens: "something-new")) == .other,
                  "an unknown lens reads as Other")
    }

    /// Finding 1: core scans at its floor, so its walk hands over files that free nothing from 100 MB. One it found follows the size
    /// filter by the size it shares; an installer's does not (group 2's 100 MB).
    private static func aFileThatFreesNothingFollowsTheSizeFilterWhenTheWalkFoundIt() async throws {
        func freesNothing(_ id: String, walk: Bool) -> FfiLargeFile {
            FfiLargeFile(id: id, path: "/Users/alice/Documents/\(id).bin", name: id, group: LargeFilesGroup.elsewhere.rawValue,
                         reason: "Frees nothing: another copy on this Mac uses the same space", freesBytes: 0, freesIsExact: true,
                         matchedAppPath: nil, kind: walk ? "File" : "Installer", sharedBytes: 300 * megabyte, lens: "other",
                         followsSizeFilter: walk)
        }
        let n1 = freesNothing("n1", walk: true), n2 = freesNothing("n2", walk: false)
        let (state, _, folder) = await make(found + [n1, n2])
        defer { try? FileManager.default.removeItem(at: folder) }
        // The walk's clone follows the size filter by the size it shares; the installer's keeps its own floor.
        func hidden(_ file: FfiLargeFile, at minBytes: UInt64) -> Bool {
            !LargeFilesFilter(kind: nil, minBytes: minBytes).passesSize(file)
        }
        try check(hidden(n1, at: 500 * megabyte) && !hidden(n2, at: 500 * megabyte),
                  "at 500 MB: the walk's 300 MB clone is hidden, the installer's stays")
        try check(!hidden(n1, at: 100 * megabyte), "at 100 MB it shows, by the size it shares")
        try check(hidden(n1, at: 1_000 * megabyte) && !hidden(n2, at: 1_000 * megabyte),
                  "at 1 GB it is hidden again; the installer's keeps its own floor")
        // The state the checks drive hides the clone at its default size too.
        try check(!shown(state).contains("n1"), "the state does not list the clone at the default size: \(shown(state))")
    }

    /// Finding 2: Move takes every pick; when the filters hide all of them, the confirmation says so, by name and in a sentence.
    private static func aMoveOfHiddenPicksNamesThemFirst() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        state.toggle("o1")
        state.showKind(.audio)
        try check(state.sections.isEmpty && state.canMove, "under Audio nothing is listed at 500 MB, and the hidden pick can still move")
        var asked: ConfirmationCopy?
        await state.requestMove { copy, _ in asked = copy }?.value
        try check(asked?.message.hasPrefix("o1 · \(LargeFilesFigure(bytes: 900 * megabyte, isExact: true).text) · hidden by filter") == true
                    && asked?.message.contains("It is hidden by the current filter.") == true,
                  "a move of one hidden pick names it and says it is hidden: \(String(describing: asked?.message))")
        let copy = LargeFilesCopy.confirmation([found[0], found[2]], hidden: ["i1", "o1"])
        try check(copy.message.contains("All of them are hidden by the current filter."), "every pick hidden: \(copy.message)")
        try check(!LargeFilesCopy.confirmation([found[0]]).message.contains("hidden"), "nothing hidden, no word about it")
    }

    /// Finding 4b: core refuses an archive picked with a file of its unpacked copy, and a copy with its original; the page names the
    /// pair and asks for nothing.
    private static func aCopyPickedWithWhatMustStayIsNamedBeforeAnythingIsAsked() async throws {
        let archive = FfiLargeFile(id: "a", path: "/Users/alice/Downloads/Projects.zip", name: "Projects", group: "copies",
                                   reason: "Its contents sit unpacked beside it in Projects", freesBytes: 1_310 * megabyte, freesIsExact: true,
                                   matchedAppPath: nil, lens: "archive", extractedPath: "/Users/alice/Downloads/Projects", extractedEntries: 3)
        let inside = FfiLargeFile(id: "b", path: "/Users/alice/Downloads/Projects/notes.bin", name: "notes", group: "other_large",
                                  reason: "BIN file · not changed for 200 days", freesBytes: 600 * megabyte, freesIsExact: true,
                                  matchedAppPath: nil, lens: "other")
        let beside = FfiLargeFile(id: "c", path: "/Users/alice/Downloads/Projects-old/notes.bin", name: "notes-old", group: "other_large",
                                  reason: "BIN file · not changed for 200 days", freesBytes: 600 * megabyte, freesIsExact: true,
                                  matchedAppPath: nil, lens: "other")
        let (state, engine, folder) = await make([archive, inside, beside])
        defer { try? FileManager.default.removeItem(at: folder) }
        state.toggle("a")
        state.toggle("b")
        let task = state.requestMove { _, _ in }
        let previews = await engine.previewRequests
        try check(task == nil && previews.isEmpty, "nothing is previewed")
        try check(state.problem == "Unpick “Projects” or “notes”: an archive goes only while its unpacked copy stays.",
                  "the problem line names the pair: \(String(describing: state.problem))")
        state.toggle("b")
        state.toggle("c")
        await state.requestMove { _, _ in }?.value
        let asked = await engine.previewRequests
        try check(asked == [["a", "c"]] && state.problem == nil, "a folder whose name only starts the same is no conflict: \(asked)")
        let original = FfiLargeFile(id: "k", path: "/Users/alice/Movies/talk.mp4", name: "talk", group: "only_copy", reason: "Video",
                                    freesBytes: 900 * megabyte, freesIsExact: true, matchedAppPath: nil, lens: "video")
        let copy = FfiLargeFile(id: "m", path: "/Users/alice/Movies/talk.mkv", name: "talk", group: "copies", reason: "Same length",
                                freesBytes: 900 * megabyte, freesIsExact: true, matchedAppPath: nil, keeperPath: original.path, lens: "video")
        let pair = LargeFilesPickConflict.first(in: [original, copy])
        try check(pair?.copy.id == "m" && pair?.text.hasSuffix("a copy goes only while its original stays.") == true,
                  "a video copy with its original: \(String(describing: pair?.text))")
    }

    /// Finding 7: a new list starts on every kind; the size filter is the person's and stays.
    private static func aNewScanShowsEveryKindAndKeepsTheSize() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        state.showKind(.video)
        state.setSizeFilter(1_000 * megabyte)
        await state.scan()?.value
        try check(state.filter.kind == nil && state.filter.minBytes == 1_000 * megabyte, "the chip resets, the size stays: \(state.filter)")
    }

    /// UR-L3: while no kind filters only `All` reads pressed; a kind chip presses itself instead and unpresses `All`; `All` clears the kind
    /// and leaves the size filter alone; pressing the filtering chip again clears it, as before. UR-L2: the size chip's label is the floor.
    private static func allAndTheSizeChipFollowTheFilters() async throws {
        let kinds = LargeFilesLens.allCases
        func allPressed(_ shown: LargeFilesLens?) -> Bool { LookKindChipsRows.allPressed(shown: shown) }
        func pressed(_ kind: LargeFilesLens, _ shown: LargeFilesLens?) -> Bool { LookKindChipsRows.kindPressed(kind, shown: shown) }
        func next(_ shown: LargeFilesLens?, _ tapped: LargeFilesLens) -> LargeFilesLens? { LookKindChipsRows.next(after: shown, tapped: tapped) }
        try check(LookKindChipsRows.allTitle == "All" && allPressed(nil) && kinds.allSatisfy { !pressed($0, nil) },
                  "with every kind shown only All reads pressed")
        try check(!allPressed(.video) && pressed(.video, .video) && kinds.filter { $0 != .video }.allSatisfy { !pressed($0, .video) },
                  "a kind picked presses that chip alone and unpresses All")
        try check(next(nil, .video) == .video && next(.video, .audio) == .audio && next(.video, .video) == nil,
                  "a kind picks itself; pressing the filtering chip again clears it")
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        try check(state.filter.floorLabel == "\(CleanCopy.bytes(500 * megabyte).replacingOccurrences(of: " ", with: "\u{00A0}")) or larger",
                  "the size chip names the floor: \(state.filter.floorLabel)")
        state.showKind(next(state.filter.kind, .video))
        state.setSizeFilter(1_000 * megabyte)
        state.showKind(nil)
        try check(state.filter.kind == nil && state.filter.minBytes == 1_000 * megabyte && state.filter.floorLabel.hasSuffix("or larger"),
                  "All clears the kind and leaves the size filter alone: \(state.filter)")
    }

    /// The kind chips wrap at a narrow window, and the panel narrows the page by its room: the row keeps the taller state's height, so
    /// the list under it does not move when the panel opens or closes.
    private static func theChipRowKeepsOneHeightWithThePanelOpenOrClosed() throws {
        let gap: CGFloat = 8, chip: CGFloat = 28
        // Six chips about as wide as the app draws them, with their names and compact.
        let full = [86, 123, 108, 174, 88, 88].map { CGSize(width: $0, height: chip) }
        let compact = [56, 56, 56, 77, 56, 56].map { CGSize(width: $0, height: chip) }
        try check(LookKindChipsRows.lines(full.map(\.width), width: 707, spacing: gap) == [[0, 1, 2, 3, 4, 5]]
                    && LookKindChipsRows.lines(full.map(\.width), width: 706, spacing: gap).count == 2,
                  "chips pack left to right and wrap when the next one does not fit")
        // A 1,100 pt window: the column is 770 with the panel closed, 346 open (its 424 pt room), less the row's 20 pt insets.
        let closed: CGFloat = 770 - 40, open = closed - StatsDetailPanelLayout.pagePadding(isOpen: true)
        let shut = LookKindChipsRows.height(full, width: closed, spacing: gap, lineSpacing: gap)
        let opened = LookKindChipsRows.height(compact, width: open, spacing: gap, lineSpacing: gap)
        try check(shut == chip && opened == chip * 2 + gap, "without a reserve the row would grow a line when the panel opens: \(shut) vs \(opened)")
        let steady = LookKindChipsRows.steadyHeight(full: full, compact: compact, closed: closed, open: open, spacing: gap, lineSpacing: gap)
        try check(steady == opened && steady >= shut, "the row keeps the taller state's height in both: \(steady)")
    }
}
