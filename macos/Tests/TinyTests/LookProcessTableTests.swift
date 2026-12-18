import Foundation

/// The processes table on CPU and Memory (UR-C2, UR-C3, UR-C4): the filter's matching, the count in the name or the prompt, and the
/// Refresh tooltip's age.
enum LookProcessTableTests {
    static func run() throws {
        try filterMatchesByNameWithoutCaseOrDiacritics()
        try aBlankQueryKeepsEveryRowInOrder()
        try aQueryWithNoMatchLeavesNothing()
        try theCountSitsInTheNameOrThePrompt()
        try theRefreshTooltipSaysTheListsAge()
        print("PASS: 5 processes-table checks (filter by name, blank query, no match, count in name and prompt, Refresh tooltip age)")
    }

    private static func row(_ name: String) -> LookTableRow {
        LookTableRow(id: name, name: name, processes: 1, icon: .agent(.codex), category: .apps, figure: "1%", share: 0.1, last: .text(nil), value: 1)
    }

    private static let rows = ["Visual Studio Code", "Google Chrome", "Café Helper", "WindowServer"].map(row)

    private static func filterMatchesByNameWithoutCaseOrDiacritics() throws {
        try check(LookTableFilter.matching(rows, query: "chrome").map(\.name) == ["Google Chrome"], "case is ignored")
        try check(LookTableFilter.matching(rows, query: "CAFE").map(\.name) == ["Café Helper"], "a diacritic is ignored")
        try check(LookTableFilter.matching(rows, query: "e").count == 4, "a part of the name matches anywhere in it")
        try check(LookTableFilter.matching(rows, query: " server ").map(\.name) == ["WindowServer"], "spaces around the query are not part of it")
    }

    private static func aBlankQueryKeepsEveryRowInOrder() throws {
        try check(LookTableFilter.matching(rows, query: "").map(\.id) == rows.map(\.id), "an empty query matches all, in order")
        try check(LookTableFilter.matching(rows, query: "   ").map(\.id) == rows.map(\.id), "a blank query matches all")
        try check(!LookTableFilter.isActive("  ") && LookTableFilter.isActive("a"), "only typed text is a query")
    }

    private static func aQueryWithNoMatchLeavesNothing() throws {
        try check(LookTableFilter.matching(rows, query: "zzz").isEmpty, "no match: no rows, which the table draws as `No matches`")
    }

    private static func theCountSitsInTheNameOrThePrompt() throws {
        try check(LookProcessTableWords.title(by: "CPU", count: 182) == "182 processes (by CPU)", "the name carries the count and its noun")
        try check(LookProcessTableWords.title(by: "Memory", count: 1) == "1 process (by Memory)", "one process is singular")
        try check(LookProcessTableWords.title(by: "CPU", count: nil) == "Processes (by CPU)", "no sample yet: the plain name")
        try check(LookProcessTableWords.prompt(count: 182) == "Filter 182 processes", "the prompt carries the count")
        try check(LookProcessTableWords.prompt(count: nil) == "Filter processes", "no sample yet: the plain prompt")
        try check(LookProcessTableWords.prompt(count: 1_234_567) == "Filter \(ResourceFormat.count(1_234_567)) processes", "a seven-digit count keeps its figure whole, grouped")
    }

    private static func theRefreshTooltipSaysTheListsAge() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        try check(LookProcessTableWords.refreshTip(sampledAt: now.addingTimeInterval(-12), now: now) == "Refresh (⌘R) · processes updated 12 s ago", "seconds")
        try check(LookProcessTableWords.refreshTip(sampledAt: now.addingTimeInterval(-2), now: now) == "Refresh (⌘R) · processes updated just now", "under 5 s")
        try check(LookProcessTableWords.age(190) == "3 min ago" && LookProcessTableWords.age(7300) == "2 h ago", "minutes and hours")
        try check(LookProcessTableWords.refreshTip(sampledAt: now.addingTimeInterval(5), now: now).hasSuffix("just now"), "a sample from the future never reads negative")
        try check(LookProcessTableWords.refreshTip(sampledAt: nil, now: now) == "Refresh (⌘R)", "no sample: the key alone")
    }
}
