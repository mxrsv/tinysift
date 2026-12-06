#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine
import UniformTypeIdentifiers

/// The Browsers page (task 08) in the real window, over `BrowsersFixture` (nothing is read from a
/// browser, nothing is removed), at 1180 × 760, dark, so a render can sit beside the mock's shots
/// . Each is a render,
/// not the running app.
///
/// With `BrowsersTableSwitch` on (every scene build) the page is the table: `browsers-ready` and `-running` its calm and Chrome-open
/// states, `browsers-panel` a profile's panel over it, `-panel-running` the same with Chrome open, `-panel-worst` the worst data's.
/// `browsers-ready`: scanned, Space ticked ahead (`a-ready`). `-scanning`: a second scan under way over the first one's list
/// (`a-scan`). `-running`: Chrome open, its figures from core's measure, the quit line, nothing of it ticked (`a-running`). `-perm`: Chrome
/// open and Safari's data refused, Safari picked: the Full Disk Access line (`a-perm`). `-cleaned`: Space everywhere and mxrsv's
/// Privacy cleaned, the notice with Undo (`a-cleaned`; the fixture answers the privacy write, nothing is written). `-empty`: nothing left
/// (`a-empty`). `-worst`: Chrome with 13 profiles, a long name, six-figure counts, Arc running, Edge and Firefox (`a-worst`). `-idle`:
/// before the first scan.
///
/// Task 09, Chrome running with its processes in the sample (the head's 1.8 GB and 6%), a profile picked whose parts are short so the
/// Open tabs card at the column's foot is in view, in a taller window (1180 × 1000): `browsers-tabs` 23 tabs listed (`tabsBlock`);
/// `-ask` macOS not asked yet, the Allow gate (`a-perm`'s tab state); `-denied` refused, the Settings gate; `-firefox` Firefox picked
/// (`b.firefox`); `-timeout` Chrome did not answer; `-worst` 486 tabs, two long titles, one closed with its notice and Undo.
///
/// Scan-prep heroes: the states
/// with no list, as the hub. `browsers-idle` with the fixture's three browsers on the
/// ring, `-idle-eight`, `-idle-one` and `-idle-zero` with core's eight, one and none; `-first-scan` reading the second of three and
/// `-first-scan-eight` the fourth of eight; `-none` a scan that found no browser; `-failed` and `-failed-worst` core's message, short
/// and long. A browser this Mac has installed draws its own icon; the others draw the generic application icon as a stand-in.
extension Main {
    static let browserHubScenes: Set<SnapshotScene> = [.browsersFirstScan, .browsersFirstScanEight, .browsersNone, .browsersFailed,
                                                       .browsersFailedWorst, .browsersIdleEight, .browsersIdleOne, .browsersIdleZero]
    static let lookBrowsersScenes: Set<SnapshotScene> = browserHubScenes.union([
        .browsersReady, .browsersScanning, .browsersRunning, .browsersPerm, .browsersCleaned, .browsersEmpty, .browsersWorst, .browsersIdle,
        .browsersTabs, .browsersTabsAsk, .browsersTabsDenied, .browsersTabsFirefox, .browsersTabsTimeout, .browsersTabsWorst,
        .browsersPanel, .browsersPanelRunning, .browsersPanelWorst])

    /// Core's eight browsers, in its scan order.
    private static let eightBrowsers: [FfiDiscoveredBrowser] = {
        let listed: [(FfiBrowserKind, String, String)] = [
            (.chrome, "Google Chrome", "com.google.Chrome"), (.arc, "Arc", "company.thebrowser.Browser"), (.brave, "Brave", "com.brave.Browser"),
            (.edge, "Microsoft Edge", "com.microsoft.edgemac"), (.vivaldi, "Vivaldi", "com.vivaldi.Vivaldi"),
            (.opera, "Opera", "com.operasoftware.Opera"), (.safari, "Safari", "com.apple.Safari"), (.firefox, "Firefox", "org.mozilla.firefox")]
        return listed.map { FfiDiscoveredBrowser(kind: $0.0, name: $0.1, bundleId: $0.2) }
    }()

    private static let worstFailure = "The scan stopped because ~/Library/Application Support/Google/Chrome/Profile 12/Extensions could not be "
        + "read after three tries: another process was writing to it, the read timed out before it finished, and the folders after it were "
        + "never reached, so nothing from this scan is shown."

    /// How a hub scene's scan goes, and what discovery lists for its ring (nil: the fixture's three).
    private static func hubEngine(_ scene: SnapshotScene) -> (scan: DisplayBrowsersEngine.Scan, found: [FfiDiscoveredBrowser]?) {
        switch scene {
        case .browsersFirstScan: (.reads("Brave"), nil)
        case .browsersFirstScanEight: (.reads("Microsoft Edge"), eightBrowsers)
        case .browsersNone: (.none, [])
        case .browsersFailed: (.fails("TinySift could not read the browsers’ folders."), nil)
        case .browsersFailedWorst: (.fails(worstFailure), eightBrowsers)
        case .browsersIdleEight: (.fixture, eightBrowsers)
        case .browsersIdleOne: (.fixture, [eightBrowsers[6]])
        case .browsersIdleZero: (.fixture, [])
        default: (.fixture, nil)
        }
    }
    static let browserTabScenes: Set<SnapshotScene> = [.browsersTabs, .browsersTabsAsk, .browsersTabsDenied, .browsersTabsFirefox,
                                                       .browsersTabsTimeout, .browsersTabsWorst]

