import Foundation
import TinyEngine

/// What the Applications sheet's Leftovers list says about the apps no longer on this Mac (`LeftoversState`). Pure words from core's
/// records.
enum LeftoversCopy {
    static let scanningTitle = "Scanning for leftovers…"
    static let stoppingTitle = "Stopping…"
    static let failedTitle = "The scan couldn’t finish"
    static let stoppedTitle = "Scan stopped"
    static let noneTitle = "No leftovers found"
    /// What core asks of a listed app's files (`IDLE_DAYS`), drawn brighter than the rest of the caption.
    static let idleRule = "Unchanged for 14 days"
    /// Goes on from `idleRule`; an empty list has nothing to select.
    static func caption(empty: Bool) -> String { ", from apps no longer on this Mac." + (empty ? "" : " Nothing is selected for you.") }
    static let noneText = "Files of an app you just removed show here once they stay unchanged for 14 days."
    static let containersUnread = "App containers were not checked, so nothing can be moved. They need Full Disk Access."
    static let placesUnread = "Some folders could not be read, so apps may be missing."
    /// A folder that is a link, or that macOS does not open, may hide a recent change in a listed app's data.
    static func placesLock(_ places: [String]) -> String {
        "\(places.map { "“\(($0 as NSString).lastPathComponent)”" }.joined(separator: ", ")) in your Library could not be read, so nothing can be moved."
    }

    /// An app on this Mac whose identifier, or a helper's, core could not read may own a row.
    static func unidentified(_ names: [String]) -> String {
        let shown = names.count == 1 ? "“\(names[0])”" : "\(names.count) installed apps, such as “\(names[0])”,"
        return "\(shown) could not be read in full, so files still in use may be listed and nothing can be moved."
    }

    /// A row's title: what the app was called, or its identifier without its maker's prefix when nothing it left says (D364). The whole
    /// identifier is the row's tooltip, and stands in the row where another app of the list would read the same.
    static func title(_ app: FfiGoneApp, among apps: [FfiGoneApp] = []) -> String {
        app.name == nil && isAlike(app, among: apps) ? app.bundleId : ownTitle(app)
    }

    /// The title a row has with no other app beside it.
    private static func ownTitle(_ app: FfiGoneApp) -> String { app.name ?? ReadableName.short(app.bundleId) }

    private static func isAlike(_ app: FfiGoneApp, among apps: [FfiGoneApp]) -> Bool {
        apps.contains { $0.appId != app.appId && ownTitle($0).localizedCaseInsensitiveCompare(ownTitle(app)) == .orderedSame }
    }

