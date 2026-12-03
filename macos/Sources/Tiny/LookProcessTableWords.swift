import Foundation

/// The words around CPU's and Memory's processes table (UR-C3, UR-C4): the count and its noun in the table's name or its filter's
/// placeholder, and the Refresh tooltip with the list's age. Pure, so a check can read them.
enum LookProcessTableWords {
    /// `182 processes (by CPU)`; while the sample is not there yet, the plain `Processes (by CPU)`.
    static func title(by measure: String, count: Int?) -> String {
        guard let count else { return "Processes (by \(measure))" }
        return "\(ResourceFormat.processes(count)) (by \(measure))"
    }

    /// `Filter 182 processes`; `Filter processes` before the sample.
    static func prompt(count: Int?) -> String {
        guard let count else { return "Filter processes" }
        return "Filter \(ResourceFormat.processes(count))"
    }

    /// `Refresh (⌘R) · processes updated 12 s ago`; without a sample the tooltip names the key alone.
    static func refreshTip(sampledAt: Date?, now: Date) -> String {
        guard let sampledAt else { return "Refresh (⌘R)" }
        return "Refresh (⌘R) · processes updated \(age(max(0, now.timeIntervalSince(sampledAt))))"
    }

    /// `just now` under 5 s, then `12 s ago`, `3 min ago`, `2 h ago`.
    static func age(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<5: "just now"
        case ..<60: "\(Int(seconds)) s ago"
        case ..<3600: "\(Int(seconds / 60)) min ago"
        default: "\(Int(seconds / 3600)) h ago"
        }
    }
}
