/// Whether the schedule offers to Clean as well as scan (spec 2026-12-22-scheduled-clean A7). Not on for release: it changes the promise
/// that Clean changes nothing until the person confirms, which the owner has to approve first.
enum ScheduledCleanSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.scheduledClean) }
}
