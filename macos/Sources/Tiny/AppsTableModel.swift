import Foundation
import TinyEngine

// The Applications table's logic: its rows, their order and the toolbar's `Uninstall…` and
// `Update All (N)…`. The level is `LookApplicationsLevel.swift`.

/// One app as the table shows it.
struct AppsTableRow: Identifiable, Equatable {
    let app: FfiInstalledApp
    var id: String { app.appId }
    /// The size; nil while its details are still being read.
    let size: UInt64?
    /// The read failed: the size shows `—`.
    let unread: Bool
    /// Read with the names; nil from a listing that has none.
    let kind: FfiAppKind?
    let lastUsed: Date?
    let running: Bool
    /// The app's Homebrew update, when it has one.
    let update: CaskUpdate?
    /// Its newer version from anywhere else (D322).
    var release: AppRelease?

    var loading: Bool { size == nil }
}

struct AppsTableSort: Equatable {
    enum Column: Equatable { case name, kind, lastUsed, size }

    var column = Column.size
    var ascending = false

    /// A click on a column title: a new column sorts descending (a name or a kind ascending), the sorted one turns round.
    func picking(_ next: Column) -> Self {
        next == column ? Self(column: column, ascending: !ascending) : Self(column: next, ascending: next == .name || next == .kind)
    }
}

/// What a toolbar button does now: whether it acts, its tooltip, and for a press while it cannot act whether that press is a wait on
/// other work (a toast names it, "Buttons stay put") rather than a reason that only the tooltip explains.
struct AppsTableControl: Equatable {
    let enabled: Bool
    let help: String
    /// Disabled because other work holds core's gate: a press shows the toast.
    var waits = false
    /// `Uninstall…` on a running app: the press quits it first (A5).
    var quits = false
}

/// Why a write from the table waits: the disk measurement (its toast offers Stop) or another scan or write.
enum AppsTableWait: Equatable {
    case measurement
    case other(String)

    var text: String {
        switch self {
        case .measurement: AppsTableCopy.waitingForMeasurement
        case .other(let reason): reason
        }
    }
}

enum AppsTableCopy {
    static let waitingForMeasurement = "Waiting for the disk measurement to finish"
    static let upToDate = "All apps are up to date"
    static let pickToUninstall = "Pick an app to uninstall it"
    static let busy = "Wait for the current action to finish"
    static let checkFailed = "The update check failed"
    static let checking = "Checking for updates"

    static func quitBefore(_ name: String) -> String { "Quit \(name) before uninstalling" }
    static func review(_ name: String) -> String { "Review what uninstalling \(name) moves to the Trash" }
    static func quitDone(_ name: String) -> String { "\(name) quit. Press Uninstall… to review" }
    static func quitRefused(_ name: String) -> String { "\(name) didn’t quit. It may be asking to save a document." }
    static func notListed(_ name: String) -> String { "\(name) is not in the list of apps TinySift can uninstall." }
    static let appUpdates = "app updates"
    static func opensAfter(_ name: String) -> String { "The review of \(name) opens after that." }
    /// The name's tooltip: the date behind `6 days ago`, which the row's actions stand over under the pointer; nil while it is read.
    static func lastUsed(_ date: Date?, loading: Bool) -> String? {
        date.map { "Last used \($0.formatted(date: .long, time: .omitted))" } ?? (loading ? nil : "macOS has no last-used date for this app")
    }
    static func updateTo(_ name: String, _ version: String) -> String { "Update \(name) to \(version)" }
    static func noMatch(_ query: String) -> String { "No app matches “\(query)”" }
    static func updateAll(_ count: Int) -> String { count > 0 ? "Update All (\(count))…" : "Update All…" }
}

