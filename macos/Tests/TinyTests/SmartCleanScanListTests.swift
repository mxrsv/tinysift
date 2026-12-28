import Foundation
import TinyEngine

/// The groups of a running Smart Clean scan (spec 2026-12-13-widget-board, D280, D281): each one's state from core's places, the tile's
/// click, and Scan Again over the last scan's groups. Every engine is `FakeCleanEngine`: nothing is cleaned.
@MainActor enum SmartCleanScanListTests {
    static func run() async throws {
        defer { SmartCleanScanListSwitch.override = nil }
        SmartCleanScanListSwitch.override = true
        try aGroupHasAFigureOnlyOnceEveryPlaceIsRead()
        try doneIsNeverCalledEmptyWithoutProof()
        try theOrderHoldsStillAndFiguresAddUp()
        try sharedProjectsAreOneRow()
        try aLateUpdateTakesNothingBack()
        try theTileOpensTheListAndStopStaysStop()
        try await theSheetListsAFirstScan()
        try await scanAgainKeepsTheGroups()
        try aRunningCleanListsItsGroups()
        try theTileOpensTheRunsList()
        print("PASS: 10 Smart Clean scan list checks (figures only for finished groups, done is not called empty without proof, a fixed order whose "
              + "figures add up, projects as one row, late updates, the tile's click and Stop, a first scan's sheet, Scan Again's line, a running Clean's groups and its tile)")
    }

    private typealias List = SmartCleanScanList

    /// Core's places for `order`; the first `read.count` are read.
    private static func places(_ order: [String], read: [(UInt64, Bool)]) -> [FfiScanPlace] {
        order.enumerated().map { index, id in
            FfiScanPlace(category: id, foundBytes: index < read.count ? read[index].0 : nil, more: index < read.count && read[index].1,
                         upperBound: false)
        }
    }

    private static func list(_ order: [String], read: [(UInt64, Bool)], projectsOn: Bool = true) -> List {
        List(places: places(order, read: read), entries: CleanCatalog.smartCards(projectsOn: projectsOn))
    }

    private static func state(_ id: String, in list: List) -> List.State? { list.rows.first { $0.id == id }?.state }

    /// Logs is user-logs, agent-logs and crash-reports: core reads Homebrew's between them.
    private static let order = ["user-logs", "homebrew", "agent-logs", "crash-reports", "trash"]

    private static func aGroupHasAFigureOnlyOnceEveryPlaceIsRead() throws {
        let start = list(order, read: [])
        try check(state("logs", in: start) == .scanning && state("homebrew", in: start) == .waiting && start.currentID == "logs",
                  "the first place's group is being checked, the rest wait: \(start.rows)")
        let away = list(order, read: [(500, false)])
        try check(state("logs", in: away) == .partly(done: 1, total: 3) && state("homebrew", in: away) == .scanning,
                  "core went on: Logs is partly read: \(away.rows)")
        try check(away.rows.first { $0.id == "logs" }?.words == "1 of 3 places checked" && away.figure == nil && away.foundBytes == 0,
                  "and shows no amount, on its row or in the total")
        let done = list(order, read: [(500_000_000, false), (0, false), (250_000_000, false), (0, false)])
        try check(state("logs", in: done) == .found(750_000_000, .exact) && done.foundBytes == 750_000_000, "all three read: their sum")
        try check(state("trash", in: done) == .scanning && done.currentID == "trash", "the last group is being checked")
        let ended = list(order, read: Array(repeating: (1, false), count: 5))
        try check(ended.currentID == nil, "nothing is being checked once every place is read")
    }

    private static func doneIsNeverCalledEmptyWithoutProof() throws {
        let made = list(["homebrew", "trash", "vscode", "jetbrains"], read: [(0, false), (0, true), (9_000_000, false), (0, true)])
        try check(state("homebrew", in: made) == .nothing && made.rows.first?.words == "Nothing found", "read, and empty")
        try check(state("trash", in: made) == .checked, "something it could not count: checked, never `Nothing found`")
        try check(state("ed", in: made) == .found(9_000_000, .atLeast), "a figure that leaves something out is a floor: \(made.rows)")
        try check(made.rows.first { $0.id == "ed" }?.spoken.contains(", at least ") == true, "and VoiceOver says so in words")
        let shared = List(places: [FfiScanPlace(category: "homebrew", foundBytes: 7_000_000, more: false, upperBound: true)],
                          entries: CleanCatalog.smartCards(projectsOn: true))
        try check(state("homebrew", in: shared) == .found(7_000_000, .upTo), "a size that may share its blocks is a ceiling: \(shared.rows)")
    }

