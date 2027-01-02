import SwiftUI

/// The search field over the board's strips (D340): what it is for and its keys, on a pill as wide as a strip, and as large as its tiles (D378). A press, or ⌘K, opens Search
/// (`SearchPanelView`), which draws the same pill in the same place to type in.
struct SearchBoardField: View {
    /// Search cannot open now: the board is being edited or a sheet covers it.
    let waits: Bool
    let open: () -> Void
    @State private var hovering = false
    @Environment(\.boardTileSize) private var size
    @Environment(\.lookMaterial) private var material

    static let prompt = "Search or type a command"

    var body: some View {
        Button(action: open) {
            SearchFieldPill {
                Text(verbatim: Self.prompt).font(.scaled(.heading, by: size.growth)).foregroundStyle(Theme.Look.ink3)
                Spacer(minLength: 0)
                SearchFieldKeys()
            }
            .overlay { if hovering, !waits { Capsule().fill(Theme.Look.hover(material)).allowsHitTesting(false) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.handPlain)
        .lookCastShadow(radius: 13, y: 8)
        .onHover { hovering = $0 }
        .opacity(waits ? SettingsStyle.switchDisabledOpacity : 1)
        .disabled(waits)
        .padding(.horizontal, BoardLayout.Search.margin)
        .accessibilityLabel("Search").accessibilityHint(Self.prompt)
    }
}

/// The field's own drawing, one for the field at rest and the one being typed in, so it stands still as Search opens.
struct SearchFieldPill<Content: View>: View {
    var typing = false
    @ViewBuilder let content: () -> Content
    @Environment(\.boardTileSize) private var size

    var body: some View {
        let shape = Capsule(), growth = size.growth
        HStack(spacing: Theme.Space.s3 * growth) {
            Image(systemName: "magnifyingglass").font(.icon(.large, .value, by: growth)).foregroundStyle(Theme.Look.ink).accessibilityHidden(true)
            content()
        }
        .padding(.leading, Theme.Space.s5 * growth).padding(.trailing, Theme.Space.s4 * growth)
        .frame(maxWidth: BoardGrowth.strip(size)).frame(height: BoardLayout.Search.height * growth)
        .background(Theme.Look.Board.tile, in: shape)
        .overlay(shape.strokeBorder(typing ? Theme.Look.data : Theme.Look.border, lineWidth: typing ? BoardLayout.selectedRing : 1).allowsHitTesting(false))
    }
}

/// ⌘K at the field's end: it opens Search, and closes it.
struct SearchFieldKeys: View {
    @Environment(\.boardTileSize) private var size

    var body: some View {
        HStack(spacing: Theme.Space.s1 * size.growth) {
            SearchKeyCap(key: "⌘", growth: size.growth)
            SearchKeyCap(key: "K", growth: size.growth)
        }
    }
}
