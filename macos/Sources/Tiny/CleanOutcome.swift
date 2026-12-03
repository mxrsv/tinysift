import Foundation
import TinyEngine

/// How a Clean item ended, in report order, each with a word and a symbol so colour never carries it alone. Clean's own:
/// Apps keeps `ReportOutcome`, which knows only moves to the Trash.
enum CleanOutcome: CaseIterable {
    case freed, moved, requested, failed, skipped, notAttempted

    init(_ outcome: FfiRemovalOutcome) {
        switch outcome {
        case .deleted, .trashEmptied, .pruned: self = .freed
        case .movedToTrash: self = .moved
        case .removalRequested: self = .requested
        case .failed: self = .failed
        case .skipped: self = .skipped
        case .notAttempted: self = .notAttempted
        }
    }

    var title: String {
        switch self {
        case .freed: "Freed"
        case .moved: "Moved"
        case .requested: "Requested"
        case .failed: "Failed"
        case .skipped: "Skipped"
        case .notAttempted: "Not attempted"
        }
    }

    var symbol: String {
        switch self {
        case .freed: "checkmark"
        case .moved: "trash"
        case .requested: "clock"
        case .failed: "xmark"
        case .skipped: "arrow.turn.up.right"
        case .notAttempted: "circle.dashed"
        }
    }

    /// The item left its place, or its tool accepted the removal.
    var isDone: Bool { [.freed, .moved, .requested].contains(self) }
}

/// Report rows split by outcome, in preview order.
struct CleanReportSections: Equatable {
    private var byOutcome: [CleanOutcome: [FfiRemovalResult]] = [:]

    init(_ report: FfiRemovalReport) {
        for result in report.results { byOutcome[CleanOutcome(result.outcome), default: []].append(result) }
    }

    func rows(_ outcome: CleanOutcome) -> [FfiRemovalResult] { byOutcome[outcome] ?? [] }
}

extension FfiRemovalResult {
    /// A prune frees what its tool measured, not the cache's size at the scan; a failed removal shows what is left of it (core's measure).
    var shownBytes: UInt64 {
        switch outcome {
        case .pruned(let freed): freed
        case .failed: CleanFailureGroup.left(self)
        default: sizeBytes
        }
    }
}

// MARK: Copy

extension CleanCopy {
    /// The in-flight marker and unknown-outcome notice name what was confirmed.
    static func runSummary(_ preview: FfiPreview, uncertainty: CleanSizeUncertainty = CleanSizeUncertainty()) -> String {
        let what = "\(items(preview.items.count)) (\(amount(preview.bytesSelected, uncertainty: uncertainty)))"
        return preview.items.contains(where: \.permanent) ? "Clean \(what)" : "Move \(what) to Trash"
    }

    /// The result hero's caption: "5 of 8 items" done.
    static func doneCaption(_ done: Int, of total: Int) -> String { "\(done) of \(items(total))" }

    static func notCleaned(_ count: Int) -> String { "\(count) not cleaned" }

    static let authenticationCancelledCaption = "Authentication cancelled"

    /// What the result hero's number is: freed space, or (Settings switch on, nothing removed for good) Trash moves.
    static func resultSuffix(leadsWithFreed: Bool) -> String { leadsWithFreed ? "freed" : "moved to the Trash" }

    /// The result hero's suffix when runtime requests are all the run did: macOS frees their space later.
    static let requestedSuffix = "removal requested"

    /// The result hero's spoken label: every amount Rust reported, freed and moved apart.
    static func resultSummary(_ report: FfiRemovalReport) -> String {
        var parts: [String] = []
        if report.deletedCount > 0 || report.bytesFreed > 0 {
            parts.append("Freed \(report.bytesFreedIsUpperBound ? "up to " : "")\(bytes(report.bytesFreed))")
        }
        if report.movedCount > 0 { parts.append("moved \(bytes(report.bytesMovedToTrash)) to the Trash") }
        if report.bytesRequested > 0 { parts.append("requested removal of \(bytes(report.bytesRequested))") }
        let done = parts.isEmpty ? "Nothing was cleaned" : parts.joined(separator: ", ")
        return "\(done), of \(bytes(report.bytesSelected)) selected"
    }

