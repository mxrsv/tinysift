import AppKit
import TinyEngine

// Why the disk is full, as logic (WF9 to WF13).
// No view, so the native checks compile it; `LookDiskBreakdownViews.swift` draws it.
//
// Public API
//   LookDiskGroups.name(_:) / symbol(_:) / blurb(_:)   a group's words and SF Symbol (WF3, WF11)
//   LookDiskRows.rows(_:measuring:)                     the list: groups by size (WF3 order while measuring), `Not measured` last (WF10)
//   LookDiskRows.strip(_:used:)                          `Used`, `Measured`, `Not measured` (WF10)
//   LookDiskRows.defaultPick(_:)                         `Not measured` while privacy refused folders, else the largest group (WF9)
//   LookDiskItems.items(of:apps:)                        a group's ten largest items, an app's containers folded into it (WF4, WF5)
//   LookDiskGap(result:accessObserved:)                  the `Not measured` card: causes and the one action (WF7, WF12)
//   LookDiskBar.bar(_:capacity:)                         the summary bar of the groups, `Not measured` hatched, what is available

/// A group's words and symbol (WF3): the names System Settings › Storage uses.
enum LookDiskGroups {
    static func name(_ group: FfiDiskGroup) -> String {
        switch group {
        case .applications: "Applications"
        case .documents: "Documents"
        case .developer: "Developer"
        case .iCloudDrive: "iCloud Drive"
        case .otherUsers: "Other Users & Shared"
        case .macOs: "macOS"
        case .systemData: "System Data"
        }
    }

    static func symbol(_ group: FfiDiskGroup) -> String {
        switch group {
        case .applications: "square.grid.2x2"
        case .documents: "doc"
        case .developer: "hammer"
        case .iCloudDrive: "icloud"
        case .otherUsers: "person.2"
        case .macOs: "macwindow"
        case .systemData: "gearshape"
        }
    }

    /// The detail card's one line: what the group holds.
    static func blurb(_ group: FfiDiskGroup) -> String {
        switch group {
        case .applications: "Apps in /Applications and ~/Applications. Apps that came with macOS count in macOS."
        case .documents: "Your own files in the home folder, with Mail, Messages and the Trash."
        case .developer: "Xcode data in ~/Library/Developer and tool folders such as ~/.cargo and ~/.npm."
        case .iCloudDrive: "Files iCloud Drive keeps on this Mac."
        case .otherUsers: "/Users/Shared. Other accounts’ home folders stay closed to TinySift."
        case .macOs: "The system volume and the volumes the Mac starts from, read from the disk."
        case .systemData: "App containers, app data, caches, logs and swap: everything else on the disk."
        }
    }

    /// WF3's order: the rows' order while measuring, so nothing re-sorts when the walk ends.
    static let order: [FfiDiskGroup] = [.applications, .documents, .developer, .iCloudDrive, .otherUsers, .macOs, .systemData]
}

/// One row of the breakdown list.
struct LookDiskRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case group(FfiDiskGroup)
        case gap
    }

    let kind: Kind
    let bytes: UInt64?
    /// Its share of the used space, for the row's short bar.
    let share: Double
    /// The size rank among the groups: the four largest carry the folder hues (Storage Explorer's rule, LV-C5).
    let rank: Int?
    /// `Not measured` while the result holds folders macOS's privacy protection refused: the warning state (WF12).
    let warning: Bool

    var id: String {
        switch kind {
        case .group(let group): "group:\(LookDiskGroups.name(group))"
        case .gap: LookDiskRows.gapID
        }
    }

    var name: String {
        switch kind {
        case .group(let group): LookDiskGroups.name(group)
        case .gap: "Not measured"
        }
    }

    var pending: Bool { bytes == nil }
}

enum LookDiskRows {
    static let gapID = "gap"

