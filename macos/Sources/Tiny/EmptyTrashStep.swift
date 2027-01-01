import Foundation
import TinyEngine

// The step after a clean that moved something to the Trash (spec 2026-12-24-empty-trash-step): the Result sheet says the space is still
// taken and offers Empty Trash, the confirmation names what goes for good, and the emptied Trash has a result of its own. Logic only.
//
// Public API
//   TrashHoldings.make(categories:ids:)                           what the scanned Trash row holds; nil when the scan read no contents
//   TrashHoldings.readEmpty(_:)                                   the scan read the whole Trash and it holds nothing
//   TrashHoldings.unreadFolder(_:ids:)                            the Trash's folder when the scan could not read what is in it
//   EmptyTrashConfirmation.copy(_:scope:categories:cleanStartedAt:endsUndo:)   the confirmation's words and its boxes of names
//   TrashFreed.make(_:record:)                                    the line a tool's sheet shows once its Empty Trash emptied the Trash

/// What the Trash row's own scan read at the top of the Trash: core names the largest entries and counts the others.
struct TrashHoldings: Equatable {
    struct Entry: Equatable {
        let path: String
        let bytes: UInt64
        /// When it arrived in the Trash, in Unix seconds; nil when the disk does not record it.
        let added: Int64?
    }

    /// The Trash's own folder.
    let folder: String
    /// The entries core named, largest first.
    let named: [Entry]
    /// Every top-level item, the unnamed ones included.
    let count: UInt64
    /// What the entries take on disk one by one, the unnamed ones included. More than emptying frees when they share blocks.
    let bytes: UInt64

    static func make(categories: [FfiCleanCategory], ids: Set<String>) -> TrashHoldings? {
        var named: [Entry] = []
        var rest: UInt64 = 0, bytes: UInt64 = 0
        var folder: String?
        for candidate in categories.filter({ $0.id == "trash" }).flatMap(\.candidates) where ids.contains(candidate.id) {
            folder = folder ?? candidate.path
            for fact in candidate.evidence {
                switch fact {
                case let .trashEntry(name, size, addedAt):
                    bytes = bytes.saturatingAdd(size)
                    named.append(Entry(path: (candidate.path as NSString).appendingPathComponent(name), bytes: size, added: addedAt))
                case let .trashRest(count, size):
                    bytes = bytes.saturatingAdd(size)
                    rest = rest.saturatingAdd(count)
                default: break
                }
            }
        }
        guard let folder, !named.isEmpty || rest > 0 else { return nil }
        named.sort { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.path < $1.path }
        return TrashHoldings(folder: folder, named: named, count: UInt64(named.count).saturatingAdd(rest), bytes: bytes)
    }

    /// The Trash's folder when the scan could not read what is in it, as without Full Disk Access; nil when it could, or when `ids` holds no
    /// Trash row.
    static func unreadFolder(_ categories: [FfiCleanCategory], ids: Set<String>) -> String? {
        guard make(categories: categories, ids: ids) == nil else { return nil }
        return categories.filter { $0.id == "trash" }.lazy.compactMap { row in
            row.candidates.first { ids.contains($0.id) && ($0.unreadableEntries > 0 || !row.unreadable.isEmpty) }?.path
        }.first
    }

    /// The items core did not name.
    var unnamed: UInt64 { count - UInt64(named.count) }

