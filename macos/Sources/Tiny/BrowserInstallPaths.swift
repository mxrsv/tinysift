import AppKit
import Foundation

// Where a browser is installed, so the Browsers page can find its app group (`AppGroups`) to quit it.
//
// Public API
//   BrowserInstallPaths.of(_:)   where macOS has the browser's bundle id installed

enum BrowserInstallPaths {
    /// Every copy of the app macOS knows by `bundleID`, as the bundle paths `AppGroups` names its groups by.
    static func of(_ bundleID: String) -> Set<String> {
        Set(NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID).map { $0.standardizedFileURL.path })
    }
}