    /// The nonempty groups and the Applications entry, followed by `Not measured`. While measuring (no report) every group waits in WF3's order.
    /// `measuredWithAccess`: privacy refusals in a result measured with Full Disk Access are not the warning state (WF12).
    static func rows(_ report: FfiDiskBreakdown?, measuring: Bool, measuredWithAccess: Bool = false) -> [LookDiskRow] {
        guard let report, !measuring else {
            return LookDiskGroups.order.map { LookDiskRow(kind: .group($0), bytes: nil, share: 0, rank: nil, warning: false) }
                + [LookDiskRow(kind: .gap, bytes: nil, share: 0, rank: nil, warning: false)]
        }
        let used = Double(max(report.usedBytes, 1))
        let groups = report.groups.filter { $0.bytes > 0 || $0.group == .applications }
            .sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : LookDiskGroups.name($0.group) < LookDiskGroups.name($1.group) }
        let rows = groups.enumerated().map { index, group in
            LookDiskRow(kind: .group(group.group), bytes: group.bytes, share: Double(group.bytes) / used, rank: index, warning: false)
        }
        let closed = !measuredWithAccess && report.refused.contains { $0.refusal == .privacy && $0.count > 0 }
        return rows + [LookDiskRow(kind: .gap, bytes: report.notMeasuredBytes, share: Double(report.notMeasuredBytes) / used, rank: nil,
                                   warning: closed && report.notMeasuredBytes > 0)]
    }

    /// The strip's three figures; `measured` and `notMeasured` wait while measuring. `used` is the disk's own reading before a result.
    struct Strip: Equatable {
        let used: UInt64?
        let measured: UInt64?
        let notMeasured: UInt64?
        /// The walk found more than the volume reports: `Measured` is a floor (WF6).
        let atLeast: Bool
        let warning: Bool
    }

    static func strip(_ report: FfiDiskBreakdown?, measuring: Bool, used: UInt64?, measuredWithAccess: Bool = false) -> Strip {
        guard let report, !measuring else { return Strip(used: used, measured: nil, notMeasured: nil, atLeast: false, warning: false) }
        let closed = !measuredWithAccess && report.refused.contains { $0.refusal == .privacy && $0.count > 0 }
        return Strip(used: report.usedBytes, measured: report.measuredBytes, notMeasured: report.notMeasuredBytes, atLeast: report.inexact,
                     warning: closed && report.notMeasuredBytes > 0)
    }

    /// WF9: `Not measured` while privacy refused folders (the answer the user came for), else the largest group.
    static func defaultPick(_ rows: [LookDiskRow]) -> String? {
        if let gap = rows.first(where: { $0.kind == .gap && $0.warning }) { return gap.id }
        return rows.first { if case .group = $0.kind { !$0.pending } else { false } }?.id ?? rows.first?.id
    }

    /// `id` while listed, else the default.
    static func picked(_ id: String?, in rows: [LookDiskRow]) -> LookDiskRow? {
        rows.first { $0.id == id } ?? defaultPick(rows).flatMap { pick in rows.first { $0.id == pick } }
    }
}

/// Resolves an app container's identifier to an installed app (WF5). `NSWorkspace` in the app, a table in checks.
struct LookDiskApps: Sendable {
    /// The app bundle's path for a bundle identifier, or nil when no installed app claims it.
    var bundlePath: @Sendable (String) -> String?

    /// Launch Services, each identifier asked once per run: a detail card redraws often and lists hundreds of containers.
    static let system = LookDiskApps { id in
        if let hit = lookups.object(forKey: id as NSString) { return hit.length == 0 ? nil : hit as String }
        let path = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.path
        lookups.setObject((path ?? "") as NSString, forKey: id as NSString)
        return path
    }
    nonisolated(unsafe) private static let lookups = NSCache<NSString, NSString>()

    /// `com.app.Extension` folds into `com.app`; a group container `TEAMID.com.app` or `group.com.app` into `com.app`. A UUID, or an
    /// identifier no app claims, resolves to nothing.
    func app(for container: String) -> String? {
        var parts = container.split(separator: ".").map(String.init)
        if let first = parts.first, first.count == 10, first.allSatisfy({ $0.isUppercase || $0.isNumber }) { parts.removeFirst() }
        if parts.first == "group" || parts.first == "groups" { parts.removeFirst() }
        while parts.count >= 2 {
            if let path = bundlePath(parts.joined(separator: ".")) { return path }
            parts.removeLast()
        }
        return nil
    }
}

/// One item of a group's detail card.
struct LookDiskItem: Identifiable, Equatable {
    enum Picture: Equatable {
        /// The real logo of the app at this bundle path.
        case app(String)
        /// An app container no installed app claims.
        case unknownApp
        case folder
        case file
        case volume
        case smaller
    }

    let name: String
    let bytes: UInt64
    let picture: Picture
    /// Where it is: a folder opens in Storage Explorer, anything else reveals in Finder; nil for a volume and the smaller items.
    let path: String?
    /// Its hue slot (the first four), nil for `N smaller items`.
    let slot: Int?
    var id: String { "\(name)\u{0}\(path ?? "")" }

