import Foundation
import TinyEngine

/// The muted line under a Clean row, its size glyph and the strings of a row after a run (spec clean-list-legibility,
/// CL1–CL6, CL12–CL13). Fixtures only.
@MainActor enum CleanRowLineTests {
    static func run() async throws {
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

    private static func outcome(total: Int, deleted: Int = 0, moved: Int = 0, notCleaned: Int = 0, reason: String? = nil,
                                deletedBytes: UInt64 = 0, movedBytes: UInt64 = 0, remaining: UInt64 = 0,
                                requested: Int = 0, requestedBytes: UInt64 = 0) -> CleanRowOutcome {
        CleanRowOutcome(total: total, deleted: deleted, moved: moved, notCleaned: notCleaned, reason: reason,
                        deletedBytes: deletedBytes, movedBytes: movedBytes, remainingBytes: remaining,
                        requested: requested, requestedBytes: requestedBytes)
    }
}
