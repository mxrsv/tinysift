import SwiftUI

/// The tile that leads Clean, Storage and Apps: a caption row with its pills
/// and ⓘ, one large number with its unit and what it means, the screen's forward action beside it, one bar and a legend.
/// The number counts up and the bar fills within `slow` when the hero appears and when `replay` changes (an action
/// finished); any other change of the number crossfades within `quick`. Reduced motion and snapshots show the final
/// values at once, and the spoken label always carries the final value. A warning `severity` tints the tile (edge, wash and
/// glow); the number stays primary text.
struct ScreenHero<Accessory: View, Trailing: View, Legend: View>: View {
    let caption: String
    var symbol: String?
    /// Words before the number that bound it ("up to", "about"): `CleanSizeMark.lead`.
    var prefix = ""
    /// The number as the screen prints it ("3,21"); it counts only when `ResourceFormat.countable` can read it back.
    let number: String
    let unit: String
    /// What follows the unit when the figure is a floor, the `+` of `CleanSizeMark.trail`; in the quiet ink.
    var trail = ""
    var suffix = ""
    /// An ⓘ right after the suffix, for a caveat about the number itself (moved is not freed).
    var suffixInfo: (title: String, text: String)?
    var parts: [(color: Color, value: Double)] = []
    var total: Double?
    /// What each part is, for its segment's tooltip; with `lit`, the bar answers the pointer (`SegmentBar`).
    var partHints: [String] = []
    var lit: Binding<Int?>?
    var severity: Severity = .normal
    var replay: AnyHashable = 0
    /// Spoken instead of "number unit suffix".
    var label: String?
    /// One line above the caption (Clean's result of a run).
    var lead: AnyView?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var legend: Legend

    @Environment(\.windowCompact) private var compact
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Tile(severity: severity) {
            HeroEntry { progress in
                VStack(alignment: .leading, spacing: 0) {
                    if let lead { lead.padding(.bottom, Theme.Space.s3) }
                    TileHeader(title: caption, symbol: symbol) { accessory }
                    let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s3))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Space.s4))
                    layout {
                        numberLine(progress).frame(maxWidth: .infinity, alignment: .leading)
                        trailing
                    }
                    .padding(.top, 6)
                    if !parts.isEmpty {
                        SegmentBar(parts: parts, total: total, fill: progress, hints: partHints, lit: lit)
                            .animation(reduceMotion ? nil : Theme.Motion.quick, value: parts.map(\.value))
                            .padding(.top, Theme.Space.s4)
                    }
                    legend.padding(.top, Theme.Space.s3)
                }
            }
            .id(replay)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func numberLine(_ progress: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                if !prefix.isEmpty { Text(prefix).foregroundStyle(severity.quietTextColor) }
                CountingText(text: number, progress: progress)
                    .font(Theme.number(.total)).foregroundStyle(Theme.text)
                    .contentTransition(.opacity).animation(Theme.Motion.quick, value: number)
                    .layoutPriority(1)
                // The `+` of a floor follows the unit, one step larger and in the quiet ink (SM1, the mock's hero).
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                    Text(unit).foregroundStyle(Theme.textSecondary)
                    if !trail.isEmpty { Text(trail).font(.scaled(.lead.plus, weight: .medium)).foregroundStyle(severity.quietTextColor) }
                }
                if !suffix.isEmpty { Text(suffix).foregroundStyle(severity.quietTextColor).lineLimit(compact ? 2 : 1).truncationMode(.tail) }
            }
            .font(.scaled(.lead, weight: .medium)).lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label ?? [trail.isEmpty ? "" : "at least", prefix, number, unit, suffix].filter { !$0.isEmpty }.joined(separator: " "))
            if let suffixInfo { InfoButton(title: suffixInfo.title, text: suffixInfo.text).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 } }
        }
    }
}

extension ScreenHero where Trailing == EmptyView {
    /// A hero without a forward action (Apps).
    init(caption: String, symbol: String? = nil, number: String, unit: String, suffix: String = "",
         suffixInfo: (title: String, text: String)? = nil, parts: [(color: Color, value: Double)] = [], total: Double? = nil,
         partHints: [String] = [], lit: Binding<Int?>? = nil,
         severity: Severity = .normal, replay: AnyHashable = 0, label: String? = nil,
         @ViewBuilder accessory: () -> Accessory, @ViewBuilder legend: () -> Legend) {
        self.init(caption: caption, symbol: symbol, number: number, unit: unit, suffix: suffix, suffixInfo: suffixInfo, parts: parts,
                  total: total, partHints: partHints, lit: lit, severity: severity, replay: replay, label: label, accessory: accessory, trailing: { EmptyView() },
                  legend: legend)
    }
}

/// A legend entry under a hero bar: a swatch, what the part is, and its figure in primary text.
struct HeroLegendItem: View {
    /// `nil` draws no swatch.
    let color: Color?
    let label: String
    var value: String?

    var body: some View {
        HStack(spacing: 7) {
            if let color { RoundedRectangle(cornerRadius: Theme.Radius.swatch).fill(color).frame(width: 9, height: 9).accessibilityHidden(true) }
            Text(label).foregroundStyle(Theme.textSecondary)
            if let value { Text(value).fontWeight(.semibold).foregroundStyle(Theme.text).numerals() }
        }
        .font(.scaled(.caption)).lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Runs a hero's entry: `progress` goes from 0 to 1 within `slow` when the hero appears (a new `replay` is a new hero),
/// or is 1 from the first frame under reduced motion and in snapshots.
private struct HeroEntry<Content: View>: View {
    @ViewBuilder var content: (Double) -> Content
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion

    var body: some View {
        let moving = playsEntryMotion && !reduceMotion
        content(moving ? progress : 1)
            .onAppear { if moving { withAnimation(Theme.Motion.slow) { progress = 1 } } }
    }
}

/// `text` counted from zero in its own format and decimals. Only `progress` animates, so a parent animation never turns a
/// change of `text` into a count; the hidden final text holds the width so nothing shifts while it counts.
private struct CountingText: View, Animatable {
    let text: String
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Text(text).hidden().overlay(alignment: .leading) { Text(shown) }
    }

    private var shown: String {
        guard progress < 1, let target = ResourceFormat.countable(text) else { return text }
        return ResourceFormat.decimal(target.value * max(0, progress), digits: target.digits)
    }
}
