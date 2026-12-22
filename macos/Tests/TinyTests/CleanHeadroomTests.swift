import Foundation
import TinyEngine

/// The figures every Clean control shows and the honest headroom (CR6, CS1–CS3, SM3a,
/// AC7, AC11, AC14), against the fake engine. Nothing is removed.
@MainActor enum CleanHeadroomTests {
    private typealias T = CleanTests
    private typealias C = CleanCatalog

    static func run() async throws {
        try headroomArithmetic()
        try await roundButtonNeverIncludesWhatItShouldNot()
        try await rowCleanLeavesOutWhatTheAppNeverChooses()
        try await everyFigureEqualsWhatItsCleanRemoves()
        try await trashBoundBytesAreNotFreedSpace()
        try await figuresIgnoreTicksAndFollowRunsAndRules()
        try await groupBarsSplitTheRoundButtonExactly()
        try await runningAppMakesEveryFigureAFloor()
        print("PASS: 8 CleanHeadroom checks (reading arithmetic, round button scope, row exclusions, figures equal the previewed Clean, Trash-bound bytes, ticks ignored and runs/rules followed, group bars split the round button exactly, a running app makes figures a floor)")
    }

    // MARK: Fixtures

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe, sensitive: Bool = false) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path, evidence: sensitive ? [.sensitive(reason: "key")] : [])
    }

    /// Every case of CS1/CS2 once, with the sizes chosen so each figure names the items behind it (all in the engine's own order).
    private static func universe() -> [FfiCleanCategory] {
        [
            // Review risk and in CS1; a private-looking item and an item under a Kept path.
            T.category("user-caches", risk: .review, candidates: [
                item("uc-1", 100, "/c/a/one", risk: .review), item("uc-2", 200, "/c/a/two"), item("uc-secret", 400, "/c/a/secret", sensitive: true),
                item("uc-kept", 800, "/c/kept/x")]),
            T.category("browser-caches", candidates: [item("bc-1", 1000, "/c/b")]),
            // `ul-1` sits above a Review item of a category the round button never covers.
            T.category("user-logs", candidates: [item("ul-1", 10, "/l/dir")]),
            T.category("quarantine", risk: .review, candidates: [item("q-1", 50, "/l/dir/inner", risk: .review)]),
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo")]),
            T.category("uv", candidates: [item("uv-1", 250, "/d/uv")], prunes: true),
            // Idle project and an active one; the Review category is never in the round button.
            T.category("node-modules", risk: .review, candidates: [item("nm-idle", 500, "/p/idle/node_modules"),
                                                                  item("nm-active", 700, "/p/active/node_modules", risk: .review)]),
            T.category("xcode-derived", desktop: .deleteAsAdministrator, candidates: [item("dd-1", 900, "/x/dd")], needsAdmin: true),
            T.category("system-simulator-caches", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [item("ssc-1", 5000, "/v/sim")]),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 2000, "/u/dl", risk: .review)], comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [item("trash-1", 3000, "/u/.Trash")], comesBack: .notRecoverable),
        ]
    }

    private static func make(trash: Bool = false) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(universe())
        await engine.configure { $0.addRule("/c/kept") }
        await clean.scan()?.value
        if trash { clean.setTrashesRebuilt(true) }
        return (clean, engine, cleanup)
    }

    private static func ids(_ screen: C.Screen) -> Set<String> { Set((C.cards[screen] ?? []).flatMap(\.categoryIDs)) }

    // MARK: Checks

    /// Pure arithmetic, no engine: bar order, the three free figures, Trash-bound bytes still counted as used (SM3a).
    private static func headroomArithmetic() throws {
        typealias S = HeadroomSegment
        let reading = HeadroomReading.build(
            capacity: 1000, freeNow: 300, screens: [.developer, .filesTrash, .developer],
            ownBytes: [.developer: 200, .filesTrash: 100], round: [.developer: CleanBytesSplit(deleted: 120, toTrash: 30)])
        try check(reading.segments == [
            S(kind: .otherUsed, screen: nil, bytes: 400), S(kind: .ownCleanOnly, screen: .developer, bytes: 50),
            S(kind: .ownCleanOnly, screen: .filesTrash, bytes: 100), S(kind: .roundButtonToTrash, screen: .developer, bytes: 30),
            S(kind: .roundButton, screen: .developer, bytes: 120), S(kind: .free, screen: nil, bytes: 300),
        ], "bar order, a repeated screen once: \(reading.segments)")
        try check(reading.segments.reduce(0) { $0 + $1.bytes } == 1000, "the bar adds up to the disk")
        try check(reading.freeAfterClean == 420 && reading.freeAfterEmptyingTrash == 450, "only deleted bytes free space; the Trash part comes after")
        let plain = HeadroomReading.build(capacity: 1000, freeNow: 300, screens: [.cachesLogs], ownBytes: [.cachesLogs: 80],
                                          round: [.cachesLogs: CleanBytesSplit(deleted: 80, toTrash: 0)])
        try check(plain.freeAfterEmptyingTrash == nil && plain.freeAfterClean == 380 && plain.segments.count == 3, "no Trash part, no third mark")
        let over = HeadroomReading.build(capacity: 100, freeNow: 90, screens: [.developer], ownBytes: [.developer: 500],
                                         round: [.developer: CleanBytesSplit(deleted: 500, toTrash: 0)])
        try check(over.freeAfterClean == 100 && over.segments.first?.bytes == 0, "sizes past the disk never make free space or other use negative")
        let none = HeadroomReading.build(capacity: 0, freeNow: 5, screens: [], ownBytes: [:], round: [:])
        try check(none.capacity == 0 && none.freeNow == 0 && none.freeAfterClean == 0, "an unknown disk reads as empty")
    }

    /// AC7/CS1: Review-risk-only, personal, active, private, Kept, administrator and report-only items are never in it.
    private static func roundButtonNeverIncludesWhatItShouldNot() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        let round = clean.roundButton(screens: C.Screen.allCases)
        try check(round.candidateIDs == ["uc-1", "uc-2", "bc-1", "cargo-1", "uv-1"],
                  "CS1 only: App Caches' Review item stays, private, Kept, above-a-Review-item, administrator, report-only and other kinds do not: \(round.candidateIDs.sorted())")
        try check(round.totals.bytes == 1600 && round.totals.pruneBytes == 250, "a pruned cache is counted apart: \(round.totals)")
        try check(round.deletedBytes == 1600 && round.trashBytes == 0, "rebuilt items are deleted for good by default")
        try check(round.byScreen[.cachesLogs] == CleanBytesSplit(deleted: 1300, toTrash: 0) && round.byScreen[.developer] == CleanBytesSplit(deleted: 300, toTrash: 0)
                  && round.byScreen[.filesTrash] == nil, "bytes by screen")
        let files = clean.roundButton(screens: [.filesTrash])
        try check(files.isEmpty && files.totals.bytes == 0, "Files & Trash has nothing in the round button (CR5 shows Review)")
        try check(clean.roundButton(screens: [.developer]).candidateIDs == ["cargo-1", "uv-1"], "a screen's own scope")
        let own = clean.ownClean(in: Set(C.Screen.allCases.flatMap(ids)))
        try check(round.candidateIDs.isSubset(of: own.candidateIDs), "the round button is part of the screens' own Clean")
    }

    /// AC7/CS2: a row's Clean takes everything but active/private/Kept items and report-only categories.
    private static func rowCleanLeavesOutWhatTheAppNeverChooses() async throws {
        let (clean, _, cleanup) = await make()
        defer { cleanup() }
        try check(clean.ownClean(in: ["user-caches"]).candidateIDs == ["uc-1", "uc-2"], "private and Kept items stay out; a Review item of App Caches stays in")
        try check(clean.ownClean(in: ["node-modules"]).candidateIDs == ["nm-idle"], "an active project's build output stays out")
        try check(clean.ownClean(in: ["system-simulator-caches"]).isEmpty && clean.ownClean(in: ["system-simulator-caches"]).totals.bytes == 0, "report only is never cleaned")
        try check(clean.ownClean(in: ["xcode-derived"]).candidateIDs == ["dd-1"], "administrator items are the row's explicit choice")
        let files = clean.ownClean(in: ids(.filesTrash))
        try check(files.candidateIDs == ["dl-1", "trash-1"] && files.deletedBytes == 3000 && files.trashBytes == 2000,
                  "your files and the Trash are in the row's Clean; the Trash is emptied for good, your files go to the Trash")
        let logs = clean.ownClean(in: ids(.cachesLogs))
        try check(logs.totals.lostOverlap && logs.candidateIDs.isSuperset(of: ["ul-1", "q-1"]) && logs.totals.bytes == 300 + 1000 + 10,
                  "a path above a ticked item counts once (CS3): \(logs.totals)")
        try check(clean.ownClean(in: ["user-logs"]).isEmpty, "a path above a Review item that is not in the Clean is left out")
        try check(clean.ownClean(in: ["no-such-category", "docker-volumes", "docker"]).isEmpty, "unknown and never-offered IDs run nothing")
        try check(CleanHeadroomBasis(categories: clean.categories, held: [], gone: [], mode: .permanent).ownClean(in: ["user-caches"]).candidateIDs
                  == ["uc-1", "uc-2", "uc-kept"], "without the Kept rule the held item counts (the rule is what removes it)")
    }

    /// AC11: the figure on a control is what that control's Clean would remove, checked against the engine's own preview, which
    /// refuses nothing it was given and totals what the figure says.
    private static func everyFigureEqualsWhatItsCleanRemoves() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        var controls: [(String, CleanRemoval)] = [("round button", clean.roundButton(screens: C.Screen.allCases))]
        for screen in C.Screen.allCases {
            controls.append(("\(screen.title) tile", clean.ownClean(in: ids(screen))))
            controls.append(("\(screen.title) round button", clean.roundButton(screens: [screen])))
            for card in C.cards[screen] ?? [] { controls.append((card.title, clean.ownClean(in: Set(card.categoryIDs)))) }
        }
        for (name, removal) in controls where !removal.isEmpty {
            let preview = try await engine.cleanPreview(Array(removal.candidateIDs), mode: clean.deleteMode)
            let split = HeroFigures.CleanSplit(preview, categories: clean.categories)
            let refused = preview.excluded.filter { $0.blocksReview || $0.isProtected }
            try check(refused.isEmpty, "\(name): the engine leaves nothing out of the figure's items (only nested ones merge): \(refused.map(\.path))")
            try check(split.toFree == removal.deletedBytes && split.toTrash == removal.trashBytes,
                      "\(name): deleted \(split.toFree) / Trash \(split.toTrash) vs figure \(removal.deletedBytes) / \(removal.trashBytes)")
            try check(removal.totals.bytes == removal.deletedBytes + removal.trashBytes + removal.requestedBytes, "\(name): the amount on the button is its parts")
        }
        try check(controls.filter { !$0.1.isEmpty }.count >= 10, "the fixture exercises many controls")
        let total = clean.roundButton(screens: C.Screen.allCases).totals.bytes
        let sum = C.Screen.allCases.reduce(UInt64(0)) { $0 + clean.roundButton(screens: [$1]).totals.bytes }
        try check(total == sum, "the screens' round buttons add up to Smart Clean's (no path on two screens here)")
    }

    /// AC14/SM3a: with the Settings switch on, what the round button moves to the Trash is still used.
    private static func trashBoundBytesAreNotFreedSpace() async throws {
        let (clean, engine, cleanup) = await make(trash: true)
        defer { cleanup() }
        let round = clean.roundButton(screens: C.Screen.allCases)
        try check(round.deletedBytes == 0 && round.trashBytes == 1850 && round.totals.pruneBytes == 0,
                  "every rebuilt item goes to the Trash, a pruned cache included: \(round.deletedBytes) / \(round.trashBytes)")
        let reading = clean.headroom(screens: C.Screen.allCases, capacity: 20_000, freeBytes: 4000)
        try check(reading.freeAfterClean == 4000 && reading.freeAfterEmptyingTrash == 5850, "Free after Clean ignores them; the Trash mark has them")
        try check(reading.segments.contains { $0.kind == .roundButtonToTrash && $0.screen == .cachesLogs && $0.bytes == 1300 }
                  && !reading.segments.contains { $0.kind == .roundButton }, "Trash-bound bytes are their own segment")
        let preview = try await engine.cleanPreview(Array(round.candidateIDs), mode: clean.deleteMode)
        try check(preview.bytesToFree == 0 && preview.bytesToTrash == 1850, "the engine agrees")
        let files = clean.headroom(screens: [.filesTrash], capacity: 20_000, freeBytes: 4000)
        try check(files.freeAfterClean == 4000 && files.freeAfterEmptyingTrash == nil && files.segments.contains { $0.kind == .ownCleanOnly },
                  "Files & Trash adds nothing to the round button: its own Clean is a dimmed part")
        let deleting = await make()
        defer { deleting.2() }
        let normal = deleting.0.headroom(screens: C.Screen.allCases, capacity: 20_000, freeBytes: 4000)
        try check(normal.freeAfterClean == 5600 && normal.freeAfterEmptyingTrash == nil, "deleting for good frees it all")
        let sum = normal.segments.reduce(Int64(0)) { $0 + $1.bytes }
        try check(sum == 20_000, "the bar adds up to the disk: \(sum)")
    }

    /// Ticks never move a figure (RV2); a run and a Kept rule do.
    private static func figuresIgnoreTicksAndFollowRunsAndRules() async throws {
        let (clean, engine, cleanup) = await make()
        defer { cleanup() }
        let before = clean.roundButton(screens: C.Screen.allCases)
        let node = clean.ownClean(in: ["node-modules"])
        clean.toggle(candidate: "nm-active")
        clean.toggle(candidate: "uc-1")
        try check(clean.roundButton(screens: C.Screen.allCases) == before && clean.ownClean(in: ["node-modules"]) == node, "ticking changes no figure")
        let cache = CleanHeadroomCache()
        let basis = cache.basis(for: clean)
        try check(basis.roundButton(screens: C.Screen.allCases) == before, "the cached basis answers the same")
        await engine.configure { $0.addRule("/c/b") }
        await clean.loadProtection()?.value
        try check(clean.roundButton(screens: C.Screen.allCases).candidateIDs == before.candidateIDs.subtracting(["bc-1"]),
                  "a new Kept rule takes its items out")
        try check(cache.basis(for: clean).roundButton(screens: C.Screen.allCases) == clean.roundButton(screens: C.Screen.allCases),
                  "the cache follows the rules")
    }

    /// SM3: a tile's group bar is full tone for what the round button takes in that group and dimmed for the rest of the group's own
    /// Clean. The full parts add up to the round button's amount, even where one path sits inside another group's path.
    /// CS3: an app left out has no items, yet the row, the round button and the tile's part are all "at least".
    private static func runningAppMakesEveryFigureAFloor() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([T.category("browser-caches", status: .appRunning(app: "Safari")), T.category("user-caches", candidates: [item("uc-1", 100, "/c/a")])])
        await clean.scan()?.value
        let basis = clean.headroomBasis
        let screens = C.Screen.allCases
        let both: Set<String> = ["browser-caches", "user-caches"]
        try check(basis.ownClean(in: both).totals.isFloor, "a row's figure is a floor when one of its apps is running")
        try check(!basis.ownClean(in: ["user-caches"]).totals.isFloor, "a scope without the running app is exact")
        try check(basis.roundButton(screens: screens).totals.isFloor, "the round button is a floor")
        try check(basis.roundButton(screens: screens, within: both).totals.isFloor, "a tile's part is a floor")
        try check(!basis.roundButton(screens: screens, within: ["user-caches"]).totals.isFloor, "a tile's part without the app is exact")
    }

    private static func groupBarsSplitTheRoundButtonExactly() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([
            // Old agent releases are in the round button, AI models (their own card) are not.
            T.category("agent-releases", candidates: [item("ar-1", 400, "/ai/ar")]),
            T.category("huggingface", candidates: [item("hf-1", 1000, "/ai/hf")]),
            // Downloaded packages hold a path with a round-button item of Editor data inside it.
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/shared")]),
            T.category("vscode", candidates: [item("vs-1", 40, "/d/shared/code")]),
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a")]),
        ])
        await clean.scan()?.value
        let basis = clean.headroomBasis
        let all = C.Screen.allCases
        let round = basis.roundButton(screens: all)
        let byGroup = basis.roundBytesByGroup(screens: all)
        func own(_ card: String) -> UInt64 {
            let ids = Set(all.flatMap { C.cards[$0] ?? [] }.first { $0.id == card }?.categoryIDs ?? [])
            return basis.ownClean(in: ids).totals.bytes
        }
        try check(own("agent-versions") == 400 && byGroup["agent-versions"] == 400,
                  "Old Agent Versions: its old releases, all in the round button: \(String(describing: byGroup["agent-versions"]))")
        try check(own("models") == 1000 && byGroup["models"] == 0, "AI models: its Clean removes 1000, none of it in the round button")
        try check(own("ed") == 40 && byGroup["ed"] == 0, "a path inside another group's round-button path is not counted twice: \(String(describing: byGroup["ed"]))")
        try check(own("user-caches") == 100 && byGroup["user-caches"] == 100, "a group that is all round button")
        try check(byGroup["pkg"] == 300 && own("pkg") == 0,
                  "the round button names vs-1 too, so it takes the folder around it; the packages' own Clean does not name it and leaves the folder: \(own("pkg"))")
        try check(byGroup["logs"] == 0 && byGroup["xc"] == 0, "a group with nothing in the round button gets zero, not a missing part")
        try check(byGroup.values.reduce(0, +) == round.totals.bytes && round.totals.bytes == 800,
                  "the full parts add up to the round button's amount: \(byGroup.values.reduce(0, +)) vs \(round.totals.bytes)")
        try check(byGroup.keys.count == all.flatMap { C.cards[$0] ?? [] }.count, "every card has an entry, and card IDs are unique across screens")
        try check(all.flatMap { C.cards[$0] ?? [] }.allSatisfy { $0.id == "pkg" || (byGroup[$0.id] ?? 0) <= own($0.id) },
                  "no group draws more full tone than its own Clean, but for the folder only a wider Clean may take")
        let within = basis.roundButton(screens: all, within: ["agent-releases"])
        try check(within.candidateIDs == ["ar-1"] && within.totals.bytes == 400, "the query also answers for a category set: \(within.candidateIDs)")
    }
}
