import Foundation
import TinyEngine

// The step after a clean that moved something to the Trash (spec 2026-12-24-empty-trash-step): the Result sheet says the space is still
// taken and offers Empty Trash, the confirmation names what goes for good, and the emptied Trash has a result of its own. Logic only.
//
// Public API
//   EmptyTrashSwitch.isOn                                         whether this build and the Develop menu show the step
//   TrashHoldings.make(categories:ids:)                           what the scanned Trash row holds; nil when the scan read no contents
//   TrashHoldings.readEmpty(_:)                                   the scan read the whole Trash and it holds nothing
//   EmptyTrashConfirmation.copy(_:scope:categories:cleanStartedAt:endsUndo:)   the confirmation's words and its list of names
//   TrashFreed.make(_:record:)                                    the line a tool's sheet shows once its Empty Trash emptied the Trash

/// On in development and canary builds only until the maintainer turns it on for release; there the Develop menu turns it off and on
/// again at once (`DevFlags`). Checks and scenes set `override`.
enum EmptyTrashSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.emptyTrashStep) }

    /// Whether an Empty Trash names what goes for good: with the step, and with the board's Trash tile, whose only words are that dialog's.
    static var namesTrash: Bool { isOn || TrashTileSwitch.isOn }
}

/// What the Trash row's own scan read at the top of the Trash: core names the largest entries and counts the others.
struct TrashHoldings: Equatable {
    struct Entry: Equatable {
        let path: String
        let bytes: UInt64
        /// When it arrived in the Trash, in Unix seconds; nil when the disk does not record it.
        let added: Int64?
    }

    /// The entries core named, largest first.
    let named: [Entry]
    /// Every top-level item, the unnamed ones included.
    let count: UInt64

    static func make(categories: [FfiCleanCategory], ids: Set<String>) -> TrashHoldings? {
        var named: [Entry] = []
        var rest: UInt64 = 0
        for candidate in categories.filter({ $0.id == "trash" }).flatMap(\.candidates) where ids.contains(candidate.id) {
            for fact in candidate.evidence {
                switch fact {
                case let .trashEntry(name, bytes, addedAt):
                    named.append(Entry(path: (candidate.path as NSString).appendingPathComponent(name), bytes: bytes, added: addedAt))
                case let .trashRest(count, _):
                    rest = rest.saturatingAdd(count)
                default: break
                }
            }
        }
        guard !named.isEmpty || rest > 0 else { return nil }
        named.sort { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.path < $1.path }
        return TrashHoldings(named: named, count: UInt64(named.count).saturatingAdd(rest))
    }

    /// The items core did not name.
    var unnamed: UInt64 { count - UInt64(named.count) }

    /// How many named entries arrived before `start`. An entry with no date is not counted, so with one, or with unnamed items, this is
    /// a floor. A count and not a size: core measures an entry's blocks and the row's freed bytes by different rules.
    func items(before start: Date) -> (count: UInt64, isFloor: Bool) {
        let second = Int64(start.timeIntervalSince1970.rounded(.down))
        let older = named.filter { $0.added.map { $0 < second } == true }
        return (UInt64(older.count), unnamed > 0 || named.contains { $0.added == nil })
    }

    /// Core lists the Trash folder itself even when nothing is in it: a row read in full that names and counts no item is an empty Trash.
    /// A row with anything unread is not known to be empty.
    static func readEmpty(_ categories: [FfiCleanCategory]) -> Bool {
        let rows = categories.filter { $0.id == "trash" }
        return !rows.isEmpty && rows.allSatisfy { row in
            row.status == .found && row.unreadable.isEmpty && !row.candidates.isEmpty && row.candidates.allSatisfy { $0.unreadableEntries == 0 }
                && make(categories: [row], ids: Set(row.candidates.map(\.id))) == nil
        }
    }
}

enum EmptyTrashConfirmation {
    /// How many names the dialog lists before `and N more`.
    static let listed = 5

