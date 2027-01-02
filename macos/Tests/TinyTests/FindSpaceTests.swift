import Foundation
import TinyEngine

/// Find space (widget-board D377): what Search offers, the cards of three tools, that no file is ticked ahead, and that one confirmation runs each
/// tool's own preview. Fakes only: nothing on this Mac is scanned, moved or deleted.
@MainActor enum FindSpaceTests {
    static func run() async throws {
        defer { FindSpaceSwitch.override = nil }
        try searchOffersItBehindTheSwitch()
        FindSpaceSwitch.override = true
        try theBarAndTheWords()
        try await itGathersFromThreeToolsAndTicksNoFile()
        try await aPathIsOfferedOnce()
        try await aSecondOpenKeepsTheLists()
        try await picksStayWhenTheSheetCloses()
        try await nothingPickedLeavesNoLine()
        try await aHiddenGroupHoldsNothingBack()
        try await aMoveThatEndsByItselfIsTold()
        try whatCountsAsDone()
        try await cancelMovesNothing()
        try await aRefusedPreviewAsksNothing()
        try await aClosedSheetAsksNothing()
        try await oneConfirmationRunsEachTool()
        try await hiddenTicksStayOut()
        try await stopLeavesTheFiles()
        try await aTrashNotEmptiedKeepsTheFiles()
        try await aNewScanDropsAPickWhoseFileChanged()
        try await aResultWaitsForTheClosedSheet()
        try await aTrashOnlyListIsNotFresh()
        try await aTickWithNoGroupIsShown()
        try theDialogNamesEveryGroup()
        try await theRowsReadAsTheCards()
        try await stopHoldsWhileAFolderScanEnds()
        try await aRefusedFinderIsNamed()
        print("PASS: 25 find space checks (one search row behind its switch, the bar and its words, three tools' cards with no file ticked, a path once, "
              + "lists kept on a second open, picks kept on close, no line with nothing picked, a hidden group, a move that ends by itself, what counts as done, Cancel, a refused preview, a closed sheet, one confirmation and each tool's run, "
              + "other ticks left out, Stop, a Trash not emptied, a changed file, "
              + "a result after the sheet closed, a list of the Trash alone, a hidden tick, groups named with the box ticked, one figure for a group, Stop while a folder's scan ends, "
              + "Finder refused)")
    }

    private typealias T = CleanTests
    private static let gb: UInt64 = 1_000_000_000

    // MARK: Search

    private static func searchOffersItBehindTheSwitch() throws {
        var sources = SearchCommandSources()
        sources.smartClean = .init(phase: .results, found: "28 GB", cleanable: true)
        sources.goal = .init(free: 15 * gb, total: 494 * gb, readings: [:], places: [.init(screen: .largeFiles, title: "Large Files", found: "48.3 GB")])
        func rows(_ query: String) -> [SearchItem] { SearchCommands.results(SearchSampleData.sources(), sources, query: query).items }
        FindSpaceSwitch.override = false
        try check(rows("50 GB").prefix(2).map(\.id) == ["goal:free", "goal:more"], "off, Search is as released: \(rows("50 GB").map(\.id))")
        FindSpaceSwitch.override = true
        for query in ["50 GB", "free up 50 GB", "make 50 GB free"] {
            let found = rows(query)
            try check(found.filter { $0.id.hasPrefix("goal:") }.map(\.id) == ["goal:find"], "\(query): one row: \(found.map(\.id))")
            try check(found.first?.opens == .run(.findSpace(50 * gb), "Find…") && !found.contains { $0.id.hasPrefix("place") }, "\(query) opens the sheet")
        }
        try check(rows("900 GB").first?.about?.status == "More than this disk holds", "no promise past the disk")
    }

    // MARK: The sheet

    private static func item(_ id: String, _ gigabytes: UInt64, safe: Bool = false, picked: Bool = false) -> FindSpaceItem {
        FindSpaceItem(id: id, source: safe ? .group(id) : .file(id: id), name: id, caption: "", bytes: gigabytes * gb, isSafe: safe, isPicked: picked)
    }

    private static func sheet(_ items: [FindSpaceItem], goal: UInt64 = 50, _ content: FindSpaceSheet.Content = .picking) -> FindSpaceSheet {
        FindSpaceSheet(goal: goal * gb, items: items, content: content)
    }

