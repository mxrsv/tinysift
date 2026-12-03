import Foundation

/// Each group's icon in the table (the mock's: a folder for build output, layers for Docker, a cube for app caches, an archive box for
/// packages, a globe for browsers, a document for logs); a group the mock does not draw takes the nearest SF Symbol.
enum SmartCleanGroupSymbol {
    static let symbols: [String: String] = [
        "user-caches": "cube", "browser-caches": "globe", "chat": "bubble.left.and.bubble.right", "logs": "doc.text",
        "font-quicklook-caches": "textformat", "adv": "checkmark.shield", "pkg": "archivebox", "out": "folder", "recent": "folder",
        "ed": "chevron.left.forwardslash.chevron.right", "xc": "hammer", "xcode-previews": "eye", "homebrew": "mug", "models": "brain", "ai": "gearshape.2",
        "tools": "wrench.and.screwdriver", "agent-transcripts": "text.bubble", "installers": "arrow.down.app",
        "android-sdk": "iphone", "docker": "square.3.layers.3d", "downloads-old": "arrow.down.circle", "screenshots-old": "camera.viewfinder",
        "mail-attachments": "paperclip", "browser-offline-data": "globe", "trash": "trash",
    ]

    static func of(_ cardID: String) -> String { symbols[cardID] ?? "folder" }
}
