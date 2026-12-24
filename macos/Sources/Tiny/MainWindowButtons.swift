import AppKit

/// Centres the main window's close, minimise and zoom buttons on the board's 52 pt top bar (spec 2026-12-13-widget-board, D262), level
/// with the wordmark, the chip and `…`. macOS centres them in its own 28 pt titlebar, 12 pt higher, and offers no setting for it: a
/// toolbar would move them but adds its height to the safe area, so to the window's minimum. AppKit lays the titlebar out again when
/// the window resizes, becomes key or leaves full screen, and also when its appearance or title is set, which no window
/// notification tells. SwiftUI sets the appearance once more just after the window opens: that shrank the container under the moved
/// buttons and cut their tops off until the window next became key. So they are placed after those notifications and whenever AppKit
/// moves the container or a button. Full screen keeps macOS's own titlebar.
@MainActor enum MainWindowButtons {
    private static weak var attached: NSWindow?
    private static var tokens: [NSObjectProtocol] = []
    /// Placing moves the views it watches; its own moves must not place again.
    private static var placing = false
    /// Whether one more placing is already queued for after AppKit's own move.
    private static var again = false
    /// macOS's own distance from one button to the next, read once, before the first move: AppKit moves the buttons one at a time, so
    /// a distance read between two of its moves is wrong.
    private static var step: CGFloat?

    static func attach(to window: NSWindow) {
        guard attached !== window else { return }
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        attached = window
        let buttons = buttons(of: window)
        if step == nil, buttons.count > 1 { step = buttons[1].frame.minX - buttons[0].frame.minX }
        place(in: window)
        tokens = [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                  NSWindow.didExitFullScreenNotification, NSWindow.didChangeBackingPropertiesNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                MainActor.assumeIsolated { if let window { place(in: window) } }
            }
        }
        let titlebar = buttons.first?.superview
        for view in buttons + [titlebar, titlebar?.superview].compactMap({ $0 }) {
            view.postsFrameChangedNotifications = true
            tokens.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: .main) { [weak window] _ in
                MainActor.assumeIsolated { if let window { placeAfterMove(in: window) } }
            })
        }
    }

    /// AppKit ignores a move of the button it is moving itself, so the last one it moves would keep macOS's place: place once more when
    /// it is done.
    private static func placeAfterMove(in window: NSWindow) {
        guard !placing else { return }
        place(in: window)
        guard !again else { return }
        again = true
        DispatchQueue.main.async { [weak window] in
            again = false
            if let window { place(in: window) }
        }
    }

    private static func buttons(of window: NSWindow) -> [NSButton] {
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
    }

    private static func place(in window: NSWindow) {
        guard !placing, !window.styleMask.contains(.fullScreen) else { return }
        placing = true
        defer { placing = false }
        let buttons = buttons(of: window)
        // The titlebar inside its container: the container grows to the bar's height, so the moved buttons still take their clicks.
        guard let step, let close = buttons.first, let titlebar = close.superview, let container = titlebar.superview, let frame = container.superview,
              frame === window.contentView?.superview,
              buttons.allSatisfy({ $0.superview === titlebar }) else { return }
        let height = BoardLayout.topBar
        let room = NSRect(x: container.frame.minX, y: frame.isFlipped ? 0 : frame.bounds.height - height, width: container.frame.width, height: height)
        if container.frame != room { container.frame = room }
        if titlebar.frame != container.bounds { titlebar.frame = container.bounds }
        for (index, button) in buttons.enumerated() {
            let origin = NSPoint(x: BoardLayout.windowButtonInset + CGFloat(index) * step, y: ((height - button.frame.height) / 2).rounded())
            if button.frame.origin != origin { button.setFrameOrigin(origin) }
        }
    }
}
