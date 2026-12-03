import AppKit
import SwiftUI
import TinyEngine

/// The Full Disk Access guide. Shared by the rows and the `⋯` menu.
@MainActor enum StorageReview {
    static func permissions(_ permissions: PermissionsState) {
        permissions.showGuide(.fullDiskAccess)
    }
}

/// The strip's and rows' colours: system Blue at full strength for the largest row, each next rank a step closer to the
/// tile (darker on dark, paler on light). Grouped rows are a faint Blue, the used space outside the rows is grey, and a
/// folder that could not be opened is neutral.
enum StorageTone {
    private static let step: CGFloat = 0.09
    private static let faintest: CGFloat = 0.72

    static func fill(rank: Int) -> Color { blue(towardTile: min(CGFloat(max(rank, 0)) * step, faintest)) }

    static func fill(for cell: StorageCell) -> Color {
        if let rank = cell.rank { return fill(rank: rank) }
        if case .group = cell.kind { return group }
        return Theme.soft
    }

    static let group = blue(towardTile: 0.82)
    static let outside = Theme.adaptive(dark: NSColor(white: 1, alpha: 0.2), light: NSColor(white: 0, alpha: 0.17))
    /// Free space on a disk that is not getting full: fainter than the outside grey, so the two never read as one.
    static let free = Theme.Soft.track

    /// The permission sheets' glyph tile: neutral.
    static let glyphFill = Theme.Soft.quiet
    static let glyphInk = Theme.textSecondary

    private static func blue(towardTile fraction: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return Theme.mix(Theme.resolved(.systemBlue, in: appearance), toward: dark ? NSColor(hex: 0x0F1012) : .white, fraction)
        })
    }
}
