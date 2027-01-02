import Foundation
import TinyEngine

/// The Browsers page's state (B8, B12, B25, B28, B32, B33; R6, R8, R12;
/// task 08), on `FakeCleanEngine` and `FakeBrowsersEngine`: nothing is read from a browser and nothing is removed.
@MainActor enum BrowsersPageTests {
    private typealias T = CleanTests
    private static let chromeA = BrowserProfileKey(kind: .chrome, profileID: "Default")
    private static let chromeB = BrowserProfileKey(kind: .chrome, profileID: "Profile 1")
    private static let safari = BrowserProfileKey(kind: .safari, profileID: "")
    private static let mb: UInt64 = 1_000_000

    static func run() async throws {
        try await itemsAreFiledUnderTheirProfileByEvidence()
        try await theFigureIsTheSumOfTheTickedParts()
        try await onlySpaceIsTickedAhead()
        try await aRunningBrowserShowsItsFiguresWithNoItemToTake()
        try await privacyAsksAndCleansThroughTheEngine()
        try await cachesAndPrivacyShareOneConfirmation()
        try await aRefusalForARunningBrowserShowsTheQuitLineAndKeepsTheConsent()
        try await anEmptyHistoryAndARefusedReadAreSaid()
        try await privacyWritesHoldTheAppsGuard()
        try await historyCountsWhereTheWriteTakesIt()
        try await cleanIsNeverASilentNoOp()
        try await safarisProbeShowsTheAccessLine()
        try await aCachesOnlyCleanSaysWhereTheyWent()
        try await aFailedUndoStaysOfferedUnlessCoreEndedIt()
        try await aQuitBrowserIsScannedAgain()
        try await aProfilesCleanTakesItsOwnTicksAlone()
        try await gpuCachesJoinTheirProfilesSpace()
        try await anItemAProcessHoldsIsInNoPartAndNoFigure()
        try await smartCleansScanKeepsTheRowsFigure()
        try await aRunningCleanShowsItsCountAndStopEndsIt()
        print("PASS: 19 Browsers page checks (a running Clean shows its count and Stop ends it before the privacy writes, grouping by evidence, figure = ticked parts, Space alone ticked ahead, running browser, "
              + "privacy confirmation and Undo, one confirmation, running refusal, empty history and Full Disk Access, "
              + "the app's guard and marker, history counts, no silent no-op, Safari's probe, caches go to the Trash, "
              + "a failed Undo can be tried again, a quit browser is scanned again, a profile's own Clean, "
              + "an item a process holds is left out, GPU caches in their profile's Space, the row's figure through Smart Clean's scan)")
    }

    // MARK: Fixtures

    static func evidence(_ key: BrowserProfileKey, _ name: String) -> [FfiEvidence] {
        [.browserProfile(browser: key.kind == .safari ? "Safari" : "Google Chrome", kind: key.kind, profileId: key.profileID, profileName: name)]
    }

    private static func item(_ id: String, _ key: BrowserProfileKey, _ folder: String, _ megabytes: UInt64) -> FfiCleanCandidate {
        T.candidate(id, risk: .review, size: megabytes * mb, path: "/Users/alice/Library/Caches/\(key.kind)/\(key.profileID)/\(folder)",
                    evidence: evidence(key, key.profileID))
    }

    static func categories() -> [FfiCleanCategory] {
        let orphan = BrowserProfileKey(kind: .chrome, profileID: "Profile 9")
        return [
            T.category("browser-caches", risk: .review, candidates: [
                item("a-cache", chromeA, "Cache", 100), item("a-code", chromeA, "Code Cache", 40), item("a-gpu", chromeA, "GPUCache", 10),
                item("b-cache", chromeB, "Cache", 30), item("s-cache", safari, "com.apple.Safari", 20), item("o-cache", orphan, "Cache", 5)]),
            T.category("browser-offline-data", risk: .review, candidates: [item("a-sw", chromeA, "CacheStorage", 70)], comesBack: .trashOnly),
        ]
    }

    static func privacy(trackers: UInt64 = 0, old: UInt64 = 0, kept: UInt64 = 0, history: UInt64 = 0, empty: Bool = false,
                        issue: FfiBrowserIssueKind? = nil) -> FfiProfilePrivacy {
        FfiProfilePrivacy(supported: issue == nil, issue: issue.map { FfiBrowserIssue(kind: $0, path: nil, detail: "fixture") }, trackers: trackers, old: old,
                          kept: kept, trackerSites: 0, oldSites: 0, oldHistoryEntries: history, historyIsEmpty: empty)
    }

    static func profile(_ id: String, _ name: String, account: String? = nil, privacy: FfiProfilePrivacy, cacheBytes: UInt64 = 0) -> FfiBrowserProfile {
        FfiBrowserProfile(id: id, name: name, userName: account, avatar: FfiProfileAvatar(iconIndex: nil, usesAccountPicture: false, accountPicture: nil),
                          highlightColor: nil, space: FfiProfileSpace(cacheBytes: cacheBytes, codeCacheBytes: 0, otherBytes: 0, offlineBytes: 0),
                          privacy: privacy, extensions: [], extensionsIssue: nil)
    }

