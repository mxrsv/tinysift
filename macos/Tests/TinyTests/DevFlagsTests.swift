import Foundation

/// The Develop menu's switches (`DevFlags`): off in a release whatever is stored, on by default in a development or canary build,
/// and a switch follows the menu at once and is stored.
@MainActor enum DevFlagsTests {
    static func run() throws {
        try aReleaseIgnoresTheStoredChoice()
        try aDevelopmentBuildStartsOn()
        try aLiveSwitchFollowsTheMenuAndIsStored()
        try scenesKeepTheBuildsValues()
        print("PASS: 4 develop menu checks (off in a release, on by default, Docker live and stored, scenes unmoved)")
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
        let flags = DevFlags(built: false, defaults: defaults)
        for flag in DevFlag.allCases { try check(!flags.isOn(flag), "a release keeps \(flag.menuTitle) off") }
        try check(!DevFlags.shared.isOn(.dockerPage), "the shared switches are off in a release")
    }

    private static func aDevelopmentBuildStartsOn() throws {
        let flags = DevFlags(built: true, defaults: freshDefaults())
        for flag in DevFlag.allCases {
            try check(flags.isOn(flag) && flags.chosen(flag), "\(flag.menuTitle) is on until the menu turns it off")
        }
    }

    private static func aLiveSwitchFollowsTheMenuAndIsStored() throws {
        let defaults = freshDefaults()
        let flags = DevFlags(built: true, defaults: defaults)
        flags.set(.dockerPage, false)
        try check(!flags.isOn(.dockerPage), "the Docker page goes at once")
        try check(defaults.object(forKey: DevFlag.dockerPage.rawValue) as? Bool == false, "the choice is stored")
        try check(!DevFlags(built: true, defaults: defaults).isOn(.dockerPage), "the next launch keeps it off")
        flags.set(.dockerPage, true)
        try check(flags.isOn(.dockerPage), "and it comes back at once")
    }

    /// Scenes and checks read no stored choice: what the maintainer picked in the menu never moves a render.
    private static func scenesKeepTheBuildsValues() throws {
        let flags = DevFlags(built: true, defaults: nil)
        for flag in DevFlag.allCases { try check(flags.isOn(flag), "\(flag.menuTitle) is the build's value") }
        flags.set(.dockerPage, false)
        try check(!flags.isOn(.dockerPage), "an unstored switch still turns")
    }
}
