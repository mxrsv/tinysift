import Foundation
import TinyEngine

/// The Overview page in look v2 (task 08; LV-O1, LV-O2, LV-B4;
/// owner items 1, 8, 10 and 36): the status after `Overview` names the first attention line
/// and says it is collecting before the first sample, the lanes' axis reads the span the lines draw, a lane's figure is drawn apart
/// from its unit, and Cleanup's rows are Smart Clean's ticked categories and add up to the figure the round button carries.
@MainActor enum LookOverviewStatusTests {
    static func run() throws {
        try theStatusNamesWhatThePageKnows()
        try theAxisReadsTheSpanDrawn()
        try aFigureIsSplitFromItsUnit()
        try cleanupRowsAreTheTickedCategories()
        print("PASS: 4 look v2 Overview checks (status in the app's words, axis from the drawn span, figure apart from its unit, Cleanup rows = ticked categories that add up)")
    }

    private static func line(_ severity: Severity, _ subject: String, _ fact: String) -> AttentionLine {
        AttentionLine(mark: .severity(severity), subject: subject, fact: fact, action: .openCPU)
    }

    private static func theStatusNamesWhatThePageKnows() throws {
        let calm = LookOverviewStatus.make(attention: LookAttention([]), phase: .ready)
        try check(calm == LookPageStatus(.ok, "Nothing needs you"), "a read Mac with nothing to report says so, with the check")
        let one = LookOverviewStatus.make(attention: LookAttention([line(.warning, "CPU", "High load")]), phase: .ready)
        try check(one == LookPageStatus(.warning, "CPU high load"), "the first attention line, in the app's words: \(one.text)")
        let many = LookOverviewStatus.make(attention: LookAttention([line(.critical, "Startup disk", "Almost full"), line(.warning, "CPU", "High load"),
                                                                       line(.warning, "Memory", "Pressure warning")]), phase: .ready)
        try check(many.mark == .critical && many.text == "Startup disk almost full · +2 more", "the worst line first, then how many more: \(many.text)")
        // Owner item 10: before the first sample the page claims nothing.
        let collecting = LookOverviewStatus.make(attention: LookAttention([]), phase: .connecting)
        try check(collecting == LookPageStatus(.none, "Collecting data…") && collecting.mark.symbol == nil, "before the first sample: collecting, no icon")
        let failed = LookOverviewStatus.make(attention: LookAttention([]), phase: .unavailable)
        try check(failed == LookPageStatus(.none, "Readings unavailable"), "a failed first read does not say all is well")
        // A line the page can already back (a full disk is read before the first sample) still shows.
        let early = LookOverviewStatus.make(attention: LookAttention([line(.critical, "Startup disk", "Almost full")]), phase: .connecting)
        try check(early.mark == .critical, "attention is shown even before the first sample")
    }

    private static func theAxisReadsTheSpanDrawn() throws {
        try check(LookOverviewAxis.labels(span: 15 * 60) == ["15 min ago", "10", "5", "Now"], "15 minutes: the mock's labels")
        try check(LookOverviewAxis.labels(span: 3 * 60) == ["3 min ago", "2", "1", "Now"], "a history of 3 minutes reads 3, not the picked step")
        try check(LookOverviewAxis.labels(span: 2 * 60) == ["2 min ago", "Now"], "under three units only the ends")
        try check(LookOverviewAxis.labels(span: 6 * 3600) == ["6 h ago", "4", "2", "Now"], "six hours reads in hours")
        try check(LookOverviewAxis.labels(span: 20).isEmpty, "under a minute draws no labels")
    }

    private static func aFigureIsSplitFromItsUnit() throws {
        let percent = LookOverviewFigure.split("36%")
        try check(percent.number == "36" && percent.unit == "%", "a percent")
        let rate = LookOverviewFigure.split("12.4 MB/s")
        try check(rate.number == "12.4" && rate.unit == "MB/s", "a rate")
        let wide = LookOverviewFigure.split("987,6\u{00A0}MB/s")
        try check(wide.number == "987,6" && wide.unit == "MB/s", "a no-break space splits too")
        let bare = LookOverviewFigure.split("—")
        try check(bare.number == "—" && bare.unit == nil, "a figure with no unit stays whole")
    }

    private static func card(_ id: String, _ bytes: UInt64, selected: UInt64? = nil, mark: SmartCleanCard.Mark = .on) -> SmartCleanCard {
        SmartCleanCard(id: id, name: id, family: CleanCatalog.Screen.allCases[0], categoryIDs: [id],
                       available: CleanFigure(bytes: bytes), availableBytes: bytes,
                       selected: CleanFigure(bytes: mark == .off ? 0 : selected ?? bytes), selectedBytes: mark == .off ? 0 : selected ?? bytes, mark: mark)
    }

    private static func cleanupRowsAreTheTickedCategories() throws {
        let gb: UInt64 = 1_000_000_000
        // Four ticked and one not: the four are all shown, the biggest first, and the unticked one is not a row.
        let four = [card("a", 5 * gb), card("b", 4 * gb, mark: .off), card("c", 3 * gb), card("d", 2 * gb), card("e", 1 * gb)]
        let rows = LookCleanup.tickedRows(cards: four)
        try check(rows.map(\.id) == ["a", "c", "d", "e"], "ticked rows only, biggest first: \(rows.map(\.id))")
        // Five ticked: the three biggest and one `+2 more` holding the rest.
        let five = [card("a", 5 * gb), card("b", 4 * gb), card("c", 3 * gb), card("d", 2 * gb), card("e", 1 * gb)]
        let split = LookCleanup.tickedRows(cards: five)
        try check(split.map(\.id) == ["a", "b", "c", LookCleanup.moreID], "more than four: three rows and one more row: \(split.map(\.id))")
        try check(split.last?.name == "+2 more" && split.last?.figure == CleanFigure(bytes: 3 * gb), "`+2 more` carries the sum of the rest")
        // The rows add up to the selected cards' figures, the sum the round button shows.
        let shownBytes = five.prefix(3).reduce(0) { $0 + $1.selectedBytes } + (five.dropFirst(3).reduce(0) { $0 + $1.selectedBytes })
        try check(shownBytes == 15 * gb, "the five add up to 15 GB")
        // A part-ticked card is the ticked part, not the whole card.
        let part = LookCleanup.tickedRows(cards: [card("p", 9 * gb, selected: 3 * gb, mark: .mixed), card("q", 2 * gb)])
        try check(part.first?.id == "p" && part.first?.figure == CleanFigure(bytes: 3 * gb) && part.last?.id == "q", "a part-ticked card reads the part Clean takes, ranked by it")
        // A bound in a hidden figure bounds their sum.
        let atLeast = SmartCleanCard(id: "x", name: "x", family: CleanCatalog.Screen.allCases[0], categoryIDs: ["x"], available: CleanFigure(bytes: gb),
                                     availableBytes: gb, selected: CleanFigure(bytes: gb, mark: .atLeast), selectedBytes: gb, mark: .on)
        let bounded = LookCleanup.tickedRows(cards: [card("a", 9 * gb), card("b", 8 * gb), card("c", 7 * gb), card("d", 6 * gb), atLeast])
        try check(bounded.last?.figure.mark == .atLeast && bounded.last?.figure.text == CleanFigure(bytes: 7 * gb, mark: .atLeast).text,
                  "the sum of hidden figures keeps their bound: \(bounded.last?.figure.text ?? "")")
        try check(LookCleanup.tickedRows(cards: [card("a", gb, mark: .off)]).isEmpty, "nothing ticked: no rows")
    }
}
