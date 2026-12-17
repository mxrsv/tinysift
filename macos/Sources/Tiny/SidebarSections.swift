
import AppKit
import SwiftUI

/// A sidebar row's drawing, apart from its click: the window's `SidebarRow`, and the welcome page's picture of the window.
struct SidebarRowFace: View {
    let glyph: Glyph
    let title: String
    let value: String?
    let mark: SidebarMark?
    let severity: Severity
    let selected: Bool
    /// The pointer is over the row, which lifts it (mock `.nnav:hover`).
    var hovered = false
    /// The page's tile tone (`Theme.Look.pageTile`); nil draws a plain glyph (a picture of a row with no page).
    var tone: Color?
    /// The figure reads in the critical colour (Storage's free space on a disk that is nearly full).
    var criticalValue = false
    @Environment(\.lookMaterial) private var material

    /// Mock `.nnav`, mock diff S8: an icon column at the row-mark size (15 pt until 2026-12-03), the name in the `base` step
    /// Regular (Medium picked), the figure in quiet `second`; the name keeps its room and the figure gives way; a picked row takes
    /// the neutral fill and the 2 pt bar.
    private var resultFigure: Bool { if case .result = mark { true } else { false } }

    var body: some View {
        // The mock's row radius 9 snaps to `control` (8): `Radius.controlFace` is a capsule in look v2, which the mock's row is not.
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        let quiet = material == .glass ? Theme.Look.ink2 : Theme.Look.ink3
        let state = LookPageStatus.severity(severity, "").mark
        return HStack(spacing: 8) {
            // Every row's icon is a tile in its page's tone, as System Settings' sidebar draws its items (DESIGN.md).
            Group {
                if let tone {
                    LookCategoryTile(glyph: Self.filled(glyph), size: Theme.LookSize.sidebarTile, icon: .medium, tone: tone)
                } else {
                    GlyphImage(glyph, icon: .medium, weight: selected ? .medium : .regular)
                        .foregroundStyle(selected ? Theme.Look.ink : Theme.Look.ink2)
                }
            }
            .frame(width: Theme.LookSize.sidebarTile)
            // The mock's grid gap (9) between the name and the figure, and no more.
            HStack(spacing: 0) {
                Text(title).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 4)
                HStack(spacing: Theme.Space.s1) {
                    // A reading that is not normal: its state icon in its state colour (mock `.nnav span.wn`).
                    if severity != .normal, let symbol = state.symbol {
                        Image(systemName: symbol).font(.icon(.small, .value)).foregroundStyle(state.color).accessibilityHidden(true)
                    }
                    switch mark {
                    case .running(let count): SidebarRunningMark(count: count)
                    case .result(let words): Text(words).foregroundStyle(quiet).fixedSize()
                    case .failed: SidebarFailedMark()
                    case nil: EmptyView()
                    }
                    if let value { SidebarFigure(value: value).foregroundStyle(criticalValue ? Theme.Look.critical : quiet) }
                }
                .font(.scaled(.label)).numerals().lineLimit(1).truncationMode(.tail)
                // UR-S2: Smart Clean's figure is never cut; the name gives way instead.
                .layoutPriority(resultFigure ? 2 : 0)
            }
        }
        .font(.scaled(.lead, weight: .medium))
        .padding(.horizontal, 6).frame(height: Theme.LookSize.sidebarRow)
        .foregroundStyle(selected ? Theme.Look.ink : Theme.Look.ink2)
        .background(selected ? Theme.Look.pickFill : hovered ? Theme.Look.hover(material) : .clear, in: shape)
        .contentShape(shape)
    }
}

extension SidebarRowFace {
    /// A tile draws a symbol's `.fill` form where SF Symbols has one (DESIGN.md "macOS category icons are System Settings tiles"):
    /// `internaldrive.fill`, `plus.app.fill`; `globe` and `doc.text.magnifyingglass` have none and stay as they are.
    static func filled(_ glyph: Glyph) -> Glyph {
        guard case .symbol(let name) = glyph, !name.hasSuffix(".fill") else { return glyph }
        let fill = name + ".fill"
        return NSImage(systemSymbolName: fill, accessibilityDescription: nil) == nil ? glyph : .symbol(fill)
    }
}



/// A row's figure. One that ends in `free` (Storage's `248 GB free`) gives the word up when the row has no room for it, so the number never
/// truncates and the name keeps its room.
private struct SidebarFigure: View {
    let value: String
    private static let word = " free"

    var body: some View {
        if value.hasSuffix(Self.word) {
            ViewThatFits(in: .horizontal) {
                Text(value)
                Text(value.dropLast(Self.word.count))
            }
        } else {
            Text(value)
        }
    }
}
