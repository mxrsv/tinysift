#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The new Applications page in the window (`ProcessesView`) on the mock's sixteen apps and five updates
/// so a render can sit beside
/// `MOCK?page=apps&data=ref&win=1180x760&copy=lean&brew=blocked` (`TINY_SNAPSHOT_SIZE=1024x640`, `1180x760`, `1440x850`; 1180 × 760 by
/// default). Nothing is listed, previewed, updated or moved for real: the engines answer from memory. A scene is a render, not the app.
///
/// `new-look-apps`: Installed with Google Chrome picked, as the mock picks it (a Homebrew app, so Uninstall is off with its reason).
/// `-free`: Cursor picked, Uninstall on. `-quit`: Logitech G HUB picked, running, with the Quit its Uninstall… asks first. `-names`: the mock's long names (not `-long`, which the scene parser reads as a flag) (`data=long`). `-updates`: the Updates tab. `-updating`: an
/// update running. `-loading`, `-failed`, `-empty`: the list's states. `-no-brew`: Updates without Homebrew.
/// Look v2 region applications: `-updates-names` (the long names on Updates), `-updates-empty` (every app current), `-updates-loading` and
/// `-updates-failed` (the outdated list's states). `-updates-done` (the run finished: the `N apps updated` tile with Done) and
/// `-updates-partial` (it finished with a failure: the `N failed` pill and the row's error with Retry). `-filter` (UR-A1): `code` typed in the
/// Installed filter while Google Chrome is picked, so one row shows and the detail card keeps the pick its row left; `-filter-none`: a query
/// nothing matches, `No matches`. `-filter-follow`: `tele` typed with nothing picked, so the card follows the one row left (Telegram). A running app picked (`new-look-apps`) offers `Quit`, a not-running one (`-free`) `Open` (UR-A3).
extension Main {
    static let newLookAppsScenes: Set<SnapshotScene> = [.newLookApps, .newLookAppsFree, .newLookAppsQuit, .newLookAppsNames, .newLookAppsUpdates, .newLookAppsUpdating,
                                                        .newLookAppsLoading, .newLookAppsFailed, .newLookAppsEmpty, .newLookAppsNoBrew,
                                                        // Look v2 region applications
                                                        .newLookAppsUpdatesNames, .newLookAppsUpdatesEmpty, .newLookAppsUpdatesLoading,
                                                        .newLookAppsUpdatesFailed, .newLookAppsUpdatesDone, .newLookAppsUpdatesPartial,
                                                        .newLookAppsFilter, .newLookAppsFilterNone, .newLookAppsFilterFollow
                                                        // End of look v2 region applications
    ]

