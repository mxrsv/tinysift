import Foundation
import TinyEngine

/// The scan queue (SN6): a press while a scan or a clean runs waits for it, and everything
/// waiting runs as one scan the moment the operation ends. `CleanState.startScan` keeps the finished operation's report and result line
/// (`keepingFeedback`); the scan's own success clears what only a rescan could answer, and its own error replaces the rest.
extension CleanState {
    /// A scan of just these categories (SN1, SN2, SN6). Refused, with nothing
    /// changed, for an empty list (core reads it as "all"), an ID the card screens do not offer, or while busy with something
    /// else. Every other option stays as `options` has it. Core replaces exactly these categories and keeps the rest, so the
    /// other results and ticks stay. Pressed while a scan or a clean runs it is queued instead, and returns nil.
    /// `keepingFeedback`: the last run's report and result line stay through this scan, for a scan that is one step of an action on
    /// that run's own page (Done's Empty Trash) and not the person's rescan.
    @discardableResult
    func scan(categoryIDs: [String], selecting: Bool = true, keepingFeedback: Bool = false) -> Task<Void, Never>? {
        guard let ids = Self.validatedScanIDs(categoryIDs) else { return nil }
        if phase == .scanning || phase == .executing {
            if phase == .scanning, let stepScan, stepScan == operation { queuedBehindStep = true }
            scopeLedger.enqueue(ids)
            return nil
        }
        let task = startScan(request: ids, keepingFeedback: keepingFeedback, selecting: selecting)
        stepScan = keepingFeedback && task != nil ? operation : nil
        return task
    }

    /// The operation just ended: everything queued runs as one scan. Refused (say, behind an open review), the queue is dropped.
    func startQueuedScan() {
        let ids = scopeLedger.dequeue()
        // What waited behind a step scan (Done's Empty Trash) is a rescan of its own: Done goes with it, as for a scan pressed directly.
        let behindStep = queuedBehindStep
        queuedBehindStep = false
        let waiters = queuedScanWaiters
        queuedScanWaiters = []
        guard !ids.isEmpty, let task = startScan(request: Self.requestOrder(ids), keepingFeedback: !behindStep) else {
            for waiter in waiters { waiter(false) }
            return
        }
        if !waiters.isEmpty {
            Task {
                await task.value
                for waiter in waiters { waiter(true) }
            }
        }
    }

    /// What is queued now, as a task that ends when it has run: true once that scan ended, false when the queue was dropped or
    /// stopped. Nil when nothing is queued. The wait is registered before it returns, so a scan that ends at once is never missed.
    func queuedScanEnd() -> Task<Bool, Never>? {
        guard !scopeLedger.queued.isEmpty else { return nil }
        let (ended, tell) = AsyncStream<Bool>.makeStream()
        queuedScanWaiters.append { ran in
            tell.yield(ran)
            tell.finish()
        }
        return Task {
            for await ran in ended { return ran }
            return false
        }
    }

    /// Stop: cancels what runs and forgets what waited for it (SN6).
    func cancel() {
        scopeLedger.dequeue()
        queuedBehindStep = false
        let waiters = queuedScanWaiters
        queuedScanWaiters = []
        for waiter in waiters { waiter(false) }
        token?.cancel()
    }

    /// Cancels what runs and keeps what waited for it, which then runs as usual: the schedule switched Off stops its own scan, never a
    /// scan the user queued behind it (R7).
    func cancelKeepingQueue() {
        token?.cancel()
    }
}
