import Foundation
import TinyEngine

/// Overview's Disk map model (spec 2026-12-08-overview-dashboard AC3): block areas follow the found bytes, the blue follows the ticked
/// bytes Smart Clean's round button counts, six categories plus `N more` last, short labels, the hatched block and the empty states.
@MainActor enum OverviewDiskMapModelTests {
    private typealias Model = OverviewDiskMapModel
    private typealias T = CleanTests
    private static let size = CGSize(width: 800, height: 184)
    private static let mapArea = Double(size.width * size.height)

    static func run() async throws {
        try areasFollowFoundAndBlueFollowsTicked()
        try sixCategoriesThenMoreLast()
        try shortLabelsAndThresholds()
        try scanningBlockShares()
        try emptyStates()
        try await blueIsTheRoundButtonsFigure()
        try neverScannedIsAPreviewWithNoFigures()
        try await aRelaunchDrawsTheKeptMap()
        try await aStaleOrOldKeptResultIsThePreview()
        try aRetiredKeptCardIsDropped()
        try clicksOpenTheCardsReviewOrSmartClean()
        print("PASS: 11 Disk map model checks (a kept card the catalogue no longer names is dropped, areas follow found bytes, blue areas equal ticked bytes, six categories plus `N more` last, short labels and label thresholds, hatched block by previous scan or a third, empty states, blue sum equals the round button, never scanned is a fixed preview with no figure or blue, a relaunch maps the kept cards with blue = the kept figure and the lists read them, stale or pre-D17 kept data is the preview, a click opens the card's Review only for this session's cards)")
    }

    private static func clicksOpenTheCardsReviewOrSmartClean() throws {
        let cats: [Model.Category] = (1...8).map { (index: Int) -> Model.Category in
            let found = UInt64(10_000 - index * 500)
            let ticked: UInt64 = index == 1 ? 2_000 : 0
            return category("c\(index)", found, ticked)
        }
        let done = Model(categories: cats, phase: .done, size: size)
        for block in done.blocks {
            let owner = String(block.id.split(separator: "-")[0])
            let expected: Model.Click = owner == Model.moreID ? .smartClean : .card(owner)
            let click = Model.click(on: block, phase: .done)
            try check(click == expected, "\(block.id): \(String(describing: click))")
        }
        try check(done.blocks.filter { $0.cardID == "c1" }.count == 2, "both the tone and the blue part of a card open its Review")
        let saved = Model(categories: cats, phase: .saved(age: "2 days ago"), size: size)
        try check(saved.blocks.allSatisfy { Model.click(on: $0, phase: .saved(age: "2 days ago")) == .smartClean }, "a kept map has no live card: Smart Clean")
        let scanning = Model(categories: [], phase: .scanning(previousTotal: nil, placesLeft: 3), size: size)
        try check(scanning.blocks.allSatisfy { Model.click(on: $0, phase: .scanning(previousTotal: nil, placesLeft: 3)) == .smartClean },
                  "the hatched block opens Smart Clean")
        let empty = Model(categories: [], phase: .done, size: size)
        try check(empty.blocks.allSatisfy { Model.click(on: $0, phase: .done) == .smartClean }, "the empty state opens Smart Clean")
        let preview = Model(categories: [], phase: .neverScanned, size: size)
        try check(preview.blocks.allSatisfy { Model.click(on: $0, phase: .neverScanned) == nil }, "the preview answers only through Scan")
    }

    private static func category(_ id: String, _ found: UInt64, _ ticked: UInt64 = 0) -> Model.Category {
        Model.Category(id: id, name: id, found: found, ticked: ticked)
    }

    private static func area(_ blocks: [Model.Block]) -> Double { blocks.reduce(0) { $0 + Double($1.rect.width * $1.rect.height) } }

