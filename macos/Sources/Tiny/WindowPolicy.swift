import CoreGraphics
import Foundation

/// The main window's size policy (owner decision 2026-12-08, spec 2026-12-08-overview-dashboard D10): mildly portrait, long pages
/// scroll. Pure arithmetic; `MainWindowSizing` applies the result to the NSWindow.
struct WindowPolicy {
    /// Bumped when the policy changes; a stored smaller number drops the saved frame once.
    static let version = 1
    static let versionKey = "windowPolicyVersion"

    /// The frame to give the window. `saved` is the frame it has now (restored by macOS from an earlier run, or the user's);
    /// `storedVersion` is what `versionKey` held. Below `version` the saved frame is dropped: the default size, centred.
    static func frame(visible: CGRect, saved: CGRect?, storedVersion: Int) -> CGRect {
        guard storedVersion >= version, let saved else {
            return fit(CGRect(x: 0, y: 0, width: WindowLayout.defaultWidth, height: WindowLayout.defaultHeight), in: visible, centred: true)
        }
        return fit(saved, in: visible, centred: false)
    }

    /// Width up to the cap or the screen, height up to the screen, never under the minimum (unless the screen is smaller), then
    /// moved fully onto the screen.
    static func fit(_ frame: CGRect, in visible: CGRect, centred: Bool) -> CGRect {
        let width = min(max(frame.width, WindowLayout.minimumWidth), WindowLayout.maximumWidth, visible.width)
        let height = min(max(frame.height, WindowLayout.minimumHeight), visible.height)
        var origin = frame.origin
        if centred { origin = CGPoint(x: visible.midX - width / 2, y: visible.midY - height / 2) }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - height)
        return CGRect(origin: origin, size: CGSize(width: width, height: height))
    }
}
