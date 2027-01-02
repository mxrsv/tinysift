import SwiftUI

/// The search field over the board's strips (D340): what it is for and its keys, on a pill as wide as a strip. A press, or ⌘K, opens Search
/// (`SearchPanelView`), which draws the same pill in the same place to type in.
struct SearchBoardField: View {
    /// Search cannot open now: the board is being edited or a sheet covers it.
    let waits: Bool
    let open: () -> Void
    /// Stands at the field's end in place of its keys: the picks left in Find space (D377). In the field it moves no tile.
    var end: AnyView? = nil
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    static let prompt = "Search or type a command"

    var body: some View {
        Button(action: open) {
            SearchFieldPill {
                Text(verbatim: Self.prompt).font(.scaled(.heading)).foregroundStyle(Theme.Look.ink3)
                Spacer(minLength: 0)
                if end == nil { SearchFieldKeys() }
            }
            .overlay { if hovering, !waits { Capsule().fill(Theme.Look.hover(material)).allowsHitTesting(false) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.handPlain)
        .accessibilityLabel("Search").accessibilityHint(Self.prompt)
        .lookCastShadow(radius: 13, y: 8)
        // Over the button, not in it: it has buttons of its own.
        .overlay(alignment: .trailing) { end.padding(.trailing, Theme.Space.s4) }
        .onHover { hovering = $0 }
        .opacity(waits ? SettingsStyle.switchDisabledOpacity : 1)
        .disabled(waits)
        .padding(.horizontal, BoardLayout.Search.margin)
    }
}

/// The field's own drawing, one for the field at rest and the one being typed in, so it stands still as Search opens.
struct SearchFieldPill<Content: View>: View {
    var typing = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = Capsule()
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "magnifyingglass").font(.icon(.large, weight: .medium)).foregroundStyle(Theme.Look.ink).accessibilityHidden(true)
            content()
        }
        .padding(.leading, Theme.Space.s5).padding(.trailing, Theme.Space.s4)
        .frame(maxWidth: BoardLayout.Search.width).frame(height: BoardLayout.Search.height)
        .background(Theme.Look.Board.tile, in: shape)
        .overlay(shape.strokeBorder(typing ? Theme.Look.data : Theme.Look.border, lineWidth: typing ? BoardLayout.selectedRing : 1).allowsHitTesting(false))
    }
}

/// ⌘K at the field's end: it opens Search, and closes it.
struct SearchFieldKeys: View {
    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            SearchKeyCap(key: "⌘")
            SearchKeyCap(key: "K")
        }
    }
}
