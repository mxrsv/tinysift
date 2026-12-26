import Foundation
import TinyEngine

/// Caches of sandboxed and Chromium-based apps on the Smart Clean sheet (spec 2026-12-25-sandbox-chromium-caches). Fakes only: no
/// container is read and nothing is cleaned.
@MainActor enum SandboxAndWebCachesTests {
    static func run() async throws {
        SandboxAndWebCachesSwitch.override = true
        defer { SandboxAndWebCachesSwitch.override = nil }
        try theSwitchAddsItsCategoriesAndNothingElse()
        try await containersAreAskedForOnlyWithFullDiskAccess()
        try await aScanWithoutAccessSaysSoAndOffersTheWay()
        try await onlyAppCachesAreTickedByAScan()
        try await anAppIsOneRowAndItsTickTakesItsParts()
        try theAppAndItsFolderAreReadFromThePath()
        try await aGroupWhoseAppsWereLeftOutNeverSaysNothing()
        print("PASS: 7 sandboxed and web app cache checks (the switch adds its categories and nothing else, containers read only with Full Disk "
              + "Access, a scan without it says so and offers the way, shared and offline data never ticked by a scan, one row and one tick per "
              + "app, names and folders from the path, a group whose apps were left out never said to hold nothing)")
    }

    private typealias T = CleanTests
    private typealias C = CleanCatalog
    private static let added: Set<String> = ["sandbox-caches", "group-caches", "app-offline-data"]
    private static let library = "/u/Library"

    private static func universe() -> [FfiCleanCategory] {
        let word: [FfiEvidence] = [.owningApp(name: "Microsoft Word")]
        let caches = "\(library)/Containers/com.microsoft.Word/Data/Library/Caches"
        return [
            T.category("sandbox-caches", risk: .review, candidates: [
                T.candidate("sb-1", risk: .review, size: 500, path: "\(caches)/a", evidence: word),
                T.candidate("sb-2", risk: .review, size: 300, path: "\(caches)/b", evidence: word),
                T.candidate("sb-3", risk: .review, size: 90, path: "\(caches)/c", evidence: word + [.sensitive(reason: "private")]),
            ]),
            T.category("electron-app-caches", risk: .review, candidates: [
                T.candidate("ea-1", risk: .review, size: 200, path: "\(library)/Application Support/Notion/Partitions/notion/Cache")]),
            T.category("group-caches", risk: .review, candidates: [
                T.candidate("gc-1", risk: .review, size: 50, path: "\(library)/Group Containers/group.net.acme/Library/Caches/a")]),
            T.category("app-offline-data", risk: .review, candidates: [
                T.candidate("oa-1", risk: .review, size: 70, path: "\(library)/Application Support/Notion/Service Worker/CacheStorage")],
                       comesBack: .trashOnly),
        ]
    }

