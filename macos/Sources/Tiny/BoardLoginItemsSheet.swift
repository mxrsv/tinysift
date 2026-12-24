import Foundation
import TinyEngine

// What the board's Login Items sheet says (spec 2026-12-13-widget-board, track B; D94, D98, D104, D106, D108, D150, D201 and the
// owner's answers of 2026-12-21, D242 to D248), from `LoginItemsState` and `LoginItemsPage`. Logic only: every count and sentence is
// the Login Items page's, and nothing here switches anything (`BoardLoginItemsSheetView` switches through `LoginItemsState.toggle`).
// The sheet follows the tool sheets' frame with no tick, no footer and no confirmation: each row's switch acts at once and offers Undo
// (D243).
//
// Public API
//   BoardLoginItemsSheet.make(items:now:)   the header's caption, then the list (result line, card, two groups) or a message
//   BoardLoginItemsSheet.Row.of(_:)         one item's row: its second line, its warning and its switch

@MainActor struct BoardLoginItemsSheet: Equatable {
    static let title = AppState.Screen.loginItems.title

    /// A group lists ten items before `Show N more` (D108).
    static let rowLimit = 10

    /// The card's waiting part: the disk sheet's middle shade (`Board.diskShades`, `#A3A3A3`), between running's white and off's free fill.
    static let waitingShade = 3

    enum Body: Equatable {
        case list(List)
        case message(Message)
    }

    /// What the header says under the title: when the list was read (D247), or that it is being read.
    let caption: String
    let body: Body

    struct List: Equatable {
        var result: Result?
        let summary: Summary
        let groups: [Group]
    }

    /// The sheet with no list: the first read, a first read that failed, or nothing that starts on its own.
    struct Message: Equatable {
        let title: String
        var text: String?
        var spinning = false
        /// The body offers Try Again (a failed first read, D150's words).
        var retries = false
    }

    /// The card (D242): how many items are on, of how many, and one bar of three parts, running, waiting and off, in the board's
    /// shades, told apart by gaps and the legend's words (DESIGN.md "Board › Colour roles": green is Smart Clean's alone).
    struct Summary: Equatable {
        let figure: String
        let counts: String
        let parts: [Part]
        let spoken: String
    }

    struct Part: Equatable, Identifiable {
        enum Fill: Equatable { case value, waiting, off }
        let name: String
        let count: Int
        let fill: Fill
        var id: String { name }
    }

    /// `Open at login` or `In the background` (D244): one flat list each, owners in the page's order, no owner's sub-header.
    struct Group: Equatable, Identifiable {
        let section: LoginItemRow.Section
        let title: String
        /// How many only System Settings can turn off, in the background.
        let note: String?
        let figure: String
        let rows: [Row]
        var id: Int { section.rawValue }
    }

    /// One item (D244, D245): its logo, its name, and one second line of its owner, when it starts, `Running` and what it runs. A warning
    /// (`App is gone`, `Not signed by Apple`) leads that line in orange; a quiet note (`No app owns it`) leads it in gray.
    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        let warning: String?
        let note: String?
        let line: String
        let on: Bool
        let lock: LoginItemRow.Lock?
        /// Where the logo is read: the owner app or the item's own app.
        let iconPath: String?
        /// The owner is gone (a dashed app) or unknown (a question mark).
        let ownerState: FfiLoginItemOwnerState
        let named: Bool

        /// Why the switch cannot change, for its tooltip; nil when it can.
        var lockedHelp: String? { lock.map(LoginItemsCopy.lockedHelp) }

        /// The row for VoiceOver: the name, its warning and its second line.
        var spoken: String { [name, warning, note, line].compactMap { $0 }.joined(separator: ", ") }

