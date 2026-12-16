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
                if MenuBarToastSwitch.isOn { ToastsRow(alerts: alerts) }
                AlertsList(alerts: alerts)
            }
        }
        .task { await alerts?.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await alerts?.refreshPermission() }
        }
    }
}

/// The words Settings › Alerts and Smart Clean's `Scan automatically` card share.
enum AlertsCopy {
    static let turnedOff = "Notifications are turned off for TinySift in macOS."
    static let toastsTitle = "Show alerts under the menu bar item"
    static let toastsNote = "Each alert below shows once under TinySift's menu bar item, even when it doesn't notify. Click it to open its reading."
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

    var body: some View {
        SettingsGroup("Notify me when") {
            ForEach(AlertKind.allCases, id: \.self) { kind in row(kind) }
        }
    }

    private func row(_ kind: AlertKind) -> some View {
        SettingsRow(icon: kind.settingsIcon, title: kind.title) {
            if kind == .scheduledScan {
                // R6: the scan alert's level and switch live on Smart Clean's `Scan automatically` card; one place per control.
                LookButton(title: Self.setOnSmartClean, height: Theme.LookSize.smallControl) { alerts.onOpen(.scheduledScan) }
                    .fixedSize()
            } else {
                HStack(spacing: Theme.Space.s3) {
                    if let spec = kind.level, let value = alerts.level(kind) {
                        SettingsLevelStepper(title: kind.title, spec: spec, value: value) { alerts.setLevel(kind, $0) }
                    }
                    Toggle("Notify, \(kind.title)", isOn: Binding(get: { alerts.notifies(kind) },
                                                                  set: { on in Task { await alerts.setNotifies(kind, on) } }))
                        .labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
                }
            }
        }
    }

    static let setOnSmartClean = "Set on Smart Clean"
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
        }
    }
}

/// `Alert at`: the level and its unit in a sunk field, with a step up and a step down inside it. VoiceOver adjusts it as one value.
/// Settings › Alerts draws it 104 pt wide; `Scan automatically` on Smart Clean, in its narrow column, narrower
/// (R5).
struct AlertLevelField: View {
    let title: String
    let spec: AlertLevel
    let value: Int
    var width = AlertsLayout.fieldWidth
    let set: (Int) -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        HStack(spacing: Theme.Space.s1) {
            Text(spec.text(value)).font(.scaled(.caption)).numerals().foregroundStyle(Theme.Look.ink).lineLimit(1)
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                chevron("chevron.up", by: 1)
                chevron("chevron.down", by: -1)
            }
        }
        .padding(.leading, Theme.Space.s2).padding(.trailing, Theme.Space.s1)
        .frame(width: width, height: Theme.LookSize.smallControl)
        .background(Theme.Look.sunk, in: shape)
        .overlay(shape.strokeBorder(Theme.Look.border))
        // One focus stop for the field; the arrow keys step it (WCAG 2.1.1). Space does nothing: a level is never changed by accident.
        .statsActivatable(cornerRadius: Theme.Radius.control) {}
        .onKeyPress(.upArrow) { step(by: 1) }
        .onKeyPress(.downArrow) { step(by: -1) }
        // The pointer targets are the field's two halves, its whole width each, not two 16 × 12 pt chevrons (WCAG 2.5.8).
        .overlay {
            VStack(spacing: 0) {
                half(by: 1)
                half(by: -1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Alert at, \(title)")
        .accessibilityValue(spec.text(value))
        .accessibilityHint("Use the arrow keys or swipe up or down to change it.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(spec.clamped(value + 1))
            case .decrement: set(spec.clamped(value - 1))
            @unknown default: break
            }
        }
    }

    private func step(by delta: Int) -> KeyPress.Result {
        let next = spec.clamped(value + delta)
        if next != value { set(next) }
        return .handled
    }

    private func chevron(_ symbol: String, by delta: Int) -> some View {
        Image(systemName: symbol).font(.icon(.micro, weight: .semibold))
            .foregroundStyle(spec.clamped(value + delta) == value ? Theme.Look.ink3.opacity(LookFieldDim.opacity) : Theme.Look.ink3)
            .frame(width: Theme.Space.s4, height: Theme.LookSize.smallControl / 2)
    }

    private func half(by delta: Int) -> some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture { _ = step(by: delta) }
            .handCursor()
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
