import Foundation
import TinyEngine

/// The board's Browsers sheet (spec 2026-12-13-widget-board, track B; D92, D96, D104, D106, D202 to D204; `BoardBrowsersSheet`): what the
/// caption, the card, the footer and its button say, what a row's size counts, when Scan Again and Clean are held by an Undo, what the
/// result lines offer, and a running browser's line. Fakes answer: no browser is read or scripted and nothing is removed.
@MainActor enum BoardBrowsersSheetTests {
    private typealias T = CleanTests
    private typealias P = BrowsersPageTests
    private static let work = BrowserProfileKey(kind: .chrome, profileID: "Default")
    private static let brave = BrowserProfileKey(kind: .brave, profileID: "Default")
    private static let mb: UInt64 = 1_000_000

    static func run() async throws {
        try await theCaptionHoldsTheScopeAndTheAgeAndTheCardTheFigure()
        try await theButtonNamesWhatItTakes()
        try await aRowsSizeIsWhatItsTickTakes()
        try await aRunningBrowsersOfflineDataHasNoTick()
        try await anUndoDoesNotHoldScanAgain()
        try await anUndoThatFailedHoldsScanAgain()
        try await anEmptiedTrashEndsUndo()
        try await anUndoHoldsACleanThatQuitsABrowser()
        try theHeldLineSaysWhatCanBeDone()
        try await theTabsLineIsTheLastCloseAndEndsWithTheSheet()
        try await aGoneBackupEndsUndoWithAnExit()
        try await aRunElsewhereThatEmptiedTheTrashEndsUndo()
        try await aSmartCleanThatEmptiedTheTrashEndsUndoWithNoBrowsersView()
        try await aStandingUndoHoldsTheFoldersToLeaveAlone()
        try await aRowsSizeIsWhatItsTickedPartsTake()
        try await theExtensionsMoreLineNamesItsSize()
        try await aStandingUndoChangesTheHeldLineAndHoldsNoScanOnOpen()
        try await everyProfileLockedSaysFullDiskAccess()
        try await chromesAIModelIsShownAndNeverCounted()
        try await aScanCutShortKeepsTheDateOfItsSizes()
        print("PASS: 20 board Browsers sheet checks (a scan whose cache half stopped or failed keeps the earlier date and a failure says so, Chrome's AI model is shown and in no Clean figure, browsers kept private are all named and never read as nothing to clean, caption scope and age with no figure, the button's parts, a row's size is what its tick takes, "
              + "a running browser's offline data has no tick, Scan Again ends a standing Undo, a failed Undo holds it, Empty Trash ends Undo, "
              + "a Clean that quits a browser waits for Undo, the held line, the tabs line is the last close, a gone backup ends Undo with a ×, a run elsewhere that emptied the Trash ends Undo, a Smart Clean run (home or folder) ends it with no Browsers view, "
              + "a standing or failed Undo keeps its line while the folders to leave alone wait, a row's size is its ticked parts, Show N more names its size, a held line says what holds the Clean)")
    }

