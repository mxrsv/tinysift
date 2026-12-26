import Foundation
import TinyEngine

// Caches of sandboxed and Chromium-based apps on the Smart Clean sheet (spec 2026-12-25-sandbox-chromium-caches). Logic only.
//
// Public API
//   SandboxAndWebCachesSwitch   on in development and canary builds only
//   SandboxedAppsLine           the line App Caches carries when the last scan left other apps' containers alone
//   SandboxAndWebCaches         the app an item belongs to, so the sheet lists one row per app, and the apps a scan left out

/// Whether Smart Clean looks in other apps' containers and in the web profiles inside their data folders: on in development and canary
/// builds, where the Develop menu turns it off and on; off in a release until the owner says it is on. Checks and scenes set `override`.
enum SandboxAndWebCachesSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.sandboxAndWebCaches) }
}

/// What App Caches says when the last scan ran without Full Disk Access: macOS would have asked about each app, so core read none.
enum SandboxedAppsLine: Equatable {
    /// The access is still off: `Allow Full Disk Access`.
    case allowAccess
    /// It is on since that scan: `Scan`.
    case scan

    static let cardID = "user-caches"
    static let text = "Sandboxed apps were not scanned"
    /// Why App Caches' box is off when this line is all it has.
    static let onlyReason = "Allow Full Disk Access and scan to add this group"

    var button: String {
        switch self {
        case .allowAccess: PermissionCopy.allowFullDisk
        case .scan: "Scan"
        }
    }

    /// The line for a state whose last scan `leftOut` the containers; nil when it read them, or while the switch is off.
    static func of(leftOut: Bool, readable: Bool) -> SandboxedAppsLine? {
        guard SandboxAndWebCachesSwitch.isOn, leftOut else { return nil }
        return readable ? .scan : .allowAccess
    }
}

enum SandboxAndWebCaches {
    /// The categories core reads only with Full Disk Access.
    static let containerIDs = ["sandbox-caches", "group-caches"]
    /// The categories whose items are parts of one app's data, listed on the sheet as one row per app.
    static let listedByApp: Set<String> = ["electron-app-caches", "app-offline-data", "sandbox-caches", "group-caches"]

    struct App: Hashable {
        /// The folder its data is in, so two apps of one name stay two rows.
        let folder: String
        /// Core's word for it, else that folder's name.
        let name: String

        /// The app whose row lists this one: an extension keeps its data under its app's identifier with a part added
        /// (`com.acme.Tasks.Widget`), so the shortest such folder of the same name among `apps`, whatever their order.
        func row(among apps: some Sequence<App>) -> App {
            apps.filter { $0.name == name && folder.hasPrefix($0.folder + ".") }.min { $0.folder.count < $1.folder.count } ?? self
        }
    }

    /// The app `candidate` belongs to. Nil for a category not listed by app, a path outside those folders, or while the switch is off.
    static func app(of candidate: FfiCleanCandidate, in categoryID: String) -> App? {
        guard SandboxAndWebCachesSwitch.isOn, listedByApp.contains(categoryID), let folder = folder(of: candidate.path) else { return nil }
        for case .owningApp(let name) in candidate.evidence { return App(folder: folder, name: name) }
        return App(folder: folder, name: folder)
    }

    /// The apps, by their folders' names, whose data a scan left out of categories that offer nothing: one it could not read, or one only
    /// a lock says is open. An app known to be open is held instead. Empty while the switch is off.
    static func leftOut(_ categories: [FfiCleanCategory]) -> [String] {
        guard SandboxAndWebCachesSwitch.isOn else { return [] }
        let paths = categories.filter { listedByApp.contains($0.id) }.flatMap(\.refused).map(\.path)
        return Set(paths.compactMap(folder(of:))).sorted()
    }

    /// `Could not check Lark, Notion and 3 more`.
    static func couldNotCheck(_ apps: [String]) -> String {
        let named = apps.prefix(2)
        let more = apps.count - named.count
        return "Could not check " + (more > 0 ? "\(named.joined(separator: ", ")) and \(more) more" : named.joined(separator: " and "))
    }

    /// The folder in one of those three that holds `path`.
    private static func folder(of path: String) -> String? {
        for root in ["/Library/Application Support/", "/Library/Containers/", "/Library/Group Containers/"] {
            guard let range = path.range(of: root) else { continue }
            return path[range.upperBound...].split(separator: "/").first.map(String.init)
        }
        return nil
    }

    /// The deepest folder that holds every path, for Show in Finder; the path itself when there is one.
    static func commonFolder(_ paths: [String]) -> String? {
        guard var common = paths.first?.split(separator: "/", omittingEmptySubsequences: false) else { return nil }
        for path in paths.dropFirst() {
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            common = zip(common, parts).prefix { $0 == $1 }.map(\.0)
        }
        return common.joined(separator: "/")
    }
}
