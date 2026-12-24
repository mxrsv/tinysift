import Foundation

/// The words and figures around the Smart Clean sheet's list (`BoardReviewSummary`, `BoardReviewGap`, `BoardReviewEmptySection`; spec
/// 2026-12-13-widget-board, D254 to D256). Plain values: no scan and no `CleanState`.
@MainActor enum BoardReviewSummaryTests {
    static func run() throws {
        try theBarFollowsTheTicks()
        try nothingTickedSaysSo()
        try aKeptScanHasNoTicks()
        try aCeilingsWordsAreNotTheNumber()
        try theFooterCountsGroups()
        try oneRowNamesEveryGapByCause()
        try oneGroupIsNamed()
        try openAppsAloneSayWhatToQuit()
        try onlyUnreadFoldersAskForAccess()
        try emptyGroupsSitUnderTheirReason()
        print("PASS: 10 Smart Clean sheet summary checks (the bar's parts and ticks, nothing ticked, a kept scan, the split's words, the "
              + "footer's count, one row for every group not read in full, a single group, open apps alone, when access helps, and the empty "
              + "groups by reason)")
    }

    private typealias Summary = BoardReviewSummary
    private typealias Gap = BoardReviewGap

    private static func summary(live: Bool = true, selected: String? = "3 GB", groups: [Summary.Group], split: [Summary.Split] = []) -> Summary {
        Summary(lead: "", figure: "4 GB+", spokenFigure: "at least 4 GB", live: live, selectedFigure: selected, groups: groups, split: split)
    }

    private static func theBarFollowsTheTicks() throws {
        let made = summary(groups: [.init(id: "a", found: 3_000, ticked: 3_000), .init(id: "b", found: 1_000, ticked: 250),
                                    .init(id: "c", found: 0, ticked: 0)])
        try check(made.parts == [.init(id: "a", share: 0.75, ticked: 1), .init(id: "b", share: 0.25, ticked: 0.25)],
                  "a part per group with a size, in the rows' order, green for its ticked share: \(made.parts)")
        try check(made.selected == "3 GB selected" && made.hasTicks, "the ticked amount")
        let over = summary(groups: [.init(id: "a", found: 1_000, ticked: 1_500)])
        try check(over.parts.first?.ticked == 1, "more ticked by hand than a click takes fills the part and no more")
        try check(summary(groups: []).parts.isEmpty, "no group, no part")
    }

    private static func nothingTickedSaysSo() throws {
        let made = summary(selected: nil, groups: [.init(id: "a", found: 10, ticked: 0)], split: [.init(label: "Frees", value: "0 KB", leads: [])])
        try check(made.selected == "Nothing selected" && !made.hasTicks && made.split.isEmpty && made.parts.first?.ticked == 0,
                  "gray, with no split")
    }

    private static func aKeptScanHasNoTicks() throws {
        let made = summary(live: false, groups: [.init(id: "a", found: 10, ticked: 10)])
        try check(made.selected == nil && made.parts.first?.ticked == 0 && made.spoken == "at least 4 GB found", "its figure alone: \(made.spoken)")
    }

    private static func aCeilingsWordsAreNotTheNumber() throws {
        let leads = ["", "up to", "about"]
        let prune = Summary.Split(label: "Tool prune", value: "up to 157 MB", leads: leads)
        try check(prune.words == "Tool prune up to" && prune.figure == "157 MB", "`up to` joins the gray words")
        let frees = Summary.Split(label: "Frees", value: "9.3 GB+", leads: leads)
        try check(frees.words == "Frees" && frees.figure == "9.3 GB+", "a floor keeps its +")
        let made = summary(groups: [.init(id: "a", found: 10, ticked: 10)], split: [frees, prune])
        try check(made.spoken == "at least 4 GB found, 3 GB selected, Frees 9.3 GB+, Tool prune up to 157 MB", made.spoken)
    }

