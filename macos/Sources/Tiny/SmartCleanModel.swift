import Foundation
import TinyEngine

// What Smart Clean shows and says (SM1–SM6, SM3a; 2026-11-06-smart-clean-honest.md SL2–SL7). Logic only: no SwiftUI,
// no disk reads, no polling, no cleanup. Every figure comes from the Headroom basis (`CleanHeadroom.swift`), so a tile, the round
// button and the disk bar always agree with what their Clean would remove.
//
// Public API
//   SmartCleanPlaces            the categories one Smart Clean scan names, the place count
//   SmartCleanStatus            idle, scanning or results, whether a press is waiting (SN6), why Clean is inert
//   SmartCleanScanTracker       the scanning line, bytes found and the bar's parts per screen, the places done, from core's progress callbacks
//   SmartCleanDisk              `CleanDiskReading`: the startup disk's capacity and free space, in the signed bytes the Headroom reading takes
//   SmartCleanButton            the round button's face: Clean and the selection's amount, Pick a card, or Scan
//   SmartCleanResults           the cards (SmartCleanCards.swift) + the Headroom reading + the round button's face, scope and ring

// MARK: Places

enum SmartCleanPlaces {
    /// SM1/SN1: one scan names every category of the three card screens, never an empty list (core reads that as "all").
    static var scanIDs: [String] { CleanCatalog.smartCleanIDs }
    static var scanSet: Set<String> { Set(scanIDs) }
    /// Idle ("37 places · read-only") and scanning ("24 of 37 places") count the same thing: what the scan names.
    static var placeCount: Int { scanIDs.count }

    static let title = "Smart Clean"
    static let idleTitle = CleanStageCopy.idleTitle
    static var idleLine: String { "\(placeCount) places · read-only" }
    static let waitingTitle = "Waiting"
}

// MARK: Status

enum SmartCleanMode: Equatable {
    /// Nothing scanned for this screen yet: the centred Scan this Mac sphere.
    case idle
    /// A scan naming all of Smart Clean's categories runs: the sphere is Stop.
    case scanning
    /// Every category has a result: the docked round button.
    case results
}

struct SmartCleanStatus: Equatable {
    var mode: SmartCleanMode
    /// Smart Clean's scan was pressed while a scan or a clean ran, and waits for it (SN6).
    var isWaiting: Bool
    /// Why a Clean button is inert right now (a scan or a clean runs), for its tooltip; nil when it is not (SN6). The cards
    /// are inert with it too.
    var inertReason: String?
    /// Another feature's running scan, which holds the Clean button up and nothing else: cards still tick
    /// (PR10). Nil when none, and while `inertReason` already says why.
    var cleanHeldBy: String?

    @MainActor static func of(_ clean: CleanState) -> SmartCleanStatus {
        let wanted = SmartCleanPlaces.scanSet
        let ledger = clean.scopeLedger
        // A scan on one card screen covers part of it only: Smart Clean keeps showing what it showed, and a press waits.
        let scanning = clean.phase == .scanning && wanted.isSubset(of: ledger.scanning)
        let covered = wanted.isSubset(of: ledger.covered)
        return SmartCleanStatus(mode: scanning ? .scanning : covered ? .results : .idle,
                                isWaiting: !scanning && wanted.isSubset(of: ledger.queued),
                                inertReason: clean.phase == .executing ? "A clean is running" : clean.phase == .scanning ? "A scan is running" : nil,
                                cleanHeldBy: clean.phase == .executing || clean.phase == .scanning ? nil : clean.scanElsewhere())
    }
}

// MARK: Scanning

/// The line under the sphere while it scans: `Developer · Hugging Face models · 24 of 37 places` (SM2).
struct SmartCleanScanLine: Equatable {
    let screen: CleanCatalog.Screen?
    let place: String?
    let completed: Int
    let total: Int

    var count: String { "\(completed) of \(total) places" }
    /// The part set in primary text; nil when core has not named a place yet.
    var lead: String? { screen?.title }
    /// What follows it in secondary text.
    var rest: String { ([place, count].compactMap { $0 }).joined(separator: " · ") }
    var spoken: String { ([lead, place, count].compactMap { $0 }).joined(separator: ", ") }
}

