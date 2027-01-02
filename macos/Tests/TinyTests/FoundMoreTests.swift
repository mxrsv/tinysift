import Foundation
import TinyEngine

/// Everything Smart Clean found, beside what is ready to clean (spec 2026-12-27-found-more-unticked). Fakes only: no app is asked to quit
/// and nothing is cleaned.
@MainActor enum FoundMoreTests {
    static func run() async throws {
        try eachHasAGroupOfItsOwn()
        try await onlySmartCleanAsksForMore()
        try await aScanTicksNothingItAdds()
        try await theSheetHasTwoSections()
        try await xcodesBuildFilesLeadToProjects()
        try await noRowMovesUnderATick()
        try await unknownCachesAreAGroupOfTheirOwn()
        try await theTileSaysBothFigures()
        try await aKeptScanKeepsItsTotal()
        try await aRelaunchedTileSaysTheSame()
        try await onlyAStoreLeftReadsTheSameEverywhere()
        try await selectAllLeavesThemToTheirOwnTick()
        try await theAddedGroupsSayWhatTheyAre()
        try await aRunningPackageIsListedWithItsReason()
        try await oneSectionNeedsNoHeading()
        try await aSystemUsedSinceLosesItsTick()
        try await aStoreIsTickedByHand()
        try await theBoxLeavesASystemInUse()
        print("PASS: 18 found more checks (each added group apart and none twice, asked for by Smart Clean only, nothing added starts "
              + "ticked, two sections with open apps in one line, Xcode's build files in no total, a tick moves no row, caches of unknown apps apart, the tile's two figures and "
              + "its bar, a kept scan's total on the sheet and the tile, a store alone, "
              + "Select all leaving them out, the added groups' words, a running package locked, one list without headings, a system used since "
              + "its tick unticked, a store ticked by hand, the box leaving a system in use beside one nothing uses)")
    }

    private typealias T = CleanTests
    private typealias C = CleanCatalog
    private struct CheckFailure: Error { let message: String; init(_ message: String) { self.message = message } }

    private static let added: Set<String> = [FoundMore.simulatorsID, FoundMore.unknownID, FoundMore.npxID, FoundMore.pnpmID]
    /// What `found` holds in all, pnpm's store left out, and what of it a scan ticks.
    private static let total: UInt64 = 14_400, ready: UInt64 = 2_500, openBytes: UInt64 = 4_000

    private static func amount(_ bytes: UInt64) -> String { CleanFigure.amount(bytes, mark: .exact) }

    /// App Caches 2,000 and 900 no app claims, npm 500, a system two simulators use 6,000, an unavailable simulator 300, npx 700, a pnpm
    /// store of up to 5,000; Chrome holds 2,500 and sccache 1,500.
    private static func found() -> [FfiCleanCategory] {
        var caches = T.category("user-caches", candidates: [
            T.candidate("uc-1", size: 2_000, path: "/c/uc-1"),
            T.candidate("uc-2", size: 900, path: "/c/uc-2", evidence: [.owningAppUnknown]),
        ])
        caches.held = [FfiHeldCache(path: "/c/Mozilla.sccache", process: "sccache", sizeBytes: 1_500)]
        var browsers = T.category("browser-caches")
        browsers.held = [FfiHeldCache(path: "/c/Google/Chrome", process: "Google Chrome", sizeBytes: 2_500)]
        return [
            caches, browsers,
            T.category("npm", candidates: [T.candidate("npm-1", size: 500, path: "/u/.npm/_cacache")], comesBack: .redownload),
            T.category("simulator-runtimes", risk: .review, desktop: .requestRemoval, candidates: [
                T.candidate("sr-1", risk: .review, size: 6_000, path: "<simulator-runtime:1>",
                            evidence: [CleanRemovalTests.runtimeEvidence, .simulatorsUse(count: 2)]),
            ], comesBack: .redownload),
            T.category("simulator-devices", desktop: .removeWithTool, candidates: [T.candidate("sd-1", size: 300, path: "<simulator-device:1>")]),
            T.category("npx-packages", risk: .review, candidates: [
                T.candidate("nx-1", risk: .review, size: 700, path: "/u/.npm/_npx/0a1b", evidence: [.npxPackages(names: ["a", "b", "c", "d"])]),
            ], comesBack: .redownload),
            T.category("pnpm", risk: .review, desktop: .removeWithTool, candidates: [
                T.candidate("pn-1", risk: .review, size: 5_000, path: "/u/Library/pnpm/store/v11", upperBound: true),
            ], comesBack: .redownload, prunes: true),
        ]
    }

