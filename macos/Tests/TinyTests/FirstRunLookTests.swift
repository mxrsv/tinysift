import Foundation

/// The first launch's look (I2, I3; widget board D33, D65) over throwaway defaults suites: with no welcome page, a launch with no
/// stored look on a system with glass stores Default; a stored look or a system without glass stores nothing.
@MainActor enum FirstRunLookTests {
    static func run() throws {
        try aLaunchWithoutALookStoresDefault()
        try aStoredLookIsKept()
        try belowMacOS26NothingIsStored()
        print("PASS: 3 first-run look checks (no look stores Default, a stored look is kept, below macOS 26 nothing)")
    }

    /// A suite of its own, its domain name, and a cleanup that removes it again.
    private static func suite() -> (UserDefaults, String, () -> Void) {
        let name = "tinysift-first-run-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, name, { defaults.removePersistentDomain(forName: name) })
    }

    private static func aLaunchWithoutALookStoresDefault() throws {
        let (defaults, name, cleanup) = suite()
        defer { cleanup() }
        try check(FirstRunLook.launch(storedKeys: [], systemHasGlass: true) == .storeDefault, "a fresh install gets Default")
        try check(FirstRunLook.launch(storedKeys: ["sidebarWidth"], systemHasGlass: true) == .storeDefault, "so does an upgrade")
        FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: true)
        try check(defaults.string(forKey: AppSettings.Key.look) == AppLook.standard.rawValue, "Default is stored")
    }

    private static func aStoredLookIsKept() throws {
        let (defaults, name, cleanup) = suite()
        defer { cleanup() }
        defaults.set(AppLook.liquidGlass.rawValue, forKey: AppSettings.Key.look)
        try check(FirstRunLook.launch(storedKeys: [AppSettings.Key.look], systemHasGlass: true) == .nothing, "a stored look asks nothing")
        FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: true)
        try check(defaults.string(forKey: AppSettings.Key.look) == AppLook.liquidGlass.rawValue, "and is never overwritten")
    }

    private static func belowMacOS26NothingIsStored() throws {
        let (defaults, name, cleanup) = suite()
        defer { cleanup() }
        try check(FirstRunLook.launch(storedKeys: [], systemHasGlass: false) == .nothing, "no glass, nothing to choose (I3)")
        FirstRunLook.atLaunch(defaults: defaults, domain: name, systemHasGlass: false)
        try check(defaults.object(forKey: AppSettings.Key.look) == nil, "and nothing is stored")
    }
}
