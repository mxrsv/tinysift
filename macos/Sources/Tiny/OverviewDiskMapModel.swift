import Foundation

// Overview's Disk map card (spec 2026-12-08-overview-dashboard D3, D8, D12, AC3). Logic only: no SwiftUI, no disk reads. It lays
// Smart Clean's scan results out as a squarified treemap the view draws; it never recomputes a figure.
//
// Public API
//   OverviewDiskMapModel.Category(card:)           one Smart Clean card: found bytes and ticked bytes, both read from `SmartCleanCard`
//   OverviewDiskMapModel.Category(saved:name:)     one card as the last scan kept it (`CleanLastScan.Card`), after a relaunch (D17)
//   OverviewDiskMapModel.source(...)               what the map draws: this session's cards, the kept ones, or the preview
//   OverviewDiskMapModel(categories:phase:size:)   the blocks in `size`, the head's line and the empty state's words
//   OverviewDiskMapModel.previewCategories          the never-scanned preview's fixed blocks (D18): tones and names, no figures
//   OverviewDiskMapModel.Block                     one rectangle: its fill, label, size text and whether each fits
//   OverviewDiskMapModel.click(on:phase:)          what a click on a block opens (DiskMapClickSwitch): a card's Review or Smart Clean
//   DiskMapClickSwitch                             blocks answer a click; development builds only until the release cut-over
//
// Where the figures come from. `SmartCleanCards.make(clean:basis:)` gives one `SmartCleanCard` per card with something found: its
// `availableBytes` is `CleanHeadroomBasis.ownClean(in:part:)` (what a click on the card ticks) and its `selectedBytes` is the card's part
// of the one whole-selection pass `SmartCleanButton.sum` adds up for the round button. The model takes both as they are, so the blue
// bytes of every block add up to what the round button counts for those cards (HC32); a tick outside every card, which the round
// button also counts, has no block.
//
// Position while a scan runs. The treemap lays blocks out in the order given, so while scanning the caller's order (the order the cards were read)
// is kept and a newly read card is appended: earlier blocks only move because the whole map is re-fitted to the new total, never
// because a larger card arrived. The first six read are the blocks; later ones fold into `N more`. Once the scan is done the order is by size.
// Live note: core reports no per-card figures until a scan ends (the discovery is emptied meanwhile), so today a running scan draws
// the hatched block alone.
//
// After a relaunch (D17) the map draws the last scan's cards as `CleanLastScan` kept them, with the result's age in the head: the same
// found and ticked bytes from the same pass as the kept figure, so the blue still adds up to it. Never scanned, a kept result older than
// `CleanLastScan.freshFor`, or one kept before cards were (D18): a muted preview of fixed category blocks, no figure and no blue, under
// one centred Scan; the card keeps its height so nothing jumps after the first scan.

struct OverviewDiskMapModel: Equatable, Sendable {
    /// One Smart Clean card as the map reads it.
    struct Category: Equatable, Sendable {
        let id: String
        let name: String
        /// What the block's area is: the card's found bytes (never less than the ticked part, so the blue is never cut).
        let found: UInt64
        /// The part of the card in the round button's figure.
        let ticked: UInt64

        init(id: String, name: String, found: UInt64, ticked: UInt64) {
            self.id = id
            self.name = name
            self.found = max(found, ticked)
            self.ticked = ticked
        }

        init(card: SmartCleanCard) {
            self.init(id: card.id, name: card.name, found: card.availableBytes, ticked: card.selectedBytes)
        }

        init(saved: CleanLastScan.Card, name: String) {
            self.init(id: saved.id, name: name, found: saved.found, ticked: saved.ticked)
        }
    }

    /// Where Smart Clean stands, as the map needs it.
    enum Phase: Equatable, Sendable {
        /// No scan this session and no fresh kept cards from an earlier one: the muted preview under Scan (D18).
        case neverScanned
        /// No scan this session; the categories are the last scan's kept cards, `age` how old they are (`3 days ago`, D17).
        case saved(age: String)
        /// A scan runs: `previousTotal` is the last scan's figure (`CleanLastScan.bytes`, nil when there is none), `placesLeft` the
        /// places it has still to read.
        case scanning(previousTotal: UInt64?, placesLeft: Int)
        case done
    }

    enum Fill: Equatable, Sendable {
        /// The category's tone: found and not ticked.
        case tone(categoryID: String)
        /// The tone of the folded `N more` block.
        case neutral
        /// Ticked: the ready-to-clean blue.
        case ready
        /// The hatched block for places not read yet.
        case reading
        /// The single quiet block of an empty state.
        case empty
        /// A never-scanned preview block: the category's tone at low strength, its name, no size (D18).
        case preview(categoryID: String)
    }

