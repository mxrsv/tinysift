import Foundation
import TinyEngine

/// Share Space on the Duplicates sheet (spec 2026-12-25-duplicates-share-space; `DuplicatesState.requestShare`, `DuplicatesShareResult`):
/// off, the sheet is what it was; on, Move to Trash stays the default and Share Space asks, runs, stops and reports with its own words. A
/// fake engine answers and no file is touched.
@MainActor enum DuplicatesShareTests {
    typealias Spec = DuplicatesTests.Spec
    private static let home = "/Users/alice"
    private static let megabyte: UInt64 = 1_000_000

    static func run() async throws {
        let before = ShareSpaceSwitch.override
        defer { ShareSpaceSwitch.override = before }
        ShareSpaceSwitch.override = false
        try await offTheSheetIsWhatItWas()
        ShareSpaceSwitch.override = true
        try await moveToTrashIsTheDefaultAndNothingIsTicked()
        try await theConfirmationCountsEveryFileAndACancelRunsNothing()
        try await aRunSharesOnceAndLeavesTheList()
        try theFigureIsTheMeasuredOne()
        try await aFileNotSharedIsNamedWithItsReason()
        try await stopLeavesTheRestAsItWas()
        try await aSecondFileLeftBehindIsNamed()
        try await aSecondFileThatMayHoldAnEditIsNeverCalledSafe()
        try await aSnapshotsHoldReachesTheLine()
        try await theOtherScopesListForgetsWhatWasShared()
        try await hardLinksAreLeftOutAndSaid()
        try await aRefusalSaysNothingChanged()
        try await anEarlierMovesUndoStandsAndNeverListsASharedCopy()
        try theProgressCountsTheFilesThatStay()
        print("PASS: 15 Share Space checks (off the sheet is unchanged, Move to Trash is the default with nothing ticked, the confirmation counts every file and a cancel runs nothing, a run shares once and its copies leave the list, the figure is the measured one with what can hold the rest, a file not shared is named with its reason, Stop leaves the rest as it was, a second file left behind is named and one that may hold an edit is never called safe to delete, a held snapshot reaches the line, the other scope's list forgets what was shared, hard links are left out and said, a refusal says nothing changed, an earlier move's Undo stands and never lists a shared copy, the progress counts the files that stay)")
    }

    private static func group(_ id: String, _ megabytes: UInt64, copies: Int = 2) -> Spec {
        Spec(id: id, kind: "video", megabytes: megabytes, paths: (0..<copies).map { "\(home)/\($0 == 0 ? "Movies" : "Desktop/Copy \($0)")/\(id).mov" })
    }

    private struct Rig {
        let state: DuplicatesState
        let engine: FakeDuplicatesEngine
        let cleanup: () -> Void
    }

