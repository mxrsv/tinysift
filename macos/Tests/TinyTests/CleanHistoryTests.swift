import Foundation
import TinyEngine

/// Clean History and the Empty Trash confirmation that names the worktrees in the Trash (spec 2026-12-25-projects-worktree-safety): the
/// file system is a closure, except one check on a temporary folder, and nothing is moved or emptied.
@MainActor enum CleanHistoryTests {
    private typealias T = CleanTests
    private static let mb: UInt64 = 1_000_000
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func run() async throws {
        try theSheetListsRunsByDay()
        try whatLeftTheTrashIsNotNamed()
        try theFileSystemSaysWhatItCannotSee()
        try emptyTrashNamesTheWorktreesInIt()
        try await emptyTrashReadsTheHistoryFirst()
        print("PASS: 5 Clean History checks (runs by day with each worktree's branch, commit and place, gone worktrees left out and unseen ones "
              + "kept, a missing path told from an unreadable one, Empty Trash naming the worktrees and the rest, its dialog waiting for the "
              + "history and not opening on a preview that went)")
    }

    private static func worktree(_ name: String, branch: String? = "fix/x", bytes: UInt64? = 400, trash: String? = "/T/", ignored: [String] = []) -> FfiMovedWorktree {
        FfiMovedWorktree(path: "/Users/alice/wt/\(name)", repo: "winch", branch: branch, head: "91c04de1aa0b1c2d3e4f", bytes: bytes.map { $0 * mb },
                         ignored: FfiIgnored(names: ignored, more: 0, unread: nil), trashPath: trash.map { $0 + name })
    }

    private static func run(_ worktrees: [FfiMovedWorktree], ago seconds: Int64) -> FfiCleanRun {
        FfiCleanRun(at: Int64(now.timeIntervalSince1970) - seconds, what: .worktrees(worktrees: worktrees))
    }

    private static func theSheetListsRunsByDay() throws {
        let runs = [
            run([worktree("a", ignored: [".env"]), worktree("b", branch: nil)], ago: 60),
            FfiCleanRun(at: Int64(now.timeIntervalSince1970) - 120, what: .buildOutput(folders: 17, projects: 6, bytes: 2_500 * mb)),
            run([worktree("c", bytes: nil)], ago: 86_400),
            run([worktree("d")], ago: 5 * 86_400),
        ]
        let sections = CleanHistory.sections(runs, now: now, home: "/Users/alice", calendar: calendar) { $0 == "/T/a" }
        try check(sections.count == 3 && sections[0].title == "Today" && sections[1].title == "Yesterday", "by day: \(sections.map(\.title))")
        let moved = sections[0].rows[0], built = sections[0].rows[1]
        try check(moved.title == "2 worktrees moved to the Trash" && moved.detail == "a, b" && moved.size == CleanFigure.sizeText(800 * mb), "a move: \(moved)")
        try check(built.title == "Build output cleaned" && built.detail == "17 folders in 6 projects" && built.items.isEmpty, "a Clean: \(built)")
        try check(moved.items[0].path == "~/wt/a" && moved.items[0].detail == "branch fix/x · commit 91c04de" && moved.items[0].state == "In the Trash"
                  && moved.items[0].trashPath == "/T/a" && moved.items[0].warning == "Holds files git ignores: .env", "a worktree's line: \(moved.items[0])")
        try check(moved.items[1].detail == "commit 91c04de" && moved.items[1].state == "No longer in the Trash" && moved.items[1].trashPath == nil,
                  "no branch, and gone: \(moved.items[1])")
        try check(sections[1].rows[0].size == "–", "a total with an unknown size is not guessed: \(sections[1].rows[0].size)")
        let many = (0..<30).map { run([worktree("m\($0)")], ago: $0) }
        try check(CleanHistory.sections(many, now: now, calendar: calendar) { _ in true }.flatMap(\.rows).count == 20, "the last twenty show")
        try check(Set(sections.flatMap { $0.rows.map(\.id) }).count == 4, "each run has its own id")
    }

    private static func whatLeftTheTrashIsNotNamed() throws {
        let runs = [run([worktree("here"), worktree("gone"), worktree("locked"), worktree("lost", trash: nil)], ago: 60),
                    FfiCleanRun(at: 0, what: .buildOutput(folders: 1, projects: 1, bytes: 1))]
        let found = CleanHistory.trashed(runs) { path in path == "/T/here" ? true : path == "/T/gone" ? false : nil }
        try check(found.map(\.worktree.path) == ["here", "locked", "lost"].map { "/Users/alice/wt/\($0)" }, "gone is left out, unseen is kept: \(found.map(\.worktree.path))")
        try check(found.map(\.place) == [.inTrash, .unknown, .unknown], "and marked unknown: \(found.map(\.place))")
    }

