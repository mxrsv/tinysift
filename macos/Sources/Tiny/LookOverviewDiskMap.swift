import SwiftUI

// Overview's Disk map card (spec 2026-12-08-overview-dashboard D3, D8, D12; DESIGN.md "Cards" rules 1, 2, 5, 9). The card, its head and
// the treemap; `OverviewDiskMapModel` lays the blocks out. Reads only Smart Clean state, so the 2 s readings tick never redraws it.

/// The card: the title on the left, one quiet line on the right (or the Full Disk Access warning with its link), then the map.
struct LookOverviewDiskMap: View {
    let categories: [OverviewDiskMapModel.Category]
    let phase: OverviewDiskMapModel.Phase
    /// The map's height: 184 pt in two columns, 200 in one.
    var mapHeight: CGFloat = LookOverviewDiskMap.twoColumnHeight
    /// Set when a folder needs Full Disk Access: the head's right side becomes the warning with this link's action.
    var grantAccess: (() -> Void)?
    /// The never-scanned preview's centred Scan: the Smart Clean card's own Scan (D18).
    var scan: () -> Void = {}
    /// A click on a block (`DiskMapClickSwitch`): nil draws the map for looking only.
    var open: ((OverviewDiskMapModel.Click) -> Void)?

    static let twoColumnHeight: CGFloat = 184
    static let oneColumnHeight: CGFloat = 200
    static let title = "Disk map"
    static let warning = "Some folders need Full Disk Access."
    static let grant = "Grant Access"
    static let scanTitle = "Scan"

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            head
            LookDiskMapBlocks(categories: categories, phase: phase, scan: scan, open: open).frame(height: mapHeight)
        }
        .padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s4)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Look.DiskMap.cardRadius, style: .continuous)
            shape.fill(LinearGradient(colors: [Theme.Look.cardTop, Theme.Look.cardBottom], startPoint: .top, endPoint: .bottom))
                .overlay(shape.strokeBorder(Theme.Look.DiskMap.cardRim, lineWidth: 1))
        }
        .accessibilityElement(children: .contain)
    }

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Text(Self.title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1)
            if let grantAccess {
                Spacer(minLength: Theme.Space.s2)
                HStack(spacing: Theme.Space.s1 + 2) {
                    Image(systemName: "exclamationmark.triangle").font(.icon(.small)).foregroundStyle(Theme.Look.warning)
                    Text(Self.warning).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.warning).lineLimit(1)
                    Button(Self.grant, action: grantAccess)
                        .buttonStyle(.handPlain).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.actionText).lineLimit(1)
                }
            } else {
                Spacer(minLength: Theme.Space.s2)
                Text(OverviewDiskMapModel(categories: categories, phase: phase, size: CGSize(width: 1, height: 1)).headLine)
                    .font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
        }
    }
}

/// The treemap: one rounded block per part, a 3 pt gap between them; never scanned, the muted preview with one Scan in the middle.
private struct LookDiskMapBlocks: View {
    let categories: [OverviewDiskMapModel.Category]
    let phase: OverviewDiskMapModel.Phase
    let scan: () -> Void
    let open: ((OverviewDiskMapModel.Click) -> Void)?

    var body: some View {
        GeometryReader { proxy in
            let model = OverviewDiskMapModel(categories: categories, phase: phase, size: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(model.blocks) { block in
                    clickable(block, LookDiskMapBlock(block: block, title: model.emptyTitle, sentence: model.emptySentence))
                        .frame(width: max(0, block.rect.width - Theme.Look.DiskMap.gap), height: max(0, block.rect.height - Theme.Look.DiskMap.gap))
                        .position(x: block.rect.midX, y: block.rect.midY)
                }
            }
            .accessibilityHidden(model.offersScan)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .overlay {
                // Filled like the Smart Clean card's Scan: a quiet button sank into the preview's tones (owner, 2026-12-10).
                if model.offersScan { LookButton(title: LookOverviewDiskMap.scanTitle, kind: .filled, action: scan) }
            }
        }
    }

    /// The block as a button when the map answers clicks and the block has one: the hand, and the click's words for VoiceOver.
    @ViewBuilder private func clickable(_ block: OverviewDiskMapModel.Block, _ drawn: LookDiskMapBlock) -> some View {
        if let open, let click = OverviewDiskMapModel.click(on: block, phase: phase) {
            Button { open(click) } label: { LookDiskMapHover(drawn: drawn) }
                .buttonStyle(.handPlain)
                .accessibilityHint(Self.hint(click))
        } else {
            drawn
        }
    }

    private static func hint(_ click: OverviewDiskMapModel.Click) -> String {
        switch click {
        case .card(let id): SmartCleanRowPage.of(id).map { "Opens \($0.rawValue)" } ?? "Opens Review"
        case .smartClean: "Opens Smart Clean"
        }
    }
}

/// A clickable block: hover lifts its face with a little white (DESIGN.md: hover lifts the face).
private struct LookDiskMapHover: View {
    let drawn: LookDiskMapBlock
    @State private var hovering = false

