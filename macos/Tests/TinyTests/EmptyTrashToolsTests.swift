import Foundation
import TinyEngine

/// Empty Trash on the tools' sheets (spec 2026-12-24-empty-trash-step, step 2). Every engine is a fake: no Trash is emptied.
@MainActor enum EmptyTrashToolsTests {
    static func run() async throws {
        defer { EmptyTrashSwitch.override = nil }
        EmptyTrashSwitch.override = true
        try theFreedLineSaysOnlyItsOwnRun()
        try theConfirmationSaysUndoEnds()
        try await theSheetItWasPressedOnSaysWhatWasFreed()
        try await aFailedEmptyIsNeverFreed()
        try await anEmptyTrashEndsWhatTheToolsOffer()
        try await applicationsOffersEmptyTrash()
        EmptyTrashSwitch.override = false
        try await offChangesNothing()
        print("PASS: 7 tool Empty Trash checks (freed line and its own run's readings, Undo named in the confirmation, the sheet it was pressed "
              + "on, a failed one, a Trash found empty, Applications, and the switch off)")
    }

    private typealias Step = EmptyTrashStepTests
    private static let gb: UInt64 = 1_000_000_000

    private static func theFreedLineSaysOnlyItsOwnRun() throws {
        let start = Step.start
        let preview = FfiPreview(previewId: "p", items: [], excluded: [], bytesSelected: 0, expiresInSeconds: 60, bytesToFree: 0,
                                 bytesToFreeIsUpperBound: false, bytesToTrash: 0, bytesRequested: 0, bytesNeedingAdmin: 0)
        var record = CleanRunReport(preview: preview, startedAt: start)
        let emptied = EmptiedTrash(place: .largeFiles, freed: 7 * gb, upperBound: false, startedAt: start)
        try check(TrashFreed.make(emptied, record: nil) == TrashFreed(title: "\(CleanCopy.bytes(7 * gb)) freed", detail: nil), "no readings: none is said")
        record.freeSpace = [.init(at: start, freeBytes: 46_000_000_000), .init(at: start, freeBytes: 53_000_000_000)]
        let line = LookSmartCleanFreeSpace(before: 46_000_000_000, now: 53_000_000_000, capacity: nil)?.line
        try check(TrashFreed.make(emptied, record: record).detail == line, "both readings: \(String(describing: line))")
        record.freeSpace[1] = .init(at: start, freeBytes: 47_000_000_000)
        try check(TrashFreed.make(emptied, record: record).detail?.contains("macOS still holds part of this space") == true, "a rise under half says why")
        let later = CleanRunReport(preview: preview, startedAt: start.addingTimeInterval(60))
        try check(TrashFreed.make(emptied, record: later).detail == nil, "a later run's readings are not this one's")
        let most = EmptiedTrash(place: .largeFiles, freed: 7 * gb, upperBound: true, startedAt: start)
        try check(TrashFreed.make(most, record: nil).title.hasPrefix("up to "), "an upper bound says so")
        let nothing = EmptiedTrash(place: .largeFiles, freed: 0, upperBound: false, startedAt: start)
        try check(TrashFreed.make(nothing, record: nil).title == BoardResult.emptiedTitle, "nothing measured: no `0 KB freed`")
    }

    private static func theConfirmationSaysUndoEnds() throws {
        let evidence = [Step.entry("a.mov", 10, 1_798_000_010)]
        try check(Step.confirm(evidence, endsUndo: true).message.contains(EmptyTrashConfirmation.undoEnds), "an Undo that stands is named")
        try check(!Step.confirm(evidence).message.contains(EmptyTrashConfirmation.undoEnds), "none stands: nothing is said")
        try check(Step.confirm([], endsUndo: true).message == "base \(EmptyTrashConfirmation.undoEnds)", "also when the contents were not read")
    }

    /// A state whose Trash holds one item and whose run answers with `report`, with `sheet` open.
    private static func open(_ sheet: BoardSheet, _ report: FfiRemovalReport) async -> (AppState, FakeCleanEngine, () -> Void) {
        let (state, engine, cleanup) = await Step.make()
        await engine.useCategories(Step.caches + [Step.trash([Step.entry("a.mov", 7 * gb, 1)], size: 7 * gb)])
        await engine.answerRemoval(with: report)
        state.boardSheet = sheet
        return (state, engine, cleanup)
    }

    private static let emptied = Step.report("tr-1", "trash", .trashEmptied, .removed, freed: 7 * gb)

