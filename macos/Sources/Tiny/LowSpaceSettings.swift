import AppKit
import SwiftUI

/// Settings › Clean's `When space runs low` (spec 2026-12-27-low-space-clean): what to do, then the free space it starts under. It writes
/// settings, never a scan: `LowSpaceWatch` decides when one runs. `Clean for me` is set only once its question is answered.
struct LowSpaceSettings: View {
    let clean: CleanState
    let permissions: PermissionsState
    /// The startup disk's free space as the app last read it; nil until then.
    var free: () -> UInt64? = { nil }
    @Environment(\.appSettings) private var settings
    @Environment(\.alertMonitor) private var alerts

    var body: some View {
        SettingsGroup(LowSpaceCopy.title) {
            SettingsChoiceRow(icon: .symbol("internaldrive"), title: LowSpaceCopy.row,
                              note: LowSpaceCopy.note(settings.lowSpaceAction, waitsForFirstScan: waitsForFirstScan),
                              values: LowSpaceAction.allCases, label: \.title,
                              selection: Binding(get: { settings.lowSpaceAction }, set: { pick($0) }))
                .settingsFoundMark(LowSpaceCopy.title)
            if settings.lowSpaceAction != .off {
                SettingsRow(icon: .symbol("gauge.with.dots.needle.33percent"), title: LowSpaceCopy.level,
                            note: free().map { LowSpaceCopy.freeNow(ResourceFormat.diskSize($0)) }) {
                    SettingsLevelStepper(title: LowSpaceCopy.level, spec: AppSettings.lowSpaceLevel, value: settings.lowSpaceLevelGB) {
                        settings.lowSpaceLevelGB = $0
                    }
                }
                if let alerts { SettingsNotificationsRow(alerts: alerts) }
            }
        }
    }

    private var waitsForFirstScan: Bool {
        ScheduledScanRule.waitsForFirstScan(asksAccess: permissions.asksBeforeScan, lastFinished: clean.lastScan?.finishedAt)
    }

    private func pick(_ action: LowSpaceAction) {
        guard action != settings.lowSpaceAction else { return }
        guard action == .clean else { return choose(action) }
        guard ConfirmDialog.isFree else { return }
        ConfirmDialog.present(LowSpaceCopy.confirmation(levelGB: settings.lowSpaceLevelGB), on: ConfirmDialog.hostWindow()) { response in
            if response == .confirm { choose(.clean) }
        }
    }

    private func choose(_ action: LowSpaceAction) {
        if let alerts {
            Task { await alerts.setLowSpaceAction(action) }
        } else {
            settings.lowSpaceAction = action
        }
    }
}

/// Something in this group notifies and nothing would arrive: said here, with the way out. A schedule kept from 0.16 was never asked about.
struct SettingsNotificationsRow: View {
    let alerts: AlertMonitor

    var body: some View {
        if alerts.permission != .allowed {
            let asked = alerts.permission == .turnedOff
            SettingsRow(icon: .symbol(Severity.warning.symbol, tone: Theme.Look.warning), title: asked ? AlertsCopy.turnedOff : ScanScheduleCopy.notAsked) {
                SettingsButton(title: asked ? PermissionCopy.openSettings : ScanScheduleCopy.allow) {
                    if asked { alerts.openSystemSettings() } else { Task { await alerts.turnOnNotifications() } }
                }
            }
        }
    }
}
