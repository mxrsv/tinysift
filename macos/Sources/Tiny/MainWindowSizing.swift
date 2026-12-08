#if !TINY_LOGIC_CHECKS
import AppKit

/// Applies `WindowPolicy` to the main window: once at its first view (and once more a turn later, in case SwiftUI restores its
/// saved frame after), and again when the window lands on another display. The stored policy version is written after the first
/// application, so a frame the user sets afterwards survives the next launches.
@MainActor enum MainWindowSizing {
    private static weak var attached: NSWindow?

    static func attach(to window: NSWindow) {
        guard attached !== window else { return }
        attached = window
        window.contentMinSize = NSSize(width: WindowLayout.minimumWidth, height: WindowLayout.minimumHeight)
        window.contentMaxSize = NSSize(width: WindowLayout.maximumWidth, height: .greatestFiniteMagnitude)
        let stored = UserDefaults.standard.integer(forKey: WindowPolicy.versionKey)
        apply(to: window, storedVersion: stored)
        if stored < WindowPolicy.version {
            // SwiftUI may restore the old frame after this turn; the policy wins once, then the version is stored.
            DispatchQueue.main.async {
                apply(to: window, storedVersion: stored)
                UserDefaults.standard.set(WindowPolicy.version, forKey: WindowPolicy.versionKey)
            }
        }
        let centre = NotificationCenter.default
        centre.addObserver(forName: NSWindow.didChangeScreenNotification, object: window, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated {
                guard let window, !window.styleMask.contains(.fullScreen) else { return }
                apply(to: window, storedVersion: WindowPolicy.version)
            }
        }
        // Full screen is exempt from the width cap.
        centre.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { window?.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude) }
        }
        centre.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { window?.contentMaxSize = NSSize(width: WindowLayout.maximumWidth, height: .greatestFiniteMagnitude) }
        }
    }

    private static func apply(to window: NSWindow, storedVersion: Int) {
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        let target = WindowPolicy.frame(visible: visible, saved: window.frame, storedVersion: storedVersion)
        if target != window.frame { window.setFrame(target, display: true) }
    }
}
#endif