    private static func theFooterCountsGroups() throws {
        try check(Summary.count(2, of: 3) == "2 of 3 groups selected", "several")
        try check(Summary.count(1, of: 1) == "1 of 1 group selected", "one")
        try check(Summary.count(2, of: 2, partly: 1) == "2 of 2 groups selected, 1 in part", "a partly ticked group is not counted as whole")
        try check(Summary.count(0, of: 3, cleans: true) == "The selected items have no size", "Clean is on, so the footer never says 0 groups")
        try check(Summary.count(0, of: 3) == "0 of 3 groups selected", "nothing ticked")
    }

    private static let codex = Gap.Cause.held(app: "Codex", process: "codex")

    private static func oneRowNamesEveryGapByCause() throws {
        try check(Gap([], heldLine: nil) == nil, "a scan that read everything draws no row")
        let gap = Gap([.init(id: "agent-versions", name: "Old Agent Versions", cause: codex), .init(id: "pkg", name: "Package Caches", cause: .partly),
                       .init(id: "logs", name: "Logs & Crash Reports", cause: .failed), .init(id: "chat", name: "Chat & Streaming", cause: .unread),
                       .init(id: "ed", name: "Editors", cause: .partly)], heldLine: "Quit Codex to scan Old Agent Versions.")
        try check(gap?.sentence == "TinySift couldn’t fully scan 5 groups, so there may be more to clean.", gap?.sentence ?? "nil")
        try check(gap?.groups.map(\.id) == ["chat", "pkg", "ed", "agent-versions", "logs"], "by cause, each in the order given")
        try check(gap?.groups.map(\.cause.reason) == ["Could not be read", "Part of it could not be read", "Part of it could not be read",
                                                     "Quit Codex, then scan again", "Scan failed"], "each says why")
        try check(gap?.heldOnly == false && gap?.accessHelps == true, "it opens, and offers the guide")
    }

    private static func oneGroupIsNamed() throws {
        let gap = Gap([.init(id: "trash", name: "Trash", cause: .unread)], heldLine: nil)
        try check(gap?.sentence == "TinySift couldn’t fully scan Trash, so there may be more to clean.", gap?.sentence ?? "nil")
    }

    private static func openAppsAloneSayWhatToQuit() throws {
        let line = "Quit Google Chrome and Codex to scan Browser Caches, Offline Site Data and Old Agent Versions."
        let chrome = Gap.Cause.held(app: "Google Chrome", process: "Google Chrome")
        let gap = Gap([.init(id: "browser-caches", name: "Browser Caches", cause: chrome),
                       .init(id: "browser-offline-data", name: "Offline Site Data", cause: chrome),
                       .init(id: "agent-versions", name: "Old Agent Versions", cause: codex)], heldLine: line)
        try check(gap?.sentence == line && gap?.heldOnly == true && gap?.accessHelps == false, "the sentence that names them, and nothing to open")
        try check(gap?.heldApps.map(\.process) == ["Google Chrome", "codex"], "each app once")
        let both = Gap([.init(id: "browser-caches", name: "Browser Caches", cause: chrome, alsoUnread: true)], heldLine: line)
        try check(both?.heldOnly == false && both?.accessHelps == true, "a held group with unread folders keeps the way to allow access")
    }

    private static func onlyUnreadFoldersAskForAccess() throws {
        let failed = Gap([.init(id: "logs", name: "Logs & Crash Reports", cause: .failed)], heldLine: nil)
        try check(failed?.accessHelps == false && failed?.heldOnly == false, "Full Disk Access fixes no failed scan")
    }

    private static func emptyGroupsSitUnderTheirReason() throws {
        let sections = BoardReviewEmptySection.make([("trash", "Trash", .cleaned), ("logs", "Logs & Crash Reports", .nothing),
                                                     ("adv", "Gatekeeper History", .administrator), ("ed", "Editors", .nothing)])
        try check(sections.map(\.title) == ["Nothing to clean", "Cleaned", "Needs an administrator"], "one heading per reason")
        try check(sections.first?.groups.map(\.id) == ["logs", "ed"], "in the catalogue's order")
        try check(BoardReviewEmptySection.make([]).isEmpty, "no group, no heading")
    }
}
