#if !TINY_LOGIC_CHECKS
import AppKit

/// Applies `WindowPolicy` to the main window while `WindowPolicySwitch` is on (off in every build for now); with it off nothing is touched and no
/// policy version is stored. The policy is applied when the window attaches and again at the window's first turn as the key window (a
/// window hidden at launch, or one SwiftUI restores after this runs); the policy version is stored only after that second application, so
/// a frame the user sets afterwards survives the next launches. A window that lands on another display is refitted to it, never snapped.
@MainActor enum MainWindowSizing {
    private static weak var attached: NSWindow?
    private static var tokens: [NSObjectProtocol] = []
    private static var firstKey: NSObjectProtocol?

    static func attach(to window: NSWindow) {
        OnceSizing.tabs.attach(to: window)
        OnceSizing.search.attach(to: window)
        guard WindowPolicySwitch.isOn, attached !== window else { return }
        detach()
        attached = window
        window.contentMinSize = NSSize(width: WindowLayout.policy.minimumWidth, height: WindowLayout.policy.minimumHeight)
        capWidth(of: window)
        let defaults = UserDefaults.standard
        if !window.styleMask.contains(.fullScreen) {
            apply(to: window, storedVersion: defaults.integer(forKey: WindowPolicy.versionKey))
        }
        let centre = NotificationCenter.default
        func observe(_ name: Notification.Name, _ handler: @escaping @MainActor (NSWindow) -> Void) -> NSObjectProtocol {
            centre.addObserver(forName: name, object: window, queue: .main) { [weak window] _ in
                MainActor.assumeIsolated { if let window { handler(window) } }
            }
        }
        if defaults.integer(forKey: WindowPolicy.versionKey) < WindowPolicy.version {
            let token = observe(NSWindow.didBecomeKeyNotification) { window in applyFirstTurn(to: window) }
            firstKey = token
            tokens.append(token)
            // A window already key has no notification coming.
            if window.isKeyWindow { DispatchQueue.main.async { [weak window] in if let window, attached === window { applyFirstTurn(to: window) } } }
        }
        tokens.append(observe(NSWindow.didChangeScreenNotification) { window in
            guard !window.styleMask.contains(.fullScreen), let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
            let target = WindowPolicy.refit(window.frame, in: visible)
            if target != window.frame { window.setFrame(target, display: true) }
        })
        // Full screen is exempt from the width cap; a failed entry gets the cap back.
        tokens.append(observe(NSWindow.willEnterFullScreenNotification) { window in
            window.contentMaxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            // AppKit has no notification for a failed entry (only a delegate callback, which SwiftUI owns): look again once the animation
            // has had time, and give the cap back if the window never reached full screen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak window] in
                if let window, !window.styleMask.contains(.fullScreen) { capWidth(of: window) }
            }
        })
        tokens.append(observe(NSWindow.didExitFullScreenNotification) { capWidth(of: $0) })
    }

    /// The window's first turn as the key window: the policy once more while the version is old, then the version is stored and the wait ends.
    private static func applyFirstTurn(to window: NSWindow) {
        let defaults = UserDefaults.standard
        let stored = defaults.integer(forKey: WindowPolicy.versionKey)
        if stored < WindowPolicy.version {
            // A full-screen window keeps waiting: its frame is not the windowed one.
            guard !window.styleMask.contains(.fullScreen) else { return }
            apply(to: window, storedVersion: stored)
            defaults.set(WindowPolicy.version, forKey: WindowPolicy.versionKey)
        }
        if let firstKey {
            NotificationCenter.default.removeObserver(firstKey)
            tokens.removeAll { $0 === firstKey }
            self.firstKey = nil
        }
    }

    private static func detach() {
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        tokens = []
        firstKey = nil
    }

    private static func capWidth(of window: NSWindow) {
        window.contentMaxSize = NSSize(width: WindowLayout.policy.maximumWidth, height: CGFloat.greatestFiniteMagnitude)
    }

    private static func apply(to window: NSWindow, storedVersion: Int) {
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        let target = WindowPolicy.frame(visible: visible, saved: window.frame, storedVersion: storedVersion)
        if target != window.frame { window.setFrame(target, display: true) }
    }
}

/// A new layout's size, given once to a window that kept its frame from before: as the window attaches, and again at its first turn as the key
/// window, after macOS restored the kept frame. A size the person gives it from then on stays.
@MainActor private final class OnceSizing {
    /// The board's tabs draw in a smaller window than the one board did (`BoardLayout.Tabs`).
    static let tabs = OnceSizing(doneKey: "board.tabsSized", isOn: { BoardTabsSwitch.isOn }, frame: BoardLayout.Tabs.frame)
    /// The board's search field takes a line of its own (`BoardLayout.Search`).
    static let search = OnceSizing(doneKey: "board.searchSized", isOn: { SearchCommandsSwitch.isOn }, frame: { kept, visible in
        BoardLayout.Search.frame(from: kept, needed: BoardLayout.defaultWindow(listed: NavigationSections.listed).height, in: visible)
    })

    private let doneKey: String
    private let isOn: () -> Bool
    private let frame: (_ kept: CGRect, _ visible: CGRect) -> CGRect
    private var waiting: NSObjectProtocol?

    private init(doneKey: String, isOn: @escaping () -> Bool, frame: @escaping (CGRect, CGRect) -> CGRect) {
        (self.doneKey, self.isOn, self.frame) = (doneKey, isOn, frame)
    }

    func attach(to window: NSWindow) {
        guard isOn(), waiting == nil, !UserDefaults.standard.bool(forKey: doneKey) else { return }
        size(window)
        waiting = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak window] _ in
            MainActor.assumeIsolated { if let window { self.firstTurn(of: window) } }
        }
        // A window already key has no notification coming.
        if window.isKeyWindow { DispatchQueue.main.async { [weak window] in if let window { self.firstTurn(of: window) } } }
    }

    private func firstTurn(of window: NSWindow) {
        // A full-screen window keeps waiting: its frame is not the windowed one.
        guard let waiting, !window.styleMask.contains(.fullScreen) else { return }
        NotificationCenter.default.removeObserver(waiting)
        self.waiting = nil
        size(window)
        UserDefaults.standard.set(true, forKey: doneKey)
    }

    private func size(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen), let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        let target = frame(window.frame, visible)
        if target != window.frame { window.setFrame(target, display: true) }
    }
}
#endif
