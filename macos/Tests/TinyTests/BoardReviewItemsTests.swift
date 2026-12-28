import Foundation
import TinyEngine

/// A group's items inside its row of the board's Review sheet (spec 2026-12-13-widget-board, track A; D79 to D81; AC9): a child tile opens
/// the sheet with its group open, a kept scan's rows open nothing; an open group lists its ten largest across its categories, then
/// `Show N more · <size>` for exactly the rest; what an app holds and what is report only come after, with no tick and why; an item's tick
/// moves only its own ID in the one selection; an item a process holds reads in the warning orange; the Trash lists its five largest with
/// no tick. Every engine is `FakeCleanEngine`: nothing is cleaned.
@MainActor enum BoardReviewItemsTests {
    static func run() async throws {
        try await aChildOpensItsGroupAndAKeptScanOpensNothing()
        try await tenLargestThenShowMore()
        try await reportOnlyComesLastWithNoTickAndWhy()
        try await anItemsTickMovesOnlyItsID()
        try await anItemAProcessHoldsWarns()
        try await theTrashListsItsFiveLargestWithNoTick()
        try await aGroupThatNeedsADecisionSaysWhatFollows()
        print("PASS: 7 board Review item checks (a group that needs a decision says what follows from cleaning it and no other does, a child opens its group and a kept scan opens nothing, the ten largest across categories "
              + "then Show N more for exactly the rest, report only last with no tick and why, an item's tick moves only its ID, an item a "
              + "process holds warns, the Trash's five largest with no tick)")
    }

    private typealias T = CleanTests

    // MARK: Fixtures

    /// App caches: 13 items of 1,300 down to 100 bytes (uc-0 to uc-12), uc-3 held by Slack at the scan, and an Electron cache of 650 that
    /// sorts among them; AI models: a Hugging Face model of 500 and Ollama's report-only model of 2,000; the Trash with six entries.
    private static func universe() -> [FfiCleanCategory] {
        let caches = (0..<13).map { index in
            var item = T.candidate("uc-\(index)", size: UInt64(1_300 - index * 100), path: "/u/Library/Caches/uc-\(index)")
            if index == 3 { item.inUseBy = "Slack" }
            return item
        }
        let entries: [FfiEvidence] = (0..<6).map { .trashEntry(name: "file-\($0)", bytes: UInt64(600 - $0 * 100), addedAt: nil) }
        return [
            T.category("user-caches", candidates: caches),
            T.category("electron-app-caches", candidates: [T.candidate("ea-1", size: 650, path: "/u/Library/Application Support/Cursor/CachedData")]),
            T.category("huggingface", risk: .review, candidates: [T.candidate("hf-1", risk: .review, size: 500, path: "/u/.cache/huggingface/hub/m")],
                       comesBack: .redownload),
            T.category("ollama-models", risk: .review, desktop: .reportOnly(reason: .notPerPathTrash),
                       candidates: [T.candidate("ol-1", risk: .review, size: 2_000, path: "/u/.ollama/models/llama")], comesBack: .redownload),
            T.category("trash", risk: .destructive, desktop: .emptyTrash,
                       candidates: [T.candidate("tr-1", risk: .destructive, size: 1_500, path: "/u/.Trash", evidence: entries)],
                       comesBack: .notRecoverable),
        ]
    }

