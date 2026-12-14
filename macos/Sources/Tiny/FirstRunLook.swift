import Foundation
import Observation

// The first-run look picker's logic (LG-U10, LG-U11, I1 to I3). Pure, so the native
// checks test it over throwaway defaults suites; `WelcomeLookPage.swift` draws it.
//
// Public API
//   FirstRunLook.launch(storedKeys:systemHasGlass:hasWelcomePage:)
//                                                     what this launch does: show the welcome page, store Default silently, or nothing
//   FirstRunLook.atLaunch(defaults:domain:systemHasGlass:hasWelcomePage:)
//                                                     reads the app's stored keys, stores Default for an upgrade, and says whether
//                                                     the welcome page shows; call once, before the app writes any key
//   FirstRunLook.quietlyReadable(_:home:)             a desktop picture the welcome page may read without a privacy prompt
//   FirstRunLookState                                 the page's pick, Continue, and Esc or a close counting as Default; gone,
//                                                     without writing, once a look is stored anywhere
//   FirstRunLookState.replay()                        Settings › General's `Show`: the page again over a stored look, starting on
//                                                     it; Continue stores the pick, Esc or a close keeps the look in use

enum FirstRunLook {
    enum Launch: Equatable {
        /// A fresh install on macOS 26: the window shows the welcome page first.
        case welcome
        /// An earlier version left its keys: Default is stored, so this rule is never asked again (I2).
        case storeDefault
        /// A look is stored already, or the system has no glass (I3): nothing to choose.
        case nothing
    }

    /// I2's rule. An install is fresh only when its defaults domain holds no key at all: every earlier version wrote some before the
    /// person could quit it (`permissionIntroHandled`, `sidebarWidth`, `settings.*`, Sparkle's `SU…` keys, the window's frame), and
    /// nothing is written this launch before the rule runs. A domain left behind by a deleted copy counts as an upgrade, so a person
    /// who has used TinySift before is never asked again. The widget board has no welcome page (spec 2026-12-13-widget-board, D33,
    /// D65): with `hasWelcomePage` false a fresh install gets Default stored as an upgrade does, and the look stays in Settings.
    static func launch(storedKeys: Set<String>, systemHasGlass: Bool, hasWelcomePage: Bool = true) -> Launch {
        if storedKeys.contains(AppSettings.Key.look) || !systemHasGlass { return .nothing }
        return storedKeys.isEmpty && hasWelcomePage ? .welcome : .storeDefault
    }

    /// Applies the rule to the app's own defaults; true when the welcome page shows. `domain` is the defaults domain the store reads
    /// (the bundle identifier for `.standard`, the suite name for a suite).
    @MainActor static func atLaunch(defaults: UserDefaults, domain: String?, systemHasGlass: Bool, hasWelcomePage: Bool = true) -> Bool {
        let keys = Set(domain.flatMap { defaults.persistentDomain(forName: $0) }.map { Array($0.keys) } ?? [])
        switch launch(storedKeys: keys, systemHasGlass: systemHasGlass, hasWelcomePage: hasWelcomePage) {
        case .welcome: return true
        case .storeDefault: AppSettings(defaults: defaults).look = .standard
        case .nothing: break
        }
        return false
    }

    /// The person's desktop picture is read only where reading it cannot raise a privacy prompt: the system's and the Mac's own
    /// pictures, or the Pictures folder outside a Photos library. Desktop, Documents, Downloads, iCloud Drive, other apps' containers
    /// and other volumes would ask, so their pictures fall back to the backdrop drawn from tokens.
    static func quietlyReadable(_ path: String, home: String) -> Bool {
        let standard = (path as NSString).standardizingPath
        if standard.hasPrefix("/Volumes/") || standard.contains(".photoslibrary") { return false }
        let homePrefix = (home as NSString).standardizingPath + "/"
        guard standard.hasPrefix(homePrefix) else { return standard.hasPrefix("/") }
        return standard.hasPrefix(homePrefix + "Pictures/")
    }
}

/// The welcome page's state: Default preselected (I1), a click or a key moves the pick, Continue stores it (LG-U11), Esc or closing
/// the window stores Default (I1). Once a look is stored, from here or from Settings while the page is up, the page goes away and
/// never writes: a look picked in Settings is never overwritten.
@MainActor @Observable
final class FirstRunLookState {
    private var shown: Bool
    /// Shown again from Settings over a stored look; ends on Continue, Esc or a close.
    private var replaying = false
    var pick = AppLook.standard
    @ObservationIgnored private let settings: AppSettings

    init(settings: AppSettings, showing: Bool) {
        self.settings = settings
        shown = showing
    }

    /// Observes the store too, so a look stored in Settings takes the first-run page away at once. A replay stays until it ends.
    var isShowing: Bool { replaying || (shown && !settings.lookIsStored) }

    /// The page again, from Settings: it starts on the look in use, so Continue without a click changes nothing.
    func replay() {
        pick = settings.look
        replaying = true
    }

    /// The other look: there are two, so Left and Right each move to it, and Tab from the first.
    func movePick() {
        pick = pick == .standard ? .liquidGlass : .standard
    }

    /// Continue: the picked look, then the app.
    func finish() { store(pick) }

    /// Esc or a closed window: Default on the first run (I1); a replay keeps the look in use.
    func dismiss() {
        if replaying { replaying = false } else { store(.standard) }
    }

    private func store(_ look: AppLook) {
        guard isShowing else { return }
        settings.look = look
        shown = false
        replaying = false
    }
}