    private static func changed(_ seconds: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(seconds))
        return "last changed \(date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits)))"
    }

    /// `3 items · last changed 14/3/26`, after the identifier where two apps had one name. Items, since a preference file is no folder.
    static func reason(_ app: FfiGoneApp, among apps: [FfiGoneApp] = []) -> String {
        [app.name != nil && isAlike(app, among: apps) ? app.bundleId : nil, "\(app.paths.count) \(app.paths.count == 1 ? "item" : "items")", changed(app.lastChangedAt)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// VoiceOver has no tooltip, so it says the identifier.
    static func spoken(_ app: FfiGoneApp) -> String {
        [title(app), app.bundleId, reason(app), CleanCopy.bytes(app.sizeBytes)].joined(separator: ", ")
    }

    /// A path in a row's menu: `Containers/com.acme.Paint`, without the `~/Library` they all share.
    static func place(_ path: String) -> String {
        let parts = path.split(separator: "/")
        return parts.suffix(2).joined(separator: "/")
    }

    // MARK: Only shown

    static let unsureTitle = "Check these yourself"
    static let unsureCaption = "They may still be in use or hold your documents. TinySift only shows them."

    /// Core names such a row by its app, else by its identifier.
    static func title(_ shown: FfiUnsureLeftovers) -> String { shown.name == shown.bundleId ? ReadableName.short(shown.name) : shown.name }

    /// Why a row is only shown: `Other Acme apps are installed`, `Matches by name only · last changed 27/9/26`.
    static func reason(_ shown: FfiUnsureLeftovers) -> String {
        switch shown.why {
        case .vendorPresent(let vendor): "Other \(vendor.prefix(1).uppercased() + vendor.dropFirst()) apps are installed"
        case .holdsDocuments: "May hold documents you made"
        case .nameOnly: "Matches by name only · \(changed(shown.lastChangedAt))"
        }
    }

    static func spoken(_ shown: FfiUnsureLeftovers) -> String {
        [title(shown), shown.bundleId, reason(shown), CleanCopy.bytes(shown.sizeBytes)].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: Moving

    static let movingTitle = "Moving to the Trash"
    static let recheckLine = "Checking again that these apps are gone…"
    static let moveTitle = "Move to Trash…"
    static let selectionCaption = "Everything a ticked app left goes, its settings and data included."
    static let expired = "The list was too old to act on, so nothing was moved."

    private static func items(_ apps: [FfiGoneApp]) -> Int { apps.reduce(0) { $0 + $1.paths.count } }
    private static func bytes(_ apps: [FfiGoneApp]) -> String { CleanCopy.bytes(apps.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }) }

    /// `2 of 4 · 2.4 GB`.
    static func selection(_ chosen: [FfiGoneApp], of count: Int) -> String {
        chosen.isEmpty ? "0 of \(count)" : "\(chosen.count) of \(count) · \(bytes(chosen))"
    }

    /// Before a move and in what is kept of it, an app no file names is its whole identifier: another may shorten to the same word.
    private static func exact(_ app: FfiGoneApp) -> String { app.name ?? app.bundleId }

    /// `Paint` or `Paint and 2 more`.
    private static func names(_ apps: [FfiGoneApp]) -> String {
        guard let first = apps.first else { return "" }
        return apps.count == 1 ? exact(first) : "\(exact(first)) and \(apps.count - 1) more"
    }

    /// What the in-flight marker records and the relaunch notice prints.
    static func summary(_ chosen: [FfiGoneApp]) -> String {
        "Move what \(names(chosen)) left (\(CleanCopy.items(items(chosen))), \(bytes(chosen))) to Trash"
    }

    private static let confirmedPaths = 6

    static func confirmation(_ chosen: [FfiGoneApp]) -> ConfirmationCopy {
        let paths = chosen.flatMap(\.paths), count = paths.count
        var copy = ConfirmationCopy(
            title: chosen.count == 1 ? "Move what “\(exact(chosen[0]))” left to the Trash?" : "Move what \(chosen.count) apps left to the Trash?",
            message: "\(CleanCopy.items(count)), \(bytes(chosen)), including settings and data. \(count == 1 ? "It stays" : "They stay") in the Trash until you empty it.",
            confirmLabel: "Move to Trash", isDestructive: false)
        copy.paths = Array(paths.prefix(confirmedPaths))
        copy.pathsMore = count > confirmedPaths ? "and \(count - confirmedPaths) more" : nil
        copy.note = "TinySift checks again first and leaves an app that is back or was used. It cannot see apps on a drive that is not connected."
        return copy
    }

    /// The run was refused before anything moved.
    static func moveError(_ error: FfiError) -> String {
        switch error {
        case .Busy: UninstallCopy.busy
        case .InvalidInput(let detail): "TinySift rejected the selection: \(detail). Nothing was moved."
        case .Cancelled: "You stopped it before anything was moved."
        case .ProtectionChanged: "The list of kept paths changed, so nothing was moved."
        case .PreviewInvalid: "The list could no longer be used, so nothing was moved."
        case .UninstallRefused(.claimsUnknown): "An app or a folder could not be read, so TinySift cannot tell what is left over. Nothing was moved."
        default: "Nothing was moved. \(ActionCopy.describe(error))"
        }
    }

    /// The per-item line. Core gives one reason for an app that is back, was used, or is no longer just as listed.
    static func outcome(_ outcome: FfiItemOutcome) -> String {
        if case .skipped(.changed, _) = outcome { return "Skipped: its app may be back or in use, or its files changed, so TinySift left it where it was" }
        return UninstallCopy.outcome(outcome)
    }

    /// Why a run stopped early.
    static func stopped(_ stop: FfiUninstallStop?) -> String? {
        guard case .appCheckFailed(let detail)? = stop else { return UninstallCopy.stopped(stop) }
        return "Stopped because TinySift could not check again that these apps are gone (\(detail)). Items after that point were not attempted."
    }

    static func reportTitle(_ report: FfiUninstallReport?) -> String {
        guard let report else { return "Result unknown" }
        let total = report.results.count
        return report.movedCount == UInt64(total) ? "\(CleanCopy.items(total)) moved to the Trash" : "\(report.movedCount) of \(CleanCopy.items(total)) moved"
    }
}
