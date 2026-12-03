import Foundation

/// The Headroom rows' pure values (spec CR2–CR5, CS5): figure, caption and action per state, the bar on a shared scale, the ranking,
/// the round button's words and the report-only sentence. Sizes go through `CleanCopy.bytes`, so the expectations hold in any locale.
@MainActor enum CleanCardModelTests {
    private typealias Row = CleanRowModel
    private static let gb: UInt64 = 1_000_000_000
    private static let mb: UInt64 = 1_000_000

    private static func row(_ id: String, _ state: CleanUnitState = .notScanned, on screen: CleanCatalog.Screen = .developer) -> Row {
        Row(card: CleanCatalog.cards[screen]!.first { $0.id == id }!, screen: screen, state: state)
    }

    private static func results(_ id: String, _ bytes: UInt64, on screen: CleanCatalog.Screen = .developer, parts: [CleanBarPart]? = nil) -> Row {
        var model = row(id, .results, on: screen)
        model.bytes = bytes
        model.items = 1
        model.canClean = true
        model.parts = parts ?? [CleanBarPart(bytes: bytes, strength: .own)]
        return model
    }

    static func run() async throws {
        try figureSplitsValueUnitAndMark()
        try captionActionAndSpokenFollowTheState()
        try barSharesOneScaleAndSplitsByPart()
        try ranksByAmountAndHoldsWhileScanning()
        try roundButtonReadsScanStopCleanOrReview()
        try reportOnlyIsOneSentence()
        print("PASS: 6 CleanCardModel checks (figure, caption, action and spoken label per state, bar on one scale and by part, ranking, round button words, report-only sentence)")
    }

