import Foundation

/// Where a row's icon comes from. Icons say what or whose, never status (FX11).
enum ItemIconSource: Hashable, Sendable {
    /// The owning app's own icon, from its bundle.
    case app(URL)
    /// An SF Symbol standing for a category (package cache, build output, logs).
    case symbol(String)
    /// The path's Finder icon.
    case file(String)
    /// A real preview of a user's file, from Quick Look.
    case thumbnail(String)

    /// An app bundle's icon by its path. The directory hint keeps URL from checking the disk, which matters on per-sample paths.
    static func app(bundlePath: String) -> ItemIconSource { .app(URL(filePath: bundlePath, directoryHint: .isDirectory)) }

    /// The first source that applies: the owning app, a category symbol, the path's Finder icon, then a thumbnail for
    /// a user file. A thumbnail is only asked for on a path the user owns, so a cache folder never reaches Quick Look.
    static func resolve(appBundle: URL?, symbol: String?, path: String?, isUserFile: Bool = false) -> ItemIconSource? {
        if let appBundle { return .app(appBundle) }
        if let symbol, !symbol.isEmpty { return .symbol(symbol) }
        guard let path, !path.isEmpty else { return nil }
        return isUserFile ? .thumbnail(path) : .file(path)
    }

    /// Only these sources read the disk, so only they go through the loader and its cache.
    var needsLoading: Bool {
        if case .symbol = self { false } else { true }
    }

    /// A thumbnail is wide like a screenshot; every other icon is square.
    var size: CGSize {
        if case .thumbnail = self { ListMetrics.thumbnail } else { ListMetrics.icon }
    }

    /// One cache entry per source and rendered size: the same file at 20 pt and at 32 pt are different images.
    func cacheKey(points: CGSize, scale: CGFloat) -> String {
        let kind: String, id: String
        switch self {
        case .app(let url): (kind, id) = ("app", url.path)
        case .symbol(let name): (kind, id) = ("symbol", name)
        case .file(let path): (kind, id) = ("file", path)
        case .thumbnail(let path): (kind, id) = ("thumbnail", path)
        }
        return "\(kind)|\(id)|\(Int(points.width))x\(Int(points.height))@\(Int(scale))"
    }
}

/// How many icons a row's icon area holds and how they sit.
struct ListIcon: Hashable, Sendable {
    enum Layout: Hashable, Sendable {
        /// One icon.
        case single
        /// Two icons, the second overlapping the first (an app family sharing one row).
        case overlap
        /// A 2 x 2 strip of tiny previews, for a row that stands for many files.
        case grid
        /// A picture with the owning app's icon as a small mark at its corner (app-managed data, RW1).
        case marked
        /// A video frame with its length in a pill at the corner (a Copies row, RW1).
        case timed
    }

    let sources: [ItemIconSource]
    let layout: Layout
    /// The pill's text for `.timed`: "19:55".
    var caption: String?

    static func single(_ source: ItemIconSource) -> ListIcon { ListIcon(sources: [source], layout: .single) }
    static func overlap(_ sources: [ItemIconSource]) -> ListIcon { ListIcon(sources: Array(sources.prefix(2)), layout: .overlap) }
    static func grid(_ sources: [ItemIconSource]) -> ListIcon { ListIcon(sources: Array(sources.prefix(4)), layout: .grid) }
    static func marked(_ picture: ItemIconSource, app: ItemIconSource) -> ListIcon { ListIcon(sources: [picture, app], layout: .marked) }
    static func timed(_ frame: ItemIconSource, length: String) -> ListIcon { ListIcon(sources: [frame], layout: .timed, caption: length) }
}

enum ListMetrics {
    static let icon = CGSize(width: 20, height: 20)
    static let thumbnail = CGSize(width: 32, height: 20)
    /// A video frame (16:9) with room for its length.
    static let video = CGSize(width: 44, height: 25)
    static let check: CGFloat = 18
}

/// A checkbox state; whether it can be changed is separate.
enum ListCheck: Sendable {
    case on, off, mixed
}