    private static func scanned(_ categories: [FfiCleanCategory] = universe()) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    private static func require<Value>(_ value: Value?, _ message: String) throws -> Value {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    private static func items(_ cardID: String, in clean: CleanState) throws -> BoardReviewItems {
        try require(BoardReviewItems(clean: clean, cardID: cardID, home: "/u"), "the panel knows \(cardID)")
    }

    // MARK: Checks

    /// Spec 2026-12-24-kept-lists-and-group-reasons, AC8: each catalogue card whose pill asks for a decision has its line and no other card
    /// does; Xcode names archives only where the scan found some Clean can take; off, an open group has none.
    private static func aGroupThatNeedsADecisionSaysWhatFollows() async throws {
        let decides: Set<String> = ["Review first", "Your files", "Large downloads", "Can’t undo", "In use · not counted"]
        SandboxAndWebCachesSwitch.override = true
        defer { SandboxAndWebCachesSwitch.override = nil }
        let entries = CleanCatalog.smartCards(projectsOn: false) + CleanCatalog.smartCards(projectsOn: true)
        for entry in entries {
            let after = CleanCopy.afterCleaning(entry.card, categories: [])
            try check((after != nil) == decides.contains(entry.card.pill), "\(entry.card.id), \(entry.card.pill): \(after ?? "no line")")
        }
        try check(entries.contains { $0.card.id == "group-caches" }, "the shared caches' group is among them")
        let output = try require(entries.first { $0.card.id == CleanCatalog.recentProjectsID }?.card, "Recent Projects")
        try check(CleanCopy.afterCleaning(output, categories: []) == CleanCopy.reviewProjectComesBack, "projects in use say how their build output comes back")
        let xcode = try require(CleanCatalog.smartCards.first { $0.card.id == "xc" }?.card, "the Xcode card")
        func line(_ found: String...) -> String? {
            let empty = T.category(CleanCopy.xcodeArchivesID, risk: .review)
            return CleanCopy.afterCleaning(xcode, categories: [empty] + found.map { T.category($0, risk: .review, candidates: [T.candidate("\($0)-1")]) })
        }
        try check(line("xcode-devicesupport") == CleanCopy.afterXcodeRest, "no archive found, none named: \(line("xcode-devicesupport") ?? "nil")")
        try check(line(CleanCopy.xcodeArchivesID) == CleanCopy.reviewArchivesLost, "an archive cannot be made again")
        try check(line("simulator-runtimes") == CleanCopy.afterRuntimes, "a simulator system comes back only by hand")
        try check(line("simulator-devices") == CleanCopy.afterSimulators, "a deleted simulator's data is gone")
        try check(line("xcode-derived", CleanCopy.xcodeArchivesID) == "\(CleanCopy.reviewXcodeRebuilds) \(CleanCopy.reviewArchivesLost)",
                  "build files are named only where some were found")
        let reported = T.category(CleanCopy.xcodeArchivesID, risk: .review, desktop: .reportOnly(reason: .notPerPathTrash), candidates: [T.candidate("archive-1")])
        let derived = T.category("xcode-derived", risk: .review, candidates: [T.candidate("derived-1")])
        try check(CleanCopy.afterCleaning(xcode, categories: [derived, reported]) == CleanCopy.reviewXcodeRebuilds,
                  "archives Clean only reports are not said to be lost")
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        GroupReasonsSwitch.override = true
        defer { GroupReasonsSwitch.override = nil }
        let trash = try items("trash", in: clean), caches = try items("user-caches", in: clean)
        try check(trash.after == CleanCopy.afterTrash, "the Trash says it is for good")
        try check(caches.after == nil, "caches that rebuild themselves say nothing")
        GroupReasonsSwitch.override = false
        let off = try items("trash", in: clean)
        try check(off.after == nil, "off, no line")
        GroupReasonsSwitch.override = true
        let environment = T.category("python-caches", risk: .review, candidates: [T.candidate("env", risk: .review, evidence: [.venvMarker])])
        try check(CleanCopy.afterCleaning(output, categories: [environment]) == CleanCopy.afterVirtualenvs, "environments alone: no build brings them back")
        let unlocked = T.category("node-modules", risk: .review, candidates: [T.candidate("nm", risk: .review, evidence: [.workedIn, .hardToRestore])])
        try check(CleanCopy.afterCleaning(output, categories: [unlocked]) == nil, "nor what is hard to get back, which says so itself")
        for (busyEnvironment, line) in [(false, CleanCopy.reviewProjectComesBack),
                                        (true, "\(CleanCopy.reviewProjectComesBack) \(CleanCopy.afterVirtualenvs)")] {
            let (projects, end) = await scanned([
                T.category("node-modules", risk: .review, candidates: [T.candidate("nm-busy", risk: .review, path: "/u/w/busy/node_modules", evidence: [.workedIn])],
                           comesBack: .rebuild(command: "npm install")),
                T.category("python-caches", risk: .review, candidates: [
                    T.candidate("env", risk: .review, path: "/u/w/api/.venv", evidence: busyEnvironment ? [.venvMarker] : [.venvMarker, .notGitRepo]),
                ], comesBack: .rebuild(command: "python")),
            ])
            defer { end() }
            let recent = try items(CleanCatalog.recentProjectsID, in: projects)
            try check(recent.after == line, "an environment is named only in the group that holds it: \(recent.after ?? "nil")")
        }
        try await projectOutputsLineGoesByItsPill()
    }

    /// Project Output has the line only while its pill reads `Review first`: both leave out what the person keeps.
    private static func projectOutputsLineGoesByItsPill() async throws {
        let packages = T.category("node-modules", risk: .review, candidates: [T.candidate("nm", path: "/u/w/web/node_modules", evidence: [.lastActivity(at: 0)])],
                                  comesBack: .rebuild(command: "npm install"))
        let listed = T.candidate("api", path: "/u/w/api/.venv", evidence: [.venvMarker, .lastActivity(at: 0)])
        let unlisted = T.candidate("lab", risk: .review, path: "/u/w/lab/venv", evidence: [.venvMarker, .idleProject, .hardToRestore])
        let environments = { (items: [FfiCleanCandidate]) in
            T.category("python-caches", risk: .review, candidates: items, comesBack: .rebuild(command: "python"))
        }
        let cases: [(name: String, found: [FfiCleanCategory], keeps: String?, pill: String, line: String?)] = [
            ("environments alone", [environments([listed])], nil, "Review first", CleanCopy.afterVirtualenvs),
            ("beside what a build restores", [packages, environments([listed])], nil, "Next build restores it", nil),
            ("with no package list", [environments([unlisted])], nil, "Hard to get back", nil),
            ("beside one the person keeps", [environments([listed, unlisted])], "/u/w/api", "Hard to get back", nil),
        ]
        for one in cases {
            let (clean, engine, _, cleanup) = T.make()
            defer { cleanup() }
            await engine.useCategories(one.found)
            if let path = one.keeps { await engine.configure { $0.addRule(path) } }
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            try check(clean.protection.heldIDs == (one.keeps == nil ? [] : ["api"]), "\(one.name): held \(clean.protection.heldIDs.sorted())")
            let pill = BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent).rows.first { $0.id == CleanCatalog.projectOutputID }?.pill
            let after = try items(CleanCatalog.projectOutputID, in: clean).after
            try check(pill == one.pill && after == one.line, "\(one.name): \(pill ?? "no row"), \(after ?? "no line")")
        }
    }

