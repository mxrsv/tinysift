import Foundation
import TinyEngine

/// The refreshed Smart Clean page's logic (AC-SC2, AC-SC3, AC-SC4, AC-SC12): the scan hero
/// and its families from core-shaped progress, the band, rows and clicks, `Selected to clean` and the sidebar item, against the fake
/// engine. Nothing is removed.
@MainActor enum SmartCleanRefreshTests {
    private typealias T = CleanTests

    static func run() async throws {
        try heroFiguresFollowCoreAndNeverRunAhead()
        try familiesFollowCoresOrderNotTheCatalogues()
        try aDroppedUpdateNeverCompletesAFamilyEarly()
        try aPartCheckedFamilySaysHowManyPlaces()
        try await theBandIsTheRoundButtonsSumWithItsMarks()
        try await rowsAreTheGroupsLargestFirst()
        try await aTickNeverMovesARowAndNameSortsAToZ()
        try await theChevronOpensReviewAndTicksNothing()
        try await browserCachesOpensTheBrowsersPage()
        try await tickAllSelectsAllOrClearsAll()
        try await aRunsInUseItemsNameTheirApp()
        try await selectedToCleanKeepsWhatWasSelectedWhenItOpened()
        try await theReviewColumnFreezesSwitchesAndCloses()
        try theSidebarExtendsTodaysMark()
        try theSidebarFigureIsRoundedToFit()
        try await theSidebarFollowsTheScanTheCleanAndTheSelection()
        try await aRescanFromResultsIsTheHeroAndNeverQueuesASecond()
        try await theScanKeepsItsStartWhereTheScanLives()
        print("PASS: 18 Smart Clean refresh checks (the sidebar figure rounds to whole GB, one decimal in TB, whole MB, keeping + and up to, hero figures rounded down from core, families in core's interleaved order, a dropped update, a part-checked family's n of m places, band = round button sum with up to and +, rows largest first with x of y and item counts, a tick never moves a row and Sort by Name, the `›` ticks nothing and opens Review (a click on the row ticks, RM2), Browser Caches' `›` opens Browsers only with its region on and its tick box still ticks, tick-all, in use by <app>, Selected to clean frozen at opening, the Review column: Review Selected… freezes its groups, a group's tick there moves the band, the `›` switches to that group, ✕ and a run close it, sidebar rule, sidebar spinner and figure, a rescan from Results is the hero, its Stop back to the results, never a second scan, Elapsed's start kept where the scan lives, on its pinned clock)")
    }

    /// UR-S2: the sidebar's figure is short enough to sit beside the name; the page keeps the exact one.
    private static func theSidebarFigureIsRoundedToFit() throws {
        func words(_ bytes: UInt64, _ mark: CleanSizeMark = .exact) -> String { SmartCleanBand.sidebarFigure(bytes: bytes, mark: mark) }
        let whole = { (value: Double) in ResourceFormat.decimal(value, digits: 0) }
        let tenths = { (value: Double) in ResourceFormat.decimal(value, digits: 1) }
        try check(words(45_250_000_000) == "\(whole(45)) GB", "an exact figure rounds to the nearest: 45 GB")
        try check(words(3_900_000_000, .atLeast) == "\(whole(3)) GB+" && words(3_900_000_000, .upTo) == "up to \(whole(4)) GB"
                  && words(3_900_000_000) == "\(whole(4)) GB", "3,9 GB: a floor rounds down, a ceiling up, an exact figure to the nearest")
        try check(words(19_400_000_000, .upTo) == "up to \(whole(20)) GB", "up to 19,4 GB reads up to 20 GB, never under what it bounds")
        try check(words(1_240_000_000_000, .upTo) == "up to \(tenths(1.3)) TB" && words(1_240_000_000_000, .atLeast) == "\(tenths(1.2)) TB+"
                  && words(1_240_000_000_000) == "\(tenths(1.2)) TB", "1,24 TB: one decimal, rounded toward the mark")
        try check(words(1_000_000_000_000, .atLeast) == "\(tenths(1.0)) TB+" && words(1_000_000_000_000, .upTo) == "up to \(tenths(1.0)) TB",
                  "1 TB is on the boundary: no mark moves it")
        try check(words(1_284_900_000_000) == "\(tenths(1.3)) TB" && words(1_284_900_000_000, .upTo) == "up to \(tenths(1.3)) TB", "one decimal in TB, the mark kept")
        try check(words(999_600_000_000) == "\(tenths(1.0)) TB" && words(999_600_000_000, .upTo) == "up to \(tenths(1.0)) TB"
                  && words(999_600_000_000, .atLeast) == "\(whole(999)) GB+", "999,6 GB rounds up into TB for an exact figure and a ceiling, never 1000 GB; a floor stays 999 GB")
        try check(words(1_000_000_000, .atLeast) == "\(whole(1)) GB+" && words(1_000_000_000, .upTo) == "up to \(whole(1)) GB", "1 GB is on the boundary")
        try check(words(999_000_000, .atLeast) == "\(whole(999)) MB+" && words(999_000_000, .upTo) == "up to \(whole(999)) MB"
                  && words(999_000_000) == "\(whole(999)) MB", "999 MB: whole MB under every mark")
        try check(words(999_400_000, .upTo) == "up to \(whole(1)) GB" && words(999_600_000) == "\(whole(1)) GB", "a ceiling or a nearest that reaches 1000 MB reads in GB")
        try check(words(600_000) == CleanFigure.sizeText(600_000) && words(0) == "0 KB", "under a MB it reads as the page does")
        try check(!words(1_284_900_000_000).contains("1.284") && !words(1_284_900_000_000).contains("1,284"), "no thousands separator in a GB count")
    }

