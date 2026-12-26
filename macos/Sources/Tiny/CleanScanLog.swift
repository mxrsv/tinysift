import Foundation
import TinyEngine

// One JSON file per Smart Clean scan, in a development or canary build only: what core found, what the scan ticked, and for everything else
// why not. Beside `clean-runs` (`CleanRunReport`), which says what a Clean did, it answers "why is this still here after a Clean".
// The files hold paths: they stay in TinySift's own Application Support folder and are never sent anywhere. Logic only, no SwiftUI.
//
// Public API
//   ScanLogSwitch       on in development and canary builds only
//   CleanScanLog        one scan: its categories, their items, what was held, refused or unreadable, and how long each took
//   CleanScanLogStore   the folder, one file per scan named by its start time, the last `kept` kept
//   EngineLog.standard  the other scans and every change of the user's files (`EngineLog`), in `engine-logs` beside it

/// Whether scans and changes of the user's files write their logs: on in development and canary builds, where the Develop menu turns it off and on; never in a release.
/// Checks set `override`.
enum ScanLogSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.scanLog) }
}

extension EngineLog {
    /// `~/Library/Application Support/<bundle id>/engine-logs/`; nil in a release. `Engine` asks from its own queues, so the menu's choice is
    /// read from the defaults it is stored in, not from `DevFlags`, which belongs to the main thread.
    static func standard() -> EngineLog? {
        guard DevFlags.built, let runs = CleanRunReportStore.standard() else { return nil }
        return EngineLog(directory: runs.directory.deletingLastPathComponent().appendingPathComponent("engine-logs", isDirectory: true),
                         isOn: { UserDefaults.standard.object(forKey: DevFlag.scanLog.rawValue) as? Bool ?? true })
    }
}

struct CleanScanLog: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable {
        let path: String
        let bytes: UInt64
        let risk: String
        /// Whether the scan ticked it, before the person changed anything. A scheduled scan (`scheduled`) shows its ticks at the next visit.
        let ticked: Bool
        /// Why not; nil when ticked.
        let why: String?
        /// `bytes` is a ceiling, or a floor when some of it could not be read.
        let isUpperBound: Bool
        let unreadableEntries: UInt64
    }

    /// A path the scan left out, with the process that held it or core's reason.
    struct LeftOut: Codable, Equatable {
        let path: String
        let reason: String
        /// Nil when the scan did not measure it.
        var bytes: UInt64?
    }

    struct Category: Codable, Equatable {
        let id: String
        /// `found`, or why the category was not scanned.
        let status: String
        let action: String
        let foundBytes: UInt64
        let tickedBytes: UInt64
        /// Seconds from the scan's start until this category was reported done. Categories are read side by side, so it is no duration.
        let doneAfter: Double?
        let items: [Item]
        let held: [LeftOut]
        let refused: [LeftOut]
        let unreadable: [LeftOut]
    }

    let startedAt: Date
    let seconds: Double
    /// The categories asked for; empty for all of them.
    let requested: [String]
    let deleteMode: String
    /// Started by the schedule, not by hand.
    let scheduled: Bool
    /// The Develop menu's switches that were on.
    let switches: [String]
    /// Set when the scan failed or was stopped: it then lists no category.
    var error: String?
    var categories: [Category] = []
    /// Asked for, but absent from core's answer, which gives no reason.
    var unanswered: [String] = []
}

/// What a scan knew when it ended, for the reason of each item left unticked.
struct CleanScanContext {
    var mode: FfiDeleteMode = .permanent
    /// The items ticked when the scan ended.
    var ticked: Set<String> = []
    /// The items a kept-path rule holds, and whether those rules could be read at all.
    var kept: Set<String> = []
    var rulesRead = true
    /// The paths ticked before, for each category that already had a result: a scan of it again ticks nothing new.
    var carried: [String: Set<String>] = [:]
    /// Folders an app held at the scan before, which start as in a first scan, and the paths the person had unticked before that.
    var released: Set<String> = []
    var cleared: Set<String> = []
    /// What running apps held, by category, whether or not the sheet lists it (`HeldCachesSwitch`).
    var held: [String: [FfiHeldCache]] = [:]
    /// When each category was reported done, in seconds from the start.
    var doneAfter: [String: Double] = [:]
}