    private static func scanned(readable: Bool, _ categories: [FfiCleanCategory] = universe()) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        clean.readsContainers = { readable }
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func review(_ clean: CleanState, readable: Bool) -> BoardReview {
        BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent, containersReadable: readable)
    }

    private static func theSwitchAddsItsCategoriesAndNothingElse() throws {
        let on = C.offeredIDs
        try check(C.card(containing: "sandbox-caches")?.id == "user-caches", "sandboxed apps join App Caches")
        try check(C.card(containing: "group-caches")?.pill == "Review first" && C.card(containing: "app-offline-data")?.pill == "Your files"
                  && C.screen(of: "app-offline-data") == .filesTrash, "the two groups that need a look have their own cards")
        try check(added.allSatisfy { C.plainNames[$0] != nil && CleanCardsAdapter.toolLabels[$0] != nil }, "each has its names")
        try check(["group-caches", "app-offline-data"].allSatisfy { C.cardNames[$0] != nil && SmartCleanGroupSymbol.symbols[$0] != nil }, "and a symbol")
        SandboxAndWebCachesSwitch.override = false
        defer { SandboxAndWebCachesSwitch.override = true }
        try check(Set(on).subtracting(C.offeredIDs) == added && Set(C.offeredIDs).isSubset(of: on) && Set(on).count == on.count, "only these are added")
        try check(CleanState.validatedScanIDs(["sandbox-caches"]) == nil, "a release never names them")
    }

    private static func containersAreAskedForOnlyWithFullDiskAccess() async throws {
        for readable in [false, true] {
            let (_, engine, cleanup) = await scanned(readable: readable)
            defer { cleanup() }
            let options = await engine.requestedOptions
            try check(!options.isEmpty && options.allSatisfy { $0.appContainers == readable && $0.webAppProfiles }, "access \(readable): \(options)")
        }
        SandboxAndWebCachesSwitch.override = false
        defer { SandboxAndWebCachesSwitch.override = true }
        let (clean, engine, cleanup) = await scanned(readable: true, [T.category("user-caches", candidates: [T.candidate("uc-1")])])
        defer { cleanup() }
        let options = await engine.requestedOptions
        try check(!options.isEmpty && options.allSatisfy { !$0.appContainers && !$0.webAppProfiles }, "a release asks for neither")
        try check(!clean.containersLeftOut && review(clean, readable: false).rows.allSatisfy { $0.sandboxed == nil }, "and says nothing")
    }

    private static func aScanWithoutAccessSaysSoAndOffersTheWay() async throws {
        let caches = T.category("user-caches", candidates: [T.candidate("uc-1", path: "/c/uc-1")])
        let (clean, _, cleanup) = await scanned(readable: false, [caches])
        defer { cleanup() }
        let blocked = review(clean, readable: false).rows.first { $0.id == "user-caches" }
        try check(blocked?.sandboxed == .allowAccess && blocked?.heldOnly == false && blocked?.check == .on, "the group keeps its tick: \(String(describing: blocked))")
        try check(review(clean, readable: true).rows.first?.sandboxed == .scan, "allowed since: the line scans what was left out")
        // A scan of another place says nothing new about the containers; one that reads them drops the line.
        await clean.scan(categoryIDs: ["user-logs"])?.value
        try check(clean.containersLeftOut, "an unrelated scan keeps the line")
        clean.readsContainers = { true }
        await clean.scan(categoryIDs: SandboxAndWebCaches.containerIDs)?.value
        try check(!clean.containersLeftOut && review(clean, readable: true).rows.allSatisfy { $0.sandboxed == nil }, "read: no line")

        let (empty, _, done) = await scanned(readable: false, [T.category("user-caches")])
        defer { done() }
        let sheet = review(empty, readable: false)
        try check(sheet.body == .groups && sheet.rows.map(\.id) == ["user-caches"] && sheet.rows[0].heldOnly && sheet.rows[0].check == .off
                  && sheet.rows[0].heldOnlyReason == SandboxedAppsLine.onlyReason && !sheet.empty.contains { $0.id == "user-caches" }
                  && !sheet.emptySections.contains { $0.groups.contains { $0.id == "user-caches" } } && !sheet.canClean,
                  "with nothing else found the group still says what was not read: \(sheet.rows)")
        GroupReasonsSwitch.override = true
        defer { GroupReasonsSwitch.override = nil }
        let caption = C.card(containing: "sandbox-caches")?.caption
        try check(caption != nil && review(empty, readable: false).rows.first?.about == caption, "and what it is")
    }

    private static func aGroupWhoseAppsWereLeftOutNeverSaysNothing() async throws {
        let unread = FfiRefusedPath(path: "\(library)/Group Containers/group.net.acme/Library/Caches", reason: "it could not be read (denied)")
        let locks = ["Notion", "Lark", "Deck"].map { FfiRefusedPath(path: "\(library)/Application Support/\($0)", reason: "it is open on Other-Mac.local") }
        let found = [T.category("group-caches", refused: [unread, unread]), T.category("app-offline-data", refused: locks), T.category("user-logs")]
        let (clean, _, done) = await scanned(readable: true, found)
        defer { done() }
        let sheet = review(clean, readable: true)
        let reasons = Dictionary(uniqueKeysWithValues: (sheet.gap?.groups ?? []).map { ($0.id, $0.cause.reason) })
        try check(reasons == ["group-caches": "Could not check group.net.acme", "app-offline-data": "Could not check Deck, Lark and 1 more"],
                  "each names what it left out, once: \(reasons)")
        try check(sheet.gap?.accessHelps == false && sheet.gap?.heldOnly == false, "Full Disk Access is on, and there is no app to quit")
        let quiet = Set(sheet.emptySections.flatMap(\.groups).map(\.id))
        try check(quiet.isDisjoint(with: reasons.keys) && quiet.contains("logs"), "only what was read is said to hold nothing: \(quiet)")
        try check(SandboxAndWebCaches.couldNotCheck(["Lark", "Notion"]) == "Could not check Lark and Notion", "two are both named")
        var kept = found[1]
        kept.candidates = [T.candidate("oa-1", risk: .review, size: 70, path: "\(library)/Application Support/Figma/Service Worker/CacheStorage")]
        try check(SmartCleanCards.emptyReason([kept], heldBy: nil, gone: []) == .leftOut(["Deck", "Lark", "Notion"]),
                  "nor nothing to clean, when all it has is Kept")
        SandboxAndWebCachesSwitch.override = false
        defer { SandboxAndWebCachesSwitch.override = true }
        try check(SandboxAndWebCaches.leftOut(found).isEmpty && SmartCleanCards.emptyReason([kept], heldBy: nil, gone: []) == .nothingToClean,
                  "a release reads as before")
    }

    private static func onlyAppCachesAreTickedByAScan() async throws {
        let (clean, _, cleanup) = await scanned(readable: true)
        defer { cleanup() }
        try check(clean.selection == ["sb-1", "sb-2", "ea-1"], "never what is shared, saved offline or looks private: \(clean.selection)")
    }

    private static func anAppIsOneRowAndItsTickTakesItsParts() async throws {
        let (clean, _, cleanup) = await scanned(readable: true)
        defer { cleanup() }
        guard let items = BoardReviewItems(clean: clean, cardID: "user-caches", home: "/u")?.items else { throw CheckFailure(message: "App Caches opens") }
        try check(items.map(\.ids) == [["sb-1", "sb-2"], ["ea-1"], ["sb-3"]], "one row per app, the private item apart: \(items.map(\.ids))")
        let word = items[0]
        try check(word.row.name == "Microsoft Word" && word.bytes == 800 && word.row.path == "\(library)/Containers/com.microsoft.Word/Data/Library/Caches"
                  && word.keep == .none && items[1].row.name == "Notion" && items[1].keep != .none, "its name, size and folder: \(word)")
        try check(word.mark(clean.selection) == .on, "ticked by the scan")
        clean.setTicks(of: ["sb-1"], to: [])
        try check(word.mark(clean.selection) == .mixed, "part of it")
        BoardReviewItems.toggle(word, in: clean)
        try check(word.mark(clean.selection) == .off && clean.selection == ["ea-1"], "a click clears every part and nothing else")
        BoardReviewItems.toggle(word, in: clean)
        try check(clean.selection == ["sb-1", "sb-2", "ea-1"], "and the next takes them all")
        SandboxAndWebCachesSwitch.override = false
        defer { SandboxAndWebCachesSwitch.override = true }
        let released = BoardReviewItems(clean: clean, cardID: "user-caches", home: "/u")?.items
        try check(released?.map(\.ids) == [["ea-1"]] && released?.first?.row.name != "Notion", "a release lists folders as before")
    }

    private static func theAppAndItsFolderAreReadFromThePath() throws {
        func app(_ path: String, _ category: String) -> String? { SandboxAndWebCaches.app(of: T.candidate("x", path: path), in: category)?.name }
        let tasks = ["com.a.Tasks.Widget", "com.a.Tasks.Share", "com.b.Tasks", "com.a.TasksPro", "com.a.Tasks"].compactMap {
            SandboxAndWebCaches.app(of: T.candidate("x", path: "\(library)/Containers/\($0)/Data/Library/Caches/c", evidence: [.owningApp(name: "Tasks")]),
                                    in: "sandbox-caches")
        }
        var shared = T.category("group-caches")
        shared.held = [FfiHeldCache(path: "\(library)/Group Containers/group.net.acme/Library/Caches/a", process: "Acme", sizeBytes: 5)]
        try check(SmartCleanHeldCaches.withoutHeld([shared]).map(\.status) == [.appRunning(app: "Acme")],
                  "a group an open app holds whole says so, never that nothing was found")
        try check(tasks.map { $0.row(among: tasks).folder } == ["com.a.Tasks", "com.a.Tasks", "com.b.Tasks", "com.a.TasksPro", "com.a.Tasks"],
                  "an extension joins its app's row in any order, and another app of the same name does not")
        try check(app("\(library)/Application Support/Figma/DesktopProfile/v38/Cache", "electron-app-caches") == "Figma", "the app's data folder")
        try check(app("\(library)/Group Containers/group.net.acme/Library/Caches/a", "group-caches") == "group.net.acme", "the group's name")
        try check(app("\(library)/Caches/Figma", "user-caches") == nil && app("/tmp/a", "electron-app-caches") == nil, "nothing else is grouped")
        try check(SandboxAndWebCaches.commonFolder(["/a/b/c", "/a/b/d/e"]) == "/a/b" && SandboxAndWebCaches.commonFolder(["/a/b"]) == "/a/b"
                  && SandboxAndWebCaches.commonFolder(["/a/bc", "/a/bd"]) == "/a" && SandboxAndWebCaches.commonFolder([]) == nil, "whole folder names only")
    }
}
