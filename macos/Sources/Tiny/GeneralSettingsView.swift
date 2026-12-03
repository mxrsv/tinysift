import ServiceManagement
import SwiftUI

/// Settings › General's `Show` beside the welcome page: the app's window shows it again. `nil` in scenes and checks, which have no
/// window to show it in, so the row is not there.
private struct ShowWelcomePageKey: EnvironmentKey { static let defaultValue: (@MainActor () -> Void)? = nil }

extension EnvironmentValues {
    var showWelcomePage: (@MainActor () -> Void)? {
        get { self[ShowWelcomePageKey.self] }
        set { self[ShowWelcomePageKey.self] = newValue }
    }
}

/// The General page (GN1 to GN3, LG-U13, SW4): Open at login and its menu-bar-only switch, Look and the welcome page, the global
/// shortcut, and Reset all settings. Without a login item, as in checks, the page has no login rows; below macOS 26 it has no Look
/// row and no welcome page row, as the welcome page shows only there.
struct GeneralSettingsView: View {
    let launchAtLogin: LaunchAtLogin?
    @Environment(\.appSettings) private var settings
    @Environment(\.showWelcomePage) private var showWelcomePage
    /// Reset can switch agent tools back on; like their switches, it reads the limits again so their tiles have a reading at once.
    @Environment(\.agentLimitsControl) private var app

    /// SW4: what returns to its default and what stays. Nothing resets before the user confirms. The look is named only where the
    /// page has its row (macOS 26 or later, I3).
    static var resetCopy: ConfirmationCopy { resetCopy(namesLook: LookMaterial.systemHasGlass) }

    static func resetCopy(namesLook: Bool) -> ConfirmationCopy {
        ConfirmationCopy(
            title: "Reset all settings?",
            message: "Open in the menu bar only at login, the global shortcut, what the menu bar shows and in what order, the popover and sidebar "
                + "pages, every alert and its level, the update rate, the network unit, agents, Clean’s idle days and automatic scans return to "
                + "their defaults. Kept paths, permissions, Open at login, "
                + (namesLook ? "the look, " : "") + "the Trash switch, Claude Code limits and update checks stay as they are.",
            confirmLabel: "Reset", isDestructive: false)
    }

    var body: some View {
        SettingsPage(title: "General") {
            if let launchAtLogin {
                SettingsGroup("Startup") {
                    SettingsSwitchRow(title: "Open at login", isOn: Binding(get: { launchAtLogin.isOn }, set: { launchAtLogin.set($0) }),
                                      icon: .symbol("power"))
                    if launchAtLogin.needsApproval {
                        SettingsRow(icon: .symbol("exclamationmark.triangle", tone: Theme.Look.warning),
                                    title: "macOS is waiting for you to allow TinySift in Login Items.") {
                            SettingsExternalButton(title: "Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                        }
                    }
                    SettingsSwitchRow(title: "Open in the menu bar only at login", isOn: Binding(
                        get: { settings.menuBarOnlyAtLogin }, set: { settings.menuBarOnlyAtLogin = $0 }),
                        disabled: !launchAtLogin.isOn, icon: .symbol("menubar.rectangle"))
                    if let failure = launchAtLogin.failure {
                        // The switch's failure appears under it without moving VoiceOver: say it once.
                        SettingsNote(failure).padding(.horizontal, Theme.Space.s1).task(id: failure) { AccessibilityNotification.Announcement(failure).post() }
                    }
                }
            }
            if LookMaterial.systemHasGlass {
                SettingsGroup("Window") {
                    lookRow
                    if let showWelcomePage {
                        SettingsRow(icon: .symbol("hand.wave"), title: "Welcome page") {
                            SettingsButton(title: "Show", action: showWelcomePage)
                        }
                    }
                }
            }
            SettingsGroup("Shortcut") { GlobalShortcutRow() }
            SettingsGroup("Reset") {
                SettingsRow(icon: .symbol("arrow.counterclockwise"), title: "Reset all settings") {
                    SettingsButton(title: "Reset…", action: confirmReset)
                }
            }
        }
        .onAppear { launchAtLogin?.refresh() }
    }

    /// LG-U13: the look every window draws in, applied at once. Only on macOS 26 or later, where there is glass to pick (I3).
    private var lookRow: some View {
        SettingsRow(icon: .symbol("circle.lefthalf.filled"), title: "Look") {
            LookSegmented(items: AppLook.allCases.map { LookSegmented<AppLook>.Item(id: $0, title: $0.title) },
                          picked: settings.look, label: "Look", height: Theme.LookSize.control, font: .base) { settings.look = $0 }
                .fixedSize()
        }
    }

    private func confirmReset() {
        guard ConfirmDialog.current == nil else { return }
        ConfirmDialog.present(Self.resetCopy, on: ConfirmDialog.hostWindow()) { response in
            guard response == .confirm else { return }
            settings.reset()
            // Every page shows its defaults at once; nothing on screen says it happened, so say it (WCAG 4.1.3).
            AccessibilityNotification.Announcement("Settings reset to their defaults").post()
            Task { await app?.refreshLimits() }
        }
    }
}
