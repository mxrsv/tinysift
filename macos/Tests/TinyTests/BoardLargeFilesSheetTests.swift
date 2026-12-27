import Foundation
import TinyEngine

/// The board's Large Files sheet's words (spec 2026-12-13-widget-board, D90 to D94, D104 to D111; `BoardLargeFilesSheet`): the caption
/// holds the scope and the age and no figure, the card holds the figure and the selection's size, the footer holds the selection's count
/// and no size, `selected` replaces `picked`, `All` has no count and a kind with no file has no chip, a pick a filter hides is said, a
/// group lists ten rows before `Show N more`, and a move's result line keeps Undo with no way to dismiss it. A fake engine answers.
@MainActor enum BoardLargeFilesSheetTests {
    private static let megabyte: UInt64 = 1_000_000
    private static let sizes = FfiLargeFilesSizeFilters(floorBytes: 100 * megabyte, choicesBytes: [100 * megabyte, 500 * megabyte, 1_000 * megabyte],
                                                        defaultBytes: 100 * megabyte)

    static func run() async throws {
        try await theCaptionHoldsTheScopeAndTheAgeAndTheCardTheFigure()
        try await theFooterCountsAndTheButtonNamesTheSize()
        try await theChipsFollowTheD105Rules()
        try await aGroupListsTenRowsThenShowMore()
        try await theResultLineKeepsUndoAndOffersNoDismiss()
        try await aSavedScanDatesTheCaptionAfterARelaunch()
        try await aHeldMoveSaysWhy()
        try await aLineWithoutUndoCanBeDismissed()
        try await aSmartCleanThatEmptiedTheTrashEndsUndo()
        print("PASS: 9 board Large Files sheet checks (caption scope and age with no figure, the card's figure and the selection's size, the footer's count with no size and `selected` for `picked`, hidden picks said, All with no count and only kinds that have files, ten rows then Show more, the result line's Undo and Empty Trash with Stop while moving, the saved scan's age in the caption after a relaunch, a move held by a write elsewhere says why, a line without Undo keeps its ×, a Smart Clean that emptied the Trash ends Undo and Empty Trash, at home and in a folder, and keeps the line)")
    }

    private static func row(_ id: String, _ group: LargeFilesGroup, _ megabytes: UInt64, lens: String = "video") -> FfiLargeFile {
        FfiLargeFile(id: id, path: "/Users/alice/Documents/\(id).bin", name: id, group: group.rawValue, reason: "\(group.title) reason",
                     freesBytes: megabytes * megabyte, freesIsExact: true, matchedAppPath: nil, kind: group == .elsewhere ? "Virtual machine" : nil,
                     appName: group == .elsewhere ? "UTM" : nil, lens: lens)
    }

    private static let found: [FfiLargeFile] = [
        row("i1", .installers, 800, lens: "installer"), row("i2", .installers, 200, lens: "installer"),
        row("o1", .onlyCopy, 900), row("o2", .onlyCopy, 300, lens: "audio"), row("x1", .otherLarge, 1_500, lens: "archive"),
        row("e1", .elsewhere, 32_000, lens: "virtual_machine"),
    ]