    /// The result hero's ⓘ: what each amount means. Freed is space back on the disk; moved is not.
    static func resultRecovery(_ report: FfiRemovalReport) -> String {
        var lines: [String] = []
        if report.deletedCount > 0 {
            lines.append("Freed counts what the deleted items, the emptied Trash and each tool's prune gave back, a block shared between them once"
                         + (report.bytesFreedIsUpperBound ? "; “up to” is an upper estimate, which can reflect shared blocks or incomplete tool measurements." : "."))
            lines.append("Deleted items and pruned data are not in the Trash and cannot be put back. Some caches can be rebuilt or downloaded again; that creates a new copy, not a restoration of removed data. Emptied Trash cannot be restored with Put Back.")
        }
        if report.movedCount > 0 {
            lines.append("Items moved to the Trash still use their space until it is emptied. Until then, drag one out of the Trash to keep it.")
        }
        if report.bytesRequested > 0 {
            lines.append("Requested runtimes are removed by macOS in the background, so their space is not counted as freed. They do not enter the Trash; reinstalling downloads a new copy.")
        }
        return lines.isEmpty ? "Nothing was deleted, emptied or moved. The rows below say what happened to each item." : lines.joined(separator: " ")
    }

    /// Why a Clean run stopped, on one line beside its recovery button; `resultStopped` keeps the full guidance.
    static func resultStoppedLine(_ report: FfiRemovalReport) -> String? {
        if report.authenticationCancelled { return "Authentication cancelled, so nothing changed." }
        return report.stopped == .automationDenied
            ? "Finder access was denied. Remaining Finder work stopped; earlier successful removals were not undone."
            : stopped(report.stopped)
    }

    static func resultStopped(_ report: FfiRemovalReport) -> String? {
        report.authenticationCancelled
            ? "You cancelled the macOS authentication dialog, which comes before any change, so nothing was deleted, emptied or moved. Scan again to try again."
            : stopped(report.stopped)
    }

    /// The per-item line. Nothing is ever retried another way, so a failure says where the item is now. A root-owned
    /// cache (`needsAdmin`) skipped as busy names Xcode or a simulator, never the process Rust saw (`launchd_sim`); the
    /// Trash row (`emptiesTrash`) failed to empty, not to move. Core's error text stays in the run report, never here (RM2).
    static func outcome(_ outcome: FfiRemovalOutcome, needsAdmin: Bool = false, emptiesTrash: Bool = false) -> String {
        switch outcome {
        case .movedToTrash: return "Moved to Trash"
        case .deleted: return "Deleted for good"
        case .trashEmptied: return "The Trash was emptied"
        case .pruned(let freed): return "Cleaned by its own tool: \(bytes(freed)) freed"
        case .removalRequested: return "Removal requested; macOS finishes it in the background"
        case let .failed(reason, _, _) where emptiesTrash:
            return reason == .automationDenied ? "Finder Automation was denied, so the Trash was not emptied."
                : "Finder could not empty the Trash. Whatever it did not empty is still there."
        case let .failed(reason, _, stillPresent):
            switch reason {
            case .automationDenied, .trashFailed:
                let cause = reason == .automationDenied ? "Finder Automation was denied" : "It could not be moved to the Trash"
                return cause + (stillPresent ? ". It is still in place." : ". It is no longer at its path; check the Trash.")
            case .deleteFailed:
                return "Could not delete it" + (stillPresent ? ". Part of it may already be gone." : ". It is no longer at its path.")
            case .toolFailed:
                return "Its tool failed. Part of the cache may already be pruned."
            }
        case .skipped(.appRunning, _) where needsAdmin:
            return "Skipped: \(simulatorBusy). Nothing was deleted."
        case .skipped(.safetyCheckUnavailable, let detail?):
            // Rust's sentence, e.g. "the Trash was not emptied cleanly, so nothing is moved into it".
            return "Skipped by a safety check: \(detail)."
        case let .skipped(reason, detail):
            // Only an app's or a process's name is said; any other detail is core's text and stays in the run report.
            return skip(reason) + (reason == .appRunning || reason == .heldByProcess ? detail.map { " (\($0))" } ?? "" : "")
        case .notAttempted:
            return "Not attempted: the run stopped before this item."
        }
    }
}
