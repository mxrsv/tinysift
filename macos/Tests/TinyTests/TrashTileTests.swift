import Foundation
import TinyEngine

/// The board's Trash tile and a clean's flight to it (spec 2026-12-13-widget-board, D273 to D279). Engines are fakes: no Trash is read or
/// emptied.
@MainActor enum TrashTileTests {
    static func run() async throws {
        try theTileSaysWhatTheTrashHolds()
        try anUnreadTrashIsNeverEmpty()
        try smartCleanLeadsItsStrip()
        try theDiskLeadsBesideTheTrash()
        try aMoveIsNeverCalledFreed()
        try await aReadAfterAReadSeesTheChange()
        try await thePressAsksThenEmpties()
        try await aCancelledPressLeavesTheTile()
        try await anOpenedSheetDropsThePress()
        try await aRefusedPressSaysWhy()
        try onlyALargeRemovalFlies()
        try theDotsAreFixedAndLand()
        try await theFlightLeavesTheCleanedTile()
        try await theResultWaitsForTheFlight()
        try await theDiskFigureWaitsForTheLanding()
        try await anEmptiedTrashOpensNoSheet()
        try await aSheetOpenedMidEmptyStillHearsTheResult()
        try await aHiddenTileHasNoFlight()
        try await aPressDuringTheFlightIsKept()
        try await whatWasEmptiedElsewhereStaysGone()
        try await underASheetNothingFlies()
        try await theOpenSheetStepsAside()
        try await aSheetInUseStays()
        try await theResultReplacesTheRunningSheet()
        try await aRunUnderTheDiskSheetBringsItBack()
        try await theSheetStepsAsideOnTheReturn()
        try await anotherSheetEndsTheWait()
        try await reduceMotionShowsNeither()
        try await aCleanEndedElsewhereFliesOnTheReturn()
        try await theWaitingFlightOutlivesAnotherWrite()
        try await aCleanEndedBehindSettingsFliesOnTheBoard()
        try aSizeCountsUpInItsOwnDigits()
        print("PASS: 32 Trash tile checks (the Disk figure waits for the landing, its states, never 0 KB, Smart Clean beside it, the Disk's room, moved is not freed, a read after a "
              + "read, the press asks and empties, Cancel, a sheet drops it, a refusal, the flight's threshold, its dots, its tile, the "
              + "Result sheet waits, none after an Empty Trash that worked, a toast under a sheet, a hidden tile, a press during a flight, a Trash emptied in Finder, a glow after a sheet, a sheet that steps aside, one in use, the result in place of the running sheet, the disk sheet back before its result, one on the return, another sheet meanwhile, Reduce Motion, a flight kept for the return, one another write leaves alone, one behind Settings, and counting up)")
    }

    private static let gb: UInt64 = 1_000_000_000

    // MARK: The tile

    private static func theTileSaysWhatTheTrashHolds() throws {
        let full = BoardTrash.tile(.holds(bytes: 23 * gb / 10, items: 6, mark: .exact))
        try check(full.figure == BoardFigure.written(23 * gb / 10, mark: .exact, width: .one) && full.caption == BoardTrash.clickToEmpty,
                  "the size over what a click does: \(String(describing: full.figure))")
        try check(full.target == .emptyTrash && full.width == .one, "its click empties, after asking")
        let weightless = BoardTrash.tile(.holds(bytes: 0, items: 1, mark: .exact))
        try check(weightless.figure == "1" && weightless.caption == "item" && weightless.target == .emptyTrash, "items of no size are counted")
        for press in [TrashTileState.Press.asking, .emptying] {
            let busy = BoardTrash.tile(.holds(bytes: gb, items: 6, mark: .exact), press: press)
            try check(busy.target == nil && busy.caption == (press == .asking ? BoardTrash.reading : BoardTrash.emptying), "a pressed tile takes no second press")
        }
    }

    /// An unread or refused Trash never reads as an empty one, and an empty one draws no figure (`0 KB`).
    private static func anUnreadTrashIsNeverEmpty() throws {
        let reading = BoardTrash.tile(.reading), empty = BoardTrash.tile(.holds(bytes: 0, items: 0, mark: .exact))
        let refused = BoardTrash.tile(.needsAccess), unread = BoardTrash.tile(.unreadable)
        try check(reading.figure == nil && reading.caption == BoardTrash.reading && reading.target == nil, "before the first reading: \(reading)")
        try check(empty.figure == nil && empty.caption == BoardTrash.empty && empty.target == nil, "an empty Trash has nothing to click: \(empty)")
        try check(refused.figure == nil && refused.caption == BoardTrash.needsAccess && refused.target == .trashAccess, "a refused one opens the guide")
        try check(unread.state == .unavailable && unread.target == nil, "one that could not be read says so")
        try check(TrashTileState.phase(.holds(bytes: 0, items: 0, isUpperBound: false, incomplete: true)) == .unreadable, "nothing seen in part is not empty")
        try check(TrashTileState.phase(.holds(bytes: 5, items: 1, isUpperBound: false, incomplete: true)) == .holds(bytes: 5, items: 1, mark: .atLeast),
                  "a part that could not be read makes the size a floor")
    }

