import Foundation
import Observation

/// The first-run look picker (A2: LG-U10, LG-U11, I1 to I3) over throwaway defaults
/// suites: a fresh install sees the welcome page; an upgrade, a stored look or a system without glass does not, and an upgrade gets
/// Default stored; Continue, Esc and a close store the look once; a look stored in Settings while the page is up takes the page away
/// and is never overwritten; Settings' `Show` brings the page back over a stored look; the desktop picture is read only where no
/// privacy prompt can rise.
@MainActor enum FirstRunLookTests {
    static func run() throws {
        try aFreshInstallOnMacOS26SeesTheWelcomePage()
        try anyEarlierKeyIsAnUpgradeThatGetsDefaultStored()
        try aStoredLookNeverShowsThePageAgain()
        try belowMacOS26NothingShowsAndNothingIsStored()
        try continueEscAndCloseStoreTheLookOnce()
        try aLookStoredInSettingsTakesThePageAwayAndIsKept()
        try showFromSettingsBringsThePageBackOverAStoredLook()
        try theDesktopPictureIsReadOnlyWhereNoPromptCanRise()
        try theBoardStoresDefaultInsteadOfShowingThePage()
        print("PASS: 9 first-run look checks (fresh install shows, an earlier key is an upgrade that stores Default, a stored look never shows, below macOS 26 nothing, Continue/Esc/close store once, a look stored in Settings takes the page away and is never overwritten, Show from Settings brings it back and Esc keeps the look, quiet desktop picture paths, the board shows no page and stores Default)")
    }

    /// A suite of its own, its domain name, and a cleanup that removes it again.
    private static func suite() -> (UserDefaults, String, () -> Void) {
        let name = "tinysift-first-run-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, name, { defaults.removePersistentDomain(forName: name) })
    }

