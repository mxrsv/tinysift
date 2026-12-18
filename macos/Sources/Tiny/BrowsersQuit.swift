import AppKit

// Quitting a running browser from TinySift (B12, D2), shared by the Browsers page and the board's Browsers sheet: the app's own Quit of
// the browser's one running copy, matched by PID and launch time (`AppQuit.resolve`), asked through the shared `ActionState`, so its
// confirmation, guard, marker and outcome are every Quit's.
//
// Public API
//   BrowsersQuit.listed(_:)          macOS lists a running copy of the browser with this bundle id
//   BrowsersQuit.line(_:state:)      the Quit button's state for a running browser; nil when there is nothing to quit
//   BrowsersQuit.refusal(_:state:)   why a running browser cannot be quit from here; nil when it can
//   BrowsersQuit.forClean(_:state:)  the quit a Clean asks for before it runs

@MainActor enum BrowsersQuit {
    /// The running copies of a browser macOS lists: its own bundle id and the editions named after it, as core counts them. Only
    /// regular apps: the browser's own helper app (`com.google.Chrome.helper`, an accessory with no launch time) is not a copy.
    static func copies(_ bundleID: String) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular && (app.bundleIdentifier.map { $0 == bundleID || $0.hasPrefix(bundleID + ".") } ?? false)
        }
    }

    static func listed(_ bundleID: String) -> Bool { !copies(bundleID).isEmpty }

    static func line(_ browser: BrowserIdentity, state: AppState) -> LookQuitLine.Quit? {
        guard browser.isRunning else { return nil }
        if let why = refusal(browser, state: state) { return LookQuitLine.Quit(reason: why) {} }
        guard let group = group(of: browser, state: state), case .ready(let target) = AppQuit.resolve(group) else { return nil }
        let actions = state.actions
        let summary = ActionCopy.request(app: target).summary
        if actions.pending?.summary == summary || actions.running?.summary == summary { return LookQuitLine.Quit(quitting: true) {} }
        if state.browsers.isWorking { return LookQuitLine.Quit(reason: "Wait for the Clean to finish.") {} }
        if actions.isRunning || actions.pending != nil { return LookQuitLine.Quit(reason: ActionCopy.busy.text) {} }
        return LookQuitLine.Quit { actions.request(app: target) }
    }

    /// Core still counts a copy after a quit, the app cannot tell which copy to quit, or several copies run (core waits for every one,
    /// so quitting one would not let Clean run).
    static func refusal(_ browser: BrowserIdentity, state: AppState) -> String? {
        let name = browser.shortName
        if state.browsers.quitScanned.contains(browser.bundleID) { return BrowsersCopy.quitLeftover(name) }
        guard let group = group(of: browser, state: state), case .ready = AppQuit.resolve(group) else { return BrowsersCopy.quitUnlisted(name) }
        let count = copies(browser.bundleID).count
        return count > 1 ? BrowsersCopy.quitCopies(name, count: count) : nil
    }

    /// A running browser in a Clean's plan (D2), through `AppQuitControl` (the shared confirmation, guard and notice). One that cannot
    /// be quit from here posts the quit line's reason and is refused.
    static func forClean(_ browser: BrowserIdentity, state: AppState) async -> AppQuitResult {
        if let why = refusal(browser, state: state) {
            state.actions.post(ActionNotice(tone: .warning, text: why))
            return .refused(why)
        }
        guard let group = group(of: browser, state: state) else { return .refused(BrowsersCopy.quitUnlisted(browser.shortName)) }
        return await AppQuitControl.quit(group, actions: state.actions)
    }

    /// The browser's app group, as `AppGroups` names its bundle.
    private static func group(of browser: BrowserIdentity, state: AppState) -> AppGroup? {
        let paths = state.browsers.appPaths(browser.bundleID)
        return state.groups.first { $0.bundlePath.map(paths.contains) ?? false }
    }
}