    private static func smartCleanLeadsItsStrip() throws {
        // Smart Clean leads CLEAN, under the Trash's row (D295), and stays there.
        let smart = tile(BoardClean.smartCleanID), projects = tile(AppState.Screen.projects.rawValue)
        let strip = BoardClean.strip(smart: smart, tools: [projects])
        try check(strip.map(\.id) == [smart.id, projects.id], "Smart Clean first: \(strip.map(\.id))")
        let shown = BoardArrangement().arranged(strip, in: .clean).shown
        try check(shown.map(\.id) == [smart.id, projects.id], "and the saved layout keeps it there: \(shown.map(\.id))")
        try check(BoardDragMath.frames(ofMovable: shown).first?.minX == smart.width.points + BoardLayout.gap, "a drag's line counts from the first tile that can move")
        try check(BoardClean.strip(smart: smart, tools: []).map(\.id) == ["smart-clean"], "alone without the tools")
    }

    private static func theDiskLeadsBesideTheTrash() throws {
        let capacity = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 500 * gb, availableBytes: 100 * gb)
        let system = BoardSystem(usage: nil, capacity: capacity, sampling: false, awaitsDisk: false, trash: BoardTrash.tile(.reading))
        try check(system.storage.map(\.id) == ["disk", BoardTrash.id] && system.storage.map(\.width) == BoardLayout.storageTiles,
                  "the Disk then the Trash, in the layout's widths: \(system.storage.map(\.width))")
        guard case .dots = system.disk.graphic, system.disk.lead else { throw CheckFailure(message: "the Disk leads the board, with its large dots (D258, D295)") }
        try check(BoardLayout.rowWidth([BoardLayout.storageTiles, BoardLayout.appTiles]) == 810, "beside APPS it fills the row")
        let plain = BoardSystem(usage: nil, capacity: capacity, sampling: false, awaitsDisk: false)
        try check(plain.storage.map(\.id) == ["disk"] && plain.disk == system.disk, "with no Trash tile the Disk is the same")
    }

    /// D276: a Clean that only moved things says so in gray; one that did both says what still takes space.
    private static func aMoveIsNeverCalledFreed() throws {
        func smart(_ freed: BoardFreed) -> BoardTileContent {
            BoardClean(phase: .results, cards: [], lastScan: nil, pills: [:], cleanable: true, freed: freed, now: Date()).smart
        }
        let moved = smart(BoardFreed(bytes: 0, mark: .exact, moved: 2 * gb))
        try check(moved.figure == "\(CleanFigure.amount(2 * gb, mark: .exact)) moved" && moved.caption == "to the Trash", "\(moved)")
        try check(moved.valueTone != .cleanable && moved.emphasis == .done, "never in the green of what was freed")
        let both = smart(BoardFreed(bytes: 5 * gb, mark: .exact, moved: 2 * gb))
        try check(both.figure == "\(CleanFigure.amount(5 * gb, mark: .exact)) \(BoardResult.freedWord)"
                  && both.caption == "\(CleanFigure.amount(2 * gb, mark: .exact)) in the Trash", "freed leads, the Trash under it: \(both)")
    }

    private static func aReadAfterAReadSeesTheChange() async throws {
        let engine = FakeStorageEngine()
        let trash = TrashTileState(engine: engine)
        try check(trash.phase == .reading && !trash.isEmpty, "not read yet is not empty")
        await engine.use(trash: holds(gb, 2))
        await trash.read().value
        try check(trash.phase == .holds(bytes: gb, items: 2, mark: .exact), "\(trash.phase)")
        await engine.holdTrash()
        let first = trash.read()
        try await EmptyTrashStepTests.until { await engine.holdsTrash }
        await engine.use(trash: holds(0, 0))
        trash.read()
        await engine.releaseTrash()
        await first.value
        try check(trash.isEmpty, "a press during a walk reads once more after it: \(trash.phase)")
        let reads = await engine.trashReads
        try check(reads == 3, "and no more than that: \(reads)")
    }

    // MARK: The press

    private static func thePressAsksThenEmpties() async throws {
        let (state, engine, storage, cleanup) = try await make(holding: holds(300, 2))
        defer { cleanup() }
        await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .movedToTrash, .movedToTrash, moved: 200))
        pressClean(state)
        try await EmptyTrashStepTests.until { state.boardSheet == .result }
        state.boardSheet = nil
        try check(state.boardClean(now: Date()).smart.caption == BoardClean.toTheTrash, "Smart Clean says it moved them")
        await engine.useCategories(EmptyTrashStepTests.caches + [EmptyTrashStepTests.trash([EmptyTrashStepTests.entry("mine.mov", 300, 1)], size: 300)])
        await engine.answerRemoval(with: EmptyTrashStepTests.report("tr-1", "trash", .trashEmptied, .removed, freed: 300))
        var asked: [ConfirmationCopy] = []
        let ran = await engine.executed.count
        state.boardEmptyTrashTile(present: { _, copy, _, decide in
            asked.append(copy)
            decide(true)
        })
        state.boardEmptyTrashTile(present: { _, copy, _, _ in asked.append(copy) })
        try check(state.trash.press == .asking, "the tile says it is being read")
        await storage.use(trash: holds(0, 0))
        try await EmptyTrashStepTests.until { state.trash.press == .none && state.actions.notice != nil && state.trash.isEmpty }
        let runs = await engine.executed.count
        try check(asked.count == 1 && asked[0].sections.flatMap(\.shown).map(\.name) == ["mine.mov"] && asked[0].isDestructive && runs == ran + 1,
                  "one red confirmation that names what goes, one run: \(asked.map(\.sections))")
        try check(state.actions.notice?.tone == .success && state.actions.notice?.text.contains(CleanCopy.bytes(300)) == true,
                  "what it freed is said: \(String(describing: state.actions.notice?.text))")
        try check(state.boardSheet == nil, "no sheet opens for it")
        let smart = state.boardClean(now: Date()).smart
        try check(smart.figure == "\(CleanFigure.amount(200, mark: .exact)) \(BoardResult.freedWord)" && smart.caption?.contains("Trash") == false,
                  "what the Clean had moved is freed now, not what was there before: \(String(describing: smart.figure)) \(String(describing: smart.caption))")
        await storage.use(trash: holds(300, 1))
        await state.trash.read().value
        state.boardEmptyTrashTile(present: { _, copy, _, decide in
            asked.append(copy)
            decide(false)
        })
        try await EmptyTrashStepTests.until { asked.count == 2 && state.trash.press == .none }
        try check(state.boardClean(now: Date()).smart.figure == smart.figure, "a second press, cancelled, leaves it")
    }

    private static func aCancelledPressLeavesTheTile() async throws {
        let (state, engine, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        await engine.useCategories(EmptyTrashStepTests.caches + [EmptyTrashStepTests.trash([EmptyTrashStepTests.entry("a.mov", 300, 1)], size: 300)])
        var asked = 0
        state.boardEmptyTrashTile(present: { _, _, _, decide in
            asked += 1
            decide(false)
        })
        try await EmptyTrashStepTests.until { asked == 1 && state.trash.press == .none }
        let executed = await engine.executed
        try check(executed.isEmpty && state.trash.phase == .holds(bytes: 300, items: 1, mark: .exact), "Cancel runs nothing and the tile stays")
    }

    /// The person moved on before the confirmation came up: no red dialog appears over the sheet they opened.
    private static func anOpenedSheetDropsThePress() async throws {
        let (state, engine, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        await engine.useCategories(EmptyTrashStepTests.caches + [EmptyTrashStepTests.trash([EmptyTrashStepTests.entry("a.mov", 300, 1)], size: 300)])
        var asked = 0
        state.boardEmptyTrashTile(present: { _, _, _, decide in
            asked += 1
            decide(true)
        })
        state.openDiskSheet()
        try await EmptyTrashStepTests.until { state.trash.press == .none && state.clean.phase == .ready }
        try await Task.sleep(nanoseconds: 50_000_000)
        let executed = await engine.executed
        try check(asked == 0 && executed.isEmpty && state.boardSheet == .disk, "nothing asks and nothing runs")
    }

    private static func aRefusedPressSaysWhy() async throws {
        let (state, engine, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        await engine.useCategories(EmptyTrashStepTests.caches + [EmptyTrashStepTests.trash([EmptyTrashStepTests.entry("a.mov", 300, 1)], size: 300)])
        var refused = EmptyTrashStepTests.report("tr-1", "trash", .notAttempted, .notRemoved)
        refused.stopped = .automationDenied
        await engine.answerRemoval(with: refused)
        state.boardEmptyTrashTile(present: { _, _, _, decide in decide(true) })
        try await EmptyTrashStepTests.until { state.actions.notice != nil && state.trash.press == .none }
        try check(state.actions.notice?.tone == .warning && state.actions.notice?.text == PermissionCopy.trashNotEmptied,
                  "Finder said no: \(String(describing: state.actions.notice?.text))")
        try check(state.boardFlight == nil && !state.trash.isEmpty, "nothing flies and the tile keeps its size")
    }

    // MARK: The flight

    private static func onlyALargeRemovalFlies() throws {
        func make(_ tile: String, freed: UInt64 = 0, moved: UInt64 = 0) -> BoardFlight? {
            BoardFlight.make(BoardRemoval(tile: tile, freed: freed, moved: moved), at: Date())
        }
        let least = BoardFlight.least
        try check(make("smart-clean", freed: least - 1, moved: least - 1) == nil, "a small one only changes the figures")
        try check(make("smart-clean", freed: least)?.streams.map(\.to) == ["disk"], "what was deleted flies to the Disk")
        try check(make("projects", moved: least)?.streams.map(\.to) == [BoardTrash.id], "what was moved flies to the Trash")
        let both = make("smart-clean", freed: least, moved: least)
        try check(both?.reaches == ["disk", BoardTrash.id] && both?.streams.allSatisfy { $0.from == "smart-clean" } == true, "both from the cleaned tile")
        try check(make(BoardTrash.id, freed: least, moved: least)?.reaches == ["disk"], "an emptied Trash flies to the Disk alone")
    }

    private static func theDotsAreFixedAndLand() throws {
        guard let stream = BoardFlight.make(BoardRemoval(tile: "smart-clean", freed: BoardFlight.least), at: Date())?.streams.first
        else { throw CheckFailure(message: "a flight") }
        try check(BoardFlight.dots(of: stream, at: 0).isEmpty && BoardFlight.dots(of: stream, at: BoardFlight.lasts).isEmpty, "none before or after")
        let half = BoardFlight.dots(of: stream, at: 0.75), again = BoardFlight.dots(of: stream, at: 0.75)
        try check(!half.isEmpty && half.map(\.along) == again.map(\.along) && half.map(\.radius) == again.map(\.radius), "the same picture each time")
        try check(half.allSatisfy { (0...1).contains($0.along) && (0...1).contains($0.opacity) && (0...1).contains($0.to.x) }, "inside its two tiles")
        try check(BoardFlight.lasts < BoardFlight.holds, "the last dot lands before the Result sheet may open")
    }

    private static func theFlightLeavesTheCleanedTile() async throws {
        let (state, _, storage, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        for tile in ["smart-clean", "Projects", "Large Files", "applications"] {
            state.boardRemoved(BoardRemoval(tile: tile, moved: gb))
            try check(state.boardFlight?.streams.map(\.from) == [tile], "from \(tile)")
        }
        let reads = await storage.capacityReads
        state.trackedWriteEnded()
        await state.boardFlightTask?.value
        try check(state.boardFlight == nil && state.boardGlow?.tiles == [BoardTrash.id], "it plays once, then the Trash lights up")
        try await EmptyTrashStepTests.until { await storage.capacityReads > reads }
    }

    /// D283: emptied from the Result sheet, the dots fly, a toast says what was freed and no sheet comes back; a refusal still opens it.
    private static func anEmptiedTrashOpensNoSheet() async throws {
        let (state, engine, _, cleanup) = try await make(holding: holds(gb, 1))
        defer { cleanup() }
        await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .movedToTrash, .movedToTrash, moved: 200))
        pressClean(state)
        try await EmptyTrashStepTests.until { state.boardSheet == .result }
        await engine.useCategories(EmptyTrashStepTests.caches + [EmptyTrashStepTests.trash([EmptyTrashStepTests.entry("a.mov", gb, 1)], size: gb)])
        let refusal = FfiRemovalResult(candidateId: "tr-1", categoryId: "trash", path: "/u/.Trash", sizeBytes: gb,
                                       outcome: .failed(reason: .automationDenied, detail: "denied", sourceStillPresent: true),
                                       extent: .notRemoved, bytesFreed: 0, bytesLeft: gb, cause: .automationDenied)
        var refused = EmptyTrashStepTests.report("tr-1", "trash", .trashEmptied, .removed)
        refused.results = [refusal]
        await engine.answerRemoval(with: refused)
        state.boardEmptyTrash(present: { _, _, _, decide in decide(true) })
        try await EmptyTrashStepTests.until { state.boardSheet == .result && state.boardResult(now: Date())?.title == BoardResult.notEmptiedTitle }
        state.boardFlightTimes = BoardFlightTimes(lands: .milliseconds(100), rest: .milliseconds(300))
        await engine.answerRemoval(with: EmptyTrashStepTests.report("tr-1", "trash", .trashEmptied, .removed, freed: gb))
        state.boardEmptyTrash(present: { _, _, _, decide in decide(true) })
        try await EmptyTrashStepTests.until { state.boardFlight != nil && state.boardCleanRun == nil }
        try check(state.boardFlight?.streams.map(\.from) == [BoardTrash.id] && state.boardFlight?.reaches == ["disk"], "from the Trash to the Disk")
        try check(state.actions.notice?.text.contains(BoardResult.freedWord) == true, "one toast: \(String(describing: state.actions.notice?.text))")
        await state.boardFlightTask?.value
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(state.boardSheet == nil, "and the board stays in view: \(String(describing: state.boardSheet))")
    }

    private static func theResultWaitsForTheFlight() async throws {
        let (state, engine, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        state.boardFlightTimes = BoardFlightTimes(lands: .milliseconds(100), rest: .milliseconds(600))
        await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .deleted, .removed, freed: gb))
        pressClean(state)
        try await EmptyTrashStepTests.until { state.boardFlight != nil && state.boardCleanRun == nil }
        try check(state.boardSheet == nil && state.boardFlight?.streams.map(\.from) == [BoardClean.smartCleanID], "the board stays in view as it flies")
        try await EmptyTrashStepTests.until { state.boardSheet == .result }
        try check(state.boardFlight == nil, "then the Result sheet opens")
        let (other, otherEngine, _, otherCleanup) = try await make(holding: holds(300, 1))
        defer { otherCleanup() }
        other.boardFlightTimes = BoardFlightTimes(lands: .milliseconds(100), rest: .milliseconds(600))
        await otherEngine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .deleted, .removed, freed: gb))
        pressClean(other)
        try await EmptyTrashStepTests.until { other.boardFlight != nil && other.boardCleanRun == nil }
        other.openReviewSheet()
        await other.boardFlightTask?.value
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(other.boardSheet?.kind == .review, "unless the person opened a sheet meanwhile: \(String(describing: other.boardSheet))")
    }

    /// The Disk tile keeps its figure through a clean and drops once, as the dots land (D277), however often the watch reads.
    private static func theDiskFigureWaitsForTheLanding() async throws {
        @Sendable func disk(free: UInt64) -> FfiDiskCapacity { FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: free) }
        let (state, engine, storage, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        await storage.use(capacity: disk(free: 100))
        await state.storage.refreshCapacity().value
        state.boardFlightTimes = BoardFlightTimes(lands: .milliseconds(200), rest: .milliseconds(100))
        await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .deleted, .removed, freed: gb))
        await engine.holdRemoval()
        pressClean(state)
        try await EmptyTrashStepTests.until { state.clean.phase == .executing }
        for _ in 0..<400 where await !engine.removalHeld { try await Task.sleep(for: .milliseconds(5)) }
        await storage.use(capacity: disk(free: 300))
        let watch = Task { await state.storage.watchCapacity(every: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(40))
        try check(state.storage.diskCapacity?.availableBytes == 100, "the figure stands while the clean deletes")
        await engine.releaseRemoval()
        try await EmptyTrashStepTests.until { state.boardFlight != nil }
        try check(state.storage.diskCapacity?.availableBytes == 100, "and while the dots fly")
        try await EmptyTrashStepTests.until { state.storage.diskCapacity?.availableBytes == 300 }
        try check(state.boardGlow != nil, "it drops as they land")
        watch.cancel()
        await watch.value
    }

    /// The tile pressed while the dots fly, its confirmation still being built as they land: the Result sheet stays away from it.
    private static func aPressDuringTheFlightIsKept() async throws {
        let (state, engine, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        state.boardFlightTimes = BoardFlightTimes(lands: .milliseconds(100), rest: .milliseconds(900))
        await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .deleted, .removed, freed: gb))
        pressClean(state)
        try await EmptyTrashStepTests.until { state.boardFlight != nil && state.boardCleanRun == nil }
        await engine.useCategories(EmptyTrashStepTests.caches + [EmptyTrashStepTests.trash([EmptyTrashStepTests.entry("a.mov", 300, 1)], size: 300)])
        await engine.holdPreviews()
        var asked = 0
        state.boardEmptyTrashTile(present: { _, _, _, decide in
            asked += 1
            decide(false)
        })
        try await EmptyTrashStepTests.until { await engine.heldPreviewCount == 1 }
        await state.boardFlightTask?.value
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(state.boardSheet == nil && asked == 0, "no sheet opens over the press")
        await engine.releasePreviews()
        try await EmptyTrashStepTests.until { asked == 1 }
    }

    /// Emptied in Finder, then filled by something else: what Smart Clean moved is not in it again.
    private static func whatWasEmptiedElsewhereStaysGone() async throws {
        let (state, engine, storage, cleanup) = try await make(holding: holds(200, 1))
        defer { cleanup() }
        await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .movedToTrash, .movedToTrash, moved: 200))
        pressClean(state)
        try await EmptyTrashStepTests.until { state.boardSheet == .result }
        try check(state.boardFreed?.moved == 200, "moved")
        for reading in [holds(0, 0), holds(gb, 3)] {
            await storage.use(trash: reading)
            await state.trash.read().value
            try check(state.boardFreed == nil, "gone, whatever the Trash holds now")
        }
    }

    /// The Startup disk sheet draws no freed line, so the toast says it there too.
    private static func aSheetOpenedMidEmptyStillHearsTheResult() async throws {
        let (state, _, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        state.openDiskSheet()
        state.sayTrashFreed(EmptyTrashStepTests.report("tr-1", "trash", .trashEmptied, .removed, freed: 300), place: nil)
        try check(state.actions.notice?.tone == .success && state.emptiedTrash == nil, "said once, in a toast")
    }

    private static func aHiddenTileHasNoFlight() async throws {
        let (state, _, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        state.boardEditor.begin()
        state.boardEditor.change { $0.hide(keys: [BoardTrash.id]) }
        state.boardEditor.done()
        state.boardRemoved(BoardRemoval(tile: "smart-clean", moved: gb))
        try check(state.boardFlight == nil, "nothing flies to a hidden Trash, so the Result sheet does not wait")
        state.boardRemoved(BoardRemoval(tile: "smart-clean", freed: gb, moved: gb))
        try check(state.boardFlight?.reaches == ["disk"], "the Disk's part still flies")
    }

    private static func underASheetNothingFlies() async throws {
        let (state, _, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        SheetStepsAsideSwitch.override = false
        defer { SheetStepsAsideSwitch.override = nil }
        state.openDiskSheet()
        state.boardRemoved(BoardRemoval(tile: "projects", freed: gb, moved: gb))
        try check(state.boardFlight == nil && state.boardGlow == nil, "the sheet covers the tiles")
        state.boardSheet = nil
        try await EmptyTrashStepTests.until { state.boardGlow != nil }
        try check(state.boardFlight == nil && state.boardGlow?.tiles == ["disk", BoardTrash.id], "closing it lights up what was filled")
        let first = state.boardGlow?.id
        state.openDiskSheet()
        state.boardSheet = nil
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(state.boardGlow?.id == first, "once")
    }

    /// D322: the sheet goes out of sight without closing, the dots leave once it has, and it is back when they have landed.
    private static func theOpenSheetStepsAside() async throws {
        let (state, _, _, cleanup) = try await makeStepping()
        defer { cleanup() }
        state.openDiskSheet()
        state.boardFollow(.largeFiles)
        let ended = Date()
        state.boardRemoved(BoardRemoval(tile: "Large Files", moved: gb))
        try check(state.boardSheetAside && state.boardSheet == .largeFiles && state.boardTrail == [.disk], "out of sight, not closed")
        try check(state.boardFlight.map { $0.startedAt.timeIntervalSince(ended) >= 0.05 } == true, "the dots leave after the sheet")
        let first = state.boardFlight?.id
        state.boardRemoved(BoardRemoval(tile: "Large Files", moved: gb))
        try check(state.boardSheetAside && state.boardFlight?.id != first, "a second clean flies in its place")
        await state.boardFlightTask?.value
        try check(!state.boardSheetAside && state.boardSheet == .largeFiles && state.boardTrail == [.disk], "back where it was")
        let glow = state.boardGlow?.id
        state.boardSheet = nil
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(glow != nil && state.boardGlow?.id == glow, "and its tiles do not light up again")
    }

    private static func aSheetInUseStays() async throws {
        let (state, _, _, cleanup) = try await makeStepping()
        defer { cleanup() }
        func stays(_ why: String, _ removal: BoardRemoval = BoardRemoval(tile: "Projects", freed: gb)) throws {
            state.boardRemoved(removal)
            try check(!state.boardSheetAside && state.boardFlight == nil && state.boardFlightWaits == nil, why)
        }
        state.openDiskSheet()
        try stays("a run that went wrong", BoardRemoval(tile: "Projects", freed: gb, wentWrong: true))
        try stays("too little to fly", BoardRemoval(tile: "Projects", freed: BoardFlight.least - 1))
        state.usesSheet = { true }
        try stays("the person types in it")
        state.usesSheet = { false }
        state.reducesMotion = { true }
        try stays("Reduce Motion")
        state.reducesMotion = { false }
        let ask = state.boardCleanAsk()
        try stays("a confirmation on its way")
        ask.end()
        state.boardRemoved(BoardRemoval(tile: "Projects", freed: gb))
        try check(state.boardSheetAside, "and steps aside with none of them")
    }

    /// The Review sheet opened while Smart Clean runs: it goes, the dots fly, and the Result sheet comes in its place, never both.
    private static func theResultReplacesTheRunningSheet() async throws {
        for away in [false, true] {
            let (state, engine, _, cleanup) = try await makeStepping()
            defer { cleanup() }
            await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .deleted, .removed, freed: gb))
            await engine.holdRemoval()
            pressClean(state)
            try await EmptyTrashStepTests.until { await engine.removalHeld }
            state.openReviewSheet()
            state.isFront = { !away }
            await engine.releaseRemoval()
            if away {
                try await EmptyTrashStepTests.until { state.boardResultWaits != nil }
                try check(state.boardSheet?.kind == .review && !state.boardSheetAside, "nothing moves while the person is away")
                state.isFront = { true }
                state.boardReturned()
            }
            try await EmptyTrashStepTests.until { state.boardFlight != nil && state.boardCleanRun == nil && state.boardResultFollows }
            try check(state.boardSheet?.kind == .review && state.boardSheetAside, "the running sheet stepped aside")
            // The menu bar popover opened meanwhile is no use of the sheet that is out of sight.
            state.usesSheet = { true }
            await state.boardFlightTask?.value
            try check(state.boardSheet == .result || state.boardSheetAside, "it does not come back before the result")
            try await EmptyTrashStepTests.until { state.boardSheet == .result }
            try check(!state.boardSheetAside && !state.boardResultFollows, "the Result sheet is in view")
        }
    }

    /// The disk's sheet comes back and the result waits behind it; a running sheet brought back by a click and in use again stays.
    private static func aRunUnderTheDiskSheetBringsItBack() async throws {
        for disk in [true, false] {
            let (state, engine, _, cleanup) = try await makeStepping()
            defer { cleanup() }
            await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .deleted, .removed, freed: gb))
            await engine.holdRemoval()
            pressClean(state)
            try await EmptyTrashStepTests.until { await engine.removalHeld }
            if disk { state.openDiskSheet() } else { state.openReviewSheet() }
            await engine.releaseRemoval()
            try await EmptyTrashStepTests.until { state.boardSheetAside && state.boardResultFollows }
            if !disk {
                state.boardSheetReturns()
                state.usesSheet = { true }
            }
            try await EmptyTrashStepTests.until { !state.boardResultFollows }
            try check(!state.boardSheetAside && state.boardSheet?.kind == (disk ? .disk : .review), "the sheet the person had is in view")
            guard disk else { continue }
            state.closeDiskSheet()
            try check(state.boardSheet == .result, "and the result opens after the disk's")
        }
    }

    private static func theSheetStepsAsideOnTheReturn() async throws {
        let (state, _, _, cleanup) = try await makeStepping()
        defer { cleanup() }
        state.openLargeFiles()
        state.isFront = { false }
        state.boardRemoved(BoardRemoval(tile: "Large Files", moved: gb))
        try check(!state.boardSheetAside && state.boardFlight == nil && state.boardFlightWaits?.under == .largeFiles, "kept for the return")
        state.isFront = { true }
        state.boardReturned()
        try await EmptyTrashStepTests.until { state.boardFlight != nil }
        try check(state.boardSheetAside && state.boardSheet == .largeFiles, "then it steps aside")
        await state.boardFlightTask?.value
        state.isFront = { false }
        state.boardRemoved(BoardRemoval(tile: "Large Files", moved: gb))
        state.openDiskSheet()
        state.isFront = { true }
        state.boardReturned()
        try await EmptyTrashStepTests.until { state.boardFlightWaits == nil }
        try check(!state.boardSheetAside && state.boardFlight == nil && state.boardSheet == .disk, "a sheet opened since stays")
    }

    private static func anotherSheetEndsTheWait() async throws {
        let (state, _, _, cleanup) = try await makeStepping()
        defer { cleanup() }
        state.openLargeFiles()
        for bringsBack in [{ state.openDiskSheet() }, { state.boardSheetReturns() }, { state.boardSheet = nil }] {
            state.boardRemoved(BoardRemoval(tile: "Large Files", moved: gb))
            try check(state.boardSheetAside, "aside")
            bringsBack()
            try check(!state.boardSheetAside, "what was asked for shows at once")
            await state.boardFlightTask?.value
        }
    }

    private static func reduceMotionShowsNeither() async throws {
        let (state, _, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        state.reducesMotion = { true }
        state.boardRemoved(BoardRemoval(tile: "projects", freed: gb))
        try check(state.boardFlight == nil, "no dots under Reduce Motion")
        state.reducesMotion = { false }
        state.visible = false
        state.boardRemoved(BoardRemoval(tile: "projects", freed: gb))
        try check(state.boardFlight == nil && state.boardFlightWaits != nil, "nor behind a closed window, which keeps it for later")
    }

    /// D294: the clean ends while another app is in front. Its figures change at once; the dots and the Result sheet wait for the return.
    private static func aCleanEndedElsewhereFliesOnTheReturn() async throws {
        let (state, engine, storage, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        state.boardFlightTimes = BoardFlightTimes(settles: .zero, lands: .milliseconds(100), rest: .milliseconds(600))
        state.isFront = { false }
        let reads = await storage.capacityReads
        await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .deleted, .removed, freed: gb))
        pressClean(state)
        try await EmptyTrashStepTests.until { state.boardResultWaits != nil }
        try check(state.boardFlight == nil && state.boardSheet == nil && state.boardFlightWaits != nil, "both wait")
        try await EmptyTrashStepTests.until { await storage.capacityReads > reads }
        state.boardReturned()
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(state.boardFlight == nil && state.boardFlightWaits != nil, "still in the other app")
        state.isFront = { true }
        let back = Date()
        // The app comes to the front and its window on screen: two signals, one flight.
        state.boardReturned()
        state.boardReturned()
        try await EmptyTrashStepTests.until { state.boardFlight != nil }
        try check(state.boardFlight?.streams.map(\.from) == [BoardClean.smartCleanID] && state.boardFlight.map { $0.startedAt >= back } == true,
                  "from its first dot")
        let first = state.boardFlight?.id
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(state.boardFlight?.id == first, "one flight for the two")
        try check(state.boardSheet == nil && state.boardFlightWaits == nil, "the board stays in view as it flies")
        try await EmptyTrashStepTests.until { state.boardSheet == .result }
        try check(state.boardFlight == nil && state.boardResultWaits == nil, "then the Result sheet opens")
    }

    /// A Browsers clean deletes its caches, then writes the ticked history on its own: that second write leaves the first one's flight.
    private static func theWaitingFlightOutlivesAnotherWrite() async throws {
        let (state, _, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        state.isFront = { false }
        state.boardRemoved(BoardRemoval(tile: "Browsers", freed: gb))
        let marker = UUID()
        try check(state.actions.beginTracked(marker, summary: "Delete history"), "the second write starts")
        state.actions.endTracked(marker)
        state.isFront = { true }
        state.boardReturned()
        try await EmptyTrashStepTests.until { state.boardGlow?.tiles == ["disk"] }
    }

    private static func aCleanEndedBehindSettingsFliesOnTheBoard() async throws {
        let (state, engine, _, cleanup) = try await make(holding: holds(300, 1))
        defer { cleanup() }
        state.boardFlightTimes = BoardFlightTimes(settles: .zero, lands: .milliseconds(100), rest: .milliseconds(600))
        await engine.answerRemoval(with: EmptyTrashStepTests.report("uc-1", "user-caches", .deleted, .removed, freed: gb))
        state.showSettings()
        pressClean(state)
        try await EmptyTrashStepTests.until { state.boardResultWaits != nil }
        try check(state.boardFlight == nil && state.boardSheet == nil, "both wait behind Settings")
        state.showBoard()
        try await EmptyTrashStepTests.until { state.boardFlight != nil }
        try await EmptyTrashStepTests.until { state.boardSheet == .result }
        // Asked from outside, a popover takes the place of a result still on its way.
        state.boardSheet = nil
        state.boardResultWaits = UUID()
        state.showBoardPopover(.cpu)
        try check(state.boardResultWaits == nil, "no sheet opens over the popover")
    }

    private static func aSizeCountsUpInItsOwnDigits() throws {
        try check(CountUp.text("7.4 GB freed", share: 0) == "0.0 GB freed", CountUp.text("7.4 GB freed", share: 0))
        try check(CountUp.text("7,4 GB freed", share: 0.5) == "3,7 GB freed", CountUp.text("7,4 GB freed", share: 0.5))
        try check(CountUp.text("Moved 3 items · 12 MB", share: 0.5) == "Moved 3 items · 6 MB", "the size counts, the items do not")
        for text in ["7.4 GB freed", "Cleanup complete", ""] { try check(CountUp.text(text, share: 1) == text, "whole at the end") }
        try check(CountUp.text("Cleanup complete", share: 0.2) == "Cleanup complete", "nothing to count")
    }

    // MARK: Fixtures

    private static func holds(_ bytes: UInt64, _ items: UInt64) -> FfiTrashReading {
        .holds(bytes: bytes, items: items, isUpperBound: false, incomplete: false)
    }

    private static func tile(_ id: String) -> BoardTileContent {
        BoardTileContent(id: id, label: id, glyph: .symbol("trash"), width: .two, state: .neverScanned)
    }

    /// A board on fakes with a scan done and the Trash read, and a flight that takes no time.
    private static func make(holding: FfiTrashReading) async throws -> (AppState, FakeCleanEngine, FakeStorageEngine, () -> Void) {
        let storage = FakeStorageEngine()
        await storage.use(trash: holding)
        let (state, engine, cleanup) = await EmptyTrashStepTests.make(storage: storage)
        state.boardFlightTimes = BoardFlightTimes(settles: .zero, lands: .zero, rest: .zero)
        state.reducesMotion = { false }
        state.screen = .overview
        await state.trash.read().value
        return (state, engine, storage, cleanup)
    }

    /// `make` with the switch on and a flight long enough to look at.
    private static func makeStepping() async throws -> (AppState, FakeCleanEngine, FakeStorageEngine, () -> Void) {
        let (state, engine, storage, cleanup) = try await make(holding: holds(300, 1))
        SheetStepsAsideSwitch.override = true
        state.usesSheet = { false }
        state.boardFlightTimes = BoardFlightTimes(settles: .zero, fades: .milliseconds(50), lands: .milliseconds(50), rest: .milliseconds(400))
        return (state, engine, storage, {
            SheetStepsAsideSwitch.override = nil
            cleanup()
        })
    }

    private static func pressClean(_ state: AppState) {
        state.clean.setTicks(in: Set(state.clean.categories.map(\.id)), to: [])
        state.clean.toggle(card: "user-caches")
        state.openReviewSheet()
        state.boardRequestClean(present: { _, _, _, decide in decide(true) })
    }
}
