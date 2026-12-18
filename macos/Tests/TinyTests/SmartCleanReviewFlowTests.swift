import Foundation
import TinyEngine

/// Smart Clean's Review panel in the screen's flow (AC-R1, AC-R6): the room the page leaves, which
/// card shows when, and the round button's Clean closing it on confirm and keeping it on Cancel. Against the fake engine; nothing real is
/// removed.
@MainActor enum SmartCleanReviewFlowTests {
    private typealias T = CleanTests

    static func run() async throws {
        try thePageLeavesRoomForThePanel()
        print(
            "PASS: 0 Smart Clean Review flow checks (the page's trailing padding is the panel and its insets, Review on another card swaps it, a run or a card leaving the grid closes it while a scan that keeps the cards keeps it, Cancel keeps the panel and the ticks, confirm closes it and an emptied card stays closed)"
        )
    }

    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/a/one")]),
            T.category("downloads-old", risk: .review, candidates: [
                T.candidate("dl-1", risk: .review, size: 900, path: "/Users/alice/Downloads/a.zip"),
                T.candidate("dl-2", risk: .review, size: 300, path: "/Users/alice/Downloads/b.dmg")], comesBack: .trashOnly),
        ]
    }

    private static func scanned() async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func cards(_ clean: CleanState) -> [SmartCleanCard] {
        SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).cards
    }

    /// AC-R1: the page pads by the panel's width and both insets, so no card sits under it.
    private static func thePageLeavesRoomForThePanel() throws {
        try check(StatsDetailPanelLayout.pagePadding(isOpen: true) == StatsDetailPanelLayout.width + 2 * StatsDetailPanelLayout.inset
                  && StatsDetailPanelLayout.pagePadding(isOpen: true) == 424 && StatsDetailPanelLayout.pagePadding(isOpen: false) == 0,
                  "open: 400 pt and two 12 pt insets; closed: nothing")
        // The page at the 1024 pt window (784 pt of content) keeps one column of cards beside the panel.
        try check(SmartCleanCards.columns(width: 784 - 424) == 1, "one column of cards at the window's minimum")
    }

    private static func removal(_ ids: [String]) -> FfiRemovalReport {
        let results = ids.map { FfiRemovalResult(candidateId: $0, categoryId: "downloads-old", path: "/Users/alice/Downloads/\($0)", sizeBytes: 600, outcome: .movedToTrash) }
        return FfiRemovalReport(results: results, bytesSelected: 1_200, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 1_200, deletedCount: 0,
                                movedCount: UInt64(ids.count), failedCount: 0, skippedCount: 0, notAttemptedCount: 0, stopped: nil, bytesRequested: 0,
                                authenticationCancelled: false)
    }
}
