import Foundation
import TinyEngine

// What the Projects sheet cleaned (spec 2026-12-25-projects-worktree-safety): core writes every worktree down before it goes to the Trash,
// and this says it again, on the Clean History sheet and in every Empty Trash confirmation. Logic only; nothing here moves a file.
//
// Public API
//   TrashedWorktree              a moved worktree, when it moved and whether it is still in the Trash
//   CleanHistory.trashed(_:)     the moved worktrees Empty Trash would take
//   CleanHistory.sections(...)   the sheet's rows, by day
//   CleanHistory.naming(...)     an Empty Trash confirmation that names them

/// A worktree TinySift moved to the Trash.
struct TrashedWorktree: Equatable {
    enum Place: Equatable {
        case inTrash, gone
        /// macOS did not say where it went, or does not let TinySift look.
        case unknown
    }

    let worktree: FfiMovedWorktree
    let movedAt: Date
    let place: Place
}

enum CleanHistory {
    static let title = "Clean History"
    static let caption = "Last 20 cleans from Projects"
    static let emptyTitle = "Nothing cleaned yet"
    static let emptyText = "What Projects cleans or moves to the Trash is listed here."
    static let unreadable = "Clean History could not be read."
    static let unreadableText = "Worktrees can’t be moved until it can be read. To start a new one, take clean-history.json out of "
        + "~/Library/Application Support/Tiny."
    /// Core keeps older runs while a worktree of theirs may be in the Trash; the sheet lists the last ones.
    static let shownRuns = 20
    static let trashUnchecked = "\(unreadable) The Trash may hold worktrees you moved from Projects."
    static let showInTrash = "Show in Trash"
    static let everythingElse = "Everything else in the Trash"
    static let ignoredWarning = "Ignored files are in no commit. After the Trash is emptied, nothing brings them back."
    /// Names of ignored files written out on one line; the rest are counted.
    static let namedFiles = 4
    private static let shortCommit = 7

    /// Whether something is at `path`; nil when macOS does not let TinySift look (the Trash without Full Disk Access).
    static func exists(_ path: String) -> Bool? {
        var info = stat()
        if lstat(path, &info) == 0 { return true }
        return errno == ENOENT || errno == ENOTDIR ? false : nil
    }

    static func place(_ worktree: FfiMovedWorktree, exists: (String) -> Bool?) -> TrashedWorktree.Place {
        guard let path = worktree.trashPath else { return .unknown }
        switch exists(path) {
        case true?: return .inTrash
        case false?: return .gone
        case nil: return .unknown
        }
    }

    /// Every moved worktree that is in the Trash, or may be: one TinySift cannot look for is named too, never left out in silence.
    static func trashed(_ runs: [FfiCleanRun], exists: (String) -> Bool? = CleanHistory.exists) -> [TrashedWorktree] {
        runs.flatMap { run -> [TrashedWorktree] in
            guard case .worktrees(let worktrees) = run.what else { return [] }
            return worktrees.map { TrashedWorktree(worktree: $0, movedAt: date(run), place: place($0, exists: exists)) }
        }
        .filter { $0.place != .gone }
    }

    private static func date(_ run: FfiCleanRun) -> Date { Date(timeIntervalSince1970: TimeInterval(run.at)) }

    // MARK: Words

    /// `.env, .env.local and 3 more`; nil when git ignores nothing that matters.
    static func names(_ ignored: FfiIgnored) -> String? {
        guard !ignored.names.isEmpty else { return nil }
        let left = ignored.names.count - min(ignored.names.count, namedFiles) + Int(ignored.more)
        return ignored.names.prefix(namedFiles).joined(separator: ", ") + (left > 0 ? " and \(left) more" : "")
    }

    /// `Holds files git ignores: .env`, or that git could not say; nil when there are none.
    static func ignoredLine(_ ignored: FfiIgnored) -> String? {
        if let names = names(ignored) {
            return "Holds files git ignores: \(names)" + (ignored.unread == nil ? "" : ". TinySift could not check all of it")
        }
        return ignored.unread == nil ? nil : "TinySift could not check it for files git ignores"
    }

    /// `branch fix/tray-icon`, or `commit 91c04de` with no branch.
    static func branch(_ branch: String?, head: String) -> String { branch.map { "branch \($0)" } ?? "commit \(head.prefix(shortCommit))" }

    static func place(_ place: TrashedWorktree.Place) -> String {
        switch place {
        case .inTrash: "In the Trash"
        case .gone: "No longer in the Trash"
        case .unknown: "Moved to the Trash"
        }
    }

    private static func total(_ worktrees: [FfiMovedWorktree]) -> UInt64? {
        worktrees.reduce(UInt64(0) as UInt64?) { sum, worktree in
            guard let sum, let bytes = worktree.bytes else { return nil }
            return sum.saturatingAdd(bytes)
        }
    }

    // MARK: The sheet

    struct Item: Equatable, Identifiable {
        let id: String
        let path: String
        /// `branch fix/tray-icon · commit 91c04de`.
        let detail: String
        let warning: String?
        let state: String
        let size: String
        /// Where Show in Trash points; nil when it is not there.
        let trashPath: String?
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let title: String
        let detail: String
        let time: String
        let size: String
        /// Empty for build output: it opens on nothing.
        let items: [Item]
    }

    struct Section: Equatable, Identifiable {
        let title: String
        let rows: [Row]
        var id: String { title }
    }

