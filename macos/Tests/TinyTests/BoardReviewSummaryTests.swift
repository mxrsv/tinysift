import Foundation

/// The words and figures around the Smart Clean sheet's list (`BoardReviewSummary`, `BoardReviewGap`, `BoardReviewEmptySection`; spec
/// 2026-12-13-widget-board, D254 to D256). Plain values: no scan and no `CleanState`.
@MainActor enum BoardReviewSummaryTests {
    static func run() throws {
        try theBarFollowsTheTicks()
        try nothingTickedSaysSo()
        try aKeptScanHasNoTicks()
        try theTickedAmountIsSaidOnce()
        try theFooterCountsGroups()
        try oneRowNamesEveryGapByCause()
        try oneGroupIsNamed()
        try onlyUnreadFoldersAskForAccess()
        try emptyGroupsSitUnderTheirReason()
        print("PASS: 9 Smart Clean sheet summary checks (the bar's ticked share, nothing ticked, a kept scan, what the ticked amount leaves out, the "
              + "footer's count, one row for every group not read in full, a single group, when access helps, and the empty "
              + "groups by reason)")
    }

    private typealias Summary = BoardReviewSummary
    private typealias Gap = BoardReviewGap

    private static func summary(live: Bool = true, selected: String? = "3 GB", found: UInt64 = 4_000, ticked: UInt64 = 3_000, rest: [String] = []) -> Summary {
        Summary(lead: "", figure: "4 GB+", spokenFigure: "at least 4 GB", live: live, selectedFigure: selected, found: found, ticked: ticked, rest: rest)
    }

    private static func theBarFollowsTheTicks() throws {
        let made = summary()
        try check(made.ticked == 0.75 && made.selected == "3 GB selected" && made.hasTicks, "the bar is green for the ticked share: \(made.ticked)")
        try check(summary(ticked: 5_000).ticked == 1, "more ticked by hand than a click takes fills the bar and no more")
        try check(summary(found: 0, ticked: 0).ticked == 0, "nothing with a size, nothing green")
    }

    private static func nothingTickedSaysSo() throws {
        let made = summary(selected: nil, ticked: 0, rest: ["moves to the Trash"])
        try check(made.selected == "Nothing selected" && !made.hasTicks && made.rest.isEmpty && made.ticked == 0, "gray, with nothing after it")
    }

    private static func aKeptScanHasNoTicks() throws {
        let made = summary(live: false)
        try check(made.selected == nil && made.ticked == 0 && made.spoken == "at least 4 GB found", "its figure alone: \(made.spoken)")
    }

    /// D367: the ticked figure is said once, so the words after it are only what it leaves out.
    private static func theTickedAmountIsSaidOnce() throws {
        let mb: UInt64 = 1_000_000
        func rest(free: UInt64 = 0, trash: UInt64 = 0, requested: UInt64 = 0, prune: UInt64 = 0, admin: UInt64 = 0, of selected: UInt64) -> [String] {
            var split = HeroFigures.CleanSplit(selecting: [], categories: [], mode: .permanent)
            split.toFree = free * mb
            split.toTrash = trash * mb
            split.requested = requested * mb
            split.toPrune = prune * mb
            split.needingAdmin = admin * mb
            return Summary.rest(of: split, selected: selected * mb)
        }
        try check(rest(free: 300, of: 300).isEmpty, "all of it freed: the figure says it")
        try check(rest(trash: 300, of: 300) == ["moves to the Trash"], "one way out needs no amount")
        try check(rest(requested: 300, of: 300) == ["asks macOS to remove it"], "nor does a request")
        let both = rest(free: 300, trash: 200, of: 500)
        try check(both == ["frees \(CleanCopy.bytes(300 * mb))", "moves \(CleanCopy.bytes(200 * mb)) to the Trash"], "two ways each say their part: \(both)")
        let prune = "tools free up to \(CleanCopy.bytes(83 * mb))"
        let more = rest(free: 300, prune: 83, of: 300)
        try check(more == ["\(prune) more"], "a tool's part outside the figure is more: \(more)")
        try check(rest(free: 300, prune: 83, of: 383) == ["\(prune) of it"], "inside it, it is part of it")
        try check(rest(free: 300, prune: 83, of: 340) == [prune], "partly inside, neither is said")
        let admin = CleanCopy.adminShare(100 * mb, uncertainty: CleanSizeUncertainty())
        try check(rest(free: 300, admin: 100, of: 300) == [admin], "a password is always said: \(rest(free: 300, admin: 100, of: 300))")
        let made = summary(rest: ["\(prune) more"])
        try check(made.spoken == "at least 4 GB found, 3 GB selected, \(prune) more", made.spoken)
    }

