import SwiftUI

// Look v2's recognition slot for a Large Files row (LV-L7, V29, V30; BM5), Look v2 mock
// `lgPic`, `.lgpic`, `lgSys`. Every row has the same slot,
// 36 pt high, its picture starting at the same left edge (the pick cell, then the slot, then the name): a video its frame with its length,
// an installer the icon of the app it installs, a photo or a PDF itself (`FilePicture`, D333), every other file or folder the icon the system draws for it (`NSWorkspace.icon(forFile:)`
// through `ItemIcon`'s `.file`), so a folder looks as it does in Finder. A row an app owns (group 5) keeps that app as a small mark.
// The slot takes the row's `ListIcon` as the engine gives it (RW1); only the drawing is look v2's.
//
// Public API
//   LookRecognitionSlot(icon:)          the slot; decorative, the row speaks for it
//   LookRecognitionSlot.picture(of:)    what the slot draws for an icon: a frame, an app icon, the system's icon, or the row kit's own

struct LookRecognitionSlot: View {
    let icon: ListIcon

    /// What the slot draws.
    enum Picture: Equatable {
        /// A video's frame, with its length when known.
        case frame(ItemIconSource, length: String?)
        /// An app's icon: the app an installer installs.
        case app(ItemIconSource)
        /// The file's own picture where macOS has one (`FilePicture`), else the icon the system draws for the path, or a symbol where there
        /// is no path.
        case system(ItemIconSource)
        /// A picture with the owning app's icon at its lower right (group 5).
        case marked(ItemIconSource, owner: ItemIconSource)
        /// A layout Large Files does not draw (two overlapping icons, a grid): the row kit's own.
        case kit
        case none
    }

    var body: some View {
        content
            .frame(width: Self.width, height: Self.height, alignment: .center)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch Self.picture(of: icon) {
        case .frame(let source, _):
            // At the row-mark size the frame has no room for its length pill: the row's reason line carries the length (RM9).
            ItemIcon(source: source, size: LookLargeFilesMetrics.video)
        case .app(let source), .system(let source):
            ItemIcon(source: source, size: Self.iconSize)
        case .marked(let source, let owner):
            ItemIcon(source: source, size: Self.iconSize).overlay(alignment: .bottomTrailing) {
                ItemIcon(source: owner, size: CGSize(width: LookLargeFilesMetrics.mark, height: LookLargeFilesMetrics.mark))
                    // The card's own colour around the mark parts it from the picture under it (mock `.lgmark`'s ring).
                    .background { Color.clear.lookSurface(.floating(.sheet), in: RoundedRectangle(cornerRadius: Theme.Radius.small))
                        .padding(-LookLargeFilesMetrics.markRing) }
                    .offset(LookLargeFilesMetrics.markOffset)
            }
        case .kit:
            ListIconView(icon: icon)
        case .none:
            EmptyView()
        }
    }

    /// LV-L7's rule as D333 amends it: a video's frame stays a frame, and a photo or a PDF shows itself too; anything else is the system's
    /// icon for its path, so no row draws a kind glyph the system icon already says.
    static func picture(of icon: ListIcon) -> Picture {
        guard let first = icon.sources.first else { return .none }
        switch icon.layout {
        case .timed:
            return .frame(first, length: icon.caption)
        case .single:
            if case .app = first { return .app(first) }
            return .system(system(first))
        case .marked:
            guard icon.sources.count > 1, let owner = icon.sources.last else { return .system(system(first)) }
            return .marked(system(first), owner: owner)
        case .overlap, .grid:
            return .kit
        }
    }

    /// A path's picture by what the file is; an app or a symbol as it is.
    private static func system(_ source: ItemIconSource) -> ItemIconSource {
        switch source {
        case .thumbnail(let path), .file(let path): FilePicture.source(path)
        case .app, .symbol: source
        }
    }

    /// The slot (RM9: the row mark's square, the page's picture column).
    static var height: CGFloat { LookLargeFilesMetrics.column }
    static var width: CGFloat { LookLargeFilesMetrics.column }
    /// An app's or the system's icon, at the row-mark size.
    static var iconSize: CGSize { CGSize(width: LookLargeFilesMetrics.logo, height: LookLargeFilesMetrics.logo) }
}