    private static func theBarAndTheWords() throws {
        let start = sheet([item("caches", 15, safe: true, picked: true), item("film", 30), item("zip", 20)])
        try check(start.headline == "Pick \(CleanFigure.sizeText(35 * gb)) more" && start.goalShare == 1, "what is missing: \(start.headline)")
        try check(start.segments.map(\.id) == ["caches"] && abs((start.segments.first?.share ?? 0) - 0.3) < 0.001, "the bar: \(start.segments)")
        let over = sheet([item("caches", 15, safe: true, picked: true), item("film", 60, picked: true)])
        try check(over.isReached && over.headline == "You reached 50 GB" && abs(over.goalShare - 50.0 / 75) < 0.001, "past the goal: \(over.headline)")
        try check(abs(over.segments.reduce(0) { $0 + $1.share } - 1) < 0.001, "the bar never leaves its box")
        let short = sheet([item("caches", 15, safe: true), item("film", 30)], goal: 200)
        try check(short.headline.contains(CleanFigure.sizeText(45 * gb)) && short.line.contains("short of 200 GB"), "not enough is said: \(short.headline), \(short.line)")
        try check(sheet([]).headline == FindSpaceSheet.nothingFound && sheet([]).cleanTitle == FindSpaceSheet.clean, "nothing at all")
        // The Trash frees nothing until it is emptied.
        let moved = sheet([], .done(FindSpaceResult(freed: 0, trashed: 41 * gb)))
        try check(moved.headline.hasSuffix("moved to the Trash") && moved.line.contains("Empty the Trash"), "\(moved.headline), \(moved.line)")
        let both = sheet([], .done(FindSpaceResult(freed: 14 * gb, trashed: 41 * gb)))
        try check(both.headline == "\(CleanFigure.sizeText(14 * gb)) freed" && both.line.contains("waits in the Trash"), "\(both.headline), \(both.line)")
    }

    // MARK: The cards

    private static func itGathersFromThreeToolsAndTicksNoFile() async throws {
        let rig = await make()
        defer { rig.end() }
        try await open(rig)
        let items = rig.state.findSpaceItems()
        try check(Set(items.map(\.name)) == ["App Caches", "film.mov", "notes.zip", "album.zip"], "a group, files, a copy: \(items.map(\.name))")
        try check(items.first { $0.name == "App Caches" }.map { $0.isSafe && $0.isPicked } == true, "what apps make again is ticked ahead, as in Smart Clean")
        try check(items.filter { !$0.isSafe }.allSatisfy { !$0.isPicked }, "a person's file never is")
        try check(items.first { $0.name == "album.zip" }?.bytes == 4 * gb, "one copy stays, so one counts")
        try check(await nothingRan(rig), "gathering moves nothing")
        try check(!rig.state.largeFiles.found.isEmpty && rig.state.largeFiles.pickedFiles.isEmpty, "the tools' own pages keep their lists and no tick")
    }

    private static func aPathIsOfferedOnce() async throws {
        let home = NSHomeDirectory()
        // In a cleanup group, a duplicate's copy, the copy that stays, and a copy whose original a group holds.
        let rig = await make(files: [file("/c/uc-1/big.bin", 9), file(home + "/Downloads/album.zip", 4), file(home + "/Music/album.zip", 4),
                                     file(home + "/Movies/twin.mov", 3, keeper: "/c/uc-1/twin.mov"), file(home + "/Movies/film.mov", 30)],
                             copies: [spec("album", ["/Music/album.zip", "/Downloads/album.zip"]), .init(id: "held", kind: "video", megabytes: 900,
                                                                                                       paths: [home + "/a.mov", "/c/uc-1/a.mov"])])
        defer { rig.end() }
        try await open(rig)
        let names = rig.state.findSpaceItems().map(\.name).sorted()
        try check(names == ["App Caches", "album.zip", "film.mov"], "each once, and nothing whose original could go too: \(names)")
    }

    private static func aSecondOpenKeepsTheLists() async throws {
        let rig = await make()
        defer { rig.end() }
        try await open(rig)
        let scans = await rig.clean.discoveryCount
        rig.state.closeFindSpace()
        try await open(rig, 30)
        try check(await rig.clean.discoveryCount == scans && rig.state.findSpace.goal == 30 * gb, "fresh lists are not scanned again")
        await rig.state.scanForFindSpace(again: true)?.value
        try check(await rig.clean.discoveryCount == scans + 1, "Scan Again does")
    }

    private static func picksStayWhenTheSheetCloses() async throws {
        let rig = await make()
        defer { rig.end() }
        try await open(rig)
        try pick("film.mov", rig)
        rig.state.closeFindSpace()
        try check(rig.state.boardSheet == nil && rig.state.findSpace.isOpen, "the board offers to go on")
        rig.state.continueFindSpace()
        try check(rig.state.boardSheet == .findSpace && picked(rig) == ["App Caches", "film.mov"], "with the picks: \(picked(rig))")
        rig.state.findSpace.putAway()
        try check(!rig.state.findSpace.isOpen && rig.state.findSpace.picked.isEmpty && rig.state.findSpace.keptGoal == nil, "put away, nothing stays picked")
    }

