import Foundation
import Observation

/// A switch for a feature not yet on for release, turned on and off from a development or canary build's Develop menu
/// ([`DevelopMenu`](DevelopMenu.swift)). The raw value is the `UserDefaults` key the choice is stored under.
enum DevFlag: String, CaseIterable, Identifiable {
    /// The Docker page (`DockerPageSwitch`).
    case dockerPage = "TinyDevDockerPage"
    /// The alerts' toasts under the menu bar item (`MenuBarToastSwitch`).
    case menuBarToasts = "TinyDevMenuBarToasts"
    /// Agent worktrees on the board's Projects sheet (`AgentWorktreesSwitch`).
    case agentWorktrees = "TinyDevAgentWorktrees"
    /// The Auto schedule's own Clean (`ScheduledCleanSwitch`).
    case scheduledClean = "TinyDevScheduledClean"
    /// The figure, the one warning row and the names grid on the board's Smart Clean sheet (`SmartCleanSummarySwitch`).
    case smartCleanSummary = "TinyDevSmartCleanSummary"
    /// Folders found by an app's name in the uninstall review, and what a run left (`NamedLeftoversSwitch`).
    case namedLeftovers = "TinyDevNamedLeftovers"
    /// A file per scan, and per change of the user's files (`ScanLogSwitch`, `EngineLog`).
    case scanLog = "TinyDevScanLog"
    /// The Leftovers list on the board's Applications sheet (`LeftoversSwitch`).
    case leftovers = "TinyDevLeftovers"
    /// What a held scan waits for, its `Scan When Done`, and the scans that run beside Homebrew (`WaitingStatesSwitch`).
    case waitingStates = "TinyDevWaitingStates"
    /// The Empty Trash step after a clean and the names in its confirmation (`EmptyTrashSwitch`).
    case emptyTrashStep = "TinyDevEmptyTrashStep"
    /// The tick on Smart Clean's confirmation that deletes your files for good (`DeleteForGoodSwitch`).
    case deleteForGood = "TinyDevDeleteForGood"
    /// What a held scan waits for, its `Scan When Done`, and the scans that run beside Homebrew (`WaitingStatesSwitch`).
    case waitingStates = "TinyDevWaitingStates"
    /// What a Smart Clean group is and what follows from cleaning it, on the board's Review sheet (`GroupReasonsSwitch`).
    case groupReasons = "TinyDevGroupReasons"
    /// The tool sheets' last lists after a relaunch (`KeptListsSwitch`).
    case keptLists = "TinyDevKeptLists"
    /// Smart Clean's scan, its question and its progress in its sheet (`ScanInSheetSwitch`).
    case scanInSheet = "TinyDevScanInSheet"
    /// The onboarding cards (`GuidedCleanSwitch`).
    case guidedClean = "TinyDevGuidedClean"
    /// Share Space beside Move to Trash on the board's Duplicates sheet (`ShareSpaceSwitch`).
    case shareSpace = "TinyDevShareSpace"
    /// Large Files searches git projects, lists files of any age and says what it leaves out (`LargeFilesWiderSwitch`).
    case largeFilesWider = "TinyDevLargeFilesWider"
    /// What an open app holds back, in its group on the board's Smart Clean sheet (`HeldCachesSwitch`).
    case heldCaches = "TinyDevHeldCaches"
    /// Caches of sandboxed and Chromium-based apps in Smart Clean (`SandboxAndWebCachesSwitch`).
    case sandboxAndWebCaches = "TinyDevSandboxAndWebCaches"
    /// Every pnpm store and headless Chrome's leftovers in Smart Clean (`ToolLeftoversSwitch`).
    case toolLeftovers = "TinyDevToolLeftovers"
    /// Chrome's on-device AI model on the board's Browsers sheet (`BrowserAIModelSwitch`).
    case browserAIModel = "TinyDevBrowserAIModel"
    /// Build output in the whole home's Smart Clean (`SmartCleanBuildOutputSwitch`).
    case smartCleanBuildOutput = "TinyDevSmartCleanBuildOutput"
    /// The board's Smart Clean tile in blue while there is something to clean, and what a Clean freed (`CleanHighlightSwitch`).
    case cleanHighlight = "TinyDevCleanHighlight"
    /// The board's Trash tile, Smart Clean beside it, and a clean's flight to where it went (`TrashTileSwitch`).
    case trashTile = "TinyDevTrashTile"
    /// Every group and where it stands on the Smart Clean sheet while a scan runs (`SmartCleanScanListSwitch`).
    case smartCleanScanList = "TinyDevSmartCleanScanList"
    /// Settings as a tab of the main window (`SettingsTabSwitch`).
    case settingsTab = "TinyDevSettingsTab"

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .dockerPage: "Docker Page"
        case .menuBarToasts: "Menu Bar Toasts"
        case .agentWorktrees: "Agent Worktrees"
        case .scheduledClean: "Scheduled Clean"
        case .smartCleanSummary: "Smart Clean Summary"
        case .namedLeftovers: "Leftovers by Name"
        case .scanLog: "Scan and Clean Logs"
        case .leftovers: "Leftovers of Removed Apps"
        case .waitingStates: "Waiting States"
        case .emptyTrashStep: "Empty Trash Step"
        case .deleteForGood: "Delete for Good Tick"
        case .waitingStates: "Waiting States"
        case .groupReasons: "Smart Clean Group Reasons"
        case .keptLists: "Lists Kept After Quitting"
        case .scanInSheet: "Scan in the Sheet"
        case .guidedClean: "Onboarding Cards"
        case .shareSpace: "Share Space for Duplicates"
        case .largeFilesWider: "Wider Large Files Scan"
        case .heldCaches: "Caches Held by Open Apps"
        case .sandboxAndWebCaches: "Sandboxed and Web App Caches"
        case .toolLeftovers: "pnpm Stores and Headless Chrome"
        case .browserAIModel: "Browser AI Model"
        case .smartCleanBuildOutput: "Build Output in Smart Clean"
        case .cleanHighlight: "Smart Clean Highlight"
        case .trashTile: "Trash Tile"
        case .smartCleanScanList: "Smart Clean Scan List"
        case .settingsTab: "Settings Tab"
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
    func isOn(_ flag: DevFlag) -> Bool { built && chosen(flag) }

    /// What the menu ticks: the stored choice.
    func chosen(_ flag: DevFlag) -> Bool { chosen[flag, default: true] }

    func set(_ flag: DevFlag, _ on: Bool) {
        chosen[flag] = on
        defaults?.set(on, forKey: flag.rawValue)
    }
}
