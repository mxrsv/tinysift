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
        try await anAppsCacheIsCalledByTheApp()
        try await cachesNoAppClaimsKeepTheirNames()
        print("PASS: 9 board Review item checks (an app's cache is called by its app with where it goes said once for the group, a cache no app claims keeps its name, a group that needs a decision says what follows from cleaning it and no other does, a child opens its group and a kept scan opens nothing, the ten largest across categories "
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
    /// does; Xcode names archives only where the scan found some Clean can take.
    private static func aGroupThatNeedsADecisionSaysWhatFollows() async throws {
        let decides: Set<String> = ["Review first", "Your files", "Large downloads", "Can’t undo", "In use · not counted"]
        let entries = CleanCatalog.smartCards(projectsOn: false) + CleanCatalog.smartCards(projectsOn: true)
        for entry in entries {
            let after = CleanCopy.afterCleaning(entry.card, categories: [])
            // A simulator system downloads again, by hand only.
            try check((after != nil) == (decides.contains(entry.card.pill) || entry.card.id == FoundMore.simulatorsID), "\(entry.card.id), \(entry.card.pill): \(after ?? "no line")")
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
        let trash = try items("trash", in: clean), caches = try items("user-caches", in: clean)
        try check(trash.after == CleanCopy.afterTrash, "the Trash says it is for good")
        try check(caches.after == nil, "caches that rebuild themselves say nothing")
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
        try check(models.items.allSatisfy { $0.face.note.hasPrefix($0.row.tool ?? "?") }, "a group of several categories names each line's tool: \(models.items.map(\.face.note))")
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

    /// D367: a cache is called by the app it belongs to; where all of them go is said on the group's line, once; the folder tells two of one app
    /// apart, and the path is the tooltip. VoiceOver keeps what the eye reads elsewhere.
    private static func anAppsCacheIsCalledByTheApp() async throws {
        let now = Int64(Date().timeIntervalSince1970), day: Int64 = 86_400
        func cache(_ id: String, _ size: UInt64, _ path: String, _ app: String, _ days: Int64) -> FfiCleanCandidate {
            T.candidate(id, size: size, path: "/u/Library/\(path)", evidence: [.owningApp(name: app), .modified(at: now - days * day)])
        }
        var held = cache("held", 40, "Caches/com.acme.chat", "Chat", 0)
        held.inUseBy = "tail"
        let (clean, cleanup) = await scanned([
            T.category("user-caches", candidates: [
                cache("music", 900, "Caches/com.acme.music", "Music Box", 0), cache("paint", 800, "Caches/com.acme.paint", "Paint", 12),
                cache("paint-beta", 700, "Caches/com.acme.paint.beta", "Paint", 1), held,
                cache("headless", 30, "Caches/Google/Chrome-headless", "Google Chrome", 3)]),
            // Core names no owner here: the folder is the app's own.
            T.category("electron-app-caches", risk: .review, candidates: [("code-1", 300, "Code/CachedData"), ("code-2", 200, "Code/GPUCache"), ("slack", 100, "Slack/Cache")].map {
                T.candidate($0.0, size: $0.1, path: "/u/Library/Application Support/\($0.2)", evidence: [.modified(at: now)])
            }),
        ])
        defer { cleanup() }
        clean.setTrashesRebuilt(false)
        let caches = try items("user-caches", in: clean)
        let faces = Dictionary(uniqueKeysWithValues: caches.items.map { ($0.id, $0.face) })
        try check(caches.listsApps && caches.items.map(\.face.title) == ["Music Box", "Paint", "Paint", "Visual Studio Code", "Slack", "Chat", "Headless Chrome leftovers"],
                  "each row is its app: \(caches.items.map(\.face.title))")
        try check(faces["music"]?.note == "Today" && faces["paint"]?.note == "com.acme.paint · 12 days ago" && faces["paint-beta"]?.note == "com.acme.paint.beta · Yesterday",
                  "its age, and its folder where two share a name: \(faces.values.map(\.note))")
        try check(faces["slack"]?.note == "Today" && faces["headless"]?.note == "From finished background runs · 3 days ago" && faces["headless"]?.app?.name == "Google Chrome",
                  "an app's own folder is claimed, and leftovers are not called by the browser that is open: \(String(describing: faces["headless"]))")
        try check(faces["code-1"]?.note == "2 items" && faces["held"]?.note == "In use by tail · Today", "one row per app, and why one is not plain: \(faces.values.map(\.note))")
        try check(faces["music"]?.tip == "~/Library/Caches/com.acme.music" && faces["music"]?.spoken == "Deleted for good · Modified today",
                  "the path is the tooltip: \(String(describing: faces["music"]))")
        try check(faces["code-1"]?.app?.bundleIDs == ["com.microsoft.VSCode"] && faces["paint"]?.app?.bundleIDs.first == "com.acme.paint", "what finds its icon")
        let row = try require(BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent).rows.first { $0.id == "user-caches" }, "App Caches")
        try check(row.route == .forGood && row.note == "Rebuilds itself · deleted for good" && row.about != nil, "the group says where they go: \(row.note)")
        clean.setTrashesRebuilt(true)
        let moved = try require(BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent).rows.first { $0.id == "user-caches" }, "App Caches")
        try check(moved.note == "Rebuilds itself · moves to the Trash", "and follows the setting: \(moved.note)")
        // Items that part ways each say their own.
        let split = BoardReviewItems.faces(caches.items.prefix(2).enumerated().map { index, item in
            (item.id, item.row, .init(owner: "App \(index)", folder: "f", route: index == 0 ? .forGood : .trash))
        }, route: nil, known: true, home: "/u")
        try check(Set(split.values.map(\.note)) == ["Deleted for good", "To Trash"], "\(split.values.map(\.note))")
        // An item with no tick is not said to go anywhere.
        let kept = BoardReviewItems.faces([(caches.items[0].id, caches.items[0].row, .init(owner: "Paint", folder: "f", fact: "Kept", route: nil))], route: nil, known: true, home: "/u")
        try check(kept.values.map(\.spoken) == ["Kept"] && kept.values.map(\.note) == ["Kept"], "\(kept.values.map(\.spoken))")
        let twins = BoardReviewItems.faces(["Code Cache", "Partitions/notion/Code Cache"].map { name in
            (name, .init(id: name, name: name, fact: "Kept", folder: nil, size: "1 MB", path: "/u/Library/Application Support/Notion/\(name)", showsCheckbox: false,
                         icon: caches.items[0].row.icon), .init(owner: "Notion", folder: "Notion", fact: "Kept", route: nil))
        }, route: nil, known: true, home: "/u")
        try check(twins["Code Cache"]?.note == "Kept · Code Cache" && twins["Partitions/notion/Code Cache"]?.note == "Kept · Partitions/notion/Code Cache", "two rows in one app's folder: \(twins.values.map(\.note))")
        let shared = BoardReviewItems.Owner(name: "Paint", folders: ["group.com.acme.paint"])
        try check(shared.bundleIDs == ["group.com.acme.paint", "com.acme.paint"], "a shared folder's app: \(shared.bundleIDs)")
    }

    /// The group's name says that no app claims them, so no row repeats it, and nothing is guessed from a folder's name.
    private static func cachesNoAppClaimsKeepTheirNames() async throws {
        let (clean, cleanup) = await scanned([T.category("user-caches", candidates: [
            T.candidate("known", size: 900, path: "/u/Library/Caches/com.acme.music", evidence: [.owningApp(name: "Music Box")]),
            T.candidate("old", size: 500, path: "/u/Library/Caches/com.old.helper", evidence: [.owningAppUnknown, .modified(at: 0)]),
        ])])
        defer { cleanup() }
        let unknown = try items(FoundMore.unknownID, in: clean)
        let face = try require(unknown.items.first?.face, "the cache")
        try check(unknown.items.count == 1 && face.title == "com.old.helper" && !face.note.contains("claims") && !face.note.contains("Trash"), "\(face)")
        try check(face.spoken.contains("To Trash"), "VoiceOver says where it goes: \(face.spoken)")
        let review = BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent)
        let ready = try require(review.rows.first { $0.id == "user-caches" }, "App Caches"), rest = try require(review.rows.first { $0.id == FoundMore.unknownID }, "unknown")
        try check(!ready.saysAbout && ready.about != nil && rest.saysAbout, "only a group a scan leaves to you says what it is")
        try check(rest.note == "Review first · moves to the Trash · TinySift can’t tell which app they belong to", rest.note)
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
