
import SwiftUI

extension View {
    /// A band's insets and card (the mock's `.band`): Results', the run's and Done's, Done's `lit`.
    func smartCleanRefreshBandFrame(minHeight: CGFloat = SmartCleanRefreshBandLayout.minHeight, lit: Bool = false) -> some View {
        padding(.horizontal, Theme.Space.s4).padding(.vertical, Theme.Space.s3)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
            .background { if lit { SmartCleanRefreshBandGlow() } }
            .lookCard()
    }
}

/// The mock's `.band.dn`: a soft green light, 340 × 260, centred on the tile 50 pt in, under the band's words and inside its card.
private struct SmartCleanRefreshBandGlow: View {
    var body: some View {
        GeometryReader { geometry in
            EllipticalGradient(colors: [Theme.Look.ok.opacity(Self.opacity), .clear])
                .frame(width: Self.size.width, height: Self.size.height)
                .position(x: Self.centre, y: geometry.size.height / 2)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let size = CGSize(width: 340, height: 260)
    private static let centre: CGFloat = 50
    private static let opacity = 0.14
}

/// The band's sizes and the tile's colours (the mock's `.band`, `.bico`); its buttons are `SmartCleanRefreshButton`.
enum SmartCleanRefreshBandLayout {
    static let minHeight: CGFloat = 95
    static let tile: CGFloat = 65
    static let tileRadius: CGFloat = 14
    static let glyph: CGFloat = 26
    static let tileTop = Color(hex: 0x2C63C0)
    static let tileBottom = Color(hex: 0x1A3F86)
    static let tileGlyph = Color(hex: 0xA9CDFC)
    /// Done's green tile (the mock's `.bico.ok`): larger, its edge lit in the success green.
    static let okTile: CGFloat = 69
    static let okTileRadius: CGFloat = 15
    static let okGlyph: CGFloat = 34
    static let okTileTop = Color(hex: 0x1E5A36)
    static let okTileBottom = Color(hex: 0x143D25)
    static let okTileGlyph = Color(hex: 0x5FD896)
    static let okTileEdge = 0.4
}

// MARK: Table

/// The table's sizes (the mock's `.tbl`, `.hd`, `.row`, `.tf`): whole rows, no separators (DS42); the new look's gaps and insets.
enum SmartCleanRefreshTableLayout {
    static let rowHeight: CGFloat = 42
    static let headerHeight: CGFloat = 30
    static let footerHeight: CGFloat = 46
    /// The Items and Size columns' least widths; a wider figure (`248 MB of 1.86 GB`) widens its own row's column, as the mock's rows do.
    static let itemsWidth: CGFloat = 64
    static let sizeWidth: CGFloat = 66
    static let chevronWidth: CGFloat = 22
    /// How far a tick box takes clicks beyond its 15 pt square: the mock's 29 × 30 target.
    static let tickReach: CGFloat = 7
    /// SC-U33: below this width the Items column hides, so names keep their width.
    static let narrowWidth: CGFloat = 480
    /// SC-U80: below this width (Review open beside a 1024 pt window's page) a part-ticked figure shows its part alone, the rows lose
    /// their chevron and the sort control its `Sort by`, so names stay readable.
    static let compactWidth: CGFloat = 360
    static let lockedOpacity = 0.45
    /// SC-M04: a group's row flashes green once when the run is done with it (the mock's `rowpop`: up at 30 % of 0.9 s, then gone).
    static let flash = 0.12
    static let flashIn = 0.27
    static let flashOut = 0.63
}

/// A row's or the header's tick box (`LookTickBox`), taking clicks a little beyond its square; dimmed and inert while ticks are locked.
/// The page (`LookSmartCleanTable`) draws it too.
struct SmartCleanRefreshTick: View {
    let check: ListCheck
    let label: String
    let locked: Bool
    /// Why a locked box cannot change, in the words of whatever holds it.
    var lockedReason = CleanReviewPanelModel.lockedReason
    /// What a click does when it ticks nothing.
    var hint = ""
    let action: () -> Void

    var body: some View {
        LookTickBox(mark: check.tickMark, size: BoardLayout.sheetTick)
            .opacity(locked ? SmartCleanRefreshTableLayout.lockedOpacity : 1)
            .padding(SmartCleanRefreshTableLayout.tickReach)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Radius.small) { if !locked { action() } }
            .padding(-SmartCleanRefreshTableLayout.tickReach)
            .help(locked ? lockedReason : hint)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(check.spoken)
            .accessibilityHint(locked ? lockedReason : hint)
            // `children: .ignore` drops the ones `statsActivatable` gave, and VoiceOver could not tick the box.
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if !locked { action() } }
    }
}

extension ListCheck {
    var tickMark: SmartCleanCard.Mark {
        switch self {
        case .on: .on
        case .off: .off
        case .mixed: .mixed
        }
    }

    var spoken: String {
        switch self {
        case .on: "ticked"
        case .off: "not ticked"
        case .mixed: "partly ticked"
        }
    }
}
