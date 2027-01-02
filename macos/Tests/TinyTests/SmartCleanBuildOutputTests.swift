import Foundation
import TinyEngine

/// Build output in the whole home's Smart Clean (spec 2026-12-24-smart-clean-build-output, AC5 to AC7), on `FakeCleanEngine`: nothing is
/// read from disk and nothing is removed. Core's own rule has its checks beside it (`project_quiet`); these are about what Smart Clean
/// scans, ticks, counts and says once the rule has sorted the folders.
@MainActor enum SmartCleanBuildOutputTests {
    private typealias T = CleanTests
    private static let mb: UInt64 = 1_000_000

    static func run() async throws {
        try await smartCleanScansTheFourCategoriesAndAsksForTheRule()
        try await aScanTicksExactlyTheSafeFolders()
        try await projectsInUseComeLastAndCountOnlyWhatIsTicked()
        try await projectOutputIsTwoLinesWithATickEach()
        try await selectAllLeavesProjectsInUseAndNotInGitOut()
        try await aGroupOutsideGitOpensInsteadOfTicking()
        try await whatIsHardToGetBackAsksForItsOwnTick()
        try await aRescanDropsATickOnWhatIsInUseAgain()
        try await onlyProjectsInUseFindNothing()
        try await whatAnotherScreenTookLeavesTheGroups()
        try await aRescanTicksWhatBecameQuiet()
        try await whatARunSkippedIsNotCleared()
        try await noConfirmationSaysAVirtualenvComesBack()
        try await theConfirmationNamesWhatIsHardToGetBack()
        try await aVirtualenvIsMadeAgainByHand()
        try rowsSayWhatCoreWentBy()
        print("PASS: 16 Smart Clean build output checks (the four categories are scanned and DerivedData is not; a scan ticks exactly the Safe folders; projects in use come last and count only what is ticked of them; Merged or "
              + "idle and Not in git tick apart and add up to the group, whose click leaves Not in git out; Select all leaves that and projects in use "
              + "out and keeps a tick made there; a group with nothing else opens instead of ticking; what no build gives back as it was has its own line, no group takes it and no "
              + "confirmation says it rebuilds; a rescan that finds a folder in use again drops its tick; a scan that found only projects in use "
              + "found nothing; a folder another screen took is gone from the group and its figure; a rescan ticks what became quiet and nothing the user "
              + "cleared, and a folder a run skipped is not one they cleared; no confirmation says a virtualenv comes back by itself, and the confirmation names "
              + "what is hard to get back, its size and its projects; a virtualenv is made again by hand; each row says what core went by)")
    }

    // MARK: Fixtures

