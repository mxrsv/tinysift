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
    static let caption = "Left by apps no longer on this Mac. Nothing is selected for you."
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

    /// `3 items · last changed 14/3/26`: items, since a preference file is no folder.
    static func reason(_ app: FfiGoneApp) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(app.lastChangedAt))
        let changed = date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))
        return "\(app.paths.count) \(app.paths.count == 1 ? "item" : "items") · last changed \(changed)"
    }

    static func spoken(_ app: FfiGoneApp) -> String { [app.bundleId, reason(app), CleanCopy.bytes(app.sizeBytes)].joined(separator: ", ") }

    /// A path in a row's menu: `Containers/com.acme.Paint`, without the `~/Library` they all share.
    static func place(_ path: String) -> String {
        let parts = path.split(separator: "/")
        return parts.suffix(2).joined(separator: "/")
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

    /// `com.acme.Paint` or `com.acme.Paint and 2 more`.
    private static func names(_ apps: [FfiGoneApp]) -> String {
        guard let first = apps.first else { return "" }
        return apps.count == 1 ? first.bundleId : "\(first.bundleId) and \(apps.count - 1) more"
    }

    /// What the in-flight marker records and the relaunch notice prints.
    static func summary(_ chosen: [FfiGoneApp]) -> String {
        "Move what \(names(chosen)) left (\(CleanCopy.items(items(chosen))), \(bytes(chosen))) to Trash"
    }

    private static let confirmedPaths = 6

    static func confirmation(_ chosen: [FfiGoneApp]) -> ConfirmationCopy {
        let paths = chosen.flatMap(\.paths), count = paths.count
        var copy = ConfirmationCopy(
            title: chosen.count == 1 ? "Move what “\(chosen[0].bundleId)” left to the Trash?" : "Move what \(chosen.count) apps left to the Trash?",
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