    private static func figureSplitsValueUnitAndMark() throws {
        let figure = CleanFigure(bytes: 9_830 * mb, mark: .atLeast)
        try check(figure.mark == .atLeast && figure.lead.isEmpty && figure.trail == "+" && "\(figure.value) \(figure.unit)" == CleanCopy.bytes(9_830 * mb),
                  "value and unit are the formatted size split at the last space; a floor draws a + after them")
        try check(CleanFigure(bytes: 26_700 * mb).lead.isEmpty && CleanFigure(bytes: 26_700 * mb).trail.isEmpty, "a measured size has no mark")
        let ceiling = CleanFigure(bytes: 2 * gb, mark: .upTo), estimate = CleanFigure(bytes: 2 * gb, mark: .both)
        try check(ceiling.lead == "up to" && ceiling.trail.isEmpty && estimate.lead == "about" && estimate.trail.isEmpty,
                  "a ceiling and an estimate draw their words before the value")
        try check(figure.text == CleanCopy.bytes(9_830 * mb) + "+" && ceiling.text == "up to " + CleanCopy.bytes(2 * gb)
                  && estimate.text == "about " + CleanCopy.bytes(2 * gb) && CleanFigure(bytes: 2 * gb).text == CleanCopy.bytes(2 * gb),
                  "the parts written as one string: exact, at least, up to, both")
        let sized = "3,42 GB"
        try check(CleanSizeMark.exact.write(sized) == "3,42 GB" && CleanSizeMark.atLeast.write(sized) == "3,42 GB+"
                  && CleanSizeMark.upTo.write(sized) == "up to 3,42 GB" && CleanSizeMark.both.write(sized) == "about 3,42 GB",
                  "A2: a formatted figure written for exact, at least, up to and both")
        let real = CleanCopy.bytes(3_420 * mb)
        let written = [CleanSizeMark.exact, .atLeast, .upTo, .both].map { CleanFigure(bytes: 3_420 * mb, mark: $0).text }
        try check(written == [real, real + "+", "up to " + real, "about " + real],
                  "A2: one real figure written as exact, at least, up to and both: \(written)")
        let drawn = [CleanSizeMark.atLeast, .upTo, .both].map { CleanFigure(bytes: 3_420 * mb, mark: $0) }.map { "\($0.lead)|\($0.value)|\($0.unit)|\($0.trail)" }
        let parts = CleanCopy.byteParts(3_420 * mb)
        try check(drawn == ["|\(parts.number)|\(parts.unit)|+", "up to|\(parts.number)|\(parts.unit)|", "about|\(parts.number)|\(parts.unit)|"],
                  "A2: the same figure in parts: a floor's + after the unit, a ceiling's and an estimate's words before the value: \(drawn)")
        try check(CleanSizeMark.floor(true) == .atLeast && CleanSizeMark.floor(false) == .exact, "a partial total is a floor")
        try check(CleanSizeMark.exact.spokenLead.isEmpty && CleanSizeMark.atLeast.spokenLead == "at least" && CleanSizeMark.upTo.spokenLead == "up to"
                  && CleanSizeMark.both.spokenLead == "incomplete estimate", "SM6: VoiceOver says what it said")
        try check(CleanSizeMark.spoken(written: figure.text) == "at least " + CleanCopy.bytes(9_830 * mb)
                  && CleanSizeMark.spoken(written: ceiling.text) == ceiling.text && CleanSizeMark.spoken(written: "1,2 GB") == "1,2 GB",
                  "a figure a model only wrote is spoken in words: a trailing + is \"at least\"")
        try check(CleanFigure(bytes: 0).value == "0" && CleanFigure(bytes: 0).unit == "KB", "nothing reads 0 KB, not 0 bytes")
        try check(CleanFigure.amount(0, mark: .exact) == "0 KB" && CleanFigure.amount(2 * gb, mark: .upTo) == "up to " + CleanCopy.bytes(2 * gb)
                  && CleanFigure.amount(2 * gb, mark: .atLeast) == CleanCopy.bytes(2 * gb) + "+"
                  && CleanFigure.amount(2 * gb, mark: .both) == "about " + CleanCopy.bytes(2 * gb),
                  "amount writes the mark: up to and about before, a + after")
        try check(figure.spoken.hasPrefix("at least ")
                  && CleanFigure(bytes: 1, mark: .upTo).spoken.hasPrefix("up to ") && !CleanFigure(bytes: 1).spoken.hasPrefix(" "), "the mark is spoken in words")
        var totals = CleanScopeTotals(bytes: 5)
        try check(totals.mark == .exact, "a measured total has no mark")
        totals.lostOverlap = true
        try check(totals.mark == .exact, "HC30: overlap counted once leaves the unique total exact, no mark")
        totals.isFloor = true
        try check(totals.mark == .atLeast, "a floor is marked")
        try check(CleanScopeTotals(bytes: 0, pruneBytes: 7).mark == .upTo && CleanScopeTotals(bytes: 1, pruneBytes: 7).mark == .exact,
                  "only a pruned cache left is an upper bound")
    }