extension CleanScanLog {
    /// The replaced categories of `found`, as the scan left them. `asked` is empty for a scan of everything.
    @MainActor static func categories(_ found: [FfiCleanCategory], asked: Set<String>, context: CleanScanContext) -> [Category] {
        found.filter { asked.isEmpty || asked.contains($0.id) }.map { category in
            let items = category.candidates.map { candidate in
                let ticked = context.ticked.contains(candidate.id)
                return Item(path: candidate.path, bytes: candidate.sizeBytes, risk: "\(candidate.risk)", ticked: ticked,
                            why: ticked ? nil : why(candidate, in: category, context: context), isUpperBound: candidate.sizeIsUpperBound,
                            unreadableEntries: candidate.unreadableEntries)
            }
            return Category(
                id: category.id, status: status(category.status), action: "\(category.desktopAction)", foundBytes: category.totalBytes,
                tickedBytes: items.filter(\.ticked).reduce(0) { $0.saturatingAdd($1.bytes) }, doneAfter: context.doneAfter[category.id],
                items: items.sorted { $0.bytes > $1.bytes },
                held: (context.held[category.id] ?? []).map { LeftOut(path: $0.path, reason: "\($0.process) is running", bytes: $0.sizeBytes == 0 ? nil : $0.sizeBytes) },
                refused: category.refused.map { LeftOut(path: $0.path, reason: $0.reason) },
                unreadable: category.unreadable.map { LeftOut(path: $0.path, reason: "\($0.entries) unreadable: \($0.detail)") })
        }
    }

    /// Why the scan left `candidate` unticked: the first rule of `CleanState.preselected` and `scopedStart` that says so.
    @MainActor static func why(_ candidate: FfiCleanCandidate, in category: FfiCleanCategory, context: CleanScanContext) -> String {
        if !context.rulesRead { return "the kept paths could not be read, so nothing is ticked" }
        if context.kept.contains(candidate.id) { return "a kept path" }
        if CleanCatalog.neverOffered.contains(category.id) { return "a group the app does not offer" }
        if !CleanState.isActionable(category) { return "listed only: \(category.desktopAction)" }
        if category.desktopAction == .emptyTrash { return "the Trash is emptied only by hand" }
        if category.desktopAction == .deleteAsAdministrator { return "needs an administrator" }
        if let process = candidate.inUseBy { return "in use by \(process)" }
        if CleanState.isSensitive(candidate) { return "looks private" }
        if CleanState.isIdleUnproven(candidate) { return "outside git, so nothing says it is idle" }
        if CleanState.group(of: category) == .yourFiles { return "your files" }
        if CleanModelNames.categories.contains(category.id) { return "an AI model" }
        if !CleanCatalog.startsSelected.contains(category.id) { return "a group that starts unticked" }
        if CleanCatalog.ticksSafeItemsOnly.contains(category.id), candidate.risk != .safe { return "needs a look first" }
        if SmartCleanBuildOutputSwitch.covers(category.id), candidate.risk != .safe { return "its project is still being worked on" }
        if context.mode == .trash, CleanState.isPermanentByNature(category) { return "cannot go to the Trash, and Settings asks for the Trash" }
        if context.cleared.contains(candidate.path) { return "unticked by hand before an app held it" }
        if let before = context.carried[category.id], !context.released.contains(candidate.path) {
            return before.contains(candidate.path) ? "ticked before, and needs more care now" : "not ticked before this scan, and a rescan ticks nothing new"
        }
        return "holds something that is not ticked"
    }

    private static func status(_ status: FfiCategoryStatus) -> String {
        switch status {
        case .found: "found"
        case .appRunning(let app): "not scanned: \(app) is running"
        case .unavailable(let reason): "not available: \(reason)"
        case .failed(let detail): "failed: \(detail)"
        }
    }
}

/// `~/Library/Application Support/<bundle id>/scan-logs/`, one file per scan, the newest `kept`.
struct CleanScanLogStore: Equatable, Sendable {
    static let kept = 20
    static let prefix = "scan-"

    let directory: URL

    /// The app's own folder, beside its run reports; nil when Application Support cannot be named.
    static func standard() -> CleanScanLogStore? {
        CleanRunReportStore.standard().map {
            CleanScanLogStore(directory: $0.directory.deletingLastPathComponent().appendingPathComponent("scan-logs", isDirectory: true))
        }
    }

    /// Writes `log` and keeps the newest `kept` files this store named; nothing else in the folder is touched. A log that cannot be
    /// written is lost, never shown: the scan itself is fine.
    func write(_ log: CleanScanLog) {
        let manager = FileManager.default
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(log), (try? manager.createDirectory(at: directory, withIntermediateDirectories: true)) != nil,
              (try? data.write(to: directory.appendingPathComponent(Self.name(for: log.startedAt)), options: .atomic)) != nil else { return }
        for name in names().dropLast(Self.kept) { try? manager.removeItem(at: directory.appendingPathComponent(name)) }
    }

    /// The logs in this folder, oldest first.
    func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.wholeMatch(of: /scan-\d{4}-\d\d-\d\dT\d\d-\d\d-\d\d\.\d{3}Z\.json/) != nil }.sorted()
    }

    func read(_ name: String) throws -> CleanScanLog {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CleanScanLog.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    /// `scan-2026-12-25T10-21-03.123Z.json`: the start time in UTC, no colons, so the names sort by time.
    static func name(for start: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss.SSS'Z'"
        return prefix + formatter.string(from: start) + ".json"
    }
}