    private static func nothingPickedLeavesNoLine() async throws {
        let rig = await make(categories: [])
        defer { rig.end() }
        try await open(rig)
        try check(!rig.state.findSpaceItems().isEmpty && picked(rig).isEmpty, "cards, and none picked")
        rig.state.closeFindSpace()
        try check(rig.state.findSpaceLine() == nil && !rig.state.findSpace.hasLine, "the board says nothing of it")
        // Its first scan waits for Full Disk Access: the goal stays for it, with no line.
        rig.state.openFindSpace(50 * gb)
        rig.state.permissions.allowAccess(thenScan: .findSpace)
        rig.state.closeFindSpace()
        try check(rig.state.findSpace.isOpen && rig.state.findSpaceLine() == nil, "the scan keeps its goal")
        rig.state.permissions.scanWithoutAccess()
        // Closed while it still looks: the line stands for the scan, and goes with it.
        await rig.largeFiles.use([file(NSHomeDirectory() + "/Movies/film.mov", 30)])
        rig.state.openFindSpace(50 * gb)
        rig.state.scanForFindSpace(again: true)
        try check(rig.state.findSpace.isFinding, "it looks")
        rig.state.closeFindSpace()
        try check(rig.state.findSpaceLine() != nil, "the line says so")
        for _ in 0..<600 where rig.state.findSpace.isFinding { try await Task.sleep(for: .milliseconds(5)) }
        try check(rig.state.findSpaceLine() == nil, "and is gone once there is nothing picked to go on with")
    }

    private static func aHiddenGroupHoldsNothingBack() async throws {
        let folder = NSHomeDirectory() + "/Library/Caches/uc"
        let rig = await make(categories: [T.category("user-caches", candidates: [T.candidate("uc-1", size: 20 * gb, path: folder)])],
                             files: [file(folder + "/big.bin", 9)], copies: [])
        defer { rig.end() }
        try await open(rig)
        guard let group = rig.state.findSpaceItems().first, case .group(let card) = group.source else { throw CheckFailure("its group is a card") }
        try check(rig.state.findSpaceItems().count == 1, "and speaks for the file in it")
        let off = SmartCleanGroups.hiddenCards([card])
        rig.state.clean.hiddenCards = { off }
        rig.state.clean.hiddenCardsChanged(turnedOff: off)
        try check(rig.state.findSpaceItems().map(\.name) == ["big.bin"], "turned off, the file has a card of its own: \(rig.state.findSpaceItems().map(\.name))")
    }

    private static func aMoveThatEndsByItselfIsTold() async throws {
        let rig = await make(categories: [], files: [], copies: [spec("one", ["/Music/one.zip", "/Downloads/one.zip"]), spec("two", ["/Music/two.zip", "/Downloads/two.zip"])])
        defer { rig.end() }
        await rig.duplicates.stopMove(after: 1)
        try await open(rig)
        try pick("one.zip", rig)
        try pick("two.zip", rig)
        await rig.state.cleanFindSpace { _, _, decide in decide(true); return true }?.value
        guard case .done(let result) = rig.state.findSpace.phase else { throw CheckFailure("done: \(rig.state.findSpace.phase)") }
        try check(result.trashed > 0 && result.problems == [DuplicatesCopy.stoppedRun(moved: 1, of: 2)], "the copy that was not reached is named: \(result)")
    }

    private static func whatCountsAsDone() throws {
        var partly = item("group", 5, picked: true)
        partly.available = 20 * gb
        partly.availableMark = .upTo
        let some = sheet([partly], goal: 15)
        try check(some.picked == 5 * gb && !some.isShort && some.headline.hasPrefix("Pick"), "a group partly ticked has more to give: \(some.headline)")
        try check(sheet([partly], goal: 30).headline.contains("up to"), "and its mark is that of all it has: \(sheet([partly], goal: 30).headline)")
        let name = "tinysift-find-space-\(UUID().uuidString)", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let state = FindSpaceState(defaults: defaults)
        state.begin(5 * gb)
        state.clean()
        state.stop()
        state.finish(FindSpaceResult())
        try check(state.phase == .picking && !state.stopping, "a Stop ends with its run")
        state.clean()
        state.finish(FindSpaceResult(removed: 1))
        try check(state.phase == .done(FindSpaceResult(removed: 1)) && sheet([], .done(FindSpaceResult(removed: 1))).headline == "Cleaned",
                  "an item with no bytes was still cleaned")
    }

