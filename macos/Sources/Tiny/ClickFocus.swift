import AppKit

/// Whether a control's focus came from the pointer, so a click leaves no keyboard tint (DESIGN.md). It outlives the focus itself: a tile's
/// popover takes the focus and gives it back when it closes, and focus given back is not the keyboard reaching the tile.
struct ClickFocus: Equatable {
    /// What the user did as the control took focus.
    enum Cause: Equatable { case pointer, navigationKey, other }

    private(set) var fromClick = false

    mutating func clicked() { fromClick = true }

    /// A key pressed on the control itself: the user is on the keyboard now.
    mutating func keyPressed() { fromClick = false }

    /// Any other cause (Esc closing a popover, the window coming back) returns focus the control had, so it keeps what gave it.
    mutating func focusGained(by cause: Cause) {
        switch cause {
        case .pointer: fromClick = true
        case .navigationKey: fromClick = false
        case .other: break
        }
    }
}

extension ClickFocus.Cause {
    /// Tab, Home, Page Up, End, Page Down and the arrows, by key code: the keys that move focus.
    private static let navigationKeys: Set<UInt16> = [48, 115, 116, 119, 121, 123, 124, 125, 126]

    init(_ event: NSEvent?) {
        switch event?.type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp: self = .pointer
        case .keyDown: self = event.map { Self.navigationKeys.contains($0.keyCode) } == true ? .navigationKey : .other
        default: self = .other
        }
    }
}
