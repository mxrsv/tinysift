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
//                                      filter at the row's end (`LookKindSizeFilter`), nil draws none;
//                                      `compact` (default off) drops each kind's name (and the size filter's floor), keeping its icon and count, so the row stays one
//                                      line while the details panel narrows the page (the name stays its tooltip and VoiceOver label);
//                                      `widths` (the row's width with the panel closed and open) keeps the row at the height the taller
//                                      of the two states needs (`LookKindChipsRows`), so opening the panel never moves what is below
//   LookKindChips.Chip                 a kind: symbol, short name, full name, count, the note a listed-only kind carries
//   LookKindChipsShown(chips:label:value:)  the same pills only showing, without counts, centred in lines (LV-L8: what Large Files'
//                                      scan looks for, at its hub's foot): no click, no hover, no pressed state, one VoiceOver element

/// The size filter at the end of the chip row (UR-L2, mock `.kind` with `line.3.horizontal.decrease`): a chip whose label is the current
/// floor (`500 MB or larger`) and whose menu lists the same choices the page's `⋯` held. The model builds both; this draws.
struct LookKindSizeFilter {
    /// `500 MB or larger`.
    let label: String
    /// `500 MB`: what the chip shows when the row has no room for the whole label (`Form.shortSize`).
    let short: String
    let items: [LookMenuItem]
}

/// How much of each chip the row can show: all of it; the kinds whole and the size filter's floor alone; or every chip as icon and
/// count (the details panel open, or no room even for the second). Each step keeps every chip on the one line.
private enum LookKindChipsForm: Int, CaseIterable {
    case full, shortSize, compact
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
    var compact = false
    var widths: (closed: CGFloat, open: CGFloat)?
    let pick: (Kind?) -> Void
    /// The row's width in `full` and in `shortSize`, measured unseen: a row they would wrap in shows the next form instead, closed as well
    /// as open.
    @State private var fullWidth: CGFloat = 0
    @State private var shortWidth: CGFloat = 0

    private func fits(_ measured: CGFloat) -> Bool {
        guard let widths, measured > 0 else { return true }
        return measured <= widths.closed
    }

    /// The form the row takes with the panel closed.
    private var closedForm: LookKindChipsForm { fits(fullWidth) ? .full : fits(shortWidth) ? .shortSize : .compact }

    private var entries: [Entry] { [.all] + chips.map(Entry.kind) + (size.map { [Entry.size($0)] } ?? []) }

    var body: some View {
        // The mock scrolls the row sideways while the details panel is open (`.lgchips.cmp`); the app never scrolls sideways (the
        // scene gate fails on it), so a narrow row wraps instead. Every form is laid out, the others unseen and inert, so the row can
        // keep the height any of them needs.
        let drawn = compact ? LookKindChipsForm.compact : closedForm
        LookKindChipsLayout(form: drawn.rawValue, closedForm: closedForm.rawValue, widths: widths, endsWithSize: size != nil) {
            ForEach(LookKindChipsForm.allCases, id: \.rawValue) { form in
                ForEach(entries) { self.form($0, form, drawn: drawn) }
            }
        }
        .overlay(alignment: .topLeading) { measure(.full) { fullWidth = $0 } }
        .overlay(alignment: .topLeading) { measure(.shortSize) { shortWidth = $0 } }
    }

    private func measure(_ form: LookKindChipsForm, _ store: @escaping (CGFloat) -> Void) -> some View {
        HStack(spacing: Theme.Space.s2) {
            ForEach(entries) { face($0, form) }
        }
        .fixedSize().hidden().allowsHitTesting(false).accessibilityHidden(true)
        .onGeometryChange(for: CGFloat.self, of: \.size.width, action: store)
    }

    private func form(_ entry: Entry, _ form: LookKindChipsForm, drawn: LookKindChipsForm) -> some View {
        let seen = form == drawn
        return face(entry, form)
            .opacity(seen ? 1 : 0).disabled(!seen).allowsHitTesting(seen).accessibilityHidden(!seen)
    }

    @ViewBuilder private func face(_ entry: Entry, _ form: LookKindChipsForm) -> some View {
        switch entry {
        case .all:
            LookKindAllChip(pressed: LookKindChipsRows.allPressed(shown: shown)) { pick(nil) }
        case .kind(let chip):
            LookKindChip(chip: chip, pressed: LookKindChipsRows.kindPressed(chip.kind, shown: shown), compact: form == .compact) {
                pick(LookKindChipsRows.next(after: shown, tapped: chip.kind))
            }
        case .size(let filter):
            LookKindSizeChip(filter: filter, form: form)
        }
    }
}

