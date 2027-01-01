import Foundation
import Observation

/// A switch for a feature not yet on for release, turned on and off from a development or canary build's Develop menu
/// ([`DevelopMenu`](DevelopMenu.swift)). The raw value is the `UserDefaults` key the choice is stored under.
enum DevFlag: String, CaseIterable, Identifiable {
    /// The Docker page (`DockerPageSwitch`).
    case dockerPage = "TinyDevDockerPage"
    /// Agent worktrees on the board's Projects sheet (`AgentWorktreesSwitch`).
    case agentWorktrees = "TinyDevAgentWorktrees"
    /// The Auto schedule's own Clean (`ScheduledCleanSwitch`).
    case scheduledClean = "TinyDevScheduledClean"
    /// `Clean for me` under `When space runs low` in Settings › Clean (`LowSpaceCleanSwitch`).
    case lowSpaceClean = "TinyDevLowSpaceClean"
    /// Folders found by an app's name in the uninstall review, and what a run left (`NamedLeftoversSwitch`).
    case namedLeftovers = "TinyDevNamedLeftovers"
    /// Every group and where it stands on the Smart Clean sheet while a scan or its Clean runs (`SmartCleanScanListSwitch`).
    case smartCleanScanList = "TinyDevSmartCleanScanList"
    /// The blue of a tool's tile, deeper the more its scan found (`FoundFillSwitch`).
    case foundFill = "TinyDevFoundFill"
    /// A sheet a clean ends under steps aside while its dots fly (`SheetStepsAsideSwitch`).
    case sheetStepsAside = "TinyDevSheetStepsAside"
    /// The Monitor tab in grains, with a popover under every tile (`MonitorGrainsSwitch`).
    case monitorGrains = "TinyDevMonitorGrains"
    /// The Result sheet's large figure over the disk it freed (`ResultDiskSwitch`).
    case resultDisk = "TinyDevResultDisk"
    /// One body, with a live figure, for a tool sheet's first scan (`ToolScanSwitch`).
    case toolScan = "TinyDevToolScan"
    /// The board's hover, press, bars and level changes that move (`BoardMotionSwitch`).
    case boardMotion = "TinyDevBoardMotion"

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .dockerPage: "Docker Page"
        case .agentWorktrees: "Agent Worktrees"
        case .scheduledClean: "Scheduled Clean"
        case .lowSpaceClean: "Clean for Me When Space Runs Low"
        case .namedLeftovers: "Leftovers by Name"
        case .smartCleanScanList: "Smart Clean Progress List"
        case .foundFill: "Tile Blue by Size Found"
        case .sheetStepsAside: "Sheet Steps Aside for a Clean's Dots"
        case .monitorGrains: "Monitor in Grains"
        case .resultDisk: "Disk Bar on Clean Results"
        case .toolScan: "Scan Figure on Tool Sheets"
        case .boardMotion: "Board Motion"
        }
    }
}

/// The values of the unreleased features' switches. A development or canary build (`TINY_SNAPSHOTS`, `TINY_UNRELEASED`) turns each
/// on unless the Develop menu turned it off; a distribution build compiles every one off whatever is stored. Only the app's own
/// launch reads the stored choices (`Main.main`): scenes and the checks keep the build's values, so a render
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
    private var chosen: [DevFlag: Bool]

    init(built: Bool, defaults: UserDefaults?) {
        self.built = built
        self.defaults = defaults
        let stored = Dictionary(uniqueKeysWithValues: DevFlag.allCases.map { ($0, defaults?.object(forKey: $0.rawValue) as? Bool ?? true) })
        chosen = stored
    }

    /// What the feature reads: off in a distribution build; otherwise the menu's choice, at once.
    func isOn(_ flag: DevFlag) -> Bool { built && !Self.trialOff.contains(flag) && chosen(flag) }

    /// Trial build only: off whatever the Develop menu says, as 0.17.8 will ship them.
    static let trialOff: Set<DevFlag> = [.dockerPage, .agentWorktrees, .scheduledClean, .lowSpaceClean, .namedLeftovers]

    /// What the menu ticks: the stored choice.
    func chosen(_ flag: DevFlag) -> Bool { chosen[flag, default: true] }

    func set(_ flag: DevFlag, _ on: Bool) {
        chosen[flag] = on
        defaults?.set(on, forKey: flag.rawValue)
    }
}
