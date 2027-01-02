import AppKit
import SwiftUI

/// The app's alerts for Settings; `nil` where the app has none (`AlertsSwitch` off, or a scene that gives none).
private struct AlertMonitorKey: EnvironmentKey { static let defaultValue: AlertMonitor? = nil }

extension EnvironmentValues {
    var alertMonitor: AlertMonitor? {
        get { self[AlertMonitorKey.self] }
        set { self[AlertMonitorKey.self] = newValue }
    }
}

/// The `Alert at` field's width (mock `?surface=set`): the level and its steps, then the `Notify` switch, at a row's end. Settings ›
/// Alerts now draws `SettingsLevelStepper`; the field stays for `Scan automatically` on Smart Clean.
enum AlertsLayout {
    static let fieldWidth: CGFloat = 104
    static let noticeHeight: CGFloat = 40
}

/// Settings › Alerts (AL1, AL5; UG-A1): one
/// row per alert with its level where it has one and its `Notify` switch, and one line while macOS has notifications turned off.
struct AlertsSettingsView: View {
    @Environment(\.alertMonitor) private var alerts

    var body: some View {
        SettingsPage(title: "Alerts") {
            if let alerts {
                if alerts.permission == .turnedOff { TurnedOffLine(alerts: alerts) }
                AlertMuteRows()
                ToastsRow(alerts: alerts)
                AlertsList(alerts: alerts)
                AlertTimingRows()
                WarningLevelRows()
            }
        }
        .task { await alerts?.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await alerts?.refreshPermission() }
        }
    }
}

/// AL5: macOS has notifications turned off for TinySift. The switches keep their state; the line says so and opens System Settings.
private struct TurnedOffLine: View {
    let alerts: AlertMonitor

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        HStack(spacing: Theme.Space.s3) {
            LookStateIcon(severity: .warning)
            // Wraps rather than cutting the sentence or the button at the window's narrowest width (720 pt).
            Text(AlertsCopy.turnedOff).font(.scaled(.body, weight: .medium))
                .foregroundStyle(Theme.Look.chipInk).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            LookButton(title: PermissionCopy.openSettings, height: Theme.LookSize.smallControl) { alerts.openSystemSettings() }
                .fixedSize()
        }
        .padding(.leading, Theme.Space.s4).padding(.trailing, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
        .frame(minHeight: AlertsLayout.noticeHeight)
        .background(Theme.Look.chip, in: shape)
        .overlay(shape.strokeBorder(Theme.Look.chipEdge))
        .accessibilityElement(children: .contain)
    }
}

/// menubar-toasts T3: every alert drops a toast under the menu bar item, whatever its `Notify`; one switch turns them all off.
private struct ToastsRow: View {
    let alerts: AlertMonitor

    var body: some View {
        SettingsGroup("Menu bar") {
            SettingsRow(icon: .symbol("menubar.rectangle"), title: AlertsCopy.toastsTitle, note: AlertsCopy.toastsNote) {
                Toggle(AlertsCopy.toastsTitle, isOn: Binding(get: { alerts.toasts }, set: { alerts.setToasts($0) }))
                    .labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
            }
        }
    }
}

private struct AlertsList: View {
    let alerts: AlertMonitor
    @Environment(\.appSettings) private var settings

    var body: some View {
        SettingsGroup("Notify me when") {
            ForEach(AlertKind.rows, id: \.self) { kind in
                row(kind)
                // The disk's other notice, right under its alert; its choice and level sit in Settings › Clean.
                if kind == .diskFull { lowSpace }
            }
        }
    }

    private var lowSpace: some View {
        SettingsRow(icon: .symbol("gauge.with.dots.needle.33percent", tone: Theme.Look.part(0, of: .storage)), title: LowSpaceCopy.title,
                    note: LowSpaceCopy.inAlerts(settings.lowSpaceAction, levelGB: settings.lowSpaceLevelGB)) {
            SettingsSectionButton(title: Self.setInClean, section: .clean, row: LowSpaceCopy.title)
        }
    }

    /// The disk alert's level in free space, the measure of the row under it.
    private func note(_ kind: AlertKind) -> String? {
        guard kind == .diskFull, let level = alerts.level(kind) else { return nil }
        return DiskAlertCopy.freeBytes(atPercentUsed: level, diskBytes: settings.startupDiskBytes).map { DiskAlertCopy.note(ResourceFormat.diskSize($0)) }
    }

    private func row(_ kind: AlertKind) -> some View {
        let title = settings.alertTuning.title(kind)
        return SettingsRow(icon: kind.settingsIcon, title: title, note: note(kind)) {
            if kind == .scheduledScan {
                // The scan alert's level and switch sit with the schedule, in Settings › Clean (release 0.17 B14).
                SettingsSectionButton(title: Self.setInClean, section: .clean)
            } else {
                HStack(spacing: Theme.Space.s3) {
                    if let spec = alerts.levelSpec(kind), let value = alerts.level(kind) {
                        SettingsLevelStepper(title: title, spec: spec, value: value) { alerts.setLevel(kind, $0) }
                    }
                    Toggle("Notify, \(title)", isOn: Binding(get: { alerts.notifies(kind) },
                                                                  set: { on in Task { await alerts.setNotifies(kind, on) } }))
                        .labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
                }
            }
        }
    }

    static let setInClean = "Set in Clean"
}

extension AlertKind {
    /// A row's icon: the page the alert opens, in that page's tone; the agent limits wear the agent's own logo.
    fileprivate var settingsIcon: SettingsIcon {
        switch self {
        case .diskFull: .screen(.storage)
        case .limitLow, .limitRunOut: .tool(.claudeCode)
        case .cpuMaxed: .screen(.cpu)
        case .memoryCritical: .screen(.memory)
        case .hot: .symbol("thermometer.medium")
        case .scheduledScan: .symbol("calendar", tone: Theme.Look.part(0, of: .storage))
        case .lowSpace: .screen(.storage)
        }
    }
}

/// AL7: the Notifications row of Settings › Permissions, after Finder Automation: what macOS reports and `Open System Settings`.
struct NotificationsPermissionRow: View {
    let alerts: AlertMonitor

    var body: some View {
        let permission = alerts.permission
        SettingsStatusCard(symbol: symbol(permission), tint: color(permission), title: "Notifications", status: permission.label) {
            SettingsNote("Lets TinySift tell you when an alert in Settings › Alerts fires. TinySift asks when you turn an alert on.")
            SettingsExternalButton(title: PermissionCopy.openSettings) { alerts.openSystemSettings() }
                .accessibilityLabel("\(PermissionCopy.openSettings) for Notifications")
        }
        .task { await alerts.refreshPermission() }
    }

    private func symbol(_ permission: NotificationPermission) -> String {
        switch permission {
        case .allowed: "checkmark.circle"
        case .turnedOff: "exclamationmark.triangle"
        case .notAsked: "questionmark.circle"
        }
    }

    private func color(_ permission: NotificationPermission) -> Color {
        switch permission {
        case .allowed: Theme.Look.ok
        case .turnedOff: Theme.Look.warning
        case .notAsked: Theme.Look.ink3
        }
    }
}
