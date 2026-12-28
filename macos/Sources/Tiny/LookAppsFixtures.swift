#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

// Storage › Applications' fixture engines: the mock's installed apps and updates, answered from memory.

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

    /// The long scene's further apps, small and rarely opened, so its table holds 60 rows and scrolls inside its card
    /// (scripts/table-scenes.txt).
    private static let crowd: [Entry] = (1...44).map { index in
        Entry(id: "utility-\(index)", name: "Utility \(index)", gigabytes: 0.19 - Double(index) * 0.004, days: UInt64(index * 9))
    }

    /// The mock's running apps: Chrome, VS Code, Logitech G HUB and Safari.
    static let running = ["Google Chrome": "Google Chrome", "Visual Studio Code": "Electron", "Logitech G HUB": "lghub", "Safari": "Safari"]

    private let listing: Listing

    init(listing: Listing) { self.listing = listing }

    func uninstallListApps() async throws -> [FfiInstalledApp] {
        switch listing {
        case .apps(let long):
            return (long ? Self.entries + Self.crowd : Self.entries).map { entry in
                let reason: String? = switch entry.source {
                case .homebrew: "looks like a Homebrew cask — use `brew uninstall --cask \(entry.id)` (or pass --force)"
                case .macOS: "system app (\(entry.bundle ?? "")) — refuse"
                case .appStore, nil: nil
                }
                return FfiInstalledApp(appId: "fixture-\(entry.id)", name: long ? entry.long ?? entry.name : entry.name, bundleId: entry.bundle,
                                       path: "/Applications/\(entry.name).app", sizeBytes: UInt64(entry.gigabytes * 1e9), lastUsedDays: entry.days,
                                       blockedReason: reason,
                                       homebrew: entry.source == .homebrew
                                           ? FfiHomebrewCask(token: entry.id, command: "brew uninstall --cask \(entry.id)", refusal: nil) : nil)
            }
        case .empty: return []
        case .fails: throw FfiError.Io(detail: "failed to read /Applications: Operation not permitted (os error 1)")
        case .stalls: while true { try await Task.sleep(for: .seconds(1)) }
        }
    }

    func uninstallPreview(_ appId: String, byName: Bool, homebrew: Bool) async throws -> FfiUninstallPreview {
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
