import Foundation

/// The Develop menu's switches (`DevFlags`): off in a release whatever is stored, on by default in a development or canary build,
/// a live switch follows the menu at once and is stored, and the board waits for a relaunch.
@MainActor enum DevFlagsTests {
    static func run() throws {
        try aReleaseIgnoresTheStoredChoice()
        try aDevelopmentBuildStartsOn()
        try aLiveSwitchFollowsTheMenuAndIsStored()
        try theBoardWaitsForARelaunch()
        try scenesKeepTheBuildsValues()
        print("PASS: 5 develop menu checks (off in a release, on by default, Docker live and stored, board at relaunch, scenes unmoved)")
    }

    private static func freshDefaults() -> UserDefaults {
        let name = "tinysift-devflags-tests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// The checks compile without TINY_SNAPSHOTS or TINY_UNRELEASED, as `--distribution` does.
    private static func aReleaseIgnoresTheStoredChoice() throws {
        try check(!DevFlags.built, "this binary is the release path")
        let defaults = freshDefaults()
        defaults.set(true, forKey: DevFlag.dockerPage.rawValue)
        defaults.set(true, forKey: DevFlag.widgetBoard.rawValue)
        let flags = DevFlags(built: false, defaults: defaults)
        for flag in DevFlag.allCases { try check(!flags.isOn(flag), "a release keeps \(flag.menuTitle) off") }
        try check(!DevFlags.shared.isOn(.dockerPage) && !DevFlags.shared.isOn(.widgetBoard), "the shared switches are off in a release")
    }

    private static func aDevelopmentBuildStartsOn() throws {
        let flags = DevFlags(built: true, defaults: freshDefaults())
        for flag in DevFlag.allCases {
            try check(flags.isOn(flag) && flags.chosen(flag), "\(flag.menuTitle) is on until the menu turns it off")
        }
        try check(!flags.waitsForRelaunch, "nothing waits for a relaunch at launch")
    }

    private static func aLiveSwitchFollowsTheMenuAndIsStored() throws {
        let defaults = freshDefaults()
        let flags = DevFlags(built: true, defaults: defaults)
        flags.set(.dockerPage, false)
        try check(!flags.isOn(.dockerPage), "the Docker page goes at once")
        try check(!flags.waitsForRelaunch, "a live switch needs no relaunch")
        try check(defaults.object(forKey: DevFlag.dockerPage.rawValue) as? Bool == false, "the choice is stored")
        try check(!DevFlags(built: true, defaults: defaults).isOn(.dockerPage), "the next launch keeps it off")
        flags.set(.dockerPage, true)
        try check(flags.isOn(.dockerPage), "and it comes back at once")
    }

    private static func theBoardWaitsForARelaunch() throws {
        let defaults = freshDefaults()
        let flags = DevFlags(built: true, defaults: defaults)
        flags.set(.widgetBoard, false)
        try check(flags.isOn(.widgetBoard), "the window keeps the board until a relaunch")
        try check(!flags.chosen(.widgetBoard), "the menu shows the choice")
        try check(flags.waitsForRelaunch, "the menu offers the relaunch")
        try check(!DevFlags(built: true, defaults: defaults).isOn(.widgetBoard), "the next launch keeps the sidebar window")
        flags.set(.widgetBoard, true)
        try check(!flags.waitsForRelaunch, "turning it back needs no relaunch")
    }

    /// Scenes, the stage tour and checks read no stored choice: what the maintainer picked in the menu never moves a render.
    private static func scenesKeepTheBuildsValues() throws {
        let flags = DevFlags(built: true, defaults: nil)
        for flag in DevFlag.allCases { try check(flags.isOn(flag), "\(flag.menuTitle) is the build's value") }
        flags.set(.dockerPage, false)
        try check(!flags.isOn(.dockerPage), "an unstored switch still turns")
    }
}
