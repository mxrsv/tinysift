import Foundation

/// The keyboard and VoiceOver rules of the new look's controls (NL-U50 to NL-U52): the arrow keys move within a tab strip, the range
/// control and a table's rows, as `StatsList` moves its rows; a step of a segmented control speaks its own name, and a dimmed one says it
/// is unavailable and when it opens. A logic type: the views call it and the checks read it.
enum LookKeyboard {
    /// Left or Right in a segmented control: the next step that can be picked in that direction from `current` (the focused step, else
    /// the picked one), dimmed steps skipped; nil at either end, where the key does nothing.
    static func step<ID: Hashable>(from current: ID?, in steps: [(id: ID, enabled: Bool)], forward: Bool) -> ID? {
        let open = steps.filter(\.enabled).map(\.id)
        guard let current, let index = steps.firstIndex(where: { $0.id == current }) else { return open.first }
        let ahead = forward ? Array(steps[(index + 1)...]) : Array(steps[..<index].reversed())
        return ahead.first(where: \.enabled)?.id
    }

    /// Up or Down in a table: the row next to the picked one among the rows shown, the first when none is picked or the pick is not
    /// shown; the ends hold (`StatsTable.neighbour`, the old lists' rule).
    static func row(from picked: String?, in shown: [String], down: Bool) -> String? {
        StatsTable.neighbour(of: picked, in: shown, movingDown: down)
    }

    /// What VoiceOver reads for a step: its own name, never the control's; a dimmed step adds `unavailable` and, as its hint, when it
    /// opens (`LookRange.opensAfter`).
    static func spoken(title: String, enabled: Bool, opens: String?) -> (label: String, hint: String?) {
        enabled ? (title, nil) : ("\(title), unavailable", opens ?? "Not available yet")
    }
}
