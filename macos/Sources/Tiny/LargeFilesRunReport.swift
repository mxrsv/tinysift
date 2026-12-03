import Foundation
import TinyEngine

// A Large Files move writes the same run report a Smart Clean run does (RM4, TR2), in the same folder and shape: what was planned,
// what each file did by cause, and the free-space readings. Logic only.

extension CleanRunReport {
    /// A move is confirmed: everything it takes goes to the Trash, so nothing is freed, nothing pruned or requested.
    init(largeFiles preview: FfiLargeFilesPreview, startedAt: Date) {
        self.startedAt = startedAt
        confirmedFreeBytes = 0
        confirmedTrashBytes = preview.freesBytes
        confirmedPruneUpToBytes = 0
        confirmedRequestedBytes = 0
    }

    /// Fills in what the move did. A move frees nothing by itself (FG3): `bytesMovedToTrash` is what emptying the Trash will free.
    func finished(by report: FfiLargeFilesMoveReport, items: [FfiLargeFile], at time: Date) -> CleanRunReport {
        let groups = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var next = self
        next.finishedAt = time
        next.bytesMovedToTrash = report.bytesMovedToTrash
        next.bytesFreedIsUpperBound = false
        next.stopped = report.stopped.map { String(describing: $0) }
        next.items = report.results.map { result in
            let planned = groups[result.fileId]
            let outcome = Self.largeFilesOutcome(result.outcome)
            return Item(category: "large-files-\(planned?.group ?? "unknown")", path: result.path, plannedBytes: planned?.freesBytes ?? 0,
                        freedBytes: 0, freedIsUpperBound: false, leftBytes: 0, outcome: outcome,
                        extent: outcome == "movedToTrash" ? "movedToTrash" : "notRemoved",
                        cause: result.cause.map { String(describing: $0) }, rawError: result.rawError)
        }
        return next
    }

    private static func largeFilesOutcome(_ outcome: FfiItemOutcome) -> String {
        switch outcome {
        case .movedToTrash: "movedToTrash"
        case .failed(let reason, _, _): "failed: \(reason)"
        case .skipped(let reason, _): "skipped: \(reason)"
        case .notAttempted: "notAttempted"
        }
    }
}

extension CleanRunRecorder {
    /// The move returned `report`.
    func finishRun(_ report: FfiLargeFilesMoveReport, items: [FfiLargeFile], at time: Date) {
        guard let started = current else { return }
        finish(started.finished(by: report, items: items, at: time), at: time)
    }
}
