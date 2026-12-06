import Foundation
import TinyEngine

/// The Projects page's one confirmation (spec 2026-12-04-projects-page, D14): one sentence per kind ticked, the worktrees' folders only,
/// the Trash note, and a title that is the sum of both parts.
@MainActor enum ProjectsCleanCopyTests {
    private static let mb: UInt64 = 1_000_000
    private static let home = "/Users/alice"

    static func run() throws {
        try buildOutputOnlyHasNoList()
        try worktreesOnlyHasNoBuildOutputSentence()
        try bothKindsAddUpToTheTitle()
        try aPermanentPreviewIsNeverCalledTheTrash()
        print("PASS: 4 Projects Clean copy checks (build output only, worktrees only, both kinds adding up to the title, a permanent preview)")
    }

    private static func amount(_ bytes: UInt64) -> String { ProjectsCleanCopy.amount(bytes) }

    private static func buildOutputOnlyHasNoList() throws {
        let copy = ProjectsCleanCopy.confirmation(.init(outputBytes: 1200 * mb, outputProjects: 3), home: home)
        try check(copy.title == "Move \(amount(1200 * mb)) to Trash?", "the title names the ticked size: \(copy.title)")
        try check(copy.message == "\(amount(1200 * mb)) of build output from 3 projects. Apps and tools make these again.",
                  "one sentence for build output: \(copy.message)")
        try check(copy.paths.isEmpty && copy.pathsMore == nil, "no list without worktrees: \(copy.paths)")
        try check(copy.note == "Space frees when you empty the Trash." && copy.confirmLabel == "Move to Trash" && !copy.isDestructive
                  && copy.cancelLabel == "Cancel", "the note, Cancel and a Move to Trash that is not red: \(copy)")
        let one = ProjectsCleanCopy.confirmation(.init(outputBytes: 5 * mb, outputProjects: 1), home: home)
        try check(one.message.contains("from 1 project."), "one project reads singular: \(one.message)")
    }

    private static func worktreesOnlyHasNoBuildOutputSentence() throws {
        let copy = ProjectsCleanCopy.confirmation(.init(worktreePaths: ["/Users/alice/conductor/workspaces/deck/oslo"], worktreeBytes: 310 * mb),
                                                  home: home)
        try check(copy.title == "Move \(amount(310 * mb)) to Trash?", "the title is the worktree's size: \(copy.title)")
        try check(copy.message == "1 worktree, \(amount(310 * mb)). Git forgets it, so Put Back restores the files only.",
                  "one sentence for the worktree, singular: \(copy.message)")
        try check(!copy.message.contains("build output"), "no build-output sentence")
        try check(copy.paths == ["~/conductor/workspaces/deck/oslo"] && copy.pathsMore == nil, "the worktree's folder is listed: \(copy.paths)")
    }

    private static func bothKindsAddUpToTheTitle() throws {
        let paths = (1...6).map { "/Users/alice/wt/w\($0)" }
        let ticked = ProjectsCleanCopy.Ticked(outputBytes: 900 * mb, outputProjects: 2, worktreePaths: paths, worktreeBytes: 600 * mb)
        let copy = ProjectsCleanCopy.confirmation(ticked, home: home)
        try check(ticked.total == ticked.outputBytes + ticked.worktreeBytes, "the parts add up to the total")
        try check(copy.title == "Move \(amount(1500 * mb)) to Trash?", "the title is both parts: \(copy.title)")
        try check(copy.message == "\(amount(900 * mb)) of build output from 2 projects. Apps and tools make these again. "
                  + "6 worktrees, \(amount(600 * mb)). Git forgets them, so Put Back restores the files only.",
                  "build output first, then the worktrees: \(copy.message)")
        try check(copy.paths == ["~/wt/w1", "~/wt/w2", "~/wt/w3", "~/wt/w4"] && copy.pathsMore == "and 2 more",
                  "four worktree folders, then the rest counted: \(copy.paths) \(copy.pathsMore ?? "nil")")
    }

    private static func aPermanentPreviewIsNeverCalledTheTrash() throws {
        let said = "1 item · 900 MB from project build output. 900 MB can’t be put back."
        let copy = ProjectsCleanCopy.confirmation(.init(outputBytes: 900 * mb, outputProjects: 1, worktreePaths: ["/w"], worktreeBytes: 100 * mb),
                                                  permanent: said, home: home)
        try check(copy.title == "Clean \(amount(1000 * mb))?" && copy.isDestructive && copy.confirmLabel == "Clean",
                  "a preview that removes for good makes the dialog Clean and red: \(copy.title)")
        try check(copy.message.hasPrefix(said) && copy.message.contains("1 worktree"), "its own words stand for the build output: \(copy.message)")
    }
}