    private static func theSheetItWasPressedOnSaysWhatWasFreed() async throws {
        let (state, engine, cleanup) = await open(.largeFiles, emptied)
        defer { cleanup() }
        var asked = 0, ended = 0
        state.emptyTrashAfterLargeFilesMove(on: .largeFiles, present: { _, _, _, decide in asked += 1; decide(false) }, { ended += 1 })
        try await Step.until { asked == 1 }
        try await Task.sleep(nanoseconds: 50_000_000)
        let ran = await engine.executed.count
        try check(ran == 0 && ended == 0 && state.trashFreed(on: .largeFiles) == nil, "a Cancel runs nothing and says nothing")
        state.emptyTrashAfterLargeFilesMove(on: .largeFiles, present: { _, _, _, decide in decide(true) }, { ended += 1 })
        try await Step.until { state.emptiedTrash != nil }
        try check(ended == 1 && state.trashFreed(on: .largeFiles)?.title == "\(CleanCopy.bytes(7 * gb)) freed", "the sheet says core's figure")
        try check(state.trashFreed(on: .duplicates) == nil, "and no other sheet does")
        let write = UUID()
        try check(state.actions.beginTracked(write, summary: "Move 1 file"), "a later write starts")
        try check(state.trashFreed(on: .largeFiles) == nil, "and ends the line")
        state.actions.endTracked(write)
        try check(state.trashFreed(on: .largeFiles) == nil, "for good")
        state.emptiedTrash = EmptiedTrash(place: .largeFiles, freed: gb, upperBound: false, startedAt: nil)
        state.boardSheet = nil
        try check(state.emptiedTrash == nil, "so does closing the sheet")
        // Closed while Finder works: said once in a toast.
        state.emptyTrashAfterLargeFilesMove(on: .duplicates, present: { _, _, _, decide in decide(true) }, { ended += 1 })
        try await Step.until { state.actions.notice?.text.hasPrefix("\(CleanCopy.bytes(7 * gb)) freed") == true }
        try check(state.emptiedTrash == nil, "with no sheet there is no line")
    }

    private static func aFailedEmptyIsNeverFreed() async throws {
        let failed = FfiRemovalResult(candidateId: "tr-1", categoryId: "trash", path: "/u/.Trash", sizeBytes: 7 * gb,
                                      outcome: .failed(reason: .trashFailed, detail: "timed out", sourceStillPresent: true),
                                      extent: .notRemoved, bytesFreed: 0, bytesLeft: 7 * gb, cause: .other)
        var report = emptied
        report.results = [failed]
        report.bytesFreed = 0
        report.failedCount = 1
        let (state, _, cleanup) = await open(.duplicates, report)
        defer { cleanup() }
        var ended = 0
        state.emptyTrashAfterLargeFilesMove(on: .duplicates, present: { _, _, _, decide in decide(true) }, { ended += 1 })
        try await Step.until { state.actions.notice?.text.hasPrefix("Trash not emptied.") == true }
        try check(ended == 0 && state.emptiedTrash == nil, "the tool's line stays and nothing reads as freed")
        // A confirmed press core refused is answered too.
        let (refused, engine, refusedCleanup) = await open(.projects, emptied)
        defer { refusedCleanup() }
        await engine.failExecute(with: .PreviewInvalid(detail: "expired"))
        refused.emptyTrashAfterLargeFilesMove(on: .projects, present: { _, _, _, decide in decide(true) }, { ended += 1 })
        try await Step.until { refused.actions.notice?.text.hasPrefix("This review is no longer valid") == true }
        try check(ended == 0 && refused.emptiedTrash == nil, "with the reason, and nothing reads as freed")
        // So is one that never got to its confirmation.
        let (unread, unreadEngine, unreadCleanup) = await open(.projects, emptied)
        defer { unreadCleanup() }
        await unreadEngine.failPreview(with: .Io(detail: "disk went away"))
        var asked = 0
        unread.emptyTrashAfterLargeFilesMove(on: .projects, present: { _, _, _, _ in asked += 1 }, { ended += 1 })
        try await Step.until { unread.actions.notice?.text.contains("disk went away") == true }
        try check(asked == 0 && ended == 0 && unread.emptiedTrash == nil, "no confirmation, and the reason is said")
    }

    private static func anEmptyTrashEndsWhatTheToolsOffer() async throws {
        let (state, engine, cleanup) = await open(.projects, emptied)
        defer { cleanup() }
        await engine.useCategories(Step.caches + [Step.trash([], size: 0)])
        var asked = 0
        state.emptyTrashAfterLargeFilesMove(on: .projects, present: { _, _, _, decide in asked += 1; decide(true) }, {})
        try await Step.until { state.actions.notice?.text == CleanCopy.trashAlreadyEmpty }
        try check(asked == 0 && state.projects.trashFollowUp == .emptied && state.uninstall.payoffTrash == .emptied && state.emptiedTrash == nil,
                  "nothing asks, and Projects and Applications offer Empty Trash no more")
    }

