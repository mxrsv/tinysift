import AppKit
import SwiftUI

/// Settings › Clean's `Scan automatically` (release 0.17 B14): the whole schedule in four rows. How often, with the next scan's day under it;
/// then, while it is on, when to notify, the hour it waits for and power. It writes settings and the scan alert's level and switch, never a
/// scan: `ScheduledScan` decides when the read-only scan runs, so it can change at any time. The Smart Clean sheet's `Auto:` button
/// (`BoardScheduleButton`) sets the same `AppSettings.scanSchedule`.
struct ScanAutomaticallySettings: View {
    let clean: CleanState
    let permissions: PermissionsState
    var store = ScheduledScanStore()
    var hasBattery = NavigationSections.macHasBattery
    var power: any PowerSource = SystemPowerSource()
    @Environment(\.appSettings) private var settings
    @Environment(\.alertMonitor) private var alerts

    /// The line under `How often` follows the clock and the charger.
    private static let refresh: TimeInterval = 60

    var body: some View {
        SettingsGroup(ScanScheduleCopy.title) {
            TimelineView(.periodic(from: .now, by: Self.refresh)) { context in
                if DeeperSettingsSwitch.isOn {
                    // Five steps are too wide for a segmented control at the window's narrowest.
                    SettingsRow(icon: .symbol("calendar"), title: ScanScheduleCopy.howOften, note: facts.note(now: context.date)) {
                        LookMenuButton(items: ScanSchedule.offered.map { step in
                            LookMenuItem(title: step.title, checked: step == settings.scanSchedule) { pick(step) }
                        }, label: ScanScheduleCopy.howOften, title: settings.scanSchedule.title).fixedSize()
                    }
                } else {
                    SettingsChoiceRow(icon: .symbol("calendar"), title: ScanScheduleCopy.howOften, note: facts.note(now: context.date),
                                      values: ScanSchedule.offered, label: \.title,
                                      selection: Binding(get: { settings.scanSchedule }, set: { pick($0) }))
                }
            }
            if settings.scanSchedule != .off {
                if ScheduledCleanSwitch.isOn {
                    SettingsSwitchRow(title: ScheduledCleanCopy.row, isOn: Binding(
                        get: { settings.scanAlsoCleans }, set: { settings.scanAlsoCleans = $0 }), icon: .symbol("trash"))
                }
                if let alerts { notify(alerts) }
                SettingsRow(icon: .symbol("clock"), title: ScanScheduleCopy.notBefore) {
                    LookMenuButton(items: hourItems, label: ScanScheduleCopy.notBefore,
                                   title: settings.scanHour.map(ScanScheduleCopy.clock) ?? ScanScheduleCopy.noHour).fixedSize()
                }
                if hasBattery {
                    SettingsSwitchRow(title: ScanScheduleCopy.power, isOn: Binding(
                        get: { settings.scanNeedsPower }, set: { settings.scanNeedsPower = $0 }), icon: .symbol("bolt"))
                }
            }
        }
        // What macOS allows, read when the page shows and when TinySift comes back, as Alerts does.
        .task { await alerts?.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await alerts?.refreshPermission() }
        }
    }

    private func pick(_ schedule: ScanSchedule) {
        if let alerts {
            Task { await alerts.setScanSchedule(schedule) }
        } else {
            settings.scanSchedule = schedule
        }
    }

    private var facts: ScanScheduleFacts {
        ScanScheduleFacts(schedule: settings.scanSchedule, hour: settings.scanHour, needsPower: settings.scanNeedsPower, hasBattery: hasBattery,
                          onMains: power.isOnMains, lastFinished: ScheduledScan.lastFinished(lastScan: clean.lastScan?.finishedAt, store: store),
                          lastAttempt: store.lastAttemptAt, scanning: clean.phase == .scanning, asksAccess: permissions.asksBeforeScan,
                          alsoCleans: ScheduledCleanSwitch.isOn && settings.scanSchedule != .off && settings.scanAlsoCleans)
    }

    /// `Not set`, then the day's hours under a line.
    private var hourItems: [LookMenuItem] {
        let picked = settings.scanHour
        return [LookMenuItem(title: ScanScheduleCopy.noHour, checked: picked == nil) { settings.scanHour = nil }]
            + (0...23).map { hour in
                LookMenuItem(title: ScanScheduleCopy.clock(hour), checked: picked == hour, section: ScanScheduleCopy.notBefore) {
                    settings.scanHour = hour
                }
            }
    }

    @ViewBuilder private func notify(_ alerts: AlertMonitor) -> some View {
        let kind = AlertKind.scheduledScan
        let on = alerts.notifies(kind)
        SettingsRow(icon: .symbol("bell"), title: ScanScheduleCopy.notify, note: on ? AlertTuningCopy.held(settings.alertMute) : nil) {
            HStack(spacing: Theme.Space.s3) {
                if let spec = kind.level, let value = alerts.level(kind) {
                    SettingsLevelStepper(title: kind.title, spec: spec, value: value) { alerts.setLevel(kind, $0) }
                }
                Toggle("Notify, \(kind.title)", isOn: Binding(get: { on }, set: { new in Task { await alerts.setNotifies(kind, new) } }))
                    .labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
            }
        }
        // The switch is on and nothing would arrive: said here, with the way out. A schedule kept from 0.16 was never asked about.
        if on, alerts.permission != .allowed {
            let asked = alerts.permission == .turnedOff
            SettingsRow(icon: .symbol(Severity.warning.symbol, tone: Theme.Look.warning), title: asked ? AlertsCopy.turnedOff : ScanScheduleCopy.notAsked) {
                SettingsButton(title: asked ? PermissionCopy.openSettings : ScanScheduleCopy.allow) {
                    if asked { alerts.openSystemSettings() } else { Task { await alerts.turnOnNotifications() } }
                }
            }
        }
    }
}