    /// CR4: one caption and one action per state; the consequence pill never changes with the state, and there is no out-of-date state.
    private static func captionActionAndSpokenFollowTheState() throws {
        let catalogue = row("pkg").caption
        let pill = row("pkg").pill
        for state in [CleanUnitState.notScanned, .scanning, .waiting, .results, .nothingFound, .noPermission, .skipped, .failed, .reportOnly] {
            try check(row("pkg", state).pill == pill, "the pill is the consequence in every state, never a scan state: \(state)")
        }
        try check(row("pkg").action == .scan && row("pkg").captionText == catalogue, "not scanned: its Scan and the catalogue's caption")
        try check(row("pkg", .scanning).action == nil && row("pkg", .waiting).action == nil, "scanning and waiting have no control")
        try check(row("pkg", .nothingFound).captionText == "Nothing to clean" && row("pkg", .nothingFound).action == nil
                  && row("pkg", .nothingFound).figure == CleanFigure(bytes: 0), "nothing found: said once, 0 KB, no control")
        var skipped = row("ed", .skipped)
        (skipped.skippedApp, skipped.skippedCount) = ("VS Code", 1)
        try check(skipped.captionText == "Skipped while VS Code is open" && skipped.action == .scanAgain, "skipped: names the app, Scan again")
        var failed = row("android-sdk", .failed)
        failed.failureReason = "sdkmanager crashed"
        try check(failed.captionText == "Sdkmanager crashed." && failed.action == .scanAgain, "failed: core's reason as a sentence, Scan again: \(failed.captionText)")
        try check(Row.failure("  ") == "TinySift could not scan this." && Row.failure("done.") == "Done.", "a failure reads as one sentence and is never empty")
        try check(row("android-sdk", .noPermission).captionText == "Needs permission to read this folder" && row("android-sdk", .noPermission).action == .allowAccess,
                  "no permission: Allow access…")
        var partial = results("pkg", 5 * gb)
        partial.skippedCount = 1
        partial.skippedApp = "Safari"
        try check(partial.state == .results && partial.captionText == "Skipped while Safari is open" && partial.action == .reviewAndClean,
                  "a row with results keeps Review and Clean and says what was left out")
        var cleaned = results("out", 0)
        cleaned.badge = .deleted
        try check(cleaned.isDim && cleaned.action == nil && cleaned.bar(scale: 10 * gb).isEmpty && cleaned.spoken.contains("Deleted"), "cleaned: dimmed, badge where the size was, no control, no bar (CS5)")
        let big = results("pkg", 13_690 * mb)
        try check(big.spoken.contains(CleanFigure(bytes: 13_690 * mb).spoken) && big.spoken.contains(big.pill) && row("pkg", .scanning).spoken.contains("Scanning")
                  && row("pkg", .waiting).spoken.contains("Waiting"), "the spoken label has the name, consequence, amount or state, and caption")
    }

    /// CR2: bars share one scale; a row keeps a sliver; Xcode & Simulators splits by part.
    private static func barSharesOneScaleAndSplitsByPart() throws {
        let rows = [results("xc", 20 * gb), results("pkg", 10 * gb, parts: [CleanBarPart(bytes: 10 * gb, strength: .full)]), results("android-sdk", 1)]
        let scale = Row.scale(of: rows)
        try check(scale == 20 * gb, "the scale is the largest amount")
        try check(rows[0].bar(scale: scale).map(\.fraction) == [1] && abs((rows[1].bar(scale: scale).first?.fraction ?? 0) - 0.5) < 1e-9, "full width for the largest, half for half")
        try check(rows[2].bar(scale: scale).first?.fraction == Row.barMinimum, "a row with something to show keeps a sliver")
        try check(rows[1].bar(scale: scale).first?.strength == .full && rows[0].bar(scale: scale).first?.strength == .own, "full tone only where the round button also removes it")
        let split = results("xc", 19 * gb, parts: [CleanBarPart(bytes: 8 * gb, strength: .full), CleanBarPart(bytes: 6 * gb, strength: .own),
                                                    CleanBarPart(bytes: 0, strength: .own), CleanBarPart(bytes: 5 * gb, strength: .own)])
        let segments = split.bar(scale: 19 * gb)
        try check(segments.count == 3 && abs(segments.reduce(0) { $0 + $1.fraction } - 1) < 1e-9 && segments.first?.strength == .full && Row.splitByPart == ["xc"],
                  "Xcode & Simulators: one segment per part, zero parts left out, the whole bar equal to the row: \(segments)")
        try check(row("pkg").bar(scale: scale).isEmpty && row("pkg", .scanning).bar(scale: scale).isEmpty, "no results, no bar")
        var cleaned = results("out", 50 * gb)
        cleaned.badge = .inTheTrash
        try check(Row.scale(of: [cleaned, results("pkg", 3 * gb)]) == 3 * gb, "a cleaned row does not set the scale")
    }

