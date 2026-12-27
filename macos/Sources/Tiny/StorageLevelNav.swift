
import AppKit
import SwiftUI
import TinyEngine

/// A macOS category's icon as System Settings › Storage draws it (A10, DESIGN.md "macOS category icons are System Settings tiles"): a white
/// `.fill` symbol on a grey rounded tile at the row-mark size. The tile is the one permanent box the rulebook allows here.
struct LookCategoryTile: View {
    let mark: Glyph
    var size = Theme.LookSize.rowMark
    /// A larger tile (Storage's first-run intro, A17) takes a larger glyph and corner.
    var glyph: TypeScale.Icon = .small
    var radius = Theme.Radius.row
    /// A page's identity tone in place of the grey: the sidebar's CLEAN rows, as
    /// System Settings' own sidebar tiles each item in its colour.
    var tone: Color?

    init(symbol: String, size: CGFloat = Theme.LookSize.rowMark, glyph: TypeScale.Icon = .small, radius: CGFloat = Theme.Radius.row,
         tone: Color? = nil) {
        self.init(glyph: .symbol(symbol), size: size, icon: glyph, radius: radius, tone: tone)
    }

    /// A glyph that is not an SF Symbol (Smart Clean's broom).
    init(glyph mark: Glyph, size: CGFloat = Theme.LookSize.rowMark, icon: TypeScale.Icon = .small, radius: CGFloat = Theme.Radius.row,
         tone: Color? = nil) {
        self.mark = mark
        self.size = size
        self.glyph = icon
        self.radius = radius
        self.tone = tone
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        GlyphImage(mark, icon: glyph, weight: .semibold).foregroundStyle(Theme.Look.onFill)
            .frame(width: size, height: size)
            .background {
                // One style for every tile (owner 2026-12-08): the tone at the top, 28% black at the foot, a 1 pt white highlight on the top edge.
                let base = tone ?? Theme.Look.tileNeutral
                shape.fill(base)
                    .overlay(LinearGradient(colors: [.clear, Theme.Look.tileFootShade], startPoint: .top, endPoint: .bottom), in: shape)
                    .overlay {
                        shape.strokeBorder(LinearGradient(colors: [Theme.Look.tileHighlight, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.2)),
                                           lineWidth: 1)
                    }
            }
            .accessibilityHidden(true)
    }
}