    @MainActor static func renderNewLookApps(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let listing: LookAppsFixtureEngine.Listing = switch scene {
        case .newLookAppsLoading: .stalls
        case .newLookAppsFailed: .fails
        case .newLookAppsEmpty: .empty
        default: .apps(long: scene == .newLookAppsNames || scene == .newLookAppsUpdatesNames)
        }
        let outdated: LookAppsFixtureCask.Outdated = switch scene {
        case .newLookAppsUpdatesEmpty: .empty
        case .newLookAppsUpdatesLoading: .stalls
        case .newLookAppsUpdatesFailed: .fails
        default: .some
        }
        let long = scene == .newLookAppsNames || scene == .newLookAppsUpdatesNames
        let run: LookAppsFixtureCask.Run = switch scene {
        case .newLookAppsUpdatesDone: .finishes
        case .newLookAppsUpdatesPartial: .partlyFails
        default: .holds
        }
        let cask = LookAppsFixtureCask(homebrew: scene == .newLookAppsNoBrew ? .missing : .present, long: long, outdated: outdated, run: run)
        let state = AppState(uninstallEngine: LookAppsFixtureEngine(listing: listing), caskEngine: cask, markerDirectory: markers,
                             cleanDefaults: cleanDefaults)
        state.sidebarWidth = AppState.clampSidebar(ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) ?? 200)
        state.apply(LookAppsFixtureEngine.runningSnapshot())
        state.screen = .apps
        if listing == .stalls {
            state.uninstall.list()
        } else {
            await state.uninstall.list()?.value
        }
        let updatesTab = [.newLookAppsUpdates, .newLookAppsUpdating, .newLookAppsNoBrew, .newLookAppsUpdatesNames, .newLookAppsUpdatesEmpty,
                          .newLookAppsUpdatesLoading, .newLookAppsUpdatesFailed, .newLookAppsUpdatesDone, .newLookAppsUpdatesPartial].contains(scene)
        if scene == .newLookAppsUpdatesLoading {
            state.cask.loadOutdated()
            try await Task.sleep(for: .milliseconds(300))
        } else if updatesTab {
            await state.cask.loadOutdated()?.value
        }
        if scene == .newLookAppsUpdating {
            await state.cask.openUpdate(state.cask.updates.map(\.id))?.value
            state.cask.update()
            try await Task.sleep(for: .milliseconds(300))
        }
        if run != .holds {
            // The two apps the review leaves ticked (Discord, UTM) are updated; the run's end is its report.
            await state.cask.openUpdate(state.cask.updates.map(\.id))?.value
            await state.cask.update()?.value
        }
        let pick: String? = switch scene {
        case .newLookApps, .newLookAppsNames, .newLookAppsFilter, .newLookAppsFilterNone: "fixture-chrome"
        case .newLookAppsFree: "fixture-cursor"
        case .newLookAppsQuit: "fixture-lghub"
        default: nil
        }
        let start = LookAppsStart(tab: updatesTab ? .updates : .installed, pick: pick)
        // The titled window, as the running app's (32 pt of titlebar the page does not get); a list that scrolls inside its page is by design.
        do {
            let query = switch scene {
            case .newLookAppsFilter: "code"
            case .newLookAppsFilterNone: "zzz"
            case .newLookAppsFilterFollow: "tele"
            default: ""
            }
            // `-quit`: the question Uninstall… on a running app asks, over the window as `ConfirmDialog` shows it.
            let quit = scene == .newLookAppsQuit ? state.uninstall.apps.first { $0.appId == "fixture-lghub" }.map { app in
                ActionCopy.requestBeforeUninstall(app: AppQuitTarget(name: app.name, bundlePath: app.path, pid: 1, launchDate: .distantPast)).copy
            } : nil
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false).environment(\.lookAppsStart, start)
                                               .environment(\.lookFilterSeed, query)
                                               .overlay { if let quit { ConfirmDialogScene(copy: quit, covers: true) { _ in } } },
                                           size: NSSize(width: 1180, height: 760), to: url)
        } catch NewLookRealFixture.Failure.scrolls {
            print("The page scrolls inside its window, as the running app's")
        }
        print("Rendered \(scene.rawValue) on the mock's apps to \(url.path)")
    }
}