    private static func theFooterCountsGroups() throws {
        try check(Summary.count(2, of: 3) == "2 of 3 groups", "several")
        try check(Summary.count(1, of: 1) == "1 of 1 group", "one")
        try check(Summary.count(2, of: 2, partly: 1) == "2 of 2 groups, 1 in part", "a partly ticked group is not counted as whole")
        try check(Summary.count(0, of: 3, cleans: true) == "The selected items have no size", "Clean is on, so the footer never says 0 groups")
        try check(Summary.count(0, of: 3) == "0 of 3 groups", "nothing ticked")
    }

    private static func oneRowNamesEveryGapByCause() throws {
        try check(Gap([]) == nil, "a scan that read everything draws no row")
        let gap = Gap([.init(id: "group-caches", name: "Shared App Caches", cause: .leftOut(["Lark"])), .init(id: "pkg", name: "Package Caches", cause: .partly),
                       .init(id: "logs", name: "Logs & Crash Reports", cause: .failed), .init(id: "chat", name: "Chat & Streaming", cause: .unread),
                       .init(id: "ed", name: "Editors", cause: .partly)])
        try check(gap?.sentence == "TinySift couldn’t fully scan 5 groups, so there may be more to clean.", gap?.sentence ?? "nil")
        try check(gap?.groups.map(\.id) == ["chat", "pkg", "ed", "group-caches", "logs"], "by cause, each in the order given")
        try check(gap?.groups.map(\.cause.reason) == ["Could not be read", "Part of it could not be read", "Part of it could not be read",
                                                     "Could not check Lark", "Scan failed"], "each says why")
        try check(gap?.accessHelps == true, "it opens, and offers the guide")
    }

    private static func oneGroupIsNamed() throws {
        let gap = Gap([.init(id: "trash", name: "Trash", cause: .unread)])
        try check(gap?.sentence == "TinySift couldn’t fully scan Trash, so there may be more to clean.", gap?.sentence ?? "nil")
    }

    private static func onlyUnreadFoldersAskForAccess() throws {
        let failed = Gap([.init(id: "logs", name: "Logs & Crash Reports", cause: .failed)])
        try check(failed?.accessHelps == false, "Full Disk Access fixes no failed scan")
        let both = Gap([.init(id: "logs", name: "Logs & Crash Reports", cause: .failed, alsoUnread: true)])
        try check(both?.accessHelps == true, "a failed group with unread folders keeps the way to allow access")
    }

    private static func emptyGroupsSitUnderTheirReason() throws {
        let sections = BoardReviewEmptySection.make([("trash", "Trash", .cleaned), ("logs", "Logs & Crash Reports", .nothing),
                                                     ("adv", "Gatekeeper History", .administrator), ("ed", "Editors", .nothing)])
        try check(sections.map(\.title) == ["Nothing to clean", "Cleaned", "Needs an administrator"], "one heading per reason")
        try check(sections.first?.groups.map(\.id) == ["logs", "ed"], "in the catalogue's order")
        try check(BoardReviewEmptySection.make([]).isEmpty, "no group, no heading")
    }
}
