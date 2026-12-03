import SwiftUI
import TinyEngine

/// The small-caps caption of a tile, with an optional leading symbol, and, at the end, its status pill.
struct TileHeader<Trailing: View>: View {
    let title: String
    var symbol: String?
    @ViewBuilder var trailing: Trailing
    @Environment(\.severity) private var severity

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(title).tracking(0.5).textCase(.uppercase)
            }
            .font(.scaled(.caption, weight: .semibold)).foregroundStyle(severity.quietTextColor)
            Spacer(minLength: Theme.Space.s2)
            trailing
        }.frame(minHeight: 20)
    }
}

extension View {
    /// One segment of the strip: its padding and, when its reading is not normal, the tone's wash and edge that a
    /// whole `Tile` would take. The outer corners follow the tile; the inner ones stay square.
    fileprivate func segment(_ severity: Severity, edge: HorizontalEdge?) -> some View {
        let radius = Theme.radius
        let shape = UnevenRoundedRectangle(topLeadingRadius: edge == .leading ? radius : 0, bottomLeadingRadius: edge == .leading ? radius : 0,
                                           bottomTrailingRadius: edge == .trailing ? radius : 0, topTrailingRadius: edge == .trailing ? radius : 0)
        return padding(Theme.Space.s5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.severity, severity)
            .background {
                if let tone = severity.tone {
                    shape.fill(LinearGradient(stops: [.init(color: tone.lit.opacity(0.15), location: 0), .init(color: .clear, location: 0.75)],
                                              startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay { if let tone = severity.tone { shape.strokeBorder(tone.lit.opacity(0.5)) } }
    }
}
