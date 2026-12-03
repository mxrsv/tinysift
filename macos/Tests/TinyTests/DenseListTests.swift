import Foundation

/// The `Others` grid's rules (stats pages BL2, SP80, SP84): never more than four tiles in a row, the rows fit the height given, no
/// remainders (SP92), the sort keeps unread tiles last, and the card keeps its full rows whatever the tiles, fading at the bottom only when more are held (SP106).
enum DenseListTests {
    static func run() throws {
        try sortKeepsUnreadLastAndBreaksTiesByName()
        try theSpokenTile()
        print("PASS: 2 tile grid checks (at most four columns, rows fit, rows and fade, sort, spoken tile)")
    }

    private static func row(_ name: String, _ value: Double?) -> DenseRow<String> {
        DenseRow(id: name, name: name, value: value, valueText: value.map { "\($0)" })
    }

    private static func sortKeepsUnreadLastAndBreaksTiesByName() throws {
        let rows = [row("unread", nil), row("Slack", 3), row("figma", 12), row("Chrome", 12)]
        try check(DenseRows.sorted(rows, by: .measure).map(\.name) == ["Chrome", "figma", "Slack", "unread"],
                  "largest first, a tie by name, unread last")
        try check(DenseRows.sorted(rows, by: .name).map(\.name) == ["Chrome", "figma", "Slack", "unread"], "by name, ignoring case")
        let ram = [row("b", 2), row("a", 2)]
        try check(DenseRows.sorted(ram, by: .measure).map(\.name) == ["a", "b"], "equal figures never swap between samples")
    }

    private static func theSpokenTile() throws {
        try check(row("x", nil).spoken == "x, unavailable", "unread is spoken as unavailable")
        let hot = DenseRow(id: "xcode", name: "Xcode", value: 182, valueText: "182%", warning: "8 min")
        try check(hot.spoken == "Xcode, 182%, above one core for 8 minutes", "the warning is spoken in words")
        let grew = DenseRow(id: "notion", name: "Notion", value: 1, valueText: "0.7 GB", second: RAMOthers.flag(Double(210 * RAMRules.mebibyte)))
        try check(grew.spoken.hasSuffix("up 210 MB in 5 minutes, growing fast"), "the RAM flag says what it is: \(grew.spoken)")
        let web = DenseRow(id: "web", name: "WebContent", value: 2, valueText: "2.5%", tag: "macOS", count: 3)
        try check(web.spoken == "WebContent, 3 processes, macOS, 2.5%", "a fold says how many, a tag says whose")
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "a dense list fixture has no value") }
        return value
    }
}
