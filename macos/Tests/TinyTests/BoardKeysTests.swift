import AppKit
import Foundation

/// Arrow keys between the board's tiles (spec 2026-12-13-widget-board, D129).
@MainActor enum BoardKeysTests {
    static func run() throws {
        try leftAndRightStayOnTheLine()
        try upAndDownTakeTheNearestLine()
        try aWrappedRowIsItsOwnLine()
        try noFocusStartsAtTheFirstTile()
        try aClickLeavesNoTintWhenFocusComesBack()
        try aKeyBringsTheTintBack()
        try theEventSaysWhatMovedFocus()
        print("PASS: 7 board key checks (left and right, up and down, a wrapped row, first focus, no tint after a click, the tint after a key, what moved focus)")
    }

    /// Three lines as the board draws them: three tiles, a strip with another beside it or wrapped below it, two limits.
    private static func frames(wrapped: Bool) -> [String: CGRect] {
        func tile(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 100) -> CGRect { CGRect(x: x, y: y, width: width, height: 100) }
        let agents: CGFloat = wrapped ? 450 : 320
        return ["cpu": tile(100, 0, 210), "memory": tile(320, 0, 210), "disk": tile(540, 0, 430),
                "large": tile(60, 160), "projects": tile(170, 160, 210),
                "applications": wrapped ? tile(200, 290, 210) : tile(440, 160, 210),
                "claude": tile(150, agents, 210), "codex": tile(370, agents, 210)]
    }

    private static func move(_ from: String?, _ direction: BoardFocusMove.Direction, wrapped: Bool = false) -> String? {
        BoardFocusMove.target(from: from, direction, frames: frames(wrapped: wrapped))
    }

    private static func leftAndRightStayOnTheLine() throws {
        try check(move("cpu", .right) == "memory" && move("memory", .right) == "disk", "right goes to the next tile")
        try check(move("disk", .left) == "memory", "left goes to the one before")
        try check(move("projects", .right) == "applications" && move("applications", .left) == "projects", "one strip runs into the next on one line")
        try check(move("cpu", .left) == nil && move("disk", .right) == nil, "a line's end goes nowhere")
    }

    private static func upAndDownTakeTheNearestLine() throws {
        try check(move("cpu", .down) == "projects", "down takes the tile nearest sideways on the next line")
        try check(move("disk", .down) == "applications", "from the right end too")
        try check(move("large", .up) == "cpu" && move("codex", .up) == "applications", "up the same way")
        try check(move("projects", .down) == "claude", "and never skips a line")
        try check(move("memory", .up) == nil && move("claude", .down) == nil, "nothing above the first line or below the last")
    }

    private static func aWrappedRowIsItsOwnLine() throws {
        try check(move("projects", .right, wrapped: true) == nil, "a strip wrapped below is not on the first one's line")
        try check(move("projects", .down, wrapped: true) == "applications", "it is the line below")
        try check(move("applications", .down, wrapped: true) == "claude", "and AGENTS the one after")
    }

    private static func noFocusStartsAtTheFirstTile() throws {
        try check(move(nil, .down) == "cpu" && move("board-strips", .left) == "cpu", "the first tile of the first line")
        try check(move("a tile that left", .right) == "cpu", "a focused tile that is gone starts over")
        try check(BoardFocusMove.target(from: nil, .down, frames: [:]) == nil, "no tiles, nowhere")
    }

    private static func aClickLeavesNoTintWhenFocusComesBack() throws {
        var tile = ClickFocus()
        tile.clicked()
        tile.focusGained(by: .other)
        try check(tile.fromClick, "a click opened the popover, Esc or the window coming back returns the focus: no tint")
        var opened = ClickFocus()
        opened.keyPressed()
        opened.focusGained(by: .pointer)
        try check(opened.fromClick, "a click outside closes a popover Return opened: no tint either")
    }

    private static func aKeyBringsTheTintBack() throws {
        var tile = ClickFocus()
        try check(!tile.fromClick, "focus no click gave shows")
        tile.clicked()
        tile.focusGained(by: .navigationKey)
        try check(!tile.fromClick, "an arrow or Tab back to a tile clicked before shows")
        tile.clicked()
        tile.keyPressed()
        tile.focusGained(by: .other)
        try check(!tile.fromClick, "Return opens the popover and Esc closes it: the tile still shows where the keyboard is")
    }

    private static func theEventSaysWhatMovedFocus() throws {
        func key(_ code: UInt16) -> ClickFocus.Cause {
            .init(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                   characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
        }
        func mouse(_ type: NSEvent.EventType) -> ClickFocus.Cause {
            .init(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                     eventNumber: 0, clickCount: 1, pressure: 1))
        }
        try check([48, 123, 124, 125, 126].allSatisfy { key($0) == .navigationKey }, "Tab and the arrows move focus")
        try check(key(53) == .other && key(36) == .other, "Esc and Return do not")
        try check(mouse(.leftMouseDown) == .pointer && mouse(.leftMouseUp) == .pointer, "a press and its release are the pointer")
        try check(mouse(.mouseMoved) == .other && ClickFocus.Cause(nil) == .other, "a moving pointer or no event says nothing")
    }
}
