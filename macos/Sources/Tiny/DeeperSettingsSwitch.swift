import Foundation

/// The options of the Settings spec's S3 to S8: pausing alerts, quiet hours, how long and how early an alert waits, more scan schedules, the
/// process list's order, GB or GiB, search in Settings, folders to search for projects, export and import. On in development and canary builds only until the maintainer turns them on for release; there the
/// Develop menu turns them off and on again at once (`DevFlags`). Off, what is stored is neither shown nor applied. Checks set `override`.
enum DeeperSettingsSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.deeperSettings) }
}
