#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Scenes for `Scan automatically` (R1, R9, R10): the card alone in Smart Clean's right
/// column, at a 1180 pt window's width and (`-narrow`) the 1024 pt minimum's, on a fixed clock, a fake power source, a fake notifier and a
/// throwaway store. A scene render, not the running app.
extension Main {
    static let scanAutomaticallyScenes: Set<SnapshotScene> = Set(ScanAutomaticallyShot.all.keys)

    @MainActor static func renderScanAutomatically(_ scene: SnapshotScene, to url: URL) async throws {
        guard let shot = ScanAutomaticallyShot.all[scene] else { throw CocoaError(.fileNoSuchFile) }
        let domain = "tinysift-scan-automatically-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let settings = AppSettings(defaults: defaults)
        settings.scanSchedule = shot.schedule
        settings.scanHour = shot.hour
        let store = ScheduledScanStore(defaults: defaults)
        let now = ScanAutomaticallyShot.now
        let day: TimeInterval = 24 * 60 * 60
        // The last scan: yesterday by default; eight days ago for a due or missed one.
        let finished = now - (shot.due ? 8 * day : day)
        let lastScan = CleanLastScan(bytes: shot.found, isLowerBound: false, finishedAt: finished, isUpperBound: shot.upTo)
        store.lastRunAt = finished
        if shot.failed { store.lastAttemptAt = now - 2 * 60 * 60 }
        if shot.running { store.lastAttemptAt = now - 60 }
        let alerts = AlertMonitor(settings: settings, notifier: FakeNotifier(status: shot.notificationsOff ? .turnedOff : .allowed))
        if let level = shot.level { alerts.setLevel(.scheduledScan, level) }
        await alerts.refreshPermission()
        let power = ScanAutomaticallyPower(isOnMains: !shot.onBattery)
        let card = ScanAutomaticallyCard(lastScan: lastScan, scanning: shot.running, store: store, hasBattery: shot.battery, power: power, clock: now)
            .frame(width: shot.column)
            .padding(LookFrame.gap)
            .frame(maxHeight: .infinity, alignment: .top)
            .lookSurface(.panel)
            .environment(\.appSettings, settings)
            .environment(\.alertMonitor, alerts)
        try await render(card, size: NSSize(width: shot.column + 2 * LookFrame.gap, height: ScanAutomaticallyShot.height), to: url)
        print("Rendered \(scene.rawValue) (\(shot.schedule.rawValue), a \(Int(shot.column)) pt column) to \(url.path)")
    }
}

@MainActor private final class ScanAutomaticallyPower: PowerSource {
    let isOnMains: Bool
    init(isOnMains: Bool) { self.isOnMains = isOnMains }
}

private struct ScanAutomaticallyShot {
    var schedule = ScanSchedule.weekly
    var hour: Int? = 12
    var battery = true
    var onBattery = false
    var due = false
    var failed = false
    var running = false
    var notificationsOff = false
    var found: UInt64 = 12_400_000_000
    var upTo = false
    var level: Int?
    var column = Self.wide

    /// Smart Clean's right column: 1 part in 3.47 of the page beside the 200 pt sidebar, less its padding and gap (LookSmartCleanPage),
    /// at a 1180 pt window and at the 1024 pt minimum.
    static let wide: CGFloat = 267, narrow: CGFloat = 222
    static let height: CGFloat = 560
    /// Thursday 2026-11-26, 15:00 on this Mac's clock.
    static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 15)) ?? Date()

    static let all: [Main.SnapshotScene: Self] = [
        .scanAutoWeekly: Self(), .scanAutoOff: Self(schedule: .off), .scanAutoMonthly: Self(schedule: .monthly, hour: nil),
        .scanAutoMissed: Self(due: true), .scanAutoPower: Self(hour: nil, onBattery: true, due: true),
        .scanAutoFailed: Self(failed: true), .scanAutoRunning: Self(running: true),
        .scanAutoNotificationsOff: Self(notificationsOff: true), .scanAutoDesktop: Self(hour: nil, battery: false),
        .scanAutoNarrow: Self(hour: 23, failed: true, notificationsOff: true, found: 999_990_000_000, upTo: true, level: 100, column: narrow),
    ]
}
#endif
