import AppKit
import SwiftUI

/// Reports whether the window this view lives in is on screen: not covered, minimized or hidden. It looks at that window
/// alone. `NSApp.occlusionState` counts every window the app has, so an open popover would make a covered main window
/// look visible and start its chart, its port probes and its freshness.
struct WindowOnScreenReader: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    private final class Probe: NSView {
        var onChange: (@MainActor (Bool) -> Void)?
        private var observer: (any NSObjectProtocol)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observer.map(NotificationCenter.default.removeObserver)
            observer = nil
            // A window that opens covered posts no change, so say where it stands once.
            guard let window else {
                report(false)
                return
            }
            report(window.occlusionState.contains(.visible))
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) {
                [weak self, weak window] _ in
                MainActor.assumeIsolated { self?.report(window?.occlusionState.contains(.visible) ?? false) }
            }
        }

        private func report(_ onScreen: Bool) {
            Task { @MainActor [onChange] in onChange?(onScreen) }
        }

        isolated deinit { observer.map(NotificationCenter.default.removeObserver) }
    }

    func makeNSView(context: Context) -> NSView {
        let probe = Probe()
        probe.onChange = onChange
        return probe
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