    private static func theOrderHoldsStillAndFiguresAddUp() throws {
        let read: [(UInt64, Bool)] = [(1_000_000, false), (900_000_000, false), (2_000_000, false), (3_000_000, false), (80_000_000, false)]
        let ids = list(order, read: []).rows.map(\.id)
        try check(ids == ["logs", "homebrew", "trash"], "scan order, by a group's first place; groups this scan does not read are left out: \(ids)")
        for done in 0...read.count {
            let made = list(order, read: Array(read.prefix(done)))
            try check(made.rows.map(\.id) == ids, "the order never changes: \(made.rows.map(\.id))")
            let shown = made.rows.reduce(UInt64(0)) { sum, row in
                if case .found(let bytes, _) = row.state { return sum + bytes }
                return sum
            }
            try check(shown == made.foundBytes, "the total is what the rows show")
        }
        try check(List(places: [], entries: CleanCatalog.smartCards(projectsOn: true)).rows.isEmpty, "no list before core's first update")
    }

    private static func sharedProjectsAreOneRow() throws {
        let made = list(["node-modules", "rust-targets", "build-folders", "python-caches"], read: [(4, false), (3, false), (2, false), (1, false)], projectsOn: false)
        try check(made.rows.count == 1 && made.rows[0].name == "Project Output & Recent Projects" && made.foundBytes == 10
                    && made.rows[0].state == .found(10, .upTo),
                  "which project is in use is known at the end, so the two share a row, count once, and their size is a ceiling: \(made.rows)")
    }

    private static func aLateUpdateTakesNothingBack() throws {
        func update(_ read: [(UInt64, Bool)]) -> FfiProgress {
            FfiProgress(operation: "scan", completed: 4, total: 5, message: "x", foundBytes: 0, category: nil, currentCategory: nil,
                        places: places(order, read: read))
        }
        var tracker = SmartCleanScanTracker()
        tracker.observe(update(Array(repeating: (1, false), count: 5)))
        tracker.observe(update(Array(repeating: (1, false), count: 4)))
        try check(tracker.places.allSatisfy { $0.foundBytes != nil }, "a finished place stays finished")
        tracker.observe(FfiProgress(operation: "scan", completed: 5, total: 5, message: "x", foundBytes: 0, category: nil, currentCategory: nil))
        try check(tracker.places.count == 5, "an update with no places keeps the last ones")
    }

