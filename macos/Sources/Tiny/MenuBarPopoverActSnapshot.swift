#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes of picking a row and acting on it in the new popover (feature upgrades plan task 09, UG-PO7, UG-PO8): CPU, RAM and Battery with
/// the top row picked, a refused app picked (no Quit), a long name, the window's confirmation standing over the popover, and the result
/// line after a Quit. In the whole frame, on the page scenes' mock data; nothing reads the Mac and nothing quits.
extension Main {
    static let popoverActScenes: Set<SnapshotScene> = [
        .popoverActCPU, .popoverActRAM, .popoverActBattery, .popoverActRefused, .popoverActLongName, .popoverActConfirm, .popoverActResult
    ]

    @MainActor static func renderPopoverAct(_ scene: SnapshotScene, to url: URL) async throws {
        for source in PopoverPageFixture.iconSources {
            _ = await ItemIconLoader.shared.load(source, points: CGSize(width: PopoverMetrics.logo, height: PopoverMetrics.logo), scale: 2)
        }
        let margin = Theme.Space.s4
        try await render(PopoverActScene(scene: scene).padding(margin).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.Look.page),
                         size: NSSize(width: PopoverFrameSize.width + 2 * margin, height: PopoverFrameSize.height + 2 * margin), to: url)
    }
}

private struct PopoverActScene: View {
    let scene: Main.SnapshotScene

    private static let launch = Date(timeIntervalSince1970: 1_000)
    private static let longName = "Microsoft Teams (work or school) Classic Preview"

    private var page: PopoverPage {
        switch scene {
        case .popoverActRAM: .ram
        case .popoverActBattery: .battery
        default: .cpu
        }
    }

    /// The page scenes' mock data with every app's lead process, so a row can be picked; the result scene's Xcode has quit, and the long
    /// scene's busiest app has a long name.
    private var readings: PopoverReadings {
        var readings = PopoverPageFixture.readings(scene: page == .battery ? .popoverPageBattery : .popoverPageCPU)
        if scene == .popoverActLongName, let top = readings.cpuList?.first {
            readings.cpuList = [PopoverApp(id: Self.longName, name: Self.longName, icon: nil, figure: top.figure, share: top.share)]
                + (readings.cpuList?.dropFirst() ?? [])
        }
        if scene == .popoverActResult { readings.cpuList = readings.cpuList?.filter { $0.id != "Xcode" } }
        let names = (readings.cpuList ?? []) + (readings.memoryList ?? [])
        readings.leads = Dictionary(names.enumerated().map { ($1.id, PopoverProcessKey(pid: UInt32(500 + $0), startTime: 1)) },
                                    uniquingKeysWith: { first, _ in first })
        return readings
    }

    private var picking: PopoverPicking {
        let readings = readings
        let list = page == .ram ? readings.memoryList : readings.cpuList
        var picking = PopoverPicking().updated(page: page, visit: 0, rows: readings.pickRows(page, apps: list))
        switch scene {
        case .popoverActRefused:
            picking = picking.picking(PopoverPick(row: .group("Finder"), name: "Finder", key: readings.leads?["Finder"]), page: .cpu, visit: 0)
        case .popoverActResult:
            // Xcode was picked and quit: the next sample has no Xcode, so the pick clears.
            let full = PopoverPageFixture.readings(scene: .popoverPageCPU)
            var before = full
            before.leads = ["Xcode": PopoverProcessKey(pid: 500, startTime: 1)]
            picking = PopoverPicking().updated(page: .cpu, visit: 0, rows: before.pickRows(.cpu, apps: [full.cpuList?.first].compactMap { $0 }))
            picking = picking.updated(page: .cpu, visit: 0, rows: readings.pickRows(.cpu, apps: readings.cpuList))
        default:
            break
        }
        return picking
    }

    /// The window's own answers: Finder is protected; a session has no Quit; every other app may quit.
    private func model(_ pick: PopoverPick?) -> PopoverActionRowModel? {
        let resolution: AppQuit.Resolution? = pick.flatMap { pick in
            guard let id = pick.group else { return nil }
            if id == "Finder" { return .unavailable(ActionCopy.refusal(.protected(name: "Finder"))) }
            return .ready(AppQuitTarget(name: pick.name, bundlePath: "/Applications/\(pick.name).app", pid: 500, launchDate: Self.launch))
        }
        return PopoverActionRowModel(pick: pick, resolution: resolution, blocker: nil)
    }

    private var banner: ActionState.Banner? {
        guard scene == .popoverActResult else { return nil }
        let xcode = AppQuitTarget(name: "Xcode", bundlePath: "/Applications/Xcode.app", pid: 500, launchDate: Self.launch)
        return .notice(ActionCopy.notice(.exited, app: xcode))
    }

    var body: some View {
        let readings = readings
        PopoverTabbedFrame(readings: readings, page: .constant(page), actions: PopoverActions()) {
            PopoverPageContent(page: $0, readings: readings, record: ResourceFixture.record(), actions: PopoverPageActions(), picksRows: true,
                               picking: picking) { _, pick in
                PopoverPickActions(model: model(pick), details: {}, quit: { _ in })
            }
            .overlay { PopoverResultLine(banner: banner) {} }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Look.border))
        .overlay {
            // The standing panel's card, centred on the popover as `ConfirmDialog.present(_:above:)` places it (a render, not the panel).
            if scene == .popoverActConfirm, let target = model(picking.pick)?.quit {
                ConfirmDialogScene(copy: ActionCopy.request(app: target).copy, covers: false) { _ in }
            }
        }
    }
}
#endif
