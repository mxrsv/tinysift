import Foundation
import TinyEngine

/// The muted line under a Clean row, its size glyph and the strings of a row after a run (spec clean-list-legibility,
/// CL1–CL6, CL12–CL13). Fixtures only.
@MainActor enum CleanRowLineTests {
    static func run() async throws {
        try everyComesBackHasItsLine()
        try ownersAreNamedLargestFirst()
        try ownerListFormatting()
        try overridesApplyToTheirIdsOnly()
        try sizeGlyphFollowsUncertainty()
        try cleanedRowsSayWhereTheyWent()
        try partlyCleanedRowsKeepTheWarning()
        print("PASS: 7 CleanRowLine checks (comes-back lines, owner order, owner list, overrides, size glyphs, cleaned and requested rows with glyphs, partly cleaned rows)")
    }

    private typealias T = CleanTests

    private static func row(_ id: String = "x", label: String? = nil, comesBack: FfiComesBack?, owners: [(String, UInt64)] = []) -> FfiCleanCategory {
        let items = owners.enumerated().map { index, owner in
            T.candidate("\(id)-\(index)", size: owner.1, evidence: [.owningApp(name: owner.0)])
        }
        var category = T.category(id, candidates: items, comesBack: comesBack)
        if let label { category.label = label }
        return category
    }

    private static func everyComesBackHasItsLine() throws {
        try check(CleanRowLine.secondary(for: row(comesBack: .rebuild(command: "go build"))) == "Comes back with “go build”", "rebuild names its command")
        try check(CleanRowLine.secondary(for: row(comesBack: .redownload)) == "Downloaded again when needed", "redownload")
        try check(CleanRowLine.secondary(for: row(comesBack: .appRecreates)) == "The app recreates it", "the app recreates it")
        try check(CleanRowLine.secondary(for: row(comesBack: .trashOnly)) == "Only the Trash can bring these back", "trash only")
        try check(CleanRowLine.secondary(for: row(comesBack: .notRecoverable)) == nil, "a warning note already says it is permanent")
        try check(CleanRowLine.secondary(for: row(comesBack: nil)) == nil, "no fact, no line")
    }

    private static func ownersAreNamedLargestFirst() throws {
        let category = row(comesBack: .appRecreates, owners: [("Small", 1), ("Big", 900), ("Big", 5), ("Middle", 50)])
        try check(CleanRowLine.ownerNames(category) == ["Big", "Middle", "Small"], "distinct names, largest item first")
        let unknown = T.category("u", candidates: [T.candidate("u-1", evidence: [.owningAppUnknown])], comesBack: .appRecreates)
        try check(CleanRowLine.secondary(for: unknown) == "The app recreates it", "an unknown owner is not named")
        let said = row(label: "VS Code caches", comesBack: .redownload, owners: [("vs code", 10)])
        try check(CleanRowLine.secondary(for: said) == "Downloaded again when needed", "an owner the name already says is left out")
        let streaming = T.category("streaming-caches", candidates: [T.candidate("s-1", evidence: [.modified(at: 1)])], comesBack: .redownload)
        try check(CleanRowLine.secondary(for: streaming) == "Downloaded again when needed", "streaming caches show only the consequence (CL3)")
    }

    private static func ownerListFormatting() throws {
        func line(_ owners: [String]) -> String? {
            CleanRowLine.secondary(for: row(comesBack: .appRecreates, owners: owners.enumerated().map { ($1, UInt64(100 - $0)) }))
        }
        try check(line(["A"]) == "A · the app recreates it", "one owner")
        try check(line(["A", "B"]) == "A and B · the apps recreate them", "two owners")
        try check(line(["A", "B", "C"]) == "A, B and 1 more app · the apps recreate them", "three owners")
        try check(line(["A", "B", "C", "D", "E"]) == "A, B and 3 more apps · the apps recreate them", "many owners")
        try check(CleanRowLine.secondary(for: row(comesBack: .rebuild(command: "make"), owners: [("A", 1)])) == "A · comes back with “make”",
                  "an owner is followed by a lower-case consequence")
    }

