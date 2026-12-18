import SwiftUI

/// Look v2's shared blocks, part B (task 07, BM4): the stepped bar's parts and tones (LV-S3, LV-C5,
/// A5: the rows' tones come from the bar's own segments) and the ring hub's states (LV-S4; LV-L8 and A16: work that measures nothing,
/// a state that ended badly).
@MainActor enum LookV2BlocksTests {
    static func run() throws {
        try stepsGoLargestFirstInTheActionBlue()
        try pastTheLastStepTheSmallestPartsJoinOne()
        try theRestIsTrackAndCountsInTheWhole()
        try nothingDrawableIsDropped()
        try foldersTakeAHueEachThenIdle()
        try aRampTakesItsPartSteps()
        try theHubFollowsItsPhase()
        try theHubCountsAndFlagsWithoutAGauge()
        try theHubSpeaksEveryPhase()
        print(
            "PASS: 6 look v2 block checks (stepped bar order, grouping, rest, bad values, folder hues, ramp steps; ring hub phases, "
                + "counting and flagged phases, spoken values)")
    }

    private static let gigabyte = 1_000_000_000.0

    private static func parts(_ values: [(String, Double)]) -> [LookSteps.Part] { values.map { LookSteps.Part(name: $0.0, value: $0.1) } }

    private static func stepsGoLargestFirstInTheActionBlue() throws {
        let steps = LookSteps(parts: parts([("Logs", 1), ("Package Caches", 5), ("Homebrew", 3)]), tones: .action)
        try check(steps.segments.map(\.name) == ["Package Caches", "Homebrew", "Logs"], "largest first")
        try check(steps.segments.map(\.tone) == Array(Theme.Look.actionSteps.prefix(3)), "one action step each, in order")
        try check(steps.tone(of: "Logs") == Theme.Look.actionSteps[2], "a row reads its segment's tone")
        try check(steps.tone(of: "Downloads") == nil, "an unticked row has no tone: it stays neutral")
        let tied = LookSteps(parts: parts([("B", 2), ("A", 2)]), tones: .action)
        try check(tied.segments.map(\.name) == ["B", "A"], "a tie keeps the caller's order")
    }

    private static func pastTheLastStepTheSmallestPartsJoinOne() throws {
        let seven = parts([("a", 7), ("b", 6), ("c", 5), ("d", 4), ("e", 3), ("f", 2), ("g", 1)])
        let steps = LookSteps(parts: seven, tones: .action, more: { "\($0) more categories" })
        try check(steps.segments.count == Theme.Look.actionSteps.count, "as many segments as steps")
        try check(steps.segments.map(\.name) == ["a", "b", "c", "4 more categories"], "the three largest, then the rest as one")
        try check(steps.segments.last?.members == ["d", "e", "f", "g"] && steps.segments.last?.value == 10, "the grouped part sums its members")
        try check(steps.tone(of: "g") == Theme.Look.actionSteps.last, "a grouped row reads the last step")
        let four = LookSteps(parts: Array(seven.prefix(4)), tones: .action)
        try check(four.segments.map(\.name) == ["a", "b", "c", "d"], "four parts fill four steps, none grouped")
    }

    private static func theRestIsTrackAndCountsInTheWhole() throws {
        let steps = LookSteps(parts: parts([("a", 3 * gigabyte), ("b", 1 * gigabyte)]), tones: .action,
                              rest: LookSteps.Part(name: "Not selected", value: 4 * gigabyte))
        try check(steps.rest?.tone == Theme.Look.track && steps.rest?.isRest == true, "the unselected rest is the track")
        try check(steps.shown.map(\.name) == ["a", "b", "Not selected"], "the rest is drawn last")
        try check(steps.segments.first?.share == 0.375 && steps.rest?.share == 0.5, "shares are of the whole, the rest included")
        try check(steps.whole == 8 * gigabyte, "the whole is the parts and the rest")
        let none = LookSteps(parts: [], tones: .action, rest: LookSteps.Part(name: "Not selected", value: 2))
        try check(none.segments.isEmpty && none.shown.count == 1 && none.rest?.share == 1, "nothing ticked: the whole bar is the rest")
    }

    private static func nothingDrawableIsDropped() throws {
        let steps = LookSteps(parts: parts([("zero", 0), ("nan", .nan), ("negative", -3), ("infinite", .infinity), ("real", 2)]),
                              tones: .action, rest: LookSteps.Part(name: "rest", value: .nan))
        try check(steps.segments.map(\.name) == ["real"] && steps.rest == nil, "zero, negative and non-numbers draw nothing")
        try check(LookSteps(parts: [], tones: .action).isEmpty, "no parts and no rest: an empty bar")
        try check(LookSteps(parts: parts([("a", 1)]), tones: .steps([])).isEmpty, "no steps draw no parts")
    }

