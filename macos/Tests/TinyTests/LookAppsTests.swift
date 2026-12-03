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
        try detailSaysWhatItKnows()
        try pathsBreakAndShorten()
        try updatesCountWhatCanRunNow()
        try toolbarStatusFollowsTheTab()
        try installedFilterAndWordsOfTheReview()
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

    private static func detailSaysWhatItKnows() throws {
        let chrome = LookAppDetail(app: apps[2], running: true, bundle: LookBundleFacts(version: "131.0", category: "Productivity"), blurb: nil)
        try check(chrome.source == .homebrew && chrome.blocked == UninstallCopy.blocked(brew), "a Homebrew app: its source and the reason line")
        try check(chrome.about == "In the Productivity category.", "a blocked app's About has no line about Uninstall")
        let cursor = LookAppDetail(app: apps[3], running: false, bundle: LookBundleFacts(version: nil, category: nil, appStore: true), blurb: "Code editor")
        try check(cursor.source == .appStore && cursor.blocked == nil && cursor.version == nil, "App Store from the receipt; no version read, no line")
        try check(cursor.about == "Code editor. \(LookAppDetail.actionsLine)", "the cask's description first, then the fixed sentence")
        let zalo = LookAppDetail(app: apps[0], running: false, bundle: LookBundleFacts(), blurb: nil)
        try check(zalo.about == nil && zalo.source == nil, "nothing known: no About block and no source line (DS80)")
        try check(LookBundleFacts.categoryName("public.app-category.developer-tools") == "Developer Tools", "category name")
        try check(LookBundleFacts.categoryName("public.app-category.graphics-design") == "Graphics & Design", "Apple's ampersand names")
    }

    /// UR-A1: the filter matches the app's name, the whole list stays when it is empty. UR-A2/A3: no copy names a control that is gone, and the
    /// uninstall review no longer claims the app never quits an app.
    private static func installedFilterAndWordsOfTheReview() throws {
        let model = LookInstalled(apps: apps, running: [])
        try check(LookTableFilter.matching(model.rows, query: "").count == apps.count, "an empty filter lists every app, no `N more`")
        try check(LookTableFilter.matching(model.rows, query: "ch").map(\.name) == ["ChatGPT", "Google Chrome"], "the filter matches on the app's name")
        try check(LookTableFilter.matching(model.rows, query: "zzz").isEmpty && LookTableFilter.isActive("zzz"), "a query nothing matches is `No matches`")
        try check(LookInstalled.filterPrompt == "Filter apps", "the filter's prompt")
        try check(!LookAppDetail.actionsLine.contains("Leftovers"), "the About sentence names no removed button")
        let running = UninstallCopy.running("Cursor")
        try check(running.hasPrefix("Cursor is running. Quit it first, then check again.") && !running.contains("Uninstall never quits"),
                  "the review's running message stays true now that the app's card can Quit")
        try check(UninstallCopy.refusal(.appRunning(app: "Cursor")) == "Cursor is running. Quit it first; the review never quits it for you.", "the refusal's words")
    }

    private static func pathsBreakAndShorten() throws {
        let short = "/Applications/Google Chrome.app"
        try check(LookPath.shown(short).replacingOccurrences(of: "\u{200B}", with: "") == short, "a short path stays whole")
        let long = "/Users/someone/Applications/Development Tools/Editors/Visual Studio Code - Insiders.app"
        try check(LookPath.shown(long).replacingOccurrences(of: "\u{200B}", with: "") == "/Users/…/Editors/Visual Studio Code - Insiders.app",
                  "past 48 characters: its head, …, its last two parts")
    }

    private static func updatesCountWhatCanRunNow() throws {
        let refusal = CaskRefusal(problem: "OBS asks for an administrator password.", recovery: "Update it in Terminal.")
        let model = LookUpdates(updates: [
            CaskUpdate(id: "chrome", name: "Google Chrome", from: "1", to: "2", isRunning: true),
            CaskUpdate(id: "discord", name: "Discord", from: "0.1", to: "0.2", isRunning: false),
            CaskUpdate(id: "obs", name: "OBS", from: "31.0.0", to: "31.0.1", isRunning: false, refusal: refusal),
        ])
        try check(model.runningCount == 1 && model.readyCount == 1 && model.countLine == "available · 1 ready now", "N available · M ready now")
        try check(model.rows.map(\.figure) == ["1 → 2", "0.1 → 0.2", "31.0.0 → 31.0.1"], "Version reads from → to")
        try check(model.rows[2].note == LookUpdates.refusedNote && LookUpdates.refusal(model.updates[2]) == "\(refusal.problem) \(refusal.recovery)",
                  "a refused update's line and note in the core's words")
        try check(model.picked(nil)?.id == "chrome" && model.picked("obs")?.id == "obs", "the first update is picked when none is")
    }

    /// Look v2's toolbar status (LV-B4, owner batch item 37): none on Installed; on Updates the count, up to date, or Homebrew missing.
    private static func toolbarStatusFollowsTheTab() throws {
        try check(LookAppsStatus.of(tab: .installed, homebrewMissing: false, updates: 3) == nil
                  && LookAppsStatus.of(tab: .installed, homebrewMissing: true, updates: nil) == nil, "Installed carries no status")
        try check(LookAppsStatus.of(tab: .updates, homebrewMissing: false, updates: 5) == LookPageStatus(.symbol("arrow.down.circle"), "5 updates available")
                  && LookAppsStatus.of(tab: .updates, homebrewMissing: false, updates: 1)?.text == "1 update available",
                  "Updates counts what is available")
        try check(LookAppsStatus.of(tab: .updates, homebrewMissing: false, updates: 0) == LookPageStatus(.ok, "Homebrew apps up to date"),
                  "no updates says Homebrew's apps are up to date")
        try check(LookAppsStatus.of(tab: .updates, homebrewMissing: true, updates: nil) == LookPageStatus(.warning, "Homebrew isn’t installed"),
                  "Homebrew missing is a warning")
        try check(LookAppsStatus.of(tab: .updates, homebrewMissing: false, updates: nil) == nil, "a list not read yet says nothing")
        let refusal = CaskRefusal(problem: "p", recovery: "r")
        let some = LookUpdates(updates: [CaskUpdate(id: "a", name: "A", from: "1", to: "2", isRunning: true),
                                         CaskUpdate(id: "b", name: "B", from: "1", to: "2", isRunning: false, refusal: refusal),
                                         CaskUpdate(id: "c", name: "C", from: "1", to: "2", isRunning: false)])
        try check(some.attentionCount == 2 && some.countLineWithAttention == "available · 1 ready now · 2 need attention",
                  "the card adds how many cannot run now")
        let ready = LookUpdates(updates: [CaskUpdate(id: "c", name: "C", from: "1", to: "2", isRunning: false)])
        try check(ready.countLineWithAttention == ready.countLine, "no attention line while every update can run")
    }
}
