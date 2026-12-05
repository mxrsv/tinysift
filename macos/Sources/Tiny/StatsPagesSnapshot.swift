#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Specimens of the stats pages' shared blocks: the agent logos and the sidebar's search button and Agents row, on the mocks' sample
/// data. Nothing reads the Mac. Each renders dark and light.
extension Main {
    static let statsPagesScenes: Set<SnapshotScene> = [.statsPagesLogos, .statsPagesSidebar]

    @MainActor static func renderStatsPages(_ scene: SnapshotScene, to url: URL) async throws {
        try await render(StatsPagesGallery(scene: scene).padding(Theme.Space.s6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Theme.Look.page),
                         size: StatsPagesGallery.size(of: scene), to: url)
    }
}

/// One scene's blocks, at the width of the mocks' content panel.
private struct StatsPagesGallery: View {
    let scene: Main.SnapshotScene

    static func size(of scene: Main.SnapshotScene) -> NSSize {
        scene == .statsPagesLogos ? NSSize(width: 520, height: 220) : NSSize(width: 640, height: 220)
    }

    var body: some View {
        if scene == .statsPagesLogos { logos } else { StatsPagesSidebarFixture() }
    }

    /// BL3 and BL4: the stacked logos on a card and in a dense row, one and two tools, and an agent row mark now drawn as its logo.
    private var logos: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            HStack(spacing: Theme.Space.s5) {
                AgentLogoStack(tools: [.claudeCode, .codex])
                AgentLogoStack(tools: [.claudeCode])
                AgentLogoStack(tools: [.codex])
                AgentLogoStack(tools: [.claudeCode, .codex], size: 20)
            }
            HStack(spacing: Theme.Space.s3) {
                StatsRowIconView(icon: .tools([.claudeCode, .codex]))
                Text(verbatim: ResourceTable.agentsName(count: 21)).font(.scaled(.body))
                Spacer(minLength: 0)
                StatsRowIconView(icon: .agent(.claudeCode))
                Text(verbatim: "claude").font(.scaled(.body))
                StatsRowIconView(icon: .agent(.codex))
                Text(verbatim: "codex").font(.scaled(.body))
            }
        }
        .padding(Theme.Space.s5).statsSurface()
    }
}

/// SB1 and SB2: the sidebar's search field-button and Agents row as a development build draws them, beside the `Nodes` candidates
/// and the mock's own SVG for the owner's pick (open question 8).
private struct StatsPagesSidebarFixture: View {
    @State private var state = AppState()

    /// The mock's `Nodes` (`shared/shell.js`), drawn the way the sidebar draws a symbol.
    private static let mockNodes: NSImage? = {
        let svg = """
            <svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="1.7" \
            stroke-linecap="round" stroke-linejoin="round"><circle cx="6" cy="7" r="2.2"/><circle cx="18" cy="7" r="2.2"/>\
            <circle cx="12" cy="18" r="2.2"/><path d="M8.2 7h7.6M7.06 8.94l3.88 7.12M16.94 8.94l-3.88 7.12"/></svg>
            """
        let image = NSImage(data: Data(svg.utf8))
        image?.isTemplate = true
        return image
    }()

    private static let candidates = [StatsPagesSwitch.nodesSymbol, "point.3.filled.connected.trianglepath.dotted", "circle.hexagongrid"]

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s6) {
            VStack(alignment: .leading, spacing: 10) {
                SidebarSearchButton(state: state)
                SidebarRow(state: state, screen: .agents)
            }
            .frame(width: 220)
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                Text(verbatim: "Nodes candidates").font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                HStack(spacing: Theme.Space.s5) {
                    candidate("Mock") {
                        if let image = Self.mockNodes { Image(nsImage: image).renderingMode(.template).resizable().frame(width: 18, height: 18) }
                    }
                    ForEach(Self.candidates, id: \.self) { name in
                        candidate(name) { Image(systemName: name).font(.icon(.medium)) }
                    }
                }
            }
        }
        .foregroundStyle(Theme.textSecondary)
        .onAppear { state.statsRegions = StatsPagesSwitch.built }
    }

    private func candidate<Mark: View>(_ name: String, @ViewBuilder mark: () -> Mark) -> some View {
        VStack(spacing: 6) {
            mark().frame(width: 28, height: 28).background(Theme.soft, in: RoundedRectangle(cornerRadius: 7))
            Text(verbatim: name).font(.scaled(.micro)).foregroundStyle(Theme.textMuted).lineLimit(2).multilineTextAlignment(.center)
                .frame(width: 96)
        }
    }
}
#endif
