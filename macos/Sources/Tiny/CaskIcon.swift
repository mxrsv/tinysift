import AppKit
import SwiftUI

// The pieces the update review shares: the icon column, an app's icon and the note under an update whose app TinySift could not find.
// Presentational only.

enum CaskColumns {
    static let gap: CGFloat = 14
    static let icon: CGFloat = 26
    static let installs: CGFloat = 150
    static let cask: CGFloat = 160
    static let versions: CGFloat = 190
    /// Wide enough for "Installed" and Open side by side.
    static let action: CGFloat = 168
}

/// An app's icon, by cask token. The host passes the real icon of an app this Mac has (found by `InstalledBundle`) and nothing for
/// the rest, which get the placeholder: a quiet tile with the app's first letter. No network fetch, no third-party artwork, no
/// colour per app, and never the generic bundle icon, which would pass for a real one.
struct CaskIconView: View {
    let token: String
    let name: String
    var icon: (@MainActor (String) -> NSImage?)?
    /// An app that is already on the Mac, drawn behind the apps that can still be installed.
    var dimmed = false
    var size = CaskColumns.icon

    var body: some View {
        Group {
            if let image = icon?(token) {
                Image(nsImage: image).resizable()
            } else {
                CaskIconPlaceholder(name: name, size: size)
            }
        }
        .frame(width: size, height: size).opacity(dimmed ? 0.6 : 1).accessibilityHidden(true)
    }
}

/// The icon of an app with no icon to show: a rounded neutral tile and its first letter in the quiet text colour.
struct CaskIconPlaceholder: View {
    let name: String
    let size: CGFloat

    var body: some View {
        // A real icon leaves a margin of its own, so the tile is drawn inside the frame to sit level with its neighbours.
        let tile = size * 0.88
        let shape = RoundedRectangle(cornerRadius: tile * 0.225, style: .continuous)
        shape.fill(Theme.Soft.quiet).overlay(shape.strokeBorder(Theme.Hairline.border))
            .overlay {
                Text(name.first.map { String($0).uppercased() } ?? "")
                    .font(.fitted(tile * 0.46, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
            .frame(width: tile, height: tile).frame(width: size, height: size)
    }
}

/// The note under an update whose app TinySift could not find: one quiet warning line, not a block (the update still runs if asked).
struct CaskAppMissingNote: View {
    var body: some View {
        Label(CaskCopy.appMissingNote, systemImage: "exclamationmark.triangle").font(.scaled(.caption))
            .foregroundStyle(Theme.warning.text).fixedSize(horizontal: false, vertical: true)
    }
}
