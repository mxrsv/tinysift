import AppKit
import SwiftUI

// The pictures the Browsers page draws.
//
// Public API
//   BrowserPictures   the browsers' app icons and the account photos, read once per run

/// The pictures the page draws, read once per run: a browser's icon by its bundle id (the system's generic app icon when it is not
/// installed), an account photo by its path, and a profile's tone.
@MainActor enum BrowserPictures {
    private static var icons: [String: NSImage] = [:]
    private static var pictures: [String: NSImage] = [:]

    static func icon(_ bundleID: String) -> NSImage {
        if let kept = icons[bundleID] { return kept }
        let image = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSWorkspace.shared.icon(for: .application)
        icons[bundleID] = image
        return image
    }

    static func picture(_ path: String?) -> NSImage? {
        guard let path else { return nil }
        if let kept = pictures[path] { return kept }
        let image = NSImage(contentsOfFile: path)
        if let image { pictures[path] = image }
        return image
    }

    /// The browser keeps a colour for the profile: one of the page's part tones in its order, never a typed colour (DESIGN.md).
    static func tone(_ index: Int?) -> Color? {
        guard let index else { return nil }
        return Theme.Look.parts[index % Theme.Look.parts.count]
    }
}