    private static func aNewScanDropsAPickWhoseFileChanged() async throws {
        let rig = await make(files: [file(NSHomeDirectory() + "/Movies/film.mov", 30, id: "1")], copies: [])
        defer { rig.end() }
        try await open(rig)
        try pick("film.mov", rig)
        // Core numbers its files again: the same ID is another file now.
        await rig.largeFiles.use([file(NSHomeDirectory() + "/Movies/wedding.mov", 20, id: "1")])
        await rig.state.scanForFindSpace(again: true)?.value
        try check(picked(rig) == ["App Caches"], "a pick never moves to another file: \(picked(rig))")
    }

    // MARK: The run

    private static func cancelMovesNothing() async throws {
        let rig = await make()
        defer { rig.end() }
        try await open(rig)
        try pick("film.mov", rig)
        try pick("album.zip", rig)
        var asked = 0
        await rig.state.cleanFindSpace { _, _, decide in asked += 1; decide(false); return true }?.value
        try check(asked == 1 && rig.state.findSpace.phase == .picking && picked(rig) == ["App Caches", "album.zip", "film.mov"], "the picks stand: \(picked(rig))")
        try check(await nothingRan(rig), "and nothing ran")
        // Every preview was let go, so a second press asks again.
        await rig.state.cleanFindSpace { _, _, _ in false }?.value
        try check(rig.state.findSpace.problem == ActionCopy.confirmationUnavailable.text, "no window to ask in: \(String(describing: rig.state.findSpace.problem))")
        try check(await nothingRan(rig) && rig.state.clean.pendingConfirmation == nil, "nothing runs unasked")
    }

    private static func aRefusedPreviewAsksNothing() async throws {
        let rig = await make()
        defer { rig.end() }
        try await open(rig)
        try pick("film.mov", rig)
        await rig.clean.failPreview(with: .Busy)
        await rig.state.cleanFindSpace { _, _, _ in true }?.value
        try check(rig.state.findSpace.phase == .picking && rig.state.findSpace.problem != nil, "it says why, and never asks about a part")
        try check(await nothingRan(rig) && !rig.state.largeFiles.holdsFolderPage, "the other preview is let go")
    }

    private static func aClosedSheetAsksNothing() async throws {
        let rig = await make()
        defer { rig.end() }
        try await open(rig)
        try pick("film.mov", rig)
        await rig.clean.holdPreviews()
        var asked = false
        let run = rig.state.cleanFindSpace { _, _, _ in asked = true; return false }
        for _ in 0..<200 where await rig.clean.heldPreviewCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        rig.state.closeFindSpace()
        await rig.clean.releasePreviews()
        await run?.value
        try check(!asked && rig.state.findSpace.phase == .picking && !rig.state.largeFiles.holdsFolderPage, "no dialog over what the person opened instead")
        try check(await nothingRan(rig), "and nothing ran")
    }

    private static func oneConfirmationRunsEachTool() async throws {
        let rig = await make()
        defer { rig.end() }
        await rig.clean.streamRemoval()
        try await open(rig)
        try pick("film.mov", rig)
        try pick("album.zip", rig)
        var shown: [ConfirmationCopy] = []
        await rig.state.cleanFindSpace { copy, _, decide in shown.append(copy); decide(true); return true }?.value
        let titles = shown.first?.rows.map(\.title) ?? []
        try check(shown.count == 1 && Set(titles).isSuperset(of: ["App Caches", "film.mov", "album.zip"]) && !titles.contains("notes.zip"), "one question names all of it: \(titles)")
        try check(shown.first?.message.contains("2 files") == true, "and where it goes: \(shown.first?.message ?? "")")
        try check(shown.first?.rows.first { $0.title == "album.zip" }?.caption?.contains("Stays: ~/Music") == true, "with the copy that stays")
        let ran = (await rig.clean.executed.count, await rig.largeFiles.moveRequests.count, await rig.duplicates.moveRequests.count)
        try check(ran == (1, 1, 1), "each tool ran once: \(ran)")
        try check(await rig.largeFiles.previewRequests == [[NSHomeDirectory() + "/Movies/film.mov"]], "with the picked file alone")
        guard case .done(let result) = rig.state.findSpace.phase else { throw CheckFailure("done: \(rig.state.findSpace.phase)") }
        let swept = result.freed + result.trashed
        try check(swept == 54 * gb && result.trashed >= 34 * gb && result.problems.isEmpty, "its figures are the reports': \(result)")
        try check(rig.state.findSpace.picked.isEmpty && !rig.state.findSpaceItems().contains { $0.name == "film.mov" }, "what went is no card")
    }

