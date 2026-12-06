import Foundation
import TinyEngine

/// The Browsers table page's hero row (`BrowsersTableHero`) and its detail panel's state, on `FakeCleanEngine` and `FakeBrowsersEngine`:
/// the figure is what the one forward button takes, and a panel never outlives its profile.
@MainActor enum BrowsersTableHeroTests {
    private typealias T = CleanTests
    private static let chromeA = BrowserProfileKey(kind: .chrome, profileID: "Default")
    private static let chromeB = BrowserProfileKey(kind: .chrome, profileID: "Profile 1")
    private static let safari = BrowserProfileKey(kind: .safari, profileID: "")
    private static let mb: UInt64 = 1_000_000

    static func run() async throws {
        try await aPrivacyOnlyPlanReadsInCookies()
        try await offlineDataTickedJoinsTheFigureAndTheFound()
        try await aRunningBrowserSaysToQuitIt()
        try await nothingFoundSaysSo()
        try await aProfileThatLeavesTheScanClosesItsPanel()
        print("PASS: 5 Browsers table hero checks (a privacy-only plan reads in cookies, offline data ticked is in the figure and the found total, "
              + "a running browser says to quit it, nothing found, a panel closes when its profile leaves the scan)")
    }

    private static func make(_ report: FfiBrowsersReport = BrowsersPageTests.report(), found: [FfiCleanCategory] = BrowsersPageTests.categories())
        async -> (BrowsersState, FakeBrowsersEngine, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(found)
        await engine.streamRemoval()
        let browsersEngine = FakeBrowsersEngine(report: report)
        let state = BrowsersState(engine: browsersEngine, clean: clean, actions: clean.actions)
        state.safariData = { .observed("readable") }
        await state.scan()?.value
        return (state, browsersEngine, engine, cleanup)
    }

    private static func untickSpace(_ state: BrowsersState) {
        for profile in state.page.profiles where state.isTicked(.space, of: profile) { state.toggle(.space, of: profile.key) }
    }

    private static func aPrivacyOnlyPlanReadsInCookies() async throws {
        let (state, _, _, cleanup) = await make()
        defer { cleanup() }
        untickSpace(state)
        state.toggle(.privacy, of: chromeA)
        let page = state.page
        let hero = BrowsersTableHero.of(page, canClean: true)
        try check(page.plan.bytes == 0 && !page.plan.privacy.isEmpty, "only Privacy is ticked")
        try check(hero.ready && hero.label == "Ready to clean", "it is ready to clean")
        try check(hero.written == BrowsersCopy.cleanFigure(page.plan) && hero.written?.contains("cookies") == true,
                  "the hero says what the button says, not 0 MB: \(hero.written ?? "nil")")
        try check(hero.sentence == "1 of 4 profiles", "one profile of four: \(hero.sentence)")
    }

    private static func offlineDataTickedJoinsTheFigureAndTheFound() async throws {
        let (state, _, _, cleanup) = await make()
        defer { cleanup() }
        let before = BrowsersTableHero.of(state.page, canClean: true)
        try check(before.found == 275 * mb && before.bytes == 205 * mb && before.written == nil,
                  "found counts Space and offline data (275 MB), the plan only the ticked Space (205 MB): \(before.found) \(before.bytes)")
        try check(before.share < 1, "the strip is not full while offline data is unticked")
        state.toggle(.offline, of: chromeA)
        let after = BrowsersTableHero.of(state.page, canClean: true)
        try check(after.bytes == state.page.plan.bytes && after.bytes == 275 * mb, "the figure is the plan's: \(after.bytes)")
        try check(after.share == 1, "the strip reads the same plan as the button: \(after.share)")
    }

    private static func aRunningBrowserSaysToQuitIt() async throws {
        let (state, _, _, cleanup) = await make(BrowsersPageTests.report(chromeRunning: true))
        defer { cleanup() }
        let ready = BrowsersTableHero.of(state.page, canClean: true)
        try check(ready.ready && ready.bytes == 20 * mb && ready.sentence == "1 of 4 profiles", "Safari alone is ticked: \(ready.sentence)")
        untickSpace(state)
        let hero = BrowsersTableHero.of(state.page, canClean: true)
        try check(!hero.ready && hero.label == "Found" && hero.found > 0, "nothing ticked: found, not ready")
        try check(hero.sentence == "in 4 profiles, quit Chrome to clean", "it says to quit Chrome: \(hero.sentence)")
        try check(BrowsersTableHero.names(["Chrome", "Brave", "Arc"]) == "Chrome, Brave and Arc", "names are joined")
    }

    private static func nothingFoundSaysSo() async throws {
        let empty = FfiBrowsersReport(generation: 1, browsers: [
            FfiBrowser(kind: .chrome, name: "Google Chrome", bundleId: "com.google.Chrome", running: false, profiles: [
                BrowsersPageTests.profile("Default", "Work", privacy: BrowsersPageTests.privacy())], issue: nil)])
        let (state, _, _, cleanup) = await make(empty, found: [])
        defer { cleanup() }
        let hero = BrowsersTableHero.of(state.page, canClean: true)
        try check(!hero.ready && hero.found == 0 && hero.sentence == "in 1 profile, nothing to clean", "nothing to clean: \(hero.sentence)")
    }

    private static func aProfileThatLeavesTheScanClosesItsPanel() async throws {
        let (state, engine, cleanEngine, cleanup) = await make()
        defer { cleanup() }
        state.openDetail(chromeB)
        try check(state.detail == chromeB && state.selected == chromeB, "a click opens the panel on the profile")
        let first = BrowsersPageTests.report()
        let without = FfiBrowsersReport(generation: 8, browsers: first.browsers.map { browser in
            var browser = browser
            browser.profiles = browser.profiles.filter { $0.id != chromeB.profileID }
            return browser
        })
        await engine.use(without)
        // The page's categories no longer name the profile either (its items were cleaned or are gone).
        let gone = BrowsersPageTests.categories().map { category -> FfiCleanCategory in
            var category = category
            category.candidates = category.candidates.filter { $0.id != "b-cache" }
            return category
        }
        await cleanEngine.useCategories(gone)
        await state.scan()?.value
        try check(state.page.profile(chromeB) == nil, "the profile is out of the scan")
        try check(state.detail == nil, "its panel closed with it")
    }
}
