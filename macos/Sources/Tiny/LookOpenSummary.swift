import SwiftUI

/// Look v2's summary in the open (S9; mock
/// `.sum`,:316-335): Applications' and Storage Explorer's lead block, drawn on the page and not in a card.
/// A caption with its icon, the figure at the hero step with its unit and one quiet line beside it, the page's stepped bar, and the
/// legend under it. The figure's ink is the page's (Storage's severity); everything else is quiet.
struct LookOpenSummary<Bar: View, Legend: View>: View {
    let symbol: String
    let caption: String
    let number: String
    let unit: String
    /// What the figure is of (`in 16 apps · 4 running`, `available of 494 GB`), beside it on its baseline.
    let line: String
    var figureInk = Theme.Look.ink
    /// The bar and legend under the figure; Updates' summary (mock `.sum` with no `.pbar`) draws none.
    var hasBar = true
    /// Storage Explorer's caption leads with the startup disk's own icon in place of `symbol`, at the caption's height.
    var disk = false
    @ViewBuilder var bar: Bar
    @ViewBuilder var legend: Legend

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.LookSize.captionGap) {
                if disk {
                    LookCategoryMark(disk: "/", size: Theme.LookSize.summaryCaption)
                } else {
                    Image(systemName: symbol).font(.icon(.small)).accessibilityHidden(true)
                }
                Text(caption).lineLimit(1)
            }
            .font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
            .frame(height: Theme.LookSize.summaryCaption)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1 - 1) {
                    Text(number).font(.scaled(.hero, .value)).numerals().foregroundStyle(figureInk)
                    if !unit.isEmpty { Text(unit).font(.scaled(.heading, .text)).foregroundStyle(Theme.Look.ink3) }
                }
                .fixedSize()
                Text(line).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
            }
            .accessibilityElement(children: .combine)
            if hasBar {
                bar.frame(height: Theme.LookSize.storageBar).padding(.vertical, Theme.Space.s2)
                legend
            }
        }
        .padding(.leading, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
