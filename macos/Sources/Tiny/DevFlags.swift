import Foundation
import Observation

/// A switch for a feature not yet on for release, turned on and off from a development or canary build's Develop menu
/// ([`DevelopMenu`](DevelopMenu.swift)). The raw value is the `UserDefaults` key the choice is stored under.
enum DevFlag: String, CaseIterable, Identifiable {
    /// The Docker page (`DockerPageSwitch`).
    case dockerPage = "TinyDevDockerPage"
    /// The widget board in the main window (`WidgetBoardSwitch`).
    case widgetBoard = "TinyDevWidgetBoard"
    /// The alerts' toasts under the menu bar item (`MenuBarToastSwitch`).
    case menuBarToasts = "TinyDevMenuBarToasts"
    /// Agent worktrees on the board's Projects sheet (`AgentWorktreesSwitch`).
    case agentWorktrees = "TinyDevAgentWorktrees"

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .dockerPage: "Docker Page"
        case .widgetBoard: "Widget Board"
        case .menuBarToasts: "Menu Bar Toasts"
        case .agentWorktrees: "Agent Worktrees"
        }
    }

    /// Whether a change shows at once. The board builds the whole window at launch (its size, the first-run steps, Settings), so
    /// a change to it waits for the next launch.
    var appliesLive: Bool { self != .widgetBoard }
}

/// The values of the unreleased features' switches. A development or canary build (`TINY_SNAPSHOTS`, `TINY_UNRELEASED`) turns each
/// on unless the Develop menu turned it off; a distribution build compiles every one off whatever is stored. Only the app's own
/// launch reads the stored choices (`Main.main`): scenes, the stage tour and the checks keep the build's values, so a render
/// never follows the maintainer's menu.
@Observable
final class DevFlags {
    nonisolated(unsafe) static var shared = DevFlags(built: built, defaults: nil)

    /// Whether this build lets the switches turn on at all.
    static var built: Bool {
        #if TINY_SNAPSHOTS || TINY_UNRELEASED
        true
        #else
        false
        #endif
    }

    @ObservationIgnored private let built: Bool
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let atLaunch: [DevFlag: Bool]
    private var chosen: [DevFlag: Bool]

    init(built: Bool, defaults: UserDefaults?) {
        self.built = built
        self.defaults = defaults
        let stored = Dictionary(uniqueKeysWithValues: DevFlag.allCases.map { ($0, defaults?.object(forKey: $0.rawValue) as? Bool ?? true) })
        atLaunch = stored
        chosen = stored
    }

    /// What the feature reads: off in a distribution build; a live switch follows the menu at once, the board keeps its launch value.
    func isOn(_ flag: DevFlag) -> Bool {
        guard built else { return false }
        return flag.appliesLive ? chosen(flag) : atLaunch[flag, default: true]
    }

    /// What the menu ticks: the stored choice, which for the board may differ from what the window shows until a relaunch.
    func chosen(_ flag: DevFlag) -> Bool { chosen[flag, default: true] }

    func set(_ flag: DevFlag, _ on: Bool) {
        chosen[flag] = on
        defaults?.set(on, forKey: flag.rawValue)
    }

    /// A switch that applies at launch was changed since this one.
    var waitsForRelaunch: Bool { DevFlag.allCases.contains { !$0.appliesLive && chosen($0) != atLaunch[$0, default: true] } }
}