    struct Block: Equatable, Identifiable, Sendable {
        let id: String
        let fill: Fill
        let rect: CGRect
        /// `Xcode`, `3 more`, `Still reading 8 places`; the empty state has its own words (`emptyTitle`).
        let name: String
        /// The size of this part (`4.80 GB`); nil for a reading or empty block.
        let size: String?
        let bytes: UInt64
        /// The Smart Clean card this block is part of; nil for `N more`, the hatched block, the empty state and the preview.
        var cardID: String? = nil
        /// The mock's thresholds on the block's own rectangle: under 46 pt wide or 24 pt tall hides the label.
        var showsName: Bool { rect.width >= Self.minimumNameWidth && rect.height >= Self.minimumNameHeight }
        /// The size shows beside the name when the block is wide, or fairly wide and not short.
        var showsSize: Bool { showsName && size != nil && (rect.width > 150 || (rect.width > 70 && rect.height >= 40)) }

        static let minimumNameWidth: CGFloat = 46
        static let minimumNameHeight: CGFloat = 24
    }

    /// How many categories get their own block; the rest fold into `N more` (D12).
    static let blockLimit = 6
    /// The share of the map the hatched block takes when no earlier scan says (a third).
    static let unknownReadingShare = 1.0 / 3.0
    /// The least and most of the map the hatched block takes once an earlier scan says how much there was.
    static let readingShare: ClosedRange<Double> = 0.12...0.6

    /// The map's blocks, each part of a category its own block, `N more` last (the hatched block just before it).
    let blocks: [Block]
    /// The head's right side: `37.3 GB found, blue is ready to clean`.
    let headLine: String
    /// Set only for an empty state: the one neutral block's words.
    let emptyTitle: String?
    let emptySentence: String?
    /// Never scanned: the map is the preview and the card draws one centred Scan over it.
    let offersScan: Bool
    /// What the card counts: every found byte and every ticked one, the folded categories included.
    let foundBytes: UInt64
    let readyBytes: UInt64

    init(categories: [Category], phase: Phase, size: CGSize) {
        let scanning: Bool = if case .scanning = phase { true } else { false }
        // Never scanned counts nothing: the preview's weights are not figures.
        let listed = phase == .neverScanned ? [] : categories.filter { $0.found > 0 }
        foundBytes = listed.reduce(0) { $0.saturatingAdd($1.found) }
        readyBytes = listed.reduce(0) { $0.saturatingAdd($1.ticked) }
        let whole = CGRect(origin: .zero, size: size)

        if phase == .neverScanned {
            // Fixed weights, so the preview never moves; the figures are not drawn and not counted.
            let cells = Self.squarify(Self.previewCategories.map { Double($0.found) }, in: whole)
            blocks = zip(Self.previewCategories, cells).map { category, cell in
                Block(id: "\(category.id)-preview", fill: .preview(categoryID: category.id), rect: cell, name: Self.label(forID: category.id, name: category.name),
                      size: nil, bytes: 0)
            }
            emptyTitle = nil
            emptySentence = nil
            offersScan = true
            headLine = "Not scanned"
            return
        }
        offersScan = false

        // Which categories get a block: the six largest once done, the first six read while scanning.
        let ranked = scanning ? listed : listed.enumerated().sorted {
            $0.element.found != $1.element.found ? $0.element.found > $1.element.found : $0.offset < $1.offset
        }.map(\.element)
        let own = Array(ranked.prefix(Self.blockLimit))
        let rest = ranked.dropFirst(Self.blockLimit)
        let more = rest.isEmpty ? nil : Category(id: Self.moreID, name: "\(rest.count) more", found: rest.reduce(0) { $0.saturatingAdd($1.found) },
                                                ticked: rest.reduce(0) { $0.saturatingAdd($1.ticked) })

        var items: [(category: Category, value: Double)] = own.map { ($0, Double($0.found)) }
        // `N more` is appended last; the hatched block goes in before it.
        var readingName: String?
        if case .scanning(let previous, let left) = phase {
            readingName = left > 0 ? "Still reading \(left) \(left == 1 ? "place" : "places")" : "Still reading"
            let read = own.reduce(0.0) { $0 + Double($1.found) } + Double(more?.found ?? 0)
            let share = Self.readingMapShare(read: read, previousTotal: previous)
            // The hatched block's value so that its area is `share` of the map; it is the whole map while nothing is read yet.
            let value = read > 0 ? read * share / (1 - share) : 1
            items.append((Category(id: Self.readingID, name: readingName ?? "", found: 0, ticked: 0), value))
        }
        if let more { items.append((more, Double(more.found))) }

        let cells = Self.squarify(items.map(\.value), in: whole)
        var made: [Block] = []
        for (item, cell) in zip(items, cells) {
            let category = item.category
            if category.id == Self.readingID {
                made.append(Block(id: "reading", fill: .reading, rect: cell, name: category.name, size: nil, bytes: 0))
            } else {
                made.append(contentsOf: Self.parts(of: category, in: cell))
            }
        }
        if made.isEmpty {
            // A scan that found nothing: one quiet block.
            emptyTitle = "Nothing found"
            emptySentence = "Smart Clean found nothing to clean right now."
            blocks = [Self.emptyBlock(in: whole, title: "Nothing found")]
            headLine = "Nothing found"
            return
        }
        emptyTitle = nil
        emptySentence = nil
        blocks = made
        let found = CleanCopy.bytes(foundBytes)
        let ready = readyBytes > 0 ? ", blue is ready to clean" : ""
        headLine = switch phase {
        // Nothing read yet says so in words, not `0 bytes so far`.
        case .scanning: foundBytes == 0 ? "Scanning" : "\(found) so far\(ready)"
        case .saved(let age): "\(found) found \(age)\(ready)"
        case .neverScanned, .done: "\(found) found\(ready)"
        }
    }

