#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Scenes of the popover (spec 2026-12-05-visual-axis-fixes, P1), each at the height the app gives it: the disk nearly full, calm,
/// the Claude limit low (the strip moves above the Disk card), the mock's worst data, a short screen, and the first open before the
/// popover's own sample. Sample data only; nothing reads the Mac.
extension Main {
    static let popoverFrameScenes: Set<SnapshotScene> = [
        .popoverDiskFull, .popoverCalm, .popoverLimit, .popoverWorst, .popoverShort, .popoverFirstOpen
    ]

    @MainActor static func renderPopoverFrame(_ scene: SnapshotScene, to url: URL) async throws {
        for source in PopoverFixture.iconSources {
            _ = await ItemIconLoader.shared.load(source, points: CGSize(width: PopoverLayout.logo, height: PopoverLayout.logo), scale: 2)
        }
        let margin = Theme.Space.s4
        let readings = PopoverFrameScene.readings(scene)
        let height = PopoverFrameSize.height(visible: PopoverFrameScene.visible(scene), rows: readings.searchList?.count)
        try await render(PopoverFrameScene(readings: readings, height: height).padding(margin).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.Look.page),
                         size: NSSize(width: PopoverFrameSize.width + 2 * margin, height: height + 2 * margin), to: url)
    }
}

struct PopoverFrameScene: View {
    let readings: PopoverReadings
    let height: CGFloat

    /// A 1024 × 640 screen (AC-PO9): its visible frame under the menu bar and above a Dock.
    static let shortScreen: CGFloat = 556

    static func visible(_ scene: Main.SnapshotScene) -> CGFloat? { scene == .popoverShort ? shortScreen : nil }

    @MainActor static func readings(_ scene: Main.SnapshotScene) -> PopoverReadings {
        switch scene {
        case .popoverCalm: return PopoverFixture.readings(disk: .calm)
        case .popoverLimit: return PopoverFixture.readings(disk: .calm, limit: true)
        case .popoverWorst: return PopoverFixture.readings(worst: true)
        case .popoverFirstOpen:
            // Before the popover's own sample: the background record's whole-Mac readings, no sessions and no process list yet.
            var readings = PopoverFixture.readings(disk: .calm)
            readings.sessions = nil
            readings.searchList = nil
            return readings
        default: return PopoverFixture.readings()
        }
    }

    var body: some View {
        PopoverFrame(readings: readings, actions: PopoverActions(), height: height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Look.border))
    }
}
#endif