    private static func overridesApplyToTheirIdsOnly() throws {
        let expected = [
            "system-simulator-caches": "Xcode Simulator · builds them again when a simulator boots",
            "quarantine": "macOS · “Are you sure you want to open it?” may come back",
            "user-logs": "Kept only for troubleshooting",
            "crash-reports": "Kept only for troubleshooting",
        ]
        for (id, line) in expected {
            try check(CleanRowLine.secondary(for: T.category(id, comesBack: .appRecreates)) == line, "override for \(id)")
        }
        try check(CleanRowLine.secondary(for: T.category("user-caches", comesBack: .appRecreates)) == "The app recreates it", "other ids are untouched")
    }

    private static func sizeGlyphFollowsUncertainty() throws {
        func mark(unreadable: UInt64 = 0, upper: Bool = false, size: UInt64 = 1_000_000) -> CleanRowLine.SizeText {
            var item = T.candidate("m", size: size, upperBound: upper)
            item.unreadableEntries = unreadable
            return CleanRowLine.size(T.category("m", candidates: [item]))
        }
        let one = CleanCopy.bytes(1_000_000)
        try check(mark().mark == .exact && mark().value == one && mark().text == one, "a measured size has no mark")
        try check(mark(unreadable: 2).mark == .atLeast && mark(unreadable: 2).text == "\(one)+", "unreadable is at least: the figure, then a +")
        try check(mark(upper: true).mark == .upTo && mark(upper: true).text == "up to \(one)", "an upper bound is up to: the words, then the figure")
        try check(mark(unreadable: 2, upper: true).mark == .both && mark(unreadable: 2, upper: true).text == "about \(one)", "both is an incomplete estimate: about")
        try check(mark(upper: true).spoken == "up to \(one)" && mark(unreadable: 2).spoken == "at least \(one)"
                  && mark(unreadable: 2, upper: true).spoken == "incomplete estimate \(one)", "the mark is spoken as words, as before")
        var withUnreadablePlace = T.category("p", candidates: [T.candidate("p-1")])
        withUnreadablePlace.unreadable = [FfiUnreadablePath(path: "/p", entries: 1, detail: "denied")]
        try check(CleanRowLine.size(withUnreadablePlace).mark == .atLeast, "unreadable places of the category count too")
        try check(CleanRowLine.size(T.category("r", candidates: [T.candidate("r-1", size: 5)]), bytes: 2_000).value == CleanCopy.bytes(2_000),
                  "a partly cleaned row shows the bytes left")
    }

    private static func outcome(total: Int, deleted: Int = 0, moved: Int = 0, notCleaned: Int = 0, reason: String? = nil,
                                deletedBytes: UInt64 = 0, movedBytes: UInt64 = 0, remaining: UInt64 = 0,
                                requested: Int = 0, requestedBytes: UInt64 = 0) -> CleanRowOutcome {
        CleanRowOutcome(total: total, deleted: deleted, moved: moved, notCleaned: notCleaned, reason: reason,
                        deletedBytes: deletedBytes, movedBytes: movedBytes, remainingBytes: remaining,
                        requested: requested, requestedBytes: requestedBytes)
    }

