import Foundation
import TinyEngine

/// Phase 2's categories in Smart Clean (PH1–PH8, AC-H14) against the fake engine: their
/// cards, the start selection (HC13), what counts in the round button (FG1: a dry run's estimate counts, a tool without one is only
/// "up to"), and how a tool placeholder reads. Core's tests cover each command, its dry run and its measurement; nothing is removed.
@MainActor enum SmartCleanPhase2Tests {
    private typealias T = CleanTests

    static func run() async throws {
        try await newCategoriesSitOnTheirCards()
        try await theStartSelectionFollowsHC13()
        try await buildFoldersInTheOldSmartClean()
        try await theButtonAddsUpTheSelectedCards()
        try await trashModeTicksNothingWithoutATrashRoute()
        try await dockerIsGoneFromSmartClean()
        try await theReleaseScreenCountsAPruneOnlyAsUpTo()
        try placeholdersReadAsTheirTool()
        print("PASS: 8 SmartCleanPhase2 checks (build folders on the old Project Output and Recent Projects cards with the Projects switch off, Docker gone from Smart Clean and never ticked by any scan, release figures keep a prune as up to, Homebrew and Previews cards, Bun/pip/build folders/devices in their groups, HC13 start selection, the button adds up the selected cards with up-to ones as up to, no Trash route unticked in Trash mode, tool placeholders named)")
    }

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path)
    }

    /// What core reports for Phase 2 with `tool_commands` on this kind of Mac.
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("homebrew", risk: .review, desktop: .removeWithTool, candidates: [item("brew", 327, "<homebrew:cleanup>", risk: .review)],
                       comesBack: .redownload),
            T.category("xcode-previews", candidates: [item("previews", 200, "/u/Library/Developer/Xcode/UserData/Previews")]),
            T.category("bun-cache", risk: .review, candidates: [item("bun", 314, "/u/.bun/install/cache", risk: .review)],
                       comesBack: .redownload, prunes: true),
            T.category("pip-cache", risk: .review, candidates: [item("pip", 40, "/u/Library/Caches/pip", risk: .review)],
                       comesBack: .redownload, prunes: true),
            T.category("build-folders", risk: .review, candidates: [item("next-idle", 400, "/p/old/.next"),
                                                                   item("dist-active", 600, "/p/new/dist", risk: .review)]),
            T.category("simulator-devices", risk: .review, desktop: .removeWithTool,
                       candidates: [item("device", 80, "/u/Library/Developer/CoreSimulator/Devices/01DADBA3-1A21-4914-A093-29B4D0D7B9C8", risk: .review)]),
            T.category("docker", risk: .review, desktop: .removeWithTool, candidates: [item("docker", 5000, "<docker:images>", risk: .review)],
                       comesBack: .redownload, prunes: true),
        ]
    }

    private static func scanned(trashMode: Bool = false) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        if trashMode { clean.setTrashesRebuilt(true) }
        await engine.useCategories(universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }

    private static func results(_ clean: CleanState) -> SmartCleanResults {
        SmartCleanResults.make(clean: clean, basis: clean.headroomBasis, disk: SmartCleanDisk(capacity: 100_000, free: 10_000), xcode: .absent)
    }

    private static func newCategoriesSitOnTheirCards() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let cards = Dictionary(uniqueKeysWithValues: results(clean).cards.map { ($0.id, $0) })
        try check(cards["homebrew"]?.name == "Homebrew" && cards["homebrew"]?.family == .developer, "PH1: Homebrew's own Developer card")
        try check(cards["xcode-previews"]?.name == "Xcode Previews" && cards["xcode-previews"]?.family == .developer, "PH2: Xcode Previews' own card")
        try check(cards["pkg"]?.categoryIDs.contains("bun-cache") == true && cards["pkg"]?.categoryIDs.contains("pip-cache") == true, "PH3: Package Caches")
        try check(cards["out"] == nil, "PH4: Project Output is the Projects page's now, not a card here")
        try check(cards["xc"]?.categoryIDs.contains("simulator-devices") == true, "PH5: Xcode & Simulators")
        try check(cards["docker"] == nil, "DK6: Docker has no Smart Clean card, the Docker page owns it")
        try check(results(clean).manual.isEmpty, "nothing here is for the manual section")
    }

    private static func theStartSelectionFollowsHC13() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let ticked: Set<String> = ["brew", "previews", "bun", "pip", "device"]
        try check(ticked.isSubset(of: clean.selection), "HC13: what comes back on its own starts selected: \(clean.selection)")
        try check(clean.selection.isDisjoint(with: ["next-idle", "dist-active"]), "a project's build folders are not Smart Clean's: \(clean.selection)")
        try check(!clean.selection.contains("docker"), "DK6: Docker is never selected here")
        let marks = Dictionary(uniqueKeysWithValues: results(clean).cards.map { ($0.id, $0.mark) })
        try check(marks["out"] == nil && marks["recent"] == nil && marks["docker"] == nil && marks["homebrew"] == .on, "the cards say so: \(marks)")
    }

    /// The build-output cards a folder's Smart Clean still shows (switch off reaches them). With the Projects switch off, build folders sit on Project Output (idle)
    /// and Recent Projects (active), both ticked from the start, and the button counts them.
    private static func buildFoldersInTheOldSmartClean() async throws {
        ProjectsPageSwitch.override = false
        defer { ProjectsPageSwitch.override = nil }
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        let cards = Dictionary(uniqueKeysWithValues: results(clean).cards.map { ($0.id, $0) })
        try check(cards["out"]?.categoryIDs.contains("build-folders") == true, "PH4: Project Output")
        try check(Set(["next-idle", "dist-active"]).isSubset(of: clean.selection), "owner 2026-12-02: an active project's build folder starts selected too")
        let marks = Dictionary(uniqueKeysWithValues: results(clean).cards.map { ($0.id, $0.mark) })
        try check(marks["out"] == .on && marks["recent"] == .on, "the active project's folder is on Recent Projects (HC29): \(marks)")
        let sure: UInt64 = 327 + 200 + 400 + 600 + 80
        try check(results(clean).button == .clean(CleanFigure(bytes: sure + 314 + 40, mark: .upTo)), "the selected cards added up: \(results(clean).button)")
    }

    private static func theButtonAddsUpTheSelectedCards() async throws {
        let (clean, cleanup) = await scanned()
        defer { cleanup() }
        // HC32: Homebrew (its dry run), Previews and the device are sure (build folders are the Projects page's); Package Caches holds only Bun and pip,
        // which have no dry run, so that card reads "up to" and the button, its sum, reads "up to".
        let sure: UInt64 = 327 + 200 + 80
        try check(results(clean).button == .clean(CleanFigure(bytes: sure + 314 + 40, mark: .upTo)), "the selected cards added up: \(results(clean).button)")
        clean.toggle(card: "docker")
        try check(results(clean).button == .clean(CleanFigure(bytes: sure + 314 + 40, mark: .upTo)),
                  "DK6: Docker adds nothing to the button, it has no card: \(results(clean).button)")
    }

    private static func trashModeTicksNothingWithoutATrashRoute() async throws {
        let (clean, cleanup) = await scanned(trashMode: true)
        defer { cleanup() }
        try check(!clean.selection.contains("brew") && !clean.selection.contains("device"),
                  "with the Trash switch on, tool removals with no Trash route start unticked: \(clean.selection)")
        try check(clean.selection.contains("previews") && clean.selection.contains("bun"), "paths that can go to the Trash still start ticked")
    }

    /// DK6: Docker left Smart Clean for its own page. No card offers it and no scan asks for it; a Docker category core still returns
    /// (the universe above) is never ticked, not even by the release screen's Scan this Mac, which names no category.
    private static func dockerIsGoneFromSmartClean() async throws {
        try check(CleanCatalog.card(containing: "docker") == nil && !CleanCatalog.smartCards.contains { $0.card.id == "docker" }, "no card offers Docker")
        try check(CleanCatalog.neverOffered.contains("docker") && CleanState.validatedScanIDs(["docker"]) == nil
                  && !SmartCleanPlaces.scanIDs.contains("docker"), "Docker is never offered and never requested")
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe())
        await clean.scan()?.value
        try check(!clean.selection.contains("docker"), "a full scan never ticks Docker: \(clean.selection)")
        try check(clean.selection.isSuperset(of: ["brew", "previews", "device"]), "and still ticks what rebuilds itself")
    }

    /// The release screen's hero and confirmation read `CleanSplit`: a prune's Reclaimable (Android SDK given `prunes`) is "up to" in
    /// either mode, before and after a preview, never part of what surely goes (FG1).
    private static func theReleaseScreenCountsAPruneOnlyAsUpTo() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        let sdk = T.category("android-sdk", risk: .review, desktop: .removeWithTool,
                             candidates: [item("sdk-1", 5000, "/u/Library/Android/sdk/system-images", risk: .review)], comesBack: .redownload, prunes: true)
        await engine.useCategories(universe() + [sdk])
        await clean.scan()?.value
        let prune = clean.categories.first { $0.id == "android-sdk" }?.candidates ?? []
        for mode in [FfiDeleteMode.permanent, .trash] {
            let split = HeroFigures.CleanSplit(selecting: prune, categories: clean.categories, mode: mode)
            try check(split.toFree == 0 && split.toPrune == 5000 && split.total == 0 && split.toTrash == 0,
                      "\(mode): before a preview, the prune is only up to: \(split)")
        }
        let preview = try await engine.cleanPreview(["sdk-1"], mode: .permanent)
        let split = HeroFigures.CleanSplit(preview, categories: clean.categories)
        try check(split.toFree == 0 && split.toPrune == 5000 && split.removesForGood, "after the preview too: \(split)")
        let withBrew = try await engine.cleanPreview(["sdk-1", "brew"], mode: .permanent)
        let both = HeroFigures.CleanSplit(withBrew, categories: clean.categories)
        try check(both.toFree == 327 && both.toPrune == 5000, "Homebrew's dry run stays sure beside it: \(both)")
    }

    private static func placeholdersReadAsTheirTool() throws {
        let brew = T.candidate("brew", path: "<homebrew:cleanup>")
        try check(CleanCopy.runtimeName(brew) == "Old versions and downloads" && CleanCopy.placeholderKind(path: brew.path) == "Homebrew",
                  "Homebrew's placeholder shows a name and its tool, never `<homebrew:cleanup>`")
        try check(CleanCopy.placeholderKind(path: "<simulator-runtime:1>") == CleanCopy.runtimeKind, "a runtime keeps its kind")
        try check(CleanState.isPermanentByNature(T.category("homebrew", desktop: .removeWithTool)), "a tool removal has no Trash route")
        try check(CleanCopy.route(T.category("homebrew", desktop: .removeWithTool), permanent: true) == "Removed for good by its tool", "its route")
    }
}