    /// CR2: largest first after a scan; before, the table's order; nothing moves while one runs.
    private static func ranksByAmountAndHoldsWhileScanning() throws {
        let catalogue = (CleanCatalog.cards[.developer] ?? []).map(\.id)
        let cards = catalogue.map { row($0) }
        try check(Row.ordered(cards, scanning: false).map(\.id) == catalogue, "before a scan: the table's order")
        let scanned = [row("pkg"), results("out", 2 * gb), results("ed", 9 * gb), row("xc", .waiting), results("ai", 9 * gb), row("android-sdk", .failed), row("docker")]
        let order = Row.ordered(scanned, scanning: false).map(\.id)
        try check(order == ["ed", "ai", "out", "pkg", "xc", "android-sdk", "docker"], "by amount, ties in table order, the rest after them in table order: \(order)")
        try check(Row.ordered(scanned, scanning: true, previous: order).map(\.id) == order, "while it runs: the order the rows had")
        try check(Row.ordered(scanned, scanning: true).map(\.id) == scanned.map(\.id), "with no earlier order: as given")
        var after = scanned
        after[0] = results("pkg", 30 * gb)
        try check(Row.ordered(after, scanning: true, previous: order).map(\.id) == order && Row.ordered(after, scanning: false).first?.id == "pkg",
                  "a result arriving mid-scan moves nothing until the scan ends")
    }

    /// CR5: Scan, Stop, Clean with the amount, Review on a screen with nothing in the round button's scope, never disabled except while a run is under way.
    private static func roundButtonReadsScanStopCleanOrReview() throws {
        func make(_ rows: [Row], scanning: Bool = false, cleaning: Bool = false, bytes: UInt64 = 0, mark: CleanSizeMark = .exact, items: Int = 0) -> CleanRoundModel {
            CleanRoundModel.make(scanning: scanning, cleaning: cleaning, rows: rows, roundBytes: bytes, roundMark: mark, roundItems: items)
        }
        let unscanned = (CleanCatalog.cards[.developer] ?? []).map { row($0.id) }
        try check(make(unscanned).intent == .scan && make(unscanned).title == "Scan" && make(unscanned).isEnabled, "nothing scanned: Scan")
        try check(make(unscanned, scanning: true).intent == .stop && make(unscanned, scanning: true).title == "Stop", "while scanning: Stop")
        let scanned = [results("pkg", 13 * gb), results("out", 9 * gb), row("ai")]
        let clean = make(scanned, bytes: 25 * gb, items: 4)
        try check(clean.intent == .clean && clean.title == "Clean" && clean.detail == CleanCopy.bytes(25 * gb) && clean.accessibility.hasPrefix("Clean "), "results: Clean and the round button's amount: \(clean)")
        try check(make(scanned, bytes: 25 * gb, mark: .atLeast, items: 4).detail == CleanCopy.bytes(25 * gb) + "+", "a floor says so on the button")
        let files = [results("trash", 16 * gb, on: .filesTrash), results("downloads-old", 3 * gb, on: .filesTrash), row("mail-attachments", .nothingFound, on: .filesTrash)]
        try check(make(files).intent == .review(rowID: "trash") && make(files).title == "Review" && make(files).isEnabled,
                  "Files & Trash: nothing in CS1, so Review, on the largest row: \(make(files))")
        let empty = [row("pkg", .nothingFound), row("out", .nothingFound)]
        try check(make(empty).intent == .scan, "scanned and nothing found anywhere: Scan again, never a dead button")
        try check(make(scanned, cleaning: true, bytes: 25 * gb, items: 4).intent == .cleaning && !make(scanned, cleaning: true, items: 4).isEnabled, "only a run in progress disables it")
    }

    /// CR3: report-only is one sentence at the end, not a row.
    private static func reportOnlyIsOneSentence() throws {
        let docker = CleanReportLine(name: "Docker", caption: "Images and build cache", bytes: 22_400 * mb, mark: .exact, revealPath: "/Users/alice/Library/Containers/com.docker.docker")
        try check(docker.text == "Docker holds \(CleanCopy.bytes(22_400 * mb)) in images and build cache. Report only.", "the mock's sentence: \(docker.text)")
        let floor = CleanReportLine(name: "Docker", caption: "Images and build cache", bytes: mb, mark: .atLeast, revealPath: nil)
        try check(floor.text.contains(CleanCopy.bytes(mb) + "+"), "a floor keeps its mark")
        try check(CleanReportLine.names["docker"] == "Docker", "the sentence names the tool, not the card's title")
    }
}
