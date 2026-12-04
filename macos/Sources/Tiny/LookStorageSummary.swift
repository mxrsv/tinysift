import SwiftUI

/// Storage Explorer's summary card (LV-C1, LV-C4, LV-C5, LV-P1; Look v2 mock
/// page `storage`, `.sum`): the disk's name, the figure
/// of what is available of the total, the one multi-hue bar of the app (each hue a folder listed below it, `LookFolderBar`), and a legend
/// of the parts that are not a folder. `Find large files` is the toolbar's, not the card's; the state shows on the figure and in the
/// toolbar status, never on the bar.
struct LookStorageSummaryCard: View {
    let capacity: LookCapacity
    /// The startup disk's name above the figure; nil when the figure is a folder's own total.
    let diskName: String?
    /// The bar when it is not the folders' (the disk's groups, WF10).
    var bar: LookFolderBar?
    @State private var lit: String?

    var body: some View {
        let bar = bar ?? LookFolderBar(capacity)
        // Mock `.sum` (index.html:316-335), in the open: the disk's name with its icon, the figure at the hero step with what it is of,
        // the one multi-hue bar, and the parts that are not a folder named under it.
        LookOpenSummary(symbol: "internaldrive", caption: diskName ?? "", number: capacity.number, unit: unitWord,
                        line: line, figureInk: capacity.unit.isEmpty ? Theme.Look.ink3 : capacity.severity.lookInk, disk: true) {
            barView(bar)
        } legend: {
            if !bar.legend.isEmpty {
                LookLegend(items: bar.legend.map { LookLegend.Item(name: $0.name, value: $0.size, color: $0.color, hatched: $0.hatched) },
                           packed: true, summary: true, lit: $lit)
            }
        }
    }

    /// The unit beside the figure (`GB`); what follows it in `capacity.unit` (`available`, `in Home`) goes to the quiet line.
    private var unitWord: String { capacity.unit.split(separator: " ", maxSplits: 1).first.map(String.init) ?? "" }

    /// What the figure is of, quiet beside it: `available of 494 GB`, with `at least` first when the figure is a floor.
    private var line: String {
        let rest = capacity.unit.split(separator: " ", maxSplits: 1).dropFirst().first.map(String.init)
        return [capacity.lowerBound ? "at least" : nil, rest, capacity.total].compactMap { $0 }.joined(separator: " ")
    }

    @ViewBuilder private func barView(_ bar: LookFolderBar) -> some View {
        let whole = bar.whole
        if whole > 0 {
            LookStackedBar(segments: bar.parts.map { part in
                LookStackedBar.Segment(name: part.name, value: part.size, share: max(part.weight, 0) / whole, color: part.color, hatched: part.hatched)
            }, swatch: .dot, lit: $lit, gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
        } else {
            RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.Look.track).accessibilityHidden(true)
        }
    }
}
