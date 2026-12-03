import AppKit
import SwiftUI

/// The stats pages' change rules (BL5) and the verdict's words (BL1): an arrow takes its colour from what the change means
/// for that reading, the load trend has a steady band, and the verdict reads as one line with arrows spoken as words.
@MainActor enum ChangeArrowTests {
    static func run() throws {
        try arrowsTakeTheirMeaningFromTheReading()
        try steadyAndUnreadDrawNoArrow()
        try loadTrendHasASteadyBand()
        try changeColoursMeetContrast()
        try verdictSpeaksArrowsAsWords()
        print("PASS: 5 change arrow and verdict checks (meaning per reading, steady, load trend band, contrast, spoken verdict)")
    }

    private static func arrowsTakeTheirMeaningFromTheReading() throws {
        try check(ChangeArrow(.cpuLoad, .rising).color == Theme.Look.critical, "rising CPU load is red")
        try check(ChangeArrow(.cpuLoad, .falling).color == Theme.Look.ok, "easing CPU load is green")
        try check(ChangeArrow(.diskFree, .falling).color == Theme.Look.critical, "falling free space is red")
        try check(ChangeArrow(.diskFree, .rising).color == Theme.Look.ok, "growing free space is green")
        try check(ChangeArrow(.swap, .rising).meaning == .bad, "rising swap is red")
        try check(ChangeArrow(.memory, .rising).meaning == .bad && ChangeArrow(.memory, .falling).meaning == .good,
                  "growing memory is red, shrinking memory green")
        try check(ChangeArrow(.network, .rising).color == Theme.Look.ink2 && ChangeArrow(.network, .falling).meaning == .neutral,
                  "network's arrows only name a direction")
        try check(ChangeArrow(.diskFree, delta: -3.2).symbol == "↓" && ChangeArrow(.diskFree, delta: 3.2).symbol == "↑", "the arrow follows the sign")
        try check(ChangeArrow(.cpuLoad, .rising).spoken == "rising" && ChangeArrow(.diskFree, .falling).spoken == "falling",
                  "an arrow is spoken as a word, so colour is never the only signal")
    }

    private static func steadyAndUnreadDrawNoArrow() throws {
        for delta in [0, Double.nan, Double.infinity] {
            let arrow = ChangeArrow(.swap, delta: delta)
            try check(arrow.direction == .steady && arrow.symbol.isEmpty && arrow.meaning == .neutral, "\(delta) draws no arrow and no colour")
        }
    }

    private static func loadTrendHasASteadyBand() throws {
        try check(LoadTrend(one: 6.1, fifteen: 4.8) == .rising, "the 1-minute load above the 15-minute band is rising")
        try check(LoadTrend(one: 4.0, fifteen: 6.0) == .easing, "below it is easing")
        try check(LoadTrend(one: 5.0, fifteen: 4.8) == .steady, "within 10% of the 15-minute load is steady")
        try check(LoadTrend(one: 0, fifteen: 0) == .steady, "an idle Mac is steady")
        try check(LoadTrend(one: .nan, fifteen: 4.8) == nil && LoadTrend(one: 1, fifteen: -1) == nil, "an unreadable load has no trend")
        try check(LoadTrend.rising.arrow.meaning == .bad && LoadTrend.easing.arrow.meaning == .good, "rising load is red, easing green")
        try check(LoadTrend.steady.arrow.symbol.isEmpty && LoadTrend.steady.word == "Load steady", "steady has a word and no arrow")
    }

    private static func changeColoursMeetContrast() throws {
        let good = Theme.changeGoodHex, bad = Theme.changeBadHex
        try check(Theme.contrast(NSColor(hex: good.dark), Theme.tileDark) >= 4.5, "green text on a dark tile")
        try check(Theme.contrast(NSColor(hex: good.light), Theme.tileLight) >= 4.5, "green text on a light tile")
        try check(Theme.contrast(NSColor(hex: bad.dark), Theme.tileDark) >= 4.5, "red text on a dark tile")
        try check(Theme.contrast(NSColor(hex: bad.light), Theme.tileLight) >= 4.5, "red text on a light tile")
        // An `Others` tile's soft fill and its hover over a light card (white under 5% and 6% black).
        for fill: UInt32 in [0xF2F2F2, 0xF0F0F0] {
            try check(Theme.contrast(NSColor(hex: good.light), NSColor(hex: fill)) >= 4.5 && Theme.contrast(NSColor(hex: bad.light), NSColor(hex: fill)) >= 4.5,
                      "green and red text on a light tile's fill")
        }
    }

    private static func verdictSpeaksArrowsAsWords() throws {
        let cpu = VerdictContent(total: "38", unit: "%", second: VerdictLine([.strong("7 of 12 cores free")]),
                                 sentence: VerdictLine([.strong("Xcode"), .plain(" and "), .strong("your agents"), .plain(" account for "),
                                                        .strong("63%"), .plain(" of the load.")]),
                                 side: .load(.rising, now: "6.1", fifteen: "4.8"))
        try check(cpu.spoken == "38 %. 7 of 12 cores free. Xcode and your agents account for 63% of the load. Load rising, 6.1 now, 4.8 over 15 minutes",
                  "CPU's verdict reads as one line")
        let swap = VerdictReading(label: "Swap", value: "1.2 GB", change: VerdictChange(arrow: ChangeArrow(.swap, .rising), text: "0.4 GB in 1 h"))
        let ram = VerdictContent(total: "41.2", unit: "of 64 GB", second: VerdictLine([.strong("22.8 GB free or cached")]),
                                 badge: VerdictBadge(label: "Pressure", word: "Normal"), note: swap)
        try check(ram.spoken == "41.2 of 64 GB. 22.8 GB free or cached. Pressure Normal. Swap 1.2 GB rising 0.4 GB in 1 h",
                  "RAM's verdict has no sentence slot to read and speaks the swap arrow")
        let quiet = VerdictReading(label: "Swap", value: "0 GB", change: VerdictChange(arrow: nil, text: "no change in 1 h"))
        let calm = VerdictContent(total: "12.0", unit: "of 64 GB", second: VerdictLine([]), note: quiet)
        try check(calm.spoken == "12.0 of 64 GB. Swap 0 GB no change in 1 h", "a quiet change is read without an arrow, an empty line skipped")
    }
}
