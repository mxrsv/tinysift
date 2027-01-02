import Foundation
import TinyEngine

// What the board's Login Items sheet says (spec 2026-12-13-widget-board, track B; D94, D98, D104, D106, D108, D150, D201 and the
// owner's answers of 2026-12-21, D242 to D248), from `LoginItemsState` and `LoginItemsPage`. Logic only: every count and sentence is
// the Login Items page's, and nothing here switches anything (`BoardLoginItemsSheetView` switches through `LoginItemsState.toggle`).
// The sheet follows the tool sheets' frame with no footer: each row's switch acts at once and offers Undo, with no tick and no
// confirmation (D243). One group is different while `StartupFilesSwitch` is on: the startup files of removed apps, first in the list, have
// a tick each, none of them ticked for the person, and one button under them that asks before it moves them to the Trash.
//
// Public API
//   BoardLoginItemsSheet.make(items:now:)   the header's caption, then the list (result line, figures, two groups) or a message
//   BoardLoginItemsSheet.Row.of(_:alike:)   one item's row: its name, its warning, its two columns and its switch

@MainActor struct BoardLoginItemsSheet: Equatable {
    static let title = AppState.Screen.loginItems.title

    /// A group lists ten items before `Show N more` (D108).
    static let rowLimit = 10

    /// The card's waiting part: the disk sheet's middle shade (`Board.diskShades`, `#A3A3A3`), between running's green and off's free fill.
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

    /// The head (D242, D364): how many items are on, of how many, how many run now, and one bar of three parts, running in the green its
    /// words' dot has, then waiting and off in the board's shades. Hovering a part names it.
    struct Summary: Equatable {
        let figure: String
        let counts: String
        /// `11 running now`; nil while nothing runs.
        let running: String?
        let parts: [Part]
        let spoken: String
    }

    struct Part: Equatable, Identifiable {
        enum Fill: Equatable { case running, waiting, off }
        let name: String
        let count: Int
        let fill: Fill
        var id: String { name }
    }

    /// `Open at login` or `In the background` (D244): one flat list each, owners in the page's order, no owner's sub-header.
    struct Group: Equatable, Identifiable {
        let section: LoginItemRow.Section
        let title: String
        /// How many it holds.
        let figure: String
        let rows: [Row]
        /// The startup files of removed apps: ticks in place of switches, and the move under them.
        var move: Move?
        var id: Int { move == nil ? section.rawValue : -1 }
    }

    /// The line under the startup files of removed apps.
    struct Move: Equatable {
        let words: String
        let title: String
        let enabled: Bool
        /// The button's tooltip: what it waits for, or what it takes.
        let help: String
    }

    /// One item (D244, D245, D364): its logo, its app's name, which piece of the app it is, then when it starts and `Running` in columns of
    /// their own. A warning (`App is gone`, `Not signed by Apple`) follows the name in orange; a quiet note (`No app owns it`) in gray.
    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        let part: String?
        let warning: String?
        let note: String?
        /// `At login`, or `Off`.
        let starts: String
        let running: Bool
        /// What it is called on this Mac and what it runs, whole: the name's tooltip.
        let whole: String
        let on: Bool
        let lock: LoginItemRow.Lock?
        /// Where the logo is read: the owner app or the item's own app.
        let iconPath: String?
        /// The owner is gone (a dashed app) or unknown (a question mark).
        let ownerState: FfiLoginItemOwnerState
        let named: Bool
        /// `At login · its app is gone`, for a startup file its removed app left; it has a tick and no switch.
        var leftBehind: String?

        /// Why the switch cannot change, for its tooltip; nil when it can.
        var lockedHelp: String? { lock.map(LoginItemsCopy.lockedHelp) }

        /// The row for VoiceOver, which has no tooltip: everything it shows, then what it is called on this Mac.
        var spoken: String {
            if let leftBehind { return [name, part, leftBehind, whole.replacingOccurrences(of: "\n", with: ", ")].compactMap { $0 }.joined(separator: ", ") }
            return [name, part, warning, note, starts, running ? LoginItemsCopy.runningWord : nil, whole.replacingOccurrences(of: "\n", with: ", ")]
                .compactMap { $0 }.joined(separator: ", ")
        }

