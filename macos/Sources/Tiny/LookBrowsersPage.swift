import AppKit
import SwiftUI

// The Browsers page: toolbar (`Browsers`, scan status, Scan Again, `Clean All`), the profile list beside the selected
// profile's detail, and the notice after a Clean floating over the foot. A running browser's quit line asks the app's
// own Quit confirmation; once macOS says a browser shown as running quit, the page scans again while the window shows.
// States with no list show the hub (`LookBrowsersHub`), where ⌘R scans and core discovers installed browsers for the ring.
//
// Public API
//   LookBrowsersPage(state:)          the page
//   LookBrowsersMetrics               the list column's width

struct LookBrowsersPage: View {
    let state: AppState
    @Environment(\.permissions) private var permissions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The window is on screen and reads; a scene render never scans on its own either way (`BrowsersState.watchesQuits`).
    @Environment(\.windowVisible) private var windowVisible

    private var browsers: BrowsersState { state.browsers }

    var body: some View {
        let page = browsers.page
        let chrome = LookBrowsersChrome.of(hasReport: browsers.report != nil, hasBrowsers: !page.groups.isEmpty)
        let table = BrowsersTableSwitch.built
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.browsers.title, status: LookPageStatus(.none, status),
                            primary: chrome.primary && !table ? clean(page, profile: nil) : nil) {
                if chrome.scanAgain {
                    scanAgain(table: table)
                }
            }
            if chrome.hub {
                LookBrowsersHub(model: .of(browsers, held: scanHeld), scan: { browsers.scan() != nil }, stop: { browsers.cancel() })
            } else if table {
                tableBody(page)
            } else {
                body(page)
            }
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .lookBrowsersPanel(open: panelProfile(page) != nil && BrowsersTableSwitch.built, close: browsers.closeDetail) {
            if let profile = panelProfile(page) {
                LookBrowsersPanel(profile: profile, browsers: browsers, quit: quit(profile.browser),
                                  clean: profileForward(page, profile.key)) { permissions?.showGuide(.fullDiskAccess) }
            }
        }
        .onDisappear { browsers.closeDetail() }
        .lookFloatingNotice { toast }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: browsers.notice)
        .animation(reduceMotion ? nil : Theme.Motion.base, value: browsers.tabs.notice)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { note in
            guard windowVisible,
                  let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier else { return }
            Task { await browsers.browserQuit(id, stillRunning: Self.listed) }
        }
        .onChange(of: windowVisible, initial: true) { _, visible in
            if visible { browsers.scanIfQuit(stillRunning: Self.listed) }
        }
        // The hub's ring holds the browsers core's discovery finds (SH4): asked when the hub shows, and again when the window does.
        .onChange(of: chrome.hub && windowVisible, initial: true) { _, shows in
            if shows { browsers.discover() }
        }
        // A quit seen while a scan, a Clean or Undo held scanning scans once the hold ends.
        .onChange(of: scanHeld == nil) { _, free in
            if free, windowVisible { browsers.scanIfQuit(stillRunning: Self.listed) }
        }
    }

    /// The running copies of a browser macOS lists: its own bundle id and the editions named after it, as core counts them. Only
    /// regular apps: the browser's own helper app (`com.google.Chrome.helper`, an accessory with no launch time) is not a copy.
    private static func copies(_ bundleID: String) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && (app.bundleIdentifier.map { $0 == bundleID || $0.hasPrefix(bundleID + ".") } ?? false)
        }
    }

    private static func listed(_ bundleID: String) -> Bool { !copies(bundleID).isEmpty }

    private var status: String {
        BrowsersCopy.status(scanning: browsers.isScanning ? (browsers.scanning ?? "") : nil, scannedAt: browsers.scannedAt,
                            cleanedAt: browsers.cleanedAt, now: browsers.currentDate)
    }

    /// Why Scan cannot start now: this page's scan or a Clean under way here, or a write elsewhere. Smart Clean's scan of the same
    /// categories does not hold it: the page's scan then reads the browsers only (`BrowsersState.scan`).
    private var scanHeld: String? {
        if browsers.ownScanRunning || browsers.phase == .scanning { return "Scanning…" }
        if browsers.isWorking { return "Wait for the Clean to finish." }
        if browsers.offersUndo { return "Close the notice to scan again: a scan ends Undo." }
        return browsers.writeElsewhere().map(RunningScan.waitFor)
    }

    // MARK: Toolbar's filled button (one Clean that adds up the ticks, B28)

    /// Clean All in the toolbar (`profile` nil, filled) or one profile's own Clean in its head (quiet): the same press, on its own
    /// plan (B28). `Cleaning…` shows on the control that started the Clean; the other is off meanwhile.
    private func clean(_ page: BrowsersPageModel, profile: BrowserProfileKey?) -> LookToolbarPrimary {
        let plan = page.plan(profile)
        let title = profile == nil ? "Clean All" : "Clean"
        if browsers.isWorking {
            let mine = browsers.cleanStartedFrom == profile
            return LookToolbarPrimary(title: mine ? "Cleaning…" : title, enabled: false, help: "Cleaning") {}
        }
        // Off whenever Clean's own path would refuse the press, so a press always asks or says why (`BrowsersState.cleanHeld`), or
        // when a running browser in the plan cannot be quit from here (D2): the quit line's reason.
        let held = browsers.isScanning || plan.isEmpty ? nil : browsers.cleanHeld(profile) ?? plan.quitFirst.lazy.compactMap(quitRefusal).first
        let help: String? = browsers.isScanning ? CleanCopy.waitForScan : plan.isEmpty ? "Tick what to clean first" : held
        let parts: (figure: CleanFigure?, more: [String]) = browsers.isScanning ? (nil, []) : BrowsersCopy.cleanParts(plan)
        return LookToolbarPrimary(title: title, figure: parts.figure, more: parts.more,
                                  enabled: !browsers.isScanning && !plan.isEmpty && held == nil, help: help) { requestClean(profile) }
    }

    private func requestClean(_ profile: BrowserProfileKey?) {
        _ = browsers.requestClean(profile: profile, quit: quitForClean) { copy, decide in
            ConfirmDialog.confirmMove(copy, unavailable: { decide(false) }, finish: decide)
        }
    }

    /// A running browser in a Clean's plan (D2): the quit line's own Quit, through `AppQuitControl` (the shared confirmation, guard and
    /// notice). One that cannot be quit from here posts the quit line's reason and is refused.
    private func quitForClean(_ browser: BrowserIdentity) async -> AppQuitResult {
        if let why = quitRefusal(browser) {
            state.actions.post(ActionNotice(tone: .warning, text: why))
            return .refused(why)
        }
        guard let group = group(of: browser) else { return .refused(BrowsersCopy.quitUnlisted(browser.shortName)) }
        return await AppQuitControl.quit(group, actions: state.actions)
    }

    // MARK: The table page (visual-axis fixes, mock `browsers(S)`), development builds only (`BrowsersTableSwitch`)

    /// Scan Again, in the header: the one rescan face every page shares, on the table page and the two-column page alike.
    @ViewBuilder private func scanAgain(table: Bool) -> some View {
        LookRescanButton(held: scanHeld, help: browsers.unfinishedUndo ? BrowsersCopy.scanEndsUndo : "\(LookRescanButton.title) (⌘R)") { browsers.scan() }
    }

    private func tableBody(_ page: BrowsersPageModel) -> some View {
        ScrollView {
            LookBrowsersTable(page: page, browsers: browsers, forward: forward(page))
                .padding(.bottom, browsers.notice == nil ? 0 : LookFloatingNotice.clearance)
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The profile whose panel is open, while it is still in the scan.
    private func panelProfile(_ page: BrowsersPageModel) -> BrowserProfileModel? { page.profile(browsers.detail) }

    /// The hero's forward button: Clean All's press and plan, its title carrying the figure it takes. Off, it keeps its place and its tooltip.
    private func forward(_ page: BrowsersPageModel) -> LookBrowsersForward {
        let primary = clean(page, profile: nil)
        if browsers.isWorking {
            return LookBrowsersForward(title: browsers.cleanStartedFrom == nil ? "Cleaning…" : "Clean…", enabled: false, help: primary.help, action: {})
        }
        let taken = primary.enabled ? BrowsersCopy.cleanFigure(page.plan) : nil
        return LookBrowsersForward(title: taken.map { "Clean \($0)…" } ?? "Clean…", enabled: primary.enabled, help: primary.help,
                                   action: primary.action)
    }

    /// The panel's `Clean profile…`: this profile's ticked parts alone (B28).
    private func profileForward(_ page: BrowsersPageModel, _ key: BrowserProfileKey) -> LookBrowsersForward {
        let primary = clean(page, profile: key)
        let title = browsers.isWorking && browsers.cleanStartedFrom == key ? "Cleaning…" : "Clean profile…"
        return LookBrowsersForward(title: title, enabled: primary.enabled, help: primary.help, action: primary.action)
    }

    // MARK: The list beside the detail (mock `.nct.bA`)

    private func body(_ page: BrowsersPageModel) -> some View {
        let shown = page.profile(browsers.selected) ?? page.profiles.first
        return HStack(alignment: .top, spacing: LookFrame.columns) {
            LookBrowsersList(page: page, browsers: browsers, selected: shown?.key)
                .frame(width: LookBrowsersMetrics.list)
            if let shown {
                LookBrowsersDetail(profile: shown, browsers: browsers, usage: usage(shown.browser), clean: clean(page, profile: shown.key),
                                   quit: quit(shown.browser)) {
                    permissions?.showGuide(.fullDiskAccess)
                }
                    .id(shown.key)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The browser's whole memory and CPU from the app's last sample, by its app group (R9); nil while it does not run. Only the
    /// selected browser's group is looked up, once per sample.
    private func usage(_ browser: BrowserIdentity) -> BrowserUsage? {
        BrowserUsage.of(paths: browsers.appPaths(browser.bundleID), groups: state.groups, totalMemory: state.systemUsage?.memoryTotalBytes,
                        cores: state.systemUsage?.logicalCores.map(Int.init))
    }

    /// The quit line's button (B12): the app's own Quit of the browser's one running copy, matched by PID and launch time
    /// (`AppQuit.resolve`), asked through the shared `ActionState`, so its confirmation, guard, marker and outcome are every Quit's.
    private func quit(_ browser: BrowserIdentity) -> LookQuitLine.Quit? {
        guard browser.isRunning else { return nil }
        if let why = quitRefusal(browser) { return LookQuitLine.Quit(reason: why) {} }
        guard let group = group(of: browser), case .ready(let target) = AppQuit.resolve(group) else { return nil }
        let actions = state.actions
        let summary = ActionCopy.request(app: target).summary
        if actions.pending?.summary == summary || actions.running?.summary == summary { return LookQuitLine.Quit(quitting: true) {} }
        if browsers.isWorking { return LookQuitLine.Quit(reason: "Wait for the Clean to finish.") {} }
        if actions.isRunning || actions.pending != nil { return LookQuitLine.Quit(reason: ActionCopy.busy.text) {} }
        return LookQuitLine.Quit { actions.request(app: target) }
    }

    /// Why a running browser cannot be quit from here, nil when it can: core still counts a copy after a quit, the app cannot tell which
    /// copy to quit, or several copies run (core waits for every one, so quitting one would not let Clean run).
    private func quitRefusal(_ browser: BrowserIdentity) -> String? {
        let name = browser.shortName
        if browsers.quitScanned.contains(browser.bundleID) { return BrowsersCopy.quitLeftover(name) }
        guard let group = group(of: browser), case .ready = AppQuit.resolve(group) else { return BrowsersCopy.quitUnlisted(name) }
        let count = Self.copies(browser.bundleID).count
        return count > 1 ? BrowsersCopy.quitCopies(name, count: count) : nil
    }

    /// The browser's app group, as `AppGroups` names its bundle.
    private func group(of browser: BrowserIdentity) -> AppGroup? {
        let paths = browsers.appPaths(browser.bundleID)
        return state.groups.first { $0.bundlePath.map(paths.contains) ?? false }
    }

    // MARK: The notices: after a Clean (mock `.lgtoast`), and after closing tabs (B14)

    private var toast: some View {
        VStack(spacing: Theme.Space.s2) {
            if let closed = browsers.tabs.notice {
                LookFloatingNotice(mark: closed.detail == nil ? .ok : .warning, title: closed.title, detail: closed.detail,
                                   actions: [LookNoticeAction(title: browsers.tabs.reopening ? "Opening…" : "Undo", enabled: !browsers.tabs.reopening && !state.actions.isRunning,
                                                              help: closed.undoHelp) { browsers.tabs.undo() }],
                                   dismiss: browsers.tabs.reopening ? nil : { browsers.tabs.dismissNotice() })
            }
            if let notice = browsers.notice {
                LookFloatingNotice(mark: notice.mark == .ok ? .ok : .warning, title: notice.title, detail: notice.detail,
                                   actions: notice.undo.isEmpty ? [] : [LookNoticeAction(title: notice.retry ? "Try Undo again" : "Undo",
                                                                                        enabled: !browsers.cleaning && !state.actions.isRunning) {
                                       browsers.undo()
                                   }],
                                   dismiss: browsers.cleaning ? nil : { browsers.dismissNotice() })
            }
        }
    }
}

/// The page's columns: the profile list at the mock's 252 pt (`.nct.bA`), the detail taking the rest.
enum LookBrowsersMetrics {
    static let list: CGFloat = 252
    /// A profile row: the avatar's column and the row's least height (mock `.bp` 20 px, 40 px).
    static let avatar: CGFloat = 20
    static let row: CGFloat = 40
    /// A profile under its browser's band starts at the band's title (mock `.bp` padding-left 24).
    static let indent = Theme.Space.s6
    /// The head's memory bar (mock `.nbar` 64 px).
    static let usageBar: CGFloat = 64
}
