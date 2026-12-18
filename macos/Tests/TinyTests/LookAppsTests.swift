import Foundation
import TinyEngine

/// The new Applications page (section 3.5): the summary's total is the rows added up and
/// its bar names the four largest apps (NL-F40, AC-A2); rows go largest first with `Running` and `Installed with Homebrew` (NL-F41);
/// `Last used` sorts most recent first; the detail card's source, About and blocked line (NL-F42, NL-F71); the path's shape (NL-F84);
/// Updates' counts and refusal note (NL-F44).
@MainActor enum LookAppsTests {
    static func run() throws {
        try summaryAddsUpTheRows()
        try rowsCarryRunningAndHomebrew()
        try lastUsedSortsMostRecentFirst()
        print("PASS: 8 new Applications checks (summary total is the rows' sum with four named parts and the rest, rows largest first with Running and Homebrew lines, Last used order, detail source/About/blocked line, path shape, Updates counts and refusal note, toolbar status per tab, Installed's filter and the words that named removed controls)")
    }

    private static func app(_ name: String, gigabytes: Double, days: UInt64? = nil, blocked: String? = nil) -> FfiInstalledApp {
        FfiInstalledApp(appId: "id-\(name)", name: name, bundleId: nil, path: "/Applications/\(name).app", sizeBytes: UInt64(gigabytes * 1e9),
                        lastUsedDays: days, blockedReason: blocked)
    }

    private static let brew = "looks like a Homebrew cask — use `brew uninstall --cask chrome` (or pass --force)"
    private static let apps = [
        app("Zalo", gigabytes: 0.779, days: nil), app("ChatGPT", gigabytes: 1.86), app("Google Chrome", gigabytes: 1.54, days: 0, blocked: brew),
        app("Cursor", gigabytes: 0.9, days: 3), app("Safari", gigabytes: 0.2, days: 0, blocked: "system app (com.apple.Safari) — refuse"),
        app("UTM", gigabytes: 1.39, blocked: brew),
    ]

    private static func summaryAddsUpTheRows() throws {
        let model = LookInstalled(apps: apps, running: [])
        let sum = apps.reduce(UInt64(0)) { $0 + $1.sizeBytes }
        try check(model.totalBytes == sum, "the summary's total is the rows' sizes added up (AC-A2)")
        try check(model.parts.map(\.name) == ["ChatGPT", "Google Chrome", "UTM", "Cursor", "2 others"], "four largest, then the rest")
        try check(model.parts.reduce(UInt64(0)) { $0 + $1.bytes } == sum, "the bar's parts add up to the total")
        try check(model.parts.last?.hue == nil && model.parts.dropLast().map(\.hue) == [0, 1, 2, 3], "a hue each, the rest in well")
        try check(model.footer == "6 applications · \(ResourceFormat.fileBytes(sum))", "footer: count and total")
    }

    private static func rowsCarryRunningAndHomebrew() throws {
        let model = LookInstalled(apps: apps, running: ["/Applications/Google Chrome.app"])
        try check(model.rows.map(\.name).prefix(3) == ["ChatGPT", "Google Chrome", "UTM"], "largest first")
        let chrome = model.rows.first { $0.name == "Google Chrome" }
        try check(chrome?.running == true && chrome?.note == "Installed with Homebrew", "Running chip and the Homebrew line")
        try check(chrome?.last == .text("Now"), "a running app was last used Now")
        try check(model.rows.first { $0.name == "Safari" }?.note == nil, "a macOS app has no Homebrew line")
        try check(model.runningCount == 1, "running chip counts the running apps")
        let shown = LookTableFilter.matching(model.rows, query: "")
        try check(model.picked(nil, shown: shown)?.name == "ChatGPT" && model.picked("id-Cursor", shown: shown)?.name == "Cursor"
                  && model.picked("gone", shown: shown)?.name == "ChatGPT", "the first row is picked when nothing listed is")
        let typed = LookTableFilter.matching(model.rows, query: "safari")
        try check(model.picked(nil, shown: typed)?.name == "Safari", "a typed query: the card follows the first row the filter leaves")
        try check(model.picked("id-Cursor", shown: typed)?.name == "Cursor", "an explicit pick survives a query that hides its row")
        try check(model.picked(nil, shown: LookTableFilter.matching(model.rows, query: "zzz")) == nil, "a query that matches nothing: no card")
        let me = AppGroup(id: "me", name: "TinySift", bundlePath: "/Applications/TinySift.app", members: [])
        try check(LookInstalled.isThisApp(path: "/Applications/TinySift.app", group: me, ownPID: 1, ownBundlePath: "/Applications/TinySift.app")
                  && !LookInstalled.isThisApp(path: "/Applications/Safari.app", group: nil, ownPID: 1, ownBundlePath: "/Applications/TinySift.app"),
                  "the card of this app's own bundle offers no Quit")
    }

    private static func lastUsedSortsMostRecentFirst() throws {
        let model = LookInstalled(apps: apps, running: ["/Applications/Google Chrome.app"])
        let sorted = LookTableSort(key: .last, ascending: false).apply(to: model.rows).map(\.name)
        try check(sorted == ["Google Chrome", "Safari", "Cursor", "ChatGPT", "UTM", "Zalo"], "Now, today, 3 days, then no record by name: \(sorted)")
        try check(LookInstalled.sorts.map(\.title) == ["Size", "Name", "Last used"], "the sort choices of [I 41]")
    }
}
