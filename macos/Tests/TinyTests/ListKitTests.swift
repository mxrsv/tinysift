import Foundation

/// The list kit's pure parts: icon source order, cache keys, footer and spoken text.
enum ListKitTests {
    static func run() throws {
        try iconSourceFollowsPreferenceOrder()
        try thumbnailsAreForUserFilesOnly()
        try cacheKeysSeparateSourceAndSize()
        try footerSaysCountAndTotal()
        try sectionDetailSkipsMissingParts()
        try spokenLabelCombinesEverything()
        try iconLayoutsHoldTheirLimits()
        print("PASS: 7 list kit checks (icon order, thumbnails, cache keys, footer, section line, spoken label, icon layouts)")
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

    private static func footerSaysCountAndTotal() throws {
        let gb = ResourceFormat.fileBytes(46_950_000_000), mb = ResourceFormat.fileBytes(312_000_000)
        try check(ListText.footer(selected: 16, of: 16, bytes: 46_950_000_000, approximate: true) == "16 items · about \(gb)", "all ticked, estimated")
        try check(ListText.footer(selected: 3, of: 41, bytes: 312_000_000) == "3 of 41 · \(mb)", "some ticked")
        try check(ListText.footer(selected: 1, of: 1, bytes: 312_000_000) == "1 item · \(mb)", "one item is singular")
    }

    private static func sectionDetailSkipsMissingParts() throws {
        try check(ListText.detail(route: "Deleted for good", folder: "~/Library/Logs") == "Deleted for good · ~/Library/Logs", "both parts")
        try check(ListText.detail(route: nil, folder: "~/Desktop") == "~/Desktop", "folder only")
        try check(ListText.detail(route: "", folder: nil).isEmpty, "nothing says nothing")
    }

    private static func spokenLabelCombinesEverything() throws {
        let label = ListText.spoken(name: "Application Support", note: nil, value: "820 MB", kept: true, check: .off)
        try check(label == "Application Support, 820 MB, kept, never moved, not checked", "name, value, kept, checkbox")
        try check(ListText.spoken(name: "Caches", note: "ChatGPT", value: "1 GB", kept: false, check: .on) == "Caches, ChatGPT, 1 GB, checked", "note and ticked")
        try check(ListText.spoken(name: "Caches", note: nil, value: nil, kept: false, check: .mixed) == "Caches, partly checked", "mixed")
        try check(ListText.spoken(name: "Caches", note: "", value: "", kept: false, check: nil) == "Caches", "no checkbox, nothing to add")
    }

    private static func iconLayoutsHoldTheirLimits() throws {
        let sources = (0..<6).map { ItemIconSource.file("/f\($0)") }
        try check(ListIcon.overlap(sources).sources.count == 2, "an overlap holds two icons")
        try check(ListIcon.grid(sources).sources.count == 4, "a grid holds four")
        try check(ListIcon.single(sources[0]).sources == [sources[0]], "a single icon is itself")
    }
}
