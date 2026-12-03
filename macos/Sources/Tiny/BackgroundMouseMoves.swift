import AppKit

/// Which pointer moves reach AppKit while another app is in front.
///
/// AppKit can leave the menu bar item's window listening for every pointer move on screen: the window's tracking-area manager
/// hears a mouse-entered without its exit, and that manager always asks for moves in the background. From then on each move
/// anywhere reaches TinySift with no window, AppKit routes it to the item's window, finds the pointer outside and sets the arrow
/// cursor again. With an Accessibility pointer colour or size every set redraws the pointer image (about 15 ms), so a moving
/// pointer kept a third of a core busy with the app in the background (2026-11-27, release 0.10.0, two displays with a menu bar
/// each). Dropping those moves before AppKit routes them ends the cost, whatever left the listener behind.
struct BackgroundMouseMoves {
    /// The last move was the app's own: it arrived while the app was active, was aimed at a window, or was over a window of the app.
    private(set) var lastWasOwn = false
    /// How many moves were dropped since launch.
    private(set) var dropped = 0

    /// Whether AppKit gets this move. The app's own moves keep their path, and so does the first move after one: it carries the
    /// pointer out of a window, so the window's hover ends. Any other move, window-less with the app in the background, is
    /// dropped. `overOwnWindow` is read only for a window-less move with the app in the background.
    mutating func keeps(appActive: Bool, aimedAtWindow: Bool, overOwnWindow: @autoclosure () -> Bool) -> Bool {
        let own = appActive || aimedAtWindow || overOwnWindow()
        defer { lastWasOwn = own }
        if own || lastWasOwn { return true }
        dropped += 1
        return false
    }
}

/// `BackgroundMouseMoves` as a local event monitor: it runs as the event is dequeued, before `NSApplication.sendEvent(_:)` routes it.
@MainActor final class BackgroundMouseMoveFilter {
    private var rule = BackgroundMouseMoves()
    private var monitor: Any?

    /// How many moves were dropped since launch.
    var dropped: Int { rule.dropped }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            let keeps = MainActor.assumeIsolated { self?.keeps(event) ?? true }
            return keeps ? event : nil
        }
    }

    isolated deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }

    private func keeps(_ event: NSEvent) -> Bool {
        rule.keeps(appActive: NSApp.isActive, aimedAtWindow: event.window != nil, overOwnWindow: Self.pointerOverOwnWindow())
    }

    /// The front window under the pointer is one of the app's: the menu bar item, the popover or the main window.
    private static func pointerOverOwnWindow() -> Bool {
        let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        return NSApp.window(withWindowNumber: number) != nil
    }
}