    /// The runs by day, newest first, as core lists them.
    static func sections(_ runs: [FfiCleanRun], now: Date, home: String = NSHomeDirectory(), calendar: Calendar = .current,
                         exists: (String) -> Bool? = CleanHistory.exists) -> [Section] {
        var sections: [Section] = []
        for (index, run) in runs.prefix(shownRuns).enumerated() {
            let title = day(date(run), now: now, calendar: calendar)
            let line = row(run, id: "\(run.at)-\(index)", home: home, exists: exists)
            if let last = sections.last, last.title == title {
                sections[sections.count - 1] = Section(title: title, rows: last.rows + [line])
            } else {
                sections.append(Section(title: title, rows: [line]))
            }
        }
        return sections
    }

    private static func row(_ run: FfiCleanRun, id: String, home: String, exists: (String) -> Bool?) -> Row {
        let time = date(run).formatted(date: .omitted, time: .shortened)
        switch run.what {
        case .buildOutput(let folders, let projects, let bytes):
            return Row(id: id, title: "Build output cleaned", detail: "\(count(Int(folders), "folder")) in \(count(Int(projects), "project"))",
                       time: time, size: CleanFigure.sizeText(bytes), items: [])
        case .worktrees(let worktrees):
            let items = worktrees.map { worktree in
                let standing = place(worktree, exists: exists)
                let commit = "commit \(worktree.head.prefix(shortCommit))"
                return Item(id: "\(id):\(worktree.path)", path: ProjectsModel.abbreviate(worktree.path, home: home),
                            detail: worktree.branch.map { "branch \($0) · \(commit)" } ?? commit, warning: ignoredLine(worktree.ignored),
                            state: place(standing), size: worktree.bytes.map(CleanFigure.sizeText) ?? "–",
                            trashPath: standing == .inTrash ? worktree.trashPath : nil)
            }
            return Row(id: id, title: "\(count(worktrees.count, "worktree")) moved to the Trash",
                       detail: worktrees.map { URL(fileURLWithPath: $0.path).lastPathComponent }.joined(separator: ", "),
                       time: time, size: total(worktrees).map(CleanFigure.sizeText) ?? "–", items: items)
        }
    }

    static func day(_ moment: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(moment, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(moment, inSameDayAs: yesterday) { return "Yesterday" }
        return moment.formatted(date: .abbreviated, time: .omitted)
    }

    private static func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }

    // MARK: Empty Trash

    /// `copy`, an Empty Trash confirmation, with the worktrees that would go for good, then what else the Trash holds (`trashBytes` in
    /// all). As it was when there are none; nil `trashed`, a history that could not be read, is said rather than passed over.
    static func naming(_ trashed: [TrashedWorktree]?, in copy: ConfirmationCopy, trashBytes: UInt64, now: Date,
                       home: String = NSHomeDirectory()) -> ConfirmationCopy {
        guard let trashed else {
            var warned = copy
            warned.warning = [copy.warning, trashUnchecked].compactMap { $0 }.joined(separator: " ")
            return warned
        }
        guard let newest = trashed.map(\.movedAt).max() else { return copy }
        let bytes = total(trashed.map(\.worktree))
        let oneRun = trashed.allSatisfy { $0.movedAt == newest }
        let when = oneRun ? "you moved \(CleanLastScan.age(of: newest, at: now))" : "you moved with TinySift"
        var rows = [ConfirmationCopy.Row(id: "worktrees", title: "\(count(trashed.count, "worktree")) \(when)",
                                         trailing: bytes.map(CleanFigure.sizeText), warns: true)]
        rows += trashed.enumerated().map { index, item in
            let caption = item.place == .unknown ? "May be in the Trash" : branch(item.worktree.branch, head: item.worktree.head)
            return ConfirmationCopy.Row(id: "\(index):\(item.worktree.path)", title: ProjectsModel.abbreviate(item.worktree.path, home: home),
                                        caption: caption, warning: ignoredLine(item.worktree.ignored),
                                        reveal: item.place == .inTrash ? item.worktree.trashPath : nil)
        }
        // Empty Trash's own boxes already count everything there, with the largest by name.
        if copy.sections.isEmpty {
            if trashed.contains(where: { $0.place != .inTrash }) {
                // One that may be gone already: no figure is right for the rest.
                rows.append(ConfirmationCopy.Row(id: "rest", title: everythingElse))
            } else if let bytes, trashBytes > bytes {
                rows.append(ConfirmationCopy.Row(id: "rest", title: everythingElse, trailing: CleanFigure.sizeText(trashBytes - bytes)))
            }
        }
        var named = copy
        named.rows = rows
        // Empty Trash's own list of the largest names (`EmptyTrashConfirmation`): a worktree with a row is not said twice.
        let rowed = Set(rows.compactMap(\.reveal))
        for index in named.sections.indices {
            // The one box over the whole Trash becomes what else is there, so the two never read as a sum. Two boxes keep their totals: the
            // dialog's title says the older one's.
            if named.sections.count == 1, named.sections[index].title == EmptyTrashConfirmation.allTitle {
                named.sections[index] = named.sections[index].without(rowed, title: EmptyTrashConfirmation.restTitle)
            }
            named.sections[index].items.removeAll { rowed.contains($0.path) }
            named.sections[index].limit = EmptyTrashConfirmation.listedUnderRows
        }
        named.sections.removeAll { $0.count == 0 }
        return named
    }
}
