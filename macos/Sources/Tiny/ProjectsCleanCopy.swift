import Foundation
import TinyEngine

/// The words of the Projects page's one Clean (spec 2026-12-04-projects-page, D12, D14, D16): one confirmation for the ticked build
/// output and the ticked agent worktrees, one sentence per kind present, the worktrees' folders listed, the Trash note. Pure, so the
/// checks read it; `ProjectsState` decides what is ticked and runs each part.
enum ProjectsCleanCopy {
    /// At most this many worktree folders are listed; the rest read `and N more`.
    static let listedPaths = 4
    static let note = "Space frees when you empty the Trash."
    /// The note when the build output is removed for good: only the worktrees wait in the Trash.
    static let worktreeNote = "Worktree space frees when you empty the Trash."
    static let confirmLabel = "Move to Trash"
    static let rebuilds = "Apps and tools make these again."
    /// Why Clean waits while a ticked worktree has no size yet (the button's tooltip).
    static let measuring = "Wait for the worktree sizes."
    /// Why Clean waits while a worktree core could not measure is ticked.
    static let unmeasurable = "A ticked worktree has no size. Untick it to clean."
    static let nothingTicked = "Nothing is selected."
    /// The build-output preview failed and Clean left no reason of its own.
    static let previewFailed = "Clean could not list the build output. Scan again."
    /// The worktree part while it runs, after the build output's run (`PageCleanRunNotice`).
    static let movingWorktrees = "Moving worktrees to the Trash…"
    /// Stop ended the Clean before its worktree part: the confirmed worktrees were not moved.
    static let worktreesStayed = "Stopped before the worktrees moved, so they stay where they are."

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

    /// The ticked worktrees: their folders in the page's order and their measured sizes.
    struct Worktrees: Equatable {
        var paths: [String]
        var bytes: UInt64
    }

    /// The one dialog. Trash mode: `Move <both parts> to Trash?`, one sentence per kind, the Trash note. When the build output is
    /// removed for good, the title names only that (Clean's FG1 rule), the worktrees get their own Trash sentence, and the note speaks
    /// of the worktrees only.
    static func confirmation(output: Output?, worktrees: Worktrees?, home: String = NSHomeDirectory()) -> ConfirmationCopy {
        let output = output.flatMap { $0.projects > 0 ? $0 : nil }
        let worktrees = worktrees.flatMap { $0.paths.isEmpty ? nil : $0 }
        let paths = (worktrees?.paths ?? []).prefix(listedPaths).map { ProjectsModel.abbreviate($0, home: home) }
        let left = (worktrees?.paths.count ?? 0) - paths.count
        let more = left > 0 ? "and \(left) more" : nil
        if let output, output.removesForGood {
            var sentences = forGoodSentences(output)
            if let worktrees { sentences.append(worktreeSentence(worktrees, toTrash: true)) }
            let title = output.toFree > 0 ? "Clean \(amount(output.toFree, output.freeUncertainty))?" : "Clean these items?"
            return ConfirmationCopy(title: title, message: sentences.joined(separator: " "), confirmLabel: "Clean", isDestructive: true,
                                    paths: Array(paths), pathsMore: more, note: worktrees == nil ? nil : worktreeNote)
        }
        var sentences: [String] = []
        if let output { sentences.append(outputSentence(bytes: output.bytes, projects: output.projects, uncertainty: output.uncertainty,
                                                          comesBack: output.comesBack)) }
        if let worktrees { sentences.append(worktreeSentence(worktrees, toTrash: false)) }
        let total = (output?.bytes ?? 0).saturatingAdd(worktrees?.bytes ?? 0)
        return ConfirmationCopy(title: "Move \(amount(total, output?.uncertainty ?? CleanSizeUncertainty())) to Trash?",
                                message: sentences.joined(separator: " "), confirmLabel: confirmLabel, isDestructive: false,
                                paths: Array(paths), pathsMore: more, note: note)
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

    static func worktreeSentence(_ worktrees: Worktrees, toTrash: Bool) -> String {
        let n = worktrees.paths.count
        let goes = toTrash ? (n == 1 ? ", goes to the Trash" : ", go to the Trash") : ""
        return "\(count(n, "worktree", "worktrees")), \(amount(worktrees.bytes))\(goes). Git forgets \(n == 1 ? "it" : "them")."
    }

    /// An amount as Clean's dialogs write it, with its marks and no break between the number and its unit.
    static func amount(_ bytes: UInt64, _ uncertainty: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        CleanCopy.amount(bytes, uncertainty: uncertainty).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    private static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
}
