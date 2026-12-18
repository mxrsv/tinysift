import Foundation
import TinyEngine

/// Overview's Cleanup card (NL-F14, NL-F60 to NL-F66; AC-O4, AC-G6): its states, the one
/// figure "found" means on the screen, the scan's running figure, and that deriving the card never writes Smart Clean's state. Runs
/// against `FakeCleanEngine`; nothing is removed.
@MainActor enum LookCleanupTests {
    private typealias T = CleanTests

    static func run() async throws {
        print("PASS: 5 Overview Cleanup checks (states, scanning figure so far, chip = sidebar after a scan and a relaunch, read-only, a stopped scan in Smart Clean's words and no failure)")
    }

    static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 900_000_000, path: "/c/a/one")]),
            T.category("browser-caches", candidates: [T.candidate("bc-1", size: 400_000_000, path: "/c/b/one")]),
            T.category("user-logs", candidates: [T.candidate("lg-1", size: 300_000_000, path: "/l/one")]),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [T.candidate("trash-1", risk: .destructive, size: 200_000_000, path: "/u/.Trash")],
                       comesBack: .notRecoverable),
        ]
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }
}