    /// D332: a Mac where macOS keeps every browser private has nothing read, and the sheet says why, naming each browser: one whose profile
    /// list is refused too, unless no app of it is installed. A readable profile brings the list back, the refused browser with its row.
    private static func everyProfileLockedSaysFullDiskAccess() async throws {
        let refused = FfiBrowserIssue(kind: .permissionDenied, path: nil, detail: "fixture")
        let chrome = FfiBrowser(kind: .chrome, name: "Google Chrome", bundleId: "com.google.Chrome", running: false, profiles: [], issue: refused)
        let brave = FfiBrowser(kind: .brave, name: "Brave", bundleId: "com.brave.Browser", running: false, profiles: [], issue: refused)
        func safari(_ issue: FfiBrowserIssueKind) -> FfiBrowser {
            FfiBrowser(kind: .safari, name: "Safari", bundleId: "com.apple.Safari", running: false,
                       profiles: [P.profile("", "Safari", privacy: P.privacy(issue: issue))], issue: nil)
        }
        func scanned(_ browsers: [FfiBrowser]) async -> (BrowsersState, () -> Void) {
            let (state, engine, cleanup) = await make(found: [])
            state.appPaths = { $0 == "com.brave.Browser" ? [] : ["/Applications/\($0).app"] }
            await engine.use(FfiBrowsersReport(generation: 8, browsers: browsers))
            await state.scan()?.value
            return (state, cleanup)
        }
        let (state, cleanup) = await scanned([chrome, brave, safari(.permissionDenied)])
        defer { cleanup() }
        try check(state.needsAccess && state.page.groups.map(\.browser.shortName) == ["Chrome", "Safari"],
                  "Chrome is listed, Brave's leftover folder is not: \(state.page.groups.map(\.browser.shortName))")
        try check(sheet(state).caption == "2 browsers" && !sheet(state).cleanEnabled, "nothing was read, so no date: \(sheet(state).caption)")
        let (mixed, done) = await scanned([chrome, safari(.notSupported)])
        defer { done() }
        try check(mixed.needsAccess && !mixed.page.needsAccess, "nothing found in Safari: the tile asks for the access, the sheet keeps its list")
        try check(mixed.page.profiles.map(\.locked) == [true, false], "Chrome keeps a row of its own that says why")
        try check(sheet(mixed).footerWords != BrowsersCopy.nothingToClean, "the rest is empty, not clean")
        try check(BoardBrowsersSheet.extensionGroups(mixed.page).first?.note == BrowsersCopy.accessTitle, "nor does it claim to have no extensions")
        let row = try unwrap(mixed.page.profiles.first, "Chrome's row")
        for (granted, words) in [(false, BrowsersCopy.accessTitle), (true, "Not read yet")] {
            let lines = BoardBrowsersSheet.parts(of: row, accessAllowed: granted).map(\.lines)
            try check(lines == [[words], [words]], "its open row never says there is nothing to clean: \(lines)")
        }
        let allowed = BoardBrowsersSheet.make(browsers: mixed, page: mixed.page, now: Date(), accessAllowed: true) { _ in nil }
        try check(allowed.footerWords == "Not read yet", "once granted it no longer asks for the access: \(allowed.footerWords)")
        let (found, end) = await scanned([chrome, FfiBrowser(kind: .arc, name: "Arc", bundleId: "company.thebrowser.Browser", running: true, profiles: [
            P.profile("Default", "Arc", privacy: P.privacy(kept: 1), cacheBytes: 5_000_000)], issue: nil)])
        defer { end() }
        try check(!found.needsAccess && found.foundTotal == FoundTotal(bytes: 5_000_000, mark: .atLeast), "beside a private browser a total is a floor")
        try check(sheet(found).figure == BrowsersCopy.bytes(5_000_000, floor: true), "and so is the sheet's: \(sheet(found).figure)")
        try check(BrowsersCopy.accessDetail(["Chrome", "Safari"]) == "macOS keeps Chrome and Safari private until you allow it.", "two names")
        try check(BrowsersCopy.accessDetail(["Safari"]) == "macOS keeps Safari private until you allow it.", "one name")
        try check(BrowsersCopy.accessDetail(["Chrome", "Arc", "Edge", "Safari"]) == "macOS keeps Chrome, Arc and 2 more private until you allow it.",
                  "four names")
    }

    /// Chrome's on-device AI model shows its size under Chrome alone. No figure of the sheet counts it.
    private static func chromesAIModelIsShownAndNeverCounted() async throws {
        let (without, _, cleanup) = await make()
        defer { cleanup() }
        var report = P.report()
        for index in report.browsers.indices where report.browsers[index].kind == .chrome { report.browsers[index].aiModelBytes = 4_000 * mb }
        let (state, _, done) = await make(report)
        defer { done() }
        try check(state.page.groups.map(\.aiModelBytes) == state.page.groups.map { $0.browser.kind == .chrome ? 4_000 * mb : 0 },
                  "the model belongs to Chrome's group")
        try check(state.page.plan == without.page.plan, "no Clean takes the model")
        let drawn = sheet(state), bare = sheet(without)
        try check(drawn.figure == bare.figure && drawn.legend == bare.legend && drawn.cleanTitle == bare.cleanTitle && drawn.share == bare.share,
                  "the card and the button leave the model out: \(drawn.figure) / \(drawn.cleanTitle)")
        try check(BrowsersCopy.aiSettingsURL?.absoluteString == "chrome://settings/?search=On-device%20AI", "Chrome's own settings")
    }

