import SwiftUI

// Look v2's kind chips, Large Files' lens (LV-L5 "Lens", section 5 Large Files details), Look v2 mock
// `.lgchips`, `LG_KIND`: a row of 28 pt pills, each a
// kind's icon, its short name and its count, led by `All` (UR-L3: no icon, no count) and ended by the size filter (UR-L2). They filter
// across groups and never regroup; the page owns what a pick shows. With every kind shown only `All` reads pressed; picking a kind
// presses it instead, picking it again (or `All`) shows every kind. A kind with no file stays, dimmed. Neutral throughout (FE-C1): a
// pressed chip is the quiet fill, an unpressed one bare.
//
// Public API
//   LookKindChips(chips:shown:size:pick:)  the row; `shown` nil means every kind, `pick` gets the next filter (`LookKindChipsRows.next`,
//                                      `LookKindChipsRows.allPressed`/`kindPressed` say which chip reads pressed); `size` is the size
//                                      filter at the row's end (`LookKindSizeFilter`), nil draws none
//   LookKindChips.Chip                 a kind: symbol, short name, full name, count, the note a listed-only kind carries
//   LookKindChipsShown(chips:label:value:)  the same pills only showing, without counts, centred in lines (LV-L8: what Large Files'
//                                      scan looks for, at its hub's foot): no click, no hover, no pressed state, one VoiceOver element

/// The size filter at the end of the chip row (UR-L2, mock `.kind` with `line.3.horizontal.decrease`): a chip whose label is the current
/// floor (`500 MB or larger`) and whose menu lists the same choices the page's `⋯` held. The model builds both; this draws.
struct LookKindSizeFilter {
    /// `500 MB or larger`.
    let label: String
    let items: [LookMenuItem]
}

struct LookKindChips<Kind: Hashable>: View {
    struct Chip: Identifiable {
        let kind: Kind
        let symbol: String
        /// On the chip: "Disk images".
        let name: String
        /// For the tooltip and VoiceOver: "Installer or disk image".
        let fullName: String
        /// Nil on a chip that only shows (`LookKindChipsShown`): it draws no count.
        let count: Int?
        /// A kind counted outside the total says so (Virtual machines: "listed only, not in the total"); it shows an ⓘ.
        var note: String?
        /// A quiet word after the count (Duplicates: `· 3 ticked` behind a chip the filter hides).
        var hint: String?
        var id: Kind { kind }
    }

    /// What the row holds, in order: `All`, the kinds, then the size filter.
    private enum Entry: Identifiable {
        case all
        case kind(Chip)
        case size(LookKindSizeFilter)

        var id: String {
            switch self {
            case .all: "all"
            case .kind(let chip): "kind-\(chip.id)"
            case .size: "size"
            }
        }
    }

    let chips: [Chip]
    /// The kind the list shows; nil shows every kind.
    let shown: Kind?
    var size: LookKindSizeFilter?
    /// Large Files' lighter lens: no icon before a chip's name, a kind with no file left out (the pressed kind never is), and the size
    /// filter a quiet text menu with no edge. Off, the row is the Look v2 blocks' chips as before.
    var light = false
    let pick: (Kind?) -> Void
    private var shownChips: [Chip] {
        light ? chips.filter { ($0.count ?? 1) > 0 || LookKindChipsRows.kindPressed($0.kind, shown: shown) } : chips
    }
    private var entries: [Entry] { [.all] + shownChips.map(Entry.kind) + (size.map { [Entry.size($0)] } ?? []) }

    var body: some View {
        // The mock scrolls the row sideways while a panel narrows the page; the app never scrolls sideways (the scene gate fails on it),
        // so a narrow row wraps instead.
        LookKindChipsLayout(endsWithSize: size != nil) {
            ForEach(entries) { face($0) }
        }
    }

    @ViewBuilder private func face(_ entry: Entry) -> some View {
        switch entry {
        case .all:
            LookKindAllChip(pressed: LookKindChipsRows.allPressed(shown: shown)) { pick(nil) }
        case .kind(let chip):
            LookKindChip(chip: chip, icon: !light, pressed: LookKindChipsRows.kindPressed(chip.kind, shown: shown)) {
                pick(LookKindChipsRows.next(after: shown, tapped: chip.kind))
            }
        case .size(let filter):
            LookKindSizeChip(filter: filter, quiet: light)
        }
    }
}