    static func report(chromeRunning: Bool = false, safariIssue: FfiBrowserIssueKind = .notSupported, emptyHistory: Bool = false,
                       work: FfiProfilePrivacy? = nil) -> FfiBrowsersReport {
        FfiBrowsersReport(generation: 7, browsers: [
            FfiBrowser(kind: .chrome, name: "Google Chrome", bundleId: "com.google.Chrome", running: chromeRunning, profiles: [
                profile("Default", "Work", account: "me@example.com",
                        privacy: work ?? privacy(trackers: 400, old: 20, kept: 900, history: 12, empty: emptyHistory), cacheBytes: 150 * mb),
                profile("Profile 1", "Home", privacy: privacy(trackers: 3, kept: 10)),
            ], issue: nil),
            FfiBrowser(kind: .safari, name: "Safari", bundleId: "com.apple.Safari", running: false, profiles: [
                profile("", "Safari", privacy: privacy(issue: safariIssue))], issue: nil),
        ])
    }

    private static func make(_ report: FfiBrowsersReport = report(), safariData: PermissionObservation = .observed("readable"),
                             found: [FfiCleanCategory] = categories())
        async -> (BrowsersState, FakeCleanEngine, FakeBrowsersEngine, () -> Void) {
        let (state, engine, browsers, _, cleanup) = await made(report, safariData: safariData, found: found)
        return (state, engine, browsers, cleanup)
    }

    /// `make` with the marker folder the shared guard writes to. No check reads this Mac's Safari folder: the probe is a fake.
    private static func made(_ report: FfiBrowsersReport = report(), safariData: PermissionObservation = .observed("readable"),
                             found: [FfiCleanCategory] = categories())
        async -> (BrowsersState, FakeCleanEngine, FakeBrowsersEngine, InFlightMarker, () -> Void) {
        let (clean, engine, marker, cleanup) = T.make()
        await engine.useCategories(found)
        await engine.streamRemoval()
        let browsersEngine = FakeBrowsersEngine(report: report)
        let state = BrowsersState(engine: browsersEngine, clean: clean, actions: clean.actions)
        state.safariData = { safariData }
        await state.scan()?.value
        return (state, engine, browsersEngine, marker, cleanup)
    }

    /// Unticks every Space part, so only what a check ticks is taken.
    private static func untickSpace(_ state: BrowsersState) {
        for profile in state.page.profiles where state.isTicked(.space, of: profile) { state.toggle(.space, of: profile.key) }
    }

    /// Waits for the run a confirmation started, and its notice.
    private static func settle(_ state: BrowsersState) async throws {
        for _ in 0..<400 where state.notice == nil { try await Task.sleep(for: .milliseconds(5)) }
        await state.running?.value
    }

    // MARK: Checks

    private static func itemsAreFiledUnderTheirProfileByEvidence() async throws {
        let (state, engine, _, cleanup) = await make()
        defer { cleanup() }
        let requested = await engine.requestedIDs
        try check(requested == [["browser-caches", "browser-offline-data", "browser-profiles"]], "one Clean scan of the three categories: \(requested)")
        let page = state.page
        try check(page.groups.map(\.browser.kind) == [.chrome, .safari], "browsers in core's order")
        try check(page.groups[0].profiles.map(\.key.profileID) == ["Default", "Profile 1", "Profile 9"],
                  "Chrome's two profiles, then the one only the evidence names: \(page.groups[0].profiles.map(\.key.profileID))")
        let work = try require(page.profile(chromeA), "missing value")
        try check(work.name == "Work" && work.account == "me@example.com", "the profile's name and account come from the scan")
        try check(work.space.bytes?.ids == ["a-cache", "a-code", "a-gpu"] && work.space.bytes?.bytes == 150 * mb, "Space is its three folders")
        try check(work.space.bytes?.byKind == [.cache: 100 * mb, .codeCache: 40 * mb, .other: 10 * mb], "the legend splits by folder")
        try check(work.offline.bytes?.ids == ["a-sw"] && work.offline.bytes?.bytes == 70 * mb, "offline site data is its own part")
        try check(page.profile(safari)?.space.bytes?.ids == ["s-cache"] && page.profile(safari)?.solo == true, "Safari is one profile")
        try check(page.profile(BrowserProfileKey(kind: .chrome, profileID: "Profile 9"))?.name == "Profile 9", "an unlisted profile keeps its key")
    }

    /// CE-A7 (owner, 2026-11-30): `browser-profiles` sits on the Browser Caches card, so the page that card opens shows its items in each
    /// profile's Space; one at the browser's data root joins the first profile instead of making a profile of its own.
    private static func gpuCachesJoinTheirProfilesSpace() async throws {
        let root = BrowserProfileKey(kind: .chrome, profileID: "")
        let gpu = T.category("browser-profiles", risk: .review, candidates: [item("a-dawn", chromeA, "DawnCache", 8), item("root-shader", root, "GrShaderCache", 2)])
        let (state, _, _, cleanup) = await make(found: categories() + [gpu])
        defer { cleanup() }
        let page = state.page
        let work = try require(page.profile(chromeA), "missing value")
        try check(work.space.bytes?.ids == ["a-cache", "a-code", "a-gpu", "a-dawn", "root-shader"] && work.space.bytes?.bytes == 160 * mb,
                  "Space holds the profile's GPU caches and the browser root's: \(String(describing: work.space.bytes?.ids))")
        try check(page.groups[0].profiles.map(\.key.profileID) == ["Default", "Profile 1", "Profile 9"], "no profile is made for the data root")
        try check(page.plan.itemIDs.isSuperset(of: ["a-dawn", "root-shader"]), "Clean All takes them with the ticked Space")
    }

