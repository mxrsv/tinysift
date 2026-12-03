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
        try await bothLinesShowTheirSentenceAndAction()
        try await copyCommandPutsTheExactCommandOnThePasteboard()
        try await neitherIsInAnyFigure()
        try await xcodeInstalledHidesTheRuntimesLine()
        print("PASS: 4 SmartCleanManual checks (no-Xcode and dyld lines with sentence and action, exact quoted Copy command, never in a figure, Xcode hides the runtimes line)")
    }

    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("cargo", candidates: [T.candidate("cargo-1", size: 300, path: "/d/cargo")]),
            T.category("simulator-runtime-images", risk: .review, desktop: .reportOnly(reason: .xcodeNotInstalled),
                       candidates: [T.candidate("img", risk: .review, size: 20_000, path: "<simulator-runtime:1>")], comesBack: .redownload),
            T.category("system-simulator-caches", desktop: .reportOnly(reason: .needsAdministrator),
                       candidates: [T.candidate("dyld", size: 12_000, path: dyldPath)]),
            T.category("docker-volumes", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [T.candidate("vol", size: 4000, path: "/v/vol")]),
        ]
    }

    private static func scanned() async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    private static func results(_ clean: CleanState, xcode: XcodePresence = .absent) -> SmartCleanResults {
        SmartCleanResults.make(clean: clean, basis: clean.headroomBasis, disk: SmartCleanDisk(capacity: 100_000, free: 10_000), xcode: xcode)
    }

    private static func bothLinesShowTheirSentenceAndAction() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let lines = results(clean).manual
        try check(lines.map(\.id) == ["simulator-runtime-images", "system-simulator-caches"], "one line each, never docker-volumes (SC1): \(lines.map(\.id))")
        try check(lines[0].sentence == "Xcode isn't installed, and only Xcode can remove them." && lines[0].action == .getXcode
                  && lines[0].actionTitle == "Get Xcode…", "no Xcode: its sentence and Get Xcode…")
        try check(SmartCleanManual.xcodeStoreURL.absoluteString == "macappstore://apps.apple.com/app/xcode/id497799835", "Get Xcode opens the Mac App Store page")
        try check(lines[1].sentence == "Needs an administrator. Paste the command in Terminal, then scan again." && lines[1].actionTitle == "Copy command",
                  "dyld: its sentence and Copy command")
        try check(lines[1].lead == "Simulator system cache · \(CleanCopy.bytes(12_000)).", "name and size lead the line: \(lines[1].lead)")
        try check(SmartCleanManual.title == "TinySift can't remove these for you", "the section's one heading")
    }

    private static func copyCommandPutsTheExactCommandOnThePasteboard() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        guard case .copyCommand(let command)? = results(clean).manual.last?.action else { throw CheckFailure(message: "a Copy command line") }
        try check(command == "sudo rm -rf '\(dyldPath)'", "the exact command with the found path, quoted: \(command)")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.mxrsv.tinysift.check-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        SmartCleanManual.copy(command, to: pasteboard)
        try check(pasteboard.string(forType: .string) == command, "Copy command puts exactly that on the pasteboard")
        try check(SmartCleanManual.adminCommand(paths: ["/a/it's here"]) == "sudo rm -rf '/a/it'\\''s here'", "a quote in a path cannot end the shell word")
        try check(SmartCleanManual.scanAgainTitle == "Scan again", "after copying the button reads Scan again")
    }

    private static func neitherIsInAnyFigure() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let shown = results(clean)
        try check(shown.selection.totals.bytes == 300 && shown.button == .clean(CleanFigure(bytes: 300)), "the button counts only Cargo: \(shown.button)")
        try check(shown.reading?.freeAfterClean == 10_300 && shown.arcs.reduce(0) { $0 + $1.bytes } == 300, "nor the reading, the bar or the ring")
        try check(shown.cards.map(\.id) == ["pkg"], "no card holds them: \(shown.cards.map(\.id))")
    }

    private static func xcodeInstalledHidesTheRuntimesLine() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        try check(results(clean, xcode: .installed).manual.map(\.id) == ["system-simulator-caches"], "with Xcode the runtimes card exists instead")
    }
}