    private static func tabSource(_ scene: SnapshotScene) -> DisplayBrowserTabSource {
        switch scene {
        case .browsersTabsAsk: DisplayBrowserTabSource(access: .notDetermined, list: [])
        case .browsersTabsDenied: DisplayBrowserTabSource(access: .denied, list: [])
        case .browsersTabsTimeout: DisplayBrowserTabSource(access: .granted, list: [], fails: true)
        case .browsersTabsWorst: DisplayBrowserTabSource(access: .granted, list: BrowsersFixture.tabs(486, longTitles: true))
        default: DisplayBrowserTabSource(access: .granted, list: BrowsersFixture.tabs(23))
        }
    }

    @MainActor static func renderLookBrowsers(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let data: BrowsersFixture.State = switch scene {
        case .browsersRunning, .browsersPanelRunning, .browsersTabs, .browsersTabsAsk, .browsersTabsDenied, .browsersTabsTimeout, .browsersTabsWorst: .running
        case .browsersPerm: .perm
        case .browsersEmpty: .empty
        case .browsersWorst, .browsersPanelWorst, .browsersTabsFirefox: .worst
        default: .normal
        }
        let stalls = scene == .browsersScanning
        let hub = hubEngine(scene)
        let state = AppState(cleanEngine: DisplayBrowsersCleanEngine(state: data, stallsAfterFirst: stalls),
                             browsersEngine: DisplayBrowsersEngine(state: data, stallsAfterFirst: stalls, scan: hub.scan, found: hub.found),
                             browserTabSource: tabSource(scene), markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .browsers
        state.sidebarWidth = AppState.clampSidebar(204)
        let browsers = state.browsers
        // The fixture says which data macOS keeps private (`-perm`); this Mac's own Safari folder never decides a scene.
        browsers.safariData = { .observed("fixture") }
        // The hub's ring: a browser this Mac has draws its own icon, any other the generic application icon, so every scene draws
        // the browsers its fixture lists whatever is installed here.
        browsers.appPaths = { id in
            let installed = BrowserUsage.installedPaths(id)
            return installed.isEmpty ? ["/scan-hero-fixture/\(id).app"] : installed
        }
        LookBrowserIcons.standIn = { _ in NSWorkspace.shared.icon(for: .applicationBundle) }
        await browsers.discover().value
        let waits = [.browsersIdle, .browsersIdleEight, .browsersIdleOne, .browsersIdleZero, .browsersFirstScan, .browsersFirstScanEight].contains(scene)
        if !waits { await browsers.scan()?.value }
        switch scene {
        case .browsersPerm:
            browsers.openDetail(BrowserProfileKey(kind: .safari, profileID: ""))
        case .browsersWorst:
            browsers.select(BrowserProfileKey(kind: .chrome, profileID: "Profile 10"))
        case .browsersPanel, .browsersPanelRunning:
            browsers.openDetail(BrowserProfileKey(kind: .chrome, profileID: "Profile 6"))
        case .browsersPanelWorst:
            browsers.openDetail(BrowserProfileKey(kind: .chrome, profileID: "Profile 10"))
        case .browsersCleaned:
            browsers.toggle(.privacy, of: BrowserProfileKey(kind: .chrome, profileID: "Profile 5"))
            browsers.requestClean { _, decide in decide(true) }
            for _ in 0..<200 where browsers.notice == nil { try await Task.sleep(for: .milliseconds(25)) }
            await browsers.running?.value
        case .browsersTabsFirefox:
            browsers.openDetail(BrowserProfileKey(kind: .firefox, profileID: "abcd1234.default-release"))
        case _ where browserTabScenes.contains(scene):
            state.apply(BrowsersFixture.processes())
            browsers.appPaths = { $0 == "com.google.Chrome" ? ["/Applications/Google Chrome.app"] : [] }
            browsers.openDetail(BrowserProfileKey(kind: .chrome, profileID: "Profile 2"))
            let chrome = BrowserTabsTarget(kind: .chrome, bundleID: "com.google.Chrome", name: "Chrome")
            await browsers.tabs.open(chrome)?.value
            if scene == .browsersTabsWorst, case .loaded(let list)? = browsers.tabs.phase(.chrome) {
                await browsers.tabs.close(list[1], in: chrome)?.value
            }
        default: break
        }
        var stalled: Task<Void, Never>?
        if stalls || scene == .browsersFirstScan || scene == .browsersFirstScanEight {
            stalled = browsers.scan()
            try await Task.sleep(for: .milliseconds(300))
        }
        do {
            let height: CGFloat = browserTabScenes.contains(scene) ? 1000 : 760
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: snapshotWindow(NSSize(width: 1180, height: height)),
                                           to: url)
        } catch NewLookRealFixture.Failure.scrolls {
            print("The list and the detail scroll inside the page, as the mock's")
        }
        if let stalled {
            browsers.cancel()
            state.clean.cancel()
            await stalled.value
        }
        print("Rendered \(scene.rawValue) on the fixture browsers to \(url.path)")
    }
}
#endif
