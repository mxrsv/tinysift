import Foundation

/// The search's grid inside the popover (`PopoverMetrics`, `PopoverSearchBar`): 12 between blocks and inside a card, the 32 pt search
/// field and rows, 20 pt logos, 4 pt bars, the figure columns. The rest of the popover is `MenuBarBoardSize`.
enum PopoverLayout {
    static let gap = Theme.Space.s3
    /// Inside a card.
    static let cardPad = Theme.Space.s3
    /// The search field.
    static let search: CGFloat = 32
    /// A compact warning pill's height (`PopoverWarningPill`, Overview's Storage tile).
    static let labelLine: CGFloat = 20
    static let row: CGFloat = 32
    static let logo: CGFloat = 20
    /// A row's thin bar.
    static let stripBar: CGFloat = 4
    static let memoryColumn: CGFloat = 64
    static let columnGap = Theme.Space.s2
    /// A list's inset inside its card.
    static let tableSide = Theme.Space.s1
}

/// The popover's height cap: 660 (owner, 2026-12-05), or on a screen whose visible frame is shorter, that frame less the room the
/// popover's arrow and edge need. `MenuBarBoardSize` fits the Top apps list's whole rows under it.
enum PopoverFrameSize {
    static let maxHeight: CGFloat = 660
    /// What AppKit draws around the content, the arrow under the menu bar and the border: 26 pt tall. Measured 2026-11-30, when a
    /// 480 × 660 content counted it twice and made a 532 × 712 window.
    static let chromeHeight: CGFloat = 26
    /// The gap the popover's window keeps above the screen's bottom edge (the Dock).
    static let bottomGap: CGFloat = 8
    /// The visible height the content gives up, so the whole window, chrome included, ends `bottomGap` above the edge.
    static let screenMargin: CGFloat = chromeHeight + bottomGap

    /// The tallest the popover may be on a screen whose visible frame (menu bar and Dock excluded) is `visible` tall.
    static func cap(visible: CGFloat?) -> CGFloat {
        guard let visible else { return maxHeight }
        return max(0, min(maxHeight, visible - screenMargin))
    }
}

/// The footer's state: the most severe active warning in its words and tone, or `Normal` in green (menu bar spec M13, M21, M22). Never
/// a button: the tiles above are what the user acts on.
struct PopoverStatePill: Equatable, Sendable {
    /// `.normal` draws the green check.
    let severity: Severity
    let text: String
    /// Every active warning, for VoiceOver and the tooltip.
    let detail: String

    init(_ warnings: ActiveWarnings) {
        guard let worst = warnings.worst, let lead = warnings.all.first(where: { $0.severity == worst }) else {
            severity = .normal
            text = "Normal"
            detail = "Nothing needs attention"
            return
        }
        severity = worst
        text = Self.words(lead)
        detail = warnings.all.map(Self.words).joined(separator: ", ")
    }

    static func words(_ warning: ActiveWarning) -> String {
        switch warning.condition {
        case .disk: "Startup disk getting full"
        case .cpu: "CPU busy"
        case .thermal: "Mac running hot"
        case .memory: "Memory pressure high"
        case .lowLimit(let tool, _): warning.severity == .critical ? "\(tool.displayName) limit used up" : "\(tool.displayName) limit low"
        case .runOut(let tool, _): "\(tool.displayName) limit running out"
        }
    }
}
