#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the Battery screen (plan T8b), on sample data from the approved window mock. Nothing reads the Mac.
extension Main {
    static let batteryScenes: Set<SnapshotScene> = [
        .batteryOn, .batteryLow, .batteryCharging, .batteryPlugged, .batteryCollecting, .batteryQuiet, .batteryUnavailable, .batteryHidden,
        .batteryUnreadable, .batteryGap
    ]

    @MainActor static func renderBattery(_ scene: SnapshotScene, to url: URL) async throws {
        for source in ResourceFixture.iconSources {
            _ = await ItemIconLoader.shared.load(source, points: CGSize(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark), scale: 2)
        }
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: markers) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: markers))
        // The narrowest the window allows beside a default sidebar, its header taken out.
        try await render(BatteryScene(scene: scene, actions: actions).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.page),
                         size: NSSize(width: 1012, height: 636), to: url)
    }
}

/// The four power states of the mock, as the shared layer would word them, and the record that led to each.
enum BatteryFixture {
    struct Power {
        let headline: BatteryHeadline
        let record: MachineRecord
    }

    private static let now = ResourceFixture.now

    /// Six hours at the record's cadence, `level` given the hours back from now; `gap` leaves out what a sleep would.
    private static func record(gap: Bool = false, _ sample: (_ hoursBack: Double) -> (percent: Double, onBattery: Bool)) -> MachineRecord {
        var record = MachineRecord()
        let count = Int(MachineRecord.window / MachineRecord.sampleInterval)
        for index in 0...count {
            let back = Double(count - index) * MachineRecord.sampleInterval
            if gap, back > 4.6 * 3600, back < 5.1 * 3600 { continue }
            let reading = sample(back / 3600)
            record.append(MachineSample(at: now.addingTimeInterval(-back), cpu: nil, memoryUsed: nil, batteryPercent: reading.percent, onBattery: reading.onBattery))
        }
        return record
    }

    static func power(of scene: Main.SnapshotScene) -> Power {
        switch scene {
        case .batteryLow:
            // 12% and falling 30% an hour: 24 minutes left, and the system's own low warning.
            Power(headline: BatteryHeadline(percent: 12, state: .low, minutes: 24),
                  record: record { back in (min(12 + 30 * back, 100), 12 + 30 * back < 100) })
        case .batteryCharging:
            // Down from 90% to 10% over the first hours, then the charger for the last 72 minutes: 58% now, full in 48 minutes.
            Power(headline: BatteryHeadline(percent: 58, state: .charging, minutes: 48),
                  record: record { back in back > 1.2 ? (10 + (back - 1.2) * 80 / 4.8, true) : (58 - 40 * back, false) })
        case .batteryPlugged:
            Power(headline: BatteryHeadline(percent: 80, state: .pluggedNotCharging, minutes: nil), record: record { _ in (80, false) })
        case .batteryUnreadable:
            Power(headline: BatteryHeadline(percent: nil, state: nil, minutes: nil), record: MachineRecord())
        default:
            // 72% and falling 14% an hour for the last two hours, on the charger before that.
            Power(headline: BatteryHeadline(percent: 72, state: .onBattery, minutes: 180),
                  record: record(gap: scene == .batteryGap) { back in (min(72 + 14 * back, 100), 72 + 14 * back < 100) })
        }
    }

    /// Who spent the most, as shares of the leader's energy. Names that the sample data does not have are skipped.
    private static let shares: [(name: String, ratio: Double)] = [
        ("Visual Studio Code", 1), ("tinysift-core", 0.78), ("Google Chrome", 0.55), ("tinysift", 0.47), ("Postman", 0.31), ("sample-api", 0.24),
        ("Safari", 0.15), ("WindowServer", 0.12), ("Spotify", 0.06), ("mds_stores", 0.05), ("Discord", 0.04), ("Cursor", 0.03), ("Linear", 0.02)
    ]

    /// The ranking over the sample table's own row ids, so each row opens its real pane.
    static func ranked(_ table: ResourceTable) -> [BatteryAppRow] {
        let known = Dictionary(table.rows(for: .cpu).map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })
        return shares.compactMap { share in known[share.name].map { (share.name, $0, share.ratio) } }.enumerated().map { place, entry in
            BatteryAppRow(id: entry.1, name: entry.0, icon: nil, tool: nil, place: place + 1, ratio: entry.2, cpuPercent: nil)
        }
    }

    static func apps(of scene: Main.SnapshotScene, table: ResourceTable) -> BatteryApps {
        switch scene {
        case .batteryCollecting: .collecting
        case .batteryQuiet: .quiet
        case .batteryUnavailable: .unavailable
        case .batteryHidden: .hidden
        default: .ranked(ranked(table))
        }
    }
}

private struct BatteryScene: View {
    let scene: Main.SnapshotScene
    let actions: ActionState

    var body: some View {
        let power = BatteryFixture.power(of: scene)
        let table = ResourceFixture.table()
        BatteryStatsPage(headline: power.headline, drain: BatteryDrain.measure(power.record), record: power.record,
                         apps: BatteryFixture.apps(of: scene, table: table), table: table, actions: actions, sampledAt: ResourceFixture.now,
                         range: scene == .batteryGap ? .sixHours : .oneHour)
    }
}
#endif