        static func of(_ row: LoginItemRow) -> Row {
            var warning: String?
            var note: String?
            var parts: [String] = []
            if case .unreadable = row.lock {
                note = LoginItemsCopy.cantRead
            } else {
                switch row.ownerState {
                // `App is gone` warns only where the switch works: a gone app's locked daemon is not the person's to act on.
                case .gone: if row.locked { note = LoginItemsCopy.appGone } else { warning = LoginItemsCopy.appGone }
                case .unknown: note = LoginItemsCopy.noOwner
                case .installed: if row.ownerName == nil { note = LoginItemsCopy.noOwner }
                }
            }
            if row.unchecked, note != LoginItemsCopy.cantRead { note = LoginItemsCopy.notChecked }
            if row.turnedBackOn { note = LoginItemsCopy.turnedBackOn }
            if row.notAppleSigned { warning = LoginItemsCopy.notSignedByApple }
            if let owner = row.ownerName, owner != row.name, row.ownerInstalled { parts.append(owner) }
            parts.append(LoginItemsCopy.starts(row.start, on: row.on))
            if row.running { parts.append(LoginItemsCopy.runningWord) }
            if !row.detail.isEmpty { parts.append(row.detail) }
            return Row(id: row.id, name: row.name, warning: warning, note: note, line: parts.joined(separator: " · "), on: row.on,
                       lock: row.lock, iconPath: row.iconPath, ownerState: row.ownerState, named: row.ownerName != nil)
        }
    }

    /// The result line under the header (D92, D104, D246): the notice the last switch left. A line with Undo has no ×; it stays until the
    /// next Refresh or switch, and across a close. Any other settled line has a ×.
    struct Result: Equatable {
        let mark: BoardToolMark
        let title: String
        /// Undo turns the item back on.
        let undo: Bool
        /// `Open Login Items` (a press on a locked switch, TinySift waiting for approval).
        let opensSettings: Bool
        /// The line carries a ×: settled and without Undo.
        let dismissable: Bool

        /// `rows`: what the last read shows. Undo stands only while its item reads off: an item its app turned back on has nothing to
        /// undo, and its line takes a × instead.
        static func of(_ notice: LoginItemsNotice, rows: [LoginItemRow]) -> Result {
            let mark: BoardToolMark = switch notice.tone {
            case nil: .running
            case .warning?, .failure?: .warning
            case .success?: .symbol("checkmark")
            case .info?: .symbol("info.circle")
            case .unknown?: .symbol("questionmark.circle")
            }
            let undo = notice.undoID.map { id in rows.contains { $0.id == id && !$0.on } } ?? false
            return Result(mark: mark, title: notice.text, undo: undo, opensSettings: notice.opensSettings,
                          dismissable: !notice.running && !undo)
        }
    }

    static func make(items: LoginItemsState, now: Date) -> BoardLoginItemsSheet {
        let caption = caption(items, now: now)
        if case .failed(let why) = items.phase {
            return BoardLoginItemsSheet(caption: caption, body: .message(Message(title: LoginItemsCopy.readFailedTitle, text: why, retries: true)))
        }
        guard items.readAt != nil else {
            return BoardLoginItemsSheet(caption: caption, body: .message(Message(title: LoginItemsCopy.reading, spinning: true)))
        }
        let page = items.page
        guard !page.rows.isEmpty else {
            return BoardLoginItemsSheet(caption: caption, body: .message(Message(title: LoginItemsCopy.emptyTitle, text: LoginItemsCopy.emptyLine)))
        }
        return BoardLoginItemsSheet(caption: caption, body: .list(List(result: items.notice.map { Result.of($0, rows: page.rows) }, summary: summary(page),
                                                                        groups: groups(page))))
    }

    static func caption(_ items: LoginItemsState, now: Date) -> String {
        if items.isReading { return LoginItemsCopy.reading }
        guard let readAt = items.readAt else { return "" }
        return LoginItemsCopy.readAgo(readAt, now: now)
    }

    static func summary(_ page: LoginItemsPage) -> Summary {
        let parts = [Part(name: LoginItemsCopy.running, count: page.running, fill: .value),
                     Part(name: LoginItemsCopy.waiting, count: page.waiting, fill: .waiting),
                     Part(name: LoginItemsCopy.off, count: page.off, fill: .off)]
        let counts = "\(LoginItemsCopy.itemsOn(page.on)), \(LoginItemsCopy.ofTotal(page.total))"
        let spoken = "\(page.on) \(counts). " + parts.map { "\($0.name) \($0.count)" }.joined(separator: ", ")
        return Summary(figure: "\(page.on)", counts: counts, parts: parts, spoken: spoken)
    }

    /// The two groups in the page's order: `Open at login` by name, `In the background` by owner (named owners first, gone and unknown
    /// last), each owner's items by name. A group with no item is not drawn.
    static func groups(_ page: LoginItemsPage) -> [Group] {
        var rows: [LoginItemRow.Section: [Row]] = [:]
        var locked: [LoginItemRow.Section: Int] = [:]
        for line in page.lines {
            switch line {
            case .group(let section, _, let count): locked[section] = count
            case .item(let row, _): rows[row.section, default: []].append(.of(row))
            case .owner: break
            }
        }
        return LoginItemRow.Section.allCases.compactMap { section in
            guard let list = rows[section], !list.isEmpty else { return nil }
            let held = locked[section] ?? 0
            return Group(section: section, title: section == .openAtLogin ? LoginItemsCopy.openAtLogin : LoginItemsCopy.background,
                         note: section == .background && held > 0 ? LoginItemsCopy.onlyInSettings(held) : nil,
                         figure: LoginItemsCopy.count(list.count), rows: list)
        }
    }

    /// `Show 8 more`: the rows past the tenth, with no size (Login Items has none).
    static func more(_ hidden: Int) -> String { "Show \(hidden) more" }
}
