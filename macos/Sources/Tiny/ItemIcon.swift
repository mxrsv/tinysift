import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// An image crossing from a background task to the main actor. AppKit images are not `Sendable`, but this one is
/// created, sized and never mutated again before it is handed over.
struct LoadedIcon: @unchecked Sendable {
    let image: NSImage
    /// An app's icon is a whole tile with a dark edge (`IconArtwork.hasDarkTile`), measured as it loads.
    var darkTile = false
    /// A picture of the file's content, not an icon standing for it.
    var preview = false
    /// The file is only in iCloud: its icon stands in until it is downloaded, so the answer is not kept.
    var standsIn = false
}

/// Loads row icons on demand and keeps them in an `NSCache` keyed by source and size. Nothing loads until a row asks,
/// and a row only asks while it is on screen (`ItemIcon` cancels its task when it leaves), so a long list costs what
/// its visible rows cost. All disk and Quick Look work runs off the main actor.
@MainActor
final class ItemIconLoader {
    static let shared = ItemIconLoader()

    /// A row that scrolls past in under this long never starts a load: a fast flick stays cheap.
    private static let settle = Duration.milliseconds(60)
    private let cache = NSCache<NSString, NSImage>()
    /// The cache keys of the app icons whose tile is dark. Kept when the cache drops an image: the answer does not change.
    private var darkTiles: Set<String> = []
    /// The cache keys whose image is a Quick Look picture; a thumbnail with none here fell back to Finder's icon.
    private var previews: Set<String> = []

    init(limit: Int = 600) { cache.countLimit = limit }

    func cached(_ source: ItemIconSource, points: CGSize, scale: CGFloat) -> NSImage? {
        cache.object(forKey: source.cacheKey(points: points, scale: scale) as NSString)
    }

    /// Whether a loaded app icon is a dark tile; false until it has loaded.
    func hasDarkTile(_ source: ItemIconSource, points: CGSize, scale: CGFloat) -> Bool {
        darkTiles.contains(source.cacheKey(points: points, scale: scale))
    }

    /// Whether a loaded thumbnail is the file's own picture, not the icon it fell back to.
    func isPreview(_ source: ItemIconSource, points: CGSize, scale: CGFloat) -> Bool {
        previews.contains(source.cacheKey(points: points, scale: scale))
    }

    /// The icon for `source`, from the cache or loaded; nil when the task is cancelled first or nothing could be read.
    func load(_ source: ItemIconSource, points: CGSize, scale: CGFloat) async -> NSImage? {
        if let hit = cached(source, points: points, scale: scale) { return hit }
        try? await Task.sleep(for: Self.settle)
        guard !Task.isCancelled else { return nil }
        // A detached task does not hear its caller's cancellation: without passing it on, a row that left would still have its picture drawn.
        let reading = Task.detached(priority: .utility) { await Self.read(source, points: points, scale: scale) }
        let loaded = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
        guard let image = loaded?.image, !Task.isCancelled else { return nil }
        let key = source.cacheKey(points: points, scale: scale)
        if loaded?.standsIn == true {
            previews.remove(key)
            return image
        }
        cache.setObject(image, forKey: key as NSString)
        if loaded?.darkTile == true { darkTiles.insert(key) }
        if loaded?.preview == true { previews.insert(key) } else { previews.remove(key) }
        return image
    }

    /// Runs off the main actor: a Finder icon is a disk lookup, a thumbnail a Quick Look render.
    private nonisolated static func read(_ source: ItemIconSource, points: CGSize, scale: CGFloat) async -> LoadedIcon? {
        guard !Task.isCancelled else { return nil }
        switch source {
        case .symbol: return nil
        // A bundle that is gone (deleted while running, an unmounted disk image) would read as Finder's blank document icon.
        case .app(let url): return FileManager.default.fileExists(atPath: url.path) ? finderIcon(url.path, points: points, measuresTile: true) : nil
        case .file(let path): return finderIcon(path, points: points)
        case .thumbnail(let path):
            // Drawing a file whose content is only in iCloud would make macOS download it.
            let dataless = CleanReviewIcon.isDataless(path)
            if !dataless, let image = await thumbnail(path, points: points, scale: scale) { return image }
            guard !Task.isCancelled else { return nil }
            // Quick Look has no preview for this file: its Finder icon, square, says what kind it is.
            let side = min(points.width, points.height)
            var icon = finderIcon(path, points: CGSize(width: side, height: side))
            icon.standsIn = dataless
            return icon
        }
    }

