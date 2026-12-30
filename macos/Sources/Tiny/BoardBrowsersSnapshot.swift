#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The board's Browsers sheet scenes (spec 2026-12-13-widget-board, track B, D96, D202 to D206; renders "TinySift — Browsers Sheet", "—
/// Extensions" and "— Open tabs") over the `board` scene's board, through a real `BrowsersState` on `BrowsersFixture`'s display engines:
/// invented browsers, nothing is read, cleaned, quit or closed. Each is a render, not the running app.
/// `board-browsers`: a scan from 2 hours ago, every browser closed, Personal open on its three parts with Privacy ticked.
/// `board-browsers-held` (D204): Chrome running, its line with the orange triangle, the open row's offline data with no tick.
/// `board-browsers-cleaned` (D92, D202): after a Clean of caches and cookies: the result line with Undo, Empty Trash and `Scanning again
/// ends Undo.`. `board-browsers-perm`: Safari's data refused, Safari open on the Full Disk Access line.
/// `board-browsers-locked` (D332): every browser refused, one message with the button in place of the list.
/// `board-browsers-first` (D94): before any scan. `board-browsers-scanning`: a first scan reading the second of three browsers.
/// `board-browsers-empty`: a scan with nothing to clean. `board-browsers-none`: a scan that found no browser. `board-browsers-failed`: a
/// scan that could not finish. `board-browsers-worst`: 13 Chrome profiles, a long name and six-figure counts at the window's minimum width.
/// `board-browsers-extensions` (D96): the Extensions segment. `board-browsers-tabs` (D203, D205): the Open tabs segment right after a
/// close, with Undo. `board-browsers-tabs-ask`: the same before macOS was asked, with Allow.
extension Main {
    static let boardBrowsersScenes: Set<SnapshotScene> = [.boardBrowsers, .boardBrowsersHeld, .boardBrowsersCleaned, .boardBrowsersPerm, .boardBrowsersLocked,
                                                          .boardBrowsersFirst, .boardBrowsersScanning, .boardBrowsersEmpty, .boardBrowsersNone,
                                                          .boardBrowsersFailed, .boardBrowsersWorst, .boardBrowsersExtensions,
                                                          .boardBrowsersTabs, .boardBrowsersTabsAsk]

    @MainActor static func renderBoardBrowsers(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let data: BrowsersFixture.State = switch scene {
        case .boardBrowsersHeld, .boardBrowsersTabs, .boardBrowsersTabsAsk: .running
        case .boardBrowsersPerm: .perm
        case .boardBrowsersLocked: .locked
        case .boardBrowsersEmpty: .empty
        case .boardBrowsersWorst: .worst
        default: .normal
        }
        let scanMode: DisplayBrowsersEngine.Scan = switch scene {
        case .boardBrowsersScanning: .reads("Brave")
        case .boardBrowsersNone: .none
        case .boardBrowsersFailed: .fails("TinySift could not read the browsers’ folders.")
        default: .fixture
        }
        let tabSource = scene == .boardBrowsersTabsAsk ? DisplayBrowserTabSource(access: .notDetermined, list: [])
            : DisplayBrowserTabSource(access: .granted, list: BrowsersFixture.tabs(14))
        let state = AppState(cleanEngine: DisplayBrowsersCleanEngine(state: data),
                             browsersEngine: DisplayBrowsersEngine(state: data, scan: scanMode),
                             browserTabSource: tabSource, markerDirectory: markers, cleanDefaults: cleanDefaults)
        let browsers = state.browsers
        // The fixture says which data macOS keeps private; this Mac's own Safari folder never decides a scene.
        browsers.safariData = { .observed("fixture") }
        browsers.appPaths = { ["/Applications/\($0).app"] }
        await browsers.discover().value
        var stalled: Task<Void, Never>?
        switch scene {
        case .boardBrowsersFirst: break
        case .boardBrowsersScanning:
            stalled = browsers.scan()
            try await Task.sleep(for: .milliseconds(300))
        default: await browsers.scan()?.value
        }
        let personal = BrowserProfileKey(kind: .chrome, profileID: "Profile 6")
        var segment = BoardBrowsersSegment.clean
        let chrome = BrowserTabsTarget(kind: .chrome, bundleID: "com.google.Chrome", name: "Chrome")
        switch scene {
        case .boardBrowsers, .boardBrowsersHeld:
            browsers.toggle(.privacy, of: personal)
            browsers.openDetail(personal)
        case .boardBrowsersPerm:
            browsers.openDetail(BrowserProfileKey(kind: .safari, profileID: ""))
        case .boardBrowsersCleaned:
            browsers.toggle(.privacy, of: personal)
            // Offline site data is Trash only, so the line has something for Empty Trash.
            browsers.toggle(.offline, of: personal)
            browsers.requestClean { _, decide in decide(true) }
            for _ in 0..<200 where browsers.notice == nil { try await Task.sleep(for: .milliseconds(25)) }
            await browsers.running?.value
        case .boardBrowsersExtensions: segment = .extensions
        case .boardBrowsersTabs:
            segment = .tabs
            await browsers.tabs.open(chrome)?.value
            if case .loaded(let list)? = browsers.tabs.phase(.chrome) {
                await browsers.tabs.close(list[5], in: chrome, replacing: true)?.value
            }
        case .boardBrowsersTabsAsk:
            segment = .tabs
            await browsers.tabs.open(chrome)?.value
        default: break
        }
        let worst = scene == .boardBrowsersWorst
        let listed = NavigationSections.listed
        let hug = BoardLayout.defaultWindow(listed: listed)
        // Safari is the last group: its open row with the Full Disk Access line needs a taller window to be in view.
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: hug.width, height: scene == .boardBrowsersPerm ? hug.height * 1.75 : hug.height)
        var actions = BoardBrowsersSheetView.Actions()
        // Display only: a running browser's Quit is drawn ready and quits nothing.
        actions.quit = { $0.isRunning ? LookQuitLine.Quit {} : nil }
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {})
                .overlay {
                    BoardSheetFrame(close: {}) {
                        // Two hours after the scan, as the render says.
                        BoardBrowsersSheetView(browsers: browsers, now: Date().addingTimeInterval(2 * 3_600 + 60), segment: segment, actions: actions)
                    }
                }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url, pageScrolls: true)
        if let stalled {
            browsers.cancel()
            await stalled.value
        }
        print("Rendered \(scene.rawValue) (\(browsers.page.profiles.count) profiles, phase \(browsers.phase)) to \(url.path)")
    }
}
#endif
