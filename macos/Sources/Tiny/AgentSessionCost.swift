import Foundation
import TinyEngine

/// A session's cost: the cumulative CPU time core reads for the root and everything it started (
/// DA9, AG4, PO3). Unlike the live CPU percent it keeps growing after a process exits, so an ended session keeps its last figure.
extension AgentSession {
    private static let nanosecondsPerSecond = 1_000_000_000.0

    /// Sum of the members whose time was read; `nil` when none was, or the sum overflows. A refused member adds nothing, which
    /// `cpuTimeIsPartial` says, as a partial CPU or memory total says it.
    var cpuTimeNs: UInt64? {
        var total: UInt64?
        for time in members.compactMap(\.cpuTimeNs) {
            let addition = (total ?? 0).addingReportingOverflow(time)
            if addition.overflow { return nil }
            total = addition.partialValue
        }
        return total
    }

    var cpuTimeIsPartial: Bool { cpuTimeNs != nil && members.contains { $0.cpuTimeNs == nil } }

    var cpuSeconds: Double? { cpuTimeNs.map { Double($0) / Self.nanosecondsPerSecond } }
}

extension AgentSession {
    private static let secondsPerMinute = 60.0
    /// Below this many CPU-minutes a figure keeps its tenth: `0.4 CPU-min`, `9 CPU-min`, `38 CPU-min`.
    private static let tenthsBelow = 10.0

    /// `38 CPU-min`; `38 CPU-min+` when some of the session's processes could not be read, and unavailable (never zero) when none could.
    static func costText(seconds: Double?, partial: Bool) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return PopoverReadings.unavailable }
        let minutes = seconds / secondsPerMinute
        let figure = minutes < tenthsBelow ? ResourceFormat.decimal(minutes, digits: minutes.rounded() == minutes ? 0 : 1)
            : String(Int(minutes.rounded()))
        return CleanSizeMark.floor(partial).write(figure + " CPU-min")
    }

    var costText: String { Self.costText(seconds: cpuSeconds, partial: cpuTimeIsPartial) }
}