    private static func areasFollowFoundAndBlueFollowsTicked() throws {
        let cats = [category("xc", 12_000, 4_800), category("pkg", 3_000, 3_000), category("logs", 1_000), category("homebrew", 2_000, 500)]
        let map = Model(categories: cats, phase: .done, size: size)
        let total = Double(cats.reduce(0) { $0 + $1.found })
        try check(abs(area(map.blocks) - mapArea) < 1, "the blocks fill the map")
        for cat in cats {
            let parts = map.blocks.filter { $0.id.hasPrefix(cat.id + "-") }
            try check(abs(area(parts) - mapArea * Double(cat.found) / total) < 1, "\(cat.id): its blocks take the share of its found bytes")
            let blue = parts.filter { $0.fill == .ready }
            try check(blue.reduce(0) { $0 + $1.bytes } == cat.ticked, "\(cat.id): the blue part's bytes are the ticked bytes")
            try check(abs(area(blue) - mapArea * Double(cat.ticked) / total) < 1, "\(cat.id): the blue area is the ticked share")
        }
        try check(map.blocks.filter { $0.id == "pkg-ready" }.count == 1 && !map.blocks.contains { $0.id == "pkg-tone" }, "a fully ticked card is one blue block")
        try check(!map.blocks.contains { $0.id == "logs-ready" }, "a card with nothing ticked has no blue block")
        try check(map.readyBytes == 8_300 && map.foundBytes == 18_000, "the card's totals")
        try check(map.headLine == "\(CleanCopy.bytes(18_000)) found, blue is ready to clean", "the head line: \(map.headLine)")
        let none = Model(categories: [category("xc", 100)], phase: .done, size: size)
        try check(none.headLine == "\(CleanCopy.bytes(100)) found", "no blue, no blue clause: \(none.headLine)")
        let blue = map.blocks.first { $0.id == "xc-ready" }!, tone = map.blocks.first { $0.id == "xc-tone" }!
        try check(blue.rect.maxX >= tone.rect.maxX - 0.001 || blue.rect.maxY >= tone.rect.maxY - 0.001, "the blue part sits at the right or the foot")
    }

    private static func sixCategoriesThenMoreLast() throws {
        let cats = (1...9).map { category("c\($0)", UInt64(10_000 - $0 * 500), UInt64($0 * 100)) }
        let map = Model(categories: cats.reversed(), phase: .done, size: size)
        let named = Set(map.blocks.map { $0.id.components(separatedBy: "-").first ?? "" })
        try check(named == Set((1...6).map { "c\($0)" } + ["more"]), "the six largest and one `N more`: \(named)")
        try check(map.blocks.last?.id.hasPrefix("more") == true && map.blocks.last?.name == "3 more", "`3 more` is last: \(map.blocks.last?.name ?? "")")
        let more = map.blocks.filter { $0.id.hasPrefix("more-") }
        try check(more.reduce(0) { $0 + $1.bytes } == cats.suffix(3).reduce(0) { $0 + $1.found }, "`N more` holds the folded categories' bytes")
        try check(map.blocks.filter { $0.fill == .ready }.reduce(0) { $0 + $1.bytes } == cats.reduce(0) { $0 + $1.ticked }, "the folded blue still counts")
        let few = Model(categories: Array(cats.prefix(6)), phase: .done, size: size)
        try check(!few.blocks.contains { $0.id.hasPrefix("more") }, "six categories need no `N more`")
    }