    private static func scanned(_ categories: [FfiCleanCategory] = found()) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func review(_ clean: CleanState) -> BoardReview {
        BoardReview.make(clean: clean, busy: false, now: Date(), appName: OpenAppName { _ in nil }, xcode: .absent,
                         heldLine: { SmartCleanHeldCaches.Line(held: $0, action: .quit) })
    }

    private static func tile(_ clean: CleanState) -> BoardClean {
        BoardClean(phase: .results, cards: SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).cards, lastScan: clean.lastScan,
                   pills: Dictionary(C.smartCards.map { ($0.card.id, $0.card.pill) }, uniquingKeysWith: { first, _ in first }),
                   cleanable: true, held: FoundMore.heldBytes(in: clean), now: Date())
    }

    private static func eachHasAGroupOfItsOwn() throws {
        let offered = C.offeredIDs, cards = C.smartCards
        try check(C.card(containing: "simulator-runtimes")?.id == FoundMore.simulatorsID && C.card(containing: "pnpm")?.id == FoundMore.pnpmID
                  && C.card(containing: "npx-packages")?.id == FoundMore.npxID, "each has its own group")
        try check(C.card(containing: "simulator-devices")?.id == "xc" && C.card(containing: "npm")?.id == "pkg", "the rest stay where they were")
        try check(Set(cards.map(\.card.id)).count == cards.count, "no group twice: \(cards.map(\.card.id))")
        try check(added.isSubset(of: cards.map(\.card.id)), "every added group is offered")
        try check(added.allSatisfy { C.cardNames[$0] != nil && SmartCleanGroupSymbol.symbols[$0] != nil }, "with a name and a symbol")
        try check(C.plainNames["npx-packages"] != nil && CleanCardsAdapter.toolLabels["npx-packages"] != nil, "npx has its names")
        try check(Set(offered).count == offered.count, "no category twice")
        try check(C.startsSelected.isDisjoint(with: FoundMore.notTickedAhead), "neither is ticked ahead")
    }

    private static func onlySmartCleanAsksForMore() async throws {
        let (_, scanEngine, scanCleanup) = await scanned()
        defer { scanCleanup() }
        let smart = await scanEngine.requestedOptions
        try check(!smart.isEmpty && smart.allSatisfy { $0.usedSimulatorRuntimes && $0.npxPackages }, "Smart Clean asks")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-found-more-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let engine = FakeCleanEngine()
        await engine.useCategories(found())
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let (_, _, _, cleanup) = T.make()
        defer { cleanup() }
        let page = CleanState(engine: engine, actions: actions, defaults: UserDefaults(suiteName: "tinysift-clean-check")!, recordsLastScan: false)
        await page.scan(categoryIDs: ["browser-caches"])?.value
        let asked = await engine.requestedOptions
        try check(!asked.isEmpty && asked.allSatisfy { !$0.usedSimulatorRuntimes && !$0.npxPackages }, "a page's own scan does not ask")
    }

    private static func aScanTicksNothingItAdds() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        try check(clean.selection == ["uc-1", "npm-1"], "what an app or a tool makes again, and nothing else: \(clean.selection)")
        try check(FoundMore.ready(in: clean) == ["user-caches", "pkg"], "\(FoundMore.ready(in: clean))")
        // A system no simulator uses, installed long ago, is Safe: it stays ticked ahead, as before.
        var unused = found()
        unused[3] = T.category("simulator-runtimes", desktop: .requestRemoval, candidates: [
            T.candidate("sr-2", size: 6_000, path: "<simulator-runtime:2>", evidence: [CleanRemovalTests.runtimeEvidence])], comesBack: .redownload)
        let (other, _, done) = await scanned(unused)
        defer { done() }
        try check(other.selection.contains("sr-2") && FoundMore.ready(in: other).contains(FoundMore.simulatorsID), "\(other.selection)")
    }

    private static func theSheetHasTwoSections() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let sheet = review(clean)
        guard let ready = sheet.sections?.ready, let rest = sheet.sections?.rest else { throw CheckFailure("no sections") }
        try check(ready.title == "Ready to clean" && ready.lines == [.group("user-caches"), .group("pkg")] && ready.total == amount(Self.ready),
                  "\(ready)")
        try check(rest.title == "Also found, not selected" && rest.total == amount(total - Self.ready), "\(rest)")
        try check(rest.lines == [.group("simulators"), .openApps, .group("unknown-caches"), .group("npx-packages"), .group("xc"), .group("pnpm")],
                  "largest first, and pnpm's last: \(rest.lines)")
        try check(sheet.sections?.openApps?.about == "Google Chrome, sccache · left alone while they run"
                  && sheet.sections?.openApps?.figure == CleanCopy.bytes(openBytes), "\(String(describing: sheet.sections?.openApps))")
        try check(sheet.rows.map(\.id) == ["user-caches", "pkg", "simulators", "unknown-caches", "npx-packages", "xc", "pnpm"],
                  "the rows follow the order drawn: \(sheet.rows.map(\.id))")
        try check(sheet.subtitle.contains(amount(total)), "the found figure holds what open apps do: \(sheet.subtitle)")
        try check(sheet.listedApps.isEmpty, "and no second line names them")
    }

    private static func xcodesBuildFilesLeadToProjects() async throws {
        typealias Build = FoundMoreSections.XcodeBuild
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        func sheet(_ build: Build?, folder: String? = nil, of clean: CleanState) -> BoardReview {
            BoardReview.make(clean: clean, busy: false, now: Date(), appName: OpenAppName { _ in nil }, xcode: .absent, folder: folder,
                             heldLine: { SmartCleanHeldCaches.Line(held: $0, action: .quit) }, xcodeBuild: build)
        }
        let plain = review(clean), with = sheet(Build(bytes: 3_400, scanned: true), of: clean)
        guard let lines = with.sections?.rest?.lines, let xcode = lines.firstIndex(of: .group("xc")) else { throw CheckFailure("no Xcode group") }
        try check(lines[xcode + 1] == .xcodeBuild && lines.filter { $0 != .xcodeBuild } == plain.sections?.rest?.lines, "right under Xcode's group: \(lines)")
        try check(with.sections?.rest?.total == plain.sections?.rest?.total && with.subtitle == plain.subtitle && with.rows == plain.rows, "in no total, and no group")
        let size = Build(bytes: 3_400, scanned: true), never = Build(bytes: nil, scanned: false), old = Build(bytes: nil, scanned: true)
        try check(size?.about == "Cleaned in Projects · not in the total" && size?.figure == CleanCopy.bytes(3_400), "\(String(describing: size))")
        try check(never?.about == "Cleaned in Projects · not scanned yet" && never?.figure == nil, "before a scan, no number")
        try check(old?.about == "Cleaned in Projects" && old?.figure == nil && Build(bytes: 0, scanned: true) == nil, "an old scan gives none, an empty one no line")
        try check(sheet(size, folder: "~/Developer", of: clean).sections?.xcodeBuild == nil, "a folder's Smart Clean takes them itself")
        let (ready, _, done) = await scanned([found()[2]])
        defer { done() }
        let only = sheet(size, of: ready)
        try check(only.sections?.rest?.lines == [.xcodeBuild] && only.sections?.rest?.total == "", "with all else ready, it is alone: \(String(describing: only.sections))")
        try check(sheet(never, of: ready).sections == nil, "and with no size it makes no second list")
    }

    private static func noRowMovesUnderATick() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let before = review(clean)
        clean.setTicks(in: ["pnpm", "user-caches", "npx-packages"], to: ["pn-1", "nx-1"])
        let after = review(clean)
        try check(after.rows.map(\.id) == before.rows.map(\.id), "\(after.rows.map(\.id))")
        try check(after.sections?.ready?.lines == before.sections?.ready?.lines && after.sections?.rest?.lines == before.sections?.rest?.lines, "nor a section")
        try check(after.sections?.rest?.title == "Also found", "what is ticked there is not said to be unticked")
        try check(after.sections?.ready?.total.hasSuffix(" of \(amount(ready))") == true, after.sections?.ready?.total ?? "nil")
        try check(tile(clean).foundBytes == total + 5_000, "a ticked store counts: \(tile(clean).foundBytes)")
    }

    private static func unknownCachesAreAGroupOfTheirOwn() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        func items(_ id: String) -> [String] { BoardReviewItems(clean: clean, cardID: id, home: "/u")?.items.map(\.row.id) ?? [] }
        try check(items("user-caches").count == 1 && items(FoundMore.unknownID).count == 1 && items("user-caches") != items(FoundMore.unknownID),
                  "each lists its own: \(items("user-caches")) \(items(FoundMore.unknownID))")
        let cards = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).cards
        try check(cards.first { $0.id == "user-caches" }?.availableBytes == 2_000 && cards.first { $0.id == FoundMore.unknownID }?.availableBytes == 900,
                  "no size twice")
        clean.toggle(card: FoundMore.unknownID)
        try check(clean.selection == ["uc-1", "uc-2", "npm-1"], "its click takes its own: \(clean.selection)")
        clean.toggle(card: FoundMore.unknownID)
        try check(clean.selection == ["uc-1", "npm-1"], "and gives back its own: \(clean.selection)")
    }

    private static func theTileSaysBothFigures() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let tile = tile(clean)
        try check(tile.foundBytes == total && tile.smart.figure == "\(amount(total)) found", tile.smart.figure ?? "nil")
        try check(tile.smart.shortCaption == "\(amount(ready)) ready to clean", tile.smart.shortCaption ?? "nil")
        guard let shares = tile.smart.segments else { throw CheckFailure("no bar") }
        try check(tile.smart.solidSegments == 1 && abs(shares[0] - Double(ready) / Double(total)) < 0.001, "one solid part: \(shares)")
        try check(abs(shares.reduce(0, +) - 1) < 0.001 && shares.count > 1, "the bar is the whole total: \(shares)")
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        let none = Self.tile(clean)
        try check(none.smart.solidSegments == 0 && none.smart.shortCaption == BoardClean.reviewAndClean && none.foundBytes == total,
                  "nothing ticked: no second figure, the same total")
        // What open apps hold is never a result of its own.
        let empty = BoardClean(phase: .results, cards: [], lastScan: nil, pills: [:], held: openBytes, now: Date())
        try check(empty.foundBytes == 0 && empty.foundAmount == nil, "nothing to clean stays so")
    }

    private static func aKeptScanKeepsItsTotal() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        guard let last = clean.lastScan, let cards = last.cards else { throw CheckFailure("no last scan") }
        try check(last.held == openBytes && last.bytes == ready && !cards.contains { $0.id == FoundMore.pnpmID }, "\(last)")
        let sheet = BoardReview.kept(cards, age: nil, held: last.held ?? 0)
        try check(sheet.subtitle.contains(amount(total)) && sheet.rows.last?.name == "Caches of open apps" && sheet.rows.last?.check == nil,
                  "\(sheet.subtitle) \(sheet.rows.map(\.id))")
        let old = try JSONDecoder().decode(CleanLastScan.self, from: JSONEncoder().encode(CleanLastScan(bytes: 1, isLowerBound: false, finishedAt: Date())))
        try check(old.held == nil, "a scan kept before this holds none")
    }

    private static func aRelaunchedTileSaysTheSame() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let last = clean.lastScan
        let (fresh, _, _, done) = T.make()
        defer { done() }
        try check(FoundMore.heldBytes(in: clean, kept: nil) == openBytes, "after a scan, its own")
        try check(FoundMore.heldBytes(in: fresh, kept: last) == openBytes && FoundMore.heldBytes(in: fresh, kept: nil) == 0, "before one, the kept scan's")
        let entries = C.smartCards.map { OverviewCleanLists.Entry(id: $0.card.id, name: $0.card.title, family: $0.family) }
        let source = OverviewCleanLists.source(mode: .idle, layout: SmartCleanCards.make(clean: fresh, basis: fresh.cachedHeadroomBasis), refused: [],
                                               lastScan: last, catalogue: entries, now: Date())
        let tile = BoardClean(phase: source.phase, cards: source.cards, lastScan: last, pills: [:],
                              held: FoundMore.heldBytes(in: fresh, kept: last), now: Date())
        try check(tile.foundBytes == total, "the tile's total is the sheet's: \(String(describing: tile.foundBytes))")
    }

    private static func onlyAStoreLeftReadsTheSameEverywhere() async throws {
        var left = [found()[1], found()[6]]
        let (held, _, cleanup) = await scanned(left)
        defer { cleanup() }
        try check(tile(held).foundBytes == 2_500 && review(held).subtitle.contains(amount(2_500)) && BoardResult.left(clean: held)?.groups == 1,
                  "what Chrome holds, on all three: \(review(held).subtitle)")
        // Nothing here starts ticked, which alone would draw the line under the list too.
        let once = review(held)
        try check(!once.scanTicks && once.sections?.openApps != nil && once.listedApps.isEmpty, "Chrome is named in one line: \(once.listedApps.map(\.id))")
        left[0].held = []
        let (alone, _, done) = await scanned(left)
        defer { done() }
        let sheet = review(alone)
        try check(tile(alone).foundBytes == 0 && sheet.subtitle.hasPrefix("Nothing ready to clean") && sheet.summary == nil
                  && sheet.sections?.rest?.lines == [.group("pnpm")] && BoardResult.left(clean: alone) == nil, "no 0 KB found: \(sheet.subtitle)")
    }

    private static func selectAllLeavesThemToTheirOwnTick() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        BoardReview.tickAll(in: clean)
        try check(clean.selection == ["uc-1", "npm-1"], "Select all: \(clean.selection)")
        clean.toggle(card: "xc")
        try check(clean.selection == ["uc-1", "npm-1"], "nor does its group's box take an unavailable simulator: \(clean.selection)")
        let closed = review(clean).rows.first { $0.id == "xc" }
        try check(closed?.boxDiscloses(open: false) == true && closed?.boxTicksListed(open: true) == true && closed?.boxTicksListed(open: false) == false, "that box opens the group, then ticks it")
        try check(closed?.boxPress(open: false, repeated: false) == .disclose && closed?.boxPress(open: true, repeated: true) == .ignore,
                  "a double click opens the group and ticks nothing")
        try check(closed?.boxPress(open: true, repeated: false) == .tickListingAll, "a press of its own ticks them and lists them all")
        SmartCleanRefreshResults.perform(.tick(cardID: "xc", listed: true), in: clean, openReview: { _ in })
        try check(clean.selection == ["uc-1", "npm-1", "sd-1"], "open over its simulators, its box takes them: \(clean.selection)")
        let ticked = review(clean).rows.first { $0.id == "xc" }
        try check(ticked?.check == .on && ticked?.boxDiscloses(open: false) == false && ticked?.boxTicksListed(open: true) == false, "and reads ticked")
        try check(ticked?.boxPress(open: true, repeated: false) == .tick, "ticked, a press clears them")
        clean.toggle(card: "xc", listed: true)
        try check(clean.selection == ["uc-1", "npm-1"], "a second press clears them: \(clean.selection)")
        clean.toggle(card: FoundMore.simulatorsID)
        try check(clean.selection.contains("sr-1"), "a group's own box takes it")
        try check(CleanState.isPermanent(found()[5], mode: .permanent) == false && C.notMadeAgain.contains(FoundMore.npxID),
                  "npx packages go to the Trash in either mode")
    }

    private static func theAddedGroupsSayWhatTheyAre() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let rows = Dictionary(review(clean).rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        try check(rows[FoundMore.simulatorsID]?.about?.hasSuffix(" · Xcode downloads them again") == true
                  && rows[FoundMore.simulatorsID]?.about?.hasPrefix("iOS 26.0") == true, rows[FoundMore.simulatorsID]?.about ?? "nil")
        try check(rows[FoundMore.unknownID]?.about == "TinySift can’t tell which app they belong to", rows[FoundMore.unknownID]?.about ?? "nil")
        try check(rows[FoundMore.pnpmID]?.about == "pnpm decides what goes · not in the total", rows[FoundMore.pnpmID]?.about ?? "nil")
        let package = BoardReviewItems(clean: clean, cardID: FoundMore.npxID, home: "/u")?.items.first
        try check(package?.row.name == "a, b, c and 1 more", package?.row.name ?? "nil")
        let system = BoardReviewItems(clean: clean, cardID: FoundMore.simulatorsID, home: "/u")?.items.first
        try check(system?.row.line(head: true).contains("2 simulators use it") == true, system?.row.line(head: true) ?? "nil")
        let words = CleanCopy.installedAgain(["simulator-runtimes"], stopsSimulators: true) ?? ""
        try check(words.hasSuffix(FoundMore.simulatorsStop), "the confirmation says what stops: \(words)")
        try check(CleanCopy.installedAgain(["simulator-runtimes"])?.contains(FoundMore.simulatorsStop) == false, "and not for a system nothing uses")
        try check(FoundMore.names([]) == nil && FoundMore.names(["a"]) == "a", "names")
    }

    private static func aRunningPackageIsListedWithItsReason() async throws {
        var categories = found()
        categories[5].candidates = []
        categories[5].totalBytes = 0
        categories[5].locked = [FfiLockedCache(path: "/u/.npm/_npx/0a1b", reason: .packageRunning, sizeBytes: 700)]
        let (clean, _, cleanup) = await scanned(categories)
        defer { cleanup() }
        let sheet = review(clean)
        guard let row = sheet.rows.first(where: { $0.id == FoundMore.npxID }) else { throw CheckFailure("no row") }
        try check(row.locked.map(\.name) == ["npx packages"] && row.locked.map(\.reason) == ["A tool in it is running"], "\(row.locked)")
        try check(sheet.sections?.rest?.lines.contains(.group(FoundMore.npxID)) == true && tile(clean).foundBytes == total - 700, "listed, in no figure")
    }

    private static func oneSectionNeedsNoHeading() async throws {
        let (clean, _, cleanup) = await scanned([found()[2]])
        defer { cleanup() }
        let sheet = review(clean)
        try check(sheet.sections == nil && sheet.rows.map(\.id) == ["pkg"], "all of it is ready: \(sheet.rows.map(\.id))")
    }

    /// The tick was made on a system nothing used: a rescan that finds a simulator on it does not carry it.
    private static func aSystemUsedSinceLosesItsTick() async throws {
        func system(_ more: [FfiEvidence]) -> [FfiCleanCategory] {
            [T.category("simulator-runtimes", risk: .review, desktop: .requestRemoval, candidates: [
                T.candidate("sr-1", risk: .review, size: 6_000, path: "<simulator-runtime:1>", evidence: [CleanRemovalTests.runtimeEvidence] + more),
            ], comesBack: .redownload)]
        }
        let cases: [(String, [FfiEvidence], [FfiEvidence], Bool)] = [
            ("used since", [], [.simulatorsUse(count: 1)], false), ("still unused", [], [], true),
            ("ticked while used", [.simulatorsUse(count: 1)], [.simulatorsUse(count: 2)], true)]
        for (what, before, after, keeps) in cases {
            let (clean, engine, cleanup) = await scanned(system(before))
            defer { cleanup() }
            clean.toggle(card: FoundMore.simulatorsID)
            try check(clean.selection == ["sr-1"], "\(what), ticked by hand: \(clean.selection)")
            await engine.useCategories(system(after))
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            try check(clean.selection.isEmpty != keeps, "\(what): \(clean.selection)")
        }
    }

    private static func aStoreIsTickedByHand() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        try check(!FoundMore.isTickedByHand(in: clean), "the scan ticked no store")
        clean.toggle(card: FoundMore.pnpmID)
        try check(FoundMore.isTickedByHand(in: clean), "the person did")
        clean.toggle(card: FoundMore.pnpmID)
        clean.toggle(card: FoundMore.npxID)
        try check(FoundMore.isTickedByHand(in: clean), "and npx's packages")
        // What is left beside open apps' caches is said after a clean, by the head or by Select all's line.
        let (left, _, done) = await scanned([found()[1], found()[6]])
        defer { done() }
        try check(review(left).countsLeft, "what Chrome holds is left")
    }

    /// Unticked and ticked again, the group ends as the scan left it; the system in use waits for its own line. Alone, the box takes it.
    private static func theBoxLeavesASystemInUse() async throws {
        func category(_ all: [FfiCleanCandidate]) -> [FfiCleanCategory] {
            [T.category("simulator-runtimes", risk: .review, desktop: .requestRemoval, candidates: all, comesBack: .redownload)]
        }
        let old = T.candidate("sr-old", size: 5_000, path: "<simulator-runtime:1>", evidence: [CleanRemovalTests.runtimeEvidence])
        let used = T.candidate("sr-used", risk: .review, size: 6_000, path: "<simulator-runtime:2>",
                               evidence: [CleanRemovalTests.runtimeEvidence, .simulatorsUse(count: 2)])
        let (clean, _, cleanup) = await scanned(category([old, used]))
        defer { cleanup() }
        try check(clean.selection == ["sr-old"], "the scan ticks the one nothing uses: \(clean.selection)")
        clean.toggle(card: FoundMore.simulatorsID)
        clean.toggle(card: FoundMore.simulatorsID)
        try check(clean.selection == ["sr-old"], "and so does the box: \(clean.selection)")
        clean.toggle(candidate: "sr-used")
        try check(clean.selection == ["sr-old", "sr-used"], "its own line takes it")
        clean.toggle(card: FoundMore.simulatorsID)
        try check(clean.selection.isEmpty, "the box clears both: \(clean.selection)")
        let (alone, _, done) = await scanned(category([used]))
        defer { done() }
        alone.toggle(card: FoundMore.simulatorsID)
        try check(alone.selection == ["sr-used"], "alone the box is about it: \(alone.selection)")
        try check(C.notMadeAgain.contains("simulator-devices"), "nothing makes a simulator's data again")
    }
}