/// The mock's installed apps (`APPS` in dir-detail-pages.js): name, an id, size in GB, days since last use, running, and the source
/// core reports through its refusal (Homebrew, macOS) or none.
actor LookAppsFixtureEngine: UninstallEngine {
    enum Listing: Equatable { case apps(long: Bool), empty, fails, stalls }

    private struct Entry {
        let id: String
        let name: String
        let gigabytes: Double
        let days: UInt64?
        var long: String?
        var source: LookAppSource?
        var bundle: String?
    }

    private static let entries: [Entry] = [
        Entry(id: "chatgpt", name: "ChatGPT", gigabytes: 1.86, days: nil),
        Entry(id: "tiktok", name: "TikTok LIVE Studio", gigabytes: 1.6, days: nil),
        Entry(id: "chrome", name: "Google Chrome", gigabytes: 1.54, days: 0, long: "Google Chrome Canary — Profile 3 (Work, Personal)", source: .homebrew),
        Entry(id: "utm", name: "UTM", gigabytes: 1.39, days: nil, source: .homebrew),
        Entry(id: "github", name: "GitHub Desktop", gigabytes: 1.17, days: 40),
        Entry(id: "vscode", name: "Visual Studio Code", gigabytes: 1.01, days: 0, long: "Visual Studio Code - Insiders (Universal)", source: .homebrew),
        Entry(id: "lghub", name: "Logitech G HUB", gigabytes: 0.904, days: 0),
        Entry(id: "cursor", name: "Cursor", gigabytes: 0.9, days: 3),
        Entry(id: "zalo", name: "Zalo", gigabytes: 0.779, days: nil),
        Entry(id: "orca", name: "Orca", gigabytes: 0.759, days: 8),
        Entry(id: "claude", name: "Claude", gigabytes: 0.681, days: 5),
        Entry(id: "discord", name: "Discord", gigabytes: 0.52, days: 2, source: .homebrew),
        Entry(id: "telegram", name: "Telegram", gigabytes: 0.41, days: 120),
        Entry(id: "obs", name: "OBS", gigabytes: 0.38, days: 800, source: .homebrew),
        Entry(id: "notion", name: "Notion", gigabytes: 0.35, days: 1),
        Entry(id: "safari", name: "Safari", gigabytes: 0.2, days: 0, source: .macOS, bundle: "com.apple.Safari"),
    ]

    /// The mock's running apps: Chrome, VS Code, Logitech G HUB and Safari.
    static let running = ["Google Chrome": "Google Chrome", "Visual Studio Code": "Electron", "Logitech G HUB": "lghub", "Safari": "Safari"]

    private let listing: Listing

    init(listing: Listing) { self.listing = listing }

    func uninstallListApps() async throws -> [FfiInstalledApp] {
        switch listing {
        case .apps(let long):
            return Self.entries.map { entry in
                let reason: String? = switch entry.source {
                case .homebrew: "looks like a Homebrew cask — use `brew uninstall --cask \(entry.id)` (or pass --force)"
                case .macOS: "system app (\(entry.bundle ?? "")) — refuse"
                case .appStore, nil: nil
                }
                return FfiInstalledApp(appId: "fixture-\(entry.id)", name: long ? entry.long ?? entry.name : entry.name, bundleId: entry.bundle,
                                       path: "/Applications/\(entry.name).app", sizeBytes: UInt64(entry.gigabytes * 1e9), lastUsedDays: entry.days,
                                       blockedReason: reason)
            }
        case .empty: return []
        case .fails: throw FfiError.Io(detail: "failed to read /Applications: Operation not permitted (os error 1)")
        case .stalls: while true { try await Task.sleep(for: .seconds(1)) }
        }
    }

    func uninstallPreview(_ appId: String) async throws -> FfiUninstallPreview {
        throw FfiError.PreviewInvalid(detail: "the review is not part of this fixture")
    }

    func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                          progress: any ProgressListener) async throws -> FfiUninstallReport {
        throw FfiError.PreviewInvalid(detail: previewId)
    }

    static func runningSnapshot() -> FfiProcessSnapshot {
        let processes = running.sorted { $0.key < $1.key }.enumerated().map { index, entry in
            FfiProcessInfo(pid: UInt32(91_001 + index), name: entry.value, user: NSUserName(), isCurrentUser: true, parentPid: nil,
                           startTime: 1, cpuPercent: 1, cpuMeasured: true, memoryBytes: 200_000_000,
                           executablePath: "/Applications/\(entry.key).app/Contents/MacOS/\(entry.value)", refusal: nil)
        }
        return FfiProcessSnapshot(processes: processes, sampledAt: UInt64(Date().timeIntervalSince1970), cpuMeasured: true,
                                  systemUsage: FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil,
                                                              memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [],
                                                              cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                                                              swapTotalBytes: nil, memoryPressure: nil))
    }
}

