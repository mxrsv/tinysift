
import Foundation

/// The labels under the lanes (mock `.taxis`): the span the lines draw, oldest first, in thirds, the last `Now`. A span the history does
/// not fill reads what it is, never the picked step's name.
enum LookOverviewAxis {
    static func labels(span: TimeInterval) -> [String] {
        let minutes = Int((span / 60).rounded())
        guard minutes >= 1 else { return [] }
        if minutes >= 120 {
            let hours = Int((span / 3600).rounded())
            return thirds(hours, first: "\(hours) h ago")
        }
        return thirds(minutes, first: "\(minutes) min ago")
    }

    /// `15 min ago, 10, 5, Now`; under three units only the two ends.
    private static func thirds(_ total: Int, first: String) -> [String] {
        guard total >= 3 else { return [first, "Now"] }
        let two = Int((Double(total) * 2 / 3).rounded()), one = Int((Double(total) / 3).rounded())
        return [first, "\(two)", "\(one)", "Now"]
    }
}

