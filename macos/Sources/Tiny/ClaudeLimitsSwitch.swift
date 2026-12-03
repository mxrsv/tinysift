import Foundation

/// The `Claude Code limits` switch (AT2): it shows what is installed, never what was last asked, and it cannot be changed where Claude
/// Code is not set up. It stays usable while the Claude Code tool is switched off, so the step can still be removed.
struct ClaudeLimitsSwitch: Equatable {
    static let note = "Adds a step to Claude Code’s status line. Turning this off restores yours."

    let isOn: Bool
    let isDisabled: Bool

    init(setup: ClaudeLimitsSetup.State) {
        isOn = setup == .installed
        isDisabled = setup == .absent
    }
}
