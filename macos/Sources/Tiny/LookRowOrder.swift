import Foundation

/// The order a new-look table shows (NL-F59). Rows rank by the figure they show, largest first, so the sorted column always reads in
/// order and a row that was not there at an earlier read takes its place by its figure; rows that read the same figure keep a fixed order
/// by name. The order changes only when the list is read again (every 25 s, NL-F58). While the pointer is inside the table, a row has
/// keyboard focus or the table's `⋯` menu is open, the order the table showed holds, and figures and bars still update; it catches up
/// once the hold ends (`LookRowHold`). A logic type: the view keeps the hold.
enum LookRowOrder {
    /// `rows` largest figure first (`LookTableRow.rankKey`); equal figures by name, then id; an unread figure (-1) last.
    static func ranked(_ rows: [LookTableRow]) -> [LookTableRow] {
        rows.sorted { first, second in
            if first.rankKey != second.rankKey { return first.rankKey > second.rankKey }
            let byName = first.name.localizedStandardCompare(second.name)
            return byName == .orderedSame ? first.id < second.id : byName == .orderedAscending
        }
    }

    /// `ranked` in the order the table shows: `held` (the ids shown when the hold began) while there is one, with rows that left
    /// dropped and rows that entered after them in ranked order; `ranked` itself without a hold.
    static func shown(_ ranked: [String], held: [String]?) -> [String] {
        guard let held else { return ranked }
        let present = Set(ranked)
        let kept = held.filter(present.contains)
        let keptSet = Set(kept)
        return kept + ranked.filter { !keptSet.contains($0) }
    }

    /// The rows a table draws, in the order `hold` shows for `sorted` (the table's rows in its sort, now), each with its figures as
    /// read now: a hold keeps places, never values.
    static func shown(_ sorted: [LookTableRow], hold: LookRowHold) -> [LookTableRow] {
        let byID = Dictionary(sorted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return hold.shown(sorted.map(\.id)).compactMap { byID[$0] }
    }
}

/// What holds a table's order (NL-F59, AC-G4; the mock's live mode): the pointer inside the table, keyboard focus on one of its rows, or
/// its `⋯` menu open. The order shown when the first of them began holds until the last ends. A row that leaves goes from its place and
/// the rows under it close up; a row that arrives joins at the end until the hold ends. A pick names an app (its PID and start time, or
/// its bundle), never a place, so a row that leaves or moves never passes the pick to another app. A sort or a tab the user picks shows
/// at once and holds from there. A logic type: the checks drive it as the view does.
struct LookRowHold: Equatable {
    enum Reason: Hashable { case pointer, focus, menu }

    private(set) var reasons: Set<Reason> = []
    /// The ids in the order shown when the hold began; nil while nothing holds.
    private(set) var order: [String]?
    /// The row drawn as picked when the hold began with nothing picked (the first row, as the mock draws it): it stays on that app.
    private(set) var firstPick: String?

    var isHolding: Bool { order != nil }

    /// `reason` begins; `shown` is the order on screen now. The first reason takes the order; later ones only join it.
    func adding(_ reason: Reason, shown: [String]) -> LookRowHold {
        guard let order else { return LookRowHold(reasons: [reason], order: shown, firstPick: shown.first) }
        return LookRowHold(reasons: reasons.union([reason]), order: order, firstPick: firstPick)
    }

    /// `reason` ends; with the last one the order catches up.
    func removing(_ reason: Reason) -> LookRowHold {
        guard reasons.contains(reason) else { return self }
        let left = reasons.subtracting([reason])
        return left.isEmpty ? LookRowHold() : LookRowHold(reasons: left, order: order, firstPick: firstPick)
    }

    /// The user picked a sort or a tab: `sorted` (the rows in that sort, now) shows at once and holds from there while the hold lasts.
    func retaking(_ sorted: [String]) -> LookRowHold {
        guard isHolding else { return self }
        return LookRowHold(reasons: reasons, order: sorted, firstPick: sorted.first)
    }

    /// The order the table shows for `sorted` (its rows in its sort, now).
    func shown(_ sorted: [String]) -> [String] { LookRowOrder.shown(sorted, held: order) }

    /// The row drawn as picked in `shown`: the picked app while it is listed. With nothing picked, the first row, or under a hold the
    /// row that was first when it began. A pick whose app has left (or sits under another tab) picks nothing, held or not, and while a
    /// detail panel is open only the panel's own row is ever drawn picked: no pick drawn is better than a pick on another app, which the
    /// `⋯` would then act on (NL-F38, NL-F89).
    func picked(_ selected: String?, in shown: [String], panelOpen: Bool = false) -> String? {
        if let selected { return shown.contains(selected) ? selected : nil }
        if panelOpen { return nil }
        guard isHolding else { return shown.first }
        guard let firstPick, shown.contains(firstPick) else { return nil }
        return firstPick
    }

    /// The rows whose keyboard tint shows changed to `focused`. A row reports its own change, so moving from row to row can report the
    /// row losing focus before the one gaining it: an empty set ends the focus reason only once `settled` (the next run loop turn, when
    /// both have reported), so the order never drops and re-takes the live one between the two.
    func focusing(_ focused: Set<String>, settled: Bool, shown: [String]) -> LookRowHold {
        if !focused.isEmpty { return adding(.focus, shown: shown) }
        return settled ? removing(.focus) : self
    }

    /// The window stopped reading the pointer: the app resigned active, the window stopped being key or went off screen. `onHover`
    /// may never report the exit then (Reveal in Finder, Cmd-Tab, Cmd-H), so the pointer's reason ends here instead; focus and an open
    /// menu keep theirs.
    func windowLetGo() -> LookRowHold { removing(.pointer) }

    /// Whether the pointer can hold a table now: the window on screen and the app active, as the live dot's breath asks.
    static func pointerCounts(visible: Bool, active: Bool) -> Bool { visible && active }
}