        /// `alike`: another row of the group reads the same, so this one gives its whole name as its piece.
        static func of(_ row: LoginItemRow, alike: Bool = false) -> Row {
            var warning: String?
            var note: String?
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
            let whole = [row.name, row.detail].filter { !$0.isEmpty && $0 != row.title }
            return Row(id: row.id, name: row.title, part: alike ? row.name : row.part, warning: warning, note: note,
                       starts: LoginItemsCopy.starts(row.start, on: row.on), running: row.running,
                       whole: whole.isEmpty ? row.title : whole.joined(separator: "\n"), on: row.on, lock: row.lock, iconPath: row.iconPath,
                       ownerState: row.ownerState, named: row.ownerName != nil)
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
                                                                        groups: moves(items) + groups(page, without: Set(items.startupRows.map(\.id))))))
    }

    static func caption(_ items: LoginItemsState, now: Date) -> String {
        if items.isReading { return LoginItemsCopy.reading }
        guard let readAt = items.readAt else { return "" }
        return LoginItemsCopy.readAgo(readAt, now: now)
    }

    static func summary(_ page: LoginItemsPage) -> Summary {
        let parts = [Part(name: LoginItemsCopy.running, count: page.running, fill: .running),
                     Part(name: LoginItemsCopy.waiting, count: page.waiting, fill: .waiting),
                     Part(name: LoginItemsCopy.off, count: page.off, fill: .off)]
        let counts = LoginItemsCopy.onOf(page.total)
        let spoken = "\(page.on) \(counts). " + parts.map { "\($0.name) \($0.count)" }.joined(separator: ", ")
        return Summary(figure: "\(page.on)", counts: counts, running: page.running > 0 ? LoginItemsCopy.runningNow(page.running) : nil, parts: parts, spoken: spoken)
    }

    /// The two groups in the page's order: `Open at login` by name, `In the background` by owner (named owners first, gone and unknown
    /// last), each owner's items by name. A group with no item is not drawn.
    static func groups(_ page: LoginItemsPage, without moved: Set<String> = []) -> [Group] {
        var items: [LoginItemRow.Section: [LoginItemRow]] = [:]
        for case .item(let row, _) in page.lines where !moved.contains(row.id) { items[row.section, default: []].append(row) }
        return LoginItemRow.Section.allCases.compactMap { section in
            guard let list = items[section], !list.isEmpty else { return nil }
            let called = Dictionary(list.map { ([$0.title, $0.part ?? ""], 1) }, uniquingKeysWith: +)
            return Group(section: section, title: section == .openAtLogin ? LoginItemsCopy.openAtLogin : LoginItemsCopy.background,
                         figure: "\(list.count)",
                         rows: list.map { .of($0, alike: section == .background && called[[$0.title, $0.part ?? ""], default: 1] > 1) })
        }
    }

    /// The startup files of removed apps, first in the list: what to do with them is the one question the sheet asks.
    static func moves(_ items: LoginItemsState) -> [Group] {
        let list = items.startupRows
        guard !list.isEmpty else { return [] }
        let called = Dictionary(list.map { ([$0.title, $0.part ?? ""], 1) }, uniquingKeysWith: +)
        let rows = list.map { item in
            var row = Row.of(item, alike: called[[item.title, item.part ?? ""], default: 1] > 1)
            row.leftBehind = LoginItemsCopy.startupReason(item.start, on: item.on)
            return row
        }
        let ticked = items.startupTicks.count
        return [Group(section: .background, title: LoginItemsCopy.leftBehind, figure: "\(list.count)", rows: rows,
                      move: Move(words: LoginItemsCopy.startupSelected(ticked), title: LoginItemsCopy.startupMove(ticked), enabled: items.canMoveStartupFiles,
                                 help: items.startupHeld ?? (ticked == 0 ? LoginItemsCopy.startupNothing : LoginItemsCopy.startupHelp)))]
    }

    /// `Show 8 more`: the rows past the tenth, with no size (Login Items has none).
    static func more(_ hidden: Int) -> String { "Show \(hidden) more" }
}
