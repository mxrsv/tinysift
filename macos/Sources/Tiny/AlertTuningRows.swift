import SwiftUI

// Settings › Alerts' options for every alert at once (Settings spec S6, S18, S23), behind `DeeperSettingsSwitch`. They write settings only:
// `AlertMonitor` reads them on its next tick.

/// Pause all alerts, then Quiet hours with its two hours.
struct AlertMuteRows: View {
    @Environment(\.appSettings) private var settings

    var body: some View {
        SettingsGroup(AlertTuningCopy.all) {
            SettingsSwitchRow(title: AlertTuningCopy.pause, isOn: Binding(get: { settings.alertsPaused }, set: { settings.alertsPaused = $0 }),
                              icon: .symbol("bell.slash"), note: AlertTuningCopy.pauseNote)
            SettingsSwitchRow(title: AlertTuningCopy.quiet, isOn: Binding(get: { settings.quietHoursOn }, set: { settings.quietHoursOn = $0 }),
                              icon: .symbol("moon"), note: AlertTuningCopy.quietNote)
            if settings.quietHoursOn {
                hour(AlertTuningCopy.quietFrom, settings.quietHours.from, besides: settings.quietHours.to) { settings.quietHours.from = $0 }
                hour(AlertTuningCopy.quietTo, settings.quietHours.to, besides: settings.quietHours.from) { settings.quietHours.to = $0 }
            }
        }
    }

    /// The day's hours but the other end's: the two are never the same hour.
    private func hour(_ title: String, _ value: Int, besides other: Int, set: @escaping (Int) -> Void) -> some View {
        SettingsRow(icon: .symbol("clock"), title: title) {
            LookMenuButton(items: (0...23).filter { $0 != other }.map { hour in
                LookMenuItem(title: ScanScheduleCopy.clock(hour), checked: hour == value) { set(hour) }
            }, label: title, title: ScanScheduleCopy.clock(value)).fixedSize()
        }
    }
}

/// How long and how early: CPU's wait, the wait before the same alert again, and the memory alert's level.
struct AlertTimingRows: View {
    @Environment(\.appSettings) private var settings

    var body: some View {
        SettingsGroup(AlertTuningCopy.timing) {
            SettingsChoiceRow(icon: .screen(.cpu), title: AlertTuningCopy.cpuHold, values: AlertTuning.cpuMinutesChoices, label: AlertTuningCopy.minutes,
                              selection: Binding(get: { settings.alertCPUMinutes }, set: { settings.alertCPUMinutes = $0 }))
            SettingsChoiceRow(icon: .screen(.memory), title: AlertTuningCopy.memory, values: [true, false],
                              label: { $0 ? AlertTuningCopy.memoryWarning : AlertTuningCopy.memoryCritical },
                              selection: Binding(get: { settings.alertMemoryAtWarning }, set: { settings.alertMemoryAtWarning = $0 }))
            SettingsChoiceRow(icon: .symbol("arrow.clockwise"), title: AlertTuningCopy.again, values: AlertTuning.againMinutesChoices,
                              label: AlertTuningCopy.minutes,
                              selection: Binding(get: { settings.alertAgainMinutes }, set: { settings.alertAgainMinutes = $0 }))
        }
    }
}

/// Where CPU and the startup disk turn orange, each under its alert's level.
struct WarningLevelRows: View {
    @Environment(\.appSettings) private var settings

    var body: some View {
        SettingsGroup(AlertTuningCopy.warnings) {
            row(.cpuMaxed, AlertTuningCopy.cpuWarning, .screen(.cpu), \.cpu)
            row(.diskFull, AlertTuningCopy.diskWarning, .screen(.storage), \.disk)
        }
    }

    @ViewBuilder private func row(_ kind: AlertKind, _ title: String, _ icon: SettingsIcon, _ level: WritableKeyPath<WarningLevels, Int>) -> some View {
        if let critical = settings.alertLevels[kind], let spec = WarningLevels.spec(for: kind, under: critical) {
            SettingsRow(icon: icon, title: title, note: AlertTuningCopy.warningsNote) {
                SettingsLevelStepper(title: title, role: "Level", spec: spec, value: settings.warningLevels[keyPath: level]) {
                    settings.warningLevels[keyPath: level] = $0
                }
            }
        }
    }
}
