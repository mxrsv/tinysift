import Foundation
import TinyEngine

/// The Projects page's one confirmation (spec 2026-12-04-projects-page, D14): one sentence per kind ticked, the worktrees' folders only,
/// the Trash note, and a title that is the sum of both parts; with build output removed for good, Clean's FG1 words.
@MainActor enum ProjectsCleanCopyTests {
    private static let mb: UInt64 = 1_000_000
    private static let home = "/Users/alice"

    static func run() throws {
        try buildOutputOnlyHasNoList()
        try worktreesOnlyHasNoBuildOutputSentence()
        try bothKindsAddUpToTheTitle()
        try theMarksFollowThePreview()
        try buildOutputRemovedForGoodNamesOnlyThatInTheTitle()
        print("PASS: 5 Projects Clean copy checks (build output only, worktrees only, both kinds adding up to the title, the preview's marks, "
              + "build output removed for good)")
    }

    private static func amount(_ bytes: UInt64, _ marks: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        ProjectsCleanCopy.amount(bytes, marks)
    }

    private static func buildOutputOnlyHasNoList() throws {
        let copy = ProjectsCleanCopy.confirmation(output: .init(projects: 3, bytes: 1200 * mb), worktrees: nil, home: home)
        try check(copy.title == "Move \(amount(1200 * mb)) to Trash?", "the title names the size: \(copy.title)")
        try check(copy.message == "\(amount(1200 * mb)) of build output from 3 projects. Apps and tools make these again.",
                  "one sentence for build output: \(copy.message)")
        try check(copy.paths.isEmpty && copy.pathsMore == nil, "no list without worktrees: \(copy.paths)")
        try check(copy.note == "Space frees when you empty the Trash." && copy.confirmLabel == "Move to Trash" && !copy.isDestructive
                  && copy.cancelLabel == "Cancel", "the note, Cancel and a Move to Trash that is not red: \(copy)")
        let one = ProjectsCleanCopy.confirmation(output: .init(projects: 1, bytes: 5 * mb), worktrees: nil, home: home)
        try check(one.message.contains("from 1 project."), "one project reads singular: \(one.message)")
    }

    private static func worktreesOnlyHasNoBuildOutputSentence() throws {
        let copy = ProjectsCleanCopy.confirmation(output: nil, worktrees: .init(paths: ["/Users/alice/conductor/workspaces/deck/oslo"],
                                                                                bytes: 310 * mb), home: home)
        try check(copy.title == "Move \(amount(310 * mb)) to Trash?", "the title is the worktree's size: \(copy.title)")
        try check(copy.message == "1 worktree, \(amount(310 * mb)). Git forgets it.",
                  "one sentence for the worktree, singular: \(copy.message)")
        try check(!copy.message.contains("build output"), "no build-output sentence")
        try check(copy.paths == ["~/conductor/workspaces/deck/oslo"] && copy.pathsMore == nil, "the worktree's folder is listed: \(copy.paths)")
        try check(copy.note == ProjectsCleanCopy.note && !copy.isDestructive, "the Trash note, not red")
    }

    private static func bothKindsAddUpToTheTitle() throws {
        let paths = (1...6).map { "/Users/alice/wt/w\($0)" }
        let copy = ProjectsCleanCopy.confirmation(output: .init(projects: 2, bytes: 900 * mb), worktrees: .init(paths: paths, bytes: 600 * mb),
                                                  home: home)
        try check(copy.title == "Move \(amount(1500 * mb)) to Trash?", "the title is both parts: \(copy.title)")
        try check(copy.message == "\(amount(900 * mb)) of build output from 2 projects. Apps and tools make these again. "
                  + "6 worktrees, \(amount(600 * mb)). Git forgets them.",
                  "build output first, then the worktrees: \(copy.message)")
        var changed = ProjectsCleanCopy.Output(projects: 1, bytes: 900 * mb)
        changed.comesBack = false
        try check(!ProjectsCleanCopy.confirmation(output: changed, worktrees: nil, home: home).message.contains(ProjectsCleanCopy.rebuilds),
                  "an edited node_modules does not come back as it was")
        try check(copy.paths == ["~/wt/w1", "~/wt/w2", "~/wt/w3", "~/wt/w4"] && copy.pathsMore == "and 2 more",
                  "four worktree folders, then the rest counted: \(copy.paths) \(copy.pathsMore ?? "nil")")
    }

    /// S3: the preview's marks reach the build-output sentence and the title.
    private static func theMarksFollowThePreview() throws {
        let marks = CleanSizeUncertainty(upperBound: true)
        let copy = ProjectsCleanCopy.confirmation(output: .init(projects: 1, bytes: 900 * mb, uncertainty: marks),
                                                  worktrees: .init(paths: ["/w"], bytes: 100 * mb), home: home)
        try check(amount(900 * mb, marks) != amount(900 * mb), "an upper bound is marked")
        try check(copy.title == "Move \(amount(1000 * mb, marks)) to Trash?", "the title carries the mark: \(copy.title)")
        try check(copy.message.hasPrefix("\(amount(900 * mb, marks)) of build output"), "and the sentence: \(copy.message)")
    }

    /// S6: removed for good, the title names only that (FG1), the worktrees keep their own Trash sentence, the note covers them only.
    private static func buildOutputRemovedForGoodNamesOnlyThatInTheTitle() throws {
        var output = ProjectsCleanCopy.Output(projects: 2, bytes: 900 * mb)
        output.removesForGood = true
        output.toFree = 900 * mb
        output.toTrash = 0
        let both = ProjectsCleanCopy.confirmation(output: output, worktrees: .init(paths: ["/w1", "/w2"], bytes: 100 * mb), home: home)
        try check(both.title == "Clean \(amount(900 * mb))?" && both.isDestructive && both.confirmLabel == "Clean",
                  "the title names only what is removed for good, red: \(both.title)")
        try check(both.message == "\(amount(900 * mb)) of build output from 2 projects can’t be put back. Apps and tools make these again. "
                  + "2 worktrees, \(amount(100 * mb)), go to the Trash. Git forgets them.",
                  "the build output can't come back; the worktrees go to the Trash: \(both.message)")
        try check(both.note == ProjectsCleanCopy.worktreeNote, "the note speaks of the worktrees only: \(both.note ?? "nil")")
        try check(both.paths == ["/w1", "/w2"], "the worktrees are listed")
        let alone = ProjectsCleanCopy.confirmation(output: output, worktrees: nil, home: home)
        try check(alone.note == nil && alone.paths.isEmpty && alone.title == "Clean \(amount(900 * mb))?",
                  "no worktrees: no Trash note at all: \(alone.note ?? "nil")")
        let one = ProjectsCleanCopy.confirmation(output: output, worktrees: .init(paths: ["/w1"], bytes: 5 * mb), home: home)
        try check(one.message.contains("1 worktree, \(amount(5 * mb)), goes to the Trash. Git forgets it."), "one worktree reads singular: \(one.message)")
    }
}
