import SwiftUI

/// A part of a verdict line: plain text in the secondary colour, or a subject or figure that stands out (the mock's `<b>`).
/// Lines are built from parts, never from markup, because app and repo names come from the Mac.
struct VerdictRun: Equatable, Sendable {
    let text: String
    let strong: Bool

    static func plain(_ text: String) -> VerdictRun { VerdictRun(text: text, strong: false) }
    static func strong(_ text: String) -> VerdictRun { VerdictRun(text: text, strong: true) }
}

/// One line of the verdict: `**Xcode** and **your agents** account for **63%** of the load.`
struct VerdictLine: Equatable, Sendable {
    let runs: [VerdictRun]

    init(_ runs: [VerdictRun]) { self.runs = runs }

    /// What VoiceOver reads.
    var spoken: String { runs.map(\.text).joined() }

    /// Strong runs in the text colour, the rest in the secondary colour; words regular, a strong run holding a figure in
    /// `strongWeight` (`StatsWeight`).
    func text(_ step: TypeScale.Step, strongWeight: Font.Weight = TypeScale.weight(.title)) -> Text {
        runs.reduce(Text(verbatim: "")) { sum, run in
            let weight = run.strong ? StatsWeight.of(run.text, figure: strongWeight) : .regular
            let part = Text(verbatim: run.text).font(.scaled(step, weight: weight))
            return sum + part.foregroundColor(run.strong ? Theme.text : Theme.Look.ink2)
        }
    }
}

/// A change line under a reading: `↑ 0.4 GB in 1 h` in the arrow's colour, or a quiet `no change in 1 h` without an arrow.
struct VerdictChange: Equatable, Sendable {
    let arrow: ChangeArrow?
    let text: String
}

/// A labelled reading on the figure's second line (RA1): `Swap 1.2 GB` with its change over the hour.
struct VerdictReading: Equatable, Sendable {
    let label: String
    let value: String
    var change: VerdictChange?
}

/// The word beside the figure in a chip (RA1): `Normal` neutral, `Warning` and `Critical` in their tone. The label is only spoken.
struct VerdictBadge: Equatable, Sendable {
    let label: String
    let word: String
    var severity: Severity = .normal
}

/// The verdict's right column: CPU's load, or nothing (RAM and Agents).
enum VerdictSide: Equatable, Sendable {
    case none
    /// CPU (CP1): the trend's arrow and word over `6.1 now · 4.8 over 15 min`.
    case load(LoadTrend, now: String, fifteen: String)
}

/// What a page's verdict says (BL1); the page computes it, `StatsVerdict` draws it.
struct VerdictContent: Equatable, Sendable {
    /// The lead total and the unit beside it: `38` `%`, `41.2` `of 64 GB`, `21` `live sessions`.
    let total: String
    let unit: String
    /// The headroom or count line under the total: `7 of 12 cores free`, `3 working · 17 idle · 1 ended`.
    let second: VerdictLine
    /// One sentence generated from the data. `nil` leaves its place empty (Agents without a run-out), never the frame (BL6).
    var sentence: VerdictLine?
    var side: VerdictSide = .none
    /// RAM (RA1): the pressure as a chip beside the total, and one small reading after the headroom line.
    var badge: VerdictBadge?
    var note: VerdictReading?

    /// The figure column holds more than the total and its line, so it takes its own width instead of the style's. CPU's badge (its
    /// `High load` pill) sits on the headroom line instead, inside the standard width, so a busy Mac does not stack the tile.
    var widensFigure: Bool { note != nil || (badge != nil && !badgeOnSecondLine) }
    var badgeOnSecondLine: Bool { side != .none }

    /// The whole tile as one VoiceOver element, arrows spoken as words.
    var spoken: String {
        var parts = ["\(total) \(unit)", second.spoken]
        if let sentence { parts.append(sentence.spoken) }
        if let badge { parts.append("\(badge.label) \(badge.word)") }
        if let note {
            let change = note.change.map { change in [change.arrow.map(\.spoken), change.text].compactMap { $0 }.joined(separator: " ") }
            parts.append([note.label, note.value, change].compactMap { $0 }.joined(separator: " "))
        }
        switch side {
        case .none: break
        case let .load(trend, now, fifteen): parts.append("\(trend.word), \(now) now, \(fifteen) over 15 minutes")
        }
        // A sentence brings its own full stop; the join adds one between parts.
        return parts.filter { !$0.isEmpty }.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }.joined(separator: ". ")
    }
}

/// The stats pages' type weights (owner, 2026-11-11): words take the regular weight, and only a figure is heavy.
enum StatsWeight {
    /// `figure` for a text that holds a number (`54%`, `7 of 12 cores free`), regular for words alone (`Mac is fine.`, `Xcode`).
    static func of(_ text: String, figure: Font.Weight) -> Font.Weight { text.contains(where: \.isNumber) ? figure : .regular }
}
