import Foundation

/// A tile's flag (SP95): RAM's red `↑ N MB` when it grew fast. It is shown only when it means something, so it has no quiet tone.
struct DenseFigure: Equatable, Sendable {
    enum Tone: Equatable, Sendable { case muted, bad, good }

    let text: String
    var tone = Tone.bad
    /// What VoiceOver reads, naming what the flag is (`up 150 MB in 5 minutes`); `nil` reads `text`.
    var spoken: String?
}

/// One tile of an `Others` grid (BL2): a mark, a name, the page's figure now at the right of it, the tag under the name and, only
/// when it means something, a flag (SP94, SP95).
struct DenseRow<ID: Hashable>: Identifiable {
    let id: ID
    let name: String
    var icon = StatsRowIcon.none
    /// The page's measure, which the sort and the totals read. `nil` is unread: sorted last, never zero.
    let value: Double?
    /// What `Now` shows; `nil` reads as unavailable.
    let valueText: String?
    /// RAM's `↑ N MB` flag; `nil` shows nothing.
    var second: DenseFigure?
    /// The words beside the name: `macOS` for a system app, a command-line tool's folder (CP4, SP85).
    var tag: String?
    /// Same-name processes folded into this tile (`×N`, SP86).
    var count = 1
    /// How long it has been above one core (`8 min`): the tile wears the warning outline and `⚠ N min` (CP2).
    var warning: String?

    var spoken: String {
        let name = count > 1 ? "\(self.name), \(count) processes" : self.name
        let second = warning.map { "above one core for \($0.replacingOccurrences(of: "min", with: "minutes"))" }
            ?? self.second.map { $0.spoken ?? $0.text }
        return [name, tag, valueText.map(CleanSizeMark.spoken(written:)) ?? "unavailable", second].compactMap { $0 }.joined(separator: ", ")
    }
}

/// How a grid sorts (SP18): by the page's measure, or by name. No search: that lives in the modal.
enum DenseSort: Hashable, Sendable {
    case measure, name
}

/// The rules of a grid, kept apart from its view so the checks can read them.
enum DenseRows {
    /// Largest first with unread last, or by name. Equal figures fall back to the name, so neighbours never swap between samples.
    static func sorted<ID>(_ rows: [DenseRow<ID>], by sort: DenseSort) -> [DenseRow<ID>] {
        rows.sorted { a, b in
            if sort == .measure, a.value != b.value {
                return (a.value ?? -.infinity) > (b.value ?? -.infinity)
            }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}