/// The mock's five updates (`UPDATES`): Chrome and VS Code running, OBS refused for an administrator password. An update run reports
/// that it is downloading the first app it may update and then waits, so a scene can draw it running.
actor LookAppsFixtureCask: CaskEngine {
    /// What the outdated list answers: the mock's five, none, an error, or never.
    enum Outdated { case some, empty, fails, stalls }

    /// How an update run ends: it waits for Stop on the first app, finishes with every app updated, or finishes with the second one failed.
    enum Run { case holds, finishes, partlyFails }

    private let homebrew: HomebrewStatus
    private let long: Bool
    private let outdatedAnswer: Outdated
    private let run: Run

    init(homebrew: HomebrewStatus, long: Bool, outdated: Outdated = .some, run: Run = .holds) {
        self.homebrew = homebrew
        self.long = long
        outdatedAnswer = outdated
        self.run = run
    }

    static func updates(long: Bool) -> [CaskUpdate] {
        [
            CaskUpdate(id: "google-chrome", name: long ? "Google Chrome Canary — Profile 3 (Work, Personal)" : "Google Chrome", from: "131.0.6778.265",
                       to: "132.0.6834.83", isRunning: true, appPath: "/Applications/Google Chrome.app"),
            CaskUpdate(id: "visual-studio-code", name: "Visual Studio Code", from: "1.96.2", to: "1.97.0", isRunning: true,
                       appPath: "/Applications/Visual Studio Code.app"),
            CaskUpdate(id: "discord", name: "Discord", from: "0.0.330", to: "0.0.332", isRunning: false, appPath: "/Applications/Discord.app"),
            CaskUpdate(id: "utm", name: "UTM", from: "4.6.4", to: "4.6.5", isRunning: false, appPath: "/Applications/UTM.app"),
            CaskUpdate(id: "obs", name: "OBS", from: "31.0.0", to: "31.0.1", isRunning: false,
                       refusal: CaskRefusal(problem: "OBS asks for an administrator password to update.",
                                            recovery: "Update it in Terminal with brew upgrade --cask obs."),
                       appPath: "/Applications/OBS.app"),
        ]
    }

    func homebrewStatus() async -> HomebrewStatus { homebrew }
    func catalogue() async throws -> [CaskApp] { [] }
    func installPreview(_ app: CaskApp) async throws -> CaskInstallPreview { throw CaskEngineError.previewInvalid }

    func installExecute(_ previewId: String, token: String, progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport {
        throw CaskEngineError.previewInvalid
    }

    func outdated() async throws -> [CaskUpdate] {
        switch outdatedAnswer {
        case .some: return Self.updates(long: long)
        case .empty: return []
        case .fails: throw CaskEngineError.refused(problem: "Homebrew could not list the outdated apps.", recovery: "Try again in a moment.")
        case .stalls: while true { try await Task.sleep(for: .seconds(1)) }
        }
    }
    func refreshIndex() async throws -> IndexRefreshOutcome { .ended }

    func updatePreview(_ tokens: [String]) async throws -> CaskUpdatePreview {
        CaskFixture.updatePreview(updates: Self.updates(long: long).filter { tokens.contains($0.id) })
    }

    func updateExecute(_ previewId: String, tokens: [String], progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport {
        if let first = tokens.first { progress(CaskProgress(token: first, stage: .downloading, position: 0, total: tokens.count)) }
        switch run {
        case .holds: while true { try await Task.sleep(for: .seconds(1)) }
        case .finishes: return CaskRunReport(done: tokens, failed: [], skipped: [])
        case .partlyFails:
            let failure = tokens.dropFirst().first.map {
                CaskRunReport.Failure(token: $0, problem: "Homebrew could not download \($0).", recovery: "Check the network connection, then update it again.")
            }
            return CaskRunReport(done: Array(tokens.prefix(1)), failed: failure.map { [$0] } ?? [], skipped: [])
        }
    }
}
#endif
