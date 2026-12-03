import SwiftUI

/// A card of the stats pages by role (BL2): the menu bar release's tile (`statsSurface`, 12 pt corners, lit top edge) with the
/// mocks' 14 × 18 pt inset. Hero cards put mixed forms and actions inside; the page decides their height.
struct StatsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content.padding(Theme.Space.card)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .statsSurface()
    }
}

/// A card's small section label (`Suspects`, `Others`, `Last hour`): `caption`, muted, slightly tracked.
struct StatsSectionLabel: View {
    let text: String

    var body: some View {
        Text(verbatim: text).font(.scaled(.caption)).tracking(0.22).foregroundStyle(Theme.textMuted)
    }
}

/// A section's label in a neutral chip (BL10): `Suspects`, `Others`, `Last hour`, `Sessions`, `Using the most`. It names a part of the
/// page and opens nothing, so it has no symbol and no hue.
struct StatsLabelChip: View {
    let text: String

    var body: some View { StatusPill(text, symbol: nil, tone: Theme.chipTone, metrics: .chip).accessibilityAddTraits(.isHeader) }
}

/// A suspect card's rank: a small numbered disc.
struct StatsRankMark: View {
    let rank: Int

    var body: some View {
        Text(verbatim: String(rank)).font(.scaled(.micro, .title)).numerals().foregroundStyle(Theme.Look.ink2)
            .frame(width: 22, height: 22)
            .background(Theme.Soft.quiet, in: Circle()).overlay(Circle().strokeBorder(Theme.Hairline.border))
            .accessibilityLabel("Number \(rank)")
    }
}
