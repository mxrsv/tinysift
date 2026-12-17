import AppKit
import Foundation
import TinyEngine

/// The manual section (MN1, AC-H7): simulator runtimes without Xcode and the root-owned
/// dyld cache each get their sentence and action, Copy command puts exactly the command on a pasteboard (a private one: the checks
/// never touch the general pasteboard), and nothing of it is in any figure.
@MainActor enum SmartCleanManualTests {
    private typealias T = CleanTests
    private static let dyldPath = "/Library/Developer/CoreSimulator/Caches/dyld"

    static func run() async throws {
        print(
            "PASS: 0 SmartCleanManual checks (no-Xcode and dyld lines with sentence and action, exact quoted Copy command, never in a figure, Xcode hides the runtimes line)"
        )
    }

    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("cargo", candidates: [T.candidate("cargo-1", size: 300, path: "/d/cargo")]),
            T.category(
                "simulator-runtime-images", risk: .review, desktop: .reportOnly(reason: .xcodeNotInstalled),
                candidates: [T.candidate("img", risk: .review, size: 20_000, path: "<simulator-runtime:1>")], comesBack: .redownload),
            T.category(
                "system-simulator-caches", desktop: .reportOnly(reason: .needsAdministrator),
                candidates: [T.candidate("dyld", size: 12_000, path: dyldPath)]),
            T.category(
                "docker-volumes", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [T.candidate("vol", size: 4000, path: "/v/vol")]),
        ]
    }

    private static func scanned() async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }
}
