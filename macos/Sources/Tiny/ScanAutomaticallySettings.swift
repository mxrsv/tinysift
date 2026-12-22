import SwiftUI

/// Settings › Clean's `Scan automatically` (release 0.17 B14): the whole schedule. The three steps; while one is picked, `Time`, `Only on
/// power` (a Mac with a battery) and `Notify when it finds`; then what the schedule did and will do. It writes settings and the scan alert's
/// level and switch, never a scan: `ScheduledScan` decides when the read-only scan runs, so it can change at any time.
struct ScanAutomaticallySettings: View {
    let clean: CleanState
    var store = ScheduledScanStore()
    var hasBattery = NavigationSections.macHasBattery
    var power: any PowerSource = SystemPowerSource()
    @Environment(\.appSettings) private var settings
    @Environment(\.alertMonitor) private var alerts

    private static let refresh: TimeInterval = 60

    var body: some View {
        SettingsGroup(ScanScheduleCopy.title) {
            SettingsChoiceRow(icon: .symbol("calendar"), title: ScanScheduleCopy.howOften, note: ScanScheduleCopy.note,
                              values: ScanSchedule.allCases, label: \.title,
                              selection: Binding(get: { settings.scanSchedule }, set: { settings.scanSchedule = $0 }))
            if settings.scanSchedule != .off {
                SettingsRow(icon: .symbol("clock"), title: ScanScheduleCopy.time) {
                    LookMenuButton(items: hourItems, label: ScanScheduleCopy.time,
                                   title: settings.scanHour.map(ScanScheduleLines.clock) ?? ScanScheduleCopy.anyTime).fixedSize()
                }
                if hasBattery {
                    SettingsSwitchRow(title: ScanScheduleCopy.power, isOn: Binding(
                        get: { settings.scanNeedsPower }, set: { settings.scanNeedsPower = $0 }), icon: .symbol("bolt"))
                }
                if let alerts { notify(alerts) }
                TimelineView(.periodic(from: .now, by: Self.refresh)) { context in status(now: context.date) }
            }
        }
        // What macOS allows, read when the page shows and when TinySift comes back, as Alerts does.
        .task { await alerts?.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await alerts?.refreshPermission() }
        }
    }

    /// `Any time`, then the day's hours under their heading.
    private var hourItems: [LookMenuItem] {
        let picked = settings.scanHour
        return [LookMenuItem(title: ScanScheduleCopy.anyTime, checked: picked == nil) { settings.scanHour = nil }]
            + (0...23).map { hour in
                LookMenuItem(title: ScanScheduleLines.clock(hour), checked: picked == hour, section: ScanScheduleCopy.hoursHeading) {
                    settings.scanHour = hour
                }
            }
    }

    @ViewBuilder private func notify(_ alerts: AlertMonitor) -> some View {
        let kind = AlertKind.scheduledScan
        let on = alerts.notifies(kind)
        SettingsRow(icon: .symbol("bell"), title: ScanScheduleCopy.notify) {
            HStack(spacing: Theme.Space.s3) {
                if let spec = kind.level, let value = alerts.level(kind) {
                    SettingsLevelStepper(title: kind.title, spec: spec, value: value) { alerts.setLevel(kind, $0) }
                }
                Toggle("Notify, \(kind.title)", isOn: Binding(get: { on }, set: { new in Task { await alerts.setNotifies(kind, new) } }))
                    .labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
            }
        }
        if on, alerts.permission == .turnedOff {
            SettingsRow(icon: .symbol(Severity.warning.symbol, tone: Theme.Look.warning), title: AlertsCopy.turnedOff) {
                SettingsButton(title: PermissionCopy.openSettings) { alerts.openSystemSettings() }
            }
        }
    }

    private func status(now: Date) -> some View {
        let last = ScanScheduleLines.last(lastScan: clean.lastScan, lastRunAt: store.lastRunAt)
        let next = ScanScheduleLines.next(schedule: settings.scanSchedule, hour: settings.scanHour, needsPower: settings.scanNeedsPower,
                                          hasBattery: hasBattery,
                                          lastFinished: ScheduledScan.lastFinished(lastScan: clean.lastScan?.finishedAt, store: store),
                                          lastAttempt: store.lastAttemptAt, scanning: clean.phase == .scanning, onMains: power.isOnMains, now: now)
        let lines = [last, next].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { index in
                SettingsRow(icon: icon(lines[index].mark), title: lines[index].what,
                            value: lines[index].detail.isEmpty ? nil : lines[index].detail)
                    .accessibilityElement(children: .combine)
            }
        }
    }

    private func icon(_ mark: ScanScheduleLine.Mark) -> SettingsIcon {
        switch mark {
        case .done: .symbol("checkmark.circle")
        case .next: .symbol("clock.arrow.2.circlepath")
        case .running: .symbol("magnifyingglass")
        case .missed: .symbol("clock.arrow.circlepath")
        case .waitsPower: .symbol("bolt.fill", tone: Theme.Look.warning)
        case .failed: .symbol(Severity.warning.symbol, tone: Theme.Look.warning)
        }
    }
}
