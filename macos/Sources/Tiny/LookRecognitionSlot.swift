// What a Large Files row draws for its item (LV-L7, V29, V30; BM5): a video its frame with its length, an installer the icon of the app
// it installs, every other file or folder the icon the system draws for it, so a folder looks as it does in Finder.

enum LookRecognitionSlot {
    /// What the slot draws.
    enum Picture: Equatable {
        /// A video's frame, with its length when known.
        case frame(ItemIconSource, length: String?)
        /// An app's icon: the app an installer installs.
        case app(ItemIconSource)
        /// The icon the system draws for the path, or a symbol where there is no path.
        case system(ItemIconSource)
        /// A picture with the owning app's icon at its lower right (group 5).
        case marked(ItemIconSource, owner: ItemIconSource)
        /// A layout Large Files does not draw (two overlapping icons, a grid): the row kit's own.
        case kit
        case none
    }

    /// LV-L7's rule: a video's frame stays a frame; any other preview becomes the system's icon for its path, so no row draws a picture
    /// or a kind glyph the system icon already says.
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

    /// A thumbnail's path drawn as the system draws it; an app, a file icon or a symbol as it is.
    private static func system(_ source: ItemIconSource) -> ItemIconSource {
        if case .thumbnail(let path) = source { return .file(path) }
        return source
    }
}
