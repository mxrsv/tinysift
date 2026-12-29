import Foundation

/// Settings › Clean's `Smart Clean groups` and `Folders to leave alone` (Settings spec S8, S25, S26): on in development and canary builds only
/// until the maintainer turns them on for release; there the Develop menu turns them off and on again at once (`DevFlags`). Off, what is
/// stored is neither shown nor applied. Checks set `override`.
enum CleanChoicesSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.cleanChoices) }
}
