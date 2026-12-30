import Foundation
import TinyEngine

// The Smart Clean sheet while a scan runs: every group in one fixed list, each with where it stands (spec 2026-12-13-widget-board, D280).
// Logic only: `SmartCleanScanListView` draws it.
//
// Public API
//   SmartCleanScanListSwitch   on in development and canary builds only
//   SmartCleanScanList         the groups in scan order, what the finished ones hold, and the one being checked

/// Whether a running scan's sheet, or a running Clean's (`SmartCleanRunList`, D315), lists its groups, a click on Smart Clean's tile opens that sheet, and Scan Again says how far it is: on
/// in development and canary builds, where the Develop menu turns it off and on; off in a release until the owner says it is on. Checks
/// set `override`.
enum SmartCleanScanListSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.smartCleanScanList) }
}

/// The groups of a running scan. Core reads one place at a time and says what each held once it is read; a group is done when every place
/// of it is, and only then has a figure, so no amount shows for a group still being checked.
struct SmartCleanScanList: Equatable {
    enum State: Equatable {
        case waiting
        /// Core is on one of its places now; one group at a time.
        case scanning
        /// Some of its places are read and core went on to another group: core's order interleaves them.
        case partly(done: Int, total: Int)
        case found(UInt64, CleanSizeMark)
        /// Every place was read and holds nothing.
        case nothing
        /// Done, with no figure and no claim that it is empty: an open app holds it, or a folder could not be read.
        case checked
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        let symbol: String
        let state: State

        /// What stands at the row's end; nil for a group whose turn has not come.
        var words: String? {
            switch state {
            case .waiting: nil
            case .scanning: SmartCleanScanList.checking
            case .partly(let done, let total): "\(done) of \(total) places checked"
            case .found(let bytes, let mark): CleanFigure.amount(bytes, mark: mark)
            case .nothing: SmartCleanScanList.nothingFound
            case .checked: SmartCleanScanList.checkedWord
            }
        }

        var spoken: String { "\(name), \(words.map(CleanSizeMark.spoken(written:)) ?? SmartCleanScanList.waitingWord)" }
    }

    /// In the order the scan reaches them, which does not change while it runs.
    let rows: [Row]
    /// What the finished groups hold: the sum of the figures listed. A path two groups share counts in the first.
    let foundBytes: UInt64

    var figure: String? {
        let counted = rows.filter { !FoundMore.countsOnlyTicks($0.id) }
        return foundBytes > 0 ? CleanFigure.amount(foundBytes, mark: BoardClean.mark(counted.compactMap(Self.group))) : nil
    }
    /// The group being checked, which the list keeps in view.
    var currentID: String? { rows.first { $0.state == .scanning }?.id }

    static let checking = "Checking…"
    static let nothingFound = "Nothing found"
    static let checkedWord = "Checked"
    static let waitingWord = "Waiting"
    static let foundSoFar = "found so far"
    static let nothingYet = "Nothing found yet"
    static let scanningAgain = "Scanning again"

    /// `places`: core's categories in scan order (`FfiProgress.places`); empty before its first update, and so is the list. `entries`:
    /// Smart Clean's groups. Project Output and Recent Projects share their places, and only the finished scan can tell which of them an
    /// item belongs to, so until then they are one row, and its size a ceiling: Clean leaves out the projects in use.
    init(places: [FfiScanPlace], entries: [CleanCatalog.SmartEntry]) {
        // Core reads them in order, so the first one not read is the one it is on.
        let current = places.firstIndex { $0.foundBytes == nil }
        let joinsProjects = entries.contains { $0.part == .recent }
        var found: [(first: Int, row: Row, bytes: UInt64)] = []
        for entry in entries where entry.part == .idle {
            let ids = Set(entry.card.categoryIDs)
            let own = places.indices.filter { ids.contains(places[$0].category) }
            guard let first = own.first else { continue }
            let read = own.filter { places[$0].foundBytes != nil }
            let both = joinsProjects && entry.card.id == CleanCatalog.projectOutputID
            let state: State, bytes: UInt64
            if read.count == own.count {
                bytes = read.reduce(UInt64(0)) { $0.saturatingAdd(places[$1].foundBytes ?? 0) }
                let more = read.contains { places[$0].more }
                let mark = CleanSizeMark(unreadable: more, upperBound: both || read.contains { places[$0].upperBound })
                state = bytes > 0 ? .found(bytes, mark) : more ? .checked : .nothing
            } else {
                bytes = 0
                state = current.map { own.contains($0) } == true ? .scanning : read.isEmpty ? .waiting : .partly(done: read.count, total: own.count)
            }
            let name = CleanCatalog.cardNames[entry.card.id] ?? entry.card.title
            let row = Row(id: entry.card.id, name: both ? "\(name) & \(CleanCatalog.recentProjects.title)" : name,
                          symbol: SmartCleanGroupSymbol.of(entry.card.id), state: state)
            found.append((first, row, bytes))
        }
        rows = found.sorted { $0.first < $1.first }.map(\.row)
        // No size of a group that counts only once ticked: the finished scan's total leaves it out.
        foundBytes = found.filter { !FoundMore.countsOnlyTicks($0.row.id) }.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
    }

    /// The running scan's list, with no group before core's first update; nil with the switch off or while none runs.
    @MainActor static func of(_ clean: CleanState) -> SmartCleanScanList? {
        // `scanTracker` is not observed; reading `progress` redraws what shows this on each of core's updates.
        _ = clean.progress
        guard SmartCleanScanListSwitch.isOn, clean.phase == .scanning else { return nil }
        return SmartCleanScanList(places: clean.scanTracker.places, entries: clean.smartCards)
    }

    private static func group(_ row: Row) -> BoardClean.Group? {
        guard case .found(let bytes, let mark) = row.state else { return nil }
        return (id: row.id, bytes: bytes, mark: mark)
    }
}