    /// D291: a scan has two halves. With the cache half stopped or failed its sizes are still the earlier scan's, so the date stays theirs,
    /// and a failure says so though the profiles were read.
    private static func aScanCutShortKeepsTheDateOfItsSizes() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(P.categories())
        var time = Date(timeIntervalSince1970: 1_000_000)
        let first = time
        let state = BrowsersState(engine: FakeBrowsersEngine(report: P.report()), clean: clean, actions: clean.actions, now: { time })
        state.safariData = { .observed("readable") }
        await state.scan()?.value
        try check(state.scannedAt == first && state.scanFailure == nil, "a whole scan sets the date")
        time += 3_600
        await engine.failDiscover(with: .Unsupported(detail: "The disk went away"))
        await state.scan()?.value
        try check(state.phase == .ready && state.scannedAt == first && state.scanFailure != nil,
                  "a failed cache half keeps the date and says why: \(state.phase), \(String(describing: state.scanFailure))")
        await engine.failDiscover(with: nil)
        await engine.stopHeldDiscoveryWhenCancelled()
        await engine.holdDiscovery()
        let stopped = state.scan()
        for _ in 0..<400 where state.phase == .scanning { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.phase == .ready && state.keepsList && state.scannedAt == first, "the profiles are in, the caches not yet: \(state.phase)")
        state.cancel()
        await engine.releaseDiscovery()
        await stopped?.value
        try check(state.scannedAt == first && state.scanFailure == nil && !state.keepsList, "a Stop then keeps the date and is no failure")
        await state.scan()?.value
        try check(state.scannedAt == time, "the next whole scan dates it anew")
    }

    // MARK: Fixtures

    private static func make(_ report: FfiBrowsersReport = P.report(), found: [FfiCleanCategory] = P.categories())
        async -> (BrowsersState, FakeBrowsersEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(found)
        await engine.streamRemoval()
        let browsers = FakeBrowsersEngine(report: report)
        let state = BrowsersState(engine: browsers, clean: clean, actions: clean.actions)
        state.safariData = { .observed("readable") }
        await state.scan()?.value
        return (state, browsers, cleanup)
    }

    private static func sheet(_ state: BrowsersState) -> BoardBrowsersSheet {
        BoardBrowsersSheet.make(browsers: state, page: state.page, now: Date()) { _ in nil }
    }

    private static func clean(_ state: BrowsersState) async throws {
        state.requestClean { _, decide in decide(true) }
        for _ in 0..<400 where state.notice == nil { try await Task.sleep(for: .milliseconds(5)) }
        await state.running?.value
        _ = try unwrap(state.notice, "the Clean's notice")
    }

    private static func untickSpace(_ state: BrowsersState) {
        for profile in state.page.profiles where state.isTicked(.space, of: profile) { state.toggle(.space, of: profile.key) }
    }

    // MARK: Checks

    private static func theCaptionHoldsTheScopeAndTheAgeAndTheCardTheFigure() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        let drawn = sheet(state)
        try check(drawn.caption == "2 browsers · scanned just now", "the scope and the age, no figure: \(drawn.caption)")
        try check(drawn.figure == BrowsersCopy.bytes(275 * mb), "the card counts Space and offline site data: \(drawn.figure)")
        try check(drawn.counts == "in 4 profiles", "what the figure counts: \(drawn.counts)")
        try check(drawn.legend == "\(BrowsersCopy.bytes(205 * mb)) selected", "the legend is the selection: \(drawn.legend)")
        try check(abs(drawn.share - 205.0 / 275.0) < 0.001, "the bar is the selection's share: \(drawn.share)")
        try check(drawn.footerWords == "4 of 4 profiles selected", "the footer counts profiles and names no size: \(drawn.footerWords)")
    }

    private static func theButtonNamesWhatItTakes() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        var drawn = sheet(state)
        try check(drawn.cleanEnabled && drawn.cleanTitle == "Clean \(BrowsersCopy.bytes(205 * mb))…", "Space alone: \(drawn.cleanTitle)")
        state.toggle(.privacy, of: work)
        drawn = sheet(state)
        let figure = try unwrap(BrowsersCopy.cleanFigure(state.page.plan), "a figure")
        try check(drawn.cleanTitle == "Clean \(figure)…" && figure.contains("420"), "cookies join the button: \(drawn.cleanTitle)")
        state.toggle(.privacy, of: work)
        untickSpace(state)
        drawn = sheet(state)
        try check(!drawn.cleanEnabled && drawn.cleanTitle == "Clean…" && drawn.cleanHelp == BoardBrowsersSheet.tickFirst
                  && drawn.footerWords == BoardBrowsersSheet.nothingSelected, "nothing ticked: \(drawn.cleanTitle) / \(drawn.footerWords)")
    }

    private static func aRowsSizeIsWhatItsTickTakes() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        var profile = try unwrap(state.page.profile(work), "Work")
        let part = BrowsersCopy.figure(150 * mb, floor: false), whole = BrowsersCopy.figure(220 * mb, floor: false)
        let beside = BoardBrowsersSheet.size(of: profile, ticks: state.ticks)
        try check(beside == "\(part.number) of \(whole.number) \(whole.unit)", "offline site data is counted and not taken: \(beside)")
        state.toggle(.offline, of: work)
        profile = try unwrap(state.page.profile(work), "Work")
        let all = BoardBrowsersSheet.size(of: profile, ticks: state.ticks)
        try check(all == BrowsersCopy.bytes(220 * mb), "ticked too, the row takes the whole: \(all)")
    }

    private static func aRunningBrowsersOfflineDataHasNoTick() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        var profile = try unwrap(state.page.profile(work), "Work")
        var offline = try unwrap(BoardBrowsersSheet.parts(of: profile).first { $0.part == .offline }, "offline")
        try check(offline.tickable && offline.lines == [BrowsersCopy.offlineNote], "a closed browser's offline data can be ticked")
        var running = P.profile("Default", "Work", privacy: P.privacy(kept: 10))
        running.space.offlineBytes = 70 * mb
        let (open, _, openCleanup) = await make(FfiBrowsersReport(generation: 7, browsers: [
            FfiBrowser(kind: .chrome, name: "Google Chrome", bundleId: "com.google.Chrome", running: true, profiles: [running], issue: nil),
        ]))
        defer { openCleanup() }
        profile = try unwrap(open.page.profile(work), "Work while Chrome runs")
        try check(!profile.canTick(.offline), "no tick while Chrome runs")
        offline = try unwrap(BoardBrowsersSheet.parts(of: profile).first { $0.part == .offline }, "offline")
        try check(offline.lines == [BrowsersCopy.offlineNote, BrowsersCopy.quitToClean("Chrome")], "a running one's says why: \(offline.lines)")
    }

    /// D202: Scan Again stays live while a privacy clean's Undo stands, the line says what it ends, and the scan ends it.
    private static func anUndoDoesNotHoldScanAgain() async throws {
        let (state, browsers, cleanup) = await make()
        defer { cleanup() }
        untickSpace(state)
        state.toggle(.privacy, of: work)
        try await clean(state)
        let result = try unwrap(BoardBrowsersSheet.Result.of(state, finderOff: false), "the Clean's line")
        try check(result.actions.contains(.undo(title: "Undo", enabled: true)) && !result.dismissable, "Undo, and no ×: \(result.actions)")
        try check(result.detail?.hasSuffix(BoardBrowsersSheet.scanEndsUndo) == true, "the line says a scan ends Undo: \(String(describing: result.detail))")
        try check(BoardBrowsersSheet.scanHeld(state) == nil, "Scan Again is not held")
        let before = await browsers.scans
        try check(state.scan() == nil, "the page's own scan still waits for Undo")
        let scan = state.scan(endingUndo: true)
        await scan?.value
        let after = await browsers.scans
        try check(scan != nil && after == before + 1, "the sheet's Scan Again scans")
        try check(!state.offersUndo && state.notice == nil, "and the Undo is over")
    }

    private static func anUndoThatFailedHoldsScanAgain() async throws {
        let (state, browsers, cleanup) = await make()
        defer { cleanup() }
        untickSpace(state)
        state.toggle(.privacy, of: work)
        try await clean(state)
        await browsers.refuseUndo(with: .BrowserPrivacyRefused(refusal: .running(kind: .chrome)))
        await state.undo()?.value
        let result = try unwrap(BoardBrowsersSheet.Result.of(state, finderOff: false), "the failed Undo's line")
        try check(result.actions.contains(.undo(title: "Try Undo again", enabled: true)), "it can be tried again: \(result.actions)")
        try check(result.detail?.contains(BoardBrowsersSheet.scanEndsUndo) != true, "no promise that a scan can run")
        try check(BoardBrowsersSheet.scanHeld(state) == BoardBrowsersSheet.retryHoldsScan, "Scan Again says why it waits")
        try check(state.scan(endingUndo: true) == nil, "and does not scan")
    }

    /// Core keeps a privacy clean's backup in the Trash, so Empty Trash takes Undo with it, and the button says so first.
    private static func anEmptiedTrashEndsUndo() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        state.clean.setTrashesRebuilt(true)
        state.toggle(.privacy, of: work)
        try await clean(state)
        let result = try unwrap(BoardBrowsersSheet.Result.of(state, finderOff: false), "the Clean's line")
        try check(result.actions.contains(.emptyTrash(enabled: true, endsUndo: true)), "Empty Trash beside Undo: \(result.actions)")
        let off = try unwrap(BoardBrowsersSheet.Result.of(state, finderOff: true), "the line with Finder off")
        try check(off.actions.contains(.openAutomation), "Finder refused: the way to allow it: \(off.actions)")
        state.trashEmptied()
        let after = try unwrap(BoardBrowsersSheet.Result.of(state, finderOff: false), "the line after Empty Trash")
        try check(after.actions.isEmpty && after.dismissable && !state.offersUndo, "no Undo, no Empty Trash, a ×: \(after.actions)")
    }

    private static func anUndoHoldsACleanThatQuitsABrowser() async throws {
        let privacy = P.privacy(trackers: 5, kept: 10)
        let report = FfiBrowsersReport(generation: 7, browsers: [
            FfiBrowser(kind: .chrome, name: "Google Chrome", bundleId: "com.google.Chrome", running: true,
                       profiles: [P.profile("Default", "Work", privacy: privacy)], issue: nil),
            FfiBrowser(kind: .brave, name: "Brave Browser", bundleId: "com.brave.Browser", running: false,
                       profiles: [P.profile("Default", "Brave", privacy: privacy)], issue: nil),
        ])
        let (state, _, cleanup) = await make(report)
        defer { cleanup() }
        untickSpace(state)
        state.toggle(.privacy, of: brave)
        try await clean(state)
        try check(state.offersUndo, "Brave's Clean left an Undo")
        state.toggle(.privacy, of: work)
        let plan = state.page.plan(work)
        let name = try unwrap(plan.quitFirst.first, "Chrome is quit first").shortName
        let held = BoardBrowsersSheet.cleanHeld(browsers: state, page: state.page, profile: work) { _ in nil }
        try check(held == BoardBrowsersSheet.undoHoldsQuit(name, retry: false), "the Clean names Scan Again: \(String(describing: held))")
    }

    private static func theHeldLineSaysWhatCanBeDone() throws {
        let chrome = BrowserIdentity(kind: .chrome, name: "Google Chrome", bundleID: "com.google.Chrome", running: true)
        let name = chrome.shortName
        func line(cleanable: Bool = true, refusal: String? = nil, reason: String? = nil, quitting: Bool = false) -> BoardBrowsersSheet.HeldLine {
            BoardBrowsersSheet.heldLine(chrome, cleanable: cleanable, refusal: refusal, quitReason: reason, quitting: quitting)
        }
        try check(line() == .init(text: "\(name) is open · Clean quits it first.", button: "Quit \(name)…", enabled: true, help: "Quit \(name)…"), "quittable")
        try check(line(cleanable: false).text == "\(name) is open", "nothing for a Clean to take: no promise to quit")
        try check(line(reason: "Wait for Clean to finish.") == .init(text: "\(name) is open · Clean quits it first.", button: "Quit \(name)…",
                                                                  enabled: false, help: "Wait for Clean to finish."), "held for now")
        try check(line(refusal: "Cannot quit it from here.").button == nil, "a lasting refusal is the line, with no button")
        try check(line(quitting: true).button == "Quitting…" && !line(quitting: true).enabled, "while it quits")
    }

    /// D203: the line is the last close, its Undo reopens that tab alone, and leaving the sheet ends it.
    private static func theTabsLineIsTheLastCloseAndEndsWithTheSheet() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-board-tabs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        let first = BrowserTab(address: .id("101"), title: "First", url: "https://example.com/1")
        let second = BrowserTab(address: .id("102"), title: "Second", url: "https://example.com/2")
        let third = BrowserTab(address: .id("103"), title: "Third", url: "https://example.com/3")
        let source = FakeBrowserTabSource(access: .granted, tabs: [first, second, third])
        let tabs = BrowserTabsState(source: source, actions: actions, deadline: .after(.seconds(5)), settle: .zero)
        let chrome = BrowserTabsTarget(kind: .chrome, bundleID: "com.google.Chrome", name: "Chrome")
        await tabs.open(chrome)?.value
        try check(BoardBrowsersSheet.TabsResult.of(tabs) == nil, "no close, no line")
        await tabs.close(first, in: chrome, replacing: true)?.value
        await tabs.close(second, in: chrome, replacing: true)?.value
        let line = try unwrap(BoardBrowsersSheet.TabsResult.of(tabs), "the close's line")
        try check(line.title.contains("Second") && !line.title.contains("First") && line.undoEnabled, "the last close alone: \(line.title)")
        await tabs.undo()?.value
        let reopened = await source.reopened
        try check(reopened.count == 1 && reopened.first?.contains("example.com/2") == true, "Undo reopens that tab alone: \(reopened)")
        try check(BoardBrowsersSheet.TabsResult.of(tabs) == nil, "and the line goes")
        await tabs.open(chrome)?.value
        await tabs.close(third, in: chrome, replacing: true)?.value
        _ = try unwrap(BoardBrowsersSheet.TabsResult.of(tabs), "another close's line")
        tabs.endNotice()
        try check(BoardBrowsersSheet.TabsResult.of(tabs) == nil, "leaving the sheet ends the line")
    }

    /// A backup core cannot find is not a failure to try again: the line says Undo is over, offers none and has a ×, and a scan goes.
    private static func aGoneBackupEndsUndoWithAnExit() async throws {
        let (state, browsers, cleanup) = await make()
        defer { cleanup() }
        untickSpace(state)
        state.toggle(.privacy, of: work)
        try await clean(state)
        await browsers.refuseUndo(with: .BrowserPrivacyRefused(refusal: .backup(detail: "not in the Trash")))
        await state.undo()?.value
        let result = try unwrap(BoardBrowsersSheet.Result.of(state, finderOff: false), "the failed Undo's line")
        try check(!result.actions.contains { if case .undo = $0 { true } else { false } }, "no Undo on it any more: \(result.actions)")
        try check(result.dismissable && result.detail == BoardBrowsersSheet.undoGone, "a ×, and it says Undo is over: \(String(describing: result.detail))")
        try check(BoardBrowsersSheet.scanHeld(state) == nil, "Scan Again is not held by a dead Undo")
        // A failure that can be tried again keeps its Undo and has no ×.
        let (again, againEngine, againCleanup) = await make()
        defer { againCleanup() }
        untickSpace(again)
        again.toggle(.privacy, of: work)
        try await clean(again)
        await againEngine.refuseUndo(with: .BrowserPrivacyRefused(refusal: .undoStore(detail: "lock")))
        await again.undo()?.value
        let retry = try unwrap(BoardBrowsersSheet.Result.of(again, finderOff: false), "the retryable line")
        try check(retry.actions.contains(.undo(title: "Try Undo again", enabled: true)) && !retry.dismissable, "a retryable Undo has no ×")
        // The × closes it for good: no scan, nothing left holding later scans.
        let before = await browsers.scans
        try check(state.dismissNotice() == nil && state.notice == nil && !state.unfinishedUndo, "× closes it with no scan and no hold")
        let after = await browsers.scans
        try check(before == after, "and no scan started")
    }

    /// The Trash row's run on the shared state (Smart Clean, the Large Files sheet) ends Browsers' Undo.
    private static func aRunElsewhereThatEmptiedTheTrashEndsUndo() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        untickSpace(state)
        state.toggle(.privacy, of: work)
        try await clean(state)
        try check(state.offersUndo, "Undo stands until the Trash is emptied")
        state.trashEmptied()
        let after = try unwrap(BoardBrowsersSheet.Result.of(state, finderOff: false), "the line after")
        try check(!state.offersUndo && after.dismissable && after.actions.isEmpty, "an emptied Trash ends Undo and the line gets its ×")
    }

    /// Smart Clean's runs (the home's, a folder's) end Browsers' Undo when they empty the Trash, whether or not the Browsers view exists:
    /// the hook is on the clean state, not on a view. A run that left the Trash alone leaves Undo.
    private static func aSmartCleanThatEmptiedTheTrashEndsUndoWithNoBrowsersView() async throws {
        let name = "tinysift-board-browsers-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        }
        let pair = FakeFolderCleanEngine()
        let engine = pair.home
        await engine.useCategories(P.categories() + [T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1")])])
        await pair.folder.useCategories([T.category("rust-targets", candidates: [T.candidate("f1", size: 500, path: NSHomeDirectory() + "/Developer/x/target")])])
        let app = AppState(cleanEngine: pair, browsersEngine: FakeBrowsersEngine(report: P.report()), markerDirectory: directory,
                           cleanDefaults: defaults)
        app.browsers.safariData = { .observed("readable") }
        await app.browsers.scan()?.value
        untickSpace(app.browsers)
        app.browsers.toggle(.privacy, of: work)
        try await clean(app.browsers)
        try check(app.browsers.offersUndo, "the privacy clean offers Undo")

        func smartClean(_ report: FfiRemovalReport) async throws {
            await engine.answerRemoval(with: report)
            await app.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            app.clean.setTicks(in: Set(app.clean.categories.map(\.id)), to: [])
            app.clean.toggle(card: "user-caches")
            var started: Task<Void, Never>?
            BoardReviewClean.request(clean: app.clean, busy: false, started: { started = app.boardCleanStarted($0) },
                                     present: { _, _, _, decide in decide(true) })
            // The preview is built first: the run starts when it arrives.
            let before = app.clean.reportRun
            for _ in 0..<400 where started == nil { try await Task.sleep(for: .milliseconds(5)) }
            await started?.value
            try check(app.clean.reportRun != nil && app.clean.reportRun != before, "the Smart Clean run ended with a report")
        }
        var untouched = FakeCleanEngine.everyOutcome(stopped: nil)
        untouched.results = untouched.results.filter { if case .trashEmptied = $0.outcome { false } else { true } }
        try await smartClean(untouched)
        try check(app.browsers.offersUndo, "a Smart Clean that did not empty the Trash leaves Undo")
        try await smartClean(FakeCleanEngine.everyOutcome(stopped: nil))
        try check(!app.browsers.offersUndo, "a Smart Clean that emptied the Trash ends Undo with no Browsers view")

        // The folder's own clean state ends it the same way.
        await app.browsers.scan()?.value
        untickSpace(app.browsers)
        app.browsers.toggle(.privacy, of: work)
        try await clean(app.browsers)
        try check(app.browsers.offersUndo, "a second privacy clean offers Undo")
        app.clean.reportArrived(untouched)
        try check(app.browsers.offersUndo, "the shared hook ignores a run that left the Trash")
        let folder = NSHomeDirectory() + "/Developer"
        await app.openSmartClean(folder: folder, fromStorage: false)?.value
        let scoped = try unwrap(app.smartCleanFolder?.clean, "the folder's clean state")
        scoped.reportArrived(FakeCleanEngine.everyOutcome(stopped: nil))
        try check(!app.browsers.offersUndo, "a folder Smart Clean that emptied the Trash ends Undo")
    }

    /// A new list of folders to leave alone empties the page, and with it the line that holds Undo: the list waits until the Undo is over.
    private static func aStandingUndoHoldsTheFoldersToLeaveAlone() async throws {
        CleanChoicesSwitch.override = true
        defer { CleanChoicesSwitch.override = nil }
        let name = "tinysift-board-browsers-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        }
        let engine = FakeCleanEngine(), pages = FakeBrowsersEngine(report: P.report())
        await engine.useCategories(P.categories())
        let app = AppState(cleanEngine: engine, browsersEngine: pages, markerDirectory: directory, cleanDefaults: defaults,
                           settings: AppSettings(defaults: defaults))
        let state = app.browsers
        state.safariData = { .observed("readable") }
        await state.scan()?.value
        untickSpace(state)
        state.toggle(.privacy, of: work)
        try await clean(state)
        try check(app.browsersUndoHold == LeftOutFolders.undoStands, "a standing Undo says why the list waits")
        try check(!app.changeLeftOutFolders(["/u/keep"]) && app.settings.leftOutFolders.isEmpty && engine.leftOut.given.isEmpty,
                  "and holds it")
        try check(state.report != nil && BoardBrowsersSheet.Result.of(state, finderOff: false)?.actions.contains(.undo(title: "Undo", enabled: true)) == true,
                  "the Undo keeps its line")

        await pages.refuseUndo(with: .BrowserPrivacyRefused(refusal: .running(kind: .chrome)))
        await state.undo()?.value
        try check(app.browsersUndoHold == LeftOutFolders.undoFailed && !app.changeLeftOutFolders(["/u/keep"]), "a failed Undo holds it, in its own words")
        await pages.refuseUndo(with: nil)
        await state.undo()?.value
        try check(!state.undoStands && app.browsersUndoHold == nil, "the Undo ran")
        try check(app.changeLeftOutFolders(["/u/keep"]) && engine.leftOut.given == [["/u/keep"]], "then the list changes")
        try check(state.report == nil && state.phase == .idle && BoardBrowsersSheet.scanHeld(state) == nil, "and the page can scan again")
        await engine.holdDiscovery()
        let scan = state.scan(endingUndo: true)
        try check(app.browsersUndoHold == nil && !app.changeLeftOutFolders([]) && app.settings.leftOutFolders == ["/u/keep"], "the page's scan holds the list")
        await engine.releaseDiscovery()
        await scan?.value
        try check(scan != nil && state.report != nil, "and does")
    }

    /// D104: the row's figure is exactly what its ticked parts take, and it is gray only when nothing is ticked.
    private static func aRowsSizeIsWhatItsTickedPartsTake() async throws {
        let (state, _, cleanup) = await make()
        defer { cleanup() }
        var profile = try unwrap(state.page.profile(work), "Work")
        let space = BrowsersCopy.figure(150 * mb), whole = BrowsersCopy.figure(220 * mb), none = BrowsersCopy.figure(0)
        state.toggle(.space, of: work)
        profile = try unwrap(state.page.profile(work), "Work")
        let zero = BoardBrowsersSheet.size(of: profile, ticks: state.ticks)
        try check(zero == "\(none.number) of \(whole.number) \(whole.unit)", "Space unticked, the row takes nothing: \(zero)")
        try check(state.page.plan(work).isEmpty, "and its row is gray")
        state.toggle(.offline, of: work)
        profile = try unwrap(state.page.profile(work), "Work")
        let offline = BoardBrowsersSheet.size(of: profile, ticks: state.ticks)
        let seventy = BrowsersCopy.figure(70 * mb)
        try check(offline == "\(seventy.number) of \(whole.number) \(whole.unit)", "offline data alone: \(offline)")
        state.toggle(.space, of: work)
        profile = try unwrap(state.page.profile(work), "Work")
        try check(BoardBrowsersSheet.size(of: profile, ticks: state.ticks) == BrowsersCopy.bytes(220 * mb), "both ticked: the whole")
        state.toggle(.offline, of: work)
        profile = try unwrap(state.page.profile(work), "Work")
        let back = BoardBrowsersSheet.size(of: profile, ticks: state.ticks)
        try check(back == "\(space.number) of \(whole.number) \(whole.unit)", "Space alone: \(back)")
    }

    private static func theExtensionsMoreLineNamesItsSize() async throws {
        func item(_ id: String, _ size: UInt64) -> FfiBrowserExtension {
            FfiBrowserExtension(id: id, name: id, version: "1", source: .installed, fromWebstore: true, disabled: false, stale: false,
                                installedAt: nil, updatedAt: nil, sizeBytes: size, iconPath: nil)
        }
        let hidden = [item("a", 3 * mb), item("b", 4 * mb)]
        let title = BoardBrowsersSheet.moreTitle(hidden: hidden)
        try check(title == "Show 2 more · \(BrowsersCopy.bytes(7 * mb))", "the count and the size: \(title)")
    }

    /// A Clean held by a standing Undo says so on the running browser's line, not that Clean quits it first.
    private static func aStandingUndoChangesTheHeldLineAndHoldsNoScanOnOpen() throws {
        let chrome = BrowserIdentity(kind: .chrome, name: "Google Chrome", bundleID: "com.google.Chrome", running: true)
        let hold = BoardBrowsersSheet.undoHoldsQuit("Chrome", retry: false)
        let line = BoardBrowsersSheet.heldLine(chrome, cleanable: true, refusal: nil, quitReason: nil, quitting: false, undoHold: hold)
        try check(line.text == "Chrome is open · \(hold)" && !line.text.contains("Clean quits it first"), "the line gives the hold: \(line.text)")
        try check(line.button == "Quit Chrome…" && line.enabled, "Quit stays")
    }

    private static func unwrap<Value>(_ value: Value?, _ what: String) throws -> Value {
        guard let value else { throw CheckFailure(message: "missing \(what)") }
        return value
    }
}
