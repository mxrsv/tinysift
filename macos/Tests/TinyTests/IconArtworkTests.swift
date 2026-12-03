import AppKit

/// A row mark's measures (`IconArtwork`, the owner's call on 2026-11-22): which app icons wear the rim, and a symbol sized by its ink
/// so it is as large as the app icons beside it.
@MainActor enum IconArtworkTests {
    static func run() throws {
        try onlyAWholeDarkTileWearsTheRim()
        try aSymbolIsSizedByItsInk()
        print("PASS: 2 icon artwork checks (a rim only on a whole tile with a dark edge, a symbol's ink is the size asked for)")
    }

    /// An icon's bitmap: a tile of one colour filling `artwork` of the square, clear around it; alpha premultiplied.
    private static func icon(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255, artwork: Double = Double(IconArtwork.share)) -> [UInt8] {
        let side = IconArtwork.sample, margin = Int((Double(side) * (1 - artwork) / 2).rounded())
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let cover = { (value: UInt8) in UInt8(Int(value) * Int(alpha) / 255) }
        for y in margin..<(side - margin) {
            for x in margin..<(side - margin) {
                let at = (y * side + x) * 4
                (pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]) = (cover(red), cover(green), cover(blue), alpha)
            }
        }
        return pixels
    }

    private static func edge(_ pixels: [UInt8]) -> IconArtwork.Edge { IconArtwork.edge(pixels: pixels, side: IconArtwork.sample) }

    private static func onlyAWholeDarkTileWearsTheRim() throws {
        let black = edge(icon(red: 5, green: 5, blue: 5))
        try check(black.isDarkTile && black.coverage > 0.99 && black.luminance < 0.05, "a black tile is whole and dark")
        try check(edge(icon(red: 45, green: 45, blue: 45)).isDarkTile, "a charcoal tile (0.18) is dark")
        try check(!edge(icon(red: 31, green: 141, blue: 251)).isDarkTile, "a blue tile (0.49) keeps its own edge")
        try check(!edge(icon(red: 245, green: 245, blue: 245)).isDarkTile, "a white tile keeps its own edge")
        try check(!edge(icon(red: 5, green: 5, blue: 5, artwork: 0.6)).isDarkTile, "a dark icon that is not a whole tile gets no rim")
        let glass = edge(icon(red: 5, green: 5, blue: 5, alpha: 128))
        try check(!glass.isDarkTile && glass.luminance < 0.05, "a see-through tile is not whole, however dark")
        try check(!IconArtwork.edge(pixels: [], side: IconArtwork.sample).isDarkTile && !IconArtwork.edge(pixels: [0, 0, 0, 255], side: 0).isDarkTile,
                  "a bitmap that cannot be read is no dark tile")
    }

    private static func aSymbolIsSizedByItsInk() throws {
        for name in [AppGroup.serviceSymbol, AppGroup.neutralSymbol] {
            guard let share = IconArtwork.inkShare(ofSymbol: name) else { throw CheckFailure(message: "\(name): the symbol exists and has ink") }
            try check(share > 0.6 && share < 1.6, "\(name): the ink is near its font size, \(share)")
            for side in [CGFloat(16), 44.8] {
                guard let image = IconArtwork.symbol(name, ink: side), let ink = IconArtwork.ink(of: image) else {
                    throw CheckFailure(message: "\(name): drawn at \(side) pt")
                }
                try check(abs(ink - side) <= 0.75 && image.isTemplate, "\(name): the ink is the \(side) pt asked for, \(ink)")
                try check(IconArtwork.symbol(name, ink: side) === image, "\(name): measured and built once")
            }
        }
        try check(IconArtwork.symbol("no.such.symbol.tiny", ink: 16) == nil && IconArtwork.inkShare(ofSymbol: "no.such.symbol.tiny") == nil,
                  "a symbol the system does not have draws nothing here")
    }
}
