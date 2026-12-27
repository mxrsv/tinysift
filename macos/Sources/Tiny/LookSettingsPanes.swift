import Foundation

// Settings' sections by keyboard: ↑ ↓ move between them in the list (`LookSettingsSideList.swift`). A logic file: the list calls it and
// the checks read it.
//
// Public API
//   SettingsSection.neighbour(of:in:forward:)   the section one step ahead (or behind) in the listed order; nil at either end, where the
//                                               key does nothing (the list does not wrap, as a segmented control does not)

extension SettingsSection {
    /// The section next to `current` in `listed`, forward (↓) or back (↑). Every listed section can be picked, so none is skipped; a
    /// `current` that is not listed (a section the build does not list) takes the first, as `LookKeyboard.step` does.
    static func neighbour(of current: SettingsSection?, in listed: [SettingsSection], forward: Bool) -> SettingsSection? {
        LookKeyboard.step(from: current, in: listed.map { (id: $0, enabled: true) }, forward: forward)
    }
}
