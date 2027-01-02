import Foundation
import TinyEngine

/// Large Files: the page scans on a click only, lists its groups, picks, words the confirmation, moves through core's
/// one preview, offers Undo and the red Empty Trash, and writes the run report. A fake engine answers; nothing touches
/// the filesystem except the check's own temp folder.
@MainActor enum LargeFilesTests {
    private static let megabyte: UInt64 = 1_000_000

    /// A size as the screen prints it, in this Mac's own number format (a no-break space before the unit).
    private static func size(_ megabytes: UInt64) -> String { CleanCopy.bytes(megabytes * megabyte).replacingOccurrences(of: " ", with: "\u{00A0}") }

    static func run() async throws {
        try await nothingScansOnInit()
        try await aScanListsTheInstallersGroupInCoresOrder()
        try await groupsComeInOrderEmptyOnesAreAbsentAndOnlyInstallersHavePickAll()
        try await scanFailuresAreSaidInWords()
        try await aRescanThatStopsOrFailsGivesTheListBack()
        try await aRescanKeepsTheListToLookAt()
        try await picksAndPickAll()
        try figuresAreMarkedWhenCoreCannotVouchForThem()
        try await theConfirmationNamesTheLargestFiveThenTheRest()
        try await aConfirmedMoveRunsTheOnePreviewOnceAndWritesTheReport()
        try await aCancelledConfirmationSpendsNothing()
        try await filesThatStayAreSaidByCause()
        try await undoPutsTheFilesBackWhereTheyWere()
        try await aHeldFileLeavesThePicksAndAStalePreviewClearsTheList()
        try await emptyTrashAsksInRedThroughTheTrashRow()
        try await stopEndsTheMoveBeforeTheNextFile()
        print(
            "PASS: 15 Large Files checks (no scan on init, Installers in core's order, the three groups in GR1 order with Pick all on Installers only and N more, scan failures, a stopped or failed rescan gives the list, picks and Undo back, a rescan keeps the list on the sheet with its ticks locked, picks and Pick all, inexact figures, confirmation of the largest five then N more, one preview run once with its run report, cancel spends nothing, causes for files that stay, Undo, held and stale previews, red Empty Trash, Stop ends a move before the next file with the notice's words and Undo for what moved)"
        )
    }

    // MARK: Fixtures

    private static func file(_ index: Int, _ megabytes: UInt64, exact: Bool = true, app: String = "Cap") -> FfiLargeFile {
        FfiLargeFile(id: "l1-\(index)", path: "/Users/alice/Downloads/\(app)-\(index).dmg", name: "\(app) \(index) installer", group: "installers",
                     reason: "\(app) is installed in Applications", freesBytes: megabytes * megabyte, freesIsExact: exact,
                     matchedAppPath: "/Applications/\(app).app")
    }

    private static func moved(_ file: FfiLargeFile) -> FfiLargeFileMoveResult {
        FfiLargeFileMoveResult(fileId: file.id, path: file.path, outcome: .movedToTrash, cause: nil, rawError: nil, bytesMoved: file.freesBytes,
                               bytesMovedIsUpperBound: false, trashedPath: "/Users/alice/.Trash/\(file.name)")
    }

    private struct Rig {
        let state: LargeFilesState
        let actions: ActionState
        let engine: FakeLargeFilesEngine
        let reports: URL
        let markers: URL
        let cleanup: () -> Void
    }