/// Core reports `(places checked, total, label and category ID of the place being checked)`, and since the scan counts bytes, what it has found so
/// far (each path once) with the category it finished last. The ring fills by places checked; the centre counts the found bytes and
/// the bar splits what is checked by the screens the found bytes belong to.
struct SmartCleanScanTracker: Equatable {
    private(set) var total: Int
    private(set) var completed = 0
    private(set) var place: String?
    private var current: CleanCatalog.Screen?
    private var found: UInt64 = 0
    private var foundByScreen: [CleanCatalog.Screen: UInt64] = [:]
    /// The category IDs this scan has finished, and the one core is checking now (nil before its first update and after its last).
    /// Core checks one place at a time, in its provider order rather than the catalogue's (`all_providers_with`), so families
    /// interleave; it names each place before checking it.
    private(set) var checkedIDs: Set<String> = []
    private(set) var currentID: String?

    init(total: Int = SmartCleanPlaces.placeCount) { self.total = max(total, 1) }

    var fraction: Double { min(1, Double(completed) / Double(total)) }

    /// Every place is checked: core's last update says `total of total`.
    var isComplete: Bool { completed >= total }

    /// The bytes found so far in one family's places (the bar's part before it is scaled).
    func foundBytes(in screen: CleanCatalog.Screen) -> UInt64 { foundByScreen[screen] ?? 0 }

    var line: SmartCleanScanLine { SmartCleanScanLine(screen: current, place: place, completed: completed, total: total) }

    /// What the sphere's centre counts up; nil until something is found, so the sphere shows its magnifier meanwhile.
    var foundBytes: UInt64? { found > 0 ? found : nil }

    mutating func observe(_ progress: FfiProgress) {
        if let reported = progress.total, reported > 0 { total = Int(reported) }
        completed = min(Int(clamping: progress.completed), total)
        place = progress.message.isEmpty ? place : progress.message
        // The place named before this one is done, and so is the one core says it finished last (an update can be dropped on the way
        // to the main actor); the last update names none: every place is checked.
        if let finished = progress.category { checkedIDs.insert(finished) }
        if let id = progress.currentCategory {
            if let was = currentID, was != id { checkedIDs.insert(was) }
            currentID = id
        } else if isComplete {
            if let was = currentID { checkedIDs.insert(was) }
            currentID = nil
        }
        let previous = current
        if let screen = progress.currentCategory.flatMap(CleanCatalog.screen(of:)) { current = screen }
        // Core names a place before it checks it, so the place finished since the last update was the previous update's.
        let finished = previous ?? current ?? CleanCatalog.Screen.allCases[0]
        // The bytes new since the last update belong to the category it finished; one unknown to the catalogue keeps the
        // finished place's screen. A total never goes down, so a late update changes nothing.
        if let reported = progress.foundBytes, reported > found {
            let owner = progress.category.flatMap(CleanCatalog.screen(of:)) ?? finished
            foundByScreen[owner, default: 0] += reported - found
            found = reported
        }
    }

    /// Each screen's share of the whole bar (0...1), in screen order; zero-width parts left out. A screen's part is its share of the
    /// bytes found within the places checked, so the bar is as full as the ring.
    var segments: [(screen: CleanCatalog.Screen, fraction: Double)] {
        guard found > 0 else { return [] }
        return CleanCatalog.Screen.allCases.compactMap { screen in
            let bytes = foundByScreen[screen] ?? 0
            return bytes == 0 ? nil : (screen, fraction * Double(bytes) / Double(found))
        }
    }
}

// MARK: Results

/// The startup disk in the signed bytes `HeadroomReading.build` takes. AC8: read from `StorageState.diskCapacity`, which the
/// screen refreshes on appearing and when a scan or a clean ends, never on a timer.
/// The startup disk's total and free bytes, for the bar (Smart Clean's `SmartCleanDisk` is the same).
struct CleanDiskReading: Equatable {
    let capacity: Int64
    let free: Int64

    init(capacity: Int64, free: Int64) {
        self.capacity = capacity
        self.free = free
    }

    /// Nil without a sample, or when it cannot be shown honestly (no total, or more free than total).
    init?(_ disk: FfiDiskCapacity?) {
        guard let disk, StorageState.usedBytes(disk) != nil else { return nil }
        self.init(capacity: Int64(clamping: disk.totalBytes), free: Int64(clamping: disk.availableBytes))
    }

    /// One read of the startup volume, taken when a screen appears and when a scan or a run ends; never polled.
    static func startupVolume() -> CleanDiskReading? {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, let free = values.volumeAvailableCapacity, total > 0, free <= total else { return nil }
        return CleanDiskReading(capacity: Int64(total), free: Int64(free))
    }
}

typealias SmartCleanDisk = CleanDiskReading