    // MARK: Core-shaped progress

    /// The scan's places in the shape of core's order (crates/tiny-core/src/clean/providers/mod.rs `all_providers_with`): a Caches & Logs
    /// place, a Developer place, Caches & Logs again, the rest of Developer, Files & Trash but its last place, the rest of Caches & Logs,
    /// then the last Files & Trash place. Built from the catalogue, so it covers every place of each family.
    private static func coreOrder() -> [String] {
        let ids = { (family: CleanCatalog.Screen) in SmartCleanPlaces.scanIDs.filter { SmartCleanFamilyRow.places(of: family).contains($0) } }
        let caches = ids(.cachesLogs), developer = ids(.developer), files = ids(.filesTrash)
        return [caches[0], developer[0], caches[1]] + developer.dropFirst() + files.dropLast() + caches.dropFirst(2) + [files[files.count - 1]]
    }

    /// Core's updates for `order` (discover.rs `discover_checked_counting`): one before each place, with the places before it, the place,
    /// the one finished last and what was found so far; then `total of total` with no place. Place `i` finds `found(i)` bytes.
    private static func coreUpdates(_ order: [String], found: (Int) -> UInt64) -> [FfiProgress] {
        let total = UInt64(order.count)
        var sum: UInt64 = 0, updates: [FfiProgress] = []
        for (index, id) in order.enumerated() {
            updates.append(FfiProgress(operation: "scan", completed: UInt64(index), total: total, message: "Label \(id)", foundBytes: sum,
                                       category: index == 0 ? nil : order[index - 1], currentCategory: id))
            sum += found(index)
        }
        updates.append(FfiProgress(operation: "scan", completed: total, total: total, message: "Discovery complete", foundBytes: sum,
                                   category: order.last, currentCategory: nil))
        return updates
    }

    private static func state(_ rows: [SmartCleanFamilyRow], _ family: CleanCatalog.Screen) -> SmartCleanFamilyRow.State? {
        rows.first { $0.family == family }?.state
    }

    // MARK: Scanning

    private static func heroFiguresFollowCoreAndNeverRunAhead() throws {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        var tracker = SmartCleanScanTracker()
        let idle = SmartCleanScanFigures(tracker: tracker, startedAt: start, now: start)
        try check(idle.percent == 0 && idle.found == "0 KB" && idle.placesChecked == 0 && idle.places == SmartCleanPlaces.placeCount
                  && idle.elapsed == "0 s", "before core's first update: 0%, nothing found, 0 of every place")
        let order = coreOrder()
        let updates = coreUpdates(order) { $0 % 3 == 0 ? 1_000 : 0 }
        for (index, update) in updates.enumerated() {
            tracker.observe(update)
            let figures = SmartCleanScanFigures(tracker: tracker, startedAt: start, now: start)
            let expected = Int(update.completed) * 100 / order.count
            try check(figures.percent == expected && figures.placesChecked == Int(update.completed) && figures.foundBytes == update.foundBytes,
                      "update \(index): percent \(figures.percent) is places checked over places rounded down, Found is core's last foundBytes")
            if index < order.count { try check(figures.percent < 100, "100% only once core says every place is checked") }
        }
        let done = SmartCleanScanFigures(tracker: tracker, startedAt: start, now: start.addingTimeInterval(65.9))
        try check(done.percent == 100 && done.percentText == "100%" && done.places == order.count && done.found == CleanFigure.sizeText(updates.last?.foundBytes ?? 0),
                  "core's last update fills the hero")
        try check(done.elapsed == "1 min 05 s" && SmartCleanScanFigures.elapsedText(42) == "42 s" && SmartCleanScanFigures.elapsedText(600) == "10 min 00 s",
                  "Elapsed is the app's clock since Start, whole seconds: \(done.elapsed)")
        try check(SmartCleanScanFigures(tracker: tracker, startedAt: start, now: start.addingTimeInterval(-5)).elapsedSeconds == 0,
                  "a clock before Start reads 0 s, never negative")
    }

