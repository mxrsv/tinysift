import Foundation

/// UR-G2: the alert level field over every `AlertLevel` range: what typing keeps, what a commit makes of it, and what a step does at
/// each end. Fixtures only; nothing reads the app's settings.
enum AlertLevelEntryTests {
    static func run() throws {
        try everyRangeParsesAndClamps()
        try aRejectedEntrySnapsBack()
        try typingKeepsDigitsOnly()
        try stepsStopAtTheEnds()
        print("PASS: 4 alert level entry checks (a typed number is clamped into every range, a text that is no number leaves the level as it was, typing keeps digits and no more than the widest bound has, steps stop at both ends)")
    }

    private static let specs = AlertKind.allCases.compactMap(\.level)

    private static func everyRangeParsesAndClamps() throws {
        try check(specs.count == 4, "four alerts have a level")
        for spec in specs {
            let low = spec.range.lowerBound, high = spec.range.upperBound
            try check(AlertLevelEntry.parse(String(spec.standard), for: spec) == spec.standard, "\(spec.unit): the standard level reads back")
            try check(AlertLevelEntry.parse(String(low), for: spec) == low && AlertLevelEntry.parse(String(high), for: spec) == high,
                      "\(spec.unit): both ends are taken as typed")
            try check(AlertLevelEntry.parse(String(low - 1), for: spec) == low, "\(spec.unit): below the range is raised to its floor")
            try check(AlertLevelEntry.parse(String(high + 1), for: spec) == high, "\(spec.unit): above the range is lowered to its ceiling")
            try check(AlertLevelEntry.parse("0", for: spec) == low, "\(spec.unit): 0 is raised to the floor")
            try check(AlertLevelEntry.parse(" \(spec.standard) ", for: spec) == spec.standard, "\(spec.unit): spaces around it are ignored")
            try check(AlertLevelEntry.parse("00\(spec.standard)", for: spec) == spec.standard, "\(spec.unit): leading zeros are ignored")
            try check(AlertLevelEntry.parse(String(repeating: "9", count: 40), for: spec) == high, "\(spec.unit): digits beyond Int are the ceiling")
            try check(spec.range.contains(AlertLevelEntry.committed("12345", for: spec, keeping: spec.standard)), "\(spec.unit): a commit stays in range")
        }
    }

    private static func aRejectedEntrySnapsBack() throws {
        for spec in specs {
            for text in ["", " ", "abc", "9x", "-5", "+5", "5.5", "5,5", "٥", "95% used"] {
                try check(AlertLevelEntry.parse(text, for: spec) == nil, "\(spec.unit): \"\(text)\" is no level")
                try check(AlertLevelEntry.committed(text, for: spec, keeping: spec.standard) == spec.standard,
                          "\(spec.unit): \"\(text)\" leaves the level as it was")
            }
        }
    }

    private static func typingKeepsDigitsOnly() throws {
        let disk = AlertKind.diskFull.level!, scan = AlertKind.scheduledScan.level!
        try check(AlertLevelEntry.digits("9a5%", for: disk) == "95", "letters and signs are dropped while typing")
        try check(AlertLevelEntry.digits("1234", for: disk) == "12", "a 2-digit range takes 2 digits")
        try check(AlertLevelEntry.digits("1234", for: scan) == "123", "1...100 takes 3 digits")
        try check(AlertLevelEntry.digits("", for: scan).isEmpty, "nothing typed stays empty")
    }

    private static func stepsStopAtTheEnds() throws {
        for spec in specs {
            let low = spec.range.lowerBound, high = spec.range.upperBound
            try check(AlertLevelEntry.stepped(low, by: -1, for: spec) == low && !AlertLevelEntry.canStep(low, by: -1, for: spec), "\(spec.unit): no step below the floor")
            try check(AlertLevelEntry.stepped(high, by: 1, for: spec) == high && !AlertLevelEntry.canStep(high, by: 1, for: spec), "\(spec.unit): no step above the ceiling")
            try check(AlertLevelEntry.stepped(low, by: 1, for: spec) == low + 1 && AlertLevelEntry.canStep(low, by: 1, for: spec), "\(spec.unit): a step up from the floor")
            try check(AlertLevelEntry.stepped(high, by: -1, for: spec) == high - 1 && AlertLevelEntry.canStep(high, by: -1, for: spec), "\(spec.unit): a step down from the ceiling")
        }
    }
}
