import SwiftUI

/// The pieces a search result is drawn from (SR1, mock `search.html`): a group header, a row, and the key caps that name a key.
struct SearchGroupHeader: View {
    let title: String

    var body: some View {
        Text(verbatim: title).font(.scaled(.caption, weight: .semibold)).foregroundStyle(Theme.textMuted)
            .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, Theme.Space.s1)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
    }
}

/// A key written as a small cap: `↵`, `⌘`, `K`.
struct SearchKeyCap: View {
    let key: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
        Text(verbatim: key).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
            .background(Theme.Soft.quiet, in: shape).overlay(shape.strokeBorder(Theme.Hairline.border))
            .accessibilityHidden(true)
    }
}

/// The mark in front of a result: a page wears its System Settings tile in the page's tone (DESIGN.md "Sidebar rows lead with a deep
/// System Settings tile"), an app its own icon, a tool its logo, a process or a port a filled symbol with no tile.
struct SearchResultMark: View {
    let mark: SearchMark
    var size = Theme.LookSize.searchMark

    var body: some View {
        switch mark {
        case .tool(let tool): StatsRowIconView(icon: .tool(tool), size: size)
        case .process: StatsRowIconView(icon: .item(.symbol("cpu.fill")), size: size)
        case .app(let path): StatsRowIconView(icon: .item(.app(bundlePath: path)), size: size)
        case .port: StatsRowIconView(icon: .item(.symbol("arrow.up.arrow.down")), size: size)
        case .settings(let section): StatsRowIconView(icon: .item(.symbol(section.symbol)), size: size)
        case .command(let glyph): LookCategoryTile(glyph: glyph, size: size, icon: .medium)
        case .page(let screen):
            LookCategoryTile(glyph: SidebarRowFace.filled(screen.glyph), size: size, icon: .medium, tone: Theme.Look.pageTile(screen))
        }
    }
}

/// `text` with the part the query matched drawn bold in `matched`, the rest in `base`.
struct SearchHighlight {
    static func attributed(_ text: String, query: String, step: TypeScale.Step, weight: TypeScale.Weight = .text, base: Color, matched: Color) -> AttributedString {
        var result = AttributedString(text)
        result.font = .scaled(step, weight)
        result.foregroundColor = base
        for range in SearchIndex.matchRanges(in: text, query: query) {
            let start = result.index(result.startIndex, offsetByCharacters: text.distance(from: text.startIndex, to: range.lowerBound))
            let end = result.index(start, offsetByCharacters: text.distance(from: range.lowerBound, to: range.upperBound))
            result[start..<end].font = .scaled(step, .title)
            result[start..<end].foregroundColor = matched
        }
        return result
    }
}

/// One result: mark, title, a muted line (`PID 59953`, a port's owner), the reading at the end, and `↵` on the chosen one.
struct SearchResultRow: View {
    let item: SearchItem
    let query: String
    let selected: Bool
    let choose: () -> Void
    let point: () -> Void

    /// Muted grey falls under 4.5:1 on the selection fill, so the selected row lifts its detail and value one step.
    private var quiet: Color { selected ? Theme.textSecondary : Theme.textMuted }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        HStack(spacing: 10) {
            SearchResultMark(mark: item.mark).frame(width: Theme.LookSize.searchMark)
            // A page's line is a sentence, so every row puts its detail under its title (D284).
            VStack(alignment: .leading, spacing: 1) {
                Text(SearchHighlight.attributed(item.title, query: query, step: .body, base: Theme.text, matched: Theme.text))
                    .lineLimit(1).truncationMode(.tail).mayCutOff()
                if let detail = item.detail {
                    Text(SearchHighlight.attributed(detail, query: query, step: .caption, base: quiet, matched: Theme.text))
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
            if let value = item.value {
                Text(verbatim: value).font(.scaled(.caption)).monospacedDigit().foregroundStyle(quiet).lineLimit(1)
            }
            if selected { SearchKeyCap(key: "↵") }
        }
        .padding(.horizontal, 10).frame(height: Theme.LookSize.searchRow)
        .background(selected ? Theme.Selection.pickRow : .clear, in: shape)
        .padding(.horizontal, Theme.Space.s2)
        .contentShape(shape).handCursor()
        .onTapGesture(perform: choose)
        .onContinuousHover { phase in if case .active = phase { point() } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([item.title, item.detail, item.value].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, choose)
    }
}
