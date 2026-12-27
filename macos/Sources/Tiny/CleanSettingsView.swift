import SwiftUI

/// Settings… › Clean uses the shared session; its rule panel is hosted by the entire Settings window. The whole
/// scan schedule is here (`ScanAutomaticallySettings`, release 0.17 B14).
struct CleanSettingsView: View {
    let clean: CleanState
    let permissions: PermissionsState
    @Binding var panel: ProtectionPanel
    var focus: FocusState<ProtectionFocus?>.Binding
    var scanStore = ScheduledScanStore()
    @Environment(\.appSettings) private var settings

    private static let busyReason = "Wait for the current operation to finish before changing this setting."

    var body: some View {
        SettingsPage(title: "Clean") {
            ScanAutomaticallySettings(clean: clean, permissions: permissions, store: scanStore)
            SettingsGroup("Scanning") {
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
                if DeleteForGoodSwitch.isOn {
                    SettingsSwitchRow(title: DeleteForGood.settingTitle, isOn: Binding(
                        get: { settings.startsDeletingForGood }, set: { settings.startsDeletingForGood = $0 }),
                        icon: .symbol("trash.slash"), note: DeleteForGood.settingNote)
                }
                keptPaths
            }
            SettingsGroup("Sharing") {
                SettingsSwitchRow(title: Self.cleanedTotalTitle, isOn: Binding(
                    get: { settings.addsToCleanedTotal }, set: { settings.addsToCleanedTotal = $0 }),
                    icon: .symbol("chart.bar"), note: Self.cleanedTotalNote)
            }
        }
    }

    static let cleanedTotalTitle = "Add to the total cleaned on tinysift.app"
    /// What `CleanStatsReporter` sends, and only that.
    static let cleanedTotalNote = "After each Clean, TinySift sends how much space it freed, as one number, with no Mac ID, path or file name."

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
