// What a Large Files row draws for its item (LV-L7, V29, V30; BM5): a video its frame with its length, an installer the icon of the app
// it installs, a photo or a PDF itself (`FilePicture`, D333), every other file or folder the icon the system draws for it, so a folder
// looks as it does in Finder.

enum LookRecognitionSlot {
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
}