    private static func hiddenTicksStayOut() async throws {
        let rig = await make()
        defer { rig.end() }
        try await open(rig)
        // Ticked on the tools' own sheets, not here.
        rig.state.largeFiles.toggle(NSHomeDirectory() + "/Documents/notes.zip")
        rig.state.duplicates.toggleGroup("album")
        try check(picked(rig) == ["App Caches"], "another sheet's tick is no pick here")
        try pick("film.mov", rig)
        await rig.state.cleanFindSpace { _, _, decide in decide(true); return true }?.value
        let asked = await rig.largeFiles.previewRequests, copies = await rig.duplicates.moveRequests
        try check(asked == [[NSHomeDirectory() + "/Movies/film.mov"]] && copies.isEmpty, "only what this sheet showed as picked goes")
    }

    private static func stopLeavesTheFiles() async throws {
        let rig = await make()
        defer { rig.end() }
        await rig.clean.streamRemoval(pausingAfter: 1)
        try await open(rig)
        try pick("film.mov", rig)
        let run = rig.state.cleanFindSpace { _, _, decide in decide(true); return true }
        for _ in 0..<400 where await !rig.clean.streamPaused { try await Task.sleep(for: .milliseconds(5)) }
        rig.state.stopFindSpace()
        await rig.clean.resumeStream()
        await run?.value
        try check(await rig.largeFiles.moveRequests.isEmpty && !rig.state.largeFiles.holdsFolderPage, "nothing after Stop starts")
        try check(rig.state.findSpace.phase == .picking && rig.state.findSpace.problem?.contains("Stopped") == true,
                  "and it says so: \(rig.state.findSpace.phase), \(String(describing: rig.state.findSpace.problem))")
    }

    private static func aTrashNotEmptiedKeepsTheFiles() async throws {
        let rig = await make(categories: [T.category("trash", desktop: .emptyTrash, candidates: [T.candidate("tr-1", size: 6 * gb, path: "/u/.Trash")], comesBack: nil)])
        defer { rig.end() }
        // Finder's answer never came: the Trash may still be emptying.
        await rig.clean.answerRemoval(with: FfiRemovalReport(
            results: [FfiRemovalResult(candidateId: "tr-1", categoryId: "trash", path: "/u/.Trash", sizeBytes: 6 * gb,
                                       outcome: .failed(reason: .deleteFailed, detail: "timed out", sourceStillPresent: true), extent: .notRemoved, bytesFreed: 0,
                                       bytesLeft: 6 * gb, cause: nil, rawError: nil)],
            bytesSelected: 6 * gb, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0, deletedCount: 0, movedCount: 0, failedCount: 1,
            skippedCount: 0, notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false))
        try await open(rig)
        guard let trash = rig.state.findSpaceItems().first(where: { $0.source == .group("trash") }) else { throw CheckFailure("the Trash is a card") }
        try check(!trash.isSafe, "nothing makes the Trash's contents again")
        if !trash.isPicked { rig.state.toggleFindSpace(trash) }
        try pick("film.mov", rig)
        await rig.state.cleanFindSpace { _, _, decide in decide(true); return true }?.value
        try check(await rig.largeFiles.moveRequests.isEmpty, "a file is never moved into a Trash that may still be emptying")
        try check(rig.state.findSpace.problem?.contains(FindSpaceSheet.trashUnsure) == true, "and it says so: \(String(describing: rig.state.findSpace.problem))")
    }

    private static func aResultWaitsForTheClosedSheet() async throws {
        let rig = await make()
        defer { rig.end() }
        await rig.clean.streamRemoval(pausingAfter: 1)
        try await open(rig)
        try pick("film.mov", rig)
        let run = rig.state.cleanFindSpace { _, _, decide in decide(true); return true }
        for _ in 0..<400 where await !rig.clean.streamPaused { try await Task.sleep(for: .milliseconds(5)) }
        rig.state.closeFindSpace()
        await rig.clean.resumeStream()
        await run?.value
        try check(rig.state.boardSheet == nil && rig.state.findSpace.hasLine && rig.state.findSpaceSheet()?.isDone == true, "the board still says how it ended")
        rig.state.continueFindSpace()
        try check(rig.state.boardSheet == .findSpace && rig.state.findSpaceSheet()?.line.contains("Trash") == true, "and opens it")
        rig.state.closeFindSpace()
        try check(!rig.state.findSpace.hasLine, "a result that was read goes with its sheet")
    }