    // MARK: Applications

    private static func applicationsOffersEmptyTrash() async throws {
        let (sheet, cleanup) = try await uninstalled([("app", .movedToTrash), ("cache", .movedToTrash)])
        defer { cleanup() }
        try check(sheet.line?.trash == .empty && sheet.line?.action == .showDetails, "Empty Trash beside Show Details: \(String(describing: sheet.line))")
        sheet.finder = { .blocked("off") }
        try check(sheet.line?.trash == .openAutomation && sheet.line?.mark == .symbol("trash")
                    && sheet.line?.detail?.contains(PermissionCopy.finderTurnedOff) == true, "Finder off: System Settings before a press")
        sheet.finder = { .checking }
        sheet.uninstall.noteEmptyTrashRefused()
        try check(sheet.line?.trash == .openAutomation && sheet.line?.mark == .warning && sheet.line?.detail?.contains(PermissionCopy.trashNotEmptied) == true,
                  "refused: the line says so")
        sheet.finder = { .observed("allowed") }
        try check(sheet.line?.trash == .empty, "allowed again: Empty Trash is back")
        sheet.uninstall.noteTrashEmptied()
        try check(sheet.line?.trash == nil && sheet.line?.detail?.contains("the Trash was emptied") == true, "emptied elsewhere: nothing to empty")
        sheet.uninstall.trashEmptiedHere()
        try check(sheet.uninstall.payoff == nil, "emptied here with nothing left behind: the freed line takes its place")
        let (partly, partlyCleanup) = try await uninstalled([("app", .movedToTrash), ("cache", .notAttempted)])
        defer { partlyCleanup() }
        partly.uninstall.trashEmptiedHere()
        try check(partly.line?.mark == .warning && partly.line?.trash == nil, "what stayed is still said")
    }

    /// The Applications sheet after an uninstall of Discord, which kept no data of the person's, that ended as `outcomes`.
    private static func uninstalled(_ outcomes: [(String, FfiItemOutcome)]) async throws -> (BoardApplicationsSheet, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-empty-trash-apps-\(UUID().uuidString)")
        let marker = InFlightMarker(directory: directory)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        let engine = FakeUninstallEngine(marker: marker)
        await engine.usePreview(UninstallTests.preview(items: [UninstallTests.item("app", .app), UninstallTests.item("cache", .cache)]))
        let uninstall = UninstallState(engine: engine, actions: actions)
        let sheet = BoardApplicationsSheet(uninstall: uninstall, cask: CaskState(engine: FakeCaskEngine(marker: marker), actions: actions), actions: actions,
                                           measuring: { false }, isLive: { _ in false }, resolveQuit: { _, _ in .unavailable("nothing is quit") })
        await uninstall.list()?.value
        guard let row = sheet.rows(running: []).first(where: { $0.app.name == "Discord" }) else { throw CheckFailure(message: "no Discord row") }
        await sheet.uninstallPressed(row)?.value
        await engine.holdExecute()
        guard uninstall.requestMove() != nil, let id = uninstall.pendingConfirmation else { throw CheckFailure(message: "no confirmation") }
        let run = uninstall.finishConfirmation(true, previewId: id)
        try await Step.until { await engine.heldCount == 1 }
        await engine.release(report: UninstallTests.report(outcomes, stopped: nil))
        await run?.value
        uninstall.close()
        return (sheet, { try? FileManager.default.removeItem(at: directory) })
    }

    /// AC1: a release draws no freed line, no button on Applications and today's words.
    private static func offChangesNothing() async throws {
        let (state, _, cleanup) = await open(.largeFiles, emptied)
        defer { cleanup() }
        var ended = 0
        state.emptyTrashAfterLargeFilesMove(on: .largeFiles, present: { _, _, _, decide in decide(true) }, { ended += 1 })
        try await Step.until { ended == 1 }
        try check(state.emptiedTrash == nil && state.uninstall.payoffTrash == .offered, "the line closes with no figure, as today")
        let (sheet, sheetCleanup) = try await uninstalled([("app", .movedToTrash), ("cache", .movedToTrash)])
        defer { sheetCleanup() }
        try check(sheet.line?.trash == nil && sheet.line?.detail?.hasSuffix(" moved to the Trash") == true, "Applications offers no Empty Trash")
    }
}
