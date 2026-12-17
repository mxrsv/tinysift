import SwiftUI

/// What the Agents page reads of the app beyond the settings store: the installed state of Claude Code's status-line step, and the
/// action that installs or removes it. `nil` in a scene without an app state, where the switch stays off and disabled.
private struct AgentLimitsControlKey: EnvironmentKey { static let defaultValue: AppState? = nil }

extension EnvironmentValues {
    var agentLimitsControl: AppState? {
        get { self[AgentLimitsControlKey.self] }
        set { self[AgentLimitsControlKey.self] = newValue }
    }
}

/// The Agents page of Settings (AT1, AT2): a switch for each tool, and Claude Code's limits: the status-line step and, with the board,
/// whether the app asks Anthropic for them (Settings spec S11).
struct AgentsSettingsView: View {
    @Environment(\.appSettings) private var settings
    @Environment(\.agentLimitsControl) private var app

    var body: some View {
        let claudeLimits = ClaudeLimitsSwitch(setup: app?.agentLimits.claudeSetup ?? .absent)
        SettingsPage(title: "Agents") {
            SettingsGroup("Tools") {
                ForEach(AgentTool.allCases, id: \.self) { tool in
                    SettingsSwitchRow(title: tool.displayName, isOn: toolBinding(tool), icon: .tool(tool))
                }
            }
            SettingsGroup("Limits") {
                SettingsSwitchRow(title: "Claude Code limits", isOn: Binding(
                    get: { claudeLimits.isOn }, set: { on in Task { await app?.claudeLimits(on ? .turnOn : .turnOff) } }),
                    disabled: claudeLimits.isDisabled, icon: .symbol("gauge.with.dots.needle.33percent"), note: ClaudeLimitsSwitch.note)
                if let failure = app?.claudeLimitsError {
                    // The switch's failure appears under it without moving VoiceOver: say it once.
                    SettingsNote(failure).padding(.horizontal, Theme.Space.s1).task(id: failure) { AccessibilityNotification.Announcement(failure).post() }
                }
                if ClaudeServerAsk.isShown {
                    SettingsSwitchRow(title: ClaudeServerAsk.title, isOn: Binding(get: { settings.asksClaudeServer }, set: { on in
                        settings.asksClaudeServer = on
                        // Off drops the server's figures from the tiles at once; on asks within the client's interval.
                        Task { await app?.refreshLimits() }
                    }), icon: .symbol("network"), note: ClaudeServerAsk.note)
                }
            }
        }
        // The setup is read when the page opens, since no screen is watching the limits from here.
        .task { await app?.refreshLimits() }
    }

    private func toolBinding(_ tool: AgentTool) -> Binding<Bool> {
        Binding(get: { settings.agentToolsOn.contains(tool) }, set: { on in
            let tools = settings.agentToolsOn
            settings.agentToolsOn = on ? tools.union([tool]) : tools.subtracting([tool])
            // A tool switched on has no reading yet; this gives its tile one at once.
            Task { await app?.refreshLimits() }
        })
    }
}
