import CoreGraphics
import Foundation

/// The size policy reaches the app in development builds only, until the maintainer turns it on for release (AGENTS.md native rules).
/// It does not follow `OverviewDashboardSwitch.override`: a scene that forces the dashboard on must not change the window's measures.
/// Off: `WindowLayout` keeps the earlier sizes and `MainWindowSizing` does nothing, so no policy version is stored and a release user
/// still gets the one-time drop at the cut-over. The cut-over deletes this switch.
enum WindowPolicySwitch {
    static var isOn: Bool { OverviewDashboardSwitch.isDevelopmentBuild }
}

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
            return fit(CGRect(x: 0, y: 0, width: WindowLayout.policy.defaultWidth, height: WindowLayout.policy.defaultHeight), in: visible, centred: true)
        }
        return fit(saved, in: visible, centred: false)
    }

    /// Width up to the cap or the screen, height up to the screen, never under the minimum (unless the screen is smaller), then
    /// moved fully onto the screen.
    static func fit(_ frame: CGRect, in visible: CGRect, centred: Bool) -> CGRect {
        let width = min(max(frame.width, WindowLayout.policy.minimumWidth), WindowLayout.policy.maximumWidth, visible.width)
        let height = min(max(frame.height, WindowLayout.policy.minimumHeight), visible.height)
        var origin = frame.origin
        if centred { origin = CGPoint(x: visible.midX - width / 2, y: visible.midY - height / 2) }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - height)
        return CGRect(origin: origin, size: CGSize(width: width, height: height))
    }

    /// The window dragged onto another display: a frame that fits that screen stays exactly where it is (no snap mid-drag); one that does
    /// not is shrunk to fit and moved only as far as it takes to stay on that screen.
    static func refit(_ frame: CGRect, in visible: CGRect) -> CGRect {
        guard frame.width > visible.width || frame.height > visible.height else { return frame }
        let width = min(frame.width, visible.width), height = min(frame.height, visible.height)
        let x = min(max(frame.origin.x, visible.minX), visible.maxX - width)
        let y = min(max(frame.origin.y, visible.minY), visible.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