enum AppsTableModel {
    /// The rows from the listing: the names-first rows while their details arrive (`sizing`), else the loaded list with its sizes.
    static func rows(listed: [FfiInstalledApp], sizing: Bool, kinds: [String: FfiAppKind], details: [String: FfiAppDetails],
                     failed: Set<String>, running: Set<String>, updates: [CaskUpdate],
                     releases: [AppRelease] = []) -> [AppsTableRow] {
        let byPath = Dictionary(updates.compactMap { update in update.appPath.map { (Self.key($0), update) } }, uniquingKeysWith: { first, _ in first })
        let released = Dictionary(releases.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return listed.map { app in
            let read = details[app.path], didFail = failed.contains(app.path)
            // While sizes arrive a row waits for its read; a loaded list carries every size (a background refresh's are newer).
            let size: UInt64? = sizing ? read.map(\.sizeBytes) ?? (didFail ? app.sizeBytes : nil) : app.sizeBytes
            let lastUsed = read?.lastUsedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            // A failed read keeps a size the listing already had (a fake that lists with sizes); only an unknown one reads `—`.
            return AppsTableRow(app: app, size: size, unread: didFail && size == 0, kind: kinds[app.path], lastUsed: lastUsed,
                                running: running.contains(app.path), update: byPath[Self.key(app.path)], release: released[app.path])
        }
    }

    /// The rows the filter keeps, in the table's order. While sizes arrive the rows keep name order, so none jumps as its size lands;
    /// the sort applies once every size is in.
    static func ordered(_ rows: [AppsTableRow], sort: AppsTableSort, query: String, sizing: Bool) -> [AppsTableRow] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let kept = needle.isEmpty ? rows : rows.filter { $0.app.name.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        let byName: (AppsTableRow, AppsTableRow) -> Bool = { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending }
        guard !sizing else { return kept.sorted(by: byName) }
        return kept.sorted { a, b in
            let order: ComparisonResult = switch sort.column {
            case .name: a.app.name.localizedStandardCompare(b.app.name)
            case .size: compare(a.size ?? 0, b.size ?? 0)
            case .kind: kindTitle(a.kind).localizedStandardCompare(kindTitle(b.kind))
            case .lastUsed: compare(a.lastUsed ?? .distantPast, b.lastUsed ?? .distantPast)
            }
            if order == .orderedSame { return byName(a, b) }
            return sort.ascending ? order == .orderedAscending : order == .orderedDescending
        }
    }

    /// `Today`, `Yesterday`, `6 days ago`, then months and years: how long an app has not been used reads at once (D365, for D214's date).
    static func lastUsedTitle(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<1: return "Today"
        case 1: return "Yesterday"
        case ..<31: return "\(days) days ago"
        case ..<365: return days < 60 ? "1 month ago" : "\(days / 30) months ago"
        default: return days < 730 ? "1 year ago" : "\(days / 365) years ago"
        }
    }

    /// Finder's words for an architecture.
    static func kindTitle(_ kind: FfiAppKind?) -> String {
        switch kind {
        case .appleSilicon: "Apple Silicon"
        case .universal: "Universal"
        case .intel: "Intel"
        case .other: "Other"
        case nil: ""
        }
    }

    /// `Uninstall…`: off with no pick or a blocked app (tooltip only), off while other work holds the gate (a press shows the toast),
    /// red once it can act; on a running app the press quits first.
    static func uninstall(picked: AppsTableRow?, busy: Bool, wait: AppsTableWait?, quitFailed: Bool = false) -> AppsTableControl {
        guard let picked else { return AppsTableControl(enabled: false, help: AppsTableCopy.pickToUninstall) }
        if let reason = picked.app.blockedReason { return AppsTableControl(enabled: false, help: reason) }
        if let wait { return AppsTableControl(enabled: false, help: wait.text, waits: true) }
        if busy { return AppsTableControl(enabled: false, help: AppsTableCopy.busy) }
        if picked.running && !quitFailed { return AppsTableControl(enabled: true, help: AppsTableCopy.quitBefore(picked.app.name), quits: true) }
        return AppsTableControl(enabled: true, help: AppsTableCopy.review(picked.app.name))
    }

    /// `Update All (N)…`: always in the toolbar ("Buttons stay put"); off with no update, a failed check, while an
    /// update runs, or while other work holds the gate.
    static func updateAll(count: Int, checkFailed: Bool, checking: Bool, busy: Bool,
                          wait: AppsTableWait?) -> AppsTableControl {
        if checkFailed { return AppsTableControl(enabled: false, help: AppsTableCopy.checkFailed) }
        if count == 0 { return AppsTableControl(enabled: false, help: checking ? AppsTableCopy.checking : AppsTableCopy.upToDate) }
        if let wait { return AppsTableControl(enabled: false, help: wait.text, waits: true) }
        if busy { return AppsTableControl(enabled: false, help: AppsTableCopy.busy) }
        return AppsTableControl(enabled: true, help: "Review every update before anything is replaced")
    }

    /// A row's `Update`: present only on a row with an update; off while an update runs or other work holds the gate.
    static func rowUpdate(to version: String, name: String, busy: Bool, wait: AppsTableWait?) -> AppsTableControl {
        if let wait { return AppsTableControl(enabled: false, help: wait.text, waits: true) }
        if busy { return AppsTableControl(enabled: false, help: AppsTableCopy.busy) }
        return AppsTableControl(enabled: true, help: AppsTableCopy.updateTo(name, version))
    }

    private static func compare<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult { a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame }

    /// A path two sources may write differently, as both compare it.
    static func key(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path }
}
