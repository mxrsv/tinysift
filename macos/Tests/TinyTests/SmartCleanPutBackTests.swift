import Foundation
import TinyEngine

/// Put Back for Smart Clean (spec 2026-12-25-smart-clean-put-back, step 1). Every engine is `FakeCleanEngine`: nothing moves.
@MainActor enum SmartCleanPutBackTests {
    static func run() async throws {
        defer { SmartCleanPutBackSwitch.override = nil }
        SmartCleanPutBackSwitch.override = true
        try theListSaysWhereEachItemIs()
        try everyRefusalSaysWhyAndOffersARetryOnlyWhereItHelps()
        try await theResultOffersItAndItsFiguresFollow()
        try await whatHasNoSizeIsOfferedToo()
        try await theTrashTilesPressTakesItOffOnce()
        try await onePressPutsOneItemBack()
        try pastCleansAreListedRunByRun()
        try await pastCleansGoBackFromTheReviewSheet()
        try await aRefusalByMacosIsTriedAgainOnReturn()
        try await aRefusalBehindAnotherAppIsSeenOnce()
        try await aReturnDuringAPressLooksOnceItEnds()
        try await aPressDuringALookLooksAgain()
        try await aPressEndsALookAtPastCleans()
        try await aListOpenedDuringAPressLooksOnceItEnds()
        try await whatGoesBackIsListedAgain()
        try await aRefusedPressMovesNothingAndSaysSo()
        try await aListReadBeforeAPressIsNotKept()
        try await anOlderReadNeverWins()
        try await withTheSwitchOffNothingIsOffered()
        print("PASS: 19 Put Back checks (the list, every refusal, the Result sheet's button and figures, items of no size, the Trash tile, one item and all of them, past cleans run by run, a refusal by macOS and when it goes, a look a press dropped, every list shows what is back, a refused "
              + "press, a late reading, two readings out of order, and the switch off)")
    }

    private static let gb: UInt64 = 1_000_000_000

    private static func item(_ id: String, _ bytes: UInt64, _ state: FfiPutBackState = .inTrash) -> FfiPutBackItem {
        FfiPutBackItem(itemId: id, categoryId: "downloads-old", path: "/u/Downloads/\(id)", sizeBytes: bytes, state: state)
    }

    private static func list(_ items: [FfiPutBackItem]) -> FfiPutBackRun { FfiPutBackRun(runId: "b1", at: 1_798_000_000, items: items) }

    private static func theListSaysWhereEachItemIs() throws {
        let run = list([item("small", gb), item("back", 2 * gb, .putBack), item("gone", 3 * gb, .gone), item("large", 4 * gb), item("blind", 5 * gb, .unreadable)])
        let sheet = BoardPutBack.make(run: run, kept: [:], deleted: "up to 12 GB", home: "/u")
        try check(sheet.rows.map(\.id) == ["blind", "large", "gone", "back", "small"], "largest first: \(sheet.rows.map(\.id))")
        try check(sheet.rows.map(\.standing) == [.inTrash, .inTrash, .gone, .putBack, .inTrash], "where each one is: \(sheet.rows.map(\.standing))")
        try check(sheet.subtitle == "3 items · \(CleanCopy.bytes(10 * gb))", "only what is, or may be, in the Trash counts: \(sheet.subtitle)")
        try check(sheet.all == ["blind", "large", "small"], "Put All Back takes what is offered: \(sheet.all)")
        try check(sheet.needsAccess, "a Trash that cannot be read is said, and never reads as gone")
        try check(sheet.rows[1].folder == "~/Downloads" && sheet.rows[1].name == "large", "its name and folder")
        try check(sheet.deleted == "Up to 12 GB was deleted for good and can’t be put back.", "what cannot come back: \(String(describing: sheet.deleted))")
        let one = BoardPutBack.make(run: list([item("a", gb)]), kept: [:], deleted: nil)
        try check(one.all.isEmpty && one.deleted == nil && !one.needsAccess, "one item has its own button")
        let none = BoardPutBack.make(run: list([item("a", gb, .putBack)]), kept: [:], deleted: nil)
        try check(none.subtitle == BoardPutBack.nothingLeft && none.rows.count == 1, "the row stays when nothing is left")
    }