    /// What the map draws: this session's cards once it has scanned, the last scan's kept cards while they are fresh (D17), else the preview
    /// (D18).
    @MainActor static func source(mode: SmartCleanMode, layout: SmartCleanCards.Layout, lastScan: CleanLastScan?, placesLeft: Int, now: Date)
        -> (categories: [Category], phase: Phase)
    {
        switch mode {
        case .scanning: return (layout.cards.map(Category.init(card:)), .scanning(previousTotal: nil, placesLeft: placesLeft))
        case .results: return (layout.cards.map(Category.init(card:)), .done)
        case .idle:
            guard let lastScan, let cards = lastScan.freshCards(at: now) else { return ([], .neverScanned) }
            let saved = cards.map { Category(saved: $0, name: CleanCatalog.cardNames[$0.id] ?? $0.id) }
            return (saved, .saved(age: lastScan.age(at: now)))
        }
    }

    // MARK: Clicks

    /// What a click on a block opens (owner, 2026-12-11): Smart Clean with that card's Review open, or Smart Clean alone. It never ticks.
    enum Click: Equatable, Sendable {
        /// This session's card: its Review (or its own page, as the Smart Clean row's click does).
        case card(String)
        /// `N more`, the hatched block, the empty state, or a kept map from before a relaunch, which has no live card to review.
        case smartClean
    }

    /// The block's click; nil for the never-scanned preview, whose one control is Scan.
    static func click(on block: Block, phase: Phase) -> Click? {
        if case .preview = block.fill { return nil }
        if phase == .done, let cardID = block.cardID { return .card(cardID) }
        return .smartClean
    }

    static let moreID = "more"
    static let readingID = "reading"

    /// The never-scanned preview's blocks: six common categories with fixed weights (only their shares matter), largest first as a result
    /// would be. Their tones and short names are drawn; the weights never are.
    static let previewCategories: [Category] = [
        Category(id: "xc", name: "Xcode", found: 30, ticked: 0), Category(id: "pkg", name: "Packages", found: 22, ticked: 0),
        Category(id: "user-caches", name: "App caches", found: 16, ticked: 0), Category(id: "browser-caches", name: "Browsers", found: 12, ticked: 0),
        Category(id: "downloads-old", name: "Old downloads", found: 11, ticked: 0), Category(id: "logs", name: "Logs", found: 9, ticked: 0),
    ]

    // MARK: Words

    /// The map's label for a card (D12); a card with no short form keeps its name.
    static func label(forID id: String, name: String) -> String { shortNames[id] ?? name }

    static let shortNames: [String: String] = [
        "xc": "Xcode", "pkg": "Packages", "user-caches": "App caches", "tools": "Toolchains", "browser-caches": "Browsers",
        "downloads-old": "Old downloads", "screenshots-old": "Screenshots", "mail-attachments": "Mail", "agent-transcripts": "Transcripts",
        "logs": "Logs", "homebrew": "Homebrew", "models": "AI models",
    ]

    // MARK: Layout

    /// The share of the map the hatched block takes: what an earlier scan found beyond what is read now, kept between 12% and 60%;
    /// a third when no earlier scan says.
    static func readingMapShare(read: Double, previousTotal: UInt64?) -> Double {
        guard let previousTotal, previousTotal > 0 else { return unknownReadingShare }
        let previous = Double(previousTotal)
        let unread = previous > read ? (previous - read) / previous : 0
        return min(max(unread, readingShare.lowerBound), readingShare.upperBound)
    }

