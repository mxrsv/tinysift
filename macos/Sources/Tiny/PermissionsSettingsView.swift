import AppKit
import SwiftUI

/// Read-only permission observations and explicit guides. macOS owns every grant.
struct PermissionsSettingsView: View {
    let permissions: PermissionsState
    /// The Clean session: what its work and the app's other work say about whether a relaunch may happen now (UR-G5).
    let clean: CleanState
    /// How the app starts its new copy and quits; a check or scene passes a fake.
    var relauncher: any AppRelauncher = SystemAppRelauncher()
    /// How the last click on `Quit & Reopen TinySift` ended, when it did not relaunch: the row says why under its buttons.
    @State private var relaunchOutcome: AppRelaunch.Outcome?
    @FocusState private var guideFocus: PermissionKind?
    @State private var lastGuide: PermissionKind?
    /// The app's alerts: with them the page ends with the Notifications row (AL7).
    @Environment(\.alertMonitor) private var alerts

    var body: some View {
        SettingsPage(title: "Permissions") {
            SettingsGroup(title: "Access", trailing: { SettingsButton(title: PermissionCopy.checkAgain) { permissions.refresh() } }) {
                ForEach(PermissionKind.allCases) { kind in row(kind) }
                if let alerts { NotificationsPermissionRow(alerts: alerts) }
            }
        }
        .permissionSheet(permissions, host: .settings, relaunchActivity: { relaunchActivity }, relauncher: relauncher,
                         onDismiss: { guideFocus = lastGuide })
        .task { permissions.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.refresh()
            Task { await alerts?.refreshPermission() }
        }
    }

    /// Status is scoped to the observed access; a checkmark is never decorative beside a blocked permission.
    private func tint(_ observation: PermissionObservation) -> Color {
        switch observation {
        case .observed: Theme.Look.ok
        case .blocked: Theme.Look.warning
        case .checking, .notVerified: Theme.Look.ink3
        }
    }

    private func row(_ kind: PermissionKind) -> some View {
        let observation = permissions.observation(kind)
        let symbol: String = if case .blocked = observation { "exclamationmark.triangle" } else { observation.symbol }
        return SettingsStatusCard(symbol: symbol, tint: tint(observation), title: kind.title, status: observation.label) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                SettingsNote(PermissionCopy.summary(kind))
                if let scope = observation.scope { SettingsNote(scope).textSelection(.enabled) }
            }
            HStack(spacing: Theme.Space.s3) {
                SettingsExternalButton(title: PermissionCopy.openSettings) { permissions.openSystemSettings(kind) }
                    .accessibilityLabel("\(PermissionCopy.openSettings) for \(kind.title)")
                if kind == .fullDiskAccess, AppRelaunch.offered(for: observation) { reopenButton }
                Button { showGuide(kind) } label: { Text("Show Guide").underline() }
                    .buttonStyle(.handPlain).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink3)
                    .focused($guideFocus, equals: kind)
                    .accessibilityLabel("Show Guide for \(kind.title)")
            }
            if kind == .fullDiskAccess, let note = relaunchNote {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.warning)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .task(id: note) { AccessibilityNotification.Announcement(note).post() }
            }
            if permissions.settingsOpenFailed == kind {
                Text(PermissionCopy.openedSettingsFallback(kind)).font(.scaled(.caption)).foregroundStyle(Theme.Look.warning)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .task { AccessibilityNotification.Announcement(PermissionCopy.openedSettingsFallback(kind)).post() }
            }
        }
    }

    /// macOS asks for a restart after Full Disk Access changes, and the app sees the change only in a new process. Disabled, with the
    /// reason as its tooltip, while work runs that a restart would cut off.
    private var reopenButton: some View {
        let reason = AppRelaunch.blockedReason(relaunchActivity)
        return SettingsButton(title: AppRelaunch.title) { reopen() }
            .disabled(reason != nil)
            .help(reason ?? "Starts a new copy of TinySift and quits this one, so it can see the access you granted")
    }

    private var relaunchActivity: AppRelaunch.Activity {
        AppRelaunch.Activity(actionRunning: clean.actions.isRunning, cleanBusy: clean.isBusy, writeElsewhere: clean.writeElsewhere(),
                             scanElsewhere: clean.scanElsewhere())
    }

    /// The row's note after a click that did not relaunch. A blocked click says what blocks it now, read live from the same reason that
    /// disables the button, so the two cannot disagree; once nothing blocks, the note goes.
    private var relaunchNote: String? {
        switch relaunchOutcome {
        case .blocked: AppRelaunch.blockedReason(relaunchActivity)
        case .couldNotStart: AppRelaunch.failedNote
        case .secondCopyOpen: AppRelaunch.secondCopyNote
        case .relaunching, nil: nil
        }
    }

    private func reopen() {
        relaunchOutcome = nil
        Task { @MainActor in
            // The state is read again at the click, and again once the new copy has started: either may come after a scan began.
            relaunchOutcome = await AppRelaunch.perform({ relaunchActivity }, using: relauncher)
        }
    }

    /// The shared guide belongs to Settings: leaving the tab or closing the window closes it.
    private func showGuide(_ kind: PermissionKind) {
        lastGuide = kind
        permissions.showGuide(kind, host: .settings)
    }
}
