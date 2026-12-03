import Foundation
import TinyEngine

/// Smart Clean's figures on busy discoveries (items spread over every offered category). The guard: clicks and redraws reuse the one kept
/// basis and its per-item category map, so neither is built again until the discovery changes. Timings are printed for the record,
/// never asserted, since a loaded Mac would make them flaky.
@MainActor enum SmartCleanPerfTests {
    private typealias T = CleanTests

    static func run() async throws {
        try await clicksAndRedrawsReuseTheBasis()
        var lines: [String] = []
        for items in [250, 500, 1_000] { lines.append(try await measure(items: items)) }
        print("PASS: SmartCleanPerf (debug build): " + lines.joined(separator: "; "))
    }

    private static func measure(items: Int) async throws -> String {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe(items: items))
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let disk = SmartCleanDisk(capacity: 500_000_000_000, free: 40_000_000_000)
        func make() -> SmartCleanResults { SmartCleanResults.make(clean: clean, basis: clean.cachedHeadroomBasis, disk: disk, xcode: .absent) }
        let first = make()
        let clock = ContinuousClock()
        var redraw = Duration.zero, toggles = Duration.zero
        let redraws = 3
        for _ in 0..<redraws { redraw += clock.measure { _ = make() } }
        let cards = first.cards.prefix(3).map(\.id)
        for id in cards + cards { toggles += clock.measure { clean.toggle(card: id) } }
        let found = clean.categories.reduce(0) { $0 + $1.candidates.count }
        return "\(found) items: redraw \(ms(redraw / redraws)) ms, click \(ms(toggles / (cards.count * 2))) ms"
    }

    /// Twelve clicks, each followed by a redraw, and the round button's confirmation scope: no new basis, no new category map.
    private static func clicksAndRedrawsReuseTheBasis() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe(items: 300))
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        func make() -> SmartCleanResults { SmartCleanResults.make(clean: clean, basis: clean.cachedHeadroomBasis, disk: nil, xcode: .absent) }
        let first = make()
        let bases = SmartCleanWorkCount.bases, maps = SmartCleanWorkCount.categoryMaps
        let cards = first.cards.prefix(6).map(\.id)
        for id in cards + cards {
            clean.toggle(card: id)
            _ = make()
        }
        _ = SmartCleanCards.confirmationScope(name: "the selected cards", removal: make().selection, clean: clean)
        try check(SmartCleanWorkCount.bases == bases && SmartCleanWorkCount.categoryMaps == maps,
                  "clicks, redraws and the confirmation reuse the kept basis: \(SmartCleanWorkCount.bases - bases) bases, \(SmartCleanWorkCount.categoryMaps - maps) maps built")
        let fresh = SmartCleanResults.make(clean: clean, basis: clean.headroomBasis, disk: nil, xcode: .absent)
        try check(make() == fresh, "after the clicks the kept basis gives exactly the figures a fresh one gives")
        print("PASS: 2 SmartCleanPerf checks (12 clicks and redraws and the confirmation build no basis and no category map; kept and fresh figures equal)")
    }

    private static func ms(_ duration: Duration) -> String {
        String(format: "%.1f", Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15)
    }

    /// Every offered category, items spread over them, a sixth of the build output in use.
    private static func universe(items: Int) -> [FfiCleanCategory] {
        let ids = CleanCatalog.offeredIDs.filter { !CleanCatalog.reportOnly.contains($0) }
        let perCategory = max(1, items / max(ids.count, 1))
        return ids.map { id in
            let build = ["node-modules", "rust-targets"].contains(id)
            let candidates = (0..<perCategory).map { index in
                T.candidate("\(id)-\(index)", risk: build && index % 6 == 0 ? .review : .safe, size: UInt64(1_000 + index),
                            path: "/Users/alice/\(id)/\(index / 50)/item-\(index)")
            }
            return T.category(id, risk: build ? .review : .safe, candidates: candidates)
        }
    }
}