    private nonisolated static func finderIcon(_ path: String, points: CGSize, measuresTile: Bool = false) -> LoadedIcon {
        let image = NSWorkspace.shared.icon(forFile: path)
        image.size = points
        return LoadedIcon(image: image, darkTile: measuresTile && IconArtwork.hasDarkTile(image))
    }

    private nonisolated static func thumbnail(_ path: String, points: CGSize, scale: CGFloat) async -> LoadedIcon? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: path), size: points, scale: scale,
                                                   representationTypes: .thumbnail)
        let cancel = ThumbnailCancel(request: request)
        let representation = try? await withTaskCancellationHandler {
            try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        } onCancel: { cancel.run() }
        guard let cgImage = representation?.cgImage else { return nil }
        // The picture's own shape: Quick Look fits it inside `points`, and drawing it at `points` would stretch it.
        return LoadedIcon(image: NSImage(cgImage: cgImage, size: CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)),
                          preview: true)
    }
}

/// Stops a Quick Look request whose row left the screen.
private struct ThumbnailCancel: @unchecked Sendable {
    let request: QLThumbnailGenerator.Request
    func run() { QLThumbnailGenerator.shared.cancel(request) }
}

/// One decorative icon. A symbol draws at once; the others show a quiet placeholder until the loader has the image.
struct ItemIcon: View {
    let source: ItemIconSource
    /// Defaults to the source's own size (20 pt square, 32 × 20 for a thumbnail).
    var size: CGSize?
    /// The icon is a mark in a row of app icons (`StatsRowIconView`): its placeholder and its missing-app tile take the box of an
    /// app icon's artwork, and a dark tile wears its rim.
    var rowMark = false
    /// A preview shows whole, in its own shape inside the box (`FilePictureView`); otherwise it fills the box and is cut to it.
    var whole = false
    /// A preview fills the box to its edges, with no corners or rim of its own: what it stands on cuts it.
    var flush = false
    @Environment(\.displayScale) private var scale
    @State private var image: NSImage?
    @State private var darkTile = false
    @State private var preview = false
    /// The app’s icon could not be read: the row draws `genericAppIcon`, never a blank.
    @State private var missing = false

    private var points: CGSize { size ?? source.size }
    private var corner: CGFloat { flush ? 0 : min(points.height / 4, 5) }
    private var art: CGFloat { points.height * IconArtwork.share }

    var body: some View {
        content.frame(width: points.width, height: points.height)
            .task(id: source.cacheKey(points: points, scale: scale)) {
                missing = false
                darkTile = false
                guard source.needsLoading else { return }
                image = ItemIconLoader.shared.cached(source, points: points, scale: scale)
                if image == nil { image = await ItemIconLoader.shared.load(source, points: points, scale: scale) }
                preview = image != nil && ItemIconLoader.shared.isPreview(source, points: points, scale: scale)
                darkTile = rowMark && image != nil && ItemIconLoader.shared.hasDarkTile(source, points: points, scale: scale)
                missing = image == nil && !Task.isCancelled
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        switch source {
        case .symbol(let name): glyph(name, in: shape, side: points.height)
        // An app whose icon cannot be read draws macOS's own generic app icon, as Finder does: the `app` glyph on a quiet tile read as an
        // unticked tick box beside the sheets' real tick boxes (detail review 2026-12-19).
        case .app where missing:
            Image(nsImage: Self.genericAppIcon).resizable().interpolation(.high).scaledToFit()
                .frame(width: rowMark ? art : nil, height: rowMark ? art : nil)
        case .thumbnail:
            if let image, !preview {
                // Flush, the icon that stands in is as large as the icon of a file with no picture, not as the box.
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .frame(maxHeight: flush ? BoardLayout.FindSpace.icon : nil)
            } else if let image, whole {
                let edge = RoundedRectangle(cornerRadius: Theme.Radius.swatch, style: .continuous)
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                    .clipShape(edge).overlay(edge.strokeBorder(Theme.Hairline.border))
            } else if let image {
                Image(nsImage: image).resizable().scaledToFill().frame(width: points.width, height: points.height)
                    .clipShape(shape).overlay { if !flush { shape.strokeBorder(Theme.Hairline.border) } }
            } else {
                shape.fill(Theme.Soft.quiet).frame(width: whole ? points.height : nil)
            }
        case .app, .file:
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().overlay { if darkTile { IconTileRim(art: art) } }
            } else {
                placeholder
            }
        }
    }

