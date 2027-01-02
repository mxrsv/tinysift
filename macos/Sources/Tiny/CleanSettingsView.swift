import SwiftUI

/// Settings… › Clean uses the shared session; its rule panel is hosted by all of Settings. The whole
/// scan schedule is here (`ScanAutomaticallySettings`, release 0.17 B14).
struct CleanSettingsView: View {
    let clean: CleanState
    let permissions: PermissionsState
    @Binding var panel: ProtectionPanel
    var focus: FocusState<ProtectionFocus?>.Binding
    var scanStore = ScheduledScanStore()
    var freeSpace: () -> UInt64? = { nil }
    var lowSpaceWaits: () -> Bool = { false }
    @Environment(\.appSettings) private var settings

    private static let busyReason = "Wait for the current operation to finish before changing this setting."

    var body: some View {
        SettingsPage(title: "Clean") {
            ScanAutomaticallySettings(clean: clean, permissions: permissions, store: scanStore)
            LowSpaceSettings(free: freeSpace, waitsForFirstScan: lowSpaceWaits)
            SettingsGroup("Scanning") {
                choices
                projectFolders
                SettingsChoiceRow(icon: .symbol("clock"), title: "Build output is idle after",
                                  note: clean.canChangeIdleDays ? nil : Self.busyReason,
                                  values: AppSettings.buildOutputIdleDaysChoices, label: { "\($0) days" },
                                  selection: Binding(get: { settings.buildOutputIdleDays }, set: { settings.buildOutputIdleDays = $0 }),
                                  disabled: !clean.canChangeIdleDays)
            }
            SettingsGroup("Removing") {
                SettingsSwitchRow(title: "Use Trash for rebuilt items", isOn: Binding(
                    get: { clean.trashesRebuilt }, set: { clean.setTrashesRebuilt($0) }),
                    disabled: !clean.canChangeDeletionMode, icon: .symbol("trash"),
                    // Off deletes for good: the row says so before the switch is turned, not only the Review panel after.
                    note: clean.canChangeDeletionMode ? CleanCopy.trashesRebuiltNote : Self.busyReason)
                    .help(CleanCopy.trashesRebuiltReach)
                SettingsSwitchRow(title: DeleteForGood.settingTitle, isOn: Binding(
                    get: { settings.startsDeletingForGood }, set: { settings.startsDeletingForGood = $0 }),
                    icon: .symbol("trash.slash"), note: DeleteForGood.settingNote)
                keptPaths
            }
        }
    }

    /// S25, S26: what Smart Clean leaves out, each row opening its list.
    @ViewBuilder private var choices: some View {
        let note = clean.canChangeIdleDays ? nil : Self.busyReason
        SettingsRow(icon: .symbol("square.grid.2x2"), title: SmartCleanGroups.title, note: note,
                    value: SmartCleanGroups.value(settings.smartCleanGroupsOff)) {
            Button("Choose…") { panel = .groups }
                .buttonStyle(PillButtonStyle()).focused(focus, equals: .groups).disabled(!clean.canChangeIdleDays)
                .accessibilityLabel("Choose \(SmartCleanGroups.title)")
        }
        SettingsRow(icon: .symbol("folder.badge.minus"), title: LeftOutFolders.title, note: note,
                    value: LeftOutFolders.value(settings.leftOutFolders.count)) {
            Button("Choose…") { panel = .folders }
                .buttonStyle(PillButtonStyle()).focused(focus, equals: .folders).disabled(!clean.canChangeIdleDays)
                .accessibilityLabel("Choose \(LeftOutFolders.title)")
        }
    }

    /// S8: where scans look for projects too.
    private var projectFolders: some View {
        SettingsRow(icon: .symbol("folder.badge.plus"), title: ProjectFolders.title, note: clean.canChangeIdleDays ? nil : Self.busyReason,
                    value: LeftOutFolders.value(settings.projectFolders.count)) {
            Button("Choose…") { panel = .projectFolders }
                .buttonStyle(PillButtonStyle()).focused(focus, equals: .projectFolders).disabled(!clean.canChangeIdleDays)
                .accessibilityLabel("Choose folders to search for projects")
        }
    }

    private var keptPaths: some View {
        let count = clean.protection.rules.count
        return SettingsRow(icon: .symbol("shield"), title: "Kept paths",
                           note: "Review or remove protection rules, including paths not in a scan. Removing a rule never selects or cleans an item.",
                           value: clean.protection.status == .available ? "\(ResourceFormat.count(count)) \(count == 1 ? "rule" : "rules")" : nil) {
            Button("Manage Rules…") { panel = .rules }
                .buttonStyle(PillButtonStyle())
                .focused(focus, equals: .keptPaths)
                .disabled(clean.phase == .scanning || clean.phase == .executing)
                .accessibilityHint("Inspect or remove saved protection rules. Nothing is cleaned.")
        }
    }
}