/// The chips packed left to right in lines (`LookKindChipsRows`). The size filter, when there is one, is the last entry and stands at
/// the right edge of the last line (mock `margin-left:auto`).
private struct LookKindChipsLayout: Layout {
    let endsWithSize: Bool
    private let spacing = Theme.Space.s2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? (sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(sizes.count - 1, 0)))
        return CGSize(width: width, height: LookKindChipsRows.height(sizes, width: width, spacing: spacing, lineSpacing: spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for line in LookKindChipsRows.lines(sizes.map(\.width), width: bounds.width, spacing: spacing) {
            var x = bounds.minX
            for position in line {
                // The size filter ends the row at its right edge, wherever the last line stops.
                let atEnd = endsWithSize && position == subviews.count - 1 && line.count > 1
                let left = atEnd ? max(x, bounds.maxX - sizes[position].width) : x
                subviews[position].place(at: CGPoint(x: left, y: y), proposal: ProposedViewSize(sizes[position]))
                x += sizes[position].width + spacing
            }
            y += (line.map { sizes[$0].height }.max() ?? 0) + spacing
        }
    }
}

/// A chip's pill (mock `.lgchip`): pressed is `quiet`, unpressed bare in `ink3`; hover lifts either a step. The content is the caller's,
/// its tooltip is `help`, and the caller adds its VoiceOver face.
private struct LookKindChipFace<Content: View>: View {
    let pressed: Bool
    var dimmed = false
    let help: String
    var cornerRadius = Theme.Radius.controlFace
    var edged = true
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var hovering = false

    var body: some View {
        // Look v2 controls (mock match, 2026-11-22; mock diff S6, owner "follow the mock"): the mock's pill (`.lgchip`, index.html:576).
        // The quiet face has no edge in look v2, so no hairline runs past its ends.
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        HStack(spacing: Theme.Space.s2) { content }
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.s3)
            .frame(height: LookKindChipSize.height)
            .lookSurface(.control(pressed ? (hovering ? .lit : .quiet) : (hovering ? .bareLit : .bare)), in: shape)
            // Mock `.lgchip` (index.html:576): the 12% edge stays on a chip, pressed or not; no other control has one in look v2.
            .overlay { if edged { shape.strokeBorder(Theme.Look.kindChipEdge) } }
            .fixedSize()
            .opacity(dimmed ? LookRing.dim : 1)
            .onHover { hovering = $0 }
            .modifier(LookActivation<Int>(enabled: true, cornerRadius: cornerRadius, action: action))
            .help(help)
    }
}

private enum LookKindChipSize {
    /// A chip's height, its whole hit area (spec section 5: 28 pt).
    static let height: CGFloat = 28
}

/// `All` (UR-L3): the word alone, no icon and no count; pressed while no kind filters.
private struct LookKindAllChip: View {
    let pressed: Bool
    let action: () -> Void