    /// The quiet shape an icon holds while it loads: the tile of an app icon's artwork for a row mark, the whole square otherwise.
    private var placeholder: some View {
        let tile = rowMark ? IconTileRim.tile(art: art, grownBy: 0) : RoundedRectangle(cornerRadius: corner, style: .continuous)
        return tile.fill(Theme.Soft.quiet).frame(width: rowMark ? art : nil, height: rowMark ? art : nil)
    }

    /// Quiet: a grey glyph on a soft tile, so only real app icons and thumbnails carry colour.
    private func glyph(_ name: String, in shape: RoundedRectangle, side: CGFloat) -> some View {
        shape.fill(Theme.Soft.quiet).overlay {
            Image(systemName: name).font(.fitted(side * 0.5, weight: .medium)).foregroundStyle(Theme.textSecondary)
        }
    }

    /// An app whose bundle cannot be read, where a symbol stands (the Startup disk sheet's rows): the same glyph an app update with no
    /// known path draws.
    static let missingAppSymbol = "app"

    /// macOS's generic application icon, which Finder shows for an app it cannot read.
    @MainActor static var genericAppIcon: NSImage { NSWorkspace.shared.icon(for: .applicationBundle) }
}

/// The rim of an app icon whose tile is dark: a hairline just outside the artwork, so a black tile keeps its outline and its size on
/// the dark card. A bright tile has none; its own edge shows.
struct IconTileRim: View {
    /// The side of the icon's artwork.
    let art: CGFloat

    var body: some View {
        let side = art + 2 * IconArtwork.rim
        Self.tile(art: art, grownBy: IconArtwork.rim).strokeBorder(Theme.Look.tileRim, lineWidth: IconArtwork.rim).frame(width: side, height: side)
    }

    /// The artwork's rounded tile, grown outward by `grownBy` points.
    static func tile(art: CGFloat, grownBy: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: art * IconArtwork.cornerShare + grownBy, style: .continuous)
    }
}

/// A row's whole icon area: one icon, two overlapping, or a 2 x 2 strip.
struct ListIconView: View {
    let icon: ListIcon

    /// Width of the area; a thumbnail row is wider than a square-icon row.
    static func width(of icon: ListIcon) -> CGFloat {
        icon.layout == .timed ? ListMetrics.video.width
            : icon.layout == .single || icon.layout == .marked
                ? (icon.sources.first?.size.width ?? ListMetrics.icon.width) : ListMetrics.icon.width
    }

    var body: some View {
        switch icon.layout {
        case .single:
            if let source = icon.sources.first { ItemIcon(source: source) }
        case .overlap:
            let tiny = CGSize(width: 14, height: 14)
            ZStack(alignment: .topLeading) {
                ForEach(Array(icon.sources.enumerated()), id: \.offset) { index, source in
                    ItemIcon(source: source, size: tiny).offset(x: CGFloat(index) * 6, y: CGFloat(index) * 6)
                }
            }.frame(width: ListMetrics.icon.width, height: ListMetrics.icon.height, alignment: .topLeading)
        case .marked:
            ZStack(alignment: .bottomTrailing) {
                if let picture = icon.sources.first { ItemIcon(source: picture) }
                if let mark = icon.sources.last, icon.sources.count > 1 { ItemIcon(source: mark, size: CGSize(width: 14, height: 14)).offset(x: 4, y: 4) }
            }
        case .timed:
            if let frame = icon.sources.first {
                ItemIcon(source: frame, size: ListMetrics.video).overlay(alignment: .bottomTrailing) {
                    if let length = icon.caption { LengthPill(text: length) }
                }
            }
        case .grid:
            let tile = CGSize(width: 9, height: 9)
            let columns = [GridItem(.fixed(tile.width), spacing: 2), GridItem(.fixed(tile.width), spacing: 2)]
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(icon.sources.enumerated()), id: \.offset) { _, source in ItemIcon(source: source, size: tile) }
            }.frame(width: ListMetrics.icon.width, height: ListMetrics.icon.height)
        }
    }
}

/// A video's length over its frame: white on a dark pill, whatever the frame shows.
struct LengthPill: View {
    let text: String
    /// Over a Review row's 32 by 20 pt frame the pill is sized with the frame; elsewhere it is a `micro` label.
    var compact = false

    var body: some View {
        Text(verbatim: text).font(compact ? .fitted(CleanReviewIcon.videoSize.height * 0.35, weight: .semibold) : .scaled(.micro, weight: .semibold)).numerals().foregroundStyle(.white)
            .padding(.horizontal, Theme.Space.s1).background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 3))
            .padding(Theme.Space.s1)
    }
}
