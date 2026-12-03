import SwiftUI

/// The TinySift mark drawn as a vector at any size. The app icon keeps a transparent margin and
/// shadow, which shrinks the tile to ~80% in the sidebar; this fills its frame instead. The sidebar
/// is neutral, so the tile inverts the surface (light tile on dark, dark tile on light) instead of
/// using the brand blue of the app icon.
struct LogoMark: View {
    /// The rounded corner block and the grain above it, in a 1024-unit tile, before the -45° turn.
    nonisolated static func shapes() -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 354, y: 280))
        p.addLine(to: CGPoint(x: 464, y: 280))
        p.addQuadCurve(to: CGPoint(x: 530, y: 346), control: CGPoint(x: 530, y: 280))
        p.addLine(to: CGPoint(x: 530, y: 424))
        p.addQuadCurve(to: CGPoint(x: 600, y: 494), control: CGPoint(x: 530, y: 494))
        p.addLine(to: CGPoint(x: 684, y: 494))
        p.addQuadCurve(to: CGPoint(x: 750, y: 560), control: CGPoint(x: 750, y: 494))
        p.addLine(to: CGPoint(x: 750, y: 674))
        p.addQuadCurve(to: CGPoint(x: 680, y: 744), control: CGPoint(x: 750, y: 744))
        p.addLine(to: CGPoint(x: 354, y: 744))
        p.addQuadCurve(to: CGPoint(x: 280, y: 670), control: CGPoint(x: 280, y: 744))
        p.addLine(to: CGPoint(x: 280, y: 354))
        p.addQuadCurve(to: CGPoint(x: 354, y: 280), control: CGPoint(x: 280, y: 280))
        p.closeSubpath()
        p.addRoundedRect(in: CGRect(x: 606, y: 272, width: 148, height: 148), cornerSize: CGSize(width: 43, height: 43))
        return p
    }

    /// The tile the mark sits on, at `side` points: 230-unit corners on the 1024-unit square. The status item cuts the mark
    /// out of the same tile (`MenuBarGlyph`), so the two logos are one.
    nonisolated static func tile(side: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: 230 * side / 1024, style: .continuous)
    }

    /// The mark after its turn, fitted to a tile of `side` points.
    nonisolated static func mark(side: CGFloat) -> Path {
        let turn = CGAffineTransform(translationX: 512, y: 512).rotated(by: -.pi / 4).translatedBy(x: -512, y: -512)
        return shapes().applying(turn).applying(CGAffineTransform(scaleX: side / 1024, y: side / 1024))
    }

    var body: some View {
        Canvas { ctx, size in
            let tile = Self.tile(side: size.width)
            ctx.fill(tile, with: .linearGradient(Gradient(colors: [Theme.logoTileTop, Theme.logoTileBottom]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            ctx.fill(Self.mark(side: size.width), with: .color(Theme.logoInk))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
