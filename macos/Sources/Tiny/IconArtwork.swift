import AppKit

/// What a row's mark measures. An app's icon keeps its artwork, a rounded tile, in the middle of its square; a tool's logo, a symbol
/// and the loading placeholder are drawn to that same box, so every mark in a list is one size (the owner's call on 2026-11-22).
enum IconArtwork {
    /// The artwork's side against the icon's square: macOS draws the tile 14.4 pt wide in an 18 pt icon (measured on ten apps' icons).
    static let share: CGFloat = 0.8
    /// The tile's corner radius against the artwork's side.
    static let cornerShare: CGFloat = 0.225
    /// A dark tile's rim: half a point, drawn outside the artwork so the tile keeps its size.
    static let rim: CGFloat = 0.5
    /// A tile whose edge is darker than this loses its outline on the dark card and reads smaller than a bright tile of the same size.
    /// Measured: black tiles are 0.17 and under, the darkest coloured one 0.46.
    static let darkEdge = 0.25
    /// Under this much cover the edge is not a whole tile (an older icon with its own outline): it gets no rim.
    static let wholeEdge = 0.95

    /// The band just inside a tile's edge: how much of it the icon covers, and how bright the covered part is (0 to 1).
    struct Edge: Equatable {
        let coverage: Double
        let luminance: Double

        var isDarkTile: Bool { coverage >= IconArtwork.wholeEdge && luminance < IconArtwork.darkEdge }
    }

    /// The side, in pixels, of the bitmap an icon is measured on.
    static let sample = 72

    /// Reads the edge band of a square RGBA bitmap, alpha premultiplied, `side` pixels wide: from half a point to a point and a half
    /// inside the artwork on an 18 pt icon, along the middle of each of the four sides (the corners are round).
    static func edge(pixels: [UInt8], side: Int) -> Edge {
        guard side > 0, pixels.count >= side * side * 4 else { return Edge(coverage: 0, luminance: 0) }
        let scale = Double(side)
        let depth = Int((scale * (1 - Double(share)) / 2 + scale * 0.5 / 18).rounded())..<Int((scale * (1 - Double(share)) / 2 + scale * 1.5 / 18).rounded())
        let along = Int((scale * 0.28).rounded())..<Int((scale * 0.72).rounded())
        var alpha = 0.0, light = 0.0, count = 0.0
        for position in along {
            for inset in depth {
                for (x, y) in [(inset, position), (side - 1 - inset, position), (position, inset), (position, side - 1 - inset)] {
                    let at = (y * side + x) * 4
                    alpha += Double(pixels[at + 3]) / 255
                    light += (0.2126 * Double(pixels[at]) + 0.7152 * Double(pixels[at + 1]) + 0.0722 * Double(pixels[at + 2])) / 255
                    count += 1
                }
            }
        }
        guard count > 0, alpha > 0 else { return Edge(coverage: 0, luminance: 0) }
        return Edge(coverage: alpha / count, luminance: light / alpha)
    }

    /// Whether an app's icon is a whole tile with a dark edge. Safe off the main actor: it draws into its own bitmap.
    static func hasDarkTile(_ image: NSImage) -> Bool {
        guard let pixels = bitmap(image, width: sample, height: sample) else { return false }
        return edge(pixels: pixels, side: sample).isDarkTile
    }

    /// An SF Symbol whose ink is `ink` points on its longer side, as a template image; nil when the system has no such symbol.
    /// A symbol's ink is a different share of its font size from one symbol to the next, so the size is measured, once per symbol.
    @MainActor static func symbol(_ name: String, ink: CGFloat) -> NSImage? {
        let key = "\(name)|\(ink)"
        if let known = symbols[key] { return known }
        if inkShares[name] == nil { inkShares[name] = inkShare(ofSymbol: name) ?? 0 }
        guard let share = inkShares[name], share > 0, let image = configured(name, pointSize: ink / share) else { return nil }
        image.isTemplate = true
        symbols[key] = image
        return image
    }

    /// A symbol's ink, its longer side, against its font size (`terminal.fill` 1.16, `gearshape.fill` 1.01).
    static func inkShare(ofSymbol name: String) -> CGFloat? {
        configured(name, pointSize: measuredAt).flatMap(ink(of:)).map { $0 / measuredAt }
    }

    /// The longer side of what an image draws, in points: its box less the clear margin around it.
    static func ink(of image: NSImage) -> CGFloat? {
        let width = Int((image.size.width * 2).rounded(.up)), height = Int((image.size.height * 2).rounded(.up))
        guard width > 0, height > 0, let pixels = bitmap(image, width: width, height: height) else { return nil }
        var left = width, right = -1, top = height, bottom = -1
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 127 {
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
            }
        }
        guard right >= left, bottom >= top else { return nil }
        return CGFloat(max(right - left + 1, bottom - top + 1)) / 2
    }

    @MainActor private static var symbols: [String: NSImage] = [:]
    @MainActor private static var inkShares: [String: CGFloat] = [:]
    /// The font size a symbol is measured at, in points; its bitmap is twice that.
    private static let measuredAt: CGFloat = 64

    private static func configured(_ name: String, pointSize: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular, scale: .medium))
    }

    /// The image drawn into an RGBA bitmap of its own, alpha premultiplied.
    private static func bitmap(_ image: NSImage, width: Int, height: Int) -> [UInt8]? {
        var rect = CGRect(x: 0, y: 0, width: width, height: height)
        guard let drawn = image.cgImage(forProposedRect: &rect, context: nil, hints: nil), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(drawn, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }
}
