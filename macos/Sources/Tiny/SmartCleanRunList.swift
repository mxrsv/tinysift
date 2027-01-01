import Foundation

// The Smart Clean sheet while its Clean runs: every group in the run and where it stands (spec 2026-12-13-widget-board, D315).
// Logic only: `SmartCleanRunListView` draws it. Behind the scan list's switch (`SmartCleanScanListSwitch`).
//
// Public API
//   SmartCleanRunList   the groups in the run, the run's figure, count and percent, and the group being cleaned

/// The groups of a running Clean, in the order the sheet listed them to tick. Core works by kind of removal, not by group, so a group can
/// be left part done and come back later.
struct SmartCleanRunList: Equatable {
    enum State: Equatable {
        case waiting
        /// Core is on one of its items now; one group at a time.
        case cleaning(done: Int, total: Int)
        /// Some of its items are processed and core went on to another group.
        case partly(done: Int, total: Int)
        /// Every item was processed: removed or not, which only the report can say.
        case done
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        let symbol: String
        /// What the person confirmed of it, with its mark.
        let figure: String
        let state: State

        /// Beside the figure; nil while it waits and once it is done.
        var words: String? {
            switch state {
            case .waiting, .done: nil
            case .cleaning(_, total: 1): CleanCopy.cleaning
            case .cleaning(let done, let total), .partly(let done, let total): "\(done) of \(total)"
            }
        }

        var spoken: String {
            let said: String = switch state {
            case .waiting: SmartCleanRefreshRun.Status.waiting.text
            case .cleaning(let done, let total): total == 1 ? "Cleaning" : "Cleaning, \(done) of \(total)"
            case .partly(let done, let total): "\(done) of \(total)"
            case .done: SmartCleanRefreshRun.Status.done.text
            }
            return [name, CleanSizeMark.spoken(written: figure), said].joined(separator: ", ")
        }
    }

    let rows: [Row]
    /// Processed so far, as Smart Clean's tile shows it.
    let figure: String
    /// `of 3.8 GB`: what the person confirmed.
    let ofTotal: String
    /// `Cleaning… 32 of 98`, or what the run waits for.
    let line: String
    /// Nil while macOS's password dialog holds the run, when it would sit still.
    let percent: String?
    let level: Double
    /// Stop cannot reach the run: the password dialog holds it, or Stop was pressed already.
    let stopHeld: Bool

    /// The group being cleaned, which the list keeps in view.
    var currentID: String? {
        rows.first { if case .cleaning = $0.state { true } else { false } }?.id
    }

    static let closes = "You can close this. Cleaning keeps going."

    /// Nil when the plan names no group of the run: there is nothing to list.
    init?(run: SmartCleanRefreshRun, plan: SmartCleanRefreshRunPlan, waitingForAuthentication: Bool, stopping: Bool) {
        rows = plan.groups.compactMap { group in
            guard let status = run.statuses[group.id], let count = run.counts[group.id] else { return nil }
            let state: State = switch status {
            case .waiting: count.done > 0 ? .partly(done: count.done, total: count.total) : .waiting
            case .running(let done, let total): .cleaning(done: done, total: total)
            case .done: .done
            }
            return Row(id: group.id, name: group.name, symbol: SmartCleanGroupSymbol.of(group.id), figure: group.figure, state: state)
        }
        guard !rows.isEmpty else { return nil }
        figure = run.processedText
        ofTotal = run.ofTotal
        line = waitingForAuthentication ? CleanCopy.waitingForAuthentication : stopping ? PageCleanRunNotice.stopping : run.line
        percent = waitingForAuthentication ? nil : "\(run.percent)%"
        level = run.level
        stopHeld = waitingForAuthentication || stopping
    }
}
