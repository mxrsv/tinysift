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
        try await aRowsTickIsTheProfile()
        try await aCookiesOnlyProfileCanBeTicked()
        try await aRunningBrowsersProfileCanBeTicked()
        try await cleanQuitsARunningBrowserFirstThenAsks()
        try await aDeclinedQuitLeavesNothingPending()
        try await aBrowserStillRunningAfterItsQuitCleansNothing()
        try await aQuitThatCleansNothingSaysSo()
        print("PASS: 12 Browsers table hero checks (a privacy-only plan reads in cookies, offline data ticked is in the figure and the found total, "
              + "a running browser says to quit it, nothing found, a panel closes when its profile leaves the scan, a row's tick is the profile, "
              + "a cookies-only profile can be ticked, a running browser's profile can be ticked, Clean quits a running browser first, "
              + "a declined quit leaves nothing pending, a browser still running after its quit cleans nothing, a quit that cleans nothing says so)")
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

    /// The Clean scan as core answers it while Chrome runs: Chrome's folders are left out, Safari's is offered.
    private static func chromeRunningFound() -> [FfiCleanCategory] {
        BrowsersPageTests.categories().map { category in
            var category = category
            category.candidates = category.candidates.filter { $0.id == "s-cache" }
            return category
        }
    }

    /// A table page on a scan that found Chrome running (D2): its rows can be ticked, a quit's settle is not waited for.
    private static func makeRunning() async -> (BrowsersState, FakeBrowsersEngine, FakeCleanEngine, () -> Void) {
        let made = await make(BrowsersPageTests.report(chromeRunning: true), found: chromeRunningFound())
        made.0.quitSettle = .zero
        return made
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
        try check(ready.ready && ready.bytes == state.page.plan.bytes && ready.sentence == "4 of 4 profiles",
                  "D2: Chrome's profiles are ticked ahead while it runs: \(ready.sentence)")
        untickSpace(state)
        let hero = BrowsersTableHero.of(state.page, canClean: true)
        try check(!hero.ready && hero.label == "Found" && hero.found > 0, "nothing ticked: found, not ready")
        try check(hero.sentence == "in 4 profiles, quit Chrome to clean", "it says to quit Chrome: \(hero.sentence)")
        try check(BrowsersTableHero.names(["Chrome", "Brave", "Arc"]) == "Chrome, Brave and Arc", "names are joined")
    }

    /// D1 (owner 2026-12-07): a row's tick covers Space and Privacy. On when every cleanable part is ticked, mixed when some, off when
    /// none; a press on off ticks both cleanable parts, on or mixed unticks both. Only Space starts ticked.
    private static func aRowsTickIsTheProfile() async throws {
        let (state, _, _, cleanup) = await make()
        defer { cleanup() }
        let work = try unwrap(state.page.profile(chromeA))
        try check(work.rowTickable && state.rowMark(of: work) == .mixed, "Work starts with Space ticked and Privacy not: mixed")
        state.toggleRow(chromeA)
        try check(state.page.profile(chromeA).map(state.rowMark(of:)) == .off && state.page.plan(chromeA).isEmpty,
                  "a press on mixed unticks both: Work's Clean takes nothing")
        state.toggleRow(chromeA)
        let ticked = try unwrap(state.page.profile(chromeA))
        let plan = state.page.plan(chromeA)
        try check(state.rowMark(of: ticked) == .on && plan.itemIDs == ["a-cache", "a-code", "a-gpu"] && plan.privacy[chromeA]?.cookies == 420,
                  "a press on off ticks Space and Privacy: \(plan.itemIDs) \(plan.cookies)")
        try check(!state.isTicked(.offline, of: ticked), "offline site data stays the panel's alone")
        state.toggle(.privacy, of: chromeA)
        try check(state.page.profile(chromeA).map(state.rowMark(of:)) == .mixed, "Privacy unticked in the panel: mixed")
        state.toggleRow(chromeA)
        try check(state.page.profile(chromeA).map(state.rowMark(of:)) == .off, "a press on mixed unticks both")
        // Safari: its Privacy is not read, so Space alone decides, and it starts on.
        try check(state.page.profile(safari).map(state.rowMark(of:)) == .on, "a profile whose only cleanable part is ticked is on")

        let (locked, _, _, lockedCleanup) = await make(BrowsersPageTests.report(safariIssue: .permissionDenied))
        defer { lockedCleanup() }
        let safariProfile = try unwrap(locked.page.profile(safari))
        let before = locked.page.plan(safari)
        locked.toggleRow(safari)
        try check(!safariProfile.rowTickable && locked.page.plan(safari) == before, "a profile macOS refuses to read cannot be ticked")
    }

    /// D1: a profile with cookies to clean and no cache is tickable, and its plan is its Privacy (owner: "Brave/Firefox had 0 MB but
    /// cookies, and could not be ticked").
    private static func aCookiesOnlyProfileCanBeTicked() async throws {
        let found = BrowsersPageTests.categories().map { category in
            var category = category
            category.candidates = category.candidates.filter { $0.id != "b-cache" }
            return category
        }
        let (state, _, _, cleanup) = await make(found: found)
        defer { cleanup() }
        let home = try unwrap(state.page.profile(chromeB))
        try check(!home.canTick(.space) && home.canTick(.privacy) && home.rowTickable && state.rowMark(of: home) == .off,
                  "Home has no cache but 3 cookies: tickable, off at the start")
        state.toggleRow(chromeB)
        let plan = state.page.plan(chromeB)
        try check(state.page.profile(chromeB).map(state.rowMark(of:)) == .on && plan.itemIDs.isEmpty && plan.privacy[chromeB]?.cookies == 3,
                  "ticked, its plan is its Privacy: \(plan)")
        try check(state.page.plan.privacy[chromeB] != nil, "Clean All takes it too")
    }

    /// D2: a running browser's profile can be ticked; its ticked parts count in the plan and the figure, and the plan names the
    /// browser to quit first.
    private static func aRunningBrowsersProfileCanBeTicked() async throws {
        let (state, _, _, cleanup) = await makeRunning()
        defer { cleanup() }
        let work = try unwrap(state.page.profile(chromeA))
        try check(work.browser.isRunning && work.canTick(.space) && work.canTick(.privacy) && !work.canTick(.offline) && work.rowTickable,
                  "Work's Space and Privacy can be ticked while Chrome runs; offline data cannot")
        state.toggleRow(chromeA)
        state.toggleRow(chromeA)
        let plan = state.page.plan
        try check(state.page.profile(chromeA).map(state.rowMark(of:)) == .on, "Work is ticked")
        try check(plan.waiting == [chromeA] && plan.privacy[chromeA]?.cookies == 420 && plan.quitFirst.map(\.kind) == [.chrome],
                  "the plan holds Work's Space and Privacy, and Chrome to quit first: \(plan)")
        try check(plan.bytes == (150 + 20) * mb && plan.itemIDs == ["s-cache"], "the figure counts Work's measured Space and Safari's item: \(plan.bytes)")
        let hero = BrowsersTableHero.of(state.page, canClean: true)
        try check(hero.ready && hero.bytes == plan.bytes, "the hero reads the plan")
    }

    /// D2: Clean with a running browser in the plan asks to quit it first and writes nothing meanwhile; once it has quit, the page scans
    /// again (ticks kept by key) and asks for the Clean on the new plan, whose confirmation names the cookies.
    private static func cleanQuitsARunningBrowserFirstThenAsks() async throws {
        let (state, browsers, cleanEngine, cleanup) = await makeRunning()
        defer { cleanup() }
        state.toggleRow(safari)
        state.toggleRow(chromeA)
        state.toggleRow(chromeA)
        let scansBefore = await browsers.scans
        var quitAsked: [String] = []
        var cleanedAtQuit: [String] = []
        let quit: BrowsersState.QuitBrowser = { browser in
            quitAsked.append(browser.name)
            cleanedAtQuit = await browsers.cleaned
            // The person confirms; Chrome quits, so the next scans find it closed and Clean offers its folders.
            await browsers.use(BrowsersPageTests.report())
            await cleanEngine.useCategories(BrowsersPageTests.categories())
            return .gone
        }
        var asked: [ConfirmationCopy] = []
        let start = state.requestClean(quit: quit) { copy, decide in
            asked.append(copy)
            decide(true)
        }
        try check(start == .asking && state.quitThenClean?.browser.kind == .chrome && state.isWorking, "Clean asks to quit Chrome first")
        await state.quitting?.value
        for _ in 0..<400 where state.notice == nil { try await Task.sleep(for: .milliseconds(5)) }
        await state.running?.value
        let scansAfter = await browsers.scans
        let previews = await cleanEngine.previewRequests
        let cleaned = await browsers.cleaned
        try check(quitAsked == ["Google Chrome"] && cleanedAtQuit.isEmpty, "one quit, asked before anything was written")
        try check(scansAfter == scansBefore + 1, "the page scanned again after the quit: \(scansAfter - scansBefore)")
        try check(asked.count == 1 && asked[0].message.contains("420 cookies"), "then the Clean's own confirmation, naming the cookies")
        try check(Set(previews.last ?? []).isSuperset(of: ["a-cache", "a-code", "a-gpu"]) && !(previews.last ?? []).contains("s-cache"),
                  "Work's folders, offered now Chrome is closed, are in the consent; unticked Safari is not: \(previews.last ?? [])")
        try check(cleaned == ["7 chrome Default"], "Work's privacy write ran after the quit: \(cleaned)")
        try check(state.quitThenClean == nil && !state.isWorking, "nothing waits any more")
    }

    /// D2: a quit declined (or refused, or still open) cleans nothing and leaves nothing pending: no scan, no preview, no write.
    private static func aDeclinedQuitLeavesNothingPending() async throws {
        for answer in [AppQuitResult.declined, .refused("2 copies of Chrome are running"), .stillOpen, .blocked] {
            let (state, browsers, cleanEngine, cleanup) = await makeRunning()
            defer { cleanup() }
            state.toggleRow(chromeA)
            state.toggleRow(chromeA)
            let scansBefore = await browsers.scans
            var asked = 0
            let quit: BrowsersState.QuitBrowser = { _ in answer }
            let start = state.requestClean(quit: quit) { _, decide in
                asked += 1
                decide(true)
            }
            await state.quitting?.value
            let scansAfter = await browsers.scans
            let previews = await cleanEngine.previewRequests
            let cleaned = await browsers.cleaned
            try check(start == .asking && asked == 0 && previews.isEmpty && cleaned.isEmpty && scansAfter == scansBefore,
                      "\(answer): nothing is asked, scanned or cleaned")
            try check(state.quitThenClean == nil && !state.isWorking && state.notice == nil, "\(answer): nothing is left pending")
            try check(state.page.plan.quitFirst.map(\.kind) == [.chrome], "\(answer): the ticks stay for the next press")
        }
    }

    /// A press that quit a browser and then cleans nothing says which: a second quit declined, or nothing left to take.
    private static func aQuitThatCleansNothingSaysSo() async throws {
        var both = BrowsersPageTests.report(chromeRunning: true)
        both.browsers = both.browsers.map { browser in
            var browser = browser
            browser.running = true
            return browser
        }
        let (state, browsers, cleanEngine, cleanup) = await make(both, found: [])
        defer { cleanup() }
        state.quitSettle = .zero
        var asked: [String] = []
        let declinesSecond: BrowsersState.QuitBrowser = { browser in
            asked.append(browser.shortName)
            guard asked.count == 1 else { return .declined }
            var after = both
            after.browsers = after.browsers.map { other in
                var other = other
                if other.kind == browser.kind { other.running = false }
                return other
            }
            await browsers.use(after)
            await cleanEngine.useCategories(BrowsersPageTests.categories())
            return .gone
        }
        state.requestClean(quit: declinesSecond) { _, decide in decide(true) }
        await state.quitting?.value
        for _ in 0..<400 where asked.count < 2 || state.quitThenClean != nil { try await Task.sleep(for: .milliseconds(5)) }
        let cleaned = await browsers.cleaned
        try check(asked.count == 2 && cleaned.isEmpty && state.notice?.detail == BrowsersCopy.quitButNothingCleaned([asked[0]]),
                  "the declined second quit says the first browser was quit: \(state.notice?.detail ?? "nil")")

        let (one, engine, found, done) = await makeRunning()
        defer { done() }
        one.toggle(.privacy, of: chromeA)
        if !one.page.plan(chromeA).privacy.isEmpty { one.toggle(.privacy, of: chromeA) }
        let nothingLeft: BrowsersState.QuitBrowser = { _ in
            await engine.use(BrowsersPageTests.report())
            await found.useCategories(chromeRunningFound())
            return .gone
        }
        one.requestClean(profile: chromeA, quit: nothingLeft) { _, decide in decide(true) }
        await one.quitting?.value
        try check(one.notice?.detail == BrowsersCopy.quitButNothingCleaned(["Chrome"]),
                  "nothing left after the quit says so: \(one.notice?.detail ?? "nil")")
    }

    /// D2: core still counts a process of the browser after its quit: no Clean is asked for (core would refuse it), and the notice says so.
    private static func aBrowserStillRunningAfterItsQuitCleansNothing() async throws {
        let (state, browsers, _, cleanup) = await makeRunning()
        defer { cleanup() }
        state.toggleRow(chromeA)
        state.toggleRow(chromeA)
        var asked = 0
        let quit: BrowsersState.QuitBrowser = { _ in .gone }
        state.requestClean(quit: quit) { _, decide in
            asked += 1
            decide(true)
        }
        await state.quitting?.value
        let cleaned = await browsers.cleaned
        try check(asked == 0 && cleaned.isEmpty && state.quitThenClean == nil, "nothing is asked or written")
        try check(state.notice?.detail == BrowsersCopy.quitLeftover("Chrome") && state.quitScanned.contains("com.google.Chrome"),
                  "the notice says a copy still runs: \(state.notice?.detail ?? "nil")")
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
        try check(state.detail == chromeB, "a click opens the panel on the profile")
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

    private static func unwrap<Value>(_ value: Value?, _ message: String = "missing value") throws -> Value {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }
}