    private static func everyRefusalSaysWhyAndOffersARetryOnlyWhereItHelps() throws {
        let cases: [(FfiPutBackOutcome, retry: Bool, word: String)] = [
            (.originalExists, false, "A new one"), (.folderMissing, false, "folder is gone"), (.replaced, false, "changed in the Trash"),
            (.appRunning(app: "Slack"), true, "Quit Slack"), (.noPermission(detail: "x"), true, "macOS"), (.failed(detail: "x"), true, "could not be moved"),
        ]
        for (outcome, retry, word) in cases {
            let sheet = BoardPutBack.make(run: list([item("a", gb), item("b", gb)]), kept: ["a": outcome], deleted: nil)
            guard case .kept(let reason, let again) = sheet.rows[0].standing else { throw CheckFailure(message: "\(outcome) says why") }
            try check(again == retry && sheet.rows[0].offers == retry && reason.contains(word) && !reason.contains("x "), "\(outcome): \(reason)")
            try check(sheet.rows[0].spoken.contains(BoardPutBack.notDone) && sheet.rows[1].standing == .inTrash, "said aloud, and only for its row")
            try check(sheet.needsAccess == (word == "macOS"), "only a refusal by macOS offers Full Disk Access: \(outcome)")
        }
        let swapped = BoardPutBack.make(run: list([item("a", gb, .replaced)]), kept: ["a": .replaced], deleted: nil)
        guard case .kept(_, retry: false) = swapped.rows[0].standing else { throw CheckFailure(message: "found changed there: \(swapped.rows)") }
        try check(SmartCleanPutBack.make(list([item("a", gb, .replaced)])) == SmartCleanPutBack(), "it still takes its space, and the list stays to say why")
        let emptied = BoardPutBack.make(run: list([item("a", gb, .gone)]), kept: ["a": .noPermission(detail: "x")], deleted: nil)
        try check(!emptied.needsAccess, "a refusal ends with its item")
        let gone = BoardPutBack.make(run: list([item("a", gb, .gone)]), kept: ["a": .originalExists], deleted: nil)
        try check(gone.rows[0].standing == .gone, "what the Trash says now wins over an older refusal")
    }

    private static let caches = "user-caches"

