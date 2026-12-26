import Foundation
import TinyEngine

/// What one scan ticks for everyone since the default-ticks spec (D1, D2, D9, D10): AC1's start selection, AC2's one
/// figure, and AC7's confirmation. A fake engine answers; nothing is removed.
@MainActor enum DefaultTicksTests {
    private typealias T = CleanTests

    /// D2's groups (owner, 2026-12-20; the two device groups again on 2026-12-26).
    nonisolated static let added: Set<String> = ["puppeteer", "playwright", "cypress", "codex-releases", "codex-runtimes", "rustup-toolchains",
                                                 "xcode-devicesupport", "device-updates"]

    static func run() async throws {
        try await aScanTicksTheAddedGroupsAndNothingItMustNot()
        try await theButtonIsTheSelectedCardsAdded()
        try await theConfirmationNamesWhatYouInstallAgain()
        try await trashModeAndARescanKeepTheirRules()
        try await aClearedTickStaysClearedAfterItWasInUse()
        print("PASS: 5 default-tick checks (the eight groups ticked and never a Node version, Android's SDK, an installer, a Review runtime or release, a model, your files, the Trash, a private, held or idle-unproven item; the button, the cards and the headroom one figure; the confirmation names each kind you install again with its command; the Trash setting leaves the toolchains and a rescan ticks nothing you cleared, nor after it was in use)")
    }

    // MARK: Fixture

    private static func one(_ id: String, _ size: UInt64, risk: FfiRisk = .review, comesBack: FfiComesBack = .redownload,
                            desktop: FfiDesktopAction = .moveToTrash) -> FfiCleanCategory {
        T.category(id, risk: risk, desktop: desktop, candidates: [T.candidate(id, risk: risk, size: size, path: "/t/\(id)")], comesBack: comesBack)
    }

    private static func universe() -> [FfiCleanCategory] {
        var held = T.candidate("codex-held", risk: .review, size: 9_000, path: "/t/codex-held")
        held.inUseBy = "codex"
        return [
            // D2, with core's own risks: the browsers are Safe, the rest Review.
            one("puppeteer", 1, risk: .safe, comesBack: .rebuild(command: "npx puppeteer browsers install")),
            one("playwright", 2, risk: .safe, comesBack: .rebuild(command: "npx playwright install")),
            T.category("cypress", candidates: [T.candidate("cypress", size: 4, path: "/t/cypress"),
                                               T.candidate("private", size: 9_000, path: "/t/private", evidence: [.sensitive(reason: "key")])],
                       comesBack: .rebuild(command: "npx cypress install")),
            T.category("codex-releases", risk: .review, candidates: [T.candidate("codex-releases", risk: .review, size: 8, path: "/t/codex-releases"), held],
                       comesBack: .redownload),
            one("codex-runtimes", 16), one("rustup-toolchains", 32, desktop: .removeWithTool),
            one("xcode-devicesupport", 64, comesBack: .appRecreates), one("device-updates", 128),
            // What stays the person's own tick.
            one("nvm-versions", 9_000), one("android-sdk", 9_000), one("macos-installers", 9_000), one("agent-releases", 9_000),
            one("simulator-runtimes", 9_000, desktop: .requestRemoval), one("quarantine", 9_000, comesBack: .appRecreates),
            one("huggingface", 9_000), one("lmstudio-models", 9_000), one("downloads-old", 9_000, comesBack: .trashOnly),
            one("trash", 9_000, risk: .destructive, comesBack: .notRecoverable, desktop: .emptyTrash),
            T.category("python-caches", risk: .review, candidates: [T.candidate("venv", size: 9_000, path: "/t/venv", evidence: [.notGitRepo])],
                       comesBack: .rebuild(command: "pip install"), section: .buildOutput),
        ]
    }

    private static func scanned(trash: Bool = false) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        if trash { clean.setTrashesRebuilt(true) }
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    // MARK: Checks

