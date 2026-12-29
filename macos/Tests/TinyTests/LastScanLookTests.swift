import Foundation
import TinyEngine

/// Figures of a scan from before this launch (spec 2026-12-13-widget-board, D353): gray, dated, with Scan Again beside them; this launch's
/// own scans and a build with the switch off keep the look they have.
@MainActor enum LastScanLookTests {
    static func run() throws {
        LastScanSwitch.override = true
        defer { LastScanSwitch.override = nil }
        try smartCleanScansAgainFromItsButton()
        try smartCleanStaysAsItIsForItsOwnScan()
        try aToolLeadsWithTheAge()
        try aKeptEmptyScanIsADoor()
        try theMenuBarFollows()
        try theReviewSheetHasTheBanner()
        try aQueuedScanDropsTheLook()
        try theWords()
        print("PASS: 8 last scan checks (a queued scan, Smart Clean's button, its own scan, a tool's age, an empty scan, the menu bar, the Review sheet, the words)")
    }

    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func scan(_ bytes: UInt64) -> CleanLastScan {
        CleanLastScan(bytes: bytes, isLowerBound: false, finishedAt: now.addingTimeInterval(-2 * 86_400),
                      cards: [CleanLastScan.Card(id: "xc", found: bytes, ticked: 0)])
    }

    private static func clean(_ bytes: UInt64 = 9_000_000_000, cleanable: Bool = false, waiting: Bool = false,
                              phase: OverviewCleanLists.Phase = .results) -> BoardClean {
        let card = SmartCleanCard(id: "xc", name: "xc", family: .developer, categoryIDs: [], available: CleanFigure(bytes: bytes),
                                  availableBytes: bytes, selected: CleanFigure(bytes: 0), selectedBytes: 0, mark: .off)
        return BoardClean(phase: phase, cards: phase == .scanning ? [] : [card], lastScan: scan(bytes), pills: [:], waiting: waiting,
                          cleanable: cleanable, now: now)
    }

    private static func smartCleanScansAgainFromItsButton() throws {
        let tile = clean().smart
        try check(tile.fromLastScan && tile.dimmed && tile.captionDates && tile.caption == "Last scan 2 days ago" && tile.shortCaption == "2 days ago", "gray and dated: \(tile)")
        try check(tile.segments != nil && tile.solidSegments == nil, "the bar is one gray, with no part ready: \(tile)")
        try check(tile.graphic == .rescan && tile.target == .smartCleanScan && tile.faceTarget == .smartClean && !tile.clicksOnButton,
                  "the button scans, the rest of the tile opens the list: \(tile)")
        try check(tile.spoken.hasSuffix("Last scan 2 days ago") && !tile.spoken.contains("last 9"), "VoiceOver says it once: \(tile.spoken)")
        let nothing = clean(0).smart
        try check(nothing.figure == BoardClean.nothing && nothing.dimmed && nothing.graphic == .rescan, "what was clean then may not be now: \(nothing)")
        let waiting = clean(waiting: true).smart
        try check(waiting.dimmed && !waiting.captionDates && waiting.caption == BoardClean.waitingToScan && waiting.graphic == .go && waiting.target == .smartClean,
                  "a queued scan is not queued twice: \(waiting)")
    }

    private static func smartCleanStaysAsItIsForItsOwnScan() throws {
        let own = clean(cleanable: true).smart
        try check(!own.fromLastScan && !own.dimmed && own.graphic == .go && own.target == .smartClean, "this launch's scan: \(own)")
        let scanning = clean(phase: .scanning).smart
        try check(!scanning.fromLastScan && scanning.graphic == .stop, "a scan that runs has its own look: \(scanning)")
        LastScanSwitch.override = false
        defer { LastScanSwitch.override = true }
        let off = clean().smart
        try check(!off.dimmed && off.caption == "scanned 2 days ago" && off.graphic == .go, "off, a kept scan looks as it did: \(off)")
    }

    private static func tool(_ found: BoardTools.Found) -> BoardTileContent? {
        BoardTools(listed: [.largeFiles], found: [.largeFiles: found], docker: nil, largeFilesFloor: "100 MB", now: now).tiles.first
    }