    /// A clean that moved `sizes` to the Trash, as run `b1`, with its Result sheet open.
    private static func cleaned(_ items: [FfiPutBackItem], outcomes: [String: FfiPutBackOutcome] = [:],
                                error: FfiError? = nil) async throws -> (AppState, FakeCleanEngine, () -> Void) {
        let (state, engine, cleanup) = await EmptyTrashStepTests.make()
        var report = EmptyTrashStepTests.report("uc-1", caches, .movedToTrash, .movedToTrash, moved: items.reduce(0) { $0 + $1.sizeBytes })
        report.putBackRun = "b1"
        await engine.answerRemoval(with: report)
        await engine.leaveInTrash(list(items), outcomes: outcomes, error: error)
        state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: [])
        state.clean.toggle(card: caches)
        state.openReviewSheet()
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
        try await EmptyTrashStepTests.until { state.boardSheet == .result }
        return (state, engine, cleanup)
    }

    private static func result(_ state: AppState) throws -> BoardResult {
        guard let result = state.boardResult(now: Date()) else { throw CheckFailure(message: "the run has a result") }
        return result
    }

    private static func theResultOffersItAndItsFiguresFollow() async throws {
        let (state, engine, cleanup) = try await cleaned([item("a", 3 * gb), item("b", gb), item("c", 2 * gb)])
        defer { cleanup() }
        let first = try result(state)
        try check(first.offersPutBack && first.putBackLine == nil && first.trashStep == BoardResult.stepText(CleanCopy.bytes(6 * gb)),
                  "offered before the list is read: \(String(describing: first.trashStep))")
        await engine.leaveInTrash(list([item("a", 3 * gb, .putBack), item("b", gb, .gone), item("c", 2 * gb)]))
        await state.readPutBack()
        let after = try result(state)
        try check(after.putBackLine == "\(CleanCopy.bytes(3 * gb)) of it put back" && after.offersPutBack, "\(String(describing: after.putBackLine))")
        try check(after.trashStep == BoardResult.stepText(CleanCopy.bytes(2 * gb)), "the step counts what is still there: \(String(describing: after.trashStep))")
        try check(after.figures == first.figures, "what the run did stays")
        try check(state.boardFreed?.moved == 2 * gb, "and Smart Clean's tile follows: \(String(describing: state.boardFreed?.moved))")
        await engine.leaveInTrash(list([item("a", 3 * gb, .putBack), item("b", gb, .gone), item("c", 2 * gb, .putBack)]))
        await state.readPutBack()
        let none = try result(state)
        try check(state.boardFreed == nil, "nor does the tile say anything moved")
        try check(none.trashStep == nil && !none.offersPutBack && none.putBackLine != nil, "nothing left there: the step goes")
    }

    /// A clone or a file kept in iCloud measures 0 bytes and still goes back.
    private static func whatHasNoSizeIsOfferedToo() async throws {
        let (state, engine, cleanup) = try await cleaned([item("a", 0)])
        defer { cleanup() }
        await state.readPutBack()
        let nothing = try result(state)
        try check(nothing.offersPutBack && nothing.trashStep == nil, "a run that moved only such a file: \(nothing)")
        await engine.leaveInTrash(list([item("a", 0, .putBack)]))
        await state.readPutBack()
        let back = try result(state)
        try check(!back.offersPutBack, "and no longer once it is back")
    }

    /// The Trash tile's own run keeps what the Clean before it left, with what went back taken off once.
    private static func theTrashTilesPressTakesItOffOnce() async throws {
        let (state, engine, cleanup) = try await cleaned([item("a", 2 * gb), item("b", 3 * gb)])
        defer { cleanup() }
        await engine.leaveInTrash(list([item("a", 2 * gb, .putBack), item("b", 3 * gb)]))
        await state.readPutBack()
        guard let freed = state.boardFreed, freed.moved == 3 * gb else { throw CheckFailure(message: "3 GB still there: \(String(describing: state.boardFreed))") }
        state.boardSheet = nil
        await engine.useCategories(EmptyTrashStepTests.caches + [EmptyTrashStepTests.trash([EmptyTrashStepTests.entry("b", 3 * gb, 1)], size: 3 * gb)])
        await engine.answerRemoval(with: EmptyTrashStepTests.report("tr-1", "trash", .trashEmptied, .removed, freed: 3 * gb))
        await engine.holdRemoval()
        state.boardEmptyTrashTile(present: { _, _, _, decide in decide(true) })
        try await EmptyTrashStepTests.until { await engine.removalHeld }
        try check(BoardFreed.of(state.clean) == nil && state.boardFreed?.moved == 3 * gb, "while it empties: \(String(describing: state.boardFreed?.moved))")
        await engine.releaseRemoval()
        try await EmptyTrashStepTests.until { state.trash.press == .none }
    }

    private static func onePressPutsOneItemBack() async throws {
        let (state, engine, cleanup) = try await cleaned([item("a", 3 * gb), item("b", gb), item("c", 2 * gb)], outcomes: ["b": .appRunning(app: "Slack")])
        defer { cleanup() }
        state.openPutBack()
        try check(state.boardSheet == .putBack(run: "b1") && state.boardTrail == [.result], "in the Result sheet's place, with Back")
        try check(state.boardPutBack("b1") == nil, "nothing to list before core says")
        await state.putBack.read("b1")
        let press = state.putBack.putBack(["a"], of: "b1")
        try check(state.putBack.isWorking && state.actions.isRunning && state.runningWrite(besides: .clean) == "Put Back", "a write like any other")
        try check(state.putBack.putBack(["c"], of: "b1") == nil, "a second press waits")
        await press?.value
        try check(!state.putBack.isWorking && !state.actions.isRunning, "the guard is free again")
        try check(state.boardPutBack("b1")?.rows.map(\.standing) == [.putBack, .inTrash, .inTrash], "one item went back, in its place")
        await state.putBack.putBack(state.boardPutBack("b1")?.all ?? [], of: "b1")?.value
        let asks = await engine.putBackAsks
        try check(asks == [["a"], ["c", "b"]], "all of what is left: \(asks)")
        let rows = state.boardPutBack("b1")?.rows ?? []
        try check(rows.count == 3 && rows[1].standing == .putBack && rows[2].offers && rows[2].standing != .inTrash, "one that stays says why: \(rows)")
        state.boardBack()
        let back = try result(state)
        try check(back.putBackLine == "\(CleanCopy.bytes(5 * gb)) of it put back", "Back finds the figures as they are")
        state.openPutBack()
        try check(state.boardPutBack("b1")?.rows[2].standing == .inTrash, "opened again, a refusal can be tried again")
    }

    /// Back from System Settings: the notice goes until macOS refuses again.
    private static func aRefusalByMacosIsTriedAgainOnReturn() async throws {
        let (state, _, cleanup) = try await cleaned([item("a", gb)], outcomes: ["a": .noPermission(detail: "x")])
        defer { cleanup() }
        await state.putBack.read("b1")
        await state.putBack.putBack(["a"], of: "b1")?.value
        try check(state.boardPutBack("b1")?.needsAccess == true, "macOS refused")
        state.putBack.cameBack()
        _ = await state.putBack.look(at: "b1")
        let sheet = state.boardPutBack("b1")
        try check(sheet?.needsAccess == false && sheet?.rows.map(\.standing) == [.inTrash], "offered again: \(String(describing: sheet))")
    }

    /// The press ended while another app was in front: the first look on return keeps what it said, the next one offers it again.
    private static func aRefusalBehindAnotherAppIsSeenOnce() async throws {
        let (state, _, cleanup) = try await cleaned([item("a", gb)], outcomes: ["a": .noPermission(detail: "x")])
        defer { cleanup() }
        _ = await state.putBack.look(at: "b1")
        state.isFront = { false }
        await state.putBack.putBack(["a"], of: "b1")?.value
        state.isFront = { true }
        state.putBack.cameBack()
        _ = await state.putBack.look(at: "b1")
        try check(state.boardPutBack("b1")?.needsAccess == true, "nobody had seen it yet")
        state.putBack.cameBack()
        _ = await state.putBack.look(at: "b1")
        try check(state.boardPutBack("b1")?.needsAccess == false, "offered again")
    }

    private static func aReturnDuringAPressLooksOnceItEnds() async throws {
        let (state, _, cleanup) = try await cleaned([item("a", gb)], outcomes: ["a": .noPermission(detail: "x")])
        defer { cleanup() }
        _ = await state.putBack.look(at: "b1")
        let looks = state.putBack.looks
        let press = state.putBack.putBack(["a"], of: "b1")
        state.putBack.cameBack()
        try check(state.putBack.isWorking && state.putBack.looks == looks, "a look now would be dropped")
        await press?.value
        try check(state.putBack.looks == looks + 1, "the list looks again")
        _ = await state.putBack.look(at: "b1")
        try check(state.boardPutBack("b1")?.needsAccess == true, "and keeps what the press said")
    }

    private static func aPressDuringALookLooksAgain() async throws {
        let (state, engine, cleanup) = try await cleaned([item("a", gb), item("b", gb)])
        defer { cleanup() }
        _ = await state.putBack.look(at: "b1")
        let looks = state.putBack.looks
        await engine.holdPast()
        let look = Task { await state.putBack.look(at: "b1") }
        try await EmptyTrashStepTests.until { await engine.pastHeld }
        let press = state.putBack.putBack(["a"], of: "b1")
        await engine.releasePast()
        _ = await look.value
        await press?.value
        try check(state.putBack.looks == looks + 1, "what the press dropped is looked for again")
        try check(state.boardPutBack("b1")?.rows.map(\.standing) == [.putBack, .inTrash], "the press's answer stands")
        await state.putBack.putBack(["b"], of: "b1")?.value
        try check(state.putBack.looks == looks + 1, "a press alone asks for no look")
    }

    /// The look was at the first run when macOS refused an item of the second: it never reaches the second run to clear that.
    private static func aPressEndsALookAtPastCleans() async throws {
        let (state, engine, cleanup) = await EmptyTrashStepTests.make()
        defer { cleanup() }
        let now = Date()
        await engine.leaveInTrash(nil, outcomes: ["b": .noPermission(detail: "x")])
        await engine.keepPast([past("p1", at: now, [item("a", gb)]), past("p2", at: now.addingTimeInterval(-86_400), [item("b", gb)])])
        await state.putBack.readPast()
        state.putBack.openedPast()
        await engine.holdPast()
        let look = Task { await state.putBack.look(at: nil) }
        try await EmptyTrashStepTests.until { await engine.pastHeld }
        await state.putBack.putBack(["b"], of: "p2")?.value
        await engine.releasePast()
        _ = await look.value
        try check(state.putBack.kept["p2"]?["b"] == .noPermission(detail: "x"), "what macOS said stays: \(state.putBack.kept)")
        _ = await state.putBack.look(at: nil)
        try check(state.putBack.kept["p2"]?["b"] == .noPermission(detail: "x"), "and through the look that follows the press")
    }

    private static func aListOpenedDuringAPressLooksOnceItEnds() async throws {
        let (state, _, cleanup) = try await cleaned([item("a", gb)])
        defer { cleanup() }
        _ = await state.putBack.look(at: "b1")
        let looks = state.putBack.looks
        let press = state.putBack.putBack(["a"], of: "b1")
        _ = await state.putBack.look(at: "b1")
        await press?.value
        try check(state.putBack.looks == looks + 1, "a look the press dropped comes after it")
    }

    private static func past(_ id: String, at: Date, _ items: [FfiPutBackItem]) -> FfiPutBackRun {
        FfiPutBackRun(runId: id, at: UInt64(at.timeIntervalSince1970), items: items)
    }

    private static func pastCleansAreListedRunByRun() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let runs = [past("new", at: now, [item("a", gb), item("b", 2 * gb), item("c", 5 * gb, .gone)]),
                    past("old", at: now.addingTimeInterval(-6 * 86_400), [item("a", 3 * gb)])]
        let sheet = BoardPutBack.make(past: runs, kept: ["old": ["a": .originalExists]], hidden: ["new": ["c"]], now: now, home: "/u", calendar: calendar)
        try check(sheet.sections.map(\.id) == ["new", "old"] && sheet.sections[0].title?.hasPrefix("Today, ") == true
                  && sheet.sections[1].title?.hasPrefix("Today") == false, "newest first, each with its day: \(sheet.sections.map(\.title))")
        try check(sheet.sections[0].rows.map(\.id) == ["b", "a"] && sheet.sections[0].all == ["b", "a"] && sheet.sections[1].all.isEmpty,
                  "its own items and its own Put All Back: \(sheet.sections)")
        try check(sheet.all.isEmpty && sheet.deleted == nil && sheet.subtitle == "3 items · \(CleanCopy.bytes(6 * gb))", "one sum over them: \(sheet.subtitle)")
        guard case .kept = sheet.sections[1].rows[0].standing, sheet.sections[0].rows[1].standing == .inTrash else {
            throw CheckFailure(message: "a refusal belongs to its run, though both have an item a: \(sheet.sections)")
        }
        try check(PastCleans.make(runs)?.detail == sheet.subtitle, "the Review sheet's line says the same")
        try check(PastCleans.make([past("x", at: now, [item("a", gb, .gone), item("b", gb, .putBack)])]) == nil, "nothing left, no line")
    }

    private static func pastCleansGoBackFromTheReviewSheet() async throws {
        let (state, engine, cleanup) = await EmptyTrashStepTests.make()
        defer { cleanup() }
        let now = Date()
        await engine.keepPast([past("p1", at: now, [item("a", gb), item("b", 2 * gb)]), past("p2", at: now.addingTimeInterval(-86_400), [item("a", 3 * gb)])])
        try check(state.pastCleans == nil, "nothing before core is asked")
        await state.readPastCleans()
        try check(state.pastCleans?.detail == "3 items · \(CleanCopy.bytes(6 * gb))", "\(String(describing: state.pastCleans))")
        state.openReviewSheet()
        state.openPastPutBack()
        try check(state.boardSheet == .putBack(run: nil) && state.boardTrail.map(\.kind) == [.review], "in the Review sheet's place, with Back")
        await state.putBack.putBack(["a"], of: "p2")?.value
        let sheet = state.boardPastPutBack(now: now)
        try check(sheet.sections.map(\.id) == ["p1", "p2"] && sheet.sections[1].rows.map(\.standing) == [.putBack], "the row stays, and only that run's: \(sheet)")
        try check(sheet.sections[0].rows.allSatisfy { $0.standing == .inTrash }, "the other run's item a is as it was")
        try check(state.pastCleans?.detail == "2 items · \(CleanCopy.bytes(3 * gb))", "the line follows")
        await state.readPastCleans()
        state.openPastPutBack()
        try check(state.boardPastPutBack(now: now).sections.map(\.id) == ["p1"], "opened again, what went back is no longer listed")
        let copy = ConfirmationCopy(title: "Empty the Trash?", message: "Gone.", confirmLabel: "Empty Trash", isDestructive: true)
        let offered = await state.putBack.offeredNow()
        try check(BoardPutBack.naming(offered, in: copy).message == "Gone. 2 items from past cleans are in the Trash. TinySift can’t put them back after this."
                  && BoardPutBack.naming(0, in: copy).message == copy.message, "Empty Trash says what it ends")
        var boxed = copy
        boxed.trashFolder = "/Users/me/.Trash"
        boxed.sections = [ConfirmationCopy.Section(title: "There before this clean", amount: "1 GB", count: 1, bytes: gb)]
        let named = BoardPutBack.naming(1, in: boxed)
        try check(named.sections == boxed.sections && named.trashFolder == boxed.trashFolder && named.message.contains("1 item from a past clean is"),
                  "and keeps the dialog's names and its way to the Trash: \(named)")
        await state.putBack.followSwitch()
        let keeps = await engine.keepsPutBack
        SmartCleanPutBackSwitch.override = false
        defer { SmartCleanPutBackSwitch.override = true }
        let off = await state.putBack.offeredNow()
        await state.putBack.followSwitch()
        let stopped = await engine.keepsPutBack
        try check(keeps && !stopped && state.pastCleans == nil && off == 0, "and nothing with the switch off, on disk either")
    }

    /// Smart Clean had dropped an item another tool took: refused, it stays out; back in its place, it is listed again.
    private static func whatGoesBackIsListedAgain() async throws {
        let (state, engine, cleanup) = await EmptyTrashStepTests.make()
        defer { cleanup() }
        guard let listed = state.clean.categories.flatMap(\.candidates).first else { throw CheckFailure(message: "an item to drop") }
        let run = list([FfiPutBackItem(itemId: "a", categoryId: "x", path: listed.path, sizeBytes: gb, state: .inTrash)])
        state.clean.removedElsewhere(paths: [listed.path])
        let gone = state.clean.removedElsewhereIDs
        await engine.leaveInTrash(run, outcomes: ["a": .noPermission(detail: "x")])
        await state.putBack.putBack(["a"], of: "b1")?.value
        try check(gone.contains(listed.id) && state.clean.removedElsewhereIDs == gone, "still in the Trash: \(gone)")
        await engine.leaveInTrash(run)
        await state.putBack.putBack(["a"], of: "b1")?.value
        try check(state.clean.removedElsewhereIDs.isEmpty, "it is back: \(state.clean.removedElsewhereIDs)")
    }

    private static func aRefusedPressMovesNothingAndSaysSo() async throws {
        let (state, _, cleanup) = try await cleaned([item("a", gb)], error: .Busy)
        defer { cleanup() }
        await state.putBack.read("b1")
        await state.putBack.putBack(["a"], of: "b1")?.value
        try check(state.actions.notice?.text.contains("Nothing was put back") == true, "said in a toast: \(String(describing: state.actions.notice))")
        try check(state.boardPutBack("b1")?.rows.map(\.standing) == [.inTrash] && !state.putBack.isWorking, "the row is as it was")
    }

    private static func aListReadBeforeAPressIsNotKept() async throws {
        let (state, engine, cleanup) = try await cleaned([item("a", gb)])
        defer { cleanup() }
        await state.putBack.read("b1")
        let press = state.putBack.putBack(["a"], of: "b1")
        await state.putBack.read("b1")
        await press?.value
        await engine.leaveInTrash(nil)
        try check(state.boardPutBack("b1")?.rows.map(\.standing) == [.putBack], "the press's own answer stands")
        let known = await state.putBack.read("b1")
        try check(!known && state.boardPutBack("b1") == nil, "a run core does not know has no list")
    }

    /// The list of past cleans was read before Finder took the item out, and answers after the row was read again.
    private static func anOlderReadNeverWins() async throws {
        let (state, engine, cleanup) = await EmptyTrashStepTests.make()
        defer { cleanup() }
        let now = Date()
        await engine.keepPast([past("p1", at: now, [item("a", gb)])])
        await engine.holdPast()
        let older = Task { await state.putBack.readPast() }
        try await EmptyTrashStepTests.until { await engine.pastHeld }
        await engine.keepPast([past("p1", at: now, [item("a", gb, .gone)])])
        await state.putBack.read("p1")
        await engine.releasePast()
        await older.value
        try check(state.putBack.runs["p1"]?.items.map(\.state) == [.gone], "what was read last stands: \(String(describing: state.putBack.runs["p1"]))")
    }

    /// AC1: a release shows what it did before.
    private static func withTheSwitchOffNothingIsOffered() async throws {
        let (state, _, cleanup) = try await cleaned([item("a", gb, .putBack), item("b", gb)])
        defer { cleanup() }
        await state.readPutBack()
        SmartCleanPutBackSwitch.override = false
        defer { SmartCleanPutBackSwitch.override = true }
        let off = try result(state)
        try check(!off.offersPutBack && off.putBackLine == nil && off.trashStep == BoardResult.stepText(CleanCopy.bytes(2 * gb)), "as before: \(off)")
        state.openPutBack()
        try check(state.boardSheet == .result, "and no way in")
        SmartCleanPutBackSwitch.override = true
        state.openPutBack()
        try check(state.boardSheet == .putBack(run: "b1"), "open while it is on")
        SmartCleanPutBackSwitch.override = false
        state.devFlagsChanged()
        try check(state.boardSheet?.kind != .putBack, "switched off, its sheet goes too")
    }
}
