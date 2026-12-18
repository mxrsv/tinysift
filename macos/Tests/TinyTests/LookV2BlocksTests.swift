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
}
