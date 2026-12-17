#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Specimens of the stats pages' shared blocks: the agent logos, on the mocks' sample
/// data. Nothing reads the Mac. Each renders dark and light.
extension Main {
    static let statsPagesScenes: Set<SnapshotScene> = [.statsPagesLogos]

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
        NSSize(width: 520, height: 220)
    }

    var body: some View {
        logos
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
#endif
