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
/// Code's sign-in token to Anthropic. The row is in every build (master D141); Claude's limit tile on the board and in the popover
/// stays behind `WidgetBoardSwitch`.
enum ClaudeServerAsk {
    static let title = "Ask Anthropic for Claude Code limits"
    /// The minutes follow `ClaudeUsageClient.interval` (`ClaudeUsageTests`).
    static let note = "Sends your Claude Code sign-in token to api.anthropic.com, at most every 3 minutes, for the figures /usage shows. "
        + "Off: limits come only from the status-line step above."
}