    private static func shortLabelsAndThresholds() throws {
        let pairs = [("xc", "Xcode & Simulators", "Xcode"), ("pkg", "Package Caches", "Packages"), ("user-caches", "App Caches", "App caches"),
                     ("tools", "Old Toolchains", "Toolchains"), ("browser-caches", "Browser Caches", "Browsers"),
                     ("downloads-old", "Old Downloads", "Old downloads"), ("screenshots-old", "Old Screenshots", "Screenshots"),
                     ("mail-attachments", "Mail Attachments", "Mail"), ("agent-transcripts", "Agent Transcripts", "Transcripts"),
                     ("logs", "Logs & Crash Reports", "Logs"), ("homebrew", "Homebrew Cleanup", "Homebrew"), ("models", "AI Models", "AI models"),
                     ("trash", "Trash", "Trash")]
        for (id, name, short) in pairs { try check(Model.label(forID: id, name: name) == short, "\(id) reads \(short)") }
        func block(_ width: CGFloat, _ height: CGFloat) -> Model.Block {
            Model.Block(id: "x", fill: .ready, rect: CGRect(x: 0, y: 0, width: width, height: height), name: "n", size: "1 GB", bytes: 1)
        }
        try check(!block(45, 80).showsName && !block(80, 23).showsName && block(46, 24).showsName, "under 46 wide or 24 tall hides the label")
        try check(block(151, 24).showsSize && block(71, 40).showsSize && !block(71, 39).showsSize && !block(70, 80).showsSize,
                  "the size shows from 150 wide, or 70 wide and 40 tall")
    }

    private static func scanningBlockShares() throws {
        let read = [category("xc", 3_000, 1_000), category("pkg", 1_000)]
        func share(_ map: Model) -> Double {
            guard let block = map.blocks.first(where: { $0.fill == .reading }) else { return -1 }
            return Double(block.rect.width * block.rect.height) / mapArea
        }
        let unknown = Model(categories: read, phase: .scanning(previousTotal: nil, placesLeft: 8), size: size)
        try check(unknown.blocks.filter { $0.fill == .reading }.map(\.name) == ["Still reading 8 places"], "one hatched block names the places left")
        try check(abs(share(unknown) - 1.0 / 3.0) < 0.001, "a third of the map when no earlier scan: \(share(unknown))")
        let known = Model(categories: read, phase: .scanning(previousTotal: 8_000, placesLeft: 1), size: size)
        try check(known.blocks.first { $0.fill == .reading }?.name == "Still reading 1 place", "singular")
        try check(abs(share(known) - 0.5) < 0.001, "the unread part of the earlier scan: \(share(known))")
        try check(Model.readingMapShare(read: 9_000, previousTotal: 8_000) == 0.12 && Model.readingMapShare(read: 0, previousTotal: 8_000) == 0.6,
                  "the share stays between 12% and 60%")
        let nothing = Model(categories: [], phase: .scanning(previousTotal: nil, placesLeft: 0), size: size)
        try check(nothing.blocks.count == 1 && nothing.blocks[0].fill == .reading && nothing.blocks[0].name == "Still reading",
                  "nothing read: the hatched block alone")
        // Read order is kept while scanning, and a newly read card appends.
        let order = Model(categories: [category("small", 100), category("big", 9_000)], phase: .scanning(previousTotal: nil, placesLeft: 2), size: size)
        try check(Array(order.blocks.map(\.id).prefix(2)) == ["small-tone", "big-tone"], "read order is kept while scanning: \(order.blocks.map(\.id))")
        let manyRead = Model(categories: (1...8).map { category("c\($0)", 1_000) }, phase: .scanning(previousTotal: nil, placesLeft: 2), size: size)
        let ids = manyRead.blocks.map(\.id)
        try check(ids.last == "more-tone" && ids[ids.count - 2] == "reading", "`N more` stays last, the hatched block just before it: \(ids)")
        try check(manyRead.headLine.contains("so far"), "scanning says so far: \(manyRead.headLine)")
    }

    private static func emptyStates() throws {
        let empty = Model(categories: [category("xc", 0)], phase: .done, size: size)
        try check(empty.blocks.count == 1 && empty.emptyTitle == "Nothing found", "a scan that found nothing")
    }

