import Foundation

/// The words of the Projects page's one Clean (spec 2026-12-04-projects-page, D12, D14, D16): one confirmation for the ticked build
/// output and the ticked agent worktrees, one sentence per kind present, the worktrees' folders listed, the Trash note. Pure, so the
/// checks read it; `ProjectsState` decides what is ticked and runs each part.
enum ProjectsCleanCopy {
    /// At most this many worktree folders are listed; the rest read `and N more`.
    static let listedPaths = 4
    static let note = "Space frees when you empty the Trash."
    static let confirmLabel = "Move to Trash"
    static let rebuilds = "Apps and tools make these again."
    /// Why Clean waits while a ticked worktree has no size yet (the button's tooltip).
    static let measuring = "Wait for the worktree sizes."
    static let nothingTicked = "Nothing is ticked."
    /// The worktree part could not start or found its rows changed: nothing of it was moved.
    static let worktreesNotMoved = "The worktrees were not moved. Tick them again."

    /// What the confirmation names: the ticked build output (bytes and how many projects it comes from) and the ticked worktrees.
    struct Ticked: Equatable {
        var outputBytes: UInt64 = 0
        var outputProjects = 0
        /// The ticked worktrees' folders, in the page's order.
        var worktreePaths: [String] = []
        var worktreeBytes: UInt64 = 0

        var total: UInt64 { outputBytes.saturatingAdd(worktreeBytes) }
        var hasOutput: Bool { outputProjects > 0 }
        var hasWorktrees: Bool { !worktreePaths.isEmpty }
    }

    /// The one dialog. `permanent` is the build-output preview's own message when that preview removes something for good (Settings
    /// keeps rebuilt items out of the Trash): then the dialog says `Clean`, is red, and the build-output sentence is the preview's,
    /// so it never promises a Trash the run skips.
    static func confirmation(_ ticked: Ticked, permanent: String? = nil, home: String = NSHomeDirectory()) -> ConfirmationCopy {
        var sentences: [String] = []
        if ticked.hasOutput {
            sentences.append(permanent ?? outputSentence(bytes: ticked.outputBytes, projects: ticked.outputProjects))
        }
        if ticked.hasWorktrees { sentences.append(worktreeSentence(count: ticked.worktreePaths.count, bytes: ticked.worktreeBytes)) }
        let paths = ticked.worktreePaths.prefix(listedPaths).map { ProjectsModel.abbreviate($0, home: home) }
        let left = ticked.worktreePaths.count - paths.count
        let total = amount(ticked.total)
        let removesForGood = permanent != nil && ticked.hasOutput
        return ConfirmationCopy(title: removesForGood ? "Clean \(total)?" : "Move \(total) to Trash?",
                                message: sentences.joined(separator: " "),
                                confirmLabel: removesForGood ? "Clean" : confirmLabel, isDestructive: removesForGood,
                                paths: Array(paths), pathsMore: left > 0 ? "and \(left) more" : nil,
                                note: removesForGood && !ticked.hasWorktrees ? nil : note)
    }

    static func outputSentence(bytes: UInt64, projects: Int) -> String {
        "\(amount(bytes)) of build output from \(count(projects, "project", "projects")). \(rebuilds)"
    }

    static func worktreeSentence(count n: Int, bytes: UInt64) -> String {
        "\(count(n, "worktree", "worktrees")), \(amount(bytes)). Git forgets \(n == 1 ? "it" : "them"), so Put Back restores the files only."
    }

    /// An amount as Clean's dialogs write it, with no break between the number and its unit.
    static func amount(_ bytes: UInt64) -> String {
        CleanCopy.amount(bytes, uncertainty: CleanSizeUncertainty()).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
}
