import Foundation
import TinyEngine

/// The words of the Projects page's two actions (spec 2026-12-04-projects-page, D14; 2026-12-25-projects-worktree-safety): the
/// confirmation of a Clean, which takes build output only, and the one of a worktree move, which names every folder. Pure, so the checks
/// read it; `ProjectsState` decides what is ticked and runs each.
enum ProjectsCleanCopy {
    static let note = "Space frees when you empty the Trash."
    static let confirmLabel = "Move to Trash"
    static let rebuilds = "Apps and tools make these again."
    /// Why the move waits while a ticked worktree has no size yet (the button's tooltip).
    static let measuring = "Wait for the worktree sizes."
    /// Why the move waits while a worktree core could not measure is ticked.
    static let unmeasurable = "A ticked worktree has no size. Untick it to move the others."
    static let nothingTicked = "Nothing is selected."
    /// The build-output preview failed and Clean left no reason of its own.
    static let previewFailed = "Clean could not list the build output. Scan again."
    /// A worktree move while it runs (`PageCleanRunNotice`).
    static let movingWorktrees = "Moving worktrees to the Trash…"
    static let moveExplanation = "These are whole folders with code, not build output. Their commits stay in git. \(note)"

    /// What the build output's run could not remove, one sentence per cause in Smart Clean's words (`CleanFailureGroup.sentence`);
    /// empty when it removed everything it was asked to.
    static func left(_ report: FfiRemovalReport) -> [String] {
        CleanFailureGroup.groups(report, trashRows: []).filter(\.isFailure).map(\.sentence)
    }

    /// The build-output part as the fresh preview names it: what the run takes, split as Clean's own confirmation splits it.
    struct Output: Equatable {
        var projects: Int
        /// Everything the run takes (`preview.bytesSelected`), with its marks.
        var bytes: UInt64
        var uncertainty = CleanSizeUncertainty()
        /// Removed for good (Settings keeps rebuilt items out of the Trash), with its marks.
        var toFree: UInt64 = 0
        var freeUncertainty = CleanSizeUncertainty()
        var toTrash: UInt64 = 0
        var trashUncertainty = CleanSizeUncertainty()
        var toPrune: UInt64 = 0
        var removesForGood = false
        /// Tools make all of it again as it was, so its sentence may say so.
        var comesBack = true

        init(projects: Int, bytes: UInt64, uncertainty: CleanSizeUncertainty = CleanSizeUncertainty()) {
            self.projects = projects
            self.bytes = bytes
            self.uncertainty = uncertainty
            toTrash = bytes
            trashUncertainty = uncertainty
        }

        /// From the fresh preview and Clean's split of it (`CleanState.selectionSplit`).
        init(projects: Int, selected: UInt64, split: HeroFigures.CleanSplit, comesBack: Bool) {
            self.projects = projects
            bytes = selected
            uncertainty = split.uncertainty
            toFree = split.toFree
            freeUncertainty = split.freeUncertainty
            toTrash = split.toTrash
            trashUncertainty = split.trashUncertainty
            toPrune = split.toPrune
            removesForGood = split.removesForGood
            self.comesBack = comesBack
        }
    }

    /// A Clean's dialog. Trash mode: `Move <size> to Trash?`, what goes, the Trash note. Removed for good: Clean's FG1 words, in red.
    static func confirmation(_ output: Output) -> ConfirmationCopy {
        if output.removesForGood {
            let title = output.toFree > 0 ? "Clean \(amount(output.toFree, output.freeUncertainty))?" : "Clean these items?"
            return ConfirmationCopy(title: title, message: forGoodSentences(output).joined(separator: " "), confirmLabel: "Clean", isDestructive: true)
        }
        return ConfirmationCopy(title: "Move \(amount(output.bytes, output.uncertainty)) to Trash?",
                                message: outputSentence(bytes: output.bytes, projects: output.projects, uncertainty: output.uncertainty,
                                                        comesBack: output.comesBack),
                                confirmLabel: confirmLabel, isDestructive: false, note: note)
    }

    /// A worktree move's dialog: every folder with its branch, its size and what git ignores in it, since nothing brings that back.
    static func moveConfirmation(_ worktrees: [AgentWorktreeRow], ignored: [String: FfiIgnored],
                                 home: String = NSHomeDirectory()) -> ConfirmationCopy {
        let rows = worktrees.map { row in
            // Core answers for every listed worktree; one it did not is not known to be safe.
            let files = ignored[row.id] ?? FfiIgnored(names: [], more: 0, unread: "no answer")
            return ConfirmationCopy.Row(id: row.id, title: ProjectsModel.abbreviate(row.id, home: home),
                                        caption: CleanHistory.branch(row.branch, head: row.head), warning: CleanHistory.ignoredLine(files),
                                        trailing: row.bytes.map { amount($0) })
        }
        return ConfirmationCopy(title: "Move \(count(worktrees.count, "worktree", "worktrees")) to the Trash?", message: moveExplanation,
                                confirmLabel: confirmLabel, isDestructive: false, rows: rows,
                                warning: rows.contains { $0.warning != nil } ? CleanHistory.ignoredWarning : nil)
    }

    static func outputSentence(bytes: UInt64, projects: Int, uncertainty: CleanSizeUncertainty = CleanSizeUncertainty(),
                               comesBack: Bool = true) -> String {
        "\(amount(bytes, uncertainty)) of build output from \(count(projects, "project", "projects"))." + (comesBack ? " \(rebuilds)" : "")
    }

    /// Build output removed for good: what cannot be put back, then what goes to the Trash or to its tool, as Clean's FG1 lines say.
    private static func forGoodSentences(_ output: Output) -> [String] {
        let from = "of build output from \(count(output.projects, "project", "projects"))"
        var lines = [output.toFree > 0 ? "\(amount(output.toFree, output.freeUncertainty)) \(from) can’t be put back."
                                       : "Build output from \(count(output.projects, "project", "projects"))."]
        if output.comesBack { lines.append(rebuilds) }
        if output.toTrash > 0 { lines.append("\(amount(output.toTrash, output.trashUncertainty)) of it goes to the Trash.") }
        if output.toPrune > 0 {
            lines.append("\(amount(output.toPrune, CleanSizeUncertainty(upperBound: true))) is cleaned by its own tool, which may keep part of it.")
        }
        return lines
    }

    /// An amount as Clean's dialogs write it, with its marks and no break between the number and its unit.
    static func amount(_ bytes: UInt64, _ uncertainty: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        CleanCopy.amount(bytes, uncertainty: uncertainty).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
}
