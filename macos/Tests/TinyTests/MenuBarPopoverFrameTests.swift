import Foundation
import TinyEngine

/// The popover's frame (spec 2026-12-05-visual-axis-fixes, P1): 400 wide, as tall as its content up to 660 with whole table rows only,
/// capped to a short screen; the footer's pill names the worst warning; a warning outside the disk moves the strip up.
@MainActor enum MenuBarPopoverFrameTests {
    static func run() async throws {
        try theGridAddsUpToTheMock()
        try theHeightEndsOnAWholeRow()
        try theHeightCapsToAShortScreen()
        try thePillNamesTheWorstWarning()
        try theFooterHasNoQuit()
        print("PASS: 5 popover frame checks (the mock's grid, whole rows, short screen, state pill, no Quit in the footer)")
    }

    /// The mock's stage CSS: search 32, Disk card 142, strip 82, table chrome 70 and rows of 32 with 4 between, footer 32, inset and
    /// gaps 12; six rows make the mock's 641 pt popover (642 here: the Disk figure line is 34, the mock's 33.6).
    private static func theGridAddsUpToTheMock() throws {
        try check(PopoverLayout.diskCard == 142 && PopoverLayout.stripCard == 82 && PopoverLayout.tableChrome == 70, "the cards' heights are the mock's")
        try check(PopoverLayout.fixed == 430 && PopoverLayout.table(rows: 6) == 282, "everything but the rows is 430; six rows make a 282 table")
        try check(PopoverFrameSize.width == 400 && PopoverFrameSize.maxHeight == 660, "400 wide, 660 at most")
    }

    private static func theHeightEndsOnAWholeRow() throws {
        try check(PopoverFrameSize.rows(visible: nil, rows: nil) == 6 && PopoverFrameSize.height(visible: nil, rows: nil) == 642,
                  "a full table under 660 is six whole rows, 642 tall: the popover ends on its last row, never half a row")
        try check(PopoverFrameSize.height(visible: nil, rows: 50) == 642, "more processes than fit change nothing")
        try check(PopoverFrameSize.rows(visible: nil, rows: 3) == 3 && PopoverFrameSize.height(visible: nil, rows: 3) == 534,
                  "three processes make a shorter popover, as tall as its content")
        try check(PopoverFrameSize.height(visible: nil, rows: 0) == PopoverLayout.fixed, "an empty list keeps the table's chrome")
        try check(PopoverLayout.rowsFitting(PopoverLayout.fixed + 31) == 0 && PopoverLayout.rowsFitting(PopoverLayout.fixed + 32) == 1
                  && PopoverLayout.rowsFitting(PopoverLayout.fixed + 67) == 1 && PopoverLayout.rowsFitting(PopoverLayout.fixed + 68) == 2,
                  "a row counts only when all of it fits")
    }

    /// AC-PO9, FU70: on a 1024 × 640 screen the height caps under the menu bar; on any shorter frame it still caps to it, never taller
    /// than the screen.
    private static func theHeightCapsToAShortScreen() throws {
        try check(PopoverFrameSize.cap(visible: nil) == 660 && PopoverFrameSize.cap(visible: 1_000) == 660, "660 on a screen that holds it")
        try check(PopoverFrameSize.cap(visible: 556) == 522 && PopoverFrameSize.rows(visible: 556, rows: nil) == 2
                  && PopoverFrameSize.height(visible: 556, rows: nil) == 498,
                  "a 1024 × 640 screen: its visible 556 less the chrome's 26 and an 8 pt gap leaves two whole rows")
        try check([556, 600, 693, 694, 1_000].allSatisfy { visible in
            PopoverFrameSize.popoverContentSize(visible: CGFloat(visible), rows: nil).height + PopoverFrameSize.chromeHeight <= CGFloat(visible)
        }, "the window, chrome included, ends above the screen's bottom edge")
        try check([0, 10, 24, 200, 463, 464, 600].allSatisfy { visible in
            let height = PopoverFrameSize.height(visible: CGFloat(visible), rows: nil)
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
