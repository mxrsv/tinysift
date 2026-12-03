import Foundation
import TinyEngine

/// The scan-prep heroes (SH2 to SH5, SH9, SH10; AC4): which hero each page's state takes, the
/// ticks drawn for a tracker's total, the figures while scanning, the browsers on the ring for none, one and eight found, the icon
/// inside the ring for the browser being read, and that no hub state of Browsers leaves a button in the toolbar while ⌘R still scans.
/// The checks compile as a release does, so what they find is what a release draws. On fake engines: nothing is read from a browser
/// or a disk.
@MainActor enum ScanHeroTests {
    static func run() async throws {
        try aReleaseDrawsTheHeroes()
        try smartCleanTakesOneTickPerPlace()
        try await largeFilesTakesItsHeroBeforeAndDuringAScanOnly()
        try theBrowsersWithAnInstalledCopyRideTheRing()
        try theBrowserBeingReadSitsInsideTheRing()
        try theFigureCountsThroughTheBrowsersFound()
        try browsersHubSaysEachStateAndLeavesTheToolbarEmpty()
        try await thePageAsksCoreForTheBrowsersAndKeepsTheOneBeingRead()
        print("PASS: 8 scan-prep hero checks (a release draws the heroes, Smart Clean's ticks for the places and the tracker's total, "
              + "Large Files' hero and count figure before and during a scan only, browsers on the ring for none, one and eight found, "
              + "the browser being read inside the ring, 2 of 3 over Browsers, each hub state of Browsers with no toolbar button and ⌘R, "
              + "discovery asked through the engine and the last browser kept)")
    }

    // MARK: Fixtures

    private static let chrome = BrowserFound(name: "Google Chrome", bundleID: "com.google.Chrome")
    private static let brave = BrowserFound(name: "Brave", bundleID: "com.brave.Browser")
    private static let safari = BrowserFound(name: "Safari", bundleID: "com.apple.Safari")
    private static let three = [chrome, brave, safari]
    private static let eight = three + ["Arc", "Microsoft Edge", "Vivaldi", "Opera", "Firefox"].map { BrowserFound(name: $0, bundleID: "test.\($0)") }

    /// Every browser has a copy at `/Applications/<bundle id>.app`, except those in `missing`.
    private static func installed(missing: Set<String> = []) -> (String) -> Set<String> {
        { missing.contains($0) ? [] : ["/Applications/\($0).app"] }
    }

    private static func path(_ browser: BrowserFound) -> String { "/Applications/\(browser.bundleID).app" }