    private static func foldersTakeAHueEachThenIdle() throws {
        let steps = LookSteps(parts: parts((1...6).map { ("f\($0)", Double(10 - $0)) }), tones: .folders)
        let hues: [Theme.Look.Ramp] = [.cpu, .memory, .network, .storage]
        try check(steps.segments.count == 6, "every folder is its own part, never grouped")
        try check(Array(steps.segments.prefix(4).map(\.tone)) == hues.map { $0(.main) }, "the four largest take the four main tones")
        try check(steps.segments.dropFirst(4).allSatisfy { $0.tone == Theme.Look.idle }, "the rest are idle")
    }

    private static func aRampTakesItsPartSteps() throws {
        let steps = LookSteps(parts: parts([("Apps", 9.8), ("Agents", 1.6), ("Compressed", 1.2)]), tones: .ramp(.memory),
                              rest: LookSteps.Part(name: "macOS", value: 2), restTone: Theme.Look.idle)
        try check(steps.segments.map(\.tone) == [Theme.Look.Ramp.memory(.main), Theme.Look.Ramp.memory(.lightest), Theme.Look.Ramp.memory(.darkest)],
                  "a category's parts are its main tone, the lightest, then the darkest (mock PART)")
        try check(steps.rest?.tone == Theme.Look.idle, "the remainder takes the tone the caller names")
    }

    private static func theHubFollowsItsPhase() throws {
        typealias Phase = LookRingHub<LookRingSymbol>.Phase
        try check(Phase.idle.share == 0 && !Phase.idle.showsCheck, "idle: an empty ring and the mark")
        try check(Phase.scanning(0.4).share == 0.4 && Phase.scanning(0.4).tone == Theme.Look.ink2, "scanning fills in neutral ink")
        try check(Phase.cleaning(0.62).tone == Theme.Look.action, "cleaning fills in the action blue")
        try check(Phase.done(freed: true).share == 1 && Phase.done(freed: true).tone == Theme.Look.ok && Phase.done(freed: true).showsCheck,
                  "done: full, green, with a check")
        try check(Phase.done(freed: false).tone == Theme.Look.idle && Phase.done(freed: false).markTone == Theme.Look.ink3,
                  "done with nothing freed stays neutral")
        try check(Phase.cleaning(.nan).share == 0 && Phase.scanning(1.5).share == 1 && Phase.scanning(-1).share == 0,
                  "a share that is not a number or out of range is held to 0...1")
    }

    private static func theHubCountsAndFlagsWithoutAGauge() throws {
        typealias Phase = LookRingHub<LookRingSymbol>.Phase
        let counting = Phase.counting
        try check(counting.share == 0 && counting.turns, "counting fills nothing: its only arc is the one that turns")
        try check(counting.tone == Theme.Look.ink2 && counting.markTone == Theme.Look.ink && !counting.showsCheck,
                  "counting turns in neutral ink, the mark in ink, no check")
        for (flag, tone) in [(LookRingFlag.warning, Theme.Look.warning), (.critical, Theme.Look.critical)] {
            let flagged = Phase.flagged(flag)
            try check(flagged.share == 0 && !flagged.turns, "flagged \(flag): the track only, no arc")
            try check(flagged.markTone == tone && flagged.tone == tone, "flagged \(flag): the mark in its state colour")
            try check(!flagged.showsCheck, "flagged \(flag): the mark stays, no check")
        }
        let others: [Phase] = [.idle, .scanning(0.4), .cleaning(0.4), .done(freed: true), .done(freed: false), .flagged(.warning)]
        try check(others.allSatisfy { !$0.turns }, "only counting turns")
        try check(([.idle, .scanning(0.4), .cleaning(0.4), .counting, .flagged(.warning), .flagged(.critical)] as [Phase]).allSatisfy { !$0.showsCheck },
                  "only done draws the check")
    }

    private static func theHubSpeaksEveryPhase() throws {
        typealias Phase = LookRingHub<LookRingSymbol>.Phase
        let own: [(Phase, String)] = [
            (.idle, "Not scanned"), (.scanning(0.4), "Scanning, \(ResourceFormat.percent(40))"), (.cleaning(0.62), "Cleaning, \(ResourceFormat.percent(62))"),
            (.done(freed: true), "Done"), (.done(freed: false), "Done, nothing freed"), (.counting, "Scanning"),
            (.flagged(.warning), "Needs attention"), (.flagged(.critical), "Failed"),
        ]
        for (phase, words) in own {
            try check(phase.spoken == words && phase.value(nil) == words && phase.value("") == words,
                      "\(phase) says \"\(words)\" with no words, or empty words, from the caller")
        }
        try check(Phase.counting.value("18,420 checked") == "18,420 checked", "counting speaks the caller's count")
        try check(Phase.flagged(.warning).value("Some folders couldn't be read") == "Some folders couldn't be read",
                  "flagged speaks the caller's words")
        try check(!Phase.counting.spoken.contains("%") && !Phase.counting.value("18,420 checked").contains("%"),
                  "counting never says a percentage (A16)")
    }
}