    private static func aFreshInstallOnMacOS26SeesTheWelcomePage() throws {
        let (defaults, name, cleanup) = suite()
        defer { cleanup() }
        try check(FirstRunLook.launch(storedKeys: [], systemHasGlass: true) == .welcome, "no key at all is a fresh install")
        try check(FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: true), "an empty suite shows the page")
        try check(defaults.object(forKey: AppSettings.Key.look) == nil, "showing the page stores nothing until a look is chosen")
    }

    /// Widget board D33, D65: the board has no welcome page, so a fresh install gets Default stored as an upgrade does.
    private static func theBoardStoresDefaultInsteadOfShowingThePage() throws {
        let (defaults, name, cleanup) = suite()
        defer { cleanup() }
        try check(FirstRunLook.launch(storedKeys: [], systemHasGlass: true, hasWelcomePage: false) == .storeDefault,
                  "a fresh install on the board is not welcomed")
        try check(!FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: true, hasWelcomePage: false),
                  "the board's first launch shows no page")
        try check(defaults.string(forKey: AppSettings.Key.look) == AppLook.standard.rawValue, "and gets Default stored")
        try check(FirstRunLook.launch(storedKeys: [], systemHasGlass: false, hasWelcomePage: false) == .nothing,
                  "below macOS 26 the board stores nothing either (I3)")
    }

    private static func anyEarlierKeyIsAnUpgradeThatGetsDefaultStored() throws {
        for key in [AppState.sidebarWidthKey, PermissionsState.introKey, AppSettings.Key.refreshInterval, "SUHasLaunchedBefore"] {
            let (defaults, name, cleanup) = suite()
            defer { cleanup() }
            defaults.set(1, forKey: key)
            try check(FirstRunLook.launch(storedKeys: [key], systemHasGlass: true) == .storeDefault, "\(key) is an earlier version's key")
            try check(!FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: true), "an upgrade with \(key) shows no page")
            try check(defaults.string(forKey: AppSettings.Key.look) == AppLook.standard.rawValue, "an upgrade with \(key) gets Default stored")
            try check(!FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: true), "the next launch asks nothing either")
        }
    }

    private static func aStoredLookNeverShowsThePageAgain() throws {
        let (defaults, name, cleanup) = suite()
        defer { cleanup() }
        AppSettings(defaults: defaults).look = .liquidGlass
        try check(FirstRunLook.launch(storedKeys: [AppSettings.Key.look], systemHasGlass: true) == .nothing, "a stored look is the end of it")
        try check(!FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: true), "a stored look shows no page")
        try check(AppSettings(defaults: defaults).look == .liquidGlass, "and the stored look is left as it is")
    }

    private static func belowMacOS26NothingShowsAndNothingIsStored() throws {
        let (fresh, freshName, cleanFresh) = suite()
        defer { cleanFresh() }
        try check(FirstRunLook.launch(storedKeys: [], systemHasGlass: false) == .nothing, "no glass, nothing to choose (I3)")
        try check(!FirstRunLook.atLaunch(defaults: fresh, domain: freshName, systemHasGlass: false), "a fresh install below macOS 26 shows no page")
        try check(fresh.object(forKey: AppSettings.Key.look) == nil, "and stores no look")
        let (upgraded, upgradedName, cleanUpgraded) = suite()
        defer { cleanUpgraded() }
        upgraded.set(true, forKey: PermissionsState.introKey)
        try check(!FirstRunLook.atLaunch(defaults: upgraded, domain: upgradedName, systemHasGlass: false), "an upgrade below macOS 26 shows no page")
        try check(upgraded.object(forKey: AppSettings.Key.look) == nil, "and stores no look, so updating macOS later stores Default then")
    }

    private static func continueEscAndCloseStoreTheLookOnce() throws {
        let (defaults, _, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        let picked = FirstRunLookState(settings: settings, showing: true)
        try check(picked.pick == .standard, "Default is picked at first (I1)")
        picked.movePick()
        try check(picked.pick == .liquidGlass, "a key moves the pick to the other look")
        picked.movePick()
        picked.movePick()
        picked.finish()
        try check(!picked.isShowing && settings.look == .liquidGlass, "Continue stores the pick and shows the app (LG-U11)")
        picked.dismiss()
        try check(settings.look == .liquidGlass, "a close after Continue changes nothing")
        let (escapedDefaults, _, cleanEscaped) = suite()
        defer { cleanEscaped() }
        let escapedSettings = AppSettings(defaults: escapedDefaults)
        let escaped = FirstRunLookState(settings: escapedSettings, showing: true)
        escaped.pick = .liquidGlass
        escaped.dismiss()
        try check(!escaped.isShowing && escapedSettings.look == .standard, "Esc or a close stores Default, whatever was picked (I1)")
        let hidden = FirstRunLookState(settings: settings, showing: false)
        hidden.finish()
        try check(settings.look == .liquidGlass, "a page that is not showing stores nothing")
    }

    /// A fresh install with the page up, then Settings stores Liquid Glass through the app's one store: the page goes away at once
    /// (its gate observes the store) and nothing on it can write over the stored look.
    private static func aLookStoredInSettingsTakesThePageAwayAndIsKept() throws {
        let (defaults, name, cleanup) = suite()
        defer { cleanup() }
        try check(FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: true), "a fresh install shows the page")
        let settings = AppSettings(defaults: defaults)
        let page = FirstRunLookState(settings: settings, showing: true)
        try check(page.isShowing && !settings.lookIsStored, "the page is up and no look is stored")
        let redraws = RedrawFlag()
        withObservationTracking { _ = page.isShowing } onChange: { redraws.set() }
        settings.look = .liquidGlass
        try check(redraws.isSet, "a look stored in Settings redraws the gate")
        try check(!page.isShowing, "and the page is gone")
        page.pick = .standard
        page.dismiss()
        try check(settings.look == .liquidGlass, "Esc or a close after it keeps Settings' look")
        page.finish()
        try check(settings.look == .liquidGlass, "Continue after it keeps Settings' look")
        let late = FirstRunLookState(settings: settings, showing: true)
        try check(!late.isShowing, "a page asked to show over a stored look never shows")
        late.finish()
        late.dismiss()
        try check(settings.look == .liquidGlass && defaults.string(forKey: AppSettings.Key.look) == AppLook.liquidGlass.rawValue,
                  "and stores nothing")
    }

    /// Settings' `Show` over a stored Liquid Glass: the page shows on the look in use; Esc or a close ends it and keeps that look,
    /// never Default; a second `Show` then Continue stores the new pick and takes the page away.
    private static func showFromSettingsBringsThePageBackOverAStoredLook() throws {
        let (defaults, _, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.look = .liquidGlass
        let page = FirstRunLookState(settings: settings, showing: false)
        try check(!page.isShowing, "an upgrade's window shows the app")
        let redraws = RedrawFlag()
        withObservationTracking { _ = page.isShowing } onChange: { redraws.set() }
        page.replay()
        try check(redraws.isSet && page.isShowing, "Show redraws the gate with the page")
        try check(page.pick == .liquidGlass, "the page starts on the look in use")
        page.movePick()
        page.dismiss()
        try check(!page.isShowing && settings.look == .liquidGlass, "Esc or a close ends it and keeps the look in use, not Default")
        page.replay()
        try check(page.isShowing && page.pick == .liquidGlass, "Show again starts on the look in use, not the last pick")
        page.movePick()
        page.finish()
        try check(!page.isShowing && settings.look == .standard, "Continue stores the pick and shows the app")
        page.dismiss()
        try check(settings.look == .standard, "a close after Continue changes nothing")
    }

    private static func theDesktopPictureIsReadOnlyWhereNoPromptCanRise() throws {
        let home = "/Users/someone"
        let quiet = ["/System/Library/CoreServices/DefaultDesktop.heic", "/Library/Desktop Pictures/Sky.jpg", "/Users/someone/Pictures/Lake.jpg"]
        let asking = ["/Users/someone/Desktop/Lake.jpg", "/Users/someone/Downloads/a.png", "/Users/someone/Documents/b.heic",
                      "/Users/someone/Library/Mobile Documents/c.jpg", "/Users/someone/Library/Containers/x/d.jpg",
                      "/Users/someone/Pictures/Photos Library.photoslibrary/originals/e.heic", "/Volumes/Backup/f.jpg",
                      "/Users/someone/Pictures/../Desktop/g.jpg", "relative.jpg"]
        for path in quiet { try check(FirstRunLook.quietlyReadable(path, home: home), "\(path) is read") }
        for path in asking { try check(!FirstRunLook.quietlyReadable(path, home: home), "\(path) falls back to the drawn backdrop") }
    }
}

/// Set from an observation's change callback, which may run off the main actor.
private final class RedrawFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
