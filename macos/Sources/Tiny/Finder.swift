import AppKit

/// Reveal / Copy (X3): Swift-only and non-mutating. A missing path disables the item.
enum Finder {
    static func existing(_ path: String?) -> String? {
        guard let path, path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }
    static func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
    /// Opens the folder itself in a Finder window (for the Trash, the Trash window), rather than selecting it in its parent.
    static func open(folder path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true)) }
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
