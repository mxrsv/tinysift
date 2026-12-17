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

/// Settings › Agents' `Ask Anthropic for Claude Code limits` (Settings spec S11, master D128): whether `ClaudeUsageClient` sends Claude
/// Code's sign-in token to Anthropic. It ships with the board: the row shows while `WidgetBoardSwitch` is on, and the board's and the
/// popover's Claude limit tile show only then, since that tile waits for a switch the user can see (master D48).
enum ClaudeServerAsk {
    static let title = "Ask Anthropic for Claude Code limits"
    /// The minutes follow `ClaudeUsageClient.interval` (`ClaudeUsageTests`).
    static let note = "Sends your Claude Code sign-in token to api.anthropic.com, at most every 3 minutes, for the figures /usage shows. "
        + "Off: limits come only from the status-line step above."

    static var isShown: Bool { WidgetBoardSwitch.isOn }
}
