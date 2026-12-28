import Foundation

// The first launch's look (LG-U10, I2, I3). The board has no welcome page (spec 2026-12-13-widget-board, D33, D65), so nothing is
// asked: a launch with no stored look on macOS 26 stores Default, and the look stays in Settings. Pure, so the native checks test it
// over throwaway defaults suites.
//
// Public API
//   FirstRunLook.launch(storedKeys:systemHasGlass:)       what this launch does: store Default, or nothing
//   FirstRunLook.atLaunch(defaults:domain:systemHasGlass:) reads the app's stored keys and stores Default when no look is stored;
//                                                          call once, before the app writes any key

enum FirstRunLook {
    enum Launch: Equatable {
        /// No look is stored on a system with glass: Default is stored, so this rule is never asked again (I2).
        case storeDefault
        /// A look is stored already, or the system has no glass (I3): nothing to choose.
        case nothing
    }

    static func launch(storedKeys: Set<String>, systemHasGlass: Bool) -> Launch {
        storedKeys.contains(AppSettings.Key.look) || !systemHasGlass ? .nothing : .storeDefault
    }

    /// Applies the rule to the app's own defaults. `domain` is the defaults domain the store reads (the bundle identifier for
    /// `.standard`, the suite name for a suite).
    @MainActor static func atLaunch(defaults: UserDefaults, domain: String?, systemHasGlass: Bool) {
        let keys = Set(domain.flatMap { defaults.persistentDomain(forName: $0) }.map { Array($0.keys) } ?? [])
        // The key itself, not `AppSettings.look`, whose setter records a person's pick (D336).
        guard launch(storedKeys: keys, systemHasGlass: systemHasGlass) == .storeDefault else { return }
        defaults.set(AppLook.standard.rawValue, forKey: AppSettings.Key.look)
    }
}