    /// D79: a child tile's focus opens its own group; the arrow and More open none; a kept scan's rows have no items to open.
    private static func aChildOpensItsGroupAndAKeptScanOpensNothing() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let review = BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent)
        try check(review.opened(by: .group("user-caches")) == "user-caches", "a child opens its group")
        try check(review.opened(by: .top) == nil, "the arrow opens no group")
        try check(review.opened(by: .group("no-such-group")) == nil, "an unknown group opens nothing")
        let kept = BoardReview.kept([CleanLastScan.Card(id: "user-caches", found: 1_000, ticked: 0)], age: nil)
        try check(kept.rows.allSatisfy { !$0.discloses } && kept.opened(by: .group("user-caches")) == nil,
                  "a kept scan's rows have no items to open")
    }

    /// D81: the ten largest across the group's categories, then `Show 4 more · <size>` naming exactly the rest; expanded lists all.
    private static func tenLargestThenShowMore() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let caches = try items("user-caches", in: clean)
        let shown = caches.shown(expanded: false)
        try check(shown.count == BoardReviewItems.limit, "ten before Show more: \(shown.count)")
        try check(shown.map(\.bytes) == [1_300, 1_200, 1_100, 1_000, 900, 800, 700, 650, 600, 500],
                  "largest first across App caches and the Electron cache: \(shown.map(\.bytes))")
        let rest = caches.items.dropFirst(BoardReviewItems.limit)
        let restBytes = rest.reduce(UInt64(0)) { $0 + $1.bytes }
        try check(rest.map(\.bytes) == [400, 300, 200, 100] && caches.more == "Show 4 more · \(CleanFigure.amount(restBytes, mark: .exact))",
                  "Show more names exactly the four smallest: \(caches.more ?? "nil")")
        try check(caches.shown(expanded: true).count == caches.items.count, "Show more lists every item")
        let models = try items("models", in: clean)
        try check(models.more == nil, "a group of ten or fewer has no Show more")
    }

    /// Build line: what Clean can take first, what is report only after it however large, with no tick and the panel's reason.
    private static func reportOnlyComesLastWithNoTickAndWhy() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let models = try items("models", in: clean)
        try check(models.items.map(\.id) == ["hf-1", "ol-1"], "the tickable model before Ollama's larger report-only one: \(models.items.map(\.id))")
        try check(models.items[0].tickable && !models.items[1].tickable, "Ollama's model has no tick")
        try check(models.showsTool, "a group of several categories names each line's tool")
        let notes = models.notes(expanded: false)
        try check(!notes.isEmpty && Set(notes).count == notes.count, "why it has no tick, once: \(notes)")
    }

    /// An item's tick moves only its own ID in the one selection (the panel's rule); a report-only item's does nothing.
    private static func anItemsTickMovesOnlyItsID() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let caches = try items("user-caches", in: clean)
        let first = try require(caches.items.first, "an item")
        let before = clean.selection
        BoardReviewItems.toggle(first, in: clean)
        try check(clean.selection.symmetricDifference(before) == [first.id], "only its ID moved")
        BoardReviewItems.toggle(first, in: clean)
        try check(clean.selection == before, "a second tick puts it back")
        let models = try items("models", in: clean)
        let reportOnly = models.items[1]
        let modelsBefore = clean.selection
        BoardReviewItems.toggle(reportOnly, in: clean)
        try check(clean.selection == modelsBefore, "a report-only item's tick does nothing")
    }

    /// An item a process had open at the scan reads in the warning orange; the others do not.
    private static func anItemAProcessHoldsWarns() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let caches = try items("user-caches", in: clean)
        try check(caches.items.filter(\.warns).map(\.id) == ["uc-3"], "only Slack's item warns: \(caches.items.filter(\.warns).map(\.id))")
    }

    /// RP10: the Trash lists its five largest and the rest in one line, with no tick: it empties whole.
    private static func theTrashListsItsFiveLargestWithNoTick() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        // A Trash core listed no entries for (only Finder's own files, or unreadable) still offers no tick on its one row.
        let (bare, bareCleanup) = await scanned([T.category("trash", risk: .destructive, desktop: .emptyTrash,
                                                            candidates: [T.candidate("tr-1", risk: .destructive, size: 1_500, path: "/u/.Trash")],
                                                            comesBack: .notRecoverable)])
        defer { bareCleanup() }
        let bareTrash = try items("trash", in: bare)
        try check(bareTrash.trash == nil && !bareTrash.items.isEmpty && bareTrash.items.allSatisfy { !$0.tickable },
                  "a Trash with no listed entries has no item tick")
        let trash = try require(try items("trash", in: clean).trash, "the Trash's contents")
        try check(trash.largest.map { $0.name } == ["file-0", "file-1", "file-2", "file-3", "file-4"], "its five largest: \(trash.largest.map { $0.name })")
        try check(trash.rest == "1 more item", "the rest in one line: \(trash.rest ?? "nil")")
    }
}
