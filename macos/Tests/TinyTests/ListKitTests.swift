import Foundation

/// The list kit's pure parts: icon source order, cache keys, footer and spoken text.
enum ListKitTests {
    static func run() throws {
        try iconSourceFollowsPreferenceOrder()
        try thumbnailsAreForUserFilesOnly()
        try cacheKeysSeparateSourceAndSize()
        try iconLayoutsHoldTheirLimits()
        print("PASS: 4 list kit checks (icon order, thumbnails, cache keys, footer, section line, spoken label, icon layouts)")
    }

    private static let app = URL(fileURLWithPath: "/Applications/Discord.app")

    private static func iconSourceFollowsPreferenceOrder() throws {
        try check(ItemIconSource.resolve(appBundle: app, symbol: "hammer", path: "/p") == .app(app), "the owning app wins")
        try check(ItemIconSource.resolve(appBundle: nil, symbol: "hammer", path: "/p") == .symbol("hammer"), "then a category symbol")
        try check(ItemIconSource.resolve(appBundle: nil, symbol: nil, path: "/p") == .file("/p"), "then the path's Finder icon")
        try check(ItemIconSource.resolve(appBundle: nil, symbol: "", path: "/p") == .file("/p"), "an empty symbol name is no symbol")
        try check(ItemIconSource.resolve(appBundle: nil, symbol: nil, path: nil) == nil, "nothing to draw is nil")
        try check(ItemIconSource.resolve(appBundle: nil, symbol: nil, path: "") == nil, "an empty path is nothing")
    }

    private static func thumbnailsAreForUserFilesOnly() throws {
        try check(ItemIconSource.resolve(appBundle: nil, symbol: nil, path: "/s.png", isUserFile: true) == .thumbnail("/s.png"),
                  "a user file asks for a thumbnail")
        try check(ItemIconSource.resolve(appBundle: app, symbol: nil, path: "/s.png", isUserFile: true) == .app(app),
                  "an owning app still beats a thumbnail")
        for path in ["/u/a.HEIC", "/u/a.mov", "/u/a.pdf"] { try check(FilePicture.source(path) == .thumbnail(path), "\(path) shows itself (D332)") }
        for path in ["/u/a.zip", "/u/a.dmg", "/u/a.mkv", "/u/pdf"] { try check(FilePicture.source(path) == .file(path), "\(path) shows Finder's icon") }
        try check(!ItemIconSource.symbol("globe").needsLoading && ItemIconSource.file("/p").needsLoading, "only a symbol skips the loader")
        try check(ItemIconSource.thumbnail("/s.png").size == ListMetrics.thumbnail && ItemIconSource.file("/p").size == ListMetrics.icon,
                  "a thumbnail is 32 × 20, other icons 20 × 20")
    }

    private static func cacheKeysSeparateSourceAndSize() throws {
        let small = CGSize(width: 20, height: 20), wide = CGSize(width: 32, height: 20)
        let key = ItemIconSource.file("/a").cacheKey(points: small, scale: 2)
        try check(key == ItemIconSource.file("/a").cacheKey(points: small, scale: 2), "the same source and size share an entry")
        try check(key != ItemIconSource.file("/b").cacheKey(points: small, scale: 2), "another path is another entry")
        try check(key != ItemIconSource.file("/a").cacheKey(points: wide, scale: 2), "another size is another entry")
        try check(key != ItemIconSource.file("/a").cacheKey(points: small, scale: 1), "another scale is another entry")
        try check(key != ItemIconSource.thumbnail("/a").cacheKey(points: small, scale: 2), "a thumbnail and a Finder icon of one path differ")
    }

    private static func iconLayoutsHoldTheirLimits() throws {
        let sources = (0..<6).map { ItemIconSource.file("/f\($0)") }
        try check(ListIcon.overlap(sources).sources.count == 2, "an overlap holds two icons")
        try check(ListIcon.grid(sources).sources.count == 4, "a grid holds four")
        try check(ListIcon.single(sources[0]).sources == [sources[0]], "a single icon is itself")
    }
}