/// The chips packed left to right in lines (`LookKindChipsRows`). Its subviews are every entry once per `LookKindChipsForm`, in the
/// forms' order: the form shown is placed in lines, the others at the origin (unseen), and with `widths` the row keeps the steady height
/// of the closed form and the compact one. The size filter, when there is one, is the last entry and stands at the right edge of the last
/// line (mock `margin-left:auto`).
private struct LookKindChipsLayout: Layout {
    let form: Int
    /// The form the row takes with the panel closed.
    let closedForm: Int
    let widths: (closed: CGFloat, open: CGFloat)?
    let endsWithSize: Bool
    private let spacing = Theme.Space.s2
    private static let compactForm = LookKindChipsForm.compact.rawValue

    private func slice<T>(_ items: [T], _ index: Int) -> [T] {
        let each = items.count / LookKindChipsForm.allCases.count
        return Array(items[(index * each)..<((index + 1) * each)])
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let shown = slice(sizes, form)
        let width = proposal.width ?? (shown.map(\.width).reduce(0, +) + spacing * CGFloat(max(shown.count - 1, 0)))
        var height = LookKindChipsRows.height(shown, width: width, spacing: spacing, lineSpacing: spacing)
        if let widths {
            height = max(height, LookKindChipsRows.steadyHeight(full: slice(sizes, closedForm), compact: slice(sizes, Self.compactForm),
                                                                 closed: widths.closed, open: widths.open, spacing: spacing, lineSpacing: spacing))
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let each = subviews.count / LookKindChipsForm.allCases.count
        let shown = Array((form * each)..<((form + 1) * each))
        for index in subviews.indices where !shown.contains(index) { subviews[index].place(at: bounds.origin, proposal: .unspecified) }
        let sizes = shown.map { subviews[$0].sizeThatFits(.unspecified) }
        var y = bounds.minY
        for line in LookKindChipsRows.lines(sizes.map(\.width), width: bounds.width, spacing: spacing) {
            var x = bounds.minX
            for position in line {
                // The size filter ends the row at its right edge, wherever the last line stops.
                let atEnd = endsWithSize && position == shown.count - 1 && line.count > 1
                let left = atEnd ? max(x, bounds.maxX - sizes[position].width) : x
                subviews[shown[position]].place(at: CGPoint(x: left, y: y), proposal: ProposedViewSize(sizes[position]))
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
            .overlay { shape.strokeBorder(Theme.Look.kindChipEdge) }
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
    let pressed: Bool
    var compact = false
    let action: () -> Void

    var body: some View {
        // The label 12.6 Regular, the count `ink2` (mock index.html:583).
        LookKindChipFace(pressed: pressed, dimmed: chip.count == 0,
                         help: [chip.fullName, chip.count?.formatted(), chip.note].compactMap { $0 }.joined(separator: " · "), action: action) {
            Image(systemName: chip.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.ink3)
            if !compact { Text(chip.name).font(.scaled(.base, .text)).foregroundStyle(pressed ? Theme.Look.ink : Theme.Look.ink3) }
            if let count = chip.count {
                Text(count.formatted()).font(.scaled(.base)).foregroundStyle(pressed ? Theme.Look.ink2 : Theme.Look.ink3).numerals()
            }
            if chip.note != nil { Image(systemName: "info.circle").font(.icon(.small)).foregroundStyle(Theme.Look.ink3) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(chip.fullName)
        .accessibilityValue([chip.count.map { $0 == 1 ? "1 file" : "\($0.formatted()) files" }, chip.note].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(pressed ? [.isButton, .isSelected] : .isButton)
    }

    /// A chip's height, its whole hit area (spec section 5: 28 pt).
    static var height: CGFloat { LookKindChipSize.height }
}

/// The size filter's chip (UR-L2, mock `.kind` with `line.3.horizontal.decrease` and a chevron): never pressed, the floor in `ink2`; it opens
/// the choices as a menu under it, the way a `LookMenuButton` does. With no room for the whole label it shows the floor alone (`500 MB`); compact (the details
/// panel open) it keeps the icon and the chevron. The whole label is always its tooltip and VoiceOver value.
private struct LookKindSizeChip: View {
    let filter: LookKindSizeFilter
    var form = LookKindChipsForm.full
    @State private var anchor = LookMenuAnchor()

    var body: some View {
        LookKindChipFace(pressed: false, help: filter.label, action: show) {
            Image(systemName: "line.3.horizontal.decrease").font(.icon(.small, .value)).foregroundStyle(Theme.Look.ink3)
            if form != .compact {
                Text(form == .full ? filter.label : filter.short).font(.scaled(.base, .text)).foregroundStyle(Theme.Look.ink2)
            }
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
