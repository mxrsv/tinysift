import Foundation
import TinyEngine

/// The board's Duplicates sheet (spec 2026-12-13-widget-board, D90 to D95, D104 to D113; `BoardDuplicatesSheet`): the caption holds the
/// scope and the age and no figure, the card holds the figure and the selection's size, the footer counts with no size, `selected` for
/// what is ticked, an open group's copies with a clone family's figure once and ten lines before `Show N more`, the result line with Undo
/// and Empty Trash, and after a move the list stays editable while Undo keeps to the last move (D110), with the page unchanged while the
/// switch is off. A fake engine answers.
@MainActor enum BoardDuplicatesSheetTests {
    typealias Spec = DuplicatesTests.Spec
    private static let megabyte: UInt64 = 1_000_000
    private static let home = "/Users/alice"

    static func run() async throws {
        try await theCaptionHoldsTheScopeAndTheAge()
        try await theCardHoldsTheSizeAndTheFooterTheCount()
        try await theChipsCountKindsAndSayWhatIsSelectedBehindThem()
        try await anOpenGroupNamesWhatStaysAndItsCopies()
        try await aCloneFamilyShowsItsFigureOnce()
        try await tenCopiesThenShowMore()
        try await theBodyWithoutAListSaysWhy()
        try await theResultLineCarriesUndoAndEmptyTrash()
        try await aSkippedGroupIsNamedWithItsReason()
        try await afterAMoveTheListEditsAndUndoPutsBackTheLastMoveOnly()
        try await aLaterMoveThatTookNothingKeepsTheEarlierUndo()
        try await aKeeperChosenAfterTheMoveSurvivesItsUndo()
        try await aKeeperThatCannotBeSetAgainIsSaid()
        try await withTheSwitchOffAMoveStillLocksTheList()
        try await aPartlyMovedCopyLeavesTheListAndTheRestStaysEditable()
        try await onlyAnEmptiedTrashEndsTheLineAndItsUndo()
        try await anEmptiedTrashEndsWhatAnUndoLeftThere()
        try await aFullyMovedListSaysNothingIsLeftAfterEmptyTrash()
        try await aSmartCleanThatEmptiedTheTrashEndsUndo()
        print("PASS: 19 board Duplicates sheet checks (caption scope and age with no figure, the card's size and the footer's count, chips with what is selected behind them, an open group's facts and copies, a clone family's figure once, ten copies then Show more, the bodies with no list, Undo and Empty Trash on the result line with Finder off and Stop while moving, a skipped group with its reason, after a move the list edits and Undo puts back the last move only, a later move that took nothing keeps the earlier Undo, a keeper chosen after the move survives Undo or the line says it could not, the switch off keeps the list read-only, a copy with one link in the Trash leaves the list at once, only an emptied Trash ends the line and its Undo, and what an Undo left there, a fully moved list reads nothing left, the lock says what runs, a Smart Clean that emptied the Trash ends Undo and Empty Trash, at home and in a folder, and keeps the line)")
    }

    private static func group(_ id: String, _ kind: String, _ megabytes: UInt64, copies: Int = 2) -> Spec {
        Spec(id: id, kind: kind, megabytes: megabytes, paths: (0..<copies).map { "\(home)/\($0 == 0 ? "Documents" : "Downloads/Copy \($0)")/\(id).bin" })
    }

    private struct Rig {
        let state: DuplicatesState
        let engine: FakeDuplicatesEngine
        let cleanup: () -> Void
    }