    private static func cleanedRowsSayWhereTheyWent() throws {
        let back = row(comesBack: .rebuild(command: "go build"))
        let deleted = CleanRowLine.cleaned(back, outcome(total: 2, deleted: 2, deletedBytes: 47_800_000))
        try check(deleted == CleanRowLine.Cleaned(symbol: "xmark.bin", badge: "Deleted",
                                                  line: "\(CleanCopy.bytes(47_800_000)) freed · comes back with “go build”"), "deleted row")
        try check(deleted?.spoken.hasPrefix("Deleted, ") == true, "the badge is spoken")
        let moved = CleanRowLine.cleaned(back, outcome(total: 1, moved: 1, movedBytes: 312_000_000))
        try check(moved == CleanRowLine.Cleaned(symbol: "trash", badge: "In the Trash",
                                                line: "\(CleanCopy.bytes(312_000_000)) · stays in the Trash until you empty it"), "moved row: no Put Back (RM3)")
        let recreated = CleanRowLine.cleaned(row(comesBack: .appRecreates, owners: [("A", 2), ("B", 1)]), outcome(total: 2, deleted: 2, deletedBytes: 3))
        try check(recreated?.line == "\(CleanCopy.bytes(3)) freed · the apps recreate them", "the consequence follows the owners' count")
        try check(CleanRowLine.cleaned(row(comesBack: .trashOnly), outcome(total: 1, deleted: 1, deletedBytes: 3))?.line == "\(CleanCopy.bytes(3)) freed",
                  "a deleted Trash-only item does not claim the Trash can bring it back")
        try check(CleanRowLine.cleaned(row(comesBack: .notRecoverable), outcome(total: 1, deleted: 1, deletedBytes: 3))?.line == "\(CleanCopy.bytes(3)) freed",
                  "nothing to add for a permanent category")
        let mixed = CleanRowLine.cleaned(back, outcome(total: 2, deleted: 1, moved: 1, deletedBytes: 1_000, movedBytes: 2_000))
        try check(mixed?.badge == "Cleaned" && mixed?.symbol == "xmark.bin"
                  && mixed?.line == "\(CleanCopy.bytes(1_000)) freed · \(CleanCopy.bytes(2_000)) in the Trash", "a row cleaned both ways")
        try check(CleanRowLine.cleaned(back, outcome(total: 3, deleted: 2, notCleaned: 1)) == nil, "a partly cleaned row is not cleaned")
        try check(CleanRowLine.cleaned(back, outcome(total: 0)) == nil, "an empty category is not cleaned")
        let requested = CleanRowLine.cleaned(row(comesBack: .redownload), outcome(total: 2, requested: 2, requestedBytes: 8_000))
        try check(requested == CleanRowLine.Cleaned(symbol: "clock", badge: "Requested", line: "\(CleanCopy.bytes(8_000)) · macOS frees it later"),
                  "a runtime removal is requested, never called deleted or freed")
        var upTo = row(comesBack: .redownload, owners: [("uv", 5)])
        upTo.candidates[0].sizeIsUpperBound = true
        try check(CleanRowLine.cleaned(upTo, outcome(total: 1, deleted: 1, deletedBytes: 5))?.line.hasPrefix("up to \(CleanCopy.bytes(5)) freed") == true,
                  "a row that read up to before the run keeps its mark after it")
    }

    private static func partlyCleanedRowsKeepTheWarning() throws {
        let deleted = CleanRowLine.partial(outcome(total: 8, deleted: 7, notCleaned: 1, reason: "changed since the scan"))
        try check(deleted == CleanRowLine.Partial(cleaned: "7 of 8 deleted", warning: "1 not cleaned: changed since the scan"), "partly deleted")
        try check(deleted.spoken == "7 of 8 deleted, warning, 1 not cleaned: changed since the scan", "the warning is spoken")
        let moved = CleanRowLine.partial(outcome(total: 4, moved: 3, notCleaned: 1))
        try check(moved == CleanRowLine.Partial(cleaned: "3 of 4 moved to the Trash", warning: "1 not cleaned"), "partly moved, no reason")
        try check(CleanRowLine.partial(outcome(total: 5, deleted: 1, moved: 2, notCleaned: 2)).cleaned == "3 of 5 cleaned", "partly cleaned both ways")
        let none = CleanRowLine.partial(outcome(total: 2, notCleaned: 2, reason: "in use"))
        try check(none == CleanRowLine.Partial(cleaned: nil, warning: "2 not cleaned: in use"), "nothing cleaned leaves only the warning")
        let quiet = CleanRowLine.partial(outcome(total: 3, requested: 1))
        try check(quiet == CleanRowLine.Partial(cleaned: "1 of 3 requested", warning: nil) && quiet.spoken == "1 of 3 requested",
                  "a row partly cleaned with no failure still says what happened, without a warning")
    }
}