    /// The named entries that arrived before `start`, and how many items nobody can place: named with no date, or not named. With one of
    /// those, `older` is a floor.
    func split(at start: Date) -> (older: [Entry], unsure: UInt64) {
        let second = Int64(start.timeIntervalSince1970.rounded(.down))
        return (named.filter { $0.added.map { $0 < second } == true }, unnamed.saturatingAdd(UInt64(named.filter { $0.added == nil }.count)))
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
    /// How many names a dialog with one box lists; with two, the box of older items lists `ConfirmationCopy.Section`'s own number.
    static let listed = 5
    /// Under the worktrees `CleanHistory.naming` lists, a box has room for this many.
    static let listedUnderRows = 2

    static let deletes = "Everything in the Trash is deleted for good and can’t be put back."
    static let unread = "TinySift could not read what is in it."
    static let unreadInTheTrash = "This also deletes everything in the Trash, which TinySift could not read."
    static let undoEnds = "Any Undo still offered ends too."
    static let olderTitle = "There before this clean"
    /// Not `From this clean`: something else may have gone to the Trash after it.
    static let newerTitle = "Since this clean"
    static let restTitle = "Everything else"
    static let allTitle = "In the Trash"
    /// Items nobody can date are said to be unknown, never left out: silence would read as "only this clean's".
    static let mayBeOlder = "Some of it may have been there before this clean."

    /// `base` is the confirmation as `CleanCardsConfirmation` words it. The Trash alone: what was there before the clean that began at
    /// `cleanStartedAt` in a box of its own, asked about in the title, then the rest; with nothing older, one box of the largest names. The
    /// Trash among other groups: one sentence more. A Trash whose contents the scan could not read has no count and no size to name, so the
    /// dialog says that and that all of it goes for good. `endsUndo`: a tool still offers an Undo that puts back from the Trash, which every
    /// one of these ends.
    static func copy(_ base: ConfirmationCopy, scope: CleanControlScope, categories: [FfiCleanCategory], cleanStartedAt: Date? = nil,
                     endsUndo: Bool = false, now: Date = Date()) -> ConfirmationCopy {
        guard let holdings = TrashHoldings.make(categories: categories, ids: scope.candidateIDs) else {
            let undo = endsUndo ? [undoEnds] : []
            guard let folder = TrashHoldings.unreadFolder(categories, ids: scope.candidateIDs) else {
                return endsUndo ? base.saying("\(base.message) \(undoEnds)") : base
            }
            guard scope.emptiesTrash else { return base.saying(([base.message, unreadInTheTrash] + undo).joined(separator: " ")) }
            var copy = base.saying(([unread, deletes] + undo + [CleanCopy.emptyTrashReach]).joined(separator: " "))
            copy.trashFolder = folder
            return copy
        }
        let undo = endsUndo ? [undoEnds] : []
        guard scope.emptiesTrash else { return base.saying(([base.message, inTheTrash(holdings.count)] + undo).joined(separator: " ")) }
        // Emptying may free nothing (clones of files outside the Trash) and still delete every item: then the count is the amount.
        let amount = scope.bytes > 0 ? unbroken(CleanFigure.amount(scope.bytes, mark: scope.mark)) : items(holdings.count)
        let dated = cleanStartedAt.map(holdings.split(at:))
        let ends = undo + [CleanCopy.emptyTrashReach]
        // Core measures an entry's blocks one by one, and what emptying frees with clones and hard links counted once. When the two differ
        // no part's own share is known: each is a ceiling, and never more than the whole.
        let shares = holdings.bytes > scope.bytes
        let unread = scope.mark == .atLeast || scope.mark == .both
        guard let split = dated, !split.older.isEmpty else {
            let message = (["\(items(holdings.count))\(scope.bytes > 0 ? " · \(amount)" : ""). \(deletes)"] + ends).joined(separator: " ")
            var copy = ConfirmationCopy(title: base.title, message: message, confirmLabel: base.confirmLabel, isDestructive: base.isDestructive,
                                        cancelLabel: base.cancelLabel, detail: base.detail)
            copy.sections = [ConfirmationCopy.Section(title: allTitle, amount: amount, count: holdings.count, bytes: scope.bytes,
                                                      items: boxed(holdings.named, now: now), limit: listed, sharesBlocks: shares, isFloor: unread,
                                                      caution: (dated?.unsure ?? 0) > 0 ? mayBeOlder : nil)]
            copy.trashFolder = holdings.folder
            return copy
        }
        let taken = split.older.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let olderBytes = min(taken, scope.bytes)
        let newerBytes = shares ? min(holdings.bytes - taken, scope.bytes) : scope.bytes - olderBytes
        let olderCount = UInt64(split.older.count), newerCount = holdings.count - olderCount
        let older = olderBytes > 0 ? about(olderBytes, shares: shares, floor: split.unsure > 0 || unread) : (split.unsure > 0 ? "at least " : "") + items(olderCount)
        var copy = ConfirmationCopy(title: "\(newerCount > 0 ? "Also delete" : "Delete") \(older) from before this clean?",
                                    message: ([deletes] + ends).joined(separator: " "), confirmLabel: "Delete All \(amount)",
                                    isDestructive: base.isDestructive, cancelLabel: base.cancelLabel, detail: base.detail)
        copy.sections = [ConfirmationCopy.Section(title: olderTitle, amount: older, warns: true, count: olderCount, bytes: olderBytes,
                                                  items: boxed(split.older, now: now), sharesBlocks: shares, isFloor: unread)]
        if newerCount > 0 {
            copy.sections.append(ConfirmationCopy.Section(
                title: split.unsure > 0 ? restTitle : newerTitle, amount: newerBytes > 0 ? about(newerBytes, shares: shares, floor: unread) : items(newerCount),
                count: newerCount, bytes: newerBytes, sharesBlocks: shares, isFloor: unread, caution: caution(split.unsure, of: newerCount)))
        }
        copy.trashFolder = holdings.folder
        return copy
    }

    /// A part's size with what is known of it: a ceiling when blocks are shared, a floor when something was not read, neither with both.
    private static func about(_ bytes: UInt64, shares: Bool, floor: Bool) -> String {
        (shares ? (floor ? "about " : "up to ") : floor ? "at least " : "") + unbroken(CleanFigure.sizeText(bytes))
    }

    private static func caution(_ unsure: UInt64, of count: UInt64) -> String? {
        unsure == 0 ? nil : unsure == count ? "May have been there before too" : "\(unsure) of them may have been there before too"
    }

    private static func boxed(_ entries: [TrashHoldings.Entry], now: Date) -> [ConfirmationCopy.Section.Item] {
        entries.map { ConfirmationCopy.Section.Item(path: $0.path, bytes: $0.bytes, caption: since($0.added, now: now)) }
    }

    /// `In the Trash since 2:16 PM`, `since yesterday`, `since Dec 3, 2026`; nil when the disk does not record it.
    static func since(_ added: Int64?, now: Date, calendar: Calendar = .current) -> String? {
        guard let added else { return nil }
        let date = Date(timeIntervalSince1970: TimeInterval(added))
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
        let when = if calendar.isDate(date, inSameDayAs: now) {
            date.formatted(date: .omitted, time: .shortened)
        } else if let yesterday, calendar.isDate(date, inSameDayAs: yesterday) {
            "yesterday"
        } else {
            date.formatted(date: .abbreviated, time: .omitted)
        }
        return "In the Trash since \(when)"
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
        copy.warning = warning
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

/// The line that takes the move's place on that sheet: `7.4 GB freed` beside `53.8 GB free now, was 46.4 GB`.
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
        let lines = [space?.aside, held].compactMap { $0 }
        return TrashFreed(title: title, detail: lines.isEmpty ? nil : lines.joined(separator: "\n"))
    }
}