    /// `base` is the confirmation as `CleanCardsConfirmation` words it. The Trash alone: how many items go for good, what was there before
    /// the clean that began at `cleanStartedAt`, how far Finder reaches, and the largest names. The Trash among other groups: one sentence
    /// more. A Trash whose contents the scan could not read keeps today's words. `endsUndo`: a tool still offers an Undo that puts back
    /// from the Trash, which every one of these ends.
    static func copy(_ base: ConfirmationCopy, scope: CleanControlScope, categories: [FfiCleanCategory], cleanStartedAt: Date? = nil,
                     endsUndo: Bool = false) -> ConfirmationCopy {
        guard let holdings = TrashHoldings.make(categories: categories, ids: scope.candidateIDs) else {
            return endsUndo ? base.saying("\(base.message) \(undoEnds)") : base
        }
        let undo = endsUndo ? [undoEnds] : []
        guard scope.emptiesTrash else { return base.saying(([base.message, inTheTrash(holdings.count)] + undo).joined(separator: " ")) }
        let amount = unbroken(CleanFigure.amount(scope.bytes, mark: scope.mark))
        var lines = ["\(items(holdings.count)) · \(amount). Everything in the Trash is deleted for good and can’t be put back."]
        if let cleanStartedAt {
            let older = holdings.items(before: cleanStartedAt)
            if let line = before(older.count, of: holdings.count, isFloor: older.isFloor) { lines.append(line) }
        }
        lines += undo
        lines.append(CleanCopy.emptyTrashReach)
        var copy = ConfirmationCopy(title: base.title, message: lines.joined(separator: " "), confirmLabel: base.confirmLabel,
                                isDestructive: base.isDestructive, cancelLabel: base.cancelLabel, detail: base.detail)
        copy.paths = holdings.named.prefix(listed).map(\.path)
        copy.showsNames = true
        let more = holdings.count - UInt64(copy.paths.count)
        copy.pathsMore = more > 0 ? (copy.paths.isEmpty ? items(more) : "and \(more) more") : nil
        return copy
    }

    static let undoEnds = "Any Undo still offered ends too."

    /// What was there before the clean; nil when every item is known to be the clean's or newer. Items nobody can date are said to be
    /// unknown, never left out: silence would read as "only this clean's".
    static func before(_ older: UInt64, of count: UInt64, isFloor: Bool) -> String? {
        if older == 0 { return isFloor ? "Some of it may have been there before this clean." : nil }
        if older == count { return "All of it was there before this clean." }
        return "\(isFloor ? "At least " : "")\(items(older)) \(older == 1 ? "was" : "were") there before this clean."
    }

    static func inTheTrash(_ count: UInt64) -> String { "This also deletes the \(items(count)) in the Trash." }

    private static func items(_ count: UInt64) -> String { "\(count) \(count == 1 ? "item" : "items")" }

    /// An amount with no break inside it, so a dialog never wraps a number away from its unit.
    private static func unbroken(_ amount: String) -> String { amount.replacingOccurrences(of: " ", with: "\u{00A0}") }
}

extension ConfirmationCopy {
    /// The same confirmation with another message.
    fileprivate func saying(_ message: String) -> ConfirmationCopy {
        var copy = ConfirmationCopy(title: title, message: message, confirmLabel: confirmLabel, isDestructive: isDestructive,
                                    cancelLabel: cancelLabel, detail: detail)
        copy.paths = paths
        copy.pathsMore = pathsMore
        copy.note = note
        return copy
    }
}

/// An Empty Trash pressed on a tool's sheet that emptied the Trash: what core measured as freed, and which run's disk readings go with it.
struct EmptiedTrash: Equatable {
    let place: BoardSheet.Kind
    let freed: UInt64
    let upperBound: Bool
    let startedAt: Date?
}

/// The line that takes the move's place on that sheet: `7.4 GB freed` over `Free now 53.8 GB · was 46.4 GB`.
struct TrashFreed: Equatable {
    let title: String
    let detail: String?

    /// `record`: the recorder's latest run. The readings are said only while it is this run's own (`startedAt`), and follow its later one.
    static func make(_ emptied: EmptiedTrash, record: CleanRunReport?) -> TrashFreed {
        let title = emptied.freed > 0
            ? "\(emptied.upperBound ? "up to " : "")\(CleanCopy.bytes(emptied.freed)) \(BoardResult.freedWord)" : BoardResult.emptiedTitle
        guard let record, record.startedAt == emptied.startedAt, record.freeSpace.count > 1 else { return TrashFreed(title: title, detail: nil) }
        let space = LookSmartCleanFreeSpace(before: record.freeSpace.first?.freeBytes, now: record.freeSpace.last?.freeBytes, capacity: nil)
        let held = CleanDoneModel(freedBytes: emptied.freed, upperBound: emptied.upperBound, freeRise: record.freeRise).holdsSpaceLine
        let lines = [space?.line, held].compactMap { $0 }
        return TrashFreed(title: title, detail: lines.isEmpty ? nil : lines.joined(separator: "\n"))
    }
}
