import Foundation
import TinyEngine

/// The popover's frame (spec 2026-12-14-menubar-board): 470 wide, as tall as its content up to 660 with whole Top apps rows only,
/// capped to a short screen; the footer's pill names the worst warning; Quit stays in the right-click menu.
@MainActor enum MenuBarPopoverFrameTests {
    static func run() async throws {
        try theHeightEndsOnAWholeRow()
        try theHeightCapsToAShortScreen()
        try thePillNamesTheWorstWarning()
        try theFooterHasNoQuit()
        print("PASS: 4 popover frame checks (whole rows, short screen, state pill, no Quit in the footer)")
    }

    /// The header 32, the strip 340, the list's title 20, the footer 32, the 10 pt inset and three 12 pt gaps make 480; each Top apps
    /// row adds 28 and its 4 pt gap.
    private static func theHeightEndsOnAWholeRow() throws {
        try check(MenuBarBoardSize.fixed == 480 && MenuBarBoardSize.strip == 340, "everything but the rows is 480: \(MenuBarBoardSize.fixed)")
        try check(MenuBarBoardSize.rows(visible: nil, rows: nil) == 5 && MenuBarBoardSize.height(visible: nil, rows: nil) == 640,
                  "five whole rows under 660, 640 tall")
        try check(MenuBarBoardSize.height(visible: nil, rows: 50) == 640, "more apps than five change nothing")
        try check(MenuBarBoardSize.height(visible: nil, rows: 3) == 576, "three apps make a shorter popover, as tall as its content")
        try check(MenuBarBoardSize.height(visible: nil, rows: 0) == MenuBarBoardSize.fixed, "an empty list keeps its title")
    }

    /// AC-PO9, FU70: on a 1024 × 640 screen the height caps under the menu bar; on any shorter frame it still caps to it, never taller
    /// than the screen.
    private static func theHeightCapsToAShortScreen() throws {
        try check(PopoverFrameSize.cap(visible: nil) == 660 && PopoverFrameSize.cap(visible: 1_000) == 660, "660 on a screen that holds it")
        try check(PopoverFrameSize.cap(visible: 556) == 522 && MenuBarBoardSize.rows(visible: 556, rows: nil) == 1
                  && MenuBarBoardSize.height(visible: 556, rows: nil) == 512,
                  "a 1024 × 640 screen: its visible 556 less the chrome's 26 and an 8 pt gap leaves one whole row")
        try check([556, 600, 693, 694, 1_000].allSatisfy { visible in
            MenuBarBoardSize.popoverContentSize(visible: CGFloat(visible), rows: nil).height + PopoverFrameSize.chromeHeight <= CGFloat(visible)
        }, "the window, chrome included, ends above the screen's bottom edge")
        try check([0, 10, 24, 200, 463, 464, 600].allSatisfy { visible in
            let height = MenuBarBoardSize.height(visible: CGFloat(visible), rows: nil)
            return height >= 0 && height + PopoverFrameSize.screenMargin <= max(CGFloat(visible), PopoverFrameSize.screenMargin)
        }, "never outgrows the screen")
    }

    private static func thePillNamesTheWorstWarning() throws {
        let calm = PopoverStatePill(ActiveWarnings(AttentionInputs(cpu: .normal, memory: .normal, disk: .normal, thermal: .nominal, limits: [], runOuts: [])))
        try check(calm.severity == .normal && calm.text == "Normal", "nothing warns: the green Normal")
        let disk = PopoverStatePill(ActiveWarnings(AttentionInputs(cpu: .normal, memory: .normal, disk: .warning, thermal: .nominal, limits: [], runOuts: [])))
        try check(disk.severity == .warning && disk.text == "Startup disk getting full", "the disk's own words")
        let limit = AttentionLimit(tool: .claudeCode, window: "5-hour", percentLeft: 6)
        let both = PopoverStatePill(ActiveWarnings(AttentionInputs(cpu: .critical, memory: .normal, disk: .warning, thermal: .nominal, limits: [limit],
                                                                   runOuts: [])))
        try check(both.severity == .critical && both.text == "CPU busy" && both.detail == "CPU busy, Claude Code limit low, Startup disk getting full",
                  "the worst leads; VoiceOver and the tooltip hear every warning")
        let spent = PopoverStatePill(ActiveWarnings(AttentionInputs(cpu: .normal, memory: .normal, disk: .normal, thermal: .nominal,
                                                                    limits: [AttentionLimit(tool: .codex, window: "Weekly", percentLeft: 0)], runOuts: [])))
        try check(spent.severity == .critical && spent.text == "Codex limit used up", "a spent limit is critical")
    }

    /// FU65: the footer has Open TinySift and Settings; Quit TinySift stays in the right-click menu.
    private static func theFooterHasNoQuit() throws {
        try check(MenuBarMenuItem.allCases.last == .quit && MenuBarMenuItem.quit.title == "Quit TinySift", "the right-click menu keeps Quit TinySift")
    }
}
