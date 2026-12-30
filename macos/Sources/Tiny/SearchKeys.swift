import AppKit

/// The keys Search takes whatever has focus: ↑↓, Return, Escape and ⌘K, and ←→ beside a detail (D340). Space and every letter stay typing.
enum SearchKey: Equatable {
    case up, down, left, right, enter, escape, commandK

    init?(_ event: NSEvent) {
        let command = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
        let plain = event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        switch event.keyCode {
        case 126: self = .up
        case 125: self = .down
        case 123 where plain: self = .left
        case 124 where plain: self = .right
        case 36, 76: self = .enter
        case 53: self = .escape
        case 40 where command: self = .commandK
        default: return nil
        }
    }
}

/// A local key monitor that lives while Search is open. A text field's own editor takes ↑↓ and Return before a SwiftUI key handler
/// sees them, so Search listens to the window's events instead. It leaves alone every event of another window (Settings, the
/// confirmation) and anything typed through an input method.
@MainActor final class SearchKeyMonitor {
    private var token: Any?
    private var handler: (SearchKey) -> Bool = { _ in false }

    /// `once`: a held Return, Escape or ⌘K acts once. It would turn a switch back and forth, or open and close Search.
    func start(once: Bool = false, _ handler: @escaping (SearchKey) -> Bool) {
        stop()
        self.handler = handler
        let host = NSApp.keyWindow
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // AppKit calls a local monitor on the main thread; `NSEvent` itself is not `Sendable`.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated {
                guard let self, ConfirmDialog.current == nil, event.window === host, let key = SearchKey(event),
                    !Self.isComposing(event)
                else { return false }
                if once, event.isARepeat, [.enter, .escape, .commandK].contains(key) { return true }
                return self.handler(key)
            }
            return consumed ? nil : event
        }
    }

    private static func isComposing(_ event: NSEvent) -> Bool {
        (event.window?.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
    }

    func stop() {
        token.map(NSEvent.removeMonitor)
        token = nil
        // The handler captures the view, which holds this monitor: letting go of it breaks that cycle.
        handler = { _ in false }
    }

    isolated deinit { stop() }
}