    private static func aToolLeadsWithTheAge() throws {
        let kept = tool(BoardTools.Found(page: .notScanned, kept: scan(48_300_000_000)))
        try check(kept?.dimmed == true && kept?.caption == "Last scan 2 days ago" && kept?.shortCaption == "2 days ago" && kept?.foundFill == nil,
                  "a narrow tile drops words, never the age: \(String(describing: kept))")
        let own = tool(BoardTools.Found(page: .found(FoundTotal(bytes: 48_300_000_000, mark: .exact)), kept: scan(48_300_000_000)))
        try check(own?.dimmed == false && own?.caption == "over 100 MB · 2 days ago", "this launch's scan stays: \(String(describing: own))")
        var running = kept
        running?.show(.stopping, target: .screen(.largeFiles))
        try check(running?.fromLastScan == false, "a tool at work shows its work, with no clock")
    }

    private static func aKeptEmptyScanIsADoor() throws {
        let empty = tool(BoardTools.Found(page: .notScanned, kept: scan(0)))
        try check(empty?.state == .neverScanned && empty?.caption == "scanned 2 days ago", "never Nothing to clean from days ago: \(String(describing: empty))")
    }

    private static func theMenuBarFollows() throws {
        let tile = MenuBarBoard.smartClean(clean())
        try check(tile.figure == clean().smart.figure && tile.dimmed && tile.caption == "Last scan 2 days ago", "gray there too: \(tile)")
        try check(tile.graphic == .go && tile.target == .smartClean, "and it starts nothing (M17)")
        defer { PopoverRefreshSwitch.override = nil }
        PopoverRefreshSwitch.override = true
        let refreshed = MenuBarBoard.smartClean(clean())
        try check(refreshed.captionDates && refreshed.graphic == .rescan && refreshed.target == .smartCleanScan && refreshed.faceTarget == .smartClean,
                  "with the refresh its button scans again (menu bar spec M35): \(refreshed)")
    }

    private static func theReviewSheetHasTheBanner() throws {
        var review = BoardReview.kept([CleanLastScan.Card(id: "xc", found: 12_100_000_000, ticked: 0)], age: "scanned 2 days ago")
        review.age = "scanned 2 days ago"
        try check(review.caption == "scanned 2 days ago", "without the banner the header dates it")
        review.lastScanAge = "2 days ago"
        try check(review.caption == nil, "with it the age is said once: \(review.caption ?? "nil")")
        review.stopped = true
        try check(review.caption == BoardReview.scanStopped, "a stop is still said")
    }

    private static func aQueuedScanDropsTheLook() throws {
        let smart = clean().smart.queued(after: "app updates", opens: nil)
        try check(!smart.dimmed && !smart.captionDates && smart.graphic == .go && smart.target == .smartClean && smart.faceTarget == nil,
                  "Scan is next is no old figure and its button starts nothing twice: \(smart)")
        let kept = tool(BoardTools.Found(page: .notScanned, kept: scan(48_300_000_000)))?.queued(after: "app updates", opens: .screen(.largeFiles))
        try check(kept?.width != .one || kept?.dimmed == true, "a narrow tile keeps its old figure gray: \(String(describing: kept))")
        try check(kept?.captionDates == false, "and what comes next has no clock")
    }

    private static func theWords() throws {
        try check(LastScanLook.bannerTitle("2 days ago") == "Results from 2 days ago", "the banner")
        try check(LastScanLook.scope(of: "Home folder · scanned 2 days ago") == "Home folder" && LastScanLook.scope(of: "Home folder") == "Home folder",
                  "the header keeps its scope")
        let room = BoardLayout.valueRoom(.wide) - BoardLayout.goButton - BoardLayout.gap
        let figure = "\(CleanFigure.amount(987_600_000_000, mark: .upTo)) \(BoardClean.found)"
        try check(BoardLayout.valueWidth(figure, step: BoardFigure.steps.last ?? .subfigure) <= room, "the longest figure fits beside the button")
    }
}