    /// A fixture scanned through the fake engine: the blue bytes are `SmartCleanCard.selectedBytes`, and their sum is the round button.
    private static func blueIsTheRoundButtonsFigure() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe) -> FfiCleanCandidate {
            T.candidate(id, risk: risk, size: size, path: path)
        }
        let categories = [
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one"), item("uc-2", 200, "/c/a/two")]),
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo")]),
            T.category("codex-releases", risk: .review, candidates: [item("cx-1", 4000, "/h/codex", risk: .review)], comesBack: .redownload),
            T.category("agent-releases", candidates: [item("ar-1", 50, "/h/agent-releases")], comesBack: .redownload),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 2000, "/u/dl", risk: .review)], comesBack: .trashOnly),
        ]
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let map = Model(categories: layout.cards.map(Model.Category.init(card:)), phase: .done, size: size)
        let blue = map.blocks.filter { $0.fill == .ready }.reduce(0) { $0 + $1.bytes }
        let button = clean.roundButtonFigure(by: clean.selection, basis: clean.cachedHeadroomBasis).bytes
        try check(blue > 0 && blue == button && blue == layout.sumBytes, "blue \(blue) = the round button \(button) = the layout's sum \(layout.sumBytes)")
        try check(map.foundBytes == layout.cards.reduce(0) { $0 + max($1.availableBytes, $1.selectedBytes) }, "found follows each card's figure")
        try check(map.blocks.contains { $0.id == "agent-versions-ready" } && map.blocks.contains { $0.id == "agent-versions-tone" },
                  "a partly ticked card splits into tone and blue: \(map.blocks.map(\.id))")
    }

    /// D18: never scanned draws the fixed preview, category tones and names with no size, no blue and no figure, under one Scan; what it is
    /// handed does not move it, so the card keeps its shape until the first scan.
    private static func neverScannedIsAPreviewWithNoFigures() throws {
        let never = Model(categories: [], phase: .neverScanned, size: size)
        let ids = Model.previewCategories.map(\.id)
        try check(never.offersScan && never.headLine == "Not scanned" && never.emptyTitle == nil && never.emptySentence == nil, "the preview offers Scan")
        try check(never.blocks.map(\.fill) == ids.map { Model.Fill.preview(categoryID: $0) }, "one preview block per category, in tones: \(never.blocks.map(\.fill))")
        try check(never.blocks.allSatisfy { $0.size == nil && $0.bytes == 0 && !$0.showsSize } && never.foundBytes == 0 && never.readyBytes == 0,
                  "no block has a size or bytes, and the card counts nothing")
        try check(!never.blocks.contains { $0.fill == .ready }, "no blue")
        try check(never.blocks.map(\.name) == ["Xcode", "Packages", "App caches", "Browsers", "Old downloads", "Logs"], "short names: \(never.blocks.map(\.name))")
        try check(abs(area(never.blocks) - mapArea) < 1, "the preview fills the map's full height and width")
        let handed = Model(categories: [category("xc", 9_000, 9_000)], phase: .neverScanned, size: size)
        try check(handed.blocks == never.blocks && handed.foundBytes == 0, "a fixed layout: categories handed in never show")
        try check(!Model(categories: [category("xc", 1)], phase: .done, size: size).offersScan, "a result offers no Scan in the map")
    }

    /// The five-card fixture `blueIsTheRoundButtonsFigure` scans.
    private static func fixture() -> [FfiCleanCategory] {
        func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe) -> FfiCleanCandidate { T.candidate(id, risk: risk, size: size, path: path) }
        return [
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one"), item("uc-2", 200, "/c/a/two")]),
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo")]),
            T.category("codex-releases", risk: .review, candidates: [item("cx-1", 4000, "/h/codex", risk: .review)], comesBack: .redownload),
            T.category("agent-releases", candidates: [item("ar-1", 50, "/h/agent-releases")], comesBack: .redownload),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 2000, "/u/dl", risk: .review)], comesBack: .trashOnly),
        ]
    }

    private static let domain = "tinysift-overview-disk-map-check"
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private static func emptiedStore() -> (UserDefaults, () -> Void) {
        let store = UserDefaults(suiteName: domain)!
        store.removePersistentDomain(forName: domain)
        return (store, { store.removePersistentDomain(forName: domain) })
    }

    /// D17: a relaunch reads the last scan's kept cards, so the map draws the same blocks with the result's age, its blue adds up to the
    /// kept figure, a tick after the scan moves both, and the lists show the same found and ticked parts.
    private static func aRelaunchDrawsTheKeptMap() async throws {
        let (store, cleanupStore) = emptiedStore()
        defer { cleanupStore() }
        let (clean, engine, _, cleanup) = T.make(now: { start }, defaults: store)
        defer { cleanup() }
        await engine.useCategories(fixture())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        // One tick more after the scan: the kept cards follow the round button (HC27), not only the scan's start.
        clean.toggle(card: "downloads-old")
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        let live = Model(categories: layout.cards.map(Model.Category.init(card:)), phase: .done, size: size)

        let (relaunched, _, _, cleanupRelaunched) = T.make(now: { start.addingTimeInterval(3 * 86_400) }, defaults: store)
        defer { cleanupRelaunched() }
        guard let kept = relaunched.lastScan else { throw CheckFailure(message: "a relaunch reads the kept result") }
        try check(kept.cards?.map(\.id) == layout.cards.map(\.id), "the kept cards are the scan's, largest first: \(kept.cards?.map(\.id) ?? [])")
        try check(kept.cards?.map(\.found) == layout.cards.map(\.availableBytes) && kept.cards?.map(\.ticked) == layout.cards.map(\.selectedBytes),
                  "each kept card's found and ticked bytes are the card's")
        let now = start.addingTimeInterval(3 * 86_400)
        let relaunchedLayout = SmartCleanCards.make(clean: relaunched, basis: relaunched.cachedHeadroomBasis)
        let source = Model.source(mode: SmartCleanStatus.of(relaunched).mode, layout: relaunchedLayout, lastScan: kept, placesLeft: 0, now: now)
        try check(source.phase == .saved(age: "3 days ago"), "idle after a relaunch maps the kept cards: \(source.phase)")
        let map = Model(categories: source.categories, phase: source.phase, size: size)
        try check(map.blocks.map(\.id) == live.blocks.map(\.id) && map.blocks.map(\.rect) == live.blocks.map(\.rect),
                  "the same blocks in the same places as before the relaunch: \(map.blocks.map(\.id))")
        let blue = map.blocks.filter { $0.fill == .ready }.reduce(0) { $0 + $1.bytes }
        try check(blue > 0 && blue == kept.bytes && blue == layout.sumBytes, "blue \(blue) = the kept figure \(kept.bytes) = the round button before the relaunch")
        try check(!map.offersScan && map.headLine == "\(CleanCopy.bytes(map.foundBytes)) found 3 days ago, blue is ready to clean",
                  "the head says how old the map is: \(map.headLine)")

        let catalogue = relaunched.smartCards.map {
            OverviewCleanLists.Entry(id: $0.card.id, name: CleanCatalog.cardNames[$0.card.id] ?? $0.card.title, family: $0.family)
        }
        let lists = OverviewCleanLists.source(mode: .idle, layout: relaunchedLayout, refused: [], lastScan: kept, catalogue: catalogue, now: now)
        try check(lists.phase == .results && lists.cards.map(\.id) == layout.cards.map(\.id), "the lists read the kept cards as results")
        let (tools, files) = OverviewCleanLists.make(phase: lists.phase, catalogue: catalogue, cards: lists.cards, refused: lists.refused)
        let rows = (tools.rows + files.rows).compactMap { row -> (String, UInt64, UInt64)? in
            if case .found(_, let bytes, let ticked) = row.figure { return (row.id, bytes, ticked) }
            return nil
        }
        try check(rows.count == layout.cards.count && rows.allSatisfy { row in layout.cards.contains { $0.id == row.0 && $0.availableBytes == row.1 && $0.selectedBytes == row.2 } },
                  "each list row has the card's found and ticked bytes: \(rows)")
    }

    /// A result kept before a group was split (the old `ai` card, 2026-12-16) still lists that card's id: the map drops it, as Overview's
    /// lists and the board do, rather than drawing a block named by the raw id.
    private static func aRetiredKeptCardIsDropped() throws {
        let (idle, _, _, cleanup) = T.make(now: { start })
        defer { cleanup() }
        let empty = SmartCleanCards.make(clean: idle, basis: idle.cachedHeadroomBasis)
        let kept = CleanLastScan(bytes: 3_000, isLowerBound: false, finishedAt: start,
                                 cards: [.init(id: "ai", found: 1_000, ticked: 0), .init(id: "pkg", found: 2_000, ticked: 2_000)])
        let source = Model.source(mode: .idle, layout: empty, lastScan: kept, placesLeft: 0, now: start)
        try check(source.categories.map(\.id) == ["pkg"] && source.categories.map(\.name) == [CleanCatalog.cardNames["pkg"] ?? "?"],
                  "only the cards the catalogue still names: \(source.categories.map(\.id))")
    }

    /// D17: past `freshFor`, or kept before cards were (decoded as the figure alone), the map is the preview and the lists name their rows only.
    private static func aStaleOrOldKeptResultIsThePreview() async throws {
        let (clean, engine, _, cleanup) = T.make(now: { start })
        defer { cleanup() }
        await engine.useCategories(fixture())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        guard let kept = clean.lastScan, kept.cards?.isEmpty == false else { throw CheckFailure(message: "a full scan keeps its cards") }
        let (idle, _, _, cleanupIdle) = T.make(now: { start })
        defer { cleanupIdle() }
        let empty = SmartCleanCards.make(clean: idle, basis: idle.cachedHeadroomBasis)
        let fresh = start.addingTimeInterval(CleanLastScan.freshFor)
        let stale = start.addingTimeInterval(CleanLastScan.freshFor + 1)
        try check(Model.source(mode: .idle, layout: empty, lastScan: kept, placesLeft: 0, now: fresh).phase == .saved(age: "7 days ago"),
                  "exactly seven days is still fresh")
        let old = Model.source(mode: .idle, layout: empty, lastScan: kept, placesLeft: 0, now: stale)
        try check(old.phase == .neverScanned && old.categories.isEmpty, "older than seven days counts as never scanned")
        try check(Model(categories: old.categories, phase: old.phase, size: size).offersScan, "and draws the preview")
        let lists = OverviewCleanLists.source(mode: .idle, layout: empty, refused: [], lastScan: kept, catalogue: [], now: stale)
        try check(lists.phase == .never && lists.cards.isEmpty, "the stale lists name their rows without figures")

        // A result kept before D17: the figure alone, no `cards` key.
        let json = #"{"bytes":5000000000,"isLowerBound":false,"finishedAt":\#(start.timeIntervalSinceReferenceDate),"isUpperBound":true}"#
        let decoded = try JSONDecoder().decode(CleanLastScan.self, from: Data(json.utf8))
        try check(decoded.bytes == 5_000_000_000 && decoded.isUpperBound == true && decoded.finishedAt == start && decoded.cards == nil,
                  "old kept data decodes as the figure alone")
        let roundTrip = try JSONDecoder().decode(CleanLastScan.self, from: JSONEncoder().encode(kept))
        try check(roundTrip == kept, "kept cards survive encoding, marks included")
        try check(Model.source(mode: .idle, layout: empty, lastScan: decoded, placesLeft: 0, now: start).phase == .neverScanned,
                  "a fresh result with no kept cards has nothing to map: the preview")
        try check(OverviewCleanLists.source(mode: .idle, layout: empty, refused: [], lastScan: decoded, catalogue: [], now: start).phase == .never,
                  "nor anything to list")
    }
}
