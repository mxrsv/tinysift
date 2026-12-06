import AppKit
import SwiftUI

// macOS category and volume icons read from the system or drawn with SF Symbols.

struct LookCategoryMark: View {
    private enum Source {
        case category(String)
        case disk(String?)
    }

    private let source: Source
    private let size: CGFloat

    init(category id: String, size: CGFloat = Theme.LookSize.rowMark) {
        (source, self.size) = (.category(id), size)
    }

    init(disk path: String? = "/", size: CGFloat = Theme.LookSize.rowMark) {
        (source, self.size) = (.disk(path), size)
    }

    var body: some View {
        switch source {
        case .category(let id):
            if let path = SmartCleanGroupSymbol.ownIcons[id], let icon = LookSystemIcons.icon(at: path) {
                image(icon)
            } else {
                LookCategoryTile(symbol: SmartCleanGroupSymbol.ownIconFallbacks[id] ?? SmartCleanGroupSymbol.tile(id), size: size,
                                 tone: Theme.Look.categoryTile(id))
            }
        case .disk(let path):
            if let path, let icon = LookSystemIcons.icon(at: path) { image(icon) } else { LookCategoryTile(symbol: "internaldrive.fill", size: size, tone: Theme.Look.diskTile) }
        }
    }

    private func image(_ icon: NSImage) -> some View {
        Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
    }
}

@MainActor enum LookSystemIcons {
    private static var read: [String: NSImage] = [:]
    private static var missing: Set<String> = []

    static func icon(at path: String) -> NSImage? {
        if let known = read[path] { return known }
        guard !missing.contains(path) else { return nil }
        guard FileManager.default.fileExists(atPath: path) else {
            missing.insert(path)
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        read[path] = icon
        return icon
    }
}
