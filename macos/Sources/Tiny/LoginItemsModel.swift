import Foundation
import TinyEngine

// The Login Items page's model (spec 2026-12-04-login-items-page): core's records as rows, the two sections, owner groups, the hero's
// counts and the sidebar's figure. Pure, so the native checks test it without an engine.
//
// Public API
//   LoginItemRow                 one item as the page draws it
//   LoginItemsPage(rows:)        the hero's counts and the table's lines, in order
//   LoginItemsLine               one line of the table: a group header, an owner's sub-header or an item

/// One item that starts on its own, as the page draws it.
struct LoginItemRow: Identifiable, Equatable, Sendable {
    enum Section: Int, CaseIterable, Sendable { case openAtLogin, background }

    /// Why a switch cannot change (Inferred: dimmed in place, a tooltip says why, a press shows a toast).
    enum Lock: Equatable, Sendable {
        /// A launch daemon or an agent outside the user's session: System Settings, with an administrator.
        case admin
        /// Another app's own item registered with macOS (`SMAppService`): only System Settings.
        case systemSettings
        /// Its plist could not be read; core's reason.
        case unreadable(String)
        /// The Open at Login list could not be read, so its switches are locked (Constraints).
        case listUnavailable
        /// TinySift's own `SMAppService` item is waiting for approval in System Settings.
        case needsApproval
    }

    let id: String
    let section: Section
    var name: String
    /// What the second line names: an Open at Login app's path; a background item's label, or its program or plist path where the label
    /// only repeats the name.
    let detail: String
    /// The owner app's name; nil when no app owns it.
    var ownerName: String?
    var ownerState: FfiLoginItemOwnerState
    /// The owner's group (`ownerKey(state:bundleID:name:)`).
    var ownerKey: String
    /// Where the logo is read (`NSWorkspace.icon(forFile:)`): the owner app, or the item's own app.
    var iconPath: String?
    let start: FfiLoginItemStart
    /// Switched on: launchd's override, or present in the Open at Login list.
    var on: Bool
    /// A process runs now.
    var running: Bool
    let lock: Lock?
    var notAppleSigned: Bool
    /// Its signature was not judged: its file lies in a folder macOS asks about, or the check did not finish. Never a warning (D268).
    var unchecked = false
    /// A check has judged it: a slower, older one that could not does not undo that.
    private var judged = false
    let turnedBackOn: Bool
    /// TinySift's own item.
    var isTinySift: Bool
    /// A startup file its removed app left behind, which TinySift may move to the Trash. Core's rule; an owner found later ends it.
    var removable = false

    private static let tinySiftBundleIDs: Set<String> = ["com.mxrsv.tinysift", "com.mxrsv.tinysift.canary", "com.mxrsv.tiny.dev"]

    /// Folds the slow signature check's verdict into this row, including a developer-team owner when found.
    mutating func apply(_ check: FfiLoginItemCheck) {
        notAppleSigned = notAppleSigned || check.notAppleSigned
        judged = judged || check.checked
        unchecked = !judged
        // An app turned off since the check started keeps what core read back.
        if on, check.pid != nil { running = true }
        guard let found = check.owner else { return }
        let name = found.state == .unknown ? nil : found.name
        ownerName = name
        ownerState = found.state
        if found.state != .gone { removable = false }
        // An Open at Login app is its own owner, and may have been listed by its file name until it was opened.
        if section == .openAtLogin, let name { self.name = name }
        ownerKey = Self.ownerKey(state: found.state, bundleID: found.bundleId, name: name)
        if let path = found.appPath { iconPath = path }
        if let bundleID = found.bundleId, Self.tinySiftBundleIDs.contains(bundleID) { isTinySift = true }
    }

    var locked: Bool { lock != nil }