    private static func aScanTicksTheAddedGroupsAndNothingItMustNot() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        try check(clean.selection == added, "AC1: \(clean.selection.symmetricDifference(added).sorted())")
    }

    private static func theButtonIsTheSelectedCardsAdded() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let layout = SmartCleanCards.make(clean: clean, basis: clean.headroomBasis)
        let round = clean.headroomBasis.roundButton(screens: CleanCatalog.Screen.allCases)
        try check(layout.sumBytes == 255 && layout.cards.reduce(UInt64(0)) { $0 + $1.selectedBytes } == 255 && round.totals.bytes == 255
                  && round.candidateIDs == added, "AC2: button \(layout.sumBytes), round \(round.totals.bytes) \(round.candidateIDs.sorted())")
        try check(layout.cards.first { $0.id == "tools" }?.mark == .mixed && layout.cards.first { $0.id == "installers" }?.mark == .mixed,
                  "a card with Node versions or macOS installers beside them is partly ticked")
    }

    private static func theConfirmationNamesWhatYouInstallAgain() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        await clean.requestPreview()?.value
        guard let copy = clean.requestMove() else { throw CheckFailure(message: "confirmation") }
        let line = "You install these again yourself: Playwright browsers (npx playwright install), Puppeteer browsers (npx puppeteer browsers install), "
            + "Cypress (npx cypress install) and Rust toolchains (rustup toolchain install <version>)."
        try check(copy.message.contains(line) && !copy.message.contains(CleanCopy.rebuildsAgain), "AC7: \(copy.message)")
        let removal = SmartCleanCards.make(clean: clean, basis: clean.headroomBasis).selection
        let facts = SmartCleanSelectedToClean.facts(removal: removal, clean: clean).map(\.text)
        try check(facts.contains(line) && !facts.contains(CleanCopy.rebuildsAgain), "the Review box says the same line whole: \(facts)")
        try check(CleanCatalog.installedByHand.allSatisfy { CleanCopy.installedAgain([$0.id])?.contains($0.how) == true }
                  && CleanCopy.installedAgain(["cargo", "codex-releases"]) == nil, "every kind has its command, and nothing else is named")
        clean.setTicks(in: CleanCatalog.comeBackOnlyByHand, to: [])
        await clean.requestPreview()?.value
        guard let rest = clean.requestMove() else { throw CheckFailure(message: "second confirmation") }
        try check(clean.selection == ["codex-releases", "codex-runtimes", "xcode-devicesupport", "device-updates"] && !rest.message.contains(CleanCopy.rebuildsAgain)
                  && !rest.message.contains(CleanCopy.installedAgainOpening), "nothing makes an old Codex release or a device file again: \(rest.message)")
        let left = SmartCleanSelectedToClean.facts(removal: SmartCleanCards.make(clean: clean, basis: clean.headroomBasis).selection, clean: clean).map(\.text)
        try check(!left.contains(CleanCopy.rebuildsAgain), "nor does the Review box say so: \(left)")
    }

    private static func trashModeAndARescanKeepTheirRules() async throws {
        let (trash, cleanupTrash) = await scanned(trash: true)
        defer { cleanupTrash() }
        try check(trash.selection == added.subtracting(["rustup-toolchains"]), "rustup removes for good, so the Trash setting leaves it: \(trash.selection.sorted())")
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        clean.toggle(candidate: "playwright")
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.selection == added.subtracting(["playwright"]), "D9: a rescan never ticks again what you cleared: \(clean.selection.sorted())")
    }

    /// The next scan finds each in use, so its category has no items: Codex's is skipped, Cypress's holds its version and rustup's refuses
    /// the toolchain. Free again, each is listed as cleared. Holds in a release too, where what an open app holds is not shown
    /// (`HeldCachesSwitch` off).
    private static func aClearedTickStaysClearedAfterItWasInUse() async throws {
        HeldCachesSwitch.override = false
        defer { HeldCachesSwitch.override = nil }
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        var cypress = T.category("cypress")
        cypress.held = [FfiHeldCache(path: "/t/cypress", process: "Cypress", sizeBytes: 4)]
        let busy = ["codex-releases": T.category("codex-releases", status: .appRunning(app: "codex")), "cypress": cypress,
                    "rustup-toolchains": T.category("rustup-toolchains", desktop: .removeWithTool)]
        let inUse = universe().map { busy[$0.id] ?? $0 }
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        for id in busy.keys { clean.toggle(candidate: id) }
        for found in [inUse, universe()] {
            await engine.useCategories(found)
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        }
        try check(clean.selection == added.subtracting(busy.keys), "cleared before each was in use, still cleared after: \(clean.selection.sorted())")
    }
}