    private static func theFigureIsTheSumOfTheTickedParts() async throws {
        let (state, _, _, cleanup) = await make()
        defer { cleanup() }
        state.toggle(.offline, of: chromeA)
        state.toggle(.space, of: chromeB)
        let page = state.page
        let ticked = page.profiles.flatMap { profile in
            [BrowserPart.space, .offline].filter { state.isTicked($0, of: profile) }.map { part in
                (part == .space ? profile.space : profile.offline).bytes?.bytes ?? 0
            }
        }
        try check(page.plan.bytes == ticked.reduce(0, +) && page.plan.bytes == (150 + 70 + 20 + 5) * mb,
                  "B28: the button is the ticked parts added up: \(page.plan.bytes)")
        try check(!page.plan.itemIDs.contains("b-cache") && page.plan.itemIDs.contains("a-sw"), "only the ticked parts' items go to the preview")
    }

    /// Code review of #120: Smart Clean's scan reads the page's two categories, so the page holds its Clean, but the sidebar row
    /// keeps the found total the last scan left until that scan replaces it; only the page's own scan hides the row's figure.
    private static func smartCleansScanKeepsTheRowsFigure() async throws {
        let (state, engine, _, cleanup) = await make()
        defer { cleanup() }
        let figure = try require(state.foundTotal, "missing value")
        await engine.holdDiscovery()
        SmartCleanRefreshPageRules.scan(state.clean)
        try check(state.isScanning && !state.ownScanRunning, "Smart Clean's scan of the same categories holds the page, and is not its own")
        try check(state.foundTotal == figure, "the row keeps its found total through Smart Clean's scan: \(String(describing: state.foundTotal))")
        await engine.releaseDiscovery()
        for _ in 0..<2_000 where state.clean.phase == .scanning { try await Task.sleep(for: .milliseconds(1)) }
        try check(state.clean.phase != .scanning, "Smart Clean's scan ends")
        await engine.holdDiscovery()
        let own = state.scan()
        try check(own != nil && state.ownScanRunning, "the page's own scan hides the figure")
        await engine.releaseDiscovery()
        await own?.value
        try check(state.foundTotal != nil && !state.ownScanRunning, "the figure is back when the page's own scan ends")
    }

    private static func onlySpaceIsTickedAhead() async throws {
        let (state, _, _, cleanup) = await make()
        defer { cleanup() }
        let work = try require(state.page.profile(chromeA), "missing value")
        try check(state.isTicked(.space, of: work) && !state.isTicked(.offline, of: work) && !state.isTicked(.privacy, of: work),
                  "Space ahead; Offline site data and Privacy never (B33)")
        try check(!CleanCatalog.tickedAhead.contains("browser-offline-data") && CleanState.requestableIDs.contains("browser-offline-data"),
                  "Clean ticks offline data ahead nowhere, and a scan may ask for it")
        try check(state.page.plan.privacy.isEmpty && state.page.plan.cookies == 0, "no cookie is taken unless Privacy is ticked")
    }

    private static func aRunningBrowserShowsItsFiguresWithNoItemToTake() async throws {
        let (state, engine, _, cleanup) = await make(report(chromeRunning: true))
        defer { cleanup() }
        // As core does: a running browser's folders are not offered by the Clean scan.
        await engine.useCategories([T.category("browser-caches", risk: .review, candidates: [item("s-cache", safari, "com.apple.Safari", 20)])])
        state.dismissNotice()
        await state.scan()?.value
        let work = try require(state.page.profile(chromeA), "missing value")
        try check(work.browser.isRunning && work.space.bytes?.bytes == 150 * mb && work.space.bytes?.ids.isEmpty == true,
                  "the running browser shows core's measure, with no item to take")
        try check(work.canTick(.space) && work.canTick(.privacy) && !work.canTick(.offline), "D2: Space and Privacy can be ticked, offline data cannot")
        try check(state.page.plan.itemIDs == ["s-cache"], "with no item of the running browser, the button takes only Safari's cache")
    }

    private static func privacyAsksAndCleansThroughTheEngine() async throws {
        let (state, engine, browsers, cleanup) = await make()
        defer { cleanup() }
        state.toggle(.space, of: chromeA)
        state.toggle(.space, of: chromeB)
        state.toggle(.space, of: safari)
        state.toggle(.space, of: BrowserProfileKey(kind: .chrome, profileID: "Profile 9"))
        state.toggle(.privacy, of: chromeA)
        var asked: [ConfirmationCopy] = []
        var answer: (@MainActor (Bool) -> Void)?
        try check(state.requestClean { copy, decide in asked.append(copy); answer = decide } == .asking, "Clean asks")
        try check(state.confirming, "the page knows its question is open, so a queued scan waits for the answer")
        try check(asked.count == 1 && asked[0].message.contains("420 cookies") && asked[0].message.contains(BrowsersCopy.staysSignedIn),
                  "the ConfirmDialog names the cookies and that the person stays signed in: \(asked.first?.message ?? "")")
        let calls = await engine.callLog
        try check(!calls.contains("preview"), "Privacy alone builds no Clean preview")
        answer?(true)
        try check(!state.confirming, "and that it was answered")
        try await settle(state)
        let cleaned = await browsers.cleaned
        try check(cleaned == ["7 chrome Default"], "the write names the scan's generation and the profile: \(cleaned)")
        try check(state.notice?.undo.count == 1 && state.notice?.title == BrowsersCopy.cleaned(bytes: 0, cookies: 420, history: 12),
                  "the notice offers Undo and counts what the write took: \(state.notice?.title ?? "")")
        try check(state.page.profile(chromeA)?.privacy.counts?.cookies == 0, "the counts read as taken")
        try check(state.scan() == nil, "B25: no scan while Undo is offered")
        await state.undo()?.value
        let undone = await browsers.undone
        try check(undone == ["chrome Default u-Default"] && state.page.profile(chromeA)?.privacy.counts?.cookies == 420, "Undo puts the counts back")
        try check(state.page.profile(chromeA)?.canTick(.privacy) == false, "the consent stays spent after Undo: a new scan gives a new one")
        await state.scan()?.value
        try check(state.page.profile(chromeA)?.canTick(.privacy) == true, "after a scan Privacy can be cleaned again")
    }