    var body: some View {
        drawn
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                    .fill(hovering ? Theme.Look.DiskMap.hoverLift : .clear).allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

private struct LookDiskMapBlock: View {
    let block: OverviewDiskMapModel.Block
    let title: String?
    let sentence: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
        content.background { fill(shape) }.clipShape(shape)
            .accessibilityElement(children: .ignore).accessibilityLabel(spoken)
    }

    @ViewBuilder private var content: some View {
        switch block.fill {
        case .empty:
            VStack(spacing: Theme.Space.s1) {
                Text(title ?? block.name).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.ink)
                if let sentence { Text(sentence).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).multilineTextAlignment(.center) }
            }
            .padding(Theme.Space.s2).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .preview:
            if block.showsName {
                Text(block.name).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.DiskMap.previewInk).lineLimit(1)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1 + 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Color.clear
            }
        case .reading, .tone, .neutral, .ready:
            if block.showsName {
                // `name size` on one line that wraps, hidden whole when the block is too small (the mock's thresholds).
                (Text(block.name).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.onFill)
                    + Text(block.showsSize ? "  " + (block.size ?? "") : "").font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink2))
                    .lineLimit(2).truncationMode(.tail)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1 + 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                // A block too small for its name still draws: an empty view would take its fill with it.
                Color.clear
            }
        }
    }

    @ViewBuilder private func fill(_ shape: RoundedRectangle) -> some View {
        switch block.fill {
        case .tone(let id): toneFill(Theme.Look.categoryTile(id), shape)
        case .preview(let id):
            // The tone at low strength over the card's fill, no highlight: a picture of the map to come, not a result.
            shape.fill(LinearGradient(colors: [Theme.Look.DiskMap.blend(Theme.Look.categoryTile(id), share: Theme.Look.DiskMap.previewTop),
                                               Theme.Look.DiskMap.blend(Theme.Look.categoryTile(id), share: Theme.Look.DiskMap.previewBottom)],
                                      startPoint: .top, endPoint: .bottom))
        case .neutral: toneFill(Theme.Look.DiskMap.more, shape)
        case .ready:
            shape.fill(LinearGradient(colors: [Theme.Look.dataLight, Theme.Look.dataDeep], startPoint: .top, endPoint: .bottom))
                .overlay(topHighlight(Theme.Look.DiskMap.readyHighlight, shape))
        case .reading:
            Canvas { context, size in
                // Diagonal stripes, drawn once: nothing here animates.
                var path = Path()
                var x = -size.height
                while x < size.width {
                    path.move(to: CGPoint(x: x, y: size.height))
                    path.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += Theme.Space.s2 - 1
                }
                context.stroke(path, with: .color(Theme.Look.DiskMap.hatch), lineWidth: 2)
            }
            .overlay(shape.strokeBorder(Theme.Look.DiskMap.hatchEdge, lineWidth: 1))
        case .empty:
            shape.fill(Theme.Look.DiskMap.emptyFill).overlay(shape.strokeBorder(Theme.Look.DiskMap.emptyEdge, lineWidth: 1))
        }
    }

    /// 74% of the tone at the top to 46% at the foot over the card's fill, with a 1 pt highlight along the top edge (rule 5).
    private func toneFill(_ tone: Color, _ shape: RoundedRectangle) -> some View {
        shape.fill(LinearGradient(colors: [Theme.Look.DiskMap.blend(tone, share: Theme.Look.DiskMap.toneTop),
                                           Theme.Look.DiskMap.blend(tone, share: Theme.Look.DiskMap.toneBottom)],
                                  startPoint: .top, endPoint: .bottom))
            .overlay(topHighlight(Theme.Look.DiskMap.highlightWhite, shape))
    }

    private func topHighlight(_ color: Color, _ shape: RoundedRectangle) -> some View {
        shape.strokeBorder(LinearGradient(colors: [color, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.2)), lineWidth: 1)
    }

    private var spoken: String {
        switch block.fill {
        case .empty: [title, sentence].compactMap { $0 }.joined(separator: ". ")
        case .reading, .preview: block.name
        case .ready: "\(block.name), \(block.size ?? ""), ready to clean"
        case .tone, .neutral: "\(block.name), \(block.size ?? "")"
        }
    }
}

/// The card with Smart Clean's state: reads `CleanState` and the Full Disk Access observation only, never `systemUsage`, so a 2 s or 10 s
/// reading tick does not invalidate it. Put it in the page where `LookOverviewDiskTileHost` sits.
struct LookOverviewDiskMapHost: View {
    let state: AppState
    var mapHeight: CGFloat = LookOverviewDiskMap.twoColumnHeight
    /// The clock the kept result's age and staleness are read against: the host's minute tick (`LookOverviewCleanHost` file).
    var now: Date

    var body: some View {
        let clean = state.clean
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let input = OverviewDiskMapModel.source(mode: SmartCleanStatus.of(clean).mode, layout: layout, lastScan: clean.lastScan,
                               placesLeft: max(0, clean.scanTracker.total - clean.scanTracker.completed), now: now)
        let blocked = UnreadAccess(state.permissions.observation(.fullDiskAccess)).offersReview && !layout.refused.isEmpty
        LookOverviewDiskMap(categories: input.categories, phase: input.phase, mapHeight: mapHeight,
                            grantAccess: blocked ? { state.permissions.showGuide(.fullDiskAccess) } : nil,
                            scan: { state.scanSmartCleanFromOverview() },
                            open: DiskMapClickSwitch.isOn ? { click in
                                switch click {
                                case .card(let id): state.openCleanReview(card: id)
                                case .smartClean: state.openCleanReview()
                                }
                            } : nil)
    }
}