/// What the round button reads (SL7, FG1): Clean and what the selection surely frees now; Clean and where the rest goes when nothing
/// in it frees space for sure (the Trash, a tool's prune, a runtime request); Pick a card, inert, when nothing is selected; Scan when
/// the scan found nothing at all.
enum SmartCleanButton: Equatable {
    case clean(CleanFigure)
    /// Selected, but nothing in it is deleted for good now: "2 GB to Trash", "up to 1.2 GB", never a freed figure.
    case cleanApart(String?)
    case pick
    case scan

    var isClean: Bool {
        switch self {
        case .clean, .cleanApart: true
        case .pick, .scan: false
        }
    }

    var title: String {
        switch self {
        case .clean, .cleanApart: "Clean"
        case .pick: "Pick a card"
        case .scan: "Scan"
        }
    }

    var detail: String? {
        switch self {
        case .clean(let figure): figure.text
        case .cleanApart(let apart): apart
        case .pick, .scan: nil
        }
    }

    var spoken: String {
        switch self {
        case .clean(let figure): "Clean \(figure.spoken)"
        case .cleanApart(let apart?): "Clean, \(apart)"
        case .cleanApart(nil), .pick, .scan: title
        }
    }

    /// HC32, FG1: the figure is the sum of the selected cards' figures, Trash-bound bytes included and no second line. A selection
    /// that adds up to nothing (empty folders) still cleans, with no figure.
    static func of(_ layout: SmartCleanCards.Layout, hasCards: Bool) -> SmartCleanButton {
        if layout.sumBytes > 0 { return .clean(layout.sum) }
        return layout.selection.isEmpty ? (hasCards ? .pick : .scan) : .cleanApart(nil)
    }

    /// HC32: the selected cards' figures added up (`CleanCardsAdapter.amount` per card, so a prune-only card adds its "up to"), plus
    /// whatever is ticked outside every card. `byGroup`: each card's part of one whole-selection pass. `up to` when a prune-only card adds,
    /// else a floor (`+`) when part could not be read.
    static func sum(whole: CleanRemoval, byGroup: [String: CleanScopeTotals]) -> (bytes: UInt64, mark: CleanSizeMark) {
        var bytes: UInt64 = 0, inCards: UInt64 = 0, upTo = false, floor = whole.totals.isFloor
        for part in byGroup.values {
            let (figure, mark) = CleanCardsAdapter.amount(part)
            bytes += figure
            inCards += part.bytes
            upTo = upTo || mark == .upTo
            floor = floor || part.isFloor
        }
        bytes += whole.totals.bytes > inCards ? whole.totals.bytes - inCards : 0
        return (bytes, upTo ? .upTo : floor ? .atLeast : .exact)
    }

    /// Why the face does nothing, for its tooltip (SL7); nil when it acts.
    var inertReason: String? { self == .pick ? "Nothing is selected. Click a card to add it to Clean." : nil }
}

struct SmartCleanResults: Equatable {
    /// Cards with something found, largest first (SL4).
    let cards: [SmartCleanCard]
    /// SL4a: "Quit Google Chrome to scan Browser Caches.", one line for every open app, with one Scan again; nil when none.
    var skippedLine: String?
    /// What TinySift found but cannot remove, after the cards (MN1); never in a figure.
    let manual: [SmartCleanManualLine]
    /// The round button's scope: the selected items of every card (SL7).
    let selection: CleanRemoval
    let button: SmartCleanButton
    /// Nil without a disk reading: the screen then shows the cards and the button only.
    let reading: HeadroomReading?
    /// The Clean button's ring: one arc per family with a selection, as long as its selected bytes; never an Other arc.
    let arcs: [CleanRoundRing.Arc]

    @MainActor static func make(clean: CleanState, basis: CleanHeadroomBasis, disk: SmartCleanDisk?, xcode: XcodePresence = .system,
                                appName: OpenAppName = .system) -> SmartCleanResults {
        let manual = SmartCleanManual.lines(clean: clean, xcode: xcode)
        let layout = SmartCleanCards.make(clean: clean, basis: basis)
        let selected = layout.selection
        let button = SmartCleanButton.of(layout, hasCards: !layout.cards.isEmpty)
        let screens = CleanCatalog.Screen.allCases
        // The bar has no dimmed own-Clean part any more: what is in play is the selection, in its families' tones.
        let reading = disk.map {
            HeadroomReading.build(capacity: $0.capacity, freeNow: $0.free, screens: screens, ownBytes: selected.byScreen.mapValues(\.total),
                                  round: selected.byScreen)
        }
        return SmartCleanResults(cards: layout.cards, skippedLine: layout.skippedLine(appName), manual: manual, selection: selected,
                                 button: button, reading: reading, arcs: CleanRoundRing.arcs(roundBytes: layout.familyBytes))
    }
}