    private static func familiesFollowCoresOrderNotTheCatalogues() throws {
        let order = coreOrder()
        let found: (Int) -> UInt64 = { _ in 100 }
        var tracker = SmartCleanScanTracker()
        let first = SmartCleanFamilyRow.rows(tracker)
        try check(first.map(\.family) == CleanCatalog.Screen.allCases && first.allSatisfy { $0.state == .waiting && $0.found == nil },
                  "before the scan every family waits, with no size")
        let developer = SmartCleanFamilyRow.places(of: .developer), caches = SmartCleanFamilyRow.places(of: .cachesLogs)
        for (index, update) in coreUpdates(order, found: found).enumerated() {
            tracker.observe(update)
            let rows = SmartCleanFamilyRow.rows(tracker)
            let checking = rows.filter { if case .checking = $0.state { true } else { false } }
            try check(checking.count <= 1, "update \(index): core checks one place at a time, so one row at most is checking")
            try check(rows.reduce(0) { $0 + $1.foundBytes } == update.foundBytes ?? 0, "update \(index): the families' sizes add up to Found")
            guard let current = update.currentCategory else { continue }
            let owner = CleanCatalog.Screen.allCases.first { SmartCleanFamilyRow.places(of: $0).contains(current) }
            try check(checking.first?.family == owner && checking.first?.line == "Label \(current)…",
                      "update \(index): the row of the place core names is checking it, with core's label")
            let done = Set(order.prefix(index))
            for row in rows where row.family != owner {
                let all = SmartCleanFamilyRow.places(of: row.family).isSubset(of: done)
                try check(row.state == (all ? SmartCleanFamilyRow.State.complete : .waiting), "update \(index): \(row.name) is complete only when all its places are checked")
            }
        }
        // Spot checks of the interleaving: Caches & Logs waits again after its first place, and outlasts Developer.
        var replay = SmartCleanScanTracker()
        let updates = coreUpdates(order, found: found)
        replay.observe(updates[0])
        replay.observe(updates[1])
        let afterOne = SmartCleanFamilyRow.rows(replay)
        try check(state(afterOne, .cachesLogs) == .waiting && afterOne[0].checked == 1 && afterOne[0].found == CleanCopy.bytes(100)
                  && state(afterOne, .developer) == .checking(place: "Label \(order[1])"),
                  "core moves to Developer after one Caches & Logs place: Caches & Logs waits again, keeping what it found")
        let developerEnds = order.lastIndex { developer.contains($0) }! + 1
        for update in updates[2...developerEnds] { replay.observe(update) }
        let midway = SmartCleanFamilyRow.rows(replay)
        try check(state(midway, .developer) == .complete && state(midway, .cachesLogs) == .waiting && state(midway, .filesTrash) != .complete
                  && midway[0].checked == 2 && midway[0].places == caches.count,
                  "Developer completes first in core's order while Caches & Logs still waits")
        for update in updates[(developerEnds + 1)...] { replay.observe(update) }
        let end = SmartCleanFamilyRow.rows(replay)
        try check(end.allSatisfy { $0.state == .complete && $0.line == "Complete" && $0.checked == $0.places } && replay.currentID == nil,
                  "core's last update completes every family")
    }

    /// An update can be lost on its way to the main actor: no family completes from a guess, and the next update's `category` or the
    /// scan's end catches up.
    private static func aDroppedUpdateNeverCompletesAFamilyEarly() throws {
        let files = SmartCleanFamilyRow.places(of: .filesTrash)
        let order = coreOrder()
        let updates = coreUpdates(order) { _ in 0 }
        let lastFile = order.lastIndex { files.contains($0) }!
        let firstFile = order.firstIndex { files.contains($0) }!
        var tracker = SmartCleanScanTracker()
        // The update naming the first Files & Trash place and the one after it are lost: that place is never named as current or finished.
        for (index, update) in updates.enumerated() where index != firstFile && index != firstFile + 1 && index < lastFile {
            tracker.observe(update)
        }
        tracker.observe(updates[lastFile])
        try check(state(SmartCleanFamilyRow.rows(tracker), .filesTrash) == .checking(place: "Label \(order[lastFile])"),
                  "a family with a place core never confirmed is not complete")
        tracker.observe(updates[lastFile + 1])
        try check(SmartCleanFamilyRow.rows(tracker).allSatisfy { $0.state == .complete }, "core's last update completes it")
        var caught = SmartCleanScanTracker()
        for (index, update) in updates.enumerated() where index != firstFile && index < firstFile + 2 { caught.observe(update) }
        try check(caught.checkedIDs.contains(order[firstFile]), "the next update's finished place catches up a lost one")
    }

    /// SC-U21: a family core has left part way says how far it got, `<n> of <m> places`, in the model; the view only draws `line`.
    private static func aPartCheckedFamilySaysHowManyPlaces() throws {
        let order = coreOrder()
        let updates = coreUpdates(order) { _ in 0 }
        let caches = SmartCleanFamilyRow.places(of: .cachesLogs).count
        var tracker = SmartCleanScanTracker()
        try check(SmartCleanFamilyRow.rows(tracker).allSatisfy { $0.line == "Waiting…" }, "before core's first update every family reads Waiting…")
        tracker.observe(updates[0])
        tracker.observe(updates[1])
        let rows = SmartCleanFamilyRow.rows(tracker)
        try check(rows[0].family == .cachesLogs && rows[0].state == .waiting && rows[0].line == "1 of \(caches) places",
                  "Caches & Logs, one place checked and core on Developer, reads 1 of \(caches) places: \(rows[0].line)")
        try check(rows[2].family == .filesTrash && rows[2].line == "Waiting…", "a family with nothing checked still reads Waiting…")
        try check(SmartCleanFamilyRow(family: .filesTrash, state: .waiting, foundBytes: 0, checked: 1, places: 1).line == "1 of 1 place",
                  "one place is singular")
    }

