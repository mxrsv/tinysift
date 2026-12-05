import SwiftUI

/// A row's icon, from what the page says it is. Every mark is one size (the owner's call on 2026-11-22): a tool's logo and a symbol's
/// ink fill the box an app icon's artwork fills in the same square (`IconArtwork.share`), so no row's mark reads larger than the next.
struct StatsRowIconView: View {
    let icon: StatsRowIcon
    var size = Theme.LookSize.rowMark

    var body: some View {
        let art = size * IconArtwork.share
        switch icon {
        // A process with no icon of its own (a macOS service, a command-line tool, `Other`): the glyph alone, no tile.
        case .item(.symbol(let name)): RowSymbolMark(name: name, art: art).frame(width: size, height: size)
        case .item(let source): ItemIcon(source: source, size: CGSize(width: size, height: size), rowMark: true)
        case .tool(let tool): ToolLogo(tool: tool, size: art).frame(width: size, height: size)
        case .agent(let tool):
            if StatsPagesSwitch.replacesAgentGlyph {
                ToolLogo(tool: tool, size: art).frame(width: size, height: size)
            } else {
                StatsGlyphView(glyph: .agents, size: art).foregroundStyle(tool.tone.mark).frame(width: size, height: size)
            }
        case .tools(let tools): AgentLogoStack(tools: tools, size: size + 2).frame(height: size)
        case .none: Color.clear.frame(width: size, height: size)
        }
    }
}

/// A symbol standing in a row of app icons: the glyph alone, its ink as wide as an app icon's artwork.
struct RowSymbolMark: View {
    let name: String
    /// The side of an app icon's artwork in this row.
    let art: CGFloat

    var body: some View {
        Group {
            if let image = IconArtwork.symbol(name, ink: art) {
                Image(nsImage: image).renderingMode(.template)
            } else {
                Image(systemName: name).resizable().scaledToFit().frame(width: art, height: art)
            }
        }
        .foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
    }
}
