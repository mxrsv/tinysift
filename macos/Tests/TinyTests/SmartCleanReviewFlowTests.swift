import Foundation
import TinyEngine

/// Smart Clean's Review panel in the screen's flow (AC-R1, AC-R6): the room the page leaves, which
/// card shows when, and the round button's Clean closing it on confirm and keeping it on Cancel. Against the fake engine; nothing real is
/// removed.
@MainActor enum SmartCleanReviewFlowTests {
    private typealias T = CleanTests

    static func run() async throws {
        try thePageLeavesRoomForThePanel()
        try await theShownCardFollowsTheScreen()
        try await cancelKeepsThePanelAndConfirmClosesIt()
        print("PASS: 3 Smart Clean Review flow checks (the page's trailing padding is the panel and its insets, Review on another card swaps it, a run or a card leaving the grid closes it while a scan that keeps the cards keeps it, Cancel keeps the panel and the ticks, confirm closes it and an emptied card stays closed)")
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

    /// RP1, RP12, RP13: the asked card shows while the cards are on screen; a run or a card that left the grid closes it.
    private static func theShownCardFollowsTheScreen() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let shown = cards(clean)
        typealias F = SmartCleanReviewFlow
        try check(F.shown("downloads-old", drawn: .results, phase: .ready, cards: shown) == "downloads-old", "Review opens the card's panel")
        try check(F.shown("user-caches", drawn: .results, phase: .ready, cards: shown) == "user-caches", "Review on another card shows that card")
        try check(F.shown(nil, drawn: .results, phase: .ready, cards: shown) == nil, "nothing asked, nothing shown")
        try check(F.shown("downloads-old", drawn: .results, phase: .scanning, cards: shown) == "downloads-old",
                  "a scan that keeps the cards keeps the panel (its ticks are locked)")
        try check(F.shown("downloads-old", drawn: .scanning, phase: .scanning, cards: []) == nil, "a full scan's sphere has no cards: no panel")
        try check(F.shown("downloads-old", drawn: .results, phase: .executing, cards: shown) == nil, "while a run goes the panel stays closed")
        try check(F.shown("trash", drawn: .results, phase: .ready, cards: shown) == nil, "a card not in the grid has no panel")
    }

    /// RP13, AC-R6: the round button's confirmation opens over the panel; Cancel keeps it and the ticks, confirming closes it, and a
    /// card the run emptied leaves the grid, so its panel cannot come back.
    private static func cancelKeepsThePanelAndConfirmClosesIt() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        var open: String? = "downloads-old"
        clean.setTicks(of: ["uc-1"], to: [])
        clean.toggle(card: "downloads-old")
        let ticks = clean.selection
        let hooks = SmartCleanReviewFlow.hooks(close: { open = nil })
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .cachesLogs, hooks: hooks)
        operations.screenScoped = false
        let scope = { SmartCleanCards.confirmationScope(name: "the selected cards", removal: SmartCleanResults.make(clean: clean, basis: clean.cachedHeadroomBasis,
                                                                                                                      disk: nil, xcode: .absent).selection, clean: clean) }
        var asked = 0
        operations.showConfirmation = { _, _, _, decide in asked += 1; decide(false) }
        operations.requestClean(scope(), rowID: nil, busy: false)
        while asked == 0 { await Task.yield() }
        for _ in 0..<20 { await Task.yield() }
        try check(open == "downloads-old" && clean.selection == ticks, "Cancel keeps the panel and the ticks: \(String(describing: open)) \(clean.selection)")
        await engine.answerRemoval(with: removal(["dl-1", "dl-2"]))
        operations.showConfirmation = { _, _, _, decide in asked += 1; decide(true) }
        operations.requestClean(scope(), rowID: nil, busy: false)
        while open != nil, asked < 3 { await Task.yield() }
        try check(open == nil, "confirming closes the panel as the run starts")
        while clean.phase == .scanning || clean.phase == .executing { await Task.yield() }
        try check(SmartCleanReviewFlow.shown("downloads-old", drawn: .results, phase: clean.phase, cards: cards(clean)) == nil,
                  "the emptied card left the grid: its panel stays closed: \(cards(clean).map(\.id))")
    }

    private static func removal(_ ids: [String]) -> FfiRemovalReport {
        let results = ids.map { FfiRemovalResult(candidateId: $0, categoryId: "downloads-old", path: "/Users/alice/Downloads/\($0)", sizeBytes: 600, outcome: .movedToTrash) }
        return FfiRemovalReport(results: results, bytesSelected: 1_200, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 1_200, deletedCount: 0,
                                movedCount: UInt64(ids.count), failedCount: 0, skippedCount: 0, notAttemptedCount: 0, stopped: nil, bytesRequested: 0,
                                authenticationCancelled: false)
    }
}