    private static func make(_ specs: [Spec], edits: Bool = true) async -> Rig {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-duplicates-\(UUID().uuidString)")
        let engine = FakeDuplicatesEngine()
        await engine.use(specs)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited },
                                  marker: InFlightMarker(directory: folder.appendingPathComponent("markers")))
        let state = DuplicatesState(engine: engine, actions: actions)
        state.editsAfterMove = { edits }
        state.readFreeSpace = { nil }
        return Rig(state: state, engine: engine, cleanup: { try? FileManager.default.removeItem(at: folder) })
    }

    private static func move(_ state: DuplicatesState) async throws {
        var previewID: String?
        await state.requestMove { _, id in previewID = id }?.value
        let id = try unwrap(previewID, "a preview")
        await state.finishConfirmation(true, previewId: id)?.value
    }

    private static func result(_ state: DuplicatesState, finder: PermissionObservation = .observed("read")) -> BoardDuplicatesSheet.Result? {
        BoardDuplicatesSheet.Result.of(state, finder: finder)
    }

    private static func theCaptionHoldsTheScopeAndTheAge() async throws {
        let rig = await make([group("a", "video", 900)])
        defer { rig.cleanup() }
        let now = Date()
        func caption(_ folder: String? = nil, later: TimeInterval = 0, saved: CleanLastScan? = nil) -> String {
            BoardDuplicatesSheet.make(page: rig.state, folder: folder, now: now.addingTimeInterval(later), saved: saved).caption
        }
        try check(caption() == "Home folder · not scanned yet", "before a scan: \(caption())")
        let saved = CleanLastScan(bytes: 4_000_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-2 * 86_400))
        try check(caption(saved: saved) == "Home folder · scanned 2 days ago", "the tile's saved scan dates it after a relaunch: \(caption(saved: saved))")
        try check(caption("~/Movies", saved: saved) == "~/Movies · not scanned yet", "a folder never takes the home's saved scan")
        await rig.state.scan()?.value
        try check(caption(later: 2 * 86_400 + 60) == "Home folder · scanned 2 days ago" && !caption().contains("MB"), "scope and age only: \(caption(later: 2 * 86_400 + 60))")
    }

    private static func theCardHoldsTheSizeAndTheFooterTheCount() async throws {
        let rig = await make([group("a", "video", 900), group("b", "archive", 300)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        var sheet = BoardDuplicatesSheet.make(page: state, folder: nil, now: Date())
        try check(sheet.legend == "Nothing selected" && sheet.share == 0, "nothing selected yet: \(sheet.legend)")
        try check(sheet.footerWords == "2 groups · tick a group to move its extra copies" && sheet.moveTitle == "Move to Trash…", "the footer before a tick: \(sheet.footerWords)")
        state.toggleGroup("a")
        sheet = BoardDuplicatesSheet.make(page: state, folder: nil, now: Date())
        let selected = LargeFilesFigure(bytes: 900 * megabyte, isExact: true).text
        try check(sheet.legend == "\(selected) selected" && abs(sheet.share - 0.75) < 0.001, "the legend holds the selection's size: \(sheet.legend) \(sheet.share)")
        try check(sheet.footerWords == "1 of 2 selected", "the footer counts and holds no size: \(sheet.footerWords)")
        try check(sheet.moveTitle == "Move \(selected) to Trash…", "the button names the size: \(sheet.moveTitle)")
        state.scanElsewhere = { "Large Files is scanning" }
        sheet = BoardDuplicatesSheet.make(page: state, folder: nil, now: Date())
        try check(!state.canMove && sheet.moveHeld == ActionCopy.waitsForScan("Large Files is scanning") && sheet.footerWords == sheet.moveHeld, "a held Move says why: \(sheet.footerWords)")
        state.scanElsewhere = { nil }
        state.writeElsewhere = { true }
        sheet = BoardDuplicatesSheet.make(page: state, folder: nil, now: Date(), held: "Wait for Clean to finish.")
        try check(sheet.footerWords == "Wait for Clean to finish.", "a write elsewhere is named: \(sheet.footerWords)")
    }

    private static func theChipsCountKindsAndSayWhatIsSelectedBehindThem() async throws {
        let rig = await make([group("v1", "video", 900), group("v2", "video", 500), group("p1", "photo", 30)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        var chips = BoardDuplicatesSheet.chips(state)
        try check(chips.map(\.title) == ["All", "Photos", "Video"], "only kinds with groups: \(chips.map(\.title))")
        try check(chips.first?.count == nil && chips.first?.selected == true, "All has no count")
        state.toggleGroup("p1")
        state.show(.video)
        chips = BoardDuplicatesSheet.chips(state)
        try check(chips.first { $0.id == "photo" }?.note == "· 1 selected", "a hidden kind says what is selected behind it: \(String(describing: chips.first { $0.id == "photo" }?.note))")
        try check(!chips.contains { ($0.note ?? "").contains("ticked") }, "no chip says ticked")
        state.show(nil)
        try check(BoardDuplicatesSheet.chips(state).allSatisfy { $0.note == nil }, "on All nothing is hidden")
    }

    private static func anOpenGroupNamesWhatStaysAndItsCopies() async throws {
        let paths = ["\(home)/Movies/Exports/trip.mov", "\(home)/Downloads/trip.mov", "\(home)/Desktop/trip copy.mov"]
        let rig = await make([Spec(id: "t", kind: "video", megabytes: 2_400, paths: paths, reason: "not_in_downloads_or_backup")])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("t")
        state.toggleCopy("t-m2", in: "t")
        let group = try unwrap(state.group("t"), "the group")
        let row = BoardDuplicatesSheet.row(group, page: state, home: home)
        try check(row.keeps == "Keeps ~/Movies/Exports" && row.reason == " · not in Downloads, Desktop or a backup folder" && row.files == "3 files", "the row's caption splits where it may be cut: \(row)")
        try check(row.selected && row.size == LargeFilesFigure(bytes: 2_400 * megabyte, isExact: true).text && row.warning == nil, "a partly ticked group shows what its ticks free: \(row.size)")
        let open = BoardDuplicatesSheet.open(group, page: state, expanded: false, home: home)
        try check(open.facts == ["The copy marked Keep stays where it is (not in Downloads, Desktop or a backup folder).", DuplicatesCopy.keepFact], "what stays, then Undo: \(open.facts)")
        try check(open.subtitle == nil && open.more == nil, "no `each` while every copy shows: \(String(describing: open.subtitle))")
        try check(open.copies.map(\.figure) == ["stays", "2.4 GB", "2.4 GB"] || open.copies.map(\.figure) == ["stays", LargeFilesFigure(bytes: 2_400 * megabyte, isExact: true).text, LargeFilesFigure(bytes: 2_400 * megabyte, isExact: true).text], "each copy's figure: \(open.copies.map(\.figure))")
        try check(open.copies.map(\.isKeeper) == [true, false, false] && open.copies.map(\.ticked) == [false, true, false], "the keeper is never ticked; only the ticked copy is")
        try check(open.copies[1].shown == "~/Downloads/trip.mov", "with only the home shared the whole path shows: \(open.copies[1].shown)")
    }

    private static func aCloneFamilyShowsItsFigureOnce() async throws {
        var family = group("f", "archive", 200, copies: 3)
        family.clones = [1, 2]
        var locked = group("c", "photo", 50, copies: 3)
        locked.clones = [0, 1]
        let rig = await make([family, locked])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        let open = BoardDuplicatesSheet.open(try unwrap(state.group("f"), "the family"), page: state, expanded: false, home: home)
        try check(open.copies.map(\.figure) == ["stays", LargeFilesFigure(bytes: 200 * megabyte, isExact: true).text, nil], "the family's figure shows once: \(open.copies.map(\.figure))")
        try check(open.copies.dropFirst().allSatisfy { $0.caption == DuplicatesCopy.cloneTogether && $0.tickable }, "both clones say why: \(open.copies.map(\.caption))")
        try check(open.facts.last == DuplicatesCopy.cloneFact(outside: true, count: 2), "and the group says when they free space: \(open.facts)")
        let other = BoardDuplicatesSheet.open(try unwrap(state.group("c"), "the locked group"), page: state, expanded: false, home: home)
        let clone = try unwrap(other.copies.first { $0.id == "c-m1" }, "the clone")
        try check(!clone.tickable && clone.locked == DuplicatesCopy.cloneLocked, "a copy that frees nothing has a locked tick with its note: \(clone)")
    }

    private static func tenCopiesThenShowMore() async throws {
        var logo = group("l", "photo", 2, copies: 14)
        logo.keeper = 12
        let rig = await make([logo])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        let group = try unwrap(state.group("l"), "the group")
        let cut = BoardDuplicatesSheet.open(group, page: state, expanded: false, home: home)
        try check(cut.copies.count == 10 && cut.copies.contains { $0.isKeeper }, "ten lines, the copy that stays among them")
        try check(cut.more == "Show 4 more · \(LargeFilesFigure(bytes: 4 * 2 * megabyte, isExact: true).text)", "the rest, with what it frees: \(String(describing: cut.more))")
        try check(cut.subtitle?.hasPrefix("14 files · \(LargeFilesFigure(bytes: 2 * megabyte, isExact: true).text) each") == true, "`each` shows only when the lines are cut: \(String(describing: cut.subtitle))")
        let all = BoardDuplicatesSheet.open(group, page: state, expanded: true, home: home)
        try check(all.copies.count == 14 && all.more == nil && all.subtitle?.contains("each") != true, "opened, every copy shows")
    }

    private static func theBodyWithoutAListSaysWhy() async throws {
        let rig = await make([])
        defer { rig.cleanup() }
        let state = rig.state
        var message = BoardDuplicatesSheet.message(state, folder: nil)
        try check(message.title == "Find Duplicates" && message.sentences == [DuplicatesCopy.findLine, DuplicatesCopy.neverLine] && message.button == .find, "never scanned: \(message)")
        try check(BoardDuplicatesSheet.message(state, folder: "~/Movies").sentences.first == DuplicatesCopy.folderLine, "a folder's own sentence")
        let asked = await rig.engine.calls
        try check(asked.isEmpty, "reading the sheet scans nothing (D94)")
        await rig.engine.stallScans()
        let scanning = state.scan()
        message = BoardDuplicatesSheet.message(state, folder: nil)
        try check(message.counts.map(\.label) == ["Checked", "Candidates", "Read"] && message.button == nil, "a scan's three counts, Stop is the header's: \(message)")
        state.cancel()
        await scanning?.value
        try check(state.phase == .notScanned, "Stop goes back to what stood before")
        await rig.engine.resumeScans()
        await rig.engine.failScan(.Busy)
        await state.scan()?.value
        message = BoardDuplicatesSheet.message(state, folder: nil)
        try check(message.title == DuplicatesCopy.busyTitle && message.sentences == [DuplicatesCopy.busyLine] && message.button == .scanAgain, "busy: \(message)")
        await rig.engine.failScan(.InvalidInput(detail: "no home"))
        await state.scan()?.value
        message = BoardDuplicatesSheet.message(state, folder: nil)
        try check(message.title == DuplicatesCopy.failedTitle && message.button == .scanAgain, "failed: \(message)")
        let none = await make([])
        defer { none.cleanup() }
        await none.state.scan()?.value
        message = BoardDuplicatesSheet.message(none.state, folder: nil)
        try check(message.title == DuplicatesCopy.emptyTitle && message.sentences.first?.hasPrefix("Checked ") == true && message.button == .scanAgain, "nothing found: \(message)")
    }

    private static func theResultLineCarriesUndoAndEmptyTrash() async throws {
        let rig = await make([group("a", "video", 900), group("b", "archive", 300)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        try check(result(state) == nil, "no line before a move")
        state.toggleGroup("a")
        var previewID: String?
        await state.requestMove { _, id in previewID = id }?.value
        try check(result(state) == nil, "no line while the confirmation is open")
        let running = state.finishConfirmation(true, previewId: try unwrap(previewID, "a preview"))
        try check(result(state)?.actions == [.stop(enabled: true)] && result(state)?.mark == .running, "while copies move the one action is Stop")
        try check(BoardDuplicatesSheet.make(page: state, folder: nil, now: Date()).moveTitle == DuplicatesCopy.movingButton(0, of: 1), "and the button counts the copies")
        await running?.value
        var line = try unwrap(result(state), "the move's line")
        let figure = LargeFilesFigure(bytes: 900 * megabyte, isExact: true).text
        try check(line.title == DuplicatesCopy.moved(figure: figure, copies: 1, groups: 1) && line.mark == .symbol("trash") && line.detail == BoardBrowsersSheet.scanEndsUndo,
                  "the page's own sentence, and that Scan Again ends Undo, as on Browsers: \(line)")
        try check(line.actions == [.undo(enabled: true), .emptyTrash(enabled: true)] && !line.dismissable, "Undo and Empty Trash, no × (D95, D104): \(line.actions)")
        try check(result(state, finder: .blocked("off"))?.actions == [.undo(enabled: true), .openAutomation], "Finder switched off offers its settings instead of Empty Trash")
        state.noteEmptyTrashRefused()
        line = try unwrap(result(state, finder: .checking), "the refused line")
        try check(line.title == PermissionCopy.trashNotEmptied && line.actions == [.undo(enabled: true), .openAutomation], "a refused Empty Trash keeps Undo and says so: \(line)")
        try check(result(state)?.title == DuplicatesCopy.moved(figure: figure, copies: 1, groups: 1), "once Finder answers again the move's line is back")
        state.dismissNotice()
        try check(result(state) == nil && !state.canUndo, "an emptied Trash ends the line and its Undo")
    }

    private static func aSkippedGroupIsNamedWithItsReason() async throws {
        let rig = await make([group("a", "video", 900), group("b", "archive", 300)])
        defer { rig.cleanup() }
        let state = rig.state
        await rig.engine.keeperChanges(in: "b")
        await state.scan()?.value
        state.toggleSelectAll()
        try await move(state)
        let line = try unwrap(result(state), "the line")
        try check(line.mark == .warning && line.detail?.hasPrefix("b.bin: its 1 extra copy stayed, because the copy that stays changed after the scan.") == true, "the group that stayed, with why: \(line)")
        let b = try unwrap(state.group("b"), "b")
        let warning = try unwrap(BoardDuplicatesSheet.row(b, page: state, home: home).warning, "the row's warning")
        try check(line.detail == warning + "\n" + BoardBrowsersSheet.scanEndsUndo, "and its row wears the warning, the line adding what Scan Again costs: \(line)")
        try check(BoardDuplicatesSheet.open(b, page: state, expanded: false, home: home).copies.first { $0.isKeeper }?.caption == DuplicatesCopy.keeperChanged, "the kept copy says it changed")
        try check(BoardDuplicatesSheet.Result.problemLines("1\n2\n3\n4\n5") == ["1", "2", "3", "and 2 more"], "three reasons, then a count")
    }

    private static func afterAMoveTheListEditsAndUndoPutsBackTheLastMoveOnly() async throws {
        let rig = await make([group("a", "video", 900), group("b", "archive", 300), group("c", "photo", 100)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("a")
        try await move(state)
        try check(state.phase == .done && state.canEdit && state.groups.map(\.id) == ["b", "c"], "after a move the rest can be ticked (D110)")
        var sheet = BoardDuplicatesSheet.make(page: state, folder: nil, now: Date())
        try check(sheet.footerWords == "2 groups left · tick one to move its extra copies", "the footer says what is left: \(sheet.footerWords)")
        state.toggleGroup("b")
        sheet = BoardDuplicatesSheet.make(page: state, folder: nil, now: Date())
        try check(state.canMove && sheet.footerWords == "1 of 2 selected" && result(state)?.actions.contains(.undo(enabled: true)) == true, "a tick arms Move while the line and its Undo stay")
        try await move(state)
        try check(state.groups.map(\.id) == ["c"], "the second move took b")
        await state.undo()?.value
        try check(state.groups.map(\.id) == ["b", "c"], "Undo put back the last move only: \(state.groups.map(\.id))")
    }

    private static func aLaterMoveThatTookNothingKeepsTheEarlierUndo() async throws {
        let rig = await make([group("a", "video", 900), group("b", "archive", 300)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("a")
        try await move(state)
        await rig.engine.keeperChanges(in: "b")
        state.toggleGroup("b")
        try await move(state)
        let line = try unwrap(result(state), "the line")
        let figure = LargeFilesFigure(bytes: 900 * megabyte, isExact: true).text
        try check(line.title == DuplicatesCopy.moved(figure: figure, copies: 1, groups: 1), "the earlier move's line stands: \(line.title)")
        try check(line.detail?.hasPrefix("Nothing was moved.\nb.bin: its 1 extra copy stayed, because the copy that stays changed after the scan.") == true, "with what the later one did: \(String(describing: line.detail))")
        let b = try unwrap(state.group("b"), "b")
        try check(BoardDuplicatesSheet.row(b, page: state, home: home).warning == "b.bin: its 1 extra copy stayed, because the copy that stays changed after the scan.",
                  "the row wears the later move's warning, not the earlier move's")
        try check(BoardDuplicatesSheet.open(b, page: state, expanded: false, home: home).copies.first { $0.isKeeper }?.caption == DuplicatesCopy.keeperChanged,
                  "and the kept copy says it changed since the scan")
        await state.undo()?.value
        try check(Set(state.groups.map(\.id)) == ["a", "b"] && state.group("a")?.members.count == 2, "and its Undo lists that move's copies again")
    }

    private static func aKeeperChosenAfterTheMoveSurvivesItsUndo() async throws {
        let rig = await make([group("a", "video", 900, copies: 3), group("b", "archive", 300)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("a")
        state.toggleCopy("a-m2", in: "a")
        try await move(state)
        await state.makeKeeper("a-m2", in: "a")?.value
        await state.makeKeeper("b-m1", in: "b")?.value
        await state.undo()?.value
        try check(state.group("b")?.keeper == "b-m1", "a group the move never touched keeps the later pick")
        try check(state.group("a")?.keeper == "a-m2" && state.group("a")?.members.count == 3, "a touched group keeps it too, with the copy put back")
        try check(state.tickedGroups.isEmpty, "and nothing comes back ticked")
    }

    private static func aKeeperThatCannotBeSetAgainIsSaid() async throws {
        let rig = await make([group("a", "video", 900, copies: 3)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("a")
        state.toggleCopy("a-m2", in: "a")
        try await move(state)
        await state.makeKeeper("a-m2", in: "a")?.value
        await rig.engine.failEvaluate(.Busy)
        await state.undo()?.value
        try check(state.group("a")?.keeper == "a-m0", "the group is back on its earlier keeper")
        try check(result(state)?.detail == DuplicatesCopy.keepLost(name: "a.bin") && result(state)?.mark == .warning, "and the line says the pick was lost: \(String(describing: result(state)))")
    }

    private static func withTheSwitchOffAMoveStillLocksTheList() async throws {
        let rig = await make([group("a", "video", 900), group("b", "archive", 300)], edits: false)
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("a")
        try await move(state)
        state.toggleGroup("b")
        try check(state.phase == .done && !state.canEdit && state.tickedGroups.isEmpty && !state.canMove, "the sidebar page's list stays read-only after a move")
    }

    /// Core lists a copy no more once any one of its links is in the Trash and refuses a selection that names it.
    private static func aPartlyMovedCopyLeavesTheListAndTheRestStaysEditable() async throws {
        let rig = await make([group("a", "video", 900, copies: 3), group("b", "archive", 300)])
        defer { rig.cleanup() }
        let state = rig.state
        await rig.engine.movesOnlyOneLink(in: "a")
        await state.scan()?.value
        state.toggleCopy("a-m1", in: "a")
        try await move(state)
        try check(state.group("a")?.members.map(\.id) == ["a-m0", "a-m2"], "the copy with a link in the Trash leaves its group: \(String(describing: state.group("a")?.members.map(\.id)))")
        state.toggleSelectAll()
        try check(state.canMove && state.tickedGroups.map(\.id) == ["a", "b"], "Select all ticks the rest: \(state.tickedGroups.map(\.id))")
        try await move(state)
        try check(state.phase == .done && state.problem == nil && state.canUndo && state.groups.isEmpty,
                  "the rest moved with no refusal that clears the list: \(String(describing: state.problem))")
    }

    private static func report(_ outcomes: [FfiRemovalOutcome], stopped: FfiStopReason? = nil) -> FfiRemovalReport {
        let results = outcomes.enumerated().map {
            FfiRemovalResult(candidateId: "t\($0.offset)", categoryId: "trash", path: "/Users/alice/.Trash", sizeBytes: 1, outcome: $0.element)
        }
        let failed = outcomes.filter { if case .failed = $0 { true } else { false } }.count
        return FfiRemovalReport(results: results, bytesSelected: 1, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0,
                                deletedCount: 0, movedCount: 0, failedCount: UInt64(failed), skippedCount: 0, notAttemptedCount: 0, stopped: stopped,
                                bytesRequested: 0, authenticationCancelled: false)
    }

    private static func onlyAnEmptiedTrashEndsTheLineAndItsUndo() async throws {
        let emptied = report([.trashEmptied])
        try check(LargeFilesTrash.outcome(ran: true, report: emptied) == .emptied, "an emptied Trash ends the line")
        try check(LargeFilesTrash.outcome(ran: false, report: emptied) == .notEmptied, "a confirmed run that started none leaves the line, whatever report was left over")
        try check(LargeFilesTrash.outcome(ran: true, report: nil) == .notEmptied, "a run that threw leaves it")
        let failed = report([.failed(reason: .deleteFailed, detail: "busy", sourceStillPresent: true)])
        try check(LargeFilesTrash.outcome(ran: true, report: failed) == .notEmptied, "a run that failed leaves it")
        try check(LargeFilesTrash.outcome(ran: true, report: report([.trashEmptied], stopped: .cancelled)) == .notEmptied, "a stopped run leaves it")
        let denied = report([.failed(reason: .automationDenied, detail: "", sourceStillPresent: true)])
        try check(LargeFilesTrash.outcome(ran: true, report: denied) == .refused, "Finder saying no is its own outcome")
    }

    /// An Undo that left a copy in the Trash says so; once this sheet empties the Trash that is no longer true, and its line ends.
    private static func anEmptiedTrashEndsWhatAnUndoLeftThere() async throws {
        EmptyTrashSwitch.override = true
        defer { EmptyTrashSwitch.override = nil }
        let rig = await make([group("a", "video", 900), group("b", "archive", 300)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleSelectAll()
        try await move(state)
        await rig.engine.leaveInTrash(group: "b")
        await state.undo()?.value
        try check(state.notice == DuplicatesCopy.undone(1, stayed: 1), "Undo says what stayed: \(String(describing: state.notice))")
        state.trashEmptied()
        try check(state.notice == DuplicatesCopy.undone(1, stayed: 0), "emptied: nothing is said to be in the Trash")
        state.trashEmptiedHere()
        try check(state.notice == nil, "emptied here: the freed line takes its place")
    }

    private static func aFullyMovedListSaysNothingIsLeftAfterEmptyTrash() async throws {
        let rig = await make([group("a", "video", 900)])
        defer { rig.cleanup() }
        let state = rig.state
        await state.scan()?.value
        state.toggleGroup("a")
        try await move(state)
        state.dismissNotice()
        let message = BoardDuplicatesSheet.message(state, folder: nil)
        try check(message.title == DuplicatesCopy.emptyTitle && message.sentences.isEmpty && message.button == .scanAgain,
                  "after Empty Trash the body does not claim the scan found nothing: \(message)")
        try check(BoardDuplicatesSheet.lockedReason(state) == BoardDuplicatesSheet.waitForOperation, "a lock with no scan running says to wait for the operation")
    }

    /// Release 0.17 C4, as on Large Files: a Smart Clean's report that says the Trash was emptied ends the move's Undo and Empty Trash, on
    /// the home's list and a folder's. The line stays, no longer promising space, and so do the groups that stayed.
    private static func aSmartCleanThatEmptiedTheTrashEndsUndo() async throws {
        let name = "tinysift-board-duplicates-app-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        }
        let engine = FakeDuplicatesEngine()
        await engine.use([group("a", "video", 900), group("b", "archive", 300)])
        await engine.keeperChanges(in: "b")
        let app = AppState(cleanEngine: FakeCleanEngine(), duplicatesEngine: engine, markerDirectory: directory, cleanDefaults: defaults)

        func ended(_ page: DuplicatesState, stays: String, _ what: String) async throws {
            page.readFreeSpace = { nil }
            page.toggleSelectAll()
            try await move(page)
            try check(page.canUndo, "\(what): the move offers Undo")
            app.clean.reportArrived(report([.deleted]))
            try check(page.canUndo, "\(what): a run that left the Trash alone leaves Undo")
            app.clean.reportArrived(report([.trashEmptied]))
            let line = try unwrap(result(page), "\(what): the line stays")
            try check(!page.canUndo && line.actions.isEmpty && line.dismissable, "\(what): no Undo, no Empty Trash, a ×: \(line.actions)")
            try check(line.title == DuplicatesCopy.emptied(copies: 1, groups: 1) && line.detail?.hasPrefix("\(stays).bin: its 1 extra copy stayed") == true,
                      "\(what): what moved and what stayed keep standing: \(line)")
            // Emptied from this sheet: the freed line does not take the place of what stayed; a release closes the line, as today.
            EmptyTrashSwitch.override = true
            defer { EmptyTrashSwitch.override = nil }
            page.trashEmptiedHere()
            try check(result(page) == line, "\(what): what stayed is still said")
            EmptyTrashSwitch.override = false
            page.trashEmptiedHere()
            try check(result(page) == nil, "\(what): with the switch off the line closes")
        }

        await app.duplicates.scan()?.value
        try await ended(app.duplicates, stays: "b", "the home's list")
        // Groups of its own: the engine refuses a copy the first move already took.
        await engine.use([group("c", "video", 900), group("d", "archive", 300)])
        await engine.keeperChanges(in: "d")
        await app.openDuplicates(folder: NSHomeDirectory() + "/Developer", fromStorage: false)?.value
        try await ended(try unwrap(app.duplicatesFolder?.state, "the folder's list"), stays: "d", "a folder's list")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "missing \(what)") }
        return value
    }
}
