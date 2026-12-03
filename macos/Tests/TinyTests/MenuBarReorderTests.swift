import CoreGraphics
import Foundation

/// The arithmetic behind Settings › Menu Bar's drag (PP2, SE-40, SE-43, SE-51, SE-57) and the
/// words its rows and headings use. Logic only; the page draws these.
enum MenuBarReorderTests {
    /// Three rows 52 high with 6 between them rest at 0, 58 and 116.
    private static let heights: [CGFloat] = [52, 52, 52]
    private static let gap: CGFloat = 6

    static func run() throws {
        try theTargetFollowsTheMiddleOfTheHeldRow()
        try otherRowsSlideToOpenTheSlot()
        try theHeldRowStaysInsideTheList()
        try aReleaseSettlesWithoutAJump()
        try aShownOrderFoldsIntoTheFullOrder()
        try theWordsOfTheRowsAndTheHeading()
        print("PASS: 6 menu bar reorder checks (target by middle, slide of the passed rows, clamp inside the list, settle without a jump, fold into the full order, count/note/opens-on/row words)")
    }

    private static func theTargetFollowsTheMiddleOfTheHeldRow() throws {
        func target(_ from: Int, _ pull: CGFloat) -> Int { MenuBarReorder.target(from: from, translation: pull, heights: heights, gap: gap) }
        try check(target(0, 0) == 0 && target(1, 0) == 1 && target(2, 0) == 2, "a row not pulled stays")
        try check(target(0, 20) == 0 && target(0, 58) == 0, "pulled down to the next row's middle (58): not yet past it")
        try check(target(0, 59) == 1 && target(0, 116) == 1, "past the next row's middle: takes its slot, and holds it until the third's middle")
        try check(target(0, 117) == 2, "past the last row's middle: the last slot")
        try check(target(2, -30) == 2 && target(2, -59) == 1 && target(2, -117) == 0, "pulled up")
        try check(target(1, -20) == 1 && target(1, -59) == 0 && target(1, 59) == 2, "the middle row goes either way")
        let tall: [CGFloat] = [52, 30, 52]
        try check(MenuBarReorder.target(from: 0, translation: 40, heights: tall, gap: gap) == 0
                  && MenuBarReorder.target(from: 0, translation: 48, heights: tall, gap: gap) == 1, "rows of other heights count their own middles")
    }

    private static func otherRowsSlideToOpenTheSlot() throws {
        func slide(_ index: Int, _ from: Int, _ to: Int) -> CGFloat {
            MenuBarReorder.slide(of: index, from: from, to: to, heights: heights, gap: gap)
        }
        try check(slide(1, 0, 2) == -58 && slide(2, 0, 2) == -58, "rows the held one passes going down slide up by a row and a gap")
        try check(slide(0, 2, 0) == 58 && slide(1, 2, 0) == 58, "and down going up")
        try check(slide(0, 0, 2) == 0 && slide(2, 1, 1) == 0 && slide(0, 1, 1) == 0, "the held row has no slide of its own; rows it has not reached rest")
        try check(slide(2, 0, 1) == 0, "a row beyond the slot rests")
    }

    private static func theHeldRowStaysInsideTheList() throws {
        func clamp(_ from: Int, _ pull: CGFloat) -> CGFloat { MenuBarReorder.clamped(pull, from: from, heights: heights, gap: gap) }
        try check(clamp(0, -40) == 0 && clamp(0, 500) == 116, "the first row cannot rise, and falls to the last slot at most")
        try check(clamp(2, 40) == 0 && clamp(2, -500) == -116, "the last row cannot sink")
        try check(clamp(1, 20) == 20 && clamp(1, -500) == -58 && clamp(1, 500) == 58, "the middle row stays between")
    }

    private static func aReleaseSettlesWithoutAJump() throws {
        // Row 0 dropped on slot 2 after a pull of 110: its new slot rests at 116, so 6 of the pull is left to ease out.
        try check(MenuBarReorder.settling(translation: 110, from: 0, to: 2, heights: heights, gap: gap) == -6, "settles from where the pointer left it")
        try check(MenuBarReorder.settling(translation: -58, from: 1, to: 0, heights: heights, gap: gap) == 0, "a drop exactly in the slot has nothing left")
        let mixed: [CGFloat] = [40, 52, 30]
        let rest = MenuBarReorder.settling(translation: 90, from: 0, to: 2, heights: mixed, gap: gap)
        try check(rest == -4, "rows of mixed heights settle by their own sizes: \(rest)")
    }

    private static func aShownOrderFoldsIntoTheFullOrder() throws {
        let full = MenuBarReading.allCases
        let shown = full.filter { $0 != .battery }
        let moved = MenuBarReorder.moving(shown, from: 0, to: 2)
        let merged = MenuBarReorder.merging(moved, into: full)
        try check(merged == [.ram, .network, .cpu, .freeDisk, .agentLimit, .battery, .thermal],
                  "the rows shown take the places the shown rows held; Battery keeps its own: \(merged)")
        try check(MenuBarReorder.merging(shown, into: full) == full, "an unmoved order changes nothing")
        try check(MenuBarReorder.moving([1, 2, 3], from: 0, to: 0) == [1, 2, 3] && MenuBarReorder.moving([1, 2, 3], from: 5, to: 0) == [1, 2, 3],
                  "a move to the same place or from a place that is not there changes nothing")
    }

    private static func theWordsOfTheRowsAndTheHeading() throws {
        var model = MenuBarReadingsModel(style: .logo, on: [.cpu], hasBattery: false)
        try check(model.countText == "1 of 2" && model.rowsInert, "the heading counts the readings on; Logo makes the rows inert")
        try check(MenuBarReadingsModel.inertNote == "Choose Numbers to show readings.", "the inert note")
        model.on = [.cpu, .ram, .battery]
        try check(model.countText == "2 of 2", "a reading this Mac lacks is not counted: \(model.countText)")
        try check(PopoverOpensOn.choices(among: [.cpu, .disk]) == [.lastPage, .page(.cpu), .page(.disk)], "Last page first, then the pages that are on")
        try check(PopoverOpensOn.lastPage.title == "Last page" && PopoverOpensOn.page(.disk).title == "Disk", "the popup reads its choice")
        let network = MenuBarReadingValue(reading: .network, label: nil, value: "2.4 MB/s", secondary: "120 KB/s")
        let cpu = MenuBarReadingValue(reading: .cpu, label: "CPU", value: nil)
        try check(network.rowFigure == "↓ 2.4 MB/s" && cpu.rowFigure == MenuBarReadingValue.dash, "a row shows the live value alone, a dash when not measured")
    }
}