    /// A scan that reports 18,420 entries and waits to be stopped.
    private struct HeldFiles: LargeFilesEngine {
        func largeFilesScan(root: String?, groups34MinBytes: UInt64, token: CancellationToken, progress: any ProgressListener) async throws
            -> FfiLargeFilesScan {
            for completed: UInt64 in [0, 18_420] {
                progress.onProgress(progress: FfiProgress(operation: "scan", completed: completed, total: nil, message: ""))
            }
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(5)) }
            throw FfiError.Cancelled
        }

        func largeFilesPreview(_ fileIds: [String]) async throws -> FfiLargeFilesPreview { throw FfiError.Busy }
        func largeFilesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiLargeFilesMoveReport {
            throw FfiError.Busy
        }
        func largeFilesUndo(_ moveId: String) async throws -> FfiLargeFilesUndoReport { throw FfiError.Busy }
    }

    /// A Browsers engine whose discovery lists Chrome, Brave and Safari and whose scan names Chrome, then Brave, then nothing, and waits.
    private struct NamingBrowsers: BrowsersEngine {
        func browsersScan(token: CancellationToken, progress: any ProgressListener) async throws -> FfiBrowsersReport {
            // A pause after each report: the relay hops to the main actor one task per report, and they must land in this order.
            for (completed, name) in [(0, "Google Chrome"), (2, "Brave"), (3, "")] {
                progress.onProgress(progress: FfiProgress(operation: "browsers", completed: UInt64(completed), total: 3, message: name))
                try await Task.sleep(for: .milliseconds(20))
            }
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(5)) }
            throw FfiError.Cancelled
        }

        func browsersDiscover() async throws -> [FfiDiscoveredBrowser] {
            [FfiDiscoveredBrowser(kind: .chrome, name: "Google Chrome", bundleId: "com.google.Chrome"),
             FfiDiscoveredBrowser(kind: .brave, name: "Brave", bundleId: "com.brave.Browser"),
             FfiDiscoveredBrowser(kind: .safari, name: "Safari", bundleId: "com.apple.Safari")]
        }

        func cleanBrowserPrivacy(generation: UInt64, kind: FfiBrowserKind, profileID: String) async throws -> BrowserPrivacyRun { throw FfiError.Busy }
        func undoBrowserPrivacy(kind: FfiBrowserKind, profileID: String, undoID: String) async throws {}
    }

    // MARK: Checks

    /// The heroes are every build's since the cut-over: the checks compile as a release does (no `TINY_SNAPSHOTS`), and with no
    /// argument that could turn them off each page's hub takes its hero, its larger title and, on Browsers, the hub in the card's place.
    private static func aReleaseDrawsTheHeroes() throws {
        let idle = ScanHero.smartCleanIdle()
        try check(idle == .smartClean(total: SmartCleanPlaces.placeCount) && idle.stage == .rest, "Smart Clean's hub takes its hero before a scan: \(idle)")
        let scanning = ScanHero.smartCleanScanning(SmartCleanScanTracker(), finished: false)
        try check(scanning.page == .smartClean && scanning.stage == .scanning && scanning.turns, "and turns it while its scan runs: \(scanning)")
        try check(LookScanHeroLayout.titleStep == .title, "the hub's title is one step above a heading (SH10)")
        for hasReport in [false, true] {
            let none = LookBrowsersChrome.of(hasReport: hasReport, hasBrowsers: false)
            try check(none.hub && !none.primary && !none.scanAgain, "Browsers with no list is its hub, with no button in the toolbar: \(none)")
        }
    }

    /// SH2, SH9: one tick per place the scan names before a scan, the tracker's total during one, every tick lit once it has finished.
    private static func smartCleanTakesOneTickPerPlace() throws {
        let idle = ScanHero.smartCleanIdle()
        try check(idle.page == .smartClean && idle.stage == .rest && idle.ring == .ticks(SmartCleanPlaces.placeCount) && !idle.turns,
                  "Idle and Waiting draw one tick per place, still: \(idle)")
        var tracker = SmartCleanScanTracker()
        let started = ScanHero.smartCleanScanning(tracker, finished: false)
        try check(started.ring == .ticks(SmartCleanPlaces.placeCount) && started.stage == .scanning && started.turns,
                  "a scan starts on the places it names, turning")
        tracker.observe(FfiProgress(operation: "scan", completed: 17, total: 52, message: "Xcode"))
        let running = ScanHero.smartCleanScanning(tracker, finished: false)
        try check(running.ring == .ticks(52) && running.centre == .mark && running.riders.isEmpty, "the ticks are the tracker's total: \(running)")
        let done = ScanHero.smartCleanScanning(tracker, finished: true)
        try check(done.stage == .finished && !done.turns && done.ring == .ticks(52), "a finished scan lights every tick and stops turning")
        try check(ScanHero.smartClean(total: 0).ring == .ticks(1), "a ring always has a tick")
        let turns = ScanHero.riderAngles(4)
        try check(turns == [0, 0.25, 0.5, 0.75] && ScanHero.riderAngles(0).isEmpty, "ticks and riders start at 12 o'clock and go round evenly")
        let top = LookHubTicks.ends(turn: 0, side: 140)
        try check(abs(top.inner.x) < 0.001 && abs(top.inner.y - 59.5) < 0.001 && abs(top.outer.y - 66.5) < 0.001,
                  "a tick is 7 pt long, centred on the track circle: \(top)")
    }

    /// SH3, SH9: the hero before a scan and during one, the count as a figure with its room kept before the first count, a folder
    /// scan's folder under Stop; a finished state keeps the plain ring and its words.
    private static func largeFilesTakesItsHeroBeforeAndDuringAScanOnly() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-scan-hero-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let files = LargeFilesState(engine: HeldFiles(), actions: actions)
        files.runRecorder.store = CleanRunReportStore(directory: folder.appendingPathComponent("runs"))

        let idle = LookLargeFilesHubModel.of(files, reviewsPermissions: true)
        try check(idle.hero == .largeFiles(scanning: false) && idle.figure == nil && idle.actions == [.start],
                  "Idle takes the page's hero and keeps Start Scan: \(idle)")
        try check(idle.quiet?.text == "Home folder · read-only scan" && idle.showsFoot, "Idle keeps its scope line and its chips (D3)")

        let downloads = "/Users/alice/Downloads"
        let scan = files.scan(in: downloads)
        let first = LookLargeFilesHubModel.of(files, reviewsPermissions: true)
        try check(first.figure?.shown == false && first.figure?.label == "Checked", "the count's room is kept before core's first count: \(first)")
        for _ in 0..<400 where files.checked < 2 { try await Task.sleep(for: .milliseconds(5)) }
        let scanning = LookLargeFilesHubModel.of(files, reviewsPermissions: true)
        try check(scanning.hero == .largeFiles(scanning: true) && scanning.hero?.turns == true && scanning.phase == .counting,
                  "scanning turns the hero's ring: \(scanning)")
        try check(scanning.figure == ScanHeroFigure(value: LargeFilesCopy.count(18_420), label: "Checked"), "the count is a figure over Checked")
        try check(scanning.quiet == .init(text: "In Downloads") && scanning.actions == [.stop] && scanning.value == LargeFilesCopy.checked(18_420),
                  "a folder scan keeps In <folder> under Stop, and VoiceOver still hears the count from the ring")
        files.cancel()
        await scan?.value
        let stopped = LookLargeFilesHubModel.of(files, reviewsPermissions: true)
        try check(stopped.hero == nil && stopped.figure == nil && stopped.phase == .idle && stopped.title == LookLargeFilesHubModel.stoppedTitle,
                  "a finished state keeps the plain ring: \(stopped)")
    }

    /// SH4: none, one and eight found; a browser with no installed copy has no icon and is left off the ring.
    private static func theBrowsersWithAnInstalledCopyRideTheRing() throws {
        let none = ScanHero.browsers(found: [], reading: nil, scanning: false, installed: installed())
        try check(none.riders.isEmpty && none.centre == .mark && none.stage == .rest && none.ring == .track, "no browser found: the globe alone")
        let one = ScanHero.browsers(found: [safari], reading: nil, scanning: false, installed: installed())
        try check(one.riders == [.init(bundleID: safari.bundleID, path: path(safari))], "one browser rides at the top: \(one)")
        let all = ScanHero.browsers(found: eight, reading: nil, scanning: false, installed: installed())
        try check(all.riders.map(\.bundleID) == eight.map(\.bundleID) && ScanHero.riderAngles(all.riders.count).count == 8,
                  "core's eight ride in its scan order")
        let partly = ScanHero.browsers(found: three, reading: nil, scanning: false, installed: installed(missing: [brave.bundleID]))
        try check(partly.riders.map(\.bundleID) == [chrome.bundleID, safari.bundleID], "a profile left behind has no icon and is left off: \(partly)")
        let twoCopies = ScanHero.browsers(found: [chrome], reading: nil, scanning: false) { _ in ["/Users/alice/Applications/Chrome.app", "/Applications/Chrome.app"] }
        try check(twoCopies.riders.first?.path == "/Applications/Chrome.app", "with two copies the icon is always the same one")
    }

    /// SH9: the browser core names sits inside the ring while scanning, and nothing on the ring changes; the globe when it has no
    /// icon, is not on the list, or no scan runs.
    private static func theBrowserBeingReadSitsInsideTheRing() throws {
        let reading = ScanHero.browsers(found: three, reading: "Brave", scanning: true, installed: installed())
        try check(reading.centre == .browser(path: path(brave)) && reading.stage == .scanning && reading.turns, "Brave is read: its icon is inside the ring")
        try check(reading.riders.count == 3, "no icon leaves the ring while its browser is read")
        let waiting = ScanHero.browsers(found: three, reading: nil, scanning: true, installed: installed())
        try check(waiting.centre == .mark && waiting.turns, "before core names a browser the globe stays")
        let unlisted = ScanHero.browsers(found: three, reading: "Orion", scanning: true, installed: installed())
        try check(unlisted.centre == .mark, "a browser discovery did not list has no icon to show")
        let iconless = ScanHero.browsers(found: three, reading: "Brave", scanning: true, installed: installed(missing: [brave.bundleID]))
        try check(iconless.centre == .mark && iconless.riders.count == 2, "a browser with no installed copy is read under the globe")
        let idle = ScanHero.browsers(found: three, reading: "Brave", scanning: false, installed: installed())
        try check(idle.centre == .mark, "no scan runs: the globe")
    }

    /// SH9: `2 of 3` over `Browsers`, the place of the browser core names among those found; hidden, with its room, until then.
    private static func theFigureCountsThroughTheBrowsersFound() throws {
        try check(ScanHeroFigure.browsers(found: three, reading: "Brave") == ScanHeroFigure(value: "2 of 3", label: "Browsers"), "Brave is the second of three")
        try check(ScanHeroFigure.browsers(found: eight, reading: "Firefox").value == "8 of 8", "the last of eight")
        let before = ScanHeroFigure.browsers(found: three, reading: nil)
        try check(!before.shown && before.label == "Browsers" && before.value == "0 of 3", "before a browser is named the figure keeps its room: \(before)")
        try check(!ScanHeroFigure.browsers(found: three, reading: "Orion").shown, "a browser off the list is not counted")
        try check(!ScanHeroFigure.browsers(found: [], reading: "Safari").shown, "with nothing found there is nothing to count through")
    }

    /// SH4, SH5, SH8: each state of Browsers with no list, its action and what ⌘R does; the toolbar carries no button beside the hub.
    private static func browsersHubSaysEachStateAndLeavesTheToolbarEmpty() throws {
        func hub(_ phase: BrowsersState.Phase, reading: String? = nil, held: String? = nil) -> LookBrowsersHubModel {
            LookBrowsersHubModel.make(phase: phase, found: three, reading: reading, installed: installed(), held: held)
        }
        let idle = hub(.idle)
        try check(idle.title == "See what each browser keeps" && idle.actions == [.start] && idle.commandR == .start && idle.enabled(.start),
                  "before a scan: Start Scan in the body, and ⌘R starts it: \(idle)")
        try check(idle.phase == .idle && idle.mark == "globe" && idle.hero?.riders.count == 3 && idle.figure == nil && idle.sentence == nil,
                  "the globe inside the ring, the three browsers on it, no line under Start Scan")
        let named = hub(.scanning, reading: "Brave")
        try check(named.title == "Scanning Brave…" && named.figure?.value == "2 of 3" && named.actions == [.stop] && named.commandR == nil,
                  "while scanning the title names the browser, the figure counts, Stop stands alone: \(named)")
        try check(named.phase == .counting && named.value == "Scanning Brave… 2 of 3" && named.hero?.centre == .browser(path: path(brave)),
                  "VoiceOver hears the browser and the count from the ring, never a percentage")
        let unnamed = hub(.scanning)
        try check(unnamed.title == "Scanning browsers…" && unnamed.figure?.shown == false && unnamed.value == "Scanning browsers…",
                  "before core names one: Scanning browsers… and the figure's room")
        let none = hub(.ready)
        try check(none.title == "No browsers found" && none.phase == .done(freed: false) && none.value == "No browsers found" && none.hero == nil,
                  "no browsers found keeps the finished ring and says so: \(none)")
        try check(none.actions == [.scanAgain] && none.commandR == .scanAgain, "Scan Again, and ⌘R scans again")
        let failed = hub(.failed("The disk could not be read."))
        try check(failed.title == "The scan couldn’t finish" && failed.sentence == "The disk could not be read." && failed.mark == "exclamationmark.octagon",
                  "a failed scan says why under the critical mark: \(failed)")
        try check(failed.phase == .flagged(.critical) && failed.hero == nil && failed.commandR == .scanAgain, "and keeps today's flagged ring")
        let held = hub(.idle, held: "Wait for the Clean to finish.")
        try check(!held.enabled(.start) && held.enabled(.stop) && held.commandR == .start, "a held scan turns Start Scan and ⌘R off, never Stop (SH5)")

        // The toolbar beside the page's body: no button in any hub state, today's buttons beside the list.
        for hasReport in [false, true] {
            let chrome = LookBrowsersChrome.of(hasReport: hasReport, hasBrowsers: false)
            try check(chrome.hub && !chrome.primary && !chrome.scanAgain, "the hub leaves the toolbar with no button: \(chrome)")
        }
        let listed = LookBrowsersChrome.of(hasReport: true, hasBrowsers: true)
        try check(!listed.hub && listed.primary && listed.scanAgain, "beside the list the toolbar carries Clean All and Scan Again")
    }

    /// SH4, SH9: the page asks core's discovery through the engine, without a scan; a scan's last named browser stays after core's
    /// closing report, and goes when the scan ends.
    private static func thePageAsksCoreForTheBrowsersAndKeepsTheOneBeingRead() async throws {
        let (clean, _, _, cleanup) = CleanTests.make()
        defer { cleanup() }
        let state = BrowsersState(engine: NamingBrowsers(), clean: clean, actions: clean.actions)
        state.safariData = { .observed("readable") }
        try check(state.found.isEmpty && state.reading == nil, "nothing is listed before the page asks")
        await state.discover().value
        try check(state.found == three && state.phase == .idle && state.report == nil, "discovery lists the browsers and scans nothing: \(state.found)")
        let scan = state.scan()
        for _ in 0..<400 where state.scanning != "" || state.reading == nil { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.scanning == "" && state.reading == "Brave", "after core's closing report the last browser read stays: \(state.reading ?? "nil")")
        let hub = LookBrowsersHubModel.of(state, held: nil)
        try check(hub.title == "Scanning Brave…" && hub.figure?.value == "2 of 3", "the hub keeps naming it: \(hub.title)")
        state.cancel()
        await scan?.value
        try check(state.reading == nil && state.phase == .idle, "a stopped first scan is back before a scan, with no browser being read")
    }
}
