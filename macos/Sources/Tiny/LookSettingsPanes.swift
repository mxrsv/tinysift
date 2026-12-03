import Foundation

// Settings as a toolbar of panes: the keyboard rule (LV-N1;
// Settings, owner item 42: ← → move between panes on the pane bar, where today ↑ ↓ move down the sidebar). Look v2 mock
// page `settings` (`.panes`, `PANES`). A logic file:
// `LookSettingsPaneBar.swift` draws the bar and calls this; the checks read it.
//
// Public API
//   SettingsSection.neighbour(of:in:forward:)   the pane one step ahead (or behind) in the listed order; nil at either end, where the
//                                               key does nothing (the bar does not wrap, as a segmented control does not)

extension SettingsSection {
    /// The pane next to `current` in `listed`, forward (→) or back (←). Every listed pane can be picked, so none is skipped; a
    /// `current` that is not listed (a pane the build does not list) takes the first, as `LookKeyboard.step` does.
    static func neighbour(of current: SettingsSection?, in listed: [SettingsSection], forward: Bool) -> SettingsSection? {
        LookKeyboard.step(from: current, in: listed.map { (id: $0, enabled: true) }, forward: forward)
    }
}