    /// The name a person knows it by: its app's, for an item in the background, else its own without its maker's prefix.
    var title: String { section == .background ? ownerName ?? ReadableName.short(name) : name }
    /// Which piece of that app it is (`helper`); nil where its name says no more than the app's.
    var part: String? { section == .background ? ownerName.flatMap { ReadableName.part(of: name, owner: $0) } : nil }
    /// What a sentence and a search result call it: `Logi Options+ updater`. A name someone wrote stays as it is.
    var said: String { ReadableName.isIdentifier(name) ? [title, part].compactMap { $0 }.joined(separator: " ") : name }

    /// The group an item files under: its owner's bundle id, else its name; every item no app owns shares one group.
    static func ownerKey(state: FfiLoginItemOwnerState, bundleID: String?, name: String?) -> String {
        guard state != .unknown, let name else { return Self.unknownOwnerKey }
        return bundleID ?? name
    }

    static let unknownOwnerKey = "unknown"
    /// The owner is named and installed (not gone, not unknown).
    var ownerInstalled: Bool { ownerState == .installed && ownerName != nil }

    /// Core's record. `listAvailable` is false when macOS did not return the Open at Login list: that section's switches lock.
    init(_ item: FfiLoginItem, listAvailable: Bool = true) {
        id = item.id
        section = item.kind == .openAtLogin ? .openAtLogin : .background
        name = item.name
        let ownerName = item.owner.state == .unknown ? nil : item.owner.name
        self.ownerName = ownerName
        ownerState = item.owner.state
        ownerKey = Self.ownerKey(state: item.owner.state, bundleID: item.owner.bundleId, name: ownerName)
        iconPath = item.owner.appPath ?? item.appPath
        start = item.start
        on = item.enabled
        running = item.pid != nil
        notAppleSigned = item.notAppleSigned
        turnedBackOn = item.turnedBackOn
        removable = item.removable
        // Core knows it by its bundle id, which it does not read while the app lies in a folder macOS asks about (D268).
        isTinySift = item.isTinysift || (item.appPath != nil && item.appPath == Bundle.main.bundlePath)
        switch item.control {
        case .switchable: lock = section == .openAtLogin && !listAvailable && item.location == .loginItemsList ? .listUnavailable : nil
        case .admin: lock = .admin
        case .systemSettings: lock = .systemSettings
        case .unreadable: lock = .unreadable(item.unreadable ?? "")
        }
        if section == .openAtLogin {
            detail = item.appPath ?? (lock == .systemSettings ? LoginItemsCopy.addedByItself(item.owner.name ?? item.name) : item.label ?? "")
        } else {
            // Core names a launch item by its label, so the program, then the plist, says what it runs; the label only if neither does.
            let label = item.label == item.name ? nil : item.label
            detail = label ?? item.program ?? item.plistPath ?? item.label ?? ""
        }
    }

    /// A row built in place (TinySift's own item, fixtures).
    init(id: String, section: Section, name: String, detail: String, ownerName: String?, ownerState: FfiLoginItemOwnerState = .installed,
         ownerKey: String? = nil, iconPath: String? = nil, start: FfiLoginItemStart = .atLogin, on: Bool = true, running: Bool = false,
         lock: Lock? = nil, notAppleSigned: Bool = false, turnedBackOn: Bool = false, isTinySift: Bool = false) {
        self.id = id
        self.section = section
        self.name = name
        self.detail = detail
        self.ownerName = ownerName
        self.ownerState = ownerState
        self.ownerKey = ownerKey ?? Self.ownerKey(state: ownerState, bundleID: nil, name: ownerName)
        self.iconPath = iconPath
        self.start = start
        self.on = on
        self.running = running
        self.lock = lock
        self.notAppleSigned = notAppleSigned
        self.turnedBackOn = turnedBackOn
        self.isTinySift = isTinySift
    }
}

/// An owner with several background items: a quiet sub-header (logo, name, note, `N items`) over its rows (Inferred).
struct LoginItemsOwner: Equatable, Sendable {
    let key: String
    let name: String
    let state: FfiLoginItemOwnerState
    let iconPath: String?
    let count: Int
    /// `App is gone` is a warning only where a switch works under that owner (Inferred).
    let actionable: Bool
}