    var opensFolder: Bool { picture == .folder && path != nil }
}

enum LookDiskItems {
    static let shown = 10

    /// The group's largest items, an app's containers folded into one item with its logo, then `N smaller items` (WF4, WF5).
    static func items(of group: FfiDiskGroupReport, apps: LookDiskApps = .system) -> [LookDiskItem] {
        var merged: [(key: String, item: LookDiskItem)] = []
        var index: [String: Int] = [:]
        for item in group.items {
            let entry = describe(item, apps: apps)
            if let at = index[entry.key] {
                let held = merged[at].item
                merged[at].item = LookDiskItem(name: held.name, bytes: held.bytes + entry.item.bytes, picture: held.picture,
                                               path: held.bytes >= entry.item.bytes ? held.path : entry.item.path, slot: nil)
            } else {
                index[entry.key] = merged.count
                merged.append(entry)
            }
        }
        let sorted = merged.map(\.item).sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name < $1.name }
        let top = sorted.prefix(shown).enumerated().map { slot, item in
            LookDiskItem(name: item.name, bytes: item.bytes, picture: item.picture, path: item.path, slot: slot < 4 ? slot : nil)
        }
        let rest = sorted.dropFirst(shown)
        let count = UInt64(rest.count) + group.smallerCount
        let bytes = rest.reduce(group.smallerBytes) { $0 + $1.bytes }
        guard count > 0, bytes > 0 else { return Array(top) }
        let noun = group.group == .applications ? (count == 1 ? "app" : "apps") : (count == 1 ? "item" : "items")
        return top + [LookDiskItem(name: "\(count.formatted()) smaller \(noun)", bytes: bytes, picture: .smaller, path: nil, slot: nil)]
    }

    private static func describe(_ item: FfiDiskItem, apps: LookDiskApps) -> (key: String, item: LookDiskItem) {
        switch item.kind {
        case .container:
            if let app = apps.app(for: item.name) {
                let name = FileManager.default.displayName(atPath: app).replacingOccurrences(of: ".app", with: "")
                return ("app:\(app)", LookDiskItem(name: name, bytes: item.bytes, picture: .app(app), path: item.path, slot: nil))
            }
            let unnamed = UUID(uuidString: item.name) != nil
            return ("container:\(item.name)", LookDiskItem(name: unnamed ? "Unnamed container" : item.name, bytes: item.bytes,
                                                           picture: .unknownApp, path: item.path, slot: nil))
        case .app:
            return ("path:\(item.path ?? item.name)", LookDiskItem(name: item.name, bytes: item.bytes, picture: item.path.map(LookDiskItem.Picture.app) ?? .unknownApp,
                                                                   path: item.path, slot: nil))
        case .folder:
            return ("path:\(item.path ?? item.name)", LookDiskItem(name: item.name, bytes: item.bytes, picture: .folder, path: item.path, slot: nil))
        case .file:
            return ("path:\(item.path ?? item.name)", LookDiskItem(name: item.name, bytes: item.bytes, picture: .file, path: item.path, slot: nil))
        case .volume:
            return ("volume:\(item.name)", LookDiskItem(name: item.name, bytes: item.bytes, picture: .volume, path: nil, slot: nil))
        }
    }
}

/// The `Not measured` card (WF7, WF12): what the walk could not read, sorted by why, and the one action that would shrink it.
struct LookDiskGap: Equatable {
    struct Cause: Equatable, Identifiable {
        let refusal: FfiDiskRefusal
        let title: String
        let symbol: String
        let warning: Bool
        let paths: [String]
        /// Refused folders not named in `paths`.
        let more: UInt64
        var id: String { title }
    }

    enum Action: Equatable {
        /// The app's permission guide (`PermissionSheet.guide(.fullDiskAccess)`).
        case grantAccess
        /// Access is observed now but this result was measured without it.
        case measureAgain
    }

    static let snapshotsLine = "Also here: local snapshots, blocks that edited copies still share, and the file system’s own records."
    static let completeLine = "Everything on the disk was measured."

    let bytes: UInt64
    let warning: Bool
    let causes: [Cause]
    let action: Action?
    let line: String