    private static func aTrashOnlyListIsNotFresh() async throws {
        let rig = await make()
        defer { rig.end() }
        try await open(rig)
        let scans = await rig.clean.discoveryCount
        rig.state.closeFindSpace()
        // The app opened again within the hour: the last scan's date is kept, its list is not, and the Trash tile scans the Trash alone.
        let again = AppState(cleanEngine: rig.clean, largeFilesEngine: rig.largeFiles, duplicatesEngine: rig.duplicates,
                             worktreeEngine: FakeWorktreeEngine(list: FfiWorktreeList(gitMissing: nil, repos: []), sizes: []),
                             browsersEngine: FakeBrowsersEngine(report: BrowsersPageTests.report()), markerDirectory: rig.directory,
                             permissions: rig.state.permissions, cleanDefaults: rig.defaults)
        await again.clean.scan(categoryIDs: ["trash"])?.value
        try check(again.clean.lastScan != nil && again.clean.discovery != nil, "a kept date over a part's list")
        again.openFindSpace(50 * gb)
        for _ in 0..<600 where again.findSpace.isFinding { try await Task.sleep(for: .milliseconds(5)) }
        try check(await rig.clean.discoveryCount == scans + 2 && again.findSpaceItems().contains { $0.name == "App Caches" }, "every group is scanned")
    }

    private static func aTickWithNoGroupIsShown() async throws {
        let secret = T.candidate("uc-secret", size: 2 * gb, path: "/c/secret", evidence: [.sensitive(reason: "key")])
        let rig = await make(categories: [T.category("user-caches", candidates: [secret]),
                                          T.category("browser-caches", candidates: [T.candidate("bc-1", size: 3 * gb, path: "/b/one")])])
        defer { rig.end() }
        try await open(rig)
        try check(picked(rig) == ["Browser Caches"], "a private-looking item is no card by itself: \(picked(rig))")
        rig.state.clean.toggle(candidate: "uc-secret")
        try check(rig.state.clean.selection.contains("uc-secret"), "ticked by hand in Review")
        try check(rig.state.findSpaceSheet()?.picked == 5 * gb && picked(rig) == ["App Caches", "Browser Caches"], "what Clean would take is shown: \(picked(rig))")
        var titles: [String] = []
        await rig.state.cleanFindSpace { copy, _, decide in titles = copy.rows.map(\.title); decide(false); return true }?.value
        try check(Set(titles).isSuperset(of: ["App Caches", "Browser Caches"]), "and named: \(titles)")
        guard let card = rig.state.findSpaceItems().first(where: { $0.name == "App Caches" }) else { throw CheckFailure("the card") }
        rig.state.toggleFindSpace(card)
        try check(!rig.state.clean.selection.contains("uc-secret"), "a click lets it go")
    }

    private static func theDialogNamesEveryGroup() throws {
        var smart = ConfirmationCopy(title: "Clean 20 GB?", message: "Smart Clean’s own words.", confirmLabel: "Clean", isDestructive: false)
        smart.tick = ConfirmationCopy.Tick(label: "Also delete 1 GB for good", note: "", startsOn: true, ids: ["d-1"], title: "Delete?", message: "For good.",
                                           confirmLabel: "Delete", rows: [.init(id: "d-1", title: "old.dmg")])
        let groups = [ConfirmationCopy.Row(id: "group:user-caches", title: "App Caches"), .init(id: "group:downloads-old", title: "Old downloads")]
        let film = file("/u/film.mov", 30)
        let copy = FindSpaceSheet.confirmation(smart: smart, groups: groups, files: [film], copies: nil)
        try check(copy.rows.map(\.title) == ["App Caches", "Old downloads", "film.mov"], "unticked: \(copy.rows.map(\.title))")
        try check(copy.tick?.rows.map(\.title) == ["App Caches", "Old downloads", "old.dmg", "film.mov"], "ticked too: \(copy.tick?.rows.map(\.title) ?? [])")
        let alone = FindSpaceSheet.confirmation(smart: smart, groups: groups, files: [], copies: nil)
        try check(alone.rows.count == 2 && alone.message == smart.message && alone.confirmLabel == smart.confirmLabel, "groups alone are named, in Smart Clean's words")
    }

