import Foundation

// Overview's logic (LV-O1, LV-O2, LV-B4, LV-C7; the
// Overview section and owner items 1, 8, 9, 10 and 36). Mock
// `nOverview`, `attention` and `cleanupOf`. Drawn by `LookOverviewContent`. A logic type: no view, so the native checks compile
// it.
//
// Public API
//   LookOverviewStatus.make       the toolbar's status after `Overview` (LV-B4): the first attention line, or what the page knows
//   LookOverviewAxis.labels       the time labels under the lanes, from the span the lines draw
//   LookOverviewFigure.split      a figure's number apart from its unit (`36` and `%`), as the lane draws it
//   LookCleanup.tickedRows          Cleanup's rows: Smart Clean's ticked categories, the biggest first, then `+N more` (owner item 8)

/// The page's status (LV-B4, owner items 1, 10 and 36). Attention comes first, in the app's own words; with nothing to report the page
/// says so, but only once the Mac has been read: before the first sample it says it is collecting, with no icon (`Nothing
/// needs you` there would be a claim the page cannot back).
enum LookOverviewStatus {
    static let nothing = "Nothing needs you"
    static let collecting = "Collecting data…"
    static let unavailable = "Readings unavailable"

    static func make(attention: LookAttention, phase: OverviewPhase) -> LookPageStatus {
        if attention.first != nil {
            let more = attention.more > 0 ? " · +\(attention.more) more" : ""
            return .severity(attention.severity, attention.text + more)
        }
        switch phase {
        case .connecting: return LookPageStatus(.none, collecting)
        case .unavailable: return LookPageStatus(.none, unavailable)
        case .ready: return LookPageStatus(.ok, nothing)
        }
    }
}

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

enum LookOverviewFigure {
    /// `36%` → `36` and `%`; `12.4 MB/s` → `12.4` and `MB/s`; a figure with no unit keeps it all.
    static func split(_ text: String) -> (number: String, unit: String?) {
        if text.hasSuffix("%") { return (String(text.dropLast()), "%") }
        guard let space = text.lastIndex(where: \.isWhitespace) else { return (text, nil) }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }
}

extension LookCleanup {
    /// The rows after the mock's rule (`cleanupOf`): the ticked categories, biggest first; more than four become the three biggest and
    /// one `+N more` row holding the rest, so the rows add up to the figure Smart Clean's round button carries (AGENTS.md: a Clean
    /// figure is what its control takes). Each row's figure is the card's own selected part, from the same pass as the button.
    static let tickedFit = 3
    static let moreID = "more"

    static func tickedRows(cards: [SmartCleanCard]) -> [Row] {
        let ticked = cards.enumerated().filter { $0.element.isSelected && $0.element.selectedBytes > 0 }
            .sorted { $0.element.selectedBytes != $1.element.selectedBytes ? $0.element.selectedBytes > $1.element.selectedBytes : $0.offset < $1.offset }
            .map(\.element)
        let shown = ticked.count > tickedFit + 1 ? Array(ticked.prefix(tickedFit)) : ticked
        // Mock `CAT_ICON` (index.html:912): each category its own symbol, as Smart Clean's table draws it.
        var rows = shown.map { Row(id: $0.id, name: $0.name, figure: $0.selected, symbol: SmartCleanGroupSymbol.of($0.id)) }
        let rest = ticked.dropFirst(shown.count)
        if !rest.isEmpty {
            // A bound in any hidden figure bounds their sum.
            let marks = rest.map(\.selected.mark)
            let mark: CleanSizeMark = marks.contains(.upTo) ? .upTo : marks.contains(.atLeast) ? .atLeast : .exact
            rows.append(Row(id: moreID, name: "+\(rest.count) more", figure: CleanFigure(bytes: rest.reduce(0) { $0 + $1.selectedBytes }, mark: mark),
                            symbol: "ellipsis"))
        }
        return rows
    }
}