    // MARK: Results fixtures

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe, evidence: [FfiEvidence] = []) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path, evidence: evidence)
    }

    /// As SmartCleanCardsTests: App Caches and Package Caches rebuild themselves, Project Output has an idle and an active project, Old
    /// Agent Versions an old Codex version (unticked) and an old agent release (ticked), Old Downloads, the Trash and Android SDK (here a prune) start unticked; the Trash holds
    /// one large entry and nine more.
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one"), item("uc-2", 200, "/c/a/two")]),
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo")]),
            T.category("codex-releases", risk: .review, candidates: [item("cx-1", 4000, "/h/codex", risk: .review)], comesBack: .redownload),
            T.category("agent-releases", candidates: [item("ar-1", 50, "/h/agent-releases")], comesBack: .redownload),
            T.category("android-sdk", risk: .review, desktop: .removeWithTool, candidates: [item("sdk-1", 5000, "/u/Library/Android/sdk/system-images", risk: .review)],
                       comesBack: .redownload, prunes: true),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 2000, "/u/dl", risk: .review)], comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash,
                       candidates: [item("trash-1", 3000, "/u/.Trash", evidence: [.trashEntry(name: "a.mov", bytes: 2000, addedAt: nil),
                                                                               .trashRest(count: 9, bytes: 1000)])],
                       comesBack: .notRecoverable),
        ]
    }

    private static func scanned(_ categories: [FfiCleanCategory]? = nil) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories ?? universe())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func results(_ clean: CleanState) -> SmartCleanRefreshResults {
        SmartCleanRefreshResults.make(clean: clean, appName: .processNames)
    }

    private static func row(_ results: SmartCleanRefreshResults, _ id: String) throws -> SmartCleanResultRow {
        guard let row = results.rows.first(where: { $0.id == id }) else { throw CheckFailure(message: "no row \(id): \(results.rows.map(\.id))") }
        return row
    }

    // MARK: Results

    private static func theBandIsTheRoundButtonsSumWithItsMarks() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let shown = results(clean)
        let added = shown.layout.cards.reduce(UInt64(0)) { $0 + $1.selectedBytes }
        try check(shown.band.bytes == 300 + 300 + 50 && shown.band.bytes == added && shown.band.bytes == shown.layout.sumBytes,
                  "FG4/HC32: the band is the selected groups' figures added up: \(shown.band.bytes)")
        try check(shown.band.figureText == CleanFigure.amount(650, mark: .exact) && shown.band.cleanTitle == "Clean \(shown.band.figureText)…"
                  && shown.band.canClean && SmartCleanBand.label == "Ready to clean", "the band reads the figure, its label and Clean <figure>")
        clean.toggle(card: "android-sdk")
        let prune = results(clean).band
        try check(prune.figure.mark == .upTo && prune.figureText.hasPrefix("up to ") && prune.cleanTitle == "Clean \(prune.figureText)…"
                  && prune.bytes == 650 + 5_000, "FG5: a ticked prune makes the band and Clean read up to: \(prune.cleanTitle)")
        for row in results(clean).rows where row.check != .off { clean.toggle(card: row.id) }
        let none = results(clean).band
        try check(none.figureText == "0 KB" && none.cleanTitle == "Clean" && !none.canClean && none.sidebarWords == nil,
                  "nothing ticked: 0 KB and a Clean that does nothing")
        let (held, _, cleanupHeld) = await scanned(universe() + [T.category("browser-caches", status: .appRunning(app: "Google Chrome"))])
        defer { cleanupHeld() }
        let floor = results(held)
        try check(floor.band.figure.mark == .atLeast && floor.band.figureText.hasSuffix("+"),
                  "FG5: a group an open app kept from the scan makes the band a floor: \(floor.band.figureText)")
        try check(floor.heldLine == "Quit Google Chrome to scan Browser Caches.", "SC-U32: the held-back line is today's (HC35–HC38)")
    }

    private static func rowsAreTheGroupsLargestFirst() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let shown = results(clean)
        try check(shown.rows.map(\.id) == ["android-sdk", "agent-versions", "trash", "downloads-old", "user-caches", "pkg"]
                  && shown.rows.map(\.id) == shown.layout.cards.map(\.id), "SL4: one row per group with something found, largest first")
        let caches = try row(shown, "user-caches")
        try check(caches.name == "App Caches" && caches.line == .caption("Apps recreate these when needed") && caches.items == "2 items"
                  && caches.check == .on && caches.figure == CleanFigure.amount(300, mark: .exact) && caches.of == nil,
                  "a row: name, the catalogue's caption, its items, its figure, ticked")
        try check(caches.outcome == "Rebuilds itself" && !caches.outcomeWarns
                  && caches.found?.names == "two \(CleanCopy.bytes(200)) · one \(CleanCopy.bytes(100))" && caches.found?.more == nil,
                  "a row says what cleaning it costs and names its largest items, largest first: \(caches.outcome), \(caches.foundLine)")
        let ai = try row(shown, "agent-versions")
        try check(ai.check == .mixed && ai.figure == CleanFigure.amount(50, mark: .exact) && ai.of == "of \(CleanFigure.amount(4_050, mark: .exact))",
                  "SL5: a partly ticked group reads x of y: \(ai.figure) \(ai.of ?? "")")
        let sdk = try row(shown, "android-sdk")
        try check(sdk.figure.hasPrefix("up to ") && sdk.check == .off, "FG5: a prune reads up to and starts unticked (HC13)")
        let trash = try row(shown, "trash"), packages = try row(shown, "pkg")
        try check(trash.itemCount == 10 && packages.items == "1 item",
                  "the Trash counts its top-level items, as Review lists them; a folder group its folders")
        try check(trash.outcome == "Can’t undo" && trash.outcomeWarns && trash.found == nil && trash.foundLine == "10 items",
                  "the Trash warns and names nothing: its line is its count")
        try check(packages.found?.text == "cargo" && packages.outcome == "Downloads again",
                  "one item alone is named without its size, which is the row's figure: \(packages.foundLine)")
        try check(ai.found?.names == "codex \(CleanCopy.bytes(4_000)) · agent-releases \(CleanCopy.bytes(50))" && ai.found?.more == nil,
                  "a partly ticked row names what a tick on it takes, the whole of its `of`: \(ai.foundLine)")
        let many = SmartCleanFound(largest: [("a", "3 GB"), ("b", "2 GB"), ("c", "1 GB")], count: 9)
        try check(many?.names == "a 3 GB · b 2 GB" && many?.more == "7 more" && many?.text == "a 3 GB · b 2 GB · 7 more"
                  && SmartCleanFound(largest: [], count: 0) == nil, "two items are named, the rest are counted")
        // Owner, 2026-12-12: a cache its tool prunes is named with `up to`, since the row's figure leaves it out.
        let mixed = [T.category("cargo", candidates: [T.candidate("cargo-1", size: 700, path: "/d/cargo")], comesBack: .redownload),
                     T.category("pnpm", risk: .review, desktop: .removeWithTool, candidates: [T.candidate("pnpm-1", risk: .review, size: 1_300, path: "/d/pnpm")],
                                comesBack: .redownload, prunes: true)]
        let line = SmartCleanFound.make(click: CleanRemoval(candidateIDs: ["cargo-1", "pnpm-1"]), categories: mixed, count: 2, mode: .permanent)
        try check(line?.names == "pnpm up to \(CleanCopy.bytes(1_300)) · cargo \(CleanCopy.bytes(700))",
                  "a pruned cache reads up to its size, a measured one its size: \(line?.names ?? "nil")")
        try check(shown.allCheck == .mixed && shown.selectedCount == 3 && shown.footer == "3 of 6 selected · \(shown.band.figureText)"
                  && shown.canReviewSelected, "the footer: N of M selected · the band's figure")
    }

    /// SL4, SC-U31: Size ranks by what a tick takes (`y`), so a partly ticked row that leads with its part (`x of y`) keeps its place, and
    /// no tick moves a row; Name sorts A to Z.
    private static func aTickNeverMovesARowAndNameSortsAToZ() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let shown = results(clean)
        let order = shown.rows.map(\.id)
        try check(shown.rows(sortedBy: .size).map(\.id) == order && SmartCleanSort.size.title == "Sort by Size",
                  "Sort by Size is the model's order")
        let ai = try row(shown, "agent-versions")
        try check(ai.check == .mixed && order.firstIndex(of: "agent-versions") == 1,
                  "a partly ticked group ranks by its whole, not by the part it leads with: \(ai.figure) \(ai.of ?? "")")
        clean.toggle(card: "agent-versions")
        clean.toggle(card: "user-caches")
        clean.toggle(card: "android-sdk")
        try check(results(clean).rows.map(\.id) == order, "SL4: ticks never move a row: \(results(clean).rows.map(\.id))")
        let names = results(clean).rows(sortedBy: .name).map(\.name)
        try check(names == ["Android SDK", "App Caches", "Old Agent Versions", "Old Downloads", "Package Caches", "Trash"]
                  && SmartCleanSort.name.title == "Sort by Name", "Sort by Name: A to Z: \(names)")
    }

    private static func theChevronOpensReviewAndTicksNothing() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        let before = clean.selection
        var opened: [String] = []
        for row in results(clean).rows { SmartCleanRefreshResults.perform(row.click, in: clean) { opened.append($0) } }
        try check(opened == results(clean).rows.map(\.id) && clean.selection == before,
                  "RM3: a row's `›` and Return (`row.click`) open Review on that group and change no tick (the page wires a click anywhere else on the row, and Space, to the tick box, RM2)")
        let shown = try row(results(clean), "user-caches")
        try check(shown.itemsAction == "Show items", "RM3: the `›` tooltip reads Show items")
        let output = try row(results(clean), "user-caches")
        SmartCleanRefreshResults.perform(output.tickBox, in: clean) { opened.append($0) }
        let clicked = try row(results(clean), "user-caches")
        try check(clean.selection.isDisjoint(with: ["uc-1", "uc-2"]) && clean.selection.contains("cargo-1") && clicked.check == .off && opened.count == results(clean).rows.count,
                  "SL6, RM2: the tick box, which a click anywhere on the row now is, clears a ticked group and opens nothing")
        SmartCleanRefreshResults.perform(output.tickBox, in: clean) { _ in }
        try check(clean.selection.isSuperset(of: ["uc-1", "uc-2", "cargo-1"]), "and ticks what its figure counts again while keeping the other groups")
        await engine.holdDiscovery()
        let rescan = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        let locked = clean.selection
        SmartCleanRefreshResults.perform(output.tickBox, in: clean) { _ in }
        results(clean).tickAll(in: clean)
        try check(clean.selection == locked, "RP12/SC-F41: ticks are locked while a scan runs")
        await engine.releaseDiscovery()
        await rescan?.value
    }

    /// B7: the `›` of `Browser Caches` opens the Browsers page in place of Review and ticks nothing; its tick box, and a click on the row,
    /// still tick what its figure counts.
    private static func browserCachesOpensTheBrowsersPage() async throws {
        let caches = T.category("browser-caches", risk: .review, candidates: [
            item("bc-default", 300, "/Users/alice/Library/Caches/Google/Chrome/Default/Cache", risk: .review),
            item("bc-work", 200, "/Users/alice/Library/Caches/Google/Chrome/Profile 1/Cache", risk: .review),
        ])
        let (clean, _, cleanup) = await scanned(universe() + [caches])
        defer { cleanup() }
        let browsers = try row(results(clean), "browser-caches")
        try check(browsers.click == .open(.browsers) && browsers.itemsAction == "Open Browsers", "Browser Caches' `›` opens Browsers (RM3)")
        try check(results(clean).rows.filter { $0.id != "browser-caches" }.allSatisfy { $0.click == .review(cardID: $0.id) },
                  "every other group still opens Review")
        let before = clean.selection
        var pages: [AppState.Screen] = [], reviewed: [String] = []
        SmartCleanRefreshResults.perform(browsers.click, in: clean, openPage: { pages.append($0) }, openReview: { reviewed.append($0) })
        try check(pages == [.browsers] && reviewed.isEmpty && clean.selection == before, "the click opens Browsers, no Review, no tick")
        try check(browsers.check == .on && Set(["bc-default", "bc-work"]).isSubset(of: before), "the scan ticked both profiles' caches ahead")
        SmartCleanRefreshResults.perform(browsers.tickBox, in: clean, openPage: { pages.append($0) }, openReview: { reviewed.append($0) })
        try check(clean.selection.isDisjoint(with: ["bc-default", "bc-work"]) && pages == [.browsers], "the tick box clears the group and opens nothing")
        SmartCleanRefreshResults.perform(browsers.tickBox, in: clean) { _ in }
        let ticked = try row(results(clean), "browser-caches")
        try check(ticked.check == .on && ticked.figure == CleanFigure.amount(500, mark: .exact), "and ticks its figure again: \(ticked.figure)")
    }

    private static func tickAllSelectsAllOrClearsAll() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        results(clean).tickAll(in: clean)
        let all = results(clean)
        try check(all.allCheck == .on && all.rows.allSatisfy { $0.check == .on } && clean.selection.isSuperset(of: ["cx-1", "ar-1", "sdk-1", "trash-1"]),
                  "from mixed, tick-all ticks every group whole: \(all.rows.map { "\($0.id) \($0.check)" })")
        try check(all.band.bytes == all.layout.cards.reduce(UInt64(0)) { $0 + $1.selectedBytes }, "and the band follows")
        all.tickAll(in: clean)
        let cleared = results(clean)
        try check(cleared.allCheck == .off && cleared.rows.allSatisfy { $0.check == .off } && cleared.selectedCount == 0
                  && !cleared.canReviewSelected, "with every group ticked, tick-all clears them all")
        cleared.tickAll(in: clean)
        try check(results(clean).allCheck == .on, "from none, it ticks them all")
    }

    private static func aRunsInUseItemsNameTheirApp() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: ["uc-1", "uc-2", "cargo-1"])
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        let results = [
            FfiRemovalResult(candidateId: "uc-1", categoryId: "user-caches", path: "/c/a/one", sizeBytes: 100,
                             outcome: .skipped(reason: .appRunning, detail: "Slack"), extent: .notRemoved, cause: .inUse),
            FfiRemovalResult(candidateId: "uc-2", categoryId: "user-caches", path: "/c/a/two", sizeBytes: 200, outcome: .deleted,
                             extent: .removed, bytesFreed: 200),
            FfiRemovalResult(candidateId: "cargo-1", categoryId: "cargo", path: "/d/cargo", sizeBytes: 300,
                             outcome: .failed(reason: .deleteFailed, detail: "Resource busy", sourceStillPresent: true), extent: .notRemoved,
                             cause: .inUse),
        ]
        var report = T.removal(results.map(\.outcome))
        report.results = results
        await engine.answerRemoval(with: report)
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        let after = Self.results(clean)
        let caches = try row(after, "user-caches"), packages = try row(after, "pkg"), untouched = try row(after, "downloads-old")
        try check(caches.line == .inUse("\(CleanCopy.bytes(100)) in use by Slack"),
                  "HC4/SC-U71: what an open app kept reads <size> in use by <app>: \(caches.line.text)")
        try check(packages.line == .inUse("\(CleanCopy.bytes(300)) in use by an open app"),
                  "a busy item with no app named reads an open app")
        try check(untouched.line == .caption("Not opened for 30+ days · moves to the Trash"),
                  "a group the run did not touch keeps its caption")
        let named = SmartCleanRefreshResults.make(clean: clean, appName: OpenAppName { $0 == "Slack" ? "Slack Beta" : nil })
        let renamed = try row(named, "user-caches")
        try check(renamed.line.text.hasSuffix("in use by Slack Beta"), "apps read by their Dock name (HC36)")
        try check(SmartCleanRefreshResults.heldBy("launchd_sim", needsAdmin: true, appName: .processNames) == "Xcode or a simulator"
                  && CleanCopy.simulatorBusy.hasPrefix(SmartCleanRefreshResults.simulatorHolder),
                  "a root-owned simulator cache skipped as busy names Xcode or a simulator, never launchd_sim (CleanCopy.outcome)")
        try check(SmartCleanRefreshResults.heldBy("Slack", needsAdmin: false, appName: .processNames) == "Slack", "any other item names its app")
    }

    private static func selectedToCleanKeepsWhatWasSelectedWhenItOpened() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let opened = results(clean)
        let list = SmartCleanSelectedToClean(opening: opened)
        try check(list.cardIDs == ["agent-versions", "user-caches", "pkg"], "SC-F40: exactly the groups selected when it opened, in the table's order")
        let sections = list.sections(in: opened, clean: clean)
        try check(sections.map(\.row.id) == list.cardIDs && sections.allSatisfy { $0.review.cardID == $0.row.id },
                  "each a section with its folders as Review builds them")
        try check(Set(sections.first { $0.row.id == "agent-versions" }?.review.sections.flatMap(\.rows).map(\.id) ?? []) == ["cx-1", "ar-1"],
                  "a section lists its group's items, ticked or not")
        try check(list.footer(in: opened, clean: clean) == "4 of 5 folders · \(opened.band.figureText)",
                  "the footer: N of M folders · the band's figure")
        let packages = try row(opened, "pkg")
        SmartCleanRefreshResults.perform(packages.tickBox, in: clean) { _ in }
        let unticked = results(clean)
        let kept = list.sections(in: unticked, clean: clean)
        try check(kept.map(\.row.id) == list.cardIDs && kept.first { $0.row.id == "pkg" }?.row.check == .off,
                  "a group unticked there keeps its section until the panel closes")
        try check(list.footer(in: unticked, clean: clean) == "3 of 5 folders · \(unticked.band.figureText)"
                  && SmartCleanSelectedToClean(opening: unticked).cardIDs == ["agent-versions", "user-caches"], "only a new opening drops it")
        guard let ai = kept.first(where: { $0.row.id == "agent-versions" }), let model = ai.review.sections.flatMap(\.rows).first(where: { $0.id == "cx-1" }) else {
            throw CheckFailure(message: "the model's row")
        }
        ai.review.toggle(model, in: clean)
        try check(results(clean).band.bytes == unticked.band.bytes + 4_000, "AC-SC4: a tick there changes the band's figure")
    }

    /// SC-F40, SC-F41, RP13: `Review Selected…` opens `Selected to clean` on the groups selected now, frozen; a group's tick there is the
    /// table's tick box, so the band follows and the section stays; the `›` of a row in the table switches the modal to that group; ✕ closes;
    /// nothing shows while a run goes or the table is not on screen; ticks lock while a scan runs.
    private static func theReviewColumnFreezesSwitchesAndCloses() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        let cards = { results(clean).layout.cards }
        var column = SmartCleanReviewColumn(card: "trash")
        column.reviewSelected(results(clean))
        let opened = SmartCleanSelectedToClean(opening: results(clean))
        try check(column.card == nil && column.selected?.cardIDs == ["agent-versions", "user-caches", "pkg"]
                  && column.shown(table: true, phase: clean.phase, cards: cards()) == .selected(opened),
                  "Review Selected… opens Selected to clean on the groups ticked now, and the group's panel gives way")
        let before = results(clean).band.bytes
        let caches = try row(results(clean), "user-caches")
        // The group head's tick is the table's tick box.
        SmartCleanRefreshResults.perform(caches.tickBox, in: clean) { _ in }
        try check(results(clean).band.bytes == before - 300 && column.selected == opened
                  && column.selected?.sections(in: results(clean), clean: clean).map(\.row.id) == opened.cardIDs,
                  "a group's tick there changes the band at once, and its section stays until the panel closes")
        try check(column.shown(table: true, phase: clean.phase, cards: cards())?.groupID == nil, "Selected to clean marks no row in the table")
        column.review("trash")
        try check(column.selected == nil && column.shown(table: true, phase: clean.phase, cards: cards()) == .group("trash"),
                  "RM3: a row's `›` in the table switches the modal to that group")
        column.reviewSelected(results(clean))
        try check(column.selected?.cardIDs == ["agent-versions", "pkg"], "opening again lists what is selected then")
        try check(column.shown(table: true, phase: .executing, cards: cards()) == nil && column.shown(table: false, phase: clean.phase, cards: cards()) == nil
                  && column.shown(table: true, phase: clean.phase, cards: cards().filter { !["agent-versions", "pkg"].contains($0.id) }) == nil,
                  "RP13: nothing shows while a run goes, while the table is off screen, or once none of its groups is in the table")
        column.close()
        try check(column == SmartCleanReviewColumn() && column.shown(table: true, phase: clean.phase, cards: cards()) == nil, "✕ closes it")
        for row in results(clean).rows where row.check != .off { clean.toggle(card: row.id) }
        column.reviewSelected(results(clean))
        try check(column.selected == nil, "with nothing ticked, Review Selected… opens nothing")
        clean.toggle(card: "pkg")
        column.reviewSelected(results(clean))
        await engine.holdDiscovery()
        let rescan = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        let locked = clean.selection
        let packages = try row(results(clean), "pkg")
        SmartCleanRefreshResults.perform(packages.tickBox, in: clean) { _ in }
        try check(clean.selection == locked && column.shown(table: true, phase: clean.phase, cards: cards()) != nil,
                  "SC-F41: a rescan keeps the panel and locks its ticks")
        await engine.releaseDiscovery()
        await rescan?.value
    }

    // MARK: Sidebar

    private static func theSidebarExtendsTodaysMark() throws {
        let rule = { (today: SidebarMark?, mode: SmartCleanMode, words: String?) in SmartCleanSidebar.mark(today: today, mode: mode, words: words, kept: nil) }
        let kept = SmartCleanSidebar.mark(today:mode:words:kept:)
        try check(rule(.failed, .results, "1 KB") == .failed, "an unseen failure keeps its triangle (SR1)")
        try check(rule(.running(count: 1), .results, "1 KB") == .running(count: 1), "a clean from Results is the spinner (SD28)")
        try check(rule(.running(count: 1), .scanning, nil) == .running(count: 1), "a scan is the spinner")
        try check(rule(nil, .results, "up to 2.1 GB") == .result("up to 2.1 GB"), "SC-U05: on Results the selection's figure, page open or not")
        try check(rule(.result("up to 1.6 GB"), .results, nil) == nil, "nothing ticked: nothing, not an older figure")
        try check(rule(.result("up to 1.6 GB"), .idle, nil) == .result("up to 1.6 GB") && rule(nil, .idle, nil) == nil,
                  "outside Results the row is today's (an unseen result from a scan elsewhere stays, SD17)")
        try check(kept(nil, .idle, nil, "16 GB+") == .result("16 GB+"), "no results this session: the last scan kept across launches")
        try check(kept(.result("2 GB"), .idle, nil, "16 GB+") == .result("2 GB") && kept(.running(count: 1), .scanning, nil, "16 GB+") == .running(count: 1)
                  && kept(nil, .results, nil, "16 GB+") == nil, "an unseen result, a scan and this session's results all come before it")
    }

    private static func theSidebarFollowsTheScanTheCleanAndTheSelection() async throws {
        let engine = FakeCleanEngine()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-refresh-\(UUID().uuidString)")
        let suite = "tinysift-refresh-sidebar"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        state.screen = state.cleanRow
        await engine.useCategories(universe())
        try check(SmartCleanSidebar.mark(in: state) == nil, "idle, never scanned: nothing")
        await engine.holdDiscovery()
        let scan = state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        try check(SmartCleanSidebar.mark(in: state) == .running(count: 1), "AC-SC12: the spinner while a scan runs")
        await engine.releaseDiscovery()
        await scan?.value
        let band = SmartCleanRefreshResults.make(clean: state.clean, appName: .processNames).band
        try check(state.sidebarMark(of: state.cleanRow) == nil && SmartCleanSidebar.mark(in: state) == .result(band.figureText),
                  "AC-SC12: on Results the selection's figure, even with the page open where today's row is blank")
        state.clean.toggle(card: "android-sdk")
        let prune = SmartCleanRefreshResults.make(clean: state.clean, appName: .processNames).band
        try check(SmartCleanSidebar.mark(in: state) == .result(prune.figureText) && prune.figureText.hasPrefix("up to "), "it follows the ticks")
        await state.clean.requestPreview()?.value
        guard let preview = state.clean.preview, state.clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        await engine.holdRemoval()
        let run = state.clean.finishConfirmation(true, previewId: preview.previewId)
        try check(SmartCleanSidebar.mark(in: state) == .running(count: 1), "AC-SC12: the spinner while a clean runs")
        await engine.releaseRemoval()
        await run?.value
    }

    // MARK: Rescan and Elapsed (SC-F20, SC-F22, section 3.11; plan task 06b)

    private static func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw CheckFailure(message: "the scan never reached the state the check waits for")
    }

    private static func page(_ clean: CleanState) -> SmartCleanRefreshState {
        SmartCleanRefreshState.of(clean, status: SmartCleanStatus.of(clean), ranHere: SmartCleanRefreshState.ranHere(clean))
    }

    /// A rescan from Results (ledger SR-19, replacing RP12's table kept up): the page turns to the hero, whose Stop cancels the scan as
    /// today's Stop does and goes back to the results that stood (SC-F22). Pressing scan again meanwhile (⌘R, Scan Again, the held
    /// line) queues nothing, where today's scan call would queue a second full scan behind it.
    private static func aRescanFromResultsIsTheHeroAndNeverQueuesASecond() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        typealias R = SmartCleanRefreshPageRules
        try check(page(clean) == .results && R.showsRescan(state: page(clean)), "Results: the header's rescan")
        await engine.holdDiscovery()
        R.scan(clean)
        try check(clean.phase == .scanning && page(clean) == .scanning && !R.showsRescan(state: page(clean)),
                  "while the rescan runs the page is the hero, as a first scan")
        R.scan(clean)
        try check(clean.queuedScanIDs.isEmpty, "a second press queues nothing: \(clean.queuedScanIDs.count) queued")
        clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        try check(!clean.queuedScanIDs.isEmpty, "the guard is what keeps it out: today's call would have queued a second full scan")
        let token = clean.token
        R.stop(clean)
        try check(token?.isCancelled() == true && clean.queuedScanIDs.isEmpty, "Stop cancels the scan and drops what waited (SN6)")
        await engine.releaseDiscovery()
        try await until { clean.phase == .ready }
        for _ in 0..<20 { await Task.yield() }
        let discovered = await engine.callLog.filter { $0 == "discover" }.count
        try check(discovered == 2 && clean.phase == .ready, "the first scan and the rescan, nothing after: \(discovered) scans")
        try check(page(clean) == .results && R.showsRescan(state: page(clean)), "a stopped rescan goes back to the results that stood")
        try check(!R.showsRescan(state: .idle) && !R.showsRescan(state: .done) && !R.showsRescan(state: .cleaning),
                  "the header control is Results' only (SC-U02)")
    }

    /// SC-F20: `Elapsed` counts from the scan's start, which `CleanState` keeps from the moment the scan starts, on its own clock (a check
    /// pins it), so a page made again mid-scan (the person left and came back) reads the same start, not zero; the next scan starts its own.
    private static func theScanKeepsItsStartWhereTheScanLives() async throws {
        var clock = Date(timeIntervalSince1970: 1_000_000)
        let (clean, engine, _, cleanup) = T.make(now: { clock })
        defer { cleanup() }
        await engine.useCategories(universe())
        try check(clean.scanStartedAt == nil, "no scan, no start")
        await engine.holdDiscovery()
        let pressed = clock
        SmartCleanRefreshPageRules.scan(clean)
        clock = clock.addingTimeInterval(65)
        guard let started = clean.scanStartedAt else { throw CheckFailure(message: "the scan kept no start") }
        try check(started == pressed && page(clean) == .scanning, "the start is the state's clock when Start was pressed: \(started)")
        try await Task.sleep(nanoseconds: 30_000_000)
        try check(clean.scanStartedAt == started, "a page made again mid-scan reads the same start")
        let figures = SmartCleanScanFigures(tracker: clean.scanTracker, startedAt: started, now: clean.currentDate)
        try check(figures.elapsed == "1 min 05 s", "Elapsed counts from that start on the same clock: \(figures.elapsed)")
        await engine.releaseDiscovery()
        try await until { clean.phase == .ready }
        try check(clean.scanStartedAt == started, "the finished scan keeps its start")
        SmartCleanRefreshPageRules.scan(clean)
        try await until { clean.phase == .ready }
        try check(clean.scanStartedAt == clock, "the next scan starts its own: \(String(describing: clean.scanStartedAt))")
    }
}