    private static func make(_ files: [FfiLargeFile]) async -> Rig {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-large-files-\(UUID().uuidString)")
        let markers = folder.appendingPathComponent("markers"), reports = folder.appendingPathComponent("runs")
        let engine = FakeLargeFilesEngine()
        await engine.use(files)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: markers))
        let state = LargeFilesState(engine: engine, actions: actions)
        state.runRecorder.store = CleanRunReportStore(directory: reports)
        state.runRecorder.readFreeSpace = { 100 }
        state.runRecorder.settleDelay = .milliseconds(1)
        return Rig(state: state, actions: actions, engine: engine, reports: reports, markers: markers, cleanup: { try? FileManager.default.removeItem(at: folder) })
    }

    // MARK: Checks

    private static func nothingScansOnInit() async throws {
        let rig = await make([file(0, 500)])
        defer { rig.cleanup() }
        await Task.yield()
        let calls = await rig.engine.calls
        try check(rig.state.phase == .idle && rig.state.files.isEmpty && calls.isEmpty, "a new state is idle and asks core nothing (PL1)")
    }

    private static func aScanListsTheInstallersGroupInCoresOrder() async throws {
        let rig = await make([file(0, 600), file(1, 300), file(2, 150)])
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        try check(rig.state.checked == 4_210 && LargeFilesCopy.checked(rig.state.checked) == "\(UInt64(4_210).formatted()) checked",
                  "the scan counts core's entries, never its 0 and 1 markers (status-display SR7)")
        let sections = rig.state.sections
        try check(rig.state.phase == .found && sections.count == 1 && sections[0].group == .installers
                  && sections[0].group.title == "Installers" && sections[0].files.map(\.id) == ["l1-0", "l1-1", "l1-2"],
                  "one Installers group, rows in core's order")
        try check(sections[0].total.text == size(1_050), "the group total is what its rows free: \(sections[0].total.text)")
        try check(sections[0].files[0].reason == "Cap is installed in Applications", "the reason is core's sentence, never made up here")
        let empty = await make([])
        defer { empty.cleanup() }
        await empty.state.scan()?.value
        try check(empty.state.phase == .found && empty.state.sections.isEmpty, "an empty group is not drawn")
    }

    private static func groupsComeInOrderEmptyOnesAreAbsentAndOnlyInstallersHavePickAll() async throws {
        func row(_ index: Int, _ group: String, _ megabytes: UInt64) -> FfiLargeFile {
            FfiLargeFile(id: "l1-\(index)", path: "/Users/alice/Documents/f\(index).bin", name: "f\(index)", group: group,
                         reason: "reason \(index)", freesBytes: megabytes * megabyte, freesIsExact: true, matchedAppPath: nil)
        }
        // Core hands the groups in any order; the page draws GR1's, and each group keeps core's order.
        let mixed = [row(0, "other_large", 900), row(1, "only_copy", 800), row(2, "installers", 700), row(3, "only_copy", 600),
                     row(4, "other_large", 500)]
        let rig = await make(mixed)
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        let sections = rig.state.sections
        try check(sections.map(\.group) == [.installers, .onlyCopy, .otherLarge], "Installers, May be your only copy, Other large files")
        try check(sections.map { $0.files.map(\.id) } == [["l1-2"], ["l1-1", "l1-3"], ["l1-0", "l1-4"]], "rows keep core's order inside a group")
        try check(sections.map(\.group.title) == ["Installers", "May be your only copy", "Other large files"], "the titles, none claiming a comparison nobody made")
        try check(LargeFilesGroup.allCases.map(\.canPickAll) == [true, true, false, false, false, false], "only Copies and Installers have Pick all (GR1)")
        rig.state.togglePickAll(.onlyCopy)
        rig.state.togglePickAll(.otherLarge)
        try check(rig.state.picked.isEmpty, "Pick all on a group without it picks nothing")
        rig.state.toggle("l1-1")
        try check(rig.state.picked == ["l1-1"], "each row of the other groups still has its own pick")
        let onlyOther = await make([row(0, "other_large", 900)])
        defer { onlyOther.cleanup() }
        await onlyOther.state.scan()?.value
        try check(onlyOther.state.sections.map(\.group) == [.otherLarge], "a group with no rows is not drawn")
        // A group past its limit ends in "N more" for the rest.
        let long = await make((0..<8).map { row($0, "other_large", UInt64(900 - $0)) })
        defer { long.cleanup() }
        await long.state.scan()?.value
        let section = long.state.sections[0]
        try check(section.shown(expanded: false).count == LargeFilesCopy.sectionLimit && section.hidden.map(\.id) == ["l1-5", "l1-6", "l1-7"]
                  && section.shown(expanded: true).count == 8, "five rows shown, the rest behind N more, all once opened")
        long.state.toggle("l1-6")
        let more = LargeFilesCopy.more(section.hidden, picked: long.state.picked)
        try check(more.name == "3 more" && more.note == "1 picked", "the N more row says how many it hides and how many of them are picked")
        let fits = await make((0..<5).map { row($0, "other_large", UInt64(900 - $0)) })
        defer { fits.cleanup() }
        await fits.state.scan()?.value
        try check(fits.state.sections[0].hidden.isEmpty, "a group within its limit has no N more row")
    }

    private static func scanFailuresAreSaidInWords() async throws {
        let busy = await make([])
        defer { busy.cleanup() }
        await busy.engine.failScan(.Busy)
        await busy.state.scan()?.value
        try check(busy.state.phase == .failed(message: LargeFilesState.busyMessage), "a busy core is said as busy")
        let other = await make([])
        defer { other.cleanup() }
        other.state.writeElsewhere = { true }
        try check(other.state.scan() == nil && other.state.phase == .idle, "a scan waits while a write elsewhere holds core's gate")
        let cancelled = await make([file(0, 500)])
        defer { cancelled.cleanup() }
        let task = cancelled.state.scan()
        cancelled.state.cancel()
        await task?.value
        try check(cancelled.state.phase == .cancelled && cancelled.state.files.isEmpty, "a cancelled scan keeps no result")
    }

    /// Scan Again over a finished list, stopped or failed: the list, the picks, the filters, the date and the move's Undo are as before it;
    /// only a scan that finishes replaces them.
    private static func aRescanThatStopsOrFailsGivesTheListBack() async throws {
        let rig = await make([file(0, 600), file(1, 300), file(2, 150)])
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        rig.state.toggle("l1-0")
        var shown: [String] = []
        await rig.state.requestMove { shown.append($1) }?.value
        await rig.state.finishConfirmation(true, previewId: shown[0])?.value
        rig.state.toggle("l1-2")
        rig.state.showKind(.other)
        let scannedAt = rig.state.scannedAt, filter = rig.state.filter, notice = rig.state.notice
        func isAsBefore() -> Bool {
            rig.state.phase == .found && rig.state.found.map(\.id) == ["l1-1", "l1-2"] && rig.state.picked == ["l1-2"]
                && rig.state.filter == filter && rig.state.scannedAt == scannedAt && rig.state.notice == notice && rig.state.lastMove?.moveID == "lm1"
        }
        try check(scannedAt != nil && notice != nil && isAsBefore(), "a list with a pick, a chip and an Undo: \(rig.state.phase)")
        // Stop on the button.
        let stopped = rig.state.scan()
        try check(rig.state.isScanning && !rig.state.canUndo, "the rescan runs and offers no Undo")
        rig.state.cancel()
        try check(isAsBefore() && rig.state.problem == nil, "Stop gives the list back at once")
        try check(!rig.state.canUndo && !rig.state.canMove && rig.state.scanBlocked, "its Undo, Move and Scan wait until core has ended the scan")
        let waiting = BoardLargeFilesSheet.make(files: rig.state, folder: nil, now: Date())
        let line = BoardLargeFilesSheet.Result.of(rig.state, finder: .observed("read"))
        try check(waiting.moveHeld == BoardLargeFilesSheet.waitForOperation && line?.dismissable == false, "the sheet says why Move waits, and no × drops the Undo")
        await stopped?.value
        try check(rig.state.canUndo && rig.state.canMove && !rig.state.scanBlocked, "then all three are back")
        try check(isAsBefore() && rig.state.problem == nil, "and the stopped scan's late answer changes nothing")
        // Core answers that it was cancelled.
        await rig.engine.failScan(.Cancelled)
        await rig.state.scan()?.value
        try check(isAsBefore() && rig.state.problem == nil, "a scan core cancelled gives the list back too")
        // A failure gives it back and says so.
        await rig.engine.failScan(.Busy)
        await rig.state.scan()?.value
        try check(isAsBefore() && rig.state.problem == LargeFilesState.busyMessage, "a busy core keeps the list and says why: \(String(describing: rig.state.problem))")
        await rig.engine.failScan(.Unsupported(detail: "The disk went away"))
        await rig.state.scan()?.value
        try check(isAsBefore() && rig.state.problem?.hasPrefix(LargeFilesState.rescanFailed("")) == true,
                  "a failed scan keeps the list and says it is the earlier one: \(String(describing: rig.state.problem))")
        await rig.engine.failScan(.Cancelled)
        await rig.state.scan()?.value
        try check(isAsBefore() && rig.state.problem == nil, "a later stopped scan does not repeat the failure: \(String(describing: rig.state.problem))")
        // The picks that came back still move, and Undo still names the move core holds.
        await rig.state.undo()?.value
        let undone = await rig.engine.undoRequests
        try check(undone == ["lm1"] && rig.state.found.map(\.id) == ["l1-0", "l1-1", "l1-2"], "Undo works after a stopped scan: \(undone)")
        // A Trash emptied while the rescan runs takes the Undo with it.
        shown = []
        await rig.state.requestMove { shown.append($1) }?.value
        await rig.state.finishConfirmation(true, previewId: shown[0])?.value
        try check(rig.state.canUndo, "a second move has its Undo")
        await rig.engine.failScan(nil)
        let emptied = rig.state.scan()
        rig.state.trashEmptied()
        rig.state.cancel()
        await emptied?.value
        try check(rig.state.phase == .found && rig.state.lastMove == nil && !rig.state.canUndo && rig.state.notice != nil,
                  "Stop never brings back an Undo whose files are gone")
        // A scan that finishes replaces it all.
        await rig.state.scan()?.value
        try check(rig.state.phase == .found && rig.state.picked.isEmpty && rig.state.filter.kind == nil && rig.state.notice == nil && rig.state.found.count == 3,
                  "a finished rescan starts a new list")
        // Stop that reaches core after it finished: core holds only the new list, so the page shows that one.
        rig.state.toggle("l1-0")
        await rig.engine.use([file(7, 900)])
        await rig.engine.finishDespiteStop()
        let late = rig.state.scan()
        rig.state.cancel()
        try check(rig.state.picked == ["l1-0"] && rig.state.found.count == 3, "the earlier list is back until core answers")
        await late?.value
        try check(rig.state.phase == .found && rig.state.found.map(\.id) == ["l1-7"] && rig.state.picked.isEmpty && !rig.state.scanBlocked,
                  "then the page shows the list core holds: \(rig.state.found.map(\.id))")
    }

    /// D291: while a scan runs again the sheet keeps the earlier list to look at, with its ticks locked and one line over it.
    private static func aRescanKeepsTheListToLookAt() async throws {
        let rig = await make([file(0, 600), file(1, 300), file(2, 150)])
        defer { rig.cleanup() }
        let first = rig.state.scan()
        try check(!rig.state.keepsList && rig.state.rescan == nil, "a first scan has no list to keep")
        await first?.value
        rig.state.toggle("l1-0")
        var shown: [String] = []
        await rig.state.requestMove { shown.append($1) }?.value
        await rig.state.finishConfirmation(true, previewId: shown[0])?.value
        rig.state.toggle("l1-2")
        let caption = BoardLargeFilesSheet.make(files: rig.state, folder: nil, now: Date()).caption
        let stopped = rig.state.scan()
        try check(rig.state.keepsList && rig.state.found.map(\.id) == ["l1-1", "l1-2"] && rig.state.picked == ["l1-2"], "the list and its tick stay")
        rig.state.toggle("l1-1")
        rig.state.togglePickAll(.installers)
        rig.state.clearPicks()
        try check(rig.state.ticksLocked && rig.state.picked == ["l1-2"] && !rig.state.canMove && !rig.state.canUndo, "and nothing changes or moves it")
        try check(rig.state.rescan?.words.hasPrefix("Scanning again") == true, "the line says a scan runs again")
        let sheet = BoardLargeFilesSheet.make(files: rig.state, folder: nil, now: Date())
        try check(sheet.caption == caption && sheet.footerWords == CleanCopy.waitForScan && sheet.moveHeld == CleanCopy.waitForScan,
                  "the caption dates the list shown and the footer says what Move waits for: \(sheet.caption), \(sheet.footerWords)")
        try check(BoardLargeFilesSheet.Result.of(rig.state, finder: .observed("read")) == nil, "the last move's line is away while the scan runs")
        rig.state.showKind(.other)
        rig.state.cancel()
        try check(rig.state.phase == .found && !rig.state.keepsList && rig.state.picked == ["l1-2"] && rig.state.filter.kind == .other,
                  "Stop leaves the list as it is on screen, with the chip pressed meanwhile")
        await stopped?.value
        try check(rig.state.canUndo && BoardLargeFilesSheet.Result.of(rig.state, finder: .observed("read")) != nil, "and Undo is back once core has ended")
        await rig.engine.failScan(.Unsupported(detail: "The disk went away"))
        await rig.state.scan()?.value
        try check(rig.state.phase == .found && rig.state.found.count == 2 && rig.state.problem?.hasPrefix(LargeFilesState.rescanFailed("")) == true,
                  "a failure keeps it and says so: \(String(describing: rig.state.problem))")
        await rig.engine.failScan(nil)
        await rig.state.scan()?.value
        try check(rig.state.found.count == 3 && rig.state.picked.isEmpty && rig.state.filter.kind == nil && rig.state.lastMove == nil && rig.state.problem == nil,
                  "a finished scan starts a new list")
    }

    private static func picksAndPickAll() async throws {
        let rig = await make([file(0, 600), file(1, 300), file(2, 150)])
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        rig.state.toggle("l1-1")
        try check(rig.state.picked == ["l1-1"] && LargeFilesCopy.bar(rig.state.pickedFiles) == "1 picked · \(size(300))", "one pick and the bar's sentence")
        rig.state.togglePickAll(.installers)
        try check(rig.state.picked.count == 3 && rig.state.sections[0].allPicked, "Pick all picks every row")
        rig.state.togglePickAll(.installers)
        try check(rig.state.picked.isEmpty && LargeFilesCopy.bar(rig.state.pickedFiles) == "Nothing picked", "with all picked the same button clears them")
        rig.state.toggle("forged")
        try check(rig.state.picked.isEmpty, "only listed files can be picked")
        try check(rig.state.sections[0].files.map(\.id) == ["l1-0", "l1-1", "l1-2"], "rows do not move when picked")
    }

    private static func figuresAreMarkedWhenCoreCannotVouchForThem() throws {
        let exact = LargeFilesFigure(files: [file(0, 1_200)]), partly = LargeFilesFigure(files: [file(0, 1_200), file(1, 300, exact: false)])
        try check(exact.text == size(1_200) && exact.mark == .exact, "an exact figure has no mark: \(exact.text)")
        try check(partly.mark == .upTo && partly.text == "up\u{00A0}to\u{00A0}" + size(1_500) && partly.spoken.hasPrefix("up to"), "an inexact sum is an upper bound: \(partly.text)")
    }

    private static func theConfirmationNamesTheLargestFiveThenTheRest() async throws {
        let files = (0..<7).map { file($0, UInt64(700 - $0 * 100)) }
        let rig = await make(files)
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        rig.state.togglePickAll(.installers)
        var shown: [(ConfirmationCopy, String)] = []
        await rig.state.requestMove { shown.append(($0, $1)) }?.value
        guard let (copy, _) = shown.first else { throw CheckFailure(message: "no confirmation was presented") }
        let lines = copy.message.split(separator: "\n").map(String.init)
        try check(copy.title == "Move 7 files to the Trash?" && !copy.isDestructive && copy.confirmLabel == "Move to Trash",
                  "the title counts the files and Move to Trash is not red (it can be undone): \(copy.title)")
        try check(lines.count >= 6 && lines[0].hasPrefix("Cap 0 installer · 700") && lines[4].hasPrefix("Cap 4 installer")
                  && lines[5] == "and 2 more", "the largest five, then \"and 2 more\": \(lines)")
        try check(copy.message.contains("free \(size(2_800)) once it is emptied"), "it says what emptying frees: \(copy.message)")
        try check(!copy.message.contains("only copy"), "installers are not anyone's only copy, so the dialog does not say so")
        var video = file(7, 900), other = file(8, 800)
        video.group = LargeFilesGroup.onlyCopy.rawValue
        other.group = LargeFilesGroup.onlyCopy.rawValue
        try check(LargeFilesCopy.confirmation([video]).message.contains("It may be your only copy. It goes to the Trash and frees"),
                  "one that may be the only copy says so, in the singular: \(LargeFilesCopy.confirmation([video]).message)")
        try check(LargeFilesCopy.confirmation([video, files[0], files[1]]).message.contains("1 of them may be your only copy. They go"),
                  "a mixed pick counts them (TR1)")
        try check(LargeFilesCopy.confirmation([video, other]).message.contains("Each may be your only copy."), "and a pick of nothing else says each may be")
    }

    private static func aConfirmedMoveRunsTheOnePreviewOnceAndWritesTheReport() async throws {
        let files = [file(0, 600), file(1, 300), file(2, 150)]
        let rig = await make(files)
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        rig.state.toggle("l1-0")
        rig.state.toggle("l1-2")
        var shown: [(ConfirmationCopy, String)] = []
        await rig.state.requestMove { shown.append(($0, $1)) }?.value
        let previewed = await rig.engine.previewRequests
        try check(previewed == [["l1-0", "l1-2"]], "the preview is built from exactly the picked IDs: \(previewed)")
        let id = shown[0].1
        let run = rig.state.finishConfirmation(true, previewId: id)
        try check(rig.state.isWorking && rig.state.isBusy, "the move holds the screen's gate while it runs")
        await run?.value
        await rig.state.runRecorder.settled()
        let moves = await rig.engine.moveRequests
        try check(moves == ["lp1"], "core runs the confirmed preview, once: \(moves)")
        try check(rig.state.files.map(\.id) == ["l1-1"] && rig.state.picked.isEmpty, "what moved leaves the list and the picks")
        try check(rig.state.lastMove?.moved == 2 && rig.state.canUndo && rig.state.notice?.contains("2 files in the Trash") == true
                  && rig.state.notice?.contains("frees \(size(750))") == true, "the notice says what moved and what emptying frees: \(String(describing: rig.state.notice))")
        try check(rig.state.finishConfirmation(true, previewId: id) == nil, "a preview answers once")
        let names = CleanRunReportStore(directory: rig.reports).names()
        try check(names.count == 1, "one run report is written: \(names)")
        let report = try CleanRunReportStore(directory: rig.reports).read(names[0])
        try check(report.confirmedTrashBytes == 750 * megabyte && report.bytesMovedToTrash == 750 * megabyte && report.bytesFreed == 0
                  && report.items.count == 2 && report.items.allSatisfy { $0.outcome == "movedToTrash" && $0.freedBytes == 0 && $0.category == "large-files-installers" },
                  "the report holds the plan, what each file did and that nothing was freed yet: \(report)")
        try check(report.freeSpace.count >= 2, "with the free-space readings before and after")
    }

    private static func aCancelledConfirmationSpendsNothing() async throws {
        let rig = await make([file(0, 600)])
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        rig.state.toggle("l1-0")
        var shown: [(ConfirmationCopy, String)] = []
        await rig.state.requestMove { shown.append(($0, $1)) }?.value
        try check(rig.state.finishConfirmation(false, previewId: shown[0].1) == nil, "Cancel starts no run")
        let moves = await rig.engine.moveRequests
        try check(moves.isEmpty && rig.state.picked == ["l1-0"] && rig.state.files.count == 1 && !rig.state.isWorking,
                  "nothing moved and the picks stay as they were")
        try check(rig.state.finishConfirmation(true, previewId: shown[0].1) == nil, "and the dropped preview cannot be confirmed later")
    }

    private static func filesThatStayAreSaidByCause() async throws {
        let files = [file(0, 600), file(1, 300), file(2, 150)]
        let rig = await make(files)
        defer { rig.cleanup() }
        let skipped = FfiLargeFileMoveResult(fileId: "l1-1", path: files[1].path, outcome: .skipped(reason: .changed, detail: nil),
                                             cause: .changedSinceScan, rawError: "skipped: Changed", bytesMoved: 0,
                                             bytesMovedIsUpperBound: false, trashedPath: nil)
        let failed = FfiLargeFileMoveResult(fileId: "l1-2", path: files[2].path,
                                            outcome: .failed(reason: .trashFailed, detail: "busy", sourceStillPresent: true), cause: .inUse,
                                            rawError: "busy", bytesMoved: 0, bytesMovedIsUpperBound: false, trashedPath: nil)
        await rig.engine.answerMove(FfiLargeFilesMoveReport(moveId: "lm1", results: [moved(files[0]), skipped, failed], bytesMovedToTrash: 600 * megabyte,
                                                            bytesMovedIsUpperBound: false, movedCount: 1, failedCount: 1, skippedCount: 1,
                                                            notAttemptedCount: 0, stopped: nil))
        await rig.state.scan()?.value
        rig.state.togglePickAll(.installers)
        var shown: [(ConfirmationCopy, String)] = []
        await rig.state.requestMove { shown.append(($0, $1)) }?.value
        await rig.state.finishConfirmation(true, previewId: shown[0].1)?.value
        let move = rig.state.lastMove
        try check(move?.moved == 1 && move?.stayed == 2 && rig.state.files.map(\.id) == ["l1-1", "l1-2"], "what stayed is still listed: \(String(describing: move))")
        try check(move?.reasons == ["Cap 1 installer: It changed after the scan. Scan again.", "Cap 2 installer: It is in use."],
                  "each file that stayed says why, by cause: \(String(describing: move?.reasons))")
        // Every file's reason reaches the page, not the first alone (audit U7, 2026-11-24); a long run names three and counts the rest.
        try check(rig.state.problem == "Cap 1 installer: It changed after the scan. Scan again. Cap 2 installer: It is in use.",
                  "both reasons are said: \(String(describing: rig.state.problem))")
        try check(LargeFilesCopy.stayedReasons(["a: 1.", "b: 2.", "c: 3.", "d: 4.", "e: 5."]) == "a: 1. b: 2. c: 3. 2 more stayed too."
                  && LargeFilesCopy.stayedReasons([]) == nil, "a long run names three and counts the rest")
        try check(LargeFilesCopy.moved(move!) == "1 file in the Trash · frees \(size(600)) once it is emptied. 2 stayed where they were", "the sentence: \(LargeFilesCopy.moved(move!))")
        let nothing = await make(files)
        defer { nothing.cleanup() }
        await nothing.engine.answerMove(FfiLargeFilesMoveReport(moveId: nil, results: [skipped], bytesMovedToTrash: 0, bytesMovedIsUpperBound: false,
                                                                movedCount: 0, failedCount: 0, skippedCount: 1, notAttemptedCount: 0, stopped: nil))
        await nothing.state.scan()?.value
        nothing.state.toggle("l1-1")
        var again: [(ConfirmationCopy, String)] = []
        await nothing.state.requestMove { again.append(($0, $1)) }?.value
        await nothing.state.finishConfirmation(true, previewId: again[0].1)?.value
        try check(nothing.state.lastMove == nil && !nothing.state.canUndo && nothing.state.notice == LargeFilesCopy.moveFailed, "a move that moved nothing offers no Undo")
        // ...and does not take away the Undo of the move before it.
        let earlier = await make(files)
        defer { earlier.cleanup() }
        await earlier.state.scan()?.value
        earlier.state.toggle("l1-0")
        var first: [(ConfirmationCopy, String)] = []
        await earlier.state.requestMove { first.append(($0, $1)) }?.value
        await earlier.state.finishConfirmation(true, previewId: first[0].1)?.value
        try check(earlier.state.lastMove?.moveID == "lm1" && earlier.state.canUndo, "the first move offers Undo")
        await earlier.engine.answerMove(FfiLargeFilesMoveReport(moveId: nil, results: [skipped], bytesMovedToTrash: 0, bytesMovedIsUpperBound: false,
                                                                movedCount: 0, failedCount: 0, skippedCount: 1, notAttemptedCount: 0, stopped: nil))
        earlier.state.toggle("l1-1")
        var second: [(ConfirmationCopy, String)] = []
        await earlier.state.requestMove { second.append(($0, $1)) }?.value
        await earlier.state.finishConfirmation(true, previewId: second[0].1)?.value
        try check(
            earlier.state.lastMove?.moveID == "lm1" && earlier.state.canUndo && earlier.state.notice == LargeFilesCopy.moveFailed,
            "a later run that moved nothing keeps the earlier Undo: \(String(describing: earlier.state.lastMove?.moveID))")
    }

    /// UR-L1: while files move the notice says so, with a running mark; Stop cancels the move's token, what moved stays in the Trash with
    /// its Undo, and the files that were never reached are said to be not moved (never "stayed where they were").
    private static func stopEndsTheMoveBeforeTheNextFile() async throws {
        let files = [file(0, 600), file(1, 300), file(2, 150)]
        let rig = await make(files)
        defer { rig.cleanup() }
        await rig.engine.movesOneThenWaitsForStop()
        await rig.state.scan()?.value
        rig.state.stopMove()
        try check(!rig.state.stopping && rig.state.moving == nil, "Stop with no move running does nothing")
        rig.state.toggle("l1-0")
        rig.state.toggle("l1-1")
        var shown: [(ConfirmationCopy, String)] = []
        await rig.state.requestMove { shown.append(($0, $1)) }?.value
        try check(rig.state.moving == nil && LargeFilesToast.of(rig.state) == nil, "a preview is not a move: no moving notice yet")
        let run = rig.state.finishConfirmation(true, previewId: shown[0].1)
        let moving = LargeFilesToast.of(rig.state)
        try check(rig.state.moving == 2 && moving == LargeFilesToast(mark: .running, title: "Large Files is moving 2 files to the Trash…", detail: nil),
                  "from the moment the move starts the notice says so, with the running mark: \(String(describing: moving))")
        try check(LargeFilesCopy.moving(1) == "Large Files is moving 1 file to the Trash…", "the singular")
        rig.state.stopMove()
        rig.state.stopMove()
        try check(rig.state.stopping, "Stop is taken once")
        await run?.value
        try check(rig.state.moving == nil && !rig.state.stopping && !rig.state.isWorking, "the notice ends with the move")
        let move = rig.state.lastMove
        try check(move?.moved == 1 && move?.stayed == 0 && move?.notAttempted == 1 && move?.moveID == "lm1" && rig.state.canUndo,
                  "what moved before the stop has its Undo: \(String(describing: move))")
        try check(rig.state.files.map(\.id) == ["l1-1", "l1-2"] && rig.state.picked == ["l1-1"], "the file never reached stays listed and picked")
        let toast = LargeFilesToast.of(rig.state)
        try check(toast?.title == "1 file in the Trash · frees \(size(600)) once it is emptied"
                  && toast?.detail == "The move was stopped. 1 file was not moved." && toast?.mark == .warning,
                  "the stopped notice counts the file as not moved: \(String(describing: toast))")
        try check(!(toast?.detail ?? "").contains("stayed"), "and never as one that stayed where it was")
        // A stop before anything moved: no Undo, nothing claimed.
        let none = await make(files)
        defer { none.cleanup() }
        await none.engine.answerMove(FfiLargeFilesMoveReport(
            moveId: nil, results: files.prefix(2).map {
                FfiLargeFileMoveResult(fileId: $0.id, path: $0.path, outcome: .notAttempted, cause: nil, rawError: nil, bytesMoved: 0,
                                       bytesMovedIsUpperBound: false, trashedPath: nil)
            }, bytesMovedToTrash: 0, bytesMovedIsUpperBound: false, movedCount: 0, failedCount: 0, skippedCount: 0, notAttemptedCount: 2, stopped: .cancelled))
        await none.state.scan()?.value
        none.state.toggle("l1-0")
        none.state.toggle("l1-1")
        var again: [(ConfirmationCopy, String)] = []
        await none.state.requestMove { again.append(($0, $1)) }?.value
        await none.state.finishConfirmation(true, previewId: again[0].1)?.value
        try check(none.state.lastMove == nil && !none.state.canUndo && none.state.notice == LargeFilesCopy.moveFailed
                  && none.state.problem == "The move was stopped. 2 files were not moved." && none.state.files.count == 3,
                  "a stop before the first file leaves no Undo and keeps every file: \(String(describing: none.state.problem))")
    }

    private static func undoPutsTheFilesBackWhereTheyWere() async throws {
        let files = [file(0, 600), file(1, 300), file(2, 150)]
        let rig = await make(files)
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        rig.state.toggle("l1-0")
        rig.state.toggle("l1-2")
        var shown: [(ConfirmationCopy, String)] = []
        await rig.state.requestMove { shown.append(($0, $1)) }?.value
        await rig.state.finishConfirmation(true, previewId: shown[0].1)?.value
        try check(rig.state.files.map(\.id) == ["l1-1"], "after the move only the third file remains")
        await rig.state.undo()?.value
        let undone = await rig.engine.undoRequests
        try check(undone == ["lm1"], "Undo names the move core holds: \(undone)")
        try check(rig.state.files.map(\.id) == ["l1-0", "l1-1", "l1-2"] && rig.state.lastMove == nil && !rig.state.canUndo,
                  "the files are back in core's order and the move is used up")
        try check(rig.state.notice == "2 files put back.", "Undo says what it did: \(String(describing: rig.state.notice))")
        try await undoClaimsTheSharedGuardAndAMarker()
        let report = FfiLargeFilesUndoReport(results: [FfiLargeFileUndoResult(fileId: "l1-0", path: files[0].path, outcome: .restored),
                                                       FfiLargeFileUndoResult(fileId: "l1-2", path: files[2].path, outcome: .originalExists)],
                                             restoredCount: 1)
        try check(LargeFilesCopy.undone(report) == "1 file put back; 1 could not be (something is at its old path now).", "a refused Undo names why: \(LargeFilesCopy.undone(report))")
    }

    /// Undo is a mutation: while core puts files back, `actions.isRunning` holds and an in-flight marker is on disk.
    private static func undoClaimsTheSharedGuardAndAMarker() async throws {
        let rig = await make([file(0, 600), file(1, 300)])
        defer { rig.cleanup() }
        await rig.state.scan()?.value
        rig.state.toggle("l1-0")
        var shown: [(ConfirmationCopy, String)] = []
        await rig.state.requestMove { shown.append(($0, $1)) }?.value
        await rig.state.finishConfirmation(true, previewId: shown[0].1)?.value
        let seen = Seen()
        let markers = InFlightMarker(directory: rig.markers)
        let actions = rig.actions
        await rig.engine.whenUndoing { await MainActor.run { seen.during = (actions.isRunning, markers.pending.map(\.summary)) } }
        let task = rig.state.undo()
        try check(task != nil && rig.actions.isRunning, "Undo takes the shared guard as soon as it starts")
        await task?.value
        try check(seen.during?.0 == true && seen.during?.1 == ["Put 1 file back from the Trash"],
                  "while core puts files back the guard is held and a marker is on disk: \(String(describing: seen.during))")
        try check(!rig.actions.isRunning && markers.pending.isEmpty && !rig.state.isWorking, "both are released when it ends")
    }

    private final class Seen: @unchecked Sendable { var during: (Bool, [String])? }

    private static func aHeldFileLeavesThePicksAndAStalePreviewClearsTheList() async throws {
        let files = [file(0, 600), file(1, 300)]
        let rig = await make(files)
        defer { rig.cleanup() }
        await rig.engine.hold(["l1-1"])
        await rig.state.scan()?.value
        rig.state.togglePickAll(.installers)
        var shown: [(ConfirmationCopy, String)] = []
        await rig.state.requestMove { shown.append(($0, $1)) }?.value
        try check(shown.count == 1 && shown[0].0.title == "Move 1 file to the Trash?" && rig.state.picked == ["l1-0"],
                  "a file a kept path covers is left out of the confirmation and the picks")
        let stale = await make(files)
        defer { stale.cleanup() }
        await stale.state.scan()?.value
        stale.state.toggle("l1-0")
        await stale.engine.refusePreview(.PreviewInvalid(detail: "the list was replaced by a new scan; scan again"))
        var none = 0
        await stale.state.requestMove { _, _ in none += 1 }?.value
        try check(none == 0 && stale.state.files.isEmpty && stale.state.problem?.contains("scan again") == true,
                  "a refused preview shows nothing stale and says to scan again: \(String(describing: stale.state.problem))")
    }

    private static func emptyTrashAsksInRedThroughTheTrashRow() async throws {
        let (clean, engine, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        await engine.useCategories([CleanTests.category("trash", risk: .destructive, desktop: .emptyTrash,
                                                        candidates: [CleanTests.candidate("t1", size: 5_000_000_000, path: "/u/.Trash", evidence: [.trashEntry(name: "a.mov", bytes: 1_000, addedAt: 1)])], comesBack: .notRecoverable)])
        await clean.scan()?.value
        var shown: [ConfirmationCopy] = []
        LargeFilesTrash.empty(clean: clean, navigation: CleanCardsNavigation(),
                              confirm: { _, copy, _, decide in shown.append(copy); decide(false) }, finished: {})
        for _ in 0..<400 where shown.isEmpty { try await Task.sleep(nanoseconds: 5_000_000) }
        try check(shown.count == 1 && shown[0].title == "Empty the Trash?" && shown[0].isDestructive && shown[0].confirmLabel == "Empty Trash",
                  "Empty Trash is the red confirmation of the Trash row: \(shown)")
        let executed = await engine.executed
        try check(executed.isEmpty, "and runs nothing until it is confirmed")
    }
}