    /// `measuredWithAccess`: the result was measured with Full Disk Access, so its privacy refusals are ones access does not lift (data
    /// vaults): named, never in the warning state, no action.
    init(report: FfiDiskBreakdown, accessObserved: Bool, measuredWithAccess: Bool = false) {
        bytes = report.notMeasuredBytes
        let order: [FfiDiskRefusal] = [.privacy, .otherAccount, .system]
        causes = order.compactMap { refusal in
            guard let found = report.refused.first(where: { $0.refusal == refusal && $0.count > 0 }) else { return nil }
            let named = UInt64(found.paths.count)
            let more = found.count > named ? found.count - named : 0
            switch refusal {
            case .privacy:
                return Cause(refusal: refusal, title: "Closed by macOS privacy", symbol: measuredWithAccess ? "lock" : "exclamationmark.circle",
                             warning: !measuredWithAccess, paths: found.paths, more: more)
            case .otherAccount:
                // One account's home is refused once per folder tried; the paths are the accounts, so no `more`.
                return Cause(refusal: refusal, title: "Other accounts", symbol: "person.2", warning: false, paths: found.paths, more: 0)
            case .system:
                return Cause(refusal: refusal, title: "Only macOS can read", symbol: "lock", warning: false, paths: found.paths, more: more)
            }
        }
        let closed = !measuredWithAccess && causes.contains { $0.refusal == .privacy }
        warning = closed && bytes > 0
        action = closed ? (accessObserved ? .measureAgain : .grantAccess) : nil
        line = bytes > 0 ? Self.snapshotsLine : Self.completeLine
    }
}

/// The summary bar while the breakdown shows (WF10): the groups by size in the folder hues (the four largest), the others `idle`,
/// `Not measured` hatched, then what is available. Before a result: the used space in `idle`, then what is available.
enum LookDiskBar {
    static let gapName = "Not measured"

    /// A finished report carries the capacity from its own measurement. Live capacity is for the intro or an active walk.
    static func capacity(_ report: FfiDiskBreakdown?, fallback: StorageState.Capacity) -> StorageState.Capacity {
        guard let report else { return fallback }
        return .available(FfiDiskCapacity(name: "", mountPoint: "/", totalBytes: report.containerBytes, availableBytes: report.availableBytes))
    }

    static func bar(_ report: FfiDiskBreakdown?, measuring: Bool, capacity: LookCapacity) -> LookFolderBar {
        guard let report, !measuring else { return LookFolderBar(capacity) }
        var parts = LookDiskRows.rows(report, measuring: false).compactMap { row -> LookFolderBar.Part? in
            guard case .group = row.kind, let bytes = row.bytes, bytes > 0 else { return nil }
            return LookFolderBar.Part(name: row.name, size: ResourceFormat.fileBytes(bytes), weight: Double(bytes),
                                      color: LookFolderHues.color(rank: row.rank) ?? Theme.Look.idle, hatched: false, isFolder: true, members: [row.id])
        }
        if report.notMeasuredBytes > 0 {
            parts.append(LookFolderBar.Part(name: gapName, size: ResourceFormat.fileBytes(report.notMeasuredBytes), weight: Double(report.notMeasuredBytes),
                                            color: Theme.Look.hatch, hatched: true, isFolder: true, members: [LookDiskRows.gapID]))
        }
        if report.availableBytes > 0 {
            parts.append(LookFolderBar.Part(name: "Available", size: ResourceFormat.fileBytes(report.availableBytes), weight: Double(report.availableBytes),
                                            color: Theme.Look.track, hatched: false, isFolder: false, members: [LookCapacity.availableID]))
        }
        return LookFolderBar(parts: parts)
    }
}

extension LookFolderBar {
    init(parts: [Part]) { self.parts = parts }
}

extension LookDiskRows {
    /// The header's count while measuring: `1.3M of 9.5M files`, or `1,284,551 files` before the volume's count is known.
    static func walked(_ progress: FfiProgress) -> String {
        let done = progress.completed.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
        guard let total = progress.total, total > 0 else { return "\(progress.completed.formatted()) files" }
        return "\(done) of \(total.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))) files"
    }

    /// `just now`, `4 minutes ago`: how old the result is.
    static func age(of date: Date, at now: Date) -> String {
        now.timeIntervalSince(date) < 60 ? "just now" : ageFormatter.localizedString(for: date, relativeTo: now)
    }

    nonisolated(unsafe) private static let ageFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

/// The intro's words (A17), on Storage and the board's Startup disk sheet.
enum LookStorageIntro {
    static func text(diskName: String) -> String {
        "TinySift measures each group on \(diskName): apps, documents, developer files, System Data. It takes a few minutes and moves "
            + "nothing. The result is kept until you measure again."
    }
}
