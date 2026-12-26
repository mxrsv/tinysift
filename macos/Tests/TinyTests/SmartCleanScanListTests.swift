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
        print("PASS: 8 Smart Clean scan list checks (figures only for finished groups, done is not called empty without proof, a fixed order whose "
              + "figures add up, projects as one row, late updates, the tile's click and Stop, a first scan's sheet, Scan Again's line)")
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
        let cleaning = BoardClean(phase: .results, cards: [], lastScan: nil, pills: [:],
                                  cleaning: .init(processed: "1 GB", caption: "Cleaning…", level: 0.1, stopHeld: false), now: now).smart
        try check(cleaning.faceTarget == nil && cleaning.clicksOnButton, "a running Clean has no such list: only its Stop takes a click (D265)")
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
}
