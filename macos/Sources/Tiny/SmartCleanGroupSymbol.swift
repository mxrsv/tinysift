import Foundation

/// Each group's icon in the table (the mock's: a folder for build output, layers for Docker, a cube for app caches, an archive box for
/// packages, a globe for browsers, a document for logs); a group the mock does not draw takes the nearest SF Symbol.
enum SmartCleanGroupSymbol {
    static let symbols: [String: String] = [
        "user-caches": "cube", "browser-caches": "globe", "chat": "bubble.left.and.bubble.right", "logs": "doc.text",
        "font-quicklook-caches": "textformat", "adv": "checkmark.shield", "pkg": "archivebox", "out": "folder", "recent": "folder",
        "ed": "chevron.left.forwardslash.chevron.right", "xc": "hammer", "xcode-previews": "eye", "homebrew": "mug", "models": "brain", "agent-versions": "clock.arrow.circlepath", "test-browsers": "testtube.2",
        "tools": "wrench.and.screwdriver", "agent-transcripts": "text.bubble", "installers": "arrow.down.app",
        "android-sdk": "iphone", "downloads-old": "arrow.down.circle", "screenshots-old": "camera.viewfinder",
        "mail-attachments": "paperclip", "browser-offline-data": "globe", "trash": "trash",
        "group-caches": "square.stack.3d.up", "app-offline-data": "tray.full",
        "simulators": "ipad.and.iphone", "unknown-caches": "questionmark.folder", "npx-packages": "shippingbox", "pnpm": "archivebox",
    ]

    static func of(_ cardID: String) -> String { symbols[cardID] ?? "folder" }

    /// What TinySift cannot remove (`SmartCleanManualLine`) is a category, not a group: it takes the symbol of the group it belongs to.
    static func of(manual categoryID: String) -> String { of(categoryID == CleanModelNames.ollama ? "models" : "xc") }

    /// The same symbol on its System Settings tile: its `.fill` form, or the outline
    /// one drawn white where SF Symbols has no `.fill` (`globe`, `textformat`, `iphone`, `square.3.layers.3d`, `camera.viewfinder`,
    /// `chevron.left.forwardslash.chevron.right`, `clock.arrow.circlepath`, `testtube.2`).
    static let tiles: [String: String] = [
        "user-caches": "cube.fill", "chat": "bubble.left.and.bubble.right.fill", "logs": "doc.text.fill", "adv": "checkmark.shield.fill",
        "pkg": "archivebox.fill", "out": "folder.fill", "recent": "folder.fill", "xc": "hammer.fill", "xcode-previews": "eye.fill",
        "homebrew": "mug.fill", "models": "brain.fill", "tools": "wrench.and.screwdriver.fill",
        "agent-transcripts": "text.bubble.fill", "installers": "arrow.down.app.fill", "downloads-old": "arrow.down.circle.fill",
        "trash": "trash.fill", "group-caches": "square.stack.3d.up.fill", "app-offline-data": "tray.full.fill",
        "unknown-caches": "questionmark.folder.fill", "npx-packages": "shippingbox.fill", "pnpm": "archivebox.fill",
    ]

    static func tile(_ cardID: String) -> String { tiles[cardID] ?? (symbols[cardID] == nil ? "folder.fill" : of(cardID)) }

    /// A category that is one macOS app's data shows that app's own icon, read on the Mac (MT3), as System Settings › Storage shows
    /// Mail; nil draws the tile.
    static let ownIcons: [String: String] = ["mail-attachments": "/System/Applications/Mail.app"]

    /// Mail Attachments' tile where Mail's icon cannot be read.
    static let ownIconFallbacks: [String: String] = ["mail-attachments": "envelope.fill"]
}
