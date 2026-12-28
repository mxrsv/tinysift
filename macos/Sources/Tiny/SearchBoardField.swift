import SwiftUI

/// The search field over the board's strips (D340): what it is for and its keys, on a pill as wide as a strip. A press, or ⌘K, opens Search
/// in its place (`SearchPanelView`), so the field itself takes no typing.
struct SearchBoardField: View {
    /// Search cannot open now: the board is being edited or a sheet covers it.
    let waits: Bool
    let open: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    static let prompt = "Search or type a command"

    var body: some View {
        let shape = Capsule()
        Button(action: open) {
            HStack(spacing: Theme.Space.s3) {
                Image(systemName: "magnifyingglass").font(.icon(.large, weight: .medium)).foregroundStyle(Theme.Look.ink)
                Text(verbatim: Self.prompt).font(.scaled(.heading)).foregroundStyle(Theme.Look.ink3)
                Spacer(minLength: 0)
                HStack(spacing: Theme.Space.s1) {
                    SearchKeyCap(key: "⌘")
                    SearchKeyCap(key: "K")
                }
            }
            .padding(.leading, Theme.Space.s5).padding(.trailing, Theme.Space.s4)
            .frame(maxWidth: BoardLayout.Search.width).frame(height: BoardLayout.Search.height)
            .background(Theme.Look.Board.tile, in: shape)
            .overlay { if hovering, !waits { shape.fill(Theme.Look.hover(material)).allowsHitTesting(false) } }
            .overlay(shape.strokeBorder(Theme.Look.border))
            .contentShape(shape)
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
