import SwiftUI
import TinyEngine

/// The search's blocks on the popover's grid (`PopoverLayout`): the picked app's card, the matches' list card and its rows.
@MainActor enum PopoverMetrics {
    static let gap = PopoverLayout.gap
    /// Inside a card.
    static let heroVertical = PopoverLayout.cardPad
    static let heroSide = PopoverLayout.cardPad
    /// A list's title row, a row, its logo, a bar's thickness and a name's least width beside the action row's buttons.
    static let listTitle = Theme.LookSize.control
    static let row = PopoverLayout.row
    static let logo = PopoverLayout.logo
    static let bar = PopoverLayout.stripBar
    static let barWidth = PopoverLayout.memoryColumn
    static let actionRow = PopoverLayout.row + Theme.Space.s1
    static let inset = PopoverLayout.tableSide
    static let columnGap = PopoverLayout.columnGap
    /// The quiet buttons of the action row.
    static let control = Theme.LookSize.smallControl
}

/// The search's list (QS-U05): the title and what the figures are, then whole rows that scroll inside the card, which keeps the
/// height the card above leaves; the action row stays under them.
struct PopoverListCard<Rows: View, Action: View>: View {
    let title: String
    var caption: String?
    /// How many rows the list holds: the scroll area shows as many whole rows as fit.
    let count: Int
    /// Starts scrolled to the end (a scene of a scrolled list).
    var scrolledToEnd = false
    /// Names over the rows' figure columns, each as wide as its column (the search's `CPU` and `Memory`, QS-U05).
    var columns: [PopoverListColumn] = []
    /// The row to bring into view, by the id its row carries: the search's pick the keys moved, a page's picked row. It is brought
    /// into view again whenever fewer whole rows fit, so the action row that names a pick never hides that pick's row.
    var reveal: AnyHashable?
    @ViewBuilder var rows: Rows
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                Text(title).font(.scaled(.heading, weight: .medium)).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let caption { Text(caption).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink3).lineLimit(1) }
                if !columns.isEmpty {
                    HStack(spacing: PopoverMetrics.columnGap) {
                        ForEach(columns, id: \.title) { column in
                            Text(column.title).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                                .frame(width: column.width, alignment: .trailing)
                        }
                    }
                    // The rows' own trailing edge, so each name ends where its figures do.
                    .padding(.trailing, -Theme.Space.s1)
                }
            }
            .padding(.horizontal, Theme.Space.s3 + PopoverMetrics.inset).frame(height: PopoverMetrics.listTitle)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.hairline).frame(height: 1).padding(.horizontal, PopoverMetrics.inset) }
            GeometryReader { space in
                let whole = max(1, (space.size.height / PopoverMetrics.row).rounded(.down))
                let height = min(CGFloat(count), whole) * PopoverMetrics.row
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        LazyVStack(spacing: 0) { rows }.padding(.horizontal, PopoverMetrics.inset)
                    }
                    .scrollIndicators(.automatic)
                    .defaultScrollAnchor(scrolledToEnd ? .bottom : .top)
                    .frame(height: count > 0 ? height : space.size.height, alignment: .top)
                    .onChange(of: PopoverReveal(id: reveal, rows: whole), initial: true) { _, now in
                        if let id = now.id { proxy.scrollTo(id) }
                    }
                }
            }
            .padding(.top, Theme.Space.s1)
            action
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// What brings `PopoverListCard.reveal` into view: a new row to reveal, or a new count of whole rows that fit.
private struct PopoverReveal: Equatable {
    let id: AnyHashable?
    let rows: CGFloat
}

/// A name over a figure column of a list (`PopoverListCard.columns`).
struct PopoverListColumn: Equatable {
    let title: String
    let width: CGFloat
}

/// A search result's row (QS-U05): the app's real icon, its name and its two figures; `pick-row` when picked, `hover`
/// under the pointer.
struct PopoverAppRow: View {
    let icon: StatsRowIcon
    let name: String
    /// The text a search matched: that part of the name is drawn bold (QS-U05).
    var match = ""
    var figure: String?
    /// A second figure after the first, in its own column: a search result's memory beside its CPU (QS-U05).
    var second: PopoverRowFigure?
    var picked = false
    let label: String
    /// A double-click: the row in the window, as the window's table opens a row `[I 9]`.
    var open: (() -> Void)?
    let click: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: PopoverMetrics.columnGap) {
            StatsRowIconView(icon: icon, size: PopoverMetrics.logo)
            // An app's or a process's name: the Mac's, not the app's to choose.
            Text(Self.title(name, match: match)).font(.scaled(.body, weight: .medium)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(Theme.Look.ink).mayCutOff()
            Spacer(minLength: Theme.Space.s2)
            if let figure {
                Text(figure).font(.scaled(.body, weight: .medium)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(Theme.Look.ink)
                    .frame(minWidth: LookTableLayout.figureWidth, alignment: .trailing)
                    .contentTransition(.numericText())
            }
            if let second {
                Text(second.text).font(.scaled(.body, weight: .medium)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(Theme.Look.ink)
                    .frame(minWidth: second.width, alignment: .trailing)
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: PopoverMetrics.row)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.row)
            if picked {
                shape.fill(LinearGradient(colors: Theme.Look.popoverPickRow, startPoint: .leading, endPoint: .trailing))
            } else if hovering {
                shape.fill(Theme.Look.hover)
            }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityAddTraits(picked ? [.isSelected] : [])
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.row, onDoubleClick: open, action: click))
    }

    /// The name, with the stretches `match` finds in it bold, as the window's search draws a result.
    static func title(_ name: String, match: String) -> AttributedString {
        var title = AttributedString(name)
        for range in SearchIndex.matchRanges(in: name, query: match) {
            let start = title.index(title.startIndex, offsetByCharacters: name.distance(from: name.startIndex, to: range.lowerBound))
            let end = title.index(start, offsetByCharacters: name.distance(from: range.lowerBound, to: range.upperBound))
            title[start..<end].font = .scaled(.body, .title)
        }
        return title
    }
}

/// A row's second figure and the least width of its column.
struct PopoverRowFigure: Equatable {
    let text: String
    let width: CGFloat
}

/// The line under a list (the mock's action row): a hairline over it.
struct PopoverActionLine<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: Theme.Space.s2) { content }
            .padding(.horizontal, Theme.Space.s3)
            .frame(height: PopoverMetrics.actionRow)
            .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1).padding(.horizontal, PopoverMetrics.inset) }
    }
}