    /// Project Output 4,540 MB, 3,040 of it Safe; 20,060 MB in use; App Caches 2,000 MB.
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("node-modules", risk: .review, candidates: [
                T.candidate("nm-idle", size: 3_000 * mb, path: "/u/w/idle/node_modules", evidence: [.lastActivity(at: 0), .mergedBranch]),
                T.candidate("nm-busy", risk: .review, size: 20_000 * mb, path: "/u/w/busy/node_modules", evidence: [.workedIn]),
                T.candidate("nm-loose", risk: .review, size: 1_000 * mb, path: "/u/w/loose/node_modules", evidence: [.notGitRepo]),
            ], comesBack: .rebuild(command: "npm install")),
            T.category("python-caches", risk: .review, candidates: [
                T.candidate("pc-idle", size: 40 * mb, path: "/u/w/idle/__pycache__", evidence: [.lastActivity(at: 0)]),
                T.candidate("pc-busy", risk: .review, size: 60 * mb, path: "/u/w/busy/__pycache__", evidence: [.lastActivity(at: 0)]),
                T.candidate("pc-loose", risk: .review, size: 500 * mb, path: "/u/w/loose/.venv", evidence: [.venvMarker, .notGitRepo]),
            ], comesBack: .rebuild(command: "python")),
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 2_000 * mb, path: "/u/Library/Caches/uc-1")]),
        ]
    }

    private static func scanned(_ categories: [FfiCleanCategory] = universe()) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func layout(_ clean: CleanState) -> SmartCleanCards.Layout { SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis) }

    private static func review(_ clean: CleanState) -> BoardReview { BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent) }

    private static func tileBytes(_ clean: CleanState) -> UInt64? {
        let source = OverviewCleanLists.source(clean: clean, now: Date())
        return BoardClean(phase: source.phase, cards: source.cards, lastScan: nil, pills: [:], now: Date()).foundBytes
    }

    // MARK: Checks

    /// AC5. A page's own scan never asks for the rule: Projects ticks by its own.
    private static func smartCleanScansTheFourCategoriesAndAsksForTheRule() async throws {
        let asked = Set(SmartCleanPlaces.scanIDs), cards = CleanCatalog.smartCards.map(\.card.id)
        try check(asked.isSuperset(of: SmartCleanBuildOutput.categoryIDs) && !asked.contains("xcode-derived"),
                  "the four are scanned and DerivedData stays with Projects: \(asked.sorted())")
        try check(cards.contains("out") && cards.contains("recent"), "both groups are listed: \(cards)")
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        let sent = await engine.requestedOptions.last?.quietWorktrees
        try check(sent == true, "the scan hands core the rule")
        let page = CleanState(engine: engine, actions: clean.actions, defaults: UserDefaults(suiteName: "tinysift-build-output-page")!,
                              recordsLastScan: false, isPage: true)
        await page.scan(categoryIDs: ProjectsPageSwitch.categoryIDs)?.value
        let pageSent = await engine.requestedOptions.last?.quietWorktrees
        try check(pageSent == false, "Projects' scan keeps its own rule")
        // The page sets its own ticks after a scan; one that ends before that must leave none of these.
        page.setTicks(of: page.selection, to: [], byPerson: false)
        await page.scan(categoryIDs: ProjectsPageSwitch.categoryIDs)?.value
        try check(page.selection.isEmpty, "and its rescan adds no tick: \(page.selection.sorted())")
    }

    /// AC6: the whole home's start and a folder's.
    private static func aScanTicksExactlyTheSafeFolders() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        try check(clean.selection == ["nm-idle", "pc-idle", "uc-1"], "the start: \(clean.selection.sorted())")
        let folder = CleanState(engine: engine, actions: clean.actions, defaults: UserDefaults(suiteName: "tinysift-build-output-folder")!,
                                recordsLastScan: false)
        await folder.scan()?.value
        try check(folder.selection == ["nm-idle", "pc-idle", "uc-1"], "a folder's start: \(folder.selection.sorted())")
    }

    /// AC6: the largest group is last and in no figure until it is ticked.
    private static func projectsInUseComeLastAndCountOnlyWhatIsTicked() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        var sheet = review(clean)
        try check(sheet.rows.map(\.id) == ["out", "user-caches", "recent"], "in use last: \(sheet.rows.map(\.id))")
        try check(sheet.rows.last?.pill == "In use · not counted" && sheet.rows.last?.check == .off, "and says so: \(sheet.rows.last?.pill ?? "none")")
        let share = Double(SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).cards.reduce(UInt64(0)) { $0 + $1.selectedBytes }) / Double(6_540 * mb)
        try check(sheet.summary.map { abs($0.ticked - share) < 0.001 } == true, "the bar leaves it out: \(sheet.summary?.ticked ?? -1) of \(share)")
        try check(tileBytes(clean) == 6_540 * mb, "the tile's found figure leaves it out: \(tileBytes(clean) ?? 0)")
        try check(clean.lastScan?.cards?.map(\.id) == ["out", "user-caches"] && clean.lastScan?.bytes == 5_040 * mb, "Last scan keeps no group in use")
        clean.toggle(card: "recent")
        try check(clean.selection.isSuperset(of: ["nm-busy", "pc-busy"]), "one click ticks it: \(clean.selection.sorted())")
        sheet = review(clean)
        try check(sheet.rows.map(\.id) == ["out", "user-caches", "recent"] && sheet.rows.last?.pill == "In use", "ticked, still last: \(sheet.rows.map(\.pill))")
        try check(sheet.summary.map { $0.ticked > share } == true, "and part of the bar: \(sheet.summary?.ticked ?? -1)")
        try check(tileBytes(clean) == 26_600 * mb, "what is ticked counts as found: \(tileBytes(clean) ?? 0)")
        let kept = clean.lastScan?.cards ?? []
        try check(kept.last?.id == "recent" && kept.last?.found == 20_060 * mb && kept.last?.ticked == 20_060 * mb, "Last scan keeps the ticked part: \(kept)")
        try check(BoardReview.kept(kept, age: nil).rows.last?.pill == "In use", "after a relaunch it reads as counted")
    }

    /// D4: the two lines add up to the group; neither a scan nor a click on the group ticks the second.
    private static func projectOutputIsTwoLinesWithATickEach() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        guard let card = layout(clean).cards.first(where: { $0.id == "out" }) else { throw CheckFailure(message: "no Project Output") }
        try check(card.availableBytes == 4_540 * mb && card.selectedBytes == 3_040 * mb && card.mark == .mixed, "3,040 of 4,540: \(card)")
        guard let items = BoardReviewItems(clean: clean, cardID: "out", home: "/u") else { throw CheckFailure(message: "no items") }
        try check(items.parts.map(\.title) == ["Merged or idle", "Not in git"], "two lines: \(items.parts.map(\.title))")
        try check(items.parts.map(\.figure) == [CleanCopy.bytes(3_040 * mb), CleanCopy.bytes(1_500 * mb)], "their figures: \(items.parts.map(\.figure))")
        try check(items.parts.map { $0.check(ticked: clean.selection) } == [.on, .off], "the scan ticked the first alone")
        try check(items.shown(expanded: false).isEmpty && items.more == "Show 4 folders", "the folders wait: \(items.more ?? "none")")
        try check(items.shown(expanded: true).count == 4 && items.less == "Hide folders", "and show whole")
        BoardReviewItems.toggle(items.parts[1], in: clean)
        try check(clean.selection.isSuperset(of: ["nm-loose", "pc-loose"]) && layout(clean).cards.first?.mark == .on, "the second line completes the group")
        BoardReviewItems.toggle(items.parts[0], in: clean)
        try check(clean.selection == ["nm-loose", "pc-loose", "uc-1"], "the first clears its own: \(clean.selection.sorted())")
        clean.toggle(card: "out")
        clean.toggle(card: "out")
        try check(clean.selection == ["nm-idle", "pc-idle", "uc-1"], "the group's click leaves Not in git to its own tick: \(clean.selection.sorted())")
        let caches = BoardReviewItems(clean: clean, cardID: "user-caches", home: "/u")
        try check(caches?.parts.isEmpty == true && caches?.shown(expanded: false).count == 1, "any other group lists its items")
    }

    private static func selectAllLeavesProjectsInUseAndNotInGitOut() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        try check(review(clean).allCheck == .on, "the scan ticked all that Select all takes")
        BoardReview.tickAll(in: clean)
        try check(clean.selection.isEmpty && review(clean).allCheck == .off, "so a click clears: \(clean.selection.sorted())")
        BoardReview.tickAll(in: clean)
        try check(clean.selection == ["nm-idle", "pc-idle", "uc-1"], "every group but those: \(clean.selection.sorted())")
        // A tick made on Not in git stays when Select all fills in the rest of its group and the others.
        clean.toggle(candidate: "nm-loose")
        for id in ["pc-idle", "uc-1"] { clean.toggle(candidate: id) }
        try check(review(clean).allCheck == .mixed, "something Select all takes is left")
        BoardReview.tickAll(in: clean)
        try check(clean.selection == ["nm-idle", "pc-idle", "nm-loose", "uc-1"], "the rest, and the user's own tick: \(clean.selection.sorted())")
        clean.toggle(candidate: "nm-busy")
        BoardReview.tickAll(in: clean)
        try check(clean.selection.isEmpty, "clearing clears those too: \(clean.selection.sorted())")
        // Beside a group of nothing but a cache no app claims: Select all passes over that group and over Not in git alike.
        var categories = universe()
        categories[2].candidates = [T.candidate("uc-release", size: 5_000 * mb, path: "/u/Library/Caches/release", evidence: [.owningAppUnknown])]
        let (both, _, end) = await scanned(categories)
        defer { end() }
        try check(both.selection == ["nm-idle", "pc-idle"] && review(both).allCheck == .on, "neither starts ticked: \(both.selection.sorted())")
        BoardReview.tickAll(in: both)
        BoardReview.tickAll(in: both)
        try check(both.selection == ["nm-idle", "pc-idle"], "nor does Select all tick either: \(both.selection.sorted())")
        both.toggle(card: FoundMore.unknownID)
        try check(both.selection == ["nm-idle", "pc-idle", "uc-release"], "the cache's own card does: \(both.selection.sorted())")
    }

    /// Nothing in the group but folders outside git: its box would tick them unseen, or do nothing, so it opens the row.
    private static func aGroupOutsideGitOpensInsteadOfTicking() async throws {
        var categories = universe()
        for index in categories.indices { categories[index].candidates.removeAll { !$0.id.hasSuffix("loose") } }
        let (clean, _, cleanup) = await scanned(categories)
        defer { cleanup() }
        let sheet = review(clean)
        try check(sheet.rows.map(\.id) == ["out"] && sheet.rows.first?.check == .off && sheet.allCheck == nil, "it is listed, with no Select all")
        try check(sheet.rows.first?.opensToTick == true, "its box opens it")
        try check(sheet.rows.first?.boxDiscloses(open: true) == true, "and closes it: its lines have boxes of their own")
        clean.toggle(card: "out")
        try check(clean.selection.isEmpty, "and ticks nothing: \(clean.selection.sorted())")
        guard let line = BoardReviewItems(clean: clean, cardID: "out", home: "/u")?.parts.first else { throw CheckFailure(message: "no line") }
        BoardReviewItems.toggle(line, in: clean)
        try check(line.title == "Not in git" && clean.selection == ["nm-loose", "pc-loose"], "the line ticks them: \(clean.selection.sorted())")
        try check(review(clean).rows.first?.check == .on && review(clean).rows.first?.opensToTick == false, "then the box clears")
        clean.toggle(card: "out")
        try check(clean.selection.isEmpty, "as every group's does: \(clean.selection.sorted())")
    }

    /// Beside `universe`: 1,000 MB no build gives back as it was, in an idle project and outside git, and 5,000 MB of it in a project in use.
    /// The first and the last of those projects also hold a folder in Recent Projects that comes back, and one project in use has a virtualenv.
    private static func withHardToGetBack() -> [FfiCleanCategory] {
        var categories = universe()
        categories[0].candidates += [
            T.candidate("nm-hard", risk: .review, size: 800 * mb, path: "/u/w/hard/node_modules", evidence: [.lastActivity(at: 0), .idleProject, .hardToRestore]),
            T.candidate("nm-edited", risk: .review, size: 200 * mb, path: "/u/w/edited/node_modules", evidence: [.notGitRepo, .editedInside]),
            T.candidate("nm-busy-hard", risk: .review, size: 5_000 * mb, path: "/u/w/unlocked/node_modules", evidence: [.workedIn, .hardToRestore]),
        ]
        categories[1].candidates += [
            T.candidate("pc-unlocked", risk: .review, size: 10 * mb, path: "/u/w/unlocked/__pycache__", evidence: [.workedIn]),
            T.candidate("pc-hard", risk: .review, size: 5 * mb, path: "/u/w/hard/__pycache__", evidence: [.lastActivity(at: 0), .jobMayNeedIt]),
            T.candidate("pc-env", risk: .review, size: 5 * mb, path: "/u/w/api/.venv", evidence: [.workedIn, .venvMarker]),
        ]
        return categories
    }

    /// The approved picture of 2026-12-26: a third line in Project Output, ticked only there or folder by folder, and Recent Projects' own
    /// click leaves out what is hard to get back in a project in use.
    private static func whatIsHardToGetBackAsksForItsOwnTick() async throws {
        let (clean, _, cleanup) = await scanned(withHardToGetBack())
        defer { cleanup() }
        let start: Set<String> = ["nm-idle", "pc-idle", "uc-1"]
        try check(clean.selection == start && review(clean).allCheck == .on, "a scan ticks none of it: \(clean.selection.sorted())")
        guard let items = BoardReviewItems(clean: clean, cardID: "out", home: "/u") else { throw CheckFailure(message: "no items") }
        try check(items.parts.map(\.title) == ["Merged or idle", "Not in git", "Hard to get back"], "three lines: \(items.parts.map(\.title))")
        try check(items.parts.map(\.figure) == [3_040, 1_500, 1_000].map { CleanCopy.bytes($0 * mb) }, "their figures: \(items.parts.map(\.figure))")
        let figures = layout(clean).cards.filter { $0.id != "user-caches" }.map(\.availableBytes)
        try check(figures == [5_540 * mb, 25_080 * mb], "it moves from Recent Projects to Project Output once idle: \(figures)")
        for _ in 1 ... 2 { clean.toggle(card: "out") }
        for _ in 1 ... 2 { BoardReview.tickAll(in: clean) }
        try check(clean.selection == start, "neither the group nor Select all takes it: \(clean.selection.sorted())")
        BoardReviewItems.toggle(items.parts[2], in: clean)
        try check(clean.selection == start.union(["nm-hard", "nm-edited"]), "its line does: \(clean.selection.sorted())")
        BoardReviewItems.toggle(items.parts[2], in: clean)
        clean.toggle(card: "recent")
        try check(clean.selection == start.union(["nm-busy", "pc-busy", "pc-unlocked", "pc-hard", "pc-env"]), "Recent Projects leaves its own out: \(clean.selection.sorted())")
        let note = {
            let basis = clean.cachedHeadroomBasis
            return SmartCleanCards.rebuildNote(for: SmartCleanCards.make(clean: clean, basis: basis).selection, basis: basis, categories: clean.categories)
        }
        clean.toggle(candidate: "pc-hard")
        try check(note() == "busy and unlocked rebuild on their next install or build.", "both come back, a virtualenv does not: \(note() ?? "none")")
        clean.toggle(candidate: "nm-busy-hard")
        try check(note() == "busy rebuilds on its next install or build.", "a project that loses more than a build brings back is not named: \(note() ?? "none")")
        for id in ["nm-busy", "pc-busy"] { clean.toggle(candidate: id) }
        try check(clean.selection.contains("nm-busy-hard") && note() == nil, "nor when it is all there is: \(note() ?? "none")")
        for id in ["nm-busy-hard", "pc-unlocked", "pc-hard"] { clean.toggle(candidate: id) }
        try check(note() == "hard rebuilds on its next install or build.", "one with a folder in each group: \(note() ?? "none")")
        clean.toggle(candidate: "nm-hard")
        try check(note() == nil, "is not named once Project Output takes the other: \(note() ?? "none")")
        try check(review(clean).rows.first { $0.id == "out" }?.pill == "Next build restores it", "the approved picture's words")
        var only = withHardToGetBack()
        for index in only.indices { only[index].candidates.removeAll { !["nm-hard", "nm-edited"].contains($0.id) } }
        let (bare, _, cleanupBare) = await scanned(only)
        defer { cleanupBare() }
        try check(review(bare).rows.map(\.pill) == ["Hard to get back"], "no build restores any of it: \(review(bare).rows.map(\.pill))")
        try check(keptPills(bare) == ["Hard to get back"], "nor does the last scan's row say so after a relaunch: \(keptPills(bare))")
    }

    /// The last scan's rows as they read after a relaunch.
    private static func keptPills(_ clean: CleanState) -> [String] {
        let saved = try? JSONEncoder().encode(clean.lastScanRecord(by: clean.selection, finishedAt: Date()))
        let read = saved.flatMap { try? JSONDecoder().decode(CleanLastScan.self, from: $0) }
        return BoardReview.kept(read?.cards ?? [], age: nil).rows.map(\.pill)
    }

    /// Only the person makes a virtualenv again, so a group of them promises no build, and the confirmation says how.
    private static func aVirtualenvIsMadeAgainByHand() async throws {
        let environment = { (id: String, evidence: [FfiEvidence]) in
            T.candidate(id, risk: evidence.isEmpty ? .safe : .review, size: 100 * mb, path: "/u/w/\(id)/.venv", evidence: [.venvMarker] + evidence)
        }
        let line = "You install these again yourself: Python environments (python3 -m venv, then pip install)."
        let (clean, _, cleanup) = await scanned([T.category("python-caches", risk: .review, candidates: [
            environment("api", []), environment("old", [.hardToRestore, .idleProject]),
        ], comesBack: .rebuild(command: "python"))])
        defer { cleanup() }
        try check(clean.selection == ["api"] && review(clean).rows.map(\.pill) == ["Review first"], "the row: \(review(clean).rows.map(\.pill))")
        try check(keptPills(clean) == ["Review first"], "and after a relaunch: \(keptPills(clean))")
        await clean.requestPreview()?.value
        try check(clean.requestMove()?.message.contains(line) == true, "the confirmation says how one comes back")
        let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        try check(SmartCleanSelectedToClean.confirmationBase(removal: removal, clean: clean).message.contains(line), "the same before the preview")
        clean.toggle(candidate: "api")
        clean.toggle(candidate: "old")
        await clean.requestPreview()?.value
        let hard = clean.requestMove()
        try check(hard?.warning?.hasSuffix(": old/.venv.") == true && hard?.message.contains(line) == false, "one with no package list is hard to get back: \(hard?.message ?? "none")")
        let (mixed, _, cleanupMixed) = await scanned()
        defer { cleanupMixed() }
        try check(keptPills(mixed).contains("Next build restores it"), "a build restores the rest of a group with one in it: \(keptPills(mixed))")
    }

    /// A tick made on a line that says nobody works there is not carried onto a folder in use, as a tick on a Safe one is not.
    private static func aRescanDropsATickOnWhatIsInUseAgain() async throws {
        let (clean, engine, cleanup) = await scanned(withHardToGetBack())
        defer { cleanup() }
        for id in ["nm-hard", "nm-edited", "nm-loose"] { clean.toggle(candidate: id) }
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.selection.isSuperset(of: ["nm-hard", "nm-edited", "nm-loose"]), "nothing changed, the ticks stay: \(clean.selection.sorted())")
        var used = withHardToGetBack()
        for index in used[0].candidates.indices where ["nm-hard", "nm-edited", "nm-loose"].contains(used[0].candidates[index].id) {
            used[0].candidates[index].evidence.removeAll { [.idleProject, .notGitRepo].contains($0) }
            used[0].candidates[index].evidence.append(.workedIn)
        }
        await engine.useCategories(used)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.selection == ["nm-idle", "pc-idle", "uc-1"], "a program works in all three: \(clean.selection.sorted())")
    }

    private static func onlyProjectsInUseFindNothing() async throws {
        var categories = universe()
        for index in categories.indices { categories[index].candidates.removeAll { !$0.id.hasSuffix("busy") } }
        let (clean, _, cleanup) = await scanned(categories)
        defer { cleanup() }
        let sheet = review(clean)
        try check(sheet.rows.map(\.id) == ["recent"] && sheet.allCheck == nil, "it is listed, with nothing for Select all: \(sheet.rows.map(\.id))")
        try check(tileBytes(clean) == 0 && clean.lastScan?.bytes == 0, "nothing found, nothing selected")
        try check(BoardResult.left(clean: clean) == nil, "a run that left only them left nothing")
    }

    /// AC7: the other screen's Clean names the folder, a worktree move names the worktree above it.
    private static func whatAnotherScreenTookLeavesTheGroups() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        let scans = await engine.requestedOptions.count
        func kept() -> UInt64 { (clean.lastScan?.cards ?? []).reduce(0) { $0 + $1.found } }
        let before = kept()
        clean.removedElsewhere(paths: ["/u/w/loose/node_modules"])
        try check(kept() < before, "the saved scan follows: \(kept()) of \(before)")
        clean.returnedElsewhere(paths: ["/u/w/loose/node_modules"])
        try check(kept() == before, "and counts it again after an Undo: \(kept()) of \(before)")
        clean.removedElsewhere(paths: ["/u/w/loose/node_modules"])
        try check(tileBytes(clean) == 5_540 * mb, "the folder is out of the figure: \(tileBytes(clean) ?? 0)")
        clean.removedElsewhere(paths: ["/u/w/idle", "/u/w/busy"])
        try check(clean.selection == ["uc-1"], "a moved worktree takes its folders' ticks: \(clean.selection.sorted())")
        try check(review(clean).rows.map(\.id) == ["user-caches", "out"], "and its folders: \(review(clean).rows.map(\.id))")
        let scansAfter = await engine.requestedOptions.count
        try check(scansAfter == scans, "with no scan")
    }

    /// Time alone makes a folder Safe, so an app left open must tick it; a tick the user cleared stays cleared.
    private static func aRescanTicksWhatBecameQuiet() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        clean.toggle(candidate: "nm-idle")
        var later = universe()
        later[0].candidates[1] = T.candidate("nm-busy", size: 20_000 * mb, path: "/u/w/busy/node_modules", evidence: [.lastActivity(at: 0)])
        later[0].candidates.append(T.candidate("nm-new", size: 100 * mb, path: "/u/w/new/node_modules", evidence: [.lastActivity(at: 0)]))
        await engine.useCategories(later)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.selection == ["nm-busy", "nm-new", "pc-idle", "uc-1"], "what became quiet, not what was cleared: \(clean.selection.sorted())")
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.selection == ["pc-idle", "uc-1"], "back in use, its tick goes: \(clean.selection.sorted())")
        // Cleared while Safe, then in use for one scan: still the user's answer. What was only in use is ticked.
        var inUse = universe()
        inUse[0].candidates[0].risk = .review
        for found in [inUse, later] {
            await engine.useCategories(found)
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            // A click on it and back while it is in use changes nothing.
            if found == inUse { for _ in 1 ... 2 { clean.toggle(candidate: "nm-idle") } }
        }
        try check(clean.selection == ["nm-busy", "nm-new", "pc-idle", "uc-1"], "in use for a while, cleared all the same: \(clean.selection.sorted())")
        // A tick by hand takes the answer back.
        clean.toggle(candidate: "nm-idle")
        for found in [inUse, later] {
            await engine.useCategories(found)
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        }
        try check(clean.selection.contains("nm-idle"), "ticked again by the user: \(clean.selection.sorted())")
    }

    /// A run takes the ticks of what it skipped too. That is not the user's answer: a scan that finds it quiet ticks it, right away or later.
    private static func whatARunSkippedIsNotCleared() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        let used = FfiRemovalOutcome.skipped(reason: .providerGuard, detail: "its project was used since the scan; scan again")
        var report = T.removal([used, .deleted, .deleted])
        report.results = [
            FfiRemovalResult(candidateId: "nm-idle", categoryId: "node-modules", path: "/u/w/idle/node_modules", sizeBytes: 3_000 * mb, outcome: used),
            FfiRemovalResult(candidateId: "pc-idle", categoryId: "python-caches", path: "/u/w/idle/__pycache__", sizeBytes: 40 * mb, outcome: .deleted),
            FfiRemovalResult(candidateId: "uc-1", categoryId: "user-caches", path: "/u/Library/Caches/uc-1", sizeBytes: 2_000 * mb, outcome: .deleted),
        ]
        await engine.answerRemoval(with: report)
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        try check(clean.selection.isEmpty && clean.clearedBuildOutput.isEmpty, "the run took the ticks: \(clean.selection.sorted())")
        var inUse = universe()
        inUse[0].candidates[0].risk = .review
        for (found, ticked) in [(universe(), true), (inUse, false), (universe(), true)] {
            await engine.useCategories(found)
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            try check(clean.selection.contains("nm-idle") == ticked, "quiet, in use, quiet again: \(clean.selection.sorted())")
        }
    }

    private static func noConfirmationSaysAVirtualenvComesBack() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let message = {
            let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
            return SmartCleanSelectedToClean.confirmationBase(removal: removal, clean: clean).message
        }
        try check(message().contains(CleanCopy.rebuildsAgain), "caches and packages do: \(message())")
        // `Select` after a clean goes by the same rule.
        let caches = T.category("python-caches", risk: .review, comesBack: .rebuild(command: "python"))
        let again = [T.candidate("cache", path: "/u/w/kit/__pycache__"), T.candidate("env", path: "/u/w/kit/.venv", evidence: [.venvMarker])]
            .filter { CleanState.isMadeAgain($0, in: caches, mode: .permanent) }
        try check(again.map(\.id) == ["cache"], "Python's own caches do, a virtualenv does not: \(again.map(\.id))")
        clean.toggle(candidate: "pc-loose")
        try check(!message().contains(CleanCopy.rebuildsAgain), "a virtualenv does not: \(message())")
        // The Projects sheet's own confirmation reads the preview.
        await clean.requestPreview()?.value
        try check(clean.preview?.items.contains { $0.candidateId == "pc-loose" } == true && clean.previewComesBackChanged, "nor in the Projects confirmation")
        clean.toggle(candidate: "pc-loose")
        await clean.requestPreview()?.value
        try check(clean.preview != nil && !clean.previewComesBackChanged, "which says so again without it")
    }

    /// The approved picture of 2026-12-27: an orange line, only when the Clean takes something hard to get back.
    private static func theConfirmationNamesWhatIsHardToGetBack() async throws {
        let (clean, _, cleanup) = await scanned(withHardToGetBack())
        defer { cleanup() }
        let scope = { BoardReviewClean.scope(removal: SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection, clean: clean) }
        let dialog = { () async -> ConfirmationCopy? in
            await clean.requestPreview()?.value
            return clean.requestMove().map { CleanCardsConfirmation.copy($0, scope: scope()) }
        }
        let size = { (megabytes: UInt64) in CleanCopy.bytes(megabytes * mb).replacingOccurrences(of: " ", with: "\u{00A0}") }
        let plain = await dialog()
        try check(plain != nil && plain?.warning == nil, "nothing hard to get back, no line: \(plain?.warning ?? "none")")
        clean.toggle(candidate: "nm-hard")
        clean.toggle(candidate: "nm-edited")
        let two = await dialog()
        try check(two?.warning == "Hard to get back (\(size(1_000))): hard and edited.", "its size and its projects, largest first: \(two?.warning ?? "none")")
        try check(two?.message.contains("Hard to get back") == false, "and nothing of it in the message: \(two?.message ?? "none")")
        let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        try check(SmartCleanSelectedToClean.confirmationBase(removal: removal, clean: clean).warning == two?.warning, "the same before the preview")
        let undo = two.map { EmptyTrashConfirmation.copy($0, scope: scope(), categories: clean.categories, endsUndo: true) }
        try check(undo?.warning == two?.warning && undo?.message != two?.message, "a sentence about the Trash keeps it")
        try check(two.map { CleanHistory.naming(nil, in: $0, trashBytes: 0, now: Date()) }?.warning == "\(two?.warning ?? "") \(CleanHistory.trashUnchecked)",
                  "and so does a Trash nobody could check")
        var boxed = two
        boxed?.tick = ConfirmationCopy.Tick(label: "Also delete 1 GB for good", note: "", startsOn: false, ids: [], title: "", message: "", confirmLabel: "Clean", rows: [])
        try check(boxed?.ticked.warning == two?.warning, "and the words behind the box that deletes your files for good")
        let item = { (name: String, bytes: UInt64) in
            T.candidate(name, risk: .review, size: bytes * mb, path: "/u/w/\(name)/node_modules", evidence: [.hardToRestore])
        }
        let many = [item("a", 1), item("b", 5), item("c", 4), item("d", 3), item("e", 2)]
        let line = SmartCleanBuildOutputCopy.hardToGetBackLine(many, categories: [T.category("node-modules", risk: .review, candidates: many)], mode: .permanent)
        try check(line == "Hard to get back (\(size(15))): b, c, d and 2 more.", "past three it counts the rest: \(line ?? "none")")
        let named = { (paths: [String]) -> String? in
            let items = paths.enumerated().map { T.candidate("n\($0.offset)", risk: .review, size: UInt64(9 - $0.offset) * mb, path: $0.element, evidence: [.hardToRestore]) }
            return SmartCleanBuildOutputCopy.hardToGetBackLine(items, categories: [T.category("node-modules", risk: .review, candidates: items)], mode: .permanent)
        }
        let gems = named(["/u/shop/vendor/bundle", "/u/blog/vendor/bundle", "/u/site/vendor"])
        try check(gems?.hasSuffix(": shop, blog and site.") == true, "Bundler's folder is inside `vendor`, which is no project: \(gems ?? "none")")
        let twins = named(["/u/work/app/node_modules", "/u/old/app/node_modules", "/u/kit/node_modules", "/u/a/old/app/node_modules"])
        try check(twins?.hasSuffix(": work/app, u/old/app, kit and 1 more.") == true, "two projects of one name are told apart: \(twins ?? "none")")
        let environments = { (paths: [String], mark: FfiEvidence) -> String? in
            let items = paths.map { T.candidate($0, risk: .review, size: mb, path: $0, evidence: [.venvMarker, mark]) }
            return SmartCleanBuildOutputCopy.hardToGetBackLine(items, categories: [T.category("python-caches", risk: .review, candidates: items)], mode: .permanent)
        }
        let alone = environments(["/u/Documents/venv", "/u/Documents/py312", "/u/notes/.venv"], .hardToRestore)
        try check(alone?.hasSuffix(": Documents/py312, Documents/venv and notes/.venv.") == true, "a virtualenv alone is not the folder around it: \(alone ?? "none")")
        let pair = environments(["/u/a/lab/venv", "/u/b/lab/venv"], .hardToRestore)
        try check(pair?.hasSuffix(": a/lab/venv and b/lab/venv.") == true, "two of one name are told apart: \(pair ?? "none")")
        let edited = environments(["/u/w/api/.venv"], .editedInside)
        try check(edited?.hasSuffix(": api.") == true, "one beside its package list is its project's: \(edited ?? "none")")
    }

    private static func rowsSayWhatCoreWentBy() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ago = { (hours: Int64) in Int64(1_800_000_000) - hours * 3_600 }
        let words = { (risk: FfiRisk, evidence: [FfiEvidence]) in
            CleanReviewPanesModel.fact(of: T.candidate("x", risk: risk, evidence: evidence), in: T.category("node-modules", risk: .review), now: now, idleDays: 7)
        }
        try check(words(.safe, [.lastActivity(at: ago(5)), .mergedBranch]) == "Merged · edited today", "a merged worktree")
        try check(words(.safe, [.lastActivity(at: ago(80))]) == "Idle for 3 days", "an idle one, within the chosen 7 days")
        try check(words(.review, [.lastActivity(at: ago(2))]) == "In use · edited today", "one in use")
        try check(words(.review, [.workedIn]) == "In use by a running program", "one a process works in")
        try check(words(.review, [.manifestModified(file: "package.json", at: ago(48)), .notGitRepo]) == "Not in git · edited 2 days ago", "one outside git")
        try check(words(.review, [.manifestModified(file: "pyproject.toml", at: ago(48)), .notGitRepo, .venvMarker]) == "Not in git · edited 2 days ago",
                  "a virtualenv outside git too")
        try check(words(.review, [.notGitRepo, .venvMarker]) == "Not in git", "with no date to give")
        try check(words(.review, []) == "Activity unknown", "one git said nothing about")
        let reasons: [([FfiEvidence], String)] = [([.idleProject, .hardToRestore], "Slow or hard to get back"),
                                                  ([.hardToRestore, .editedInside], "Files changed after install"),
                                                  ([.workedIn, .hardToRestore], "Slow or hard to get back · in use"),
                                                  ([.notGitRepo, .editedInside], "Files changed after install · not in git"),
                                                  ([.jobMayNeedIt], "A background job or command may use it")]
        for (marks, reason) in reasons {
            try check(words(.review, [.lastActivity(at: ago(900))] + marks) == reason, "why no scan ticks it: \(reason)")
        }
        try check(words(.review, [.manifestModified(file: "pyproject.toml", at: ago(900)), .workedIn, .venvMarker]) == "In use by a running program",
                  "a virtualenv a process works beside")
    }
}
