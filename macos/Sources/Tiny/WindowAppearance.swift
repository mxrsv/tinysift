import AppKit

/// DS91: TinySift is dark-only from 0.9.0. Every TinySift window takes the dark appearance, so AppKit's menus, scrollers, sheets and
/// the confirmation match the SwiftUI inside them. It is set on each window, never on `NSApp`, because the menu bar item must keep
/// following the menu bar and an app-wide appearance may reach its button. Windows are reached when they join (a window reader at the
/// scene roots, and becoming key or main for sheets and panels).
@MainActor final class WindowAppearance {
    private var observers: [any NSObjectProtocol] = []
    /// Called with the look by `applyToAll()`; the popovers take theirs from it.
    var onChange: (NSAppearance?) -> Void = { _ in }
    /// The window of the menu bar item, which never takes the look.
    var statusItemWindow: () -> NSWindow? = { nil }

    init() {
        observers = [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { window.map { self?.apply(to: $0) } }
            }
        }
    }

    isolated deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    /// The one look every TinySift window and popover takes.
    var current: NSAppearance? { NSAppearance(named: .darkAqua) }

    func apply(to window: NSWindow) {
        let look = current
        guard !isStatusItem(window), window.appearance?.name != look?.name else { return }
        window.appearance = look
    }

    func applyToAll() {
        NSApplication.shared.windows.forEach(apply(to:))
        onChange(current)
    }

    private func isStatusItem(_ window: NSWindow) -> Bool {
        window === statusItemWindow() || String(describing: type(of: window)).contains("StatusBar")
    }
}