    private static func emptyBlock(in whole: CGRect, title: String) -> Block {
        Block(id: "empty", fill: .empty, rect: whole, name: title, size: nil, bytes: 0)
    }

    /// A category's cell as its tone part (found, not ticked) and its blue part (ticked), split along the cell's longer side with the blue
    /// part at the right or the foot. Areas follow the bytes exactly.
    private static func parts(of category: Category, in cell: CGRect) -> [Block] {
        let isMore = category.id == moreID
        let name = isMore ? category.name : label(forID: category.id, name: category.name)
        let toneFill: Fill = isMore ? .neutral : .tone(categoryID: category.id)
        func block(_ fill: Fill, _ rect: CGRect, _ bytes: UInt64) -> Block {
            Block(id: "\(category.id)-\(fill == .ready ? "ready" : "tone")", fill: fill, rect: rect, name: name, size: CleanCopy.bytes(bytes), bytes: bytes,
                  cardID: isMore ? nil : category.id)
        }
        if category.ticked >= category.found { return [block(.ready, cell, category.ticked)] }
        if category.ticked == 0 { return [block(toneFill, cell, category.found)] }
        let share = Double(category.ticked) / Double(category.found)
        let rest = category.found - category.ticked
        if cell.width >= cell.height {
            let blue = cell.width * share
            return [block(toneFill, CGRect(x: cell.minX, y: cell.minY, width: cell.width - blue, height: cell.height), rest),
                    block(.ready, CGRect(x: cell.maxX - blue, y: cell.minY, width: blue, height: cell.height), category.ticked)]
        }
        let blue = cell.height * share
        return [block(toneFill, CGRect(x: cell.minX, y: cell.minY, width: cell.width, height: cell.height - blue), rest),
                block(.ready, CGRect(x: cell.minX, y: cell.maxY - blue, width: cell.width, height: blue), category.ticked)]
    }

    /// Squarified treemap (Bruls, Huizing, van Wijk) of `values` in `box`, in the order given; a cell's area is its value's share of the sum.
    /// The mock's `squarify`, ported.
    static func squarify(_ values: [Double], in box: CGRect) -> [CGRect] {
        let total = values.reduce(0, +)
        guard total > 0, box.width > 0, box.height > 0 else { return values.map { _ in .zero } }
        let scale = Double(box.width * box.height) / total
        var out: [CGRect] = []
        var index = 0
        var x = Double(box.minX), y = Double(box.minY), width = Double(box.width), height = Double(box.height)
        func worst(_ areas: ArraySlice<Double>, _ side: Double) -> Double {
            let sum = areas.reduce(0, +)
            guard sum > 0, let high = areas.max(), let low = areas.min(), low > 0 else { return .infinity }
            return max(side * side * high / (sum * sum), sum * sum / (side * side * low))
        }
        let areas = values.map { $0 * scale }
        while index < areas.count {
            let side = min(width, height)
            var end = index + 1
            while end < areas.count, worst(areas[index...end], side) <= worst(areas[index..<end], side) { end += 1 }
            let row = areas[index..<end]
            let sum = row.reduce(0, +)
            if width >= height {
                let columnWidth = sum / height
                var cursor = y
                for area in row {
                    let cellHeight = columnWidth > 0 ? area / columnWidth : 0
                    out.append(CGRect(x: x, y: cursor, width: columnWidth, height: cellHeight))
                    cursor += cellHeight
                }
                x += columnWidth
                width -= columnWidth
            } else {
                let rowHeight = sum / width
                var cursor = x
                for area in row {
                    let cellWidth = rowHeight > 0 ? area / rowHeight : 0
                    out.append(CGRect(x: cursor, y: y, width: cellWidth, height: rowHeight))
                    cursor += cellWidth
                }
                y += rowHeight
                height -= rowHeight
            }
            index = end
        }
        return out
    }
}

/// The Disk map's clickable blocks (owner, 2026-12-11). On only in development builds (`TINY_SNAPSHOTS`, which `build-native-app.sh` sets
/// and `--distribution` omits); `TINY_DISK_MAP_CLICK=0` turns it off there. Checks set `override`. The cut-over deletes this switch.
enum DiskMapClickSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool {
        if let override { return override }
        #if TINY_SNAPSHOTS
        return ProcessInfo.processInfo.environment["TINY_DISK_MAP_CLICK"] != "0"
        #else
        return false
        #endif
    }
}
