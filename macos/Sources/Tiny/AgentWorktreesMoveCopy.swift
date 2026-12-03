import Foundation
import TinyEngine

/// The words of Agent worktrees' Move to Trash: the confirmation, the button while it moves, and the one line a move
/// that left rows in place says. Core decides; this explains.
enum AgentWorktreesMoveCopy {
    /// Core's progress step sent right after a worktree went to the Trash; its message is the worktree's path.
    static let movedStep = "worktree-moved"
    static let explanation = "Space frees when you empty the Trash. Git forgets these worktrees, so Put Back restores the files only."
    static let unknown = "TinySift could not confirm what moved. Check the Trash before moving again."

    static func worktrees(_ count: Int) -> String { count == 1 ? "1 worktree" : "\(count) worktrees" }

    /// What the in-flight marker and an unknown outcome name.
    static func summary(_ count: Int) -> String { "Move \(worktrees(count)) to the Trash" }

    /// UG-W10: the title and the button share the verb; the body lists `repo · branch` for each, then what the Trash and git do.
    static func confirmation(_ rows: [(repo: String, row: AgentWorktreeRow)], bytes: UInt64) -> ConfirmationCopy {
        let names = rows.map { "\($0.repo) · \($0.row.title)" }.joined(separator: ", ")
        return ConfirmationCopy(title: "\(summary(rows.count))?", message: "\(names). \(explanation)",
                                confirmLabel: "\(AgentWorktreesCopy.move) \(ResourceFormat.fileBytes(bytes))", isDestructive: false)
    }

    /// The button while a move runs: which of the asked worktrees is going now.
    static func moving(_ moving: AgentWorktreesModel.Moving) -> String {
        "Moving \(min(moving.done + 1, moving.total)) of \(moving.total)…"
    }

    /// The one line after a move: the first worktree that stayed and why, how many more stayed; else a repo git still lists moved
    /// worktrees of. `nil` when everything asked went and git forgot it.
    static func line(_ report: FfiWorktreeMoveReport, titles: [String: String]) -> String? {
        let stayed = report.results.filter { $0.outcome != .moved }
        if let first = stayed.first {
            let title = titles[first.path] ?? URL(fileURLWithPath: first.path).lastPathComponent
            let more = stayed.count > 1 ? " \(stayed.count - 1) more stayed." : ""
            return "\(title) stayed. \(sentence(cause(first.outcome, stopped: report.stopped)))\(more)"
        }
        guard let prune = report.pruneFailures.first else { return nil }
        return sentence("Git still lists the moved worktrees of \(prune.name): \(prune.detail)")
    }

    /// Why a move did not start: nothing was moved.
    static func refusal(_ error: any Error) -> String {
        switch error as? FfiError {
        case .Busy?: ActionCopy.busy.text
        case .PreviewInvalid?: "The list changed, so nothing was moved. Tick the worktrees again."
        default: "Nothing was moved. \(ActionCopy.describe(error))"
        }
    }

    private static func cause(_ outcome: FfiWorktreeMoveOutcome, stopped: FfiStopReason?) -> String {
        switch outcome {
        case .moved: ""
        case .locked(let status): AgentWorktreesCopy.reason(status)
        case .gone: "Its folder is gone"
        case .changed: "It changed since the list was read"
        case .kept: "One of your Kept paths holds it"
        case .refused(let detail): "TinySift's safety check refused it: \(detail)"
        case .failed(let detail, _): "The Trash refused it: \(detail)"
        case .notAttempted: stopped.map(stopCause) ?? "The move stopped before it"
        }
    }

    private static func stopCause(_ reason: FfiStopReason) -> String {
        switch reason {
        case .cancelled: "The move was stopped before it"
        case .automationDenied: "macOS denied the move"
        case .protectionChanged: "Your Kept paths changed during the move"
        case .protectionUnavailable(let detail): "Your Kept paths could not be read: \(detail)"
        }
    }

    /// One sentence, ending in one full stop.
    private static func sentence(_ text: String) -> String {
        text.hasSuffix(".") ? text : text + "."
    }
}
