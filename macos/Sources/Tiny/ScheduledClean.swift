import Foundation

/// Whether a scheduled scan that just finished goes on to Clean (spec 2026-12-22-scheduled-clean). What it may take is core's to say
/// (`clean_preview_unattended`), never this rule's.
enum ScheduledCleanRule {
    /// `isOn` is the person's own choice, off until they make it (A1). `quiet` is asked again after the scan: someone may have come back
    /// to the app while it ran.
    static func cleans(isOn: Bool, quiet: Bool) -> Bool { isOn && quiet }

    /// The ticks still held for the first open once the Clean took some of their items.
    static func heldTicks(_ held: Set<String>, afterCleaning cleaned: Set<String>) -> Set<String> { held.subtracting(cleaned) }
}

/// What the notification says after a scheduled Clean.
enum ScheduledCleanCopy {
    static let title = "Scheduled clean"
    static let row = "Also clean"
    /// The whole promise while the choice is on, in place of "Only looks for space; you choose what to clean."
    static let note = "Moves app caches, logs and crash reports to the Trash."
    static let unknown = "TinySift could not confirm what it moved. Check the Trash."

    /// `moved` is what the run measured, never the scan's figure.
    /// Nil when there was nothing to take: the scan's own notice stands.
    static func body(moved: UInt64, items movedItems: Int, stayed: Int, stopped: Bool = false, amount: (UInt64) -> String) -> String? {
        let items = "\(stayed) \(stayed == 1 ? "item" : "items")"
        switch (movedItems > 0, stayed > 0) {
        case (false, false): return nil
        case (false, true) where stopped: return "Stopped before anything moved to the Trash."
        case (false, true): return "Couldn’t move \(items) to the Trash. Nothing was removed."
        case (true, _):
            let left = stayed > 0 ? ", \(items) stayed" : ""
            return "Moved \(amount(moved)) to the Trash\(left). Empty the Trash to free the space."
        }
    }
}

/// Who runs a Clean with nobody watching. Only the schedule keeps to the Trash; a disk that runs low gets space from a deletion alone.
enum UnattendedClean: Equatable, Sendable { case schedule, lowSpace }

/// What happens once a scheduled scan has finished, over the steps the app hands it, so the order is checked without the app.
@MainActor struct ScheduledCleanFlow {
    enum Outcome: Equatable {
        /// Core found nothing it may take.
        case nothing
        /// The run broke off with no report: items may or may not have moved.
        case unknown
        /// Core refused the run once it was asked for; the app wants a new scan.
        case refused
        case done(moved: UInt64, items: Int, stayed: Int, stopped: Bool = false)
    }

    let isOn: () -> Bool
    let isQuiet: () -> Bool
    /// Takes core's own preview and runs it.
    let clean: () async -> Outcome
    /// The scan's own notice, as for a schedule that only scans.
    let sayFound: () async -> Void
    let say: (String) async -> Void
    let amount: (UInt64) -> String

    func scanFinished() async {
        guard ScheduledCleanRule.cleans(isOn: isOn(), quiet: isQuiet()) else { return await sayFound() }
        switch await clean() {
        case .nothing, .refused: await sayFound()
        case .unknown: await say(ScheduledCleanCopy.unknown)
        case .done(let moved, let items, let stayed, let stopped):
            guard let words = ScheduledCleanCopy.body(moved: moved, items: items, stayed: stayed, stopped: stopped, amount: amount) else { return await sayFound() }
            await say(words)
        }
    }
}
