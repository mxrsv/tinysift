import AppKit

/// `Open in Activity Monitor` (NL-F35, `[I 20]`): launches Activity Monitor; it selects nothing there.
enum LookActivityMonitor {
    static let bundleID = "com.apple.ActivityMonitor"

    @MainActor static func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
