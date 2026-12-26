import Foundation
import TinyEngine

/// The Projects page's two confirmations (spec 2026-12-04-projects-page, D14; 2026-12-25-projects-worktree-safety): a Clean's says what
/// build output goes, in Clean's FG1 words when it goes for good; a move's names every worktree and what git ignores in it.
@MainActor enum ProjectsCleanCopyTests {
    private static let mb: UInt64 = 1_000_000
    private static let home = "/Users/alice"

    static func run() throws {
        try aCleanNamesItsBuildOutput()
        try anEditedFolderIsNotSaidToComeBack()
        try theMarksFollowThePreview()
        try buildOutputRemovedForGoodIsRed()
        try aMoveNamesEveryWorktree()
        try whatGitIgnoresIsSaid()
        print("PASS: 6 Projects copy checks (a Clean's build output, an edited folder, the preview's marks, build output removed for good, a move naming every "
              + "worktree with its branch or commit, ignored files and a folder git could not check)")
    }

    private static func amount(_ bytes: UInt64, _ marks: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        ProjectsCleanCopy.amount(bytes, marks)
    }

    private static func aCleanNamesItsBuildOutput() throws {
        let copy = ProjectsCleanCopy.confirmation(.init(projects: 3, bytes: 1200 * mb))
        try check(copy.title == "Move \(amount(1200 * mb)) to Trash?", "the title names the size: \(copy.title)")
        try check(copy.message == "\(amount(1200 * mb)) of build output from 3 projects. Apps and tools make these again.",
                  "one sentence: \(copy.message)")
        try check(copy.paths.isEmpty && copy.rows.isEmpty && copy.warning == nil, "no list: \(copy.rows)")
        try check(copy.note == "Space frees when you empty the Trash." && copy.confirmLabel == "Move to Trash" && !copy.isDestructive
                  && copy.cancelLabel == "Cancel", "the note, Cancel and a Move to Trash that is not red: \(copy)")
        let one = ProjectsCleanCopy.confirmation(.init(projects: 1, bytes: 5 * mb))
        try check(one.message.contains("from 1 project."), "one project reads singular: \(one.message)")
    }

    /// An edited node_modules does not come back as it was: the dialog does not say it does.
    private static func anEditedFolderIsNotSaidToComeBack() throws {
        var changed = ProjectsCleanCopy.Output(projects: 1, bytes: 900 * mb)
        changed.comesBack = false
        let copy = ProjectsCleanCopy.confirmation(changed)
        try check(!copy.message.contains(ProjectsCleanCopy.rebuilds), "no promise: \(copy.message)")
    }

    /// S3: the preview's marks reach the sentence and the title.
    private static func theMarksFollowThePreview() throws {
        let marks = CleanSizeUncertainty(upperBound: true)
        let copy = ProjectsCleanCopy.confirmation(.init(projects: 1, bytes: 900 * mb, uncertainty: marks))
        try check(amount(900 * mb, marks) != amount(900 * mb), "an upper bound is marked")
        try check(copy.title == "Move \(amount(900 * mb, marks)) to Trash?", "the title carries the mark: \(copy.title)")
        try check(copy.message.hasPrefix("\(amount(900 * mb, marks)) of build output"), "and the sentence: \(copy.message)")
    }

    private static func buildOutputRemovedForGoodIsRed() throws {
        var output = ProjectsCleanCopy.Output(projects: 2, bytes: 900 * mb)
        output.removesForGood = true
        output.toFree = 900 * mb
        output.toTrash = 0
        let copy = ProjectsCleanCopy.confirmation(output)
        try check(copy.title == "Clean \(amount(900 * mb))?" && copy.isDestructive && copy.confirmLabel == "Clean", "red: \(copy.title)")
        try check(copy.message == "\(amount(900 * mb)) of build output from 2 projects can’t be put back. Apps and tools make these again.",
                  "it can't come back: \(copy.message)")
        try check(copy.note == nil, "nothing waits in the Trash: \(copy.note ?? "nil")")
    }

    private static func row(_ path: String, branch: String?, bytes: UInt64) -> AgentWorktreeRow {
        AgentWorktreesCopy.row(FfiWorktree(path: path, branch: branch, head: "91c04de1aa0b1c2d3e4f", status: .merged, tool: nil, bytes: bytes),
                               home: home)
    }

    private static let clean = FfiIgnored(names: [], more: 0, unread: nil)

    private static func aMoveNamesEveryWorktree() throws {
        let rows = (1...15).map { row("/Users/alice/wt/w\($0)", branch: "fix/\($0)", bytes: UInt64($0) * mb) } + [row("/wt/loose", branch: nil, bytes: mb)]
        let copy = ProjectsCleanCopy.moveConfirmation(rows, ignored: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, clean) }), home: home)
        try check(copy.title == "Move 16 worktrees to the Trash?" && copy.confirmLabel == "Move to Trash" && !copy.isDestructive, "the title counts them: \(copy.title)")
        try check(copy.message.hasPrefix("These are whole folders with code, not build output. Their commits stay in git."), "what they are: \(copy.message)")
        try check(copy.rows.count == 16 && copy.pathsMore == nil, "every folder is named, none only counted: \(copy.rows.count)")
        try check(copy.rows[0].title == "~/wt/w1" && copy.rows[0].caption == "branch fix/1" && copy.rows[0].trailing == amount(mb), "path, branch, size: \(copy.rows[0])")
        try check(copy.rows[15].caption == "commit 91c04de", "a worktree on no branch names its commit: \(copy.rows[15].caption ?? "nil")")
        try check(copy.warning == nil && copy.rows.allSatisfy { $0.warning == nil }, "nothing ignored, nothing warned")
        let one = ProjectsCleanCopy.moveConfirmation([rows[0]], ignored: [:], home: home)
        try check(one.title == "Move 1 worktree to the Trash?", "one reads singular: \(one.title)")
    }

    private static func whatGitIgnoresIsSaid() throws {
        let rows = ["/a", "/b", "/c", "/d", "/e"].map { row($0, branch: "x", bytes: mb) }
        let ignored = [
            "/a": FfiIgnored(names: [".env", ".env.local"], more: 0, unread: nil),
            "/b": FfiIgnored(names: [".env", "a", "b", "c", "d"], more: 7, unread: nil),
            "/e": FfiIgnored(names: [".env"], more: 0, unread: "a submodule did not answer"),
            "/c": FfiIgnored(names: [], more: 0, unread: "git timed out"),
        ]
        let copy = ProjectsCleanCopy.moveConfirmation(rows, ignored: ignored, home: home)
        try check(copy.rows[0].warning == "Holds files git ignores: .env, .env.local", "named: \(copy.rows[0].warning ?? "nil")")
        try check(copy.rows[1].warning == "Holds files git ignores: .env, a, b, c and 8 more", "a long list is counted: \(copy.rows[1].warning ?? "nil")")
        let unchecked = "TinySift could not check it for files git ignores"
        try check(copy.rows[2].warning == unchecked && copy.rows[3].warning == unchecked, "git's silence is never read as none: \(copy.rows[2].warning ?? "nil")")
        try check(copy.rows[4].warning == "Holds files git ignores: .env. TinySift could not check all of it", "nor a part for the whole: \(copy.rows[4].warning ?? "nil")")
        try check(copy.warning == CleanHistory.ignoredWarning, "and nothing brings them back: \(copy.warning ?? "nil")")
    }
}