    /// Status audit 2026-12-11: a running Clean said only `Cleaning…` on its button, with no count and no Stop. The page now floats the
    /// run's count with Stop; Stop ends the cache run where it is and the privacy writes confirmed with it do not start.
    private static func aRunningCleanShowsItsCountAndStopEndsIt() async throws {
        let (state, engine, browsers, cleanup) = await make()
        defer { cleanup() }
        await engine.streamRemoval(pausingAfter: 1)
        state.toggle(.privacy, of: chromeB)
        try check(state.runNotice == nil, "no notice before a Clean")
        state.requestClean { _, decide in decide(true) }
        for _ in 0..<400 where !(await engine.streamPaused) { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<400 where state.runNotice?.title.hasPrefix("\(CleanCopy.cleaning) 0 of ") != true { try await Task.sleep(for: .milliseconds(5)) }
        let running = try require(state.runNotice, "missing value")
        try check(running.title.hasPrefix("\(CleanCopy.cleaning) 0 of ") && running.canStop && running.stopTitle == PageCleanRunNotice.stop,
                  "the run's count with Stop: \(running)")
        state.stopClean()
        let stopping = try require(state.runNotice, "missing value")
        try check(!stopping.canStop && stopping.stopTitle == PageCleanRunNotice.stopping, "Stop reads Stopping… once pressed: \(stopping)")
        await engine.resumeStream()
        try await settle(state)
        let cleaned = await browsers.cleaned
        try check(state.clean.report?.stopped == .cancelled, "the cache run ended where Stop found it")
        try check(cleaned.isEmpty && state.notice?.detail == BrowsersCopy.privacyStayed,
                  "the privacy write confirmed with it did not start, and the notice says so: \(cleaned) \(state.notice?.detail ?? "nil")")
        try check(state.runNotice == nil && !state.stopping, "the run's notice gives way to the Clean's own")
    }

    private static func cachesAndPrivacyShareOneConfirmation() async throws {
        let (state, engine, browsers, cleanup) = await make()
        defer { cleanup() }
        state.toggle(.privacy, of: chromeB)
        var asked: [ConfirmationCopy] = []
        state.requestClean { copy, decide in asked.append(copy); decide(true) }
        try await settle(state)
        let previews = await engine.previewRequests
        let executed = await engine.executed
        let cleaned = await browsers.cleaned
        try check(asked.count == 1 && asked[0].message.contains(BrowsersCopy.staysSignedIn), "one confirmation names caches and cookies")
        try check(Set(previews.last ?? []) == ["a-cache", "a-code", "a-gpu", "b-cache", "s-cache", "o-cache"],
                  "consent is exactly the ticked items: \(previews.last ?? [])")
        try check(executed.count == 1 && cleaned == ["7 chrome Profile 1"], "the caches run, then the privacy write")
        try check(state.notice?.title == BrowsersCopy.cleaned(bytes: 205 * mb, cookies: 3), "the notice says what both took: \(state.notice?.title ?? "")")
        try check(state.page.plan.itemIDs.isEmpty, "what the run took leaves the button")
    }

    private static func aRefusalForARunningBrowserShowsTheQuitLineAndKeepsTheConsent() async throws {
        let (state, _, browsers, cleanup) = await make()
        defer { cleanup() }
        await browsers.refuse(with: .BrowserPrivacyRefused(refusal: .running(kind: .chrome)))
        for key in [chromeA, chromeB, safari, BrowserProfileKey(kind: .chrome, profileID: "Profile 9")] { state.toggle(.space, of: key) }
        state.toggle(.privacy, of: chromeA)
        state.requestClean { _, decide in decide(true) }
        try await settle(state)
        let work = try require(state.page.profile(chromeA), "missing value")
        try check(work.browser.isRunning && state.notice?.mark == .warning && state.notice?.detail?.hasPrefix("Quit Chrome") == true,
                  "core's refusal shows the quit line and says why: \(state.notice?.detail ?? "")")
        try check(state.notice?.undo.isEmpty == true && state.scan() != nil, "nothing to undo, so a scan may start")
    }

    private static func anEmptyHistoryAndARefusedReadAreSaid() async throws {
        let (state, _, _, cleanup) = await make(report(safariIssue: .permissionDenied, emptyHistory: true))
        defer { cleanup() }
        try check(state.page.profile(chromeA)?.privacy.counts?.historyIsEmpty == true, "B32: the empty-history line shows")
        let safariProfile = try require(state.page.profile(safari), "missing value")
        try check(safariProfile.locked && safariProfile.privacy == .locked && !safariProfile.canTick(.space),
                  "macOS refusing the read is the Full Disk Access line, and nothing of it is ticked")
    }

    /// The privacy write and its Undo change a browser's files: each holds the app's one guard with an in-flight marker, as Clean's run
    /// does, so every control gated on `actions.isRunning` waits; both clear after.
    private static func privacyWritesHoldTheAppsGuard() async throws {
        let (state, _, browsers, marker, cleanup) = await made()
        defer { cleanup() }
        untickSpace(state)
        state.toggle(.privacy, of: chromeA)
        let seen = Seen()
        let actions = state.actions
        await browsers.observe { seen.values.append((actions.isRunning, marker.pending.map(\.summary))) }
        state.requestClean { _, decide in decide(true) }
        try await settle(state)
        try check(seen.values.count == 1 && seen.values[0].0 && seen.values[0].1 == [BrowsersCopy.privacySummary(1)],
                  "during the write the guard is held and its marker written: \(seen.values)")
        try check(!actions.isRunning && marker.pending.isEmpty, "both clear after the write")
        await state.undo()?.value
        try check(seen.values.count == 2 && seen.values[1].0 && seen.values[1].1 == [BrowsersCopy.privacyUndoSummary(1)],
                  "Undo holds them too: \(seen.values)")
        try check(!actions.isRunning && marker.pending.isEmpty, "and clears them")
    }

    /// B28: the figure, the dialog and the notice count history entries as well as cookies, only what the write takes.
    private static func historyCountsWhereTheWriteTakesIt() async throws {
        let cases: [(FfiProfilePrivacy, figure: String, title: String, notice: String)] = [
            (privacy(trackers: 492), "492 cookies", "Clean 492 cookies?", "Cleaned 492 cookies"),
            (privacy(history: 48), "48 history entries", "Clean 48 history entries?", "Cleaned 48 history entries"),
            (privacy(trackers: 490, old: 2, history: 48), "492 cookies · 48 history entries", "Clean 492 cookies and 48 history entries?",
             "Cleaned 492 cookies · 48 history entries"),
        ]
        for (work, figure, title, notice) in cases {
            let (state, _, _, cleanup) = await make(report(work: work))
            defer { cleanup() }
            untickSpace(state)
            state.toggle(.privacy, of: chromeA)
            try check(BrowsersCopy.cleanFigure(state.page.plan) == figure, "the button: \(BrowsersCopy.cleanFigure(state.page.plan) ?? "")")
            var asked: ConfirmationCopy?
            state.requestClean { copy, decide in asked = copy; decide(true) }
            try check(asked?.title == title, "the dialog: \(asked?.title ?? "")")
            let historyOnly = work.trackers + work.old == 0
            try check(asked?.message.contains(BrowsersCopy.staysSignedIn) == !historyOnly, "signed in is said only when cookies go: \(asked?.message ?? "")")
            if historyOnly { try check(asked?.message.hasPrefix("48 history entries older than 90 days go, on this Mac only.") == true, "\(asked?.message ?? "")") }
            try await settle(state)
            try check(state.notice?.title == notice && state.notice?.mark == .ok, "the notice: \(state.notice?.title ?? "")")
        }
        try check(BrowsersCopy.historyEntries(1) == "1 history entry", "one entry reads singular")
    }

    /// Clean is off with the reason whenever Clean's path would refuse the press, and a confirmed Clean whose cache part could not run
    /// runs nothing and says so: Privacy is never dropped without a word.
    private static func cleanIsNeverASilentNoOp() async throws {
        let (state, engine, browsers, cleanup) = await make()
        defer { cleanup() }
        state.toggle(.privacy, of: chromeA)
        let other = UUID()
        try check(state.actions.beginTracked(other, summary: "Quit"), "another action holds the guard")
        var shown = 0
        try check(state.cleanHeld == CleanCopy.waitForAction && state.requestClean { _, _ in shown += 1 } == .busy && shown == 0,
                  "another action: Clean is off and says why: \(state.cleanHeld ?? "")")
        state.actions.endTracked(other)
        state.clean.scanElsewhere = { "Storage is scanning" }
        try check(state.cleanHeld == "Storage is scanning. \(CleanCopy.waitForIt)", "a scan elsewhere: \(state.cleanHeld ?? "")")
        untickSpace(state)
        try check(state.cleanHeld == "Storage is scanning. \(CleanCopy.waitForIt)", "Privacy alone waits for it too")
        for profile in state.page.profiles where profile.canTick(.space) { state.toggle(.space, of: profile.key) }
        state.clean.scanElsewhere = { nil }
        try check(state.cleanHeld == nil, "nothing holds it: Clean is on")
        // A scan elsewhere starts while the dialog is open: Clean's path holds the cache run, and the privacy write does not run alone.
        state.requestClean { _, decide in
            state.clean.scanElsewhere = { "Storage is scanning" }
            decide(true)
        }
        try await settle(state)
        var cleaned = await browsers.cleaned
        var executed = await engine.executed
        try check(cleaned.isEmpty && executed.isEmpty, "neither part ran: \(cleaned) \(executed.count)")
        try check(state.notice?.mark == .warning && state.notice?.title == "Nothing was cleaned"
                    && state.notice?.detail == ActionCopy.waitsForScan("Storage is scanning"),
                  "the page says nothing ran, and why: \(state.notice?.detail ?? "")")
    }

    /// R11: the app's own probe of Safari's container decides the Full Disk Access line, whatever core said.
    private static func safarisProbeShowsTheAccessLine() async throws {
        let (state, _, _, cleanup) = await make(safariData: .blocked("~/Library/Containers/com.apple.Safari"))
        defer { cleanup() }
        let safariProfile = try require(state.page.profile(safari), "missing value")
        try check(safariProfile.locked && safariProfile.privacy == .locked && !safariProfile.canTick(.space),
                  "a refused read shows the Full Disk Access line, core's notSupported or not")
        try check(state.page.profile(chromeA)?.locked == false, "only Safari is gated")
        let (open, _, _, openCleanup) = await make(safariData: .notVerified("missing"))
        defer { openCleanup() }
        try check(open.page.profile(safari)?.locked == false, "a probe that could not tell gates nothing")
    }

    /// Decided: caches have no in-app Undo, as on every Clean screen; the notice says where they went, in the review's words: Moved
    /// to the Trash with the Settings switch on, Removed for good by default (rebuilt caches), and the mix when both happened.
    private static func aCachesOnlyCleanSaysWhereTheyWent() async throws {
        let (state, _, _, cleanup) = await make()
        defer { cleanup() }
        state.clean.setTrashesRebuilt(true)
        state.requestClean { _, decide in decide(true) }
        try await settle(state)
        try check(state.notice?.title == BrowsersCopy.cleaned(bytes: 205 * mb, cookies: 0) && state.notice?.undo.isEmpty == true,
                  "caches only: what went, no Undo: \(state.notice?.title ?? "")")
        try check(state.notice?.detail == CleanCopy.movedToTrash && state.notice?.mark == .ok, "and where: \(state.notice?.detail ?? "")")
        let (permanent, _, _, permanentCleanup) = await make()
        defer { permanentCleanup() }
        permanent.requestClean { _, decide in decide(true) }
        try await settle(permanent)
        try check(permanent.notice?.detail == CleanCopy.removedForGood && permanent.notice?.undo.isEmpty == true,
                  "deleted for good by default says so: \(permanent.notice?.detail ?? "")")
        try check(CleanCopy.runRoute(freed: 1, trashed: 1) == CleanCopy.mixedRoute && CleanCopy.runRoute(freed: 0, trashed: 0) == nil, "the mix")
    }

    /// Core restores in stages and keeps its record after a partial Undo (`Operation`), and after a running, backup or record
    /// refusal: Undo stays offered as "Try Undo again", and closing that notice starts no scan, which would end the record with the
    /// profile half put back. Only nothing-to-undo, expired, unfinished and changed-since-clean end it.
    private static func aFailedUndoStaysOfferedUnlessCoreEndedIt() async throws {
        let (state, _, browsers, cleanup) = await make()
        defer { cleanup() }
        untickSpace(state)
        state.toggle(.privacy, of: chromeA)
        state.requestClean { _, decide in decide(true) }
        try await settle(state)
        try check(state.notice?.undo.count == 1 && state.notice?.retry == false, "the Clean offers Undo")
        await browsers.refuseUndo(with: .Operation(detail: "restore stopped"))
        await state.undo()?.value
        try check(state.notice?.undo.count == 1 && state.notice?.retry == true && state.notice?.mark == .warning
                    && state.notice?.detail == BrowsersCopy.privacyUndoError(FfiError.Operation(detail: "x"), browser: "Chrome")
                    && state.notice?.title == "Nothing was put back",
                  "a partial Undo stays offered with its line: \(state.notice?.detail ?? "")")
        try check(state.scan() == nil && state.page.profile(chromeA)?.privacy.counts?.cookies == 0, "no scan while it is offered")
        await browsers.refuseUndo(with: nil)
        await state.undo()?.value
        let undone = await browsers.undone
        try check(undone == ["chrome Default u-Default"] && state.notice?.undo.isEmpty == true && state.notice?.mark == .ok
                    && state.page.profile(chromeA)?.privacy.counts?.cookies == 420,
                  "a second Undo after it puts the rest back: \(undone)")
        for refusal in [FfiBrowserPrivacyRefusal.running(kind: .chrome), .runningUnknown(kind: .chrome, detail: "ps"), .backup(detail: "trash"),
                        .undoStore(detail: "lock")] {
            try check(!BrowsersState.undoEnds(FfiError.BrowserPrivacyRefused(refusal: refusal)), "\(refusal) can be tried again")
        }
        for refusal in [FfiBrowserPrivacyRefusal.nothingToUndo, .expired, .unfinished, .changedSinceClean(path: "/Cookies")] {
            try check(BrowsersState.undoEnds(FfiError.BrowserPrivacyRefused(refusal: refusal)), "\(refusal) ends Undo")
        }

        // Closing a notice whose Undo can be tried again starts no scan; Scan Again stays the person's choice.
        let (closing, _, closingBrowsers, closingCleanup) = await make()
        defer { closingCleanup() }
        untickSpace(closing)
        closing.toggle(.privacy, of: chromeA)
        closing.requestClean { _, decide in decide(true) }
        try await settle(closing)
        await closingBrowsers.refuseUndo(with: .Operation(detail: "restore stopped"))
        await closing.undo()?.value
        let scansBefore = await closingBrowsers.scans
        try check(closing.dismissNotice() == nil && closing.notice == nil && closing.unfinishedUndo, "closing it starts no scan")
        try await Task.sleep(for: .milliseconds(20))
        let scansAfter = await closingBrowsers.scans
        try check(scansAfter == scansBefore && closing.phase == .ready, "and core's record is not ended: \(scansBefore) \(scansAfter)")
        await closing.scan()?.value
        try check(!closing.unfinishedUndo && closing.phase == .ready, "a scan the person starts ends it")

        // Expired ends the Undo with its line; closing that notice rescans as after any Clean.
        let (expired, _, expiredBrowsers, expiredCleanup) = await make()
        defer { expiredCleanup() }
        untickSpace(expired)
        expired.toggle(.privacy, of: chromeA)
        expired.requestClean { _, decide in decide(true) }
        try await settle(expired)
        await expiredBrowsers.refuseUndo(with: .BrowserPrivacyRefused(refusal: .expired))
        await expired.undo()?.value
        try check(expired.notice?.undo.isEmpty == true && expired.notice?.retry == false && expired.notice?.detail == "Undo ended with the last scan.",
                  "expired ends Undo with its line: \(expired.notice?.detail ?? "")")
        try check(expired.scan() != nil, "nothing is offered, so a scan may start")
    }

    @MainActor private final class Seen { var values: [(Bool, [String])] = [] }

    /// B12, owner 2026-11-23: once macOS says a browser the page shows as running quit (or one of its editions), the page scans
    /// again and its parts can be ticked, once per quit; a scan the page holds runs when the hold ends; a browser not shown as running,
    /// a scene render and an Undo that can still be tried again start nothing.
    private static func aQuitBrowserIsScannedAgain() async throws {
        let (state, engine, browsers, cleanup) = await make(report(chromeRunning: true))
        defer { cleanup() }
        state.quitSettle = .zero
        let gone: (String) -> Bool = { _ in false }
        try check(state.runningBundleIDs == ["com.google.Chrome"], "the scan found Chrome running")
        let before = await browsers.scans
        let render = await state.browserQuit("com.google.Chrome", stillRunning: gone)
        try check(render == nil, "a scene render (the app never started sampling) scans nothing")
        state.watchesQuits = true
        let other = await state.browserQuit("com.apple.Safari", stillRunning: gone)
        try check(other == nil, "a browser not shown as running starts no scan")
        try check(state.shownRunning(owning: "com.google.Chrome.beta") == ["com.google.Chrome"]
                  && state.shownRunning(owning: "com.google.ChromeX").isEmpty, "an edition is its browser's; a lookalike id is not")
        try check(state.scanIfQuit(stillRunning: { _ in true }) == nil, "every browser shown as running still runs: no scan")
        let unchanged = await browsers.scans
        try check(unchanged == before, "nothing was scanned yet")

        // Core still counts a copy macOS no longer lists: one scan for the quit, not one per page visit.
        await state.browserQuit("com.google.Chrome.beta", stillRunning: gone)?.value
        let once = await browsers.scans
        try check(once == before + 1 && state.quitScanned == ["com.google.Chrome"] && state.scanIfQuit(stillRunning: gone) == nil,
                  "an edition's quit scans once; showing the page again while core still says running scans nothing")

        // The quit browser is gone for core too: the next quit scans, and its Space can be ticked.
        await browsers.use(report())
        await engine.useCategories(categories())
        await state.browserQuit("com.google.Chrome", stillRunning: gone)?.value
        let work = try require(state.page.profile(chromeA), "missing value")
        let after = await browsers.scans
        try check(after == once + 1 && !work.browser.isRunning && work.canTick(.space),
                  "Chrome quit: the page scanned again and its Space can be ticked")

        // Quit while a write elsewhere holds scanning: nothing starts then, and the page's next try (the hold ended) scans.
        await browsers.use(report(chromeRunning: true))
        await state.scan()?.value
        state.writeElsewhere = { "Large Files" }
        let blocked = await state.browserQuit("com.google.Chrome", stillRunning: gone)
        try check(blocked == nil, "a write elsewhere holds the quit's scan")
        state.writeElsewhere = { nil }
        let held = state.scanIfQuit(stillRunning: gone)
        await held?.value
        try check(held != nil, "the hold ended: the quit's scan runs")

        // The quit came while the window was covered. Its helpers get their time once the window is back, before core is asked.
        await browsers.use(report(chromeRunning: true))
        await state.scan()?.value
        // macOS lists it again, so the quit scanned for above no longer counts.
        try check(state.scanIfQuit(stillRunning: { _ in true }) == nil, "Chrome runs again")
        let running = await state.windowReturned(stillRunning: { _ in true })
        try check(running == nil, "a window back with every browser running scans nothing")
        state.quitSettle = .milliseconds(100)
        let back = Date()
        let missed = await state.windowReturned(stillRunning: gone)
        try check(missed != nil && Date().timeIntervalSince(back) >= 0.1, "a missed quit scans after the same wait as a seen one")
        await missed?.value
    }

    /// B28, owner 2026-11-23: a profile's own Clean takes its ticked parts alone, and its figure says so; Clean All still adds up every
    /// profile's; the Clean pressed shows working.
    private static func aProfilesCleanTakesItsOwnTicksAlone() async throws {
        let (state, _, _, cleanup) = await make()
        defer { cleanup() }
        let work = state.page.plan(chromeA)
        try check(work.itemIDs == ["a-cache", "a-code", "a-gpu"] && work.bytes == 150 * mb && state.page.plan.bytes == 205 * mb,
                  "Work's Clean is Work's ticks alone (\(work.bytes)); Clean All is every profile's (\(state.page.plan.bytes))")
        try check(state.page.plan(safari).bytes == 20 * mb && state.page.plan(nil) == state.page.plan, "each profile its own; nil is Clean All")
        try check(state.cleanHeld(chromeA) == nil, "Work's Clean can start")
        var asked: ConfirmationCopy?
        let start = state.requestClean(profile: chromeA) { copy, decide in
            asked = copy
            decide(true)
        }
        try check(start == .asking && state.cleanStartedFrom == chromeA, "Work's Clean asks, and is the control working")
        try await settle(state)
        try check(asked != nil && state.notice?.title == BrowsersCopy.cleaned(bytes: 150 * mb, cookies: 0),
                  "only Work's 150 MB went: \(state.notice?.title ?? "")")
        try check(state.page.plan(chromeB).bytes == 30 * mb && state.page.plan(safari).bytes == 20 * mb, "the other profiles keep theirs")
    }

    /// A running process held one of Work's three folders and Home's only folder when the scan ended: a part is ticked whole and a
    /// run would skip them, so no part holds them, no figure counts them and the plan does not ask for them.
    private static func anItemAProcessHoldsIsInNoPartAndNoFigure() async throws {
        let held: Set<String> = ["a-code", "b-cache"]
        let found = categories().map { category in
            var category = category
            category.candidates = category.candidates.map { candidate in
                var candidate = candidate
                if held.contains(candidate.id) { candidate.inUseBy = "chrome_crashpad_handler" }
                return candidate
            }
            return category
        }
        let (state, _, _, cleanup) = await make(found: found)
        defer { cleanup() }
        let page = state.page
        let work = try require(page.profile(chromeA), "missing value")
        try check(work.space.bytes?.ids == ["a-cache", "a-gpu"] && work.space.bytes?.bytes == 110 * mb,
                  "Work's Space leaves the held folder out: \(String(describing: work.space.bytes))")
        try check(work.space.bytes?.byKind[.codeCache] == nil, "the legend does not count the held folder")
        try check(page.profile(chromeB)?.space.bytes?.ids.isEmpty != false, "a profile whose only folder is held offers nothing to take")
        try check(page.plan.itemIDs.isDisjoint(with: held), "Space ticked ahead sends no held item to the run: \(page.plan.itemIDs)")
        try check(page.plan.bytes == (110 + 20 + 5) * mb, "the button counts no held folder: \(page.plan.bytes)")
    }
}

/// A scripted Browsers engine: the scan answers one report, a privacy write the counts it was asked for; nothing is written.
actor FakeBrowsersEngine: BrowsersEngine {
    private var report: FfiBrowsersReport
    private var refusal: FfiError?
    private var undoRefusal: FfiError?
    private var observer: (@MainActor @Sendable () -> Void)?
    /// "generation kind profile" per write, "kind profile undoID" per Undo.
    private(set) var cleaned: [String] = []
    private(set) var undone: [String] = []
    private(set) var scans = 0

    init(report: FfiBrowsersReport) { self.report = report }

    func refuse(with error: FfiError?) { refusal = error }
    /// The next scans answer this report: a browser that quit or started.
    func use(_ report: FfiBrowsersReport) { self.report = report }
    /// Every Undo throws this until cleared.
    func refuseUndo(with error: FfiError?) { undoRefusal = error }
    /// Runs on the main actor inside every write and Undo, while the page waits for it.
    func observe(_ body: @escaping @MainActor @Sendable () -> Void) { observer = body }

    func browsersScan(token: CancellationToken, progress: any ProgressListener) async throws -> FfiBrowsersReport {
        scans += 1
        return report
    }

    func browsersDiscover() async throws -> [FfiDiscoveredBrowser] {
        report.browsers.map { FfiDiscoveredBrowser(kind: $0.kind, name: $0.name, bundleId: $0.bundleId) }
    }

    func cleanBrowserPrivacy(generation: UInt64, kind: FfiBrowserKind, profileID: String) async throws -> BrowserPrivacyRun {
        if let observer { await observer() }
        if let refusal { throw refusal }
        cleaned.append("\(generation) \(kind) \(profileID)")
        let privacy = report.browsers.first { $0.kind == kind }?.profiles.first { $0.id == profileID }?.privacy
        return BrowserPrivacyRun(undoID: "u-\(profileID)", cookies: (privacy?.trackers ?? 0) + (privacy?.old ?? 0),
                                 historyEntries: privacy?.oldHistoryEntries ?? 0)
    }

    func undoBrowserPrivacy(kind: FfiBrowserKind, profileID: String, undoID: String) async throws {
        if let observer { await observer() }
        if let undoRefusal { throw undoRefusal }
        undone.append("\(kind) \(profileID) \(undoID)")
    }
}