    private static func make(_ files: [FfiLargeFile] = found) async -> (LargeFilesState, FakeLargeFilesEngine, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-large-\(UUID().uuidString)")
        let engine = FakeLargeFilesEngine()
        await engine.use(files)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited },
                                  marker: InFlightMarker(directory: folder.appendingPathComponent("markers")))
        let state = LargeFilesState(engine: engine, actions: actions, sizes: sizes)
        state.runRecorder.store = CleanRunReportStore(directory: folder.appendingPathComponent("runs"))
        state.runRecorder.readFreeSpace = { 100 }
        state.runRecorder.settleDelay = .milliseconds(1)
        return (state, engine, folder)
    }

    private static func theCaptionHoldsTheScopeAndTheAgeAndTheCardTheFigure() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        var sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: now)
        try check(sheet.caption == "Home folder · not scanned yet", "before a scan: \(sheet.caption)")
        await state.scan()?.value
        sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: now.addingTimeInterval(2 * 86_400 + 60))
        try check(sheet.caption == "Home folder · scanned 2 days ago" && !sheet.caption.contains("GB"), "the caption names scope and age only: \(sheet.caption)")
        let folderSheet = BoardLargeFilesSheet.make(files: state, folder: "~/Movies", now: now)
        try check(folderSheet.caption.hasPrefix("~/Movies · "), "a folder scan names the folder: \(folderSheet.caption)")
        // Groups 1 to 4 at the floor: 800 + 200 + 900 + 300 + 1,500 MB; group 5 frees nothing from here.
        try check(sheet.figure == LargeFilesFigure(bytes: 3_700 * megabyte, isExact: true).measure && sheet.counts == "in 5 files", "the card's figure counts what a move could take: \(sheet.figure) \(sheet.counts)")
        try check(sheet.legend == "Nothing selected" && sheet.share == 0, "nothing selected yet: \(sheet.legend)")
        state.toggle("i1")
        state.toggle("o1")
        sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: now)
        try check(sheet.legend == "\(LargeFilesFigure(bytes: 1_700 * megabyte, isExact: true).text) selected" && abs(sheet.share - 1_700.0 / 3_700.0) < 0.001, "the legend holds the selection's size: \(sheet.legend) \(sheet.share)")
    }

    private static func theFooterCountsAndTheButtonNamesTheSize() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        await state.scan()?.value
        var sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: Date())
        try check(sheet.footerWords == "Nothing selected" && sheet.moveTitle == "Move to Trash…", "nothing selected: \(sheet.footerWords) / \(sheet.moveTitle)")
        state.toggle("i1")
        state.toggle("o1")
        sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: Date())
        try check(sheet.footerWords == "2 of 5 selected" && !sheet.footerWords.contains("GB"), "the footer counts and holds no size: \(sheet.footerWords)")
        try check(sheet.moveTitle == "Move \(LargeFilesFigure(bytes: 1_700 * megabyte, isExact: true).text) to Trash…", "the button names its action and size: \(sheet.moveTitle)")
        for text in [sheet.legend, sheet.footerWords, sheet.moveTitle] { try check(!text.contains("picked"), "no board sheet says picked: \(text)") }
        // A pick the size floor hides (Only copy's 900 MB; installers follow no floor) stays a pick and is said, with Show and Clear.
        state.setSizeFilter(1_000 * megabyte)
        sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: Date())
        try check(sheet.footerWords == "2 selected · 1 hidden by filter" && sheet.hiddenPicks == 1, "hidden picks: \(sheet.footerWords)")
    }

    private static func theChipsFollowTheD105Rules() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        await state.scan()?.value
        let chips = BoardLargeFilesSheet.make(files: state, folder: nil, now: Date()).chips
        try check(chips.first?.title == "All" && chips.first?.count == nil && chips.first?.selected == true, "All has no count")
        try check(chips.map(\.title) == ["All", "Video", "Disk images", "Archives", "Virtual machines", "Audio"], "only kinds with files: \(chips.map(\.title))")
        let machines = chips.first { $0.id == "virtual_machine" }
        try check(machines?.note == LargeFilesLens.listedOnlyNote && machines?.count == 1, "Virtual machines says its rows are listed only")
        try check(chips.first { $0.id == "video" }?.count == 1, "a kind's count is the rows it shows")
        state.showKind(.audio)
        try check(BoardLargeFilesSheet.chips(state).filter(\.selected).map(\.id) == ["audio"], "the picked kind is the selected chip")
    }

    private static func aGroupListsTenRowsThenShowMore() async throws {
        let many = (0..<14).map { row("v\($0)", .onlyCopy, 900 - UInt64($0)) }
        let (state, _, folder) = await make(many)
        defer { try? FileManager.default.removeItem(at: folder) }
        await state.scan()?.value
        let section = try unwrap(state.sections.first, "a group")
        try check(BoardLargeFilesSheet.sectionLimit == 10 && LargeFilesCopy.sectionLimit == 5, "the sheet lists ten, the page keeps five")
        try check(section.shown(expanded: false, limit: BoardLargeFilesSheet.sectionLimit).count == 10
                    && section.hidden(limit: BoardLargeFilesSheet.sectionLimit).count == 4
                    && section.shown(expanded: true, limit: BoardLargeFilesSheet.sectionLimit).count == 14,
                  "ten rows, then the other four, which add up to the group")
    }

    private static func theResultLineKeepsUndoAndOffersNoDismiss() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        await state.scan()?.value
        try check(BoardLargeFilesSheet.Result.of(state, finder: .observed("read")) == nil, "no line before a move")
        state.toggle("i1")
        state.toggle("i2")
        var previewId: String?
        await state.requestMove { _, id in previewId = id }?.value
        let id = try unwrap(previewId, "a preview")
        await state.finishConfirmation(true, previewId: id)?.value
        let result = try unwrap(BoardLargeFilesSheet.Result.of(state, finder: .observed("read")), "the result line")
        try check(result.title.hasPrefix("2 files in the Trash · frees ") && result.title.hasSuffix(" once it is emptied"), "the move's own sentence: \(result.title)")
        try check(result.actions.contains(.undo) && result.actions.contains(.emptyTrash(enabled: true)), "Undo and Empty Trash: \(result.actions)")
        try check(result.detail != LargeFilesToast.undoLine && result.undoHelp == "Undo restores the last move only",
                  "Undo's sentence is its help, not a second line: \(String(describing: result.detail))")
        try check(result.detail?.contains(BoardBrowsersSheet.scanEndsUndo) == true,
                  "while Undo stands the line says Scan Again ends it, as on Browsers: \(String(describing: result.detail))")
        // D104: nothing the sheet draws calls `dismissNotice`, so the line and its Undo stay until the next scan; it is state, not a toast.
        try check(BoardLargeFilesSheet.Result.of(state, finder: .observed("read")) != nil, "closing and reopening keeps it")
        await state.scan()?.value
        try check(BoardLargeFilesSheet.Result.of(state, finder: .observed("read")) == nil, "the next scan ends it")
    }

    /// After a relaunch the tile shows the saved total with its age: the caption dates the same scan, and not a stale or empty one.
    private static func aSavedScanDatesTheCaptionAfterARelaunch() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        let now = Date()
        func saved(_ ago: TimeInterval, bytes: UInt64 = 4_000_000_000) -> CleanLastScan {
            CleanLastScan(bytes: bytes, isLowerBound: false, finishedAt: now.addingTimeInterval(-ago))
        }
        func caption(_ kept: CleanLastScan?, folder name: String? = nil) -> String {
            let fresh = BoardLargeFilesSheet.savedScan(kept, now: now)
            return BoardLargeFilesSheet.make(files: state, folder: name, now: now, saved: fresh).caption
        }
        try check(caption(saved(2 * 86_400)) == "Home folder · scanned 2 days ago", "a saved scan dates the caption: \(caption(saved(2 * 86_400)))")
        try check(caption(saved(9 * 86_400)) == "Home folder · not scanned yet", "a stale one is the tile's gray Scan: \(caption(saved(9 * 86_400)))")
        try check(caption(saved(86_400, bytes: 0)) == "Home folder · not scanned yet", "a saved scan that found nothing shows no figure on the tile")
        try check(caption(nil) == "Home folder · not scanned yet", "no saved scan")
        try check(caption(saved(86_400), folder: "~/Movies") == "~/Movies · not scanned yet", "a folder never takes the home's saved scan")
        await state.scan()?.value
        try check(BoardLargeFilesSheet.make(files: state, folder: nil, now: now, saved: saved(5 * 86_400)).caption == "Home folder · scanned just now",
                  "this session's scan wins over the saved one")
    }

    /// Move to Trash goes grey while another write runs: the footer says why, in the words Scan's tooltip uses.
    private static func aHeldMoveSaysWhy() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        await state.scan()?.value
        state.toggle("i1")
        var sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: Date())
        try check(state.canMove && sheet.moveHeld == nil && sheet.footerWords == "1 of 5 selected", "free to move: \(String(describing: sheet.moveHeld))")
        state.writeElsewhere = { true }
        state.heldBy = { "Clean" }
        sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: Date())
        try check(!state.canMove && sheet.moveHeld == "Wait for Clean to finish." && sheet.footerWords == "Wait for Clean to finish.",
                  "a write elsewhere is named: \(String(describing: sheet.moveHeld)) / \(sheet.footerWords)")
        state.heldBy = { nil }
        sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: Date())
        try check(sheet.moveHeld == BoardLargeFilesSheet.waitForOperation, "an unnamed hold still says why: \(String(describing: sheet.moveHeld))")
        state.writeElsewhere = { false }
        try check(BoardLargeFilesSheet.make(files: state, folder: nil, now: Date()).moveHeld == nil, "free again")
    }

    /// D104: a line with Undo has no ×; any other has one, and it calls `dismissNotice`.
    private static func aLineWithoutUndoCanBeDismissed() async throws {
        let (state, _, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        await state.scan()?.value
        state.toggle("i1")
        var previewId: String?
        await state.requestMove { _, id in previewId = id }?.value
        await state.finishConfirmation(true, previewId: try unwrap(previewId, "a preview"))?.value
        let moved = try unwrap(BoardLargeFilesSheet.Result.of(state, finder: .observed("read")), "the move's line")
        try check(moved.actions.contains(.undo) && !moved.dismissable, "a line that carries Undo has no ×")
        await state.undo()?.value
        let undone = try unwrap(BoardLargeFilesSheet.Result.of(state, finder: .observed("read")), "the Undo's line")
        try check(!undone.actions.contains(.undo) && undone.dismissable, "the put-back line has no Undo, so it has a ×: \(undone.actions)")
        state.dismissNotice()
        try check(BoardLargeFilesSheet.Result.of(state, finder: .observed("read")) == nil, "the × takes the line away")
    }

    /// Release 0.17 C4: Undo stayed offered after a Smart Clean, the home's or a folder's, had emptied the Trash it puts back from. It ends
    /// with that run's report, with Empty Trash, on the home's list and a folder's; the line and what stayed keep standing.
    private static func aSmartCleanThatEmptiedTheTrashEndsUndo() async throws {
        let name = "tinysift-board-large-app-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        }
        let engine = FakeLargeFilesEngine()
        await engine.use(found)
        let clean = FakeFolderCleanEngine()
        let app = AppState(cleanEngine: clean, largeFilesEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        func move(_ files: LargeFilesState) async throws {
            files.toggle("i1")
            var previewId: String?
            await files.requestMove { _, id in previewId = id }?.value
            await files.finishConfirmation(true, previewId: try unwrap(previewId, "a preview"))?.value
            try check(files.canUndo, "the move offers Undo")
        }
        func ended(_ files: LargeFilesState, _ what: String) throws {
            let line = try unwrap(BoardLargeFilesSheet.Result.of(files, finder: .observed("read")), "\(what): the line stays")
            try check(!files.canUndo && line.actions.isEmpty && line.dismissable, "\(what): no Undo, no Empty Trash, a ×: \(line.actions)")
            try check(line.title == "1 file moved · the Trash was emptied", "\(what): the line no longer promises space: \(line.title)")
        }

        await app.largeFiles.scan()?.value
        try await move(app.largeFiles)
        var untouched = FakeCleanEngine.everyOutcome(stopped: nil)
        untouched.results = untouched.results.filter { $0.outcome != .trashEmptied }
        app.clean.reportArrived(untouched)
        try check(app.largeFiles.canUndo, "a run that left the Trash alone leaves Undo")
        app.clean.reportArrived(FakeCleanEngine.everyOutcome(stopped: nil))
        try ended(app.largeFiles, "the home's list")

        let folder = NSHomeDirectory() + "/Developer"
        await app.openLargeFiles(folder: folder, fromStorage: false)?.value
        let scoped = try unwrap(app.largeFilesFolder?.files, "the folder's list")
        try await move(scoped)
        await app.openSmartClean(folder: folder, fromStorage: false)?.value
        try unwrap(app.smartCleanFolder?.clean, "the folder's Smart Clean").reportArrived(FakeCleanEngine.everyOutcome(stopped: nil))
        try ended(scoped, "a folder's list, by a folder's Smart Clean")
        // Emptied from this sheet with nothing left behind: the freed line takes the move's place.
        EmptyTrashSwitch.override = true
        defer { EmptyTrashSwitch.override = nil }
        scoped.trashEmptiedHere()
        try check(BoardLargeFilesSheet.Result.of(scoped, finder: .observed("read")) == nil, "the move's line ends")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "missing \(what)") }
        return value
    }
}