    private static func theTileOpensTheListAndStopStaysStop() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let line = SmartCleanScanLine(screen: nil, place: "Trash", completed: 4, total: 5)
        let made = list(order, read: [(500_000_000, false), (0, false), (0, false), (0, false)])
        func tile(_ last: CleanLastScan? = nil) -> BoardTileContent {
            BoardClean(phase: .scanning, cards: [], lastScan: last, pills: [:], scan: line, list: made, now: now).smart
        }
        let first = tile()
        try check(first.target == .smartCleanStop && first.faceTarget == .smartClean && !first.clicksOnButton,
                  "the round Stop stops; the rest of the tile opens the sheet")
        try check(first.dimmed && first.figure == made.figure && first.spoken.contains("found so far") && !first.spoken.contains("last "),
                  "a first scan's tile shows the sheet's figure: \(first.spoken)")
        let saved = CleanLastScan(bytes: 9_000_000_000, isLowerBound: false, finishedAt: now.addingTimeInterval(-86_400),
                                  cards: [CleanLastScan.Card(id: "xc", found: 9_000_000_000, ticked: 0)])
        let again = tile(saved)
        try check(again.spoken.contains("last ") && again.figure != made.figure, "a rescan keeps the last figure, dimmed (D35): \(again.spoken)")
        SmartCleanScanListSwitch.override = false
        defer { SmartCleanScanListSwitch.override = true }
        try check(tile().faceTarget == nil && tile().clicksOnButton, "off, as D265")
    }

    private static func review(_ clean: CleanState) -> BoardReview {
        BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent)
    }

    /// Core's update 4 places in, sent to a scan the engine holds open.
    private static func midway() -> FfiProgress {
        FfiProgress(operation: "scan", completed: 4, total: 5, message: "Trash", foundBytes: 500_000_000, category: "crash-reports", currentCategory: "trash",
                    places: places(order, read: [(500_000_000, false), (0, false), (0, false), (0, false)]))
    }

    private static func theSheetListsAFirstScan() async throws {
        let (clean, engine, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        await engine.holdDiscovery()
        let scan = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        try check(review(clean).scanList?.rows.isEmpty == true && review(clean).body == .scanning, "before core's first update the list has no group yet")
        guard let id = clean.operation else { throw CheckFailure(message: "the scan runs") }
        clean.receive(midway(), for: id)
        let sheet = review(clean)
        try check(sheet.scanList?.rows.map(\.id) == ["logs", "homebrew", "trash"] && sheet.rows.isEmpty && sheet.rescan == nil,
                  "every group is listed, with nothing to tick: \(String(describing: sheet.scanList))")
        try check(!sheet.canClean && sheet.footerWords == CleanCopy.waitForScan && sheet.scanShare == 0.8, "Clean waits for the scan")
        await engine.releaseDiscovery()
        await scan?.value
        try check(review(clean).scanList == nil, "a finished scan lists its groups to tick instead")
    }

    private static func scanAgainKeepsTheGroups() async throws {
        let (clean, engine, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        await engine.useCategories([CleanTests.category("user-logs", candidates: [CleanTests.candidate("lg-1", size: 300, path: "/l/lg-1")])])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let before = review(clean).rows.map(\.id)
        try check(!before.isEmpty && review(clean).rescan == nil, "results, and no scan running")
        await engine.holdDiscovery()
        let scan = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        guard let id = clean.operation else { throw CheckFailure(message: "the scan runs") }
        clean.receive(midway(), for: id)
        let sheet = review(clean)
        try check(sheet.body == .groups && sheet.rows.map(\.id) == before && sheet.scanList == nil, "the last scan's groups stay")
        try check(sheet.rescan?.count == "4 of 5 places" && sheet.scanShare == 0.8 && sheet.locked != nil,
                  "under how far the new scan is, with the ticks locked")
        await engine.releaseDiscovery()
        await scan?.value
        try check(review(clean).rescan == nil, "the line goes with the scan")
    }

    // MARK: A running Clean (D315)

    /// Logs has two items, Homebrew one, Trash one; a fourth group was ticked and has nothing in the run.
    private static func runList(after paths: [String], waiting: Bool = false, stopping: Bool = false, named: Bool = true) -> SmartCleanRunList? {
        let items = [("l1", 100), ("l2", 200), ("h1", 300), ("t1", 400)].map {
            FfiPreviewItem(candidateId: $0.0, categoryId: "user-logs", path: "/\($0.0)", sizeBytes: UInt64($0.1), risk: .safe, covers: [], permanent: true,
                           needsAdmin: false)
        }
        let preview = FfiPreview(previewId: "p", items: items, excluded: [], bytesSelected: 1_000, expiresInSeconds: 900, bytesToFree: 1_000,
                                 bytesToFreeIsUpperBound: false, bytesToTrash: 0, bytesRequested: 0, bytesNeedingAdmin: 0)
        let start = Date(timeIntervalSince1970: 1_000)
        let meter = paths.enumerated().reduce(CleanRunMeter(preview: preview, startedAt: start)) { meter, step in
            meter.folding(FfiProgress(operation: "trash", completed: UInt64(step.offset), total: 4, message: step.element))
        }
        let groups: [SmartCleanRefreshRunPlan.Group] = [
            .init(id: "trash", name: "Trash", figure: "400 KB"), .init(id: "logs", name: "Logs", figure: "300 KB"),
            .init(id: "homebrew", name: "Homebrew", figure: "up to 300 KB"), .init(id: "xc", name: "Xcode", figure: "1 KB"),
        ]
        let plan = SmartCleanRefreshRunPlan(cardOf: ["l1": "logs", "l2": "logs", "h1": "homebrew", "t1": "trash"], totalBytes: 1_000, totalMark: .exact,
                                            groups: named ? groups : [])
        let run = SmartCleanRefreshRun(meter: meter, plan: plan, at: start.addingTimeInterval(60))
        return SmartCleanRunList(run: run, plan: plan, waitingForAuthentication: waiting, stopping: stopping)
    }

    private static func aRunningCleanListsItsGroups() throws {
        func states(_ list: SmartCleanRunList?) -> [SmartCleanRunList.State]? { list?.rows.map(\.state) }
        let start = runList(after: [])
        try check(start?.rows.map(\.id) == ["trash", "logs", "homebrew"] && states(start) == [.waiting, .waiting, .waiting] && start?.currentID == nil,
                  "the groups in the run, in the sheet's order; one with nothing in it is left out: \(String(describing: start))")
        let first = runList(after: ["/l1"])
        try check(states(first) == [.waiting, .cleaning(done: 0, total: 2), .waiting] && first?.currentID == "logs", "core is on Logs: \(String(describing: first))")
        let away = runList(after: ["/l1", "/h1"])
        try check(states(away) == [.waiting, .partly(done: 1, total: 2), .cleaning(done: 0, total: 1)] && away?.currentID == "homebrew",
                  "core went on: Logs is part done, not waiting: \(String(describing: away))")
        try check(away?.rows[1].words == "1 of 2" && away?.rows[2].words == CleanCopy.cleaning && away?.rows[2].spoken.contains("up to") == true,
                  "a group of one item counts nothing, and a ceiling keeps its words")
        let last = runList(after: ["/l1", "/h1", "/l2", "/t1"])
        try check(states(last) == [.cleaning(done: 0, total: 1), .done, .done] && last?.line == "Cleaning… 3 of 4" && last?.percent == "60%"
                    && last?.rows[1].words == nil, "three of four processed: \(String(describing: last))")
        let asks = runList(after: [], waiting: true)
        try check(asks?.line == CleanCopy.waitingForAuthentication && asks?.percent == nil && asks?.stopHeld == true, "macOS's password dialog holds the run")
        let stopping = runList(after: ["/l1"], stopping: true)
        try check(stopping?.line == PageCleanRunNotice.stopping && stopping?.stopHeld == true, "Stop was pressed")
        try check(runList(after: ["/l1"], named: false) == nil, "no list where the plan names no group")
        guard let away else { return }
        let sheet = BoardReview.running(away)
        try check(sheet.body == .cleaning && !sheet.standsAlone && sheet.rows.isEmpty && !sheet.canClean && sheet.footerWords == SmartCleanRunList.closes
                    && sheet.caption == CleanCopy.cleaning && sheet.workID == "homebrew" && sheet.workRows == 3 && sheet.workList == .clean,
                  "the sheet lists the run and offers nothing to tick or clean")
    }

    private static func theTileOpensTheRunsList() throws {
        func tile(listed: Bool, held: Bool = false) -> BoardTileContent {
            var cleaning = BoardClean.Cleaning(processed: "1 GB", caption: "Cleaning…", level: 0.1, stopHeld: held)
            cleaning.listed = listed
            return BoardClean(phase: .results, cards: [], lastScan: nil, pills: [:], cleaning: cleaning, now: Date(timeIntervalSince1970: 1_800_000_000)).smart
        }
        let runs = tile(listed: true)
        try check(runs.target == .smartCleanStop && runs.faceTarget == .smartClean && !runs.clicksOnButton, "the round Stop stops; the rest opens the sheet")
        let held = tile(listed: true, held: true)
        try check(held.target == .smartClean && held.faceTarget == nil && !held.spoken.contains(", \(BoardTileContent.stop)"),
                  "with Stop held the whole tile opens the sheet: \(held.spoken)")
        let off = tile(listed: false)
        try check(off.faceTarget == nil && off.clicksOnButton && tile(listed: false, held: true).target == nil, "with no list, as D265")
    }
}