/// One line of the table, in order.
enum LoginItemsLine: Identifiable, Equatable, Sendable {
    /// `Open at login` or `In the background`: its count and, for the second, how many only System Settings can turn off.
    case group(LoginItemRow.Section, count: Int, locked: Int)
    case owner(LoginItemsOwner)
    /// An item. Every row leads with its owner's logo; `standalone` rows also carry their owner's note, rows under an owner's sub-header do not.
    case item(LoginItemRow, standalone: Bool)

    var id: String {
        switch self {
        case .group(let section, _, _): "group:\(section.rawValue)"
        case .owner(let owner): "owner:\(owner.key)"
        case .item(let row, _): row.id
        }
    }
}

/// The page's figures and lines from its rows.
struct LoginItemsPage: Equatable, Sendable {
    let rows: [LoginItemRow]

    var total: Int { rows.count }
    var on: Int { rows.filter(\.on).count }
    /// On and running now (D10's `Running now`).
    var running: Int { rows.filter { $0.on && $0.running }.count }
    /// On and not running: it starts at login, on a schedule or when asked.
    var waiting: Int { on - running }
    var off: Int { total - on }

    /// The startup files of removed apps TinySift may move, by the name each row shows.
    var leftBehind: [LoginItemRow] {
        rows.filter { $0.removable && $0.ownerState == .gone }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? Self.byName($0, $1) : order == .orderedAscending
        }
    }

    /// The table, in order: `Open at login` by name; `In the background` by owner (named owners by name, gone and unknown last), each
    /// owner's rows by name. Running state never reorders rows (Inferred: the layout does not move).
    var lines: [LoginItemsLine] {
        var lines: [LoginItemsLine] = []
        let opens = rows.filter { $0.section == .openAtLogin }.sorted(by: Self.byName)
        if !opens.isEmpty {
            lines.append(.group(.openAtLogin, count: opens.count, locked: opens.filter(\.locked).count))
            lines += opens.map { .item($0, standalone: true) }
        }
        let background = rows.filter { $0.section == .background }
        guard !background.isEmpty else { return lines }
        lines.append(.group(.background, count: background.count, locked: background.filter(\.locked).count))
        let owners = Dictionary(grouping: background, by: \.ownerKey)
        for key in owners.keys.sorted(by: { Self.ownerOrder(owners[$0]![0], owners[$1]![0]) }) {
            let items = owners[key]!.sorted(by: Self.byName)
            let first = items[0]
            // An owner with one item is that item's row, with its logo; an unknown owner always groups (mock).
            if items.count == 1, first.ownerName != nil {
                lines.append(.item(first, standalone: true))
                continue
            }
            lines.append(.owner(LoginItemsOwner(key: key, name: first.ownerName ?? LoginItemsCopy.unknownOwner, state: first.ownerState,
                                                iconPath: first.iconPath, count: items.count, actionable: items.contains { !$0.locked })))
            lines += items.map { .item($0, standalone: false) }
        }
        return lines
    }

    private static func byName(_ a: LoginItemRow, _ b: LoginItemRow) -> Bool {
        let order = a.name.localizedStandardCompare(b.name)
        return order == .orderedSame ? a.id < b.id : order == .orderedAscending
    }

    /// Named, installed owners first by name; then gone, then unknown, each by name.
    private static func ownerOrder(_ a: LoginItemRow, _ b: LoginItemRow) -> Bool {
        func rank(_ row: LoginItemRow) -> Int { row.ownerName == nil ? 2 : row.ownerState == .installed ? 0 : 1 }
        if rank(a) != rank(b) { return rank(a) < rank(b) }
        let order = (a.ownerName ?? "").localizedStandardCompare(b.ownerName ?? "")
        return order == .orderedSame ? a.ownerKey < b.ownerKey : order == .orderedAscending
    }
}