    /// A cache its tool prunes frees far less than it holds: no row may count it as the card beside it does not. And a folder's scan hides no group.
    private static func theRowsReadAsTheCards() async throws {
        let uv = T.category("uv", desktop: .removeWithTool, candidates: [T.candidate("uv-1", size: 12 * gb, path: "/uv/one")], prunes: true)
        let engine = FakeFolderCleanEngine()
        let rig = await make(categories: [T.category("npm", candidates: [T.candidate("npm-1", size: 4 * gb, path: "/npm/one")]), uv], engine: engine.home, base: engine)
        defer { rig.end() }
        try await open(rig)
        for id in ["npm-1", "uv-1"] where !rig.state.clean.selection.contains(id) { rig.state.clean.toggle(candidate: id) }
        let card = rig.state.findSpaceItems().first { if case .group = $0.source { true } else { false } }
        var rows: [ConfirmationCopy.Row] = []
        await rig.state.cleanFindSpace { copy, _, decide in rows = copy.rows; decide(false); return true }?.value
        try check(rows.count == 1 && rows.first?.trailing == card.map { CleanFigure.amount($0.bytes, mark: $0.mark) }, "one figure: \(rows), \(String(describing: card))")
        rig.state.closeFindSpace()
        // One group's folder holds another's, or two groups list one path: core settles which goes, and that one keeps its size.
        for (first, second) in [("/logs/JetBrains", "/logs/JetBrains/Idea"), ("/logs/JetBrains", "/logs/JetBrains")] {
            for ids in [("x-1", "y-1"), ("y-1", "x-1")] {
                let nested = await make(categories: [T.category("user-logs", candidates: [T.candidate(ids.0, size: 5 * gb, path: first)]),
                                                     T.category("jetbrains", candidates: [T.candidate(ids.1, size: 5 * gb, path: second)])])
                defer { nested.end() }
                try await open(nested)
                for id in ["x-1", "y-1"] where !nested.state.clean.selection.contains(id) { nested.state.clean.toggle(candidate: id) }
                await nested.state.cleanFindSpace { copy, _, decide in rows = copy.rows; decide(false); return true }?.value
                try check(rows.map(\.trailing) == [CleanFigure.sizeText(5 * gb)], "\(second), \(ids): the size of what goes: \(rows)")
            }
        }
        await engine.folder.holdDiscovery()
        await engine.folder.stopHeldDiscoveryWhenCancelled()
        _ = rig.state.openSmartClean(folder: FolderScopeTests.folderPath, fromStorage: false)
        rig.state.continueFindSpace()
        try check(picked(rig).count == 1, "a folder's scan leaves the home's groups: \(picked(rig))")
        for _ in 0..<500 where rig.state.smartCleanFolderScanning {
            await engine.folder.releaseDiscovery()
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    private static func stopHoldsWhileAFolderScanEnds() async throws {
        let engine = FakeFolderCleanEngine()
        let rig = await make(engine: engine.home, base: engine), state = rig.state
        defer { rig.end() }
        await engine.folder.holdDiscovery()
        await engine.folder.stopHeldDiscoveryWhenCancelled()
        _ = state.openSmartClean(folder: FolderScopeTests.folderPath, fromStorage: false)
        for _ in 0..<500 where await engine.roots.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
        state.openFindSpace(50 * gb)
        for _ in 0..<500 where state.smartCleanFolder != nil { try await Task.sleep(for: .milliseconds(2)) }
        try check(state.smartCleanFolder == nil && state.findSpace.isFinding, "it waits for the folder's scan to end")
        state.stopFindSpace()
        for _ in 0..<500 where state.smartCleanFolderScanning || state.findSpace.isFinding {
            await engine.folder.releaseDiscovery()
            try await Task.sleep(for: .milliseconds(2))
        }
        let scans = await engine.home.discoveryCount
        try check(!state.findSpace.isFinding && scans == 0, "Stop starts no scan of the whole home: \(scans)")
        try check(state.findSpaceSheet()?.notes.isEmpty == false, "and the sheet says there may be more")
    }

    private static func aRefusedFinderIsNamed() async throws {
        let rig = await make(categories: [T.category("trash", desktop: .emptyTrash, candidates: [T.candidate("tr-1", size: 6 * gb, path: "/u/.Trash")], comesBack: nil)])
        defer { rig.end() }
        await rig.clean.answerRemoval(with: FfiRemovalReport(
            results: [], bytesSelected: 6 * gb, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0, deletedCount: 0, movedCount: 0, failedCount: 0,
            skippedCount: 0, notAttemptedCount: 1, stopped: .automationDenied, bytesRequested: 0, authenticationCancelled: false))
        try await open(rig)
        guard let trash = rig.state.findSpaceItems().first(where: { $0.source == .group("trash") }) else { throw CheckFailure("the Trash is a card") }
        if !trash.isPicked { rig.state.toggleFindSpace(trash) }
        try pick("film.mov", rig)
        await rig.state.cleanFindSpace { _, _, decide in decide(true); return true }?.value
        let problem = rig.state.findSpace.problem ?? ""
        try check(problem.contains(PermissionCopy.trashNotEmptied) && problem.contains(FindSpaceSheet.filesStay) && !problem.contains("Stopped"), "the reason: \(problem)")
        try check(await rig.largeFiles.moveRequests.isEmpty, "and no file moved")
    }

    // MARK: Fixtures

    private struct Rig {
        let state: AppState
        let clean: FakeCleanEngine
        let largeFiles: FakeLargeFilesEngine
        let duplicates: FakeDuplicatesEngine
        let directory: URL
        let defaults: UserDefaults
        let end: () -> Void
    }

    private static func make(categories: [FfiCleanCategory]? = nil, files: [FfiLargeFile]? = nil, copies: [DuplicatesTests.Spec]? = nil,
                             engine: FakeCleanEngine = FakeCleanEngine(), base: (any CleanEngine)? = nil) async -> Rig {
        let name = "tinysift-find-space-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let permissions = PermissionsState(defaults: defaults,
                                           probes: PermissionProbes(fullDiskAccess: { .observed("read") }, finderAutomation: { .observed("allowed") }),
                                           open: { _ in true })
        permissions.beginLaunch()
        permissions.scanWithoutAccess()
        let clean = engine, largeFiles = FakeLargeFilesEngine(), duplicates = FakeDuplicatesEngine()
        await clean.useCategories(categories ?? [T.category("user-caches", candidates: [T.candidate("uc-1", size: 20 * gb, path: "/c/uc-1")])])
        await largeFiles.use(files ?? [file(NSHomeDirectory() + "/Movies/film.mov", 30), file(NSHomeDirectory() + "/Documents/notes.zip", 5)])
        await duplicates.use(copies ?? [spec("album", ["/Music/album.zip", "/Downloads/album.zip"])])
        let state = AppState(cleanEngine: base ?? clean, largeFilesEngine: largeFiles, duplicatesEngine: duplicates,
                             worktreeEngine: FakeWorktreeEngine(list: FfiWorktreeList(gitMissing: nil, repos: []), sizes: []),
                             browsersEngine: FakeBrowsersEngine(report: BrowsersPageTests.report()), markerDirectory: directory,
                             permissions: permissions, cleanDefaults: defaults)
        return Rig(state: state, clean: clean, largeFiles: largeFiles, duplicates: duplicates, directory: directory, defaults: defaults, end: {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }

    private static func open(_ rig: Rig, _ goal: UInt64 = 50) async throws {
        rig.state.openFindSpace(goal * gb)
        try check(rig.state.boardSheet == .findSpace, "the sheet is up")
        for _ in 0..<600 where rig.state.findSpace.isFinding { try await Task.sleep(for: .milliseconds(5)) }
        try check(!rig.state.findSpace.isFinding, "the scans end")
    }

    private static func pick(_ name: String, _ rig: Rig) throws {
        guard let item = rig.state.findSpaceItems().first(where: { $0.name == name }) else { throw CheckFailure("\(name) is a card") }
        rig.state.toggleFindSpace(item)
    }

    private static func picked(_ rig: Rig) -> [String] { rig.state.findSpaceItems().filter(\.isPicked).map(\.name).sorted() }

    private static func nothingRan(_ rig: Rig) async -> Bool {
        let cleaned = await rig.clean.executed, moved = await rig.largeFiles.moveRequests, copies = await rig.duplicates.moveRequests
        return cleaned.isEmpty && moved.isEmpty && copies.isEmpty
    }

    private static func file(_ path: String, _ gigabytes: UInt64, keeper: String? = nil, id: String? = nil) -> FfiLargeFile {
        FfiLargeFile(id: id ?? path, path: path, name: (path as NSString).lastPathComponent, group: keeper == nil ? "other_large" : "copies",
                     reason: "not changed for 90 days", freesBytes: gigabytes * gb, freesIsExact: true, matchedAppPath: nil, keeperPath: keeper, extractedPath: nil)
    }

    private static func spec(_ id: String, _ paths: [String]) -> DuplicatesTests.Spec {
        DuplicatesTests.Spec(id: id, kind: "archive", megabytes: 4_000, paths: paths.map { NSHomeDirectory() + $0 })
    }

    private struct CheckFailure: Error { let message: String; init(_ message: String) { self.message = message } }
    private static func check(_ condition: Bool, _ message: String) throws { if !condition { throw CheckFailure("FindSpaceTests: \(message)") } }
}