    var body: some View {
        LookKindChipFace(pressed: pressed, help: "Show every kind", action: action) {
            Text(LookKindChipsRows.allTitle).font(.scaled(.base, .text)).foregroundStyle(pressed ? Theme.Look.ink : Theme.Look.ink3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Show every kind")
        .accessibilityAddTraits(pressed ? [.isButton, .isSelected] : .isButton)
    }
}

/// One chip (mock `.lgchip`): the kind's icon, its name, its count and its note. The full name, the count and the note are its
/// VoiceOver label and value.
private struct LookKindChip<Kind: Hashable>: View {
    let chip: LookKindChips<Kind>.Chip
    var icon = true
    let pressed: Bool
    let action: () -> Void

    var body: some View {
        // The label 12.6 Regular, the count `ink2` (mock index.html:583).
        LookKindChipFace(pressed: pressed, dimmed: chip.count == 0,
                         help: [chip.fullName, chip.count?.formatted(), chip.note].compactMap { $0 }.joined(separator: " · "), action: action) {
            // A kind with no symbol (Duplicates' chips, mock `CHIPS`) is its name alone.
            if icon && !chip.symbol.isEmpty { Image(systemName: chip.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.ink3) }
            Text(chip.name).font(.scaled(.base, .text)).foregroundStyle(pressed ? Theme.Look.ink : Theme.Look.ink3)
            if let count = chip.count {
                Text(count.formatted()).font(.scaled(.base)).foregroundStyle(pressed ? Theme.Look.ink2 : Theme.Look.ink3).numerals()
            }
            if let hint = chip.hint { Text(hint).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2) }
            if chip.note != nil { Image(systemName: "info.circle").font(.icon(.small)).foregroundStyle(Theme.Look.ink3) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(chip.fullName)
        .accessibilityValue([chip.count.map { $0 == 1 ? "1 file" : "\($0.formatted()) files" }, chip.note, chip.hint].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(pressed ? [.isButton, .isSelected] : .isButton)
    }

    /// A chip's height, its whole hit area (spec section 5: 28 pt).
    static var height: CGFloat { LookKindChipSize.height }
}

/// The size filter's chip (UR-L2, mock `.kind` with `line.3.horizontal.decrease` and a chevron): never pressed, the floor in `ink2`; it opens
/// the choices as a menu under it, the way a `LookMenuButton` does. The whole label is also its tooltip and VoiceOver value.
private struct LookKindSizeChip: View {
    let filter: LookKindSizeFilter
    /// Text and chevron only, no edge and no icon (Large Files' lighter row).
    var quiet = false
    @State private var anchor = LookMenuAnchor()

    var body: some View {
        LookKindChipFace(pressed: false, help: filter.label, edged: !quiet, action: show) {
            if !quiet { Image(systemName: "line.3.horizontal.decrease").font(.icon(.small, .value)).foregroundStyle(Theme.Look.ink3) }
            Text(filter.label).font(.scaled(.base, .text)).foregroundStyle(Theme.Look.ink2)
            Image(systemName: "chevron.down").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.ink3)
        }
        .background(LookMenuAnchorView(anchor: anchor))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Size filter")
        .accessibilityValue(filter.label)
        .accessibilityAddTraits(.isButton)
    }

    /// The menu opens on the next turn of the run loop, out of the click or key handler; `popUp` returns once it has closed.
    private func show() {
        guard let view = anchor.view, view.window != nil else { return }
        let menu = LookPopUpMenu(items: filter.items)
        Task { @MainActor in menu.popUp(under: view) }
    }
}

/// A chip only showing (mock `2026-11-22-large-files-idle` `.kind`): the bare pill with its edge, the symbol and the name in `ink2`, no
/// count, nothing that answers the pointer. The row speaks for it (`LookKindChipsShown`).
private struct LookKindShownChip<Kind: Hashable>: View {
    let chip: LookKindChips<Kind>.Chip

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.controlFace)
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: chip.symbol).font(.icon(.small, .value))
            Text(chip.name).font(.scaled(.base, .text))
        }
        .foregroundStyle(Theme.Look.ink2)
        .lineLimit(1)
        .padding(.horizontal, Theme.Space.s3)
        .frame(height: LookKindChip<Kind>.height)
        .lookSurface(.control(.bare), in: shape)
        .overlay { shape.strokeBorder(Theme.Look.kindChipEdge) }
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// The kind chips only showing (LV-L8; mock, foot `kinds`): the list's own pill
/// without its count, centred in lines that wrap when the page is narrow (`LookKindChipsRows`). Nothing answers the pointer; VoiceOver
/// reads the row once, as `label` and `value`.
struct LookKindChipsShown<Kind: Hashable>: View {
    let chips: [LookKindChips<Kind>.Chip]
    let label: String
    let value: String

    var body: some View {
        LookKindChipsCentred(spacing: Theme.Space.s2) {
            ForEach(chips) { LookKindShownChip(chip: $0) }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

/// Chips packed into lines (`LookKindChipsRows.lines`), each line centred in the row.
private struct LookKindChipsCentred: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? (sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(sizes.count - 1, 0)))
        return CGSize(width: width, height: LookKindChipsRows.height(sizes, width: width, spacing: spacing, lineSpacing: spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var y = bounds.minY
        for line in LookKindChipsRows.lines(sizes.map(\.width), width: bounds.width, spacing: spacing) {
            let used = line.map { sizes[$0].width }.reduce(0, +) + spacing * CGFloat(max(line.count - 1, 0))
            var x = bounds.minX + max(0, (bounds.width - used) / 2)
            for index in line {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + spacing
            }
            y += (line.map { sizes[$0].height }.max() ?? 0) + spacing
        }
    }
}
