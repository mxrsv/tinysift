import AppKit

/// Centres the main window's close, minimise and zoom buttons on the board's 52 pt top bar (spec 2026-12-13-widget-board, D262), level
/// with the wordmark, the chip and `…`. macOS centres them in its own 28 pt titlebar, 12 pt higher, and offers no setting for it: a
/// toolbar would move them but adds its height to the safe area, so to the window's minimum. AppKit lays the titlebar out again when
/// the window resizes, becomes key or leaves full screen, so they are placed after each. Full screen keeps macOS's own titlebar.
@MainActor enum MainWindowButtons {
    private static weak var attached: NSWindow?
    private static var tokens: [NSObjectProtocol] = []

    static func attach(to window: NSWindow) {
        guard attached !== window else { return }
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        attached = window
        place(in: window)
        tokens = [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                  NSWindow.didExitFullScreenNotification, NSWindow.didChangeBackingPropertiesNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                MainActor.assumeIsolated { if let window { place(in: window) } }
            }
        }
    }

    private static func place(in window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        // The titlebar inside its container: the container grows to the bar's height, so the moved buttons still take their clicks.
        guard let close = buttons.first, let titlebar = close.superview, let container = titlebar.superview, let frame = container.superview,
              buttons.allSatisfy({ $0.superview === titlebar }) else { return }
        let height = BoardLayout.topBar
        let room = NSRect(x: container.frame.minX, y: frame.isFlipped ? 0 : frame.bounds.height - height, width: container.frame.width, height: height)
        if container.frame != room { container.frame = room }
        if titlebar.frame != container.bounds { titlebar.frame = container.bounds }
        let step = buttons.count > 1 ? buttons[1].frame.minX - close.frame.minX : 0
        for (index, button) in buttons.enumerated() {
            let origin = NSPoint(x: BoardLayout.windowButtonInset + CGFloat(index) * step, y: ((height - button.frame.height) / 2).rounded())
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
        }
    }
}
