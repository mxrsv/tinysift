import Foundation
import TinyEngine

/// What the Applications sheet's Leftovers list says about the apps no longer on this Mac (`LeftoversState`). Pure words from core's
/// records: a row is something to look at in Finder and nothing else.
enum LeftoversCopy {
    static let scanningTitle = "Scanning for leftovers…"
    static let failedTitle = "The scan couldn’t finish"
    static let stoppedTitle = "Scan stopped"
    static let noneTitle = "No leftovers found"
    static let caption = "Left by apps no longer on this Mac."
    static let containersUnread = "App containers were not checked. They need Full Disk Access."
    static let placesUnread = "Some folders could not be read, so apps may be missing."

    /// `3 items · last changed 14/3/26`: items, since a preference file is no folder.
    static func reason(_ app: FfiGoneApp) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(app.lastChangedAt))
        let changed = date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))
        return "\(app.paths.count) \(app.paths.count == 1 ? "item" : "items") · last changed \(changed)"
    }

    /// The size, a floor when part of it could not be read.
    static func size(_ app: FfiGoneApp) -> String { CleanSizeMark.floor(app.partlyUnread).write(CleanCopy.bytes(app.sizeBytes)) }

    static func spoken(_ app: FfiGoneApp) -> String { [app.bundleId, reason(app), size(app)].joined(separator: ", ") }

    /// A path in a row's menu: `Containers/com.acme.Paint`, without the `~/Library` they all share.
    static func place(_ path: String) -> String {
        let parts = path.split(separator: "/")
        return parts.suffix(2).joined(separator: "/")
    }
}