    private static func make(_ specs: [Spec]) async -> Rig {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-duplicates-share-\(UUID().uuidString)")
        let engine = FakeDuplicatesEngine()
        await engine.use(specs)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited },
                                  marker: InFlightMarker(directory: folder.appendingPathComponent("markers")))
        let state = DuplicatesState(engine: engine, actions: actions)
        state.editsAfterMove = { true }
        state.readFreeSpace = { nil }
        await state.scan()?.value
        return Rig(state: state, engine: engine, cleanup: { try? FileManager.default.removeItem(at: folder) })
    }

    private static func sheet(_ state: DuplicatesState) -> BoardDuplicatesSheet { BoardDuplicatesSheet.make(page: state, folder: nil, now: Date()) }

    /// Ticks every group, asks and confirms.
    private static func share(_ state: DuplicatesState) async throws {
        state.choose(.shareSpace)
        if state.tickedGroups.isEmpty { state.toggleSelectAll() }
        var previewID: String?
        await state.requestShare { _, id in previewID = id }?.value
        await state.finishShareConfirmation(true, previewId: try unwrap(previewID, "a preview"))?.value
    }

    private static func offTheSheetIsWhatItWas() async throws {
        let rig = await make([group("a", 900)])
        defer { rig.cleanup() }
        let state = rig.state
        await rig.engine.leave([FfiInterruptedShare(path: "\(home)/a.mov", leftPath: "\(home)/.tinysift-share-1", safeToDelete: true)])
        await state.readInterruptedShares()
        state.choose(.shareSpace)
        state.toggleGroup("a")
        let sheet = sheet(state)
        try check(state.action == .moveToTrash && !sheet.offersShare && sheet.shareLine == nil && state.interruptedShares.isEmpty, "no segment and no notice")
        try check(sheet.moveTitle.hasSuffix("to Trash…") && sheet.footerWords == "1 of 1 selected", "Move to Trash as before: \(sheet.moveTitle)")
        try check(state.requestShare { _, _ in } == nil, "nothing starts Share Space while it is off")
    }

    private static func moveToTrashIsTheDefaultAndNothingIsTicked() async throws {
        let rig = await make([group("a", 1_400, copies: 3), group("b", 4)])
        defer { rig.cleanup() }
        let state = rig.state
        try check(state.action == .moveToTrash && sheet(state).offersShare && sheet(state).shareLine == nil, "Move to Trash is picked first")
        state.choose(.shareSpace)
        try check(state.tickedGroups.isEmpty && !state.canMove, "nothing starts ticked")
        try check(sheet(state).footerWords == "Nothing selected" && sheet(state).moveTitle == "Share Space…", "the empty footer: \(sheet(state).footerWords)")
        try check(sheet(state).shareLine == DuplicatesShareCopy.line, "the line says every file stays")
        state.toggleGroup("a")
        let size = DuplicatesShareCopy.size(2_800 * megabyte)
        try check(sheet(state).footerWords == "Up to \(size) · 1 group" && sheet(state).moveTitle == "Share Space…", "the ticked footer: \(sheet(state).footerWords)")
        let a = try unwrap(state.group("a"), "group a")
        let row = BoardDuplicatesSheet.row(a, page: state, home: home)
        try check(row.keeps == "In ~/Movies and 2 other folders" && row.reason.isEmpty, "the row says where the files are: \(row.keeps)")
        let facts = BoardDuplicatesSheet.open(a, page: state, expanded: false, home: home).facts
        try check(!facts.contains { $0.contains("Trash") }, "an open group promises no Trash: \(facts)")
        state.choose(.moveToTrash)
        try check(state.tickedGroups.map(\.id) == ["a"] && BoardDuplicatesSheet.row(a, page: state, home: home).keeps == "Keeps ~/Movies", "the ticks stay with either action")
    }

    private static func theConfirmationCountsEveryFileAndACancelRunsNothing() async throws {
        let rig = await make([group("a", 1_400, copies: 3), group("b", 4)])
        defer { rig.cleanup() }
        let state = rig.state
        state.choose(.shareSpace)
        state.toggleSelectAll()
        var asked: (copy: ConfirmationCopy, id: String)?
        await state.requestShare { asked = ($0, $1) }?.value
        let (copy, id) = try unwrap(asked, "a confirmation")
        try check(copy.title == "Share the space of 5 files?" && copy.confirmLabel == "Share Space" && !copy.isDestructive, "three copies and the two they share with: \(copy.title)")
        try check(copy.message.hasPrefix("All 5 files stay in their folders") && copy.message.contains("compared again"), "what stays: \(copy.message)")
        try check(copy.note == "This frees up to \(DuplicatesShareCopy.size(2_804 * megabyte)). It cannot be undone, and no file is lost.", "the ceiling: \(copy.note ?? "nil")")
        try check(state.phase == .confirming && state.holdsFolderPage && !state.canChoose, "the sheet waits for the answer")
        try check(state.finishConfirmation(true, previewId: id) == nil && state.phase == .confirming, "a move cannot run this preview")
        state.finishShareConfirmation(false, previewId: id)
        let requests = await rig.engine.shareRequests
        try check(state.phase == .results && requests.isEmpty && state.tickedGroups.count == 2, "a cancel runs nothing and keeps the ticks")
        try check(state.finishShareConfirmation(true, previewId: id) == nil, "a cancelled preview is spent")
    }

    private static func aRunSharesOnceAndLeavesTheList() async throws {
        let rig = await make([group("a", 1_400, copies: 3), group("b", 4)])
        defer { rig.cleanup() }
        let state = rig.state
        state.toggleGroup("a")
        try await share(state)
        let result = try unwrap(state.shareResult, "a result"), requests = await rig.engine.shareRequests, moves = await rig.engine.moveRequests
        try check(result.title == "\(DuplicatesShareCopy.size(2_800 * megabyte)) freed · every file is still there" && result.lines.isEmpty && !result.warns, "the line: \(result)")
        try check(requests.count == 1 && moves.isEmpty, "one run, no move")
        try check(state.groups.map(\.id) == ["b"] && state.tickedGroups.isEmpty && state.canEdit && !state.canUndo, "the shared group leaves, the rest is under review, no Undo")
        try check(state.sharing == nil && !state.isWorking && !state.holdsActionGuard, "nothing stays held")
        let line = try unwrap(BoardDuplicatesSheet.Result.share(state), "the sheet's line")
        try check(line.actions == [.done] && line.mark == .symbol("checkmark") && BoardDuplicatesSheet.Result.of(state, finder: .observed("read")) == nil, "Done only: \(line)")
        state.dismissShare()
        try check(BoardDuplicatesSheet.Result.share(state) == nil, "Done ends the line")
    }

    private static func theFigureIsTheMeasuredOne() throws {
        let gigabyte: UInt64 = 1_000_000_000
        let all = DuplicatesShareCopy.outcome(shared: 2 * gigabyte, freed: 19 * gigabyte / 10, copies: 1)
        try check(all.title.hasPrefix("\(DuplicatesShareCopy.size(19 * gigabyte / 10)) freed · ") && all.detail == nil, "nearly all of it: \(all.title)")
        let part = DuplicatesShareCopy.outcome(shared: 2 * gigabyte, freed: gigabyte, copies: 1)
        try check(part.title.hasPrefix("\(DuplicatesShareCopy.size(gigabyte)) freed so far") && part.detail?.contains("Time Machine") == true
                  && part.detail?.contains(DuplicatesShareCopy.size(2 * gigabyte)) == true, "a part says what can hold the rest: \(part)")
        let none = DuplicatesShareCopy.outcome(shared: 2 * gigabyte, freed: 0, copies: 1)
        try check(none.title.hasPrefix("No space freed yet") && none.detail?.contains("Time Machine") == true, "nothing yet is not called freed: \(none)")
        let unknown = DuplicatesShareCopy.outcome(shared: 2 * gigabyte, freed: nil, copies: 1)
        try check(!unknown.title.contains("freed") && unknown.detail != nil, "an unread volume claims nothing freed: \(unknown)")
        try check(DuplicatesShareCopy.outcome(shared: 0, freed: 0, copies: 0).title == "No file was shared.", "no copy shared")
    }

    private static func aFileNotSharedIsNamedWithItsReason() async throws {
        let rig = await make([group("a", 1_400, copies: 3), group("b", 4), group("c", 900)])
        defer { rig.cleanup() }
        let state = rig.state
        await rig.engine.answerShare("b/b-m1", .skipped(reason: .check(reason: .changed, detail: nil), keeper: false))
        await rig.engine.answerShare("a/a-m1", .skipped(reason: .cloud, keeper: true))
        await rig.engine.answerShare("a/a-m2", .skipped(reason: .cloud, keeper: true))
        try await share(state)
        let result = try unwrap(state.shareResult, "a result")
        try check(result.warns && result.lines == ["2 copies of a.mov were skipped, because a cloud service syncs the copy marked Keep.",
                                                   "b.mov was skipped, because it changed after the scan."], "each file with its reason: \(result.lines)")
        try check(state.groups.map(\.id) == ["a", "b"], "what stayed is listed, what shared is not: \(state.groups.map(\.id))")
        let b = try unwrap(state.group("b"), "group b")
        try check(BoardDuplicatesSheet.row(b, page: state).warning == "b.mov was skipped, because it changed after the scan.", "its row says so")
        state.dismissShare()
        try check(BoardDuplicatesSheet.row(b, page: state).warning == nil, "Done ends the row's warning")
    }

    private static func stopLeavesTheRestAsItWas() async throws {
        let rig = await make([group("a", 1_400, copies: 3)])
        defer { rig.cleanup() }
        let state = rig.state
        await rig.engine.stallShare()
        state.choose(.shareSpace)
        state.toggleSelectAll()
        var previewID: String?
        await state.requestShare { _, id in previewID = id }?.value
        let run = state.finishShareConfirmation(true, previewId: try unwrap(previewID, "a preview"))
        for _ in 0..<200 where state.sharing?.done != 1 { try await Task.sleep(nanoseconds: 5_000_000) }
        let size = DuplicatesShareCopy.size
        try check(BoardDuplicatesSheet.Result.share(state)?.title == "Sharing 3 of 3 files · \(size(1_400 * megabyte)) of \(size(2_800 * megabyte))",
                  "the running line: \(BoardDuplicatesSheet.Result.share(state)?.title ?? "nil")")
        try check(sheet(state).caption.hasSuffix("sharing space…") && !state.canMove && !state.canChoose && state.scan() == nil, "the sheet waits for the run")
        try check(state.boardRun == .counted("Sharing", separator: " ", done: 3, of: 3)
                      && BoardDuplicatesSheet.Result.of(state, finder: .observed("read")) == nil, "the tile names the run, and nothing says files are being put back")
        state.stopShare()
        try check(BoardDuplicatesSheet.Result.share(state)?.actions == [.stop(enabled: false)], "Stop is pressed once")
        await run?.value
        let result = try unwrap(state.shareResult, "a result")
        try check(result.title.hasPrefix("\(size(1_400 * megabyte)) freed") && result.lines == ["Stopped before 1 copy, which is as it was."], "what was done and what was not: \(result)")
        try check(state.group("a")?.members.count == 2, "the copy not reached stays listed")
    }

    private static func aSecondFileLeftBehindIsNamed() async throws {
        let rig = await make([group("a", 900)])
        defer { rig.cleanup() }
        let left = FfiInterruptedShare(path: "\(home)/Desktop/Copy 1/a.mov", leftPath: "\(home)/Desktop/Copy 1/.tinysift-share-1", safeToDelete: true)
        await rig.engine.answerShare("a/a-m1", .failed(detail: "denied", left: FfiShareLeft(path: left.leftPath, safeToDelete: true)), replaced: true)
        await rig.engine.leave([left])
        try await share(rig.state)
        let result = try unwrap(rig.state.shareResult, "a result")
        try check(result.warns && result.lines.count == 1 && result.lines[0].contains(".tinysift-share-1") && result.unshared.isEmpty, "the file left is named: \(result.lines)")
        try check(rig.state.groups.isEmpty && rig.state.interruptedShares == [left], "the copy shares its space, and the notice offers the file")
        try check(DuplicatesShareCopy.interrupted([left]).contains("a.mov"), "the notice names the file it is beside")
        try check(result.lines[0].contains("You can delete it") && DuplicatesShareCopy.interrupted([left]).contains("You can delete it"), "a clone can go")
    }

    /// Something wrote the copy around the replacement, so the second file may hold the only copy of an edit.
    private static func aSecondFileThatMayHoldAnEditIsNeverCalledSafe() async throws {
        for replaced in [false, true] {
            let rig = await make([group("a", 900)])
            defer { rig.cleanup() }
            let left = FfiShareLeft(path: "\(home)/Desktop/Copy 1/.tinysift-share-1", safeToDelete: false)
            await rig.engine.answerShare("a/a-m1", .failed(detail: "changed", left: left), replaced: replaced)
            try await share(rig.state)
            let result = try unwrap(rig.state.shareResult, "a result")
            try check(result.title == "No file was shared." && result.warns && result.unshared.count == 1, "it is not called shared: \(result)")
            let said = result.lines.joined(separator: " ")
            try check(said.contains(".tinysift-share-1") && said.contains("may hold your latest edit") && !said.contains("You can delete"), "the edit is protected: \(said)")
        }
        let safe = FfiInterruptedShare(path: "\(home)/b.mov", leftPath: "\(home)/.tinysift-share-2", safeToDelete: true)
        let edited = FfiInterruptedShare(path: "\(home)/a.mov", leftPath: "\(home)/.tinysift-share-1", safeToDelete: false)
        let notice = DuplicatesShareCopy.interrupted([safe, edited])
        try check(!notice.contains("You can delete") && notice.contains("a.mov") && DuplicatesShareCopy.shownFirst([safe, edited]) == edited, "one that may hold an edit leads: \(notice)")
    }

    /// The measured figure goes from core's report to the line, not the shared one.
    private static func aSnapshotsHoldReachesTheLine() async throws {
        let rig = await make([group("a", 2_000)])
        defer { rig.cleanup() }
        await rig.engine.measureFreed { _ in 0 }
        try await share(rig.state)
        let result = try unwrap(rig.state.shareResult, "a result")
        try check(result.title.hasPrefix("No space freed yet") && result.lines.count == 1 && result.lines[0].contains("Time Machine"), "nothing measured, nothing claimed: \(result)")
    }

    /// The home's list and a folder's are two states over the same files.
    private static func theOtherScopesListForgetsWhatWasShared() async throws {
        let home = await make([group("a", 900), group("b", 300)]), folder = await make([group("a", 900)])
        defer { home.cleanup(); folder.cleanup() }
        folder.state.sharedPaths = { home.state.forget(sharedElsewhere: $0) }
        try await share(folder.state)
        try check(home.state.groups.map(\.id) == ["b"], "a group whose space is shared now leaves the other list: \(home.state.groups.map(\.id))")
    }

    private static func hardLinksAreLeftOutAndSaid() async throws {
        let rig = await make([group("a", 900, copies: 3)])
        defer { rig.cleanup() }
        let state = rig.state
        await rig.engine.hardLink(["a-m1"])
        state.choose(.shareSpace)
        state.toggleSelectAll()
        var asked: (copy: ConfirmationCopy, id: String)?
        await state.requestShare { asked = ($0, $1) }?.value
        let (copy, id) = try unwrap(asked, "a confirmation")
        try check(copy.title == "Share the space of 2 files?" && copy.message.contains("1 copy with hard links is left out"), "the one left out is said: \(copy.message)")
        state.finishShareConfirmation(false, previewId: id)
        await rig.engine.hardLink(["a-m1", "a-m2"])
        state.toggleSelectAll()
        asked = nil
        await state.requestShare { asked = ($0, $1) }?.value
        try check(asked == nil && state.shareResult?.title == DuplicatesShareCopy.hardLinked && state.phase == .results, "nothing left to share says why")
    }

    private static func aRefusalSaysNothingChanged() async throws {
        let rig = await make([group("a", 900)])
        defer { rig.cleanup() }
        let state = rig.state
        await rig.engine.failShare(.Cancelled)
        try await share(state)
        try check(state.shareResult?.title.hasPrefix("Nothing was changed.") == true && state.shareResult?.warns == true && state.problem == nil, "a refusal in its own words")
        try check(state.group("a") != nil && state.phase == .results && !state.isWorking, "the list stays")
        await rig.engine.failShare(.PreviewInvalid(detail: "old"))
        try await share(state)
        try check(state.phase == .notScanned && state.shareResult?.title == DuplicatesShareCopy.outOfDate, "an old list asks for a scan")
    }

    private static func anEarlierMovesUndoStandsAndNeverListsASharedCopy() async throws {
        let rig = await make([group("a", 900), group("b", 300), group("c", 200, copies: 3)])
        defer { rig.cleanup() }
        let state = rig.state
        state.toggleGroup("a")
        state.toggleCopy("c-m1", in: "c")
        var previewID: String?
        await state.requestMove { _, id in previewID = id }?.value
        await state.finishConfirmation(true, previewId: try unwrap(previewID, "a preview"))?.value
        try check(state.canUndo && state.groups.map(\.id) == ["b", "c"], "a move, then the rest")
        try await share(state)
        try check(state.shareResult?.warns == false && state.groups.isEmpty && state.canUndo, "the rest shares its space and Undo stands")
        try check(BoardDuplicatesSheet.Result.of(state, finder: .observed("read"))?.actions.contains(.undo(enabled: true)) == true, "the move's line keeps its Undo under the other")
        await state.undo()?.value
        try check(state.groups.map(\.id) == ["a", "c"], "Undo lists the moved copies and not a shared group: \(state.groups.map(\.id))")
        try check(state.group("c")?.members.map(\.id) == ["c-m0", "c-m1"], "nor a shared copy of a group it touched")
    }

    private static func theProgressCountsTheFilesThatStay() throws {
        let items = [("a", 1_400), ("a", 1_400), ("b", 4)].map { DuplicatesShareRun.Item(groupID: $0.0, bytes: UInt64($0.1) * megabyte) }
        let lines = (0...3).map { done -> Int in DuplicatesShareRun(items: items, done: done).current }
        try check(DuplicatesShareRun(items: items).files == 5 && lines == [2, 3, 5, 5], "each group's kept file counts with its first copy: \(lines)")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "missing \(what)") }
        return value
    }
}
