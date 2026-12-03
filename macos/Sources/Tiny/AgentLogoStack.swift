import SwiftUI

/// The logos of the tools running, stacked like avatars (stats pages BL3, BL4): the folded `Agents · N` row, the Agents suspect
/// card, idle repo rows and a session popover's header. Each logo sits in a tile-coloured disc with a ring of the surface
/// under it, so an overlap still reads as two marks.
struct AgentLogoStack: View {
    let tools: [AgentTool]
    /// One disc's diameter: 30 pt on a card, 20 pt in a dense row.
    var size: CGFloat = 30
    /// The surface the stack sits on, which the ring cuts into the disc before it.
    var ring: Color = Theme.Look.page

    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(tools, id: \.self) { tool in
                ToolLogo(tool: tool, size: size * 0.55)
                    .frame(width: size, height: size)
                    .background { Circle().fill(Theme.Look.page).overlay(Circle().strokeBorder(Theme.Look.border)) }
                    .background { Circle().fill(ring).padding(-2) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tools.map(\.displayName).joined(separator: " and "))
    }
}
