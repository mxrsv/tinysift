#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Specimen of Smart Clean's broom beside the sidebar's SF Symbols (LV-I3, A4;
/// task 06b): every listed screen's symbol in one row at two sizes, regular and semibold, the broom among them: Smart
/// Clean's `Screen.glyph` is the broom. A scene is a render, not the running app.
extension Main {
    // Look v2 06b
    static let lookV2BroomScenes: Set<SnapshotScene> = [.lookV2Broom]

    @MainActor static func renderLookV2Broom(to url: URL) async throws {
        try await render(LookV2BroomSpecimen().lookAppearance(), size: NSSize(width: 980, height: 400), to: url)
    }
}

private struct LookV2BroomSpecimen: View {
    private let screens = AppState.Screen.listed(batteryListed: true)
    private let weights: [(label: String, weight: Font.Weight)] = [("Regular", .regular), ("Semibold", .semibold)]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            LookV2SpecimenLabel(text: "The sidebar's symbols, each screen in order; Smart Clean is the broom")
            row("Sidebar size (body text)", size: .text(.body))
            row("Large icon", size: .icon(.large))
        }
        .padding(LookFrame.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Look.page)
    }

    private func row(_ title: String, size: GlyphImage.Size) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            LookV2SpecimenLabel(text: title)
            ForEach(weights, id: \.label) { entry in
                HStack(spacing: Theme.Space.s4) {
                    Text(entry.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).frame(width: 64, alignment: .leading)
                    ForEach(screens, id: \.self) { screen in
                        glyph(screen.glyph, size: size, weight: entry.weight)
                    }
                }
            }
        }
    }

    @ViewBuilder private func glyph(_ glyph: Glyph, size: GlyphImage.Size, weight: Font.Weight) -> some View {
        switch size {
        case .text(let step): GlyphImage(glyph, text: step, weight: weight).font(.scaled(step, weight: weight)).frame(width: 28)
        case .icon(let icon): GlyphImage(glyph, icon: icon, weight: weight).frame(width: 36)
        }
    }
}

/// A specimen's caption: what the block below shows.
struct LookV2SpecimenLabel: View {
    let text: String

    var body: some View { Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
}
#endif