    private static func theFileSystemSaysWhatItCannotSee() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-history-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try check(CleanHistory.exists(folder.path) == true, "a folder that is there")
        try check(CleanHistory.exists(folder.path + "/none") == false, "a path that is not")
        try check(CleanHistory.exists(folder.path + "/" + String(repeating: "x", count: 2_000)) == nil, "one the system will not look up is not called gone")
    }

    private static let base = ConfirmationCopy(title: "Empty the Trash?", message: "16.2 GB can’t be put back.", confirmLabel: "Empty Trash", isDestructive: true)

    private static func emptyTrashNamesTheWorktreesInIt() throws {
        func item(_ worktree: FfiMovedWorktree, ago seconds: TimeInterval, _ place: TrashedWorktree.Place = .inTrash) -> TrashedWorktree {
            TrashedWorktree(worktree: worktree, movedAt: now.addingTimeInterval(-seconds), place: place)
        }
        try check(CleanHistory.naming([], in: base, trashBytes: 900 * mb, now: now) == base, "no worktree, the dialog as it was")
        let copy = CleanHistory.naming([item(worktree("a", ignored: [".env"]), ago: 60), item(worktree("b"), ago: 60, .unknown)], in: base,
                                       trashBytes: 1_000 * mb, now: now, home: "/Users/alice")
        try check(copy.title == base.title && copy.message == base.message && copy.confirmLabel == base.confirmLabel, "its own words stay")
        try check(copy.rows.count == 4 && copy.rows[0].warns && copy.rows[0].title == "2 worktrees you moved 1 minute ago"
                  && copy.rows[0].trailing == CleanFigure.sizeText(800 * mb), "the worktrees first, in orange: \(copy.rows[0])")
        try check(copy.rows[1].title == "~/wt/a" && copy.rows[1].warning == "Holds files git ignores: .env" && copy.rows[1].reveal == "/T/a", "each folder: \(copy.rows[1])")
        try check(copy.rows[2].caption == "May be in the Trash" && copy.rows[2].reveal == nil, "one TinySift cannot see is not promised: \(copy.rows[2])")
        try check(copy.rows[3].title == CleanHistory.everythingElse && copy.rows[3].trailing == nil,
                  "the rest has no figure while one worktree may be gone: \(copy.rows[3])")
        let sure = CleanHistory.naming([item(worktree("a"), ago: 60)], in: base, trashBytes: 1_000 * mb, now: now)
        try check(sure.rows.last?.title == CleanHistory.everythingElse && sure.rows.last?.trailing == CleanFigure.sizeText(600 * mb), "and has one otherwise: \(sure.rows)")
        let mixed = CleanHistory.naming([item(worktree("a"), ago: 60), item(worktree("b", bytes: nil), ago: 9_000)], in: base, trashBytes: 1_000 * mb, now: now)
        try check(mixed.rows.count == 3 && mixed.rows[0].title == "2 worktrees you moved with TinySift" && mixed.rows[0].trailing == nil,
                  "two moves name no one time, and an unknown size no figure: \(mixed.rows[0])")
        var listing = base
        listing.sections = [ConfirmationCopy.Section(title: "In the Trash", amount: "5", count: 5, bytes: 50,
                                                     items: ["a", "b", "c", "d"].map { .init(path: "/T/\($0)", bytes: 10) })]
        let boxed = CleanHistory.naming([item(worktree("a"), ago: 60)], in: listing, trashBytes: 1_000 * mb, now: now)
        let box = boxed.sections[0]
        try check(!boxed.rows.contains { $0.title == CleanHistory.everythingElse }, "the box names the rest, so no row says it without a name: \(boxed.rows)")
        try check(box.title == EmptyTrashConfirmation.restTitle && box.amount == CleanFigure.sizeText(40), "the box is what else is there: \(box)")
        var only = base
        only.sections = [ConfirmationCopy.Section(title: "In the Trash", amount: "5", count: 1, bytes: 10, items: [.init(path: "/T/a", bytes: 10)])]
        try check(CleanHistory.naming([item(worktree("a"), ago: 60)], in: only, trashBytes: 10, now: now).sections.isEmpty, "nothing else, no box")
        try check(box.shown.map(\.name) == ["b", "c"] && box.rest?.text == "and 2 more" && box.rest?.bytes == 20,
                  "a worktree with a row is not named again, and the box keeps adding up: \(box)")
        let unread = CleanHistory.naming(nil, in: base, trashBytes: 1, now: now)
        try check(unread.rows.isEmpty && unread.warning == CleanHistory.trashUnchecked, "a history that cannot be read is said: \(unread.warning ?? "nil")")
    }

    /// Every Empty Trash runs through `CleanCardsOperations`: with worktrees known, its dialog waits for them.
    private static func emptyTrashReadsTheHistoryFirst() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [T.candidate("t", risk: .destructive, size: 1_000 * mb, evidence: [.trashEntry(name: "a.mov", bytes: 1_000, addedAt: 1)])],
                                               comesBack: .notRecoverable)])
        await clean.scan()?.value
        let found = [TrashedWorktree(worktree: worktree("a"), movedAt: now, place: .inTrash)]
        var shown: [ConfirmationCopy] = []
        func press() async throws {
            LargeFilesTrash.empty(clean: clean, navigation: CleanCardsNavigation(),
                                  confirm: { _, copy, _, decide in shown.append(copy); decide(false) }, finished: {})
            for _ in 0..<60 where clean.previewLoading || clean.pendingConfirmation != nil || shown.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        }
        clean.trashedWorktrees = { found }
        try await press()
        try check(shown.count == 1 && shown[0].rows.contains { $0.reveal == "/T/a" }, "the dialog names the worktree: \(shown.map(\.rows))")
        shown = []
        clean.trashedWorktrees = {
            // The person unticked something while the history was read: its preview is gone.
            clean.closeReview()
            return found
        }
        try await press()
        try check(shown.isEmpty && clean.pendingConfirmation == nil, "no dialog opens on a preview that went: \(shown.count)")
        let executed = await engine.executed
        try check(executed.isEmpty, "and nothing was emptied")
    }
}
