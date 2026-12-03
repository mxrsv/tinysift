#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Scenes for the new popover's frame (feature upgrades plan task 07): every tab with its dot, the Clean rail with and without news, the
/// footer with and without `N alerts`, a short screen and a Mac without a battery, each with its page (task 08) in the slot. Sample
/// data only; nothing reads the Mac.
extension Main {
    static let popoverFrameScenes: Set<SnapshotScene> = [
        .popoverFrameCPU, .popoverFrameRAM, .popoverFrameAgents, .popoverFrameNetwork, .popoverFrameDisk, .popoverFrameBattery,
        .popoverFrameCalm, .popoverFrameShort, .popoverFrameNoBattery
    ]

    @MainActor static func renderPopoverFrame(_ scene: SnapshotScene, to url: URL) async throws {
        let margin = Theme.Space.s4
        let height = PopoverFrameScene.height(scene)
        try await render(PopoverFrameScene(scene: scene).padding(margin).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.Look.page),
                         size: NSSize(width: PopoverFrameSize.width + 2 * margin, height: height + 2 * margin), to: url)
    }
}

private struct PopoverFrameScene: View {
    let scene: Main.SnapshotScene

    /// A 1024 × 640 screen (AC-PO9): its visible frame under the menu bar and above a Dock.
    static let shortScreen: CGFloat = 556

    static func height(_ scene: Main.SnapshotScene) -> CGFloat {
        PopoverFrameSize.height(visible: scene == .popoverFrameShort ? shortScreen : nil)
    }

    private var page: PopoverPage {
        switch scene {
        case .popoverFrameRAM: .ram
        case .popoverFrameAgents: .agents
        case .popoverFrameNetwork: .network
        case .popoverFrameDisk: .disk
        case .popoverFrameBattery: .battery
        default: .cpu
        }
    }

    /// The mock's state: CPU and Network calm, memory pressure and a fired run-out episode amber, the disk almost full; space found by
    /// the last scan, three app updates and three worktrees that can go. `calm` has no warning and nothing waiting.
    private var readings: PopoverReadings {
        guard scene != .popoverFrameCalm else {
            var calm = PopoverPageFixture.lists(PopoverFixture.readings())
            calm.cleanTotal = nil
            calm.appUpdates = 0
            return calm
        }
        var readings = PopoverPageFixture.lists(PopoverFixture.readings(low: true))
        readings.pressure = .warning
        readings.runOuts = [AttentionRunOut(tool: .claudeCode, window: "5-hour")]
        readings.appUpdates = 3
        readings.worktreesToGo = 3
        readings.worktreesToGoBytes = 4_100_000_000
        if scene == .popoverFrameNoBattery { readings.battery = nil }
        return readings
    }

    var body: some View {
        PopoverTabbedFrame(readings: readings, page: .constant(page), actions: PopoverActions(), height: Self.height(scene)) {
            PopoverPageContent(page: $0, readings: readings, record: ResourceFixture.record(), actions: PopoverPageActions())
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Look.border))
    }
}
#endif
