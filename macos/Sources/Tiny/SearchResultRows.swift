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
    /// How much larger it is drawn on the board's own field in a larger window.
    var growth: CGFloat = 1

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row * growth)
        Text(verbatim: key).font(.scaled(.caption, by: growth)).foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 5 * growth).frame(minWidth: 20 * growth, minHeight: 20 * growth)
            .background(Theme.Soft.quiet, in: shape).overlay(shape.strokeBorder(Theme.Hairline.border))
            .accessibilityHidden(true)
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