/// Scripted Large Files engine for checks; it never touches the filesystem.
actor FakeLargeFilesEngine: LargeFilesEngine {
    private var files: [FfiLargeFile] = []
    private var held: Set<String> = []
    private var scanError: FfiError?
    private var previewError: FfiError?
    private var moveReport: FfiLargeFilesMoveReport?
    private(set) var calls: [String] = []
    private(set) var previewRequests: [[String]] = []
    /// The folder each scan was asked for; nil for the whole home.
    private(set) var scanRoots: [String?] = []
    /// Where each scan asked groups 3 and 4 to start (LV-L5: always core's floor; the page filters its own list).
    private(set) var scanMinimums: [UInt64] = []
    private(set) var moveRequests: [String] = []
    private(set) var undoRequests: [String] = []
    /// How many times the folder scan's list was forgotten (FS8).
    private(set) var discards = 0
    private(set) var scanLibraries: [Bool] = []
    private(set) var scanCompares: [Bool] = []
    private var readSteps: [(UInt64, UInt64)] = []
    /// The next scans then read files that share a size, in these steps of bytes.
    func reads(_ steps: [(UInt64, UInt64)]) { readSteps = steps }
    private var unchecked: [String] = []
    /// The projects the next scans say git could not answer for.
    func leaveUnchecked(_ projects: [String]) { unchecked = projects }
    private var previewItems: [String: [FfiLargeFile]] = [:]
    private var previewCount = 0
    private var undoHook: (@Sendable () async -> Void)?
    private var undoError: FfiError?
    /// A move that takes the first file, then waits for the token as core's does between files; the rest are not attempted (UR-L1).
    private var stoppable = false

    func movesOneThenWaitsForStop() { stoppable = true }
    func use(_ files: [FfiLargeFile]) { self.files = files }
    func hold(_ ids: Set<String>) { held = ids }
    /// The next scans fail with `error`; nil lets them find their files again.
    func failScan(_ error: FfiError?) { scanError = error }
    private var finishesDespiteStop = false
    /// The next scans have finished in core when Stop reaches them.
    func finishDespiteStop() { finishesDespiteStop = true }
    func refusePreview(_ error: FfiError) { previewError = error }
    func answerMove(_ report: FfiLargeFilesMoveReport) { moveReport = report }
    func whenUndoing(_ hook: @escaping @Sendable () async -> Void) { undoHook = hook }
    /// The next Undo fails with `error`, as core's refusal would.
    func failUndo(_ error: FfiError) { undoError = error }

    func largeFilesScan(root: String?, groups34MinBytes: UInt64, mediaLibraries: Bool, compareContents: Bool, token: CancellationToken, progress: any ProgressListener) async throws
        -> FfiLargeFilesScan {
        calls.append("scan")
        scanRoots.append(root)
        scanMinimums.append(groups34MinBytes)
        scanLibraries.append(mediaLibraries)
        scanCompares.append(compareContents)
        // Core's markers and one count of entries visited (status-display SR7).
        for completed: UInt64 in [0, 4_210, 1] {
            progress.onProgress(progress: FfiProgress(operation: "scan", completed: completed, total: nil, message: "", foundBytes: nil,
                                                      category: nil, currentCategory: nil))
        }
        for (done, total) in readSteps {
            progress.onProgress(progress: FfiProgress(operation: "compare", completed: 9_000, total: 9_000, message: "", foundBytes: nil,
                                                      category: nil, currentCategory: nil))
            progress.onProgress(progress: FfiProgress(operation: "read", completed: done, total: total, message: "", foundBytes: nil,
                                                      category: nil, currentCategory: nil))
        }
        // Lets a cancel land while the scan is "running", as core's does between folders.
        try await Task.sleep(nanoseconds: 20_000_000)
        if token.isCancelled(), !finishesDespiteStop { throw FfiError.Cancelled }
        if let scanError { throw scanError }
        return FfiLargeFilesScan(scanId: "l1", files: files, unreadableFolders: [], uncheckedProjects: unchecked)
    }

    func largeFilesPreview(_ fileIds: [String]) async throws -> FfiLargeFilesPreview {
        calls.append("preview")
        previewRequests.append(fileIds)
        if let previewError { throw previewError }
        let items = files.filter { fileIds.contains($0.id) && !held.contains($0.id) }
        previewCount += 1
        let id = "lp\(previewCount)"
        previewItems[id] = items
        return FfiLargeFilesPreview(previewId: id, items: items, heldIds: fileIds.filter { held.contains($0) },
                                    freesBytes: items.reduce(0) { $0 + $1.freesBytes }, freesIsExact: items.allSatisfy(\.freesIsExact),
                                    expiresInSeconds: 900)
    }

    func largeFilesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiLargeFilesMoveReport {
        calls.append("move")
        moveRequests.append(previewId)
        if let moveReport { return moveReport }
        let items = previewItems[previewId] ?? []
        if stoppable, let first = items.first {
            for _ in 0..<200 where !token.isCancelled() { try await Task.sleep(nanoseconds: 10_000_000) }
            let rest = items.dropFirst().map {
                FfiLargeFileMoveResult(fileId: $0.id, path: $0.path, outcome: .notAttempted, cause: nil, rawError: nil, bytesMoved: 0,
                                       bytesMovedIsUpperBound: false, trashedPath: nil)
            }
            let done = FfiLargeFileMoveResult(fileId: first.id, path: first.path, outcome: .movedToTrash, cause: nil, rawError: nil,
                                              bytesMoved: first.freesBytes, bytesMovedIsUpperBound: false, trashedPath: "/Users/alice/.Trash/\(first.name)")
            return FfiLargeFilesMoveReport(moveId: "lm1", results: [done] + rest, bytesMovedToTrash: first.freesBytes, bytesMovedIsUpperBound: false,
                                           movedCount: 1, failedCount: 0, skippedCount: 0, notAttemptedCount: UInt64(rest.count),
                                           stopped: token.isCancelled() ? .cancelled : nil)
        }
        let results = items.map {
            FfiLargeFileMoveResult(fileId: $0.id, path: $0.path, outcome: .movedToTrash, cause: nil, rawError: nil, bytesMoved: $0.freesBytes,
                                   bytesMovedIsUpperBound: false, trashedPath: "/Users/alice/.Trash/\(($0.path as NSString).lastPathComponent)")
        }
        return FfiLargeFilesMoveReport(moveId: "lm1", results: results, bytesMovedToTrash: results.reduce(0) { $0 + $1.bytesMoved },
                                       bytesMovedIsUpperBound: false, movedCount: UInt64(results.count), failedCount: 0, skippedCount: 0,
                                       notAttemptedCount: 0, stopped: nil)
    }

    func largeFilesDiscardFolder() async { discards += 1 }

    func largeFilesUndo(_ moveId: String) async throws -> FfiLargeFilesUndoReport {
        calls.append("undo")
        undoRequests.append(moveId)
        await undoHook?()
        if let undoError { throw undoError }
        let items = previewItems.values.flatMap { $0 }
        let results = items.map { FfiLargeFileUndoResult(fileId: $0.id, path: $0.path, outcome: .restored) }
        return FfiLargeFilesUndoReport(results: results, restoredCount: UInt64(results.count))
    }
}
