
import AppKit
import SwiftUI
import TinyEngine
import UniformTypeIdentifiers

/// Finder's icon for a bundle path, read once per path. A missing path gets the generic app icon, not a document.
@MainActor enum InstalledAppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for path: String) -> NSImage {
        if let icon = cache[path] { return icon }
        let icon = FileManager.default.fileExists(atPath: path) ? NSWorkspace.shared.icon(forFile: path)
            : NSWorkspace.shared.icon(for: .applicationBundle)
        cache[path] = icon
        return icon
    }
}
