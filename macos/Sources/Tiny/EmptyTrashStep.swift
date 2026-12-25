import Foundation
import TinyEngine

// The step after a clean that moved something to the Trash (spec 2026-12-24-empty-trash-step): the Result sheet says the space is still
// taken and offers Empty Trash, the confirmation names what goes for good, and the emptied Trash has a result of its own. Logic only.
//
// Public API
//   EmptyTrashSwitch.isOn                                         whether this build and the Develop menu show the step
//   TrashHoldings.make(categories:ids:)                           what the scanned Trash row holds; nil when the scan read no contents
//   EmptyTrashConfirmation.copy(_:scope:categories:cleanStartedAt:)   the confirmation's words and its list of names

/// On in development and canary builds only until the maintainer turns it on for release; there the Develop menu turns it off and on
/// again at once (`DevFlags`). Checks and scenes set `override`.
enum EmptyTrashSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.emptyTrashStep) }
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

    /// What the named entries that arrived before `start` hold. An entry with no date is not counted, so with one, or with unnamed
    /// items, this is a floor.
    func bytes(before start: Date) -> (bytes: UInt64, isFloor: Bool) {
        let second = Int64(start.timeIntervalSince1970.rounded(.down))
        let older = named.filter { $0.added.map { $0 < second } == true }
        return (older.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }, unnamed > 0 || named.contains { $0.added == nil })
    }
}

enum EmptyTrashConfirmation {
    /// How many names the dialog lists before `and N more`.
    static let listed = 5

    /// `base` is the confirmation as `CleanCardsConfirmation` words it. The Trash alone: how many items go for good, what was there before
    /// the clean that began at `cleanStartedAt`, how far Finder reaches, and the largest names. The Trash among other groups: one sentence
    /// more. Anything else, or a Trash whose contents the scan could not read, stays as it is.
    static func copy(_ base: ConfirmationCopy, scope: CleanControlScope, categories: [FfiCleanCategory], cleanStartedAt: Date? = nil) -> ConfirmationCopy {
        guard let holdings = TrashHoldings.make(categories: categories, ids: scope.candidateIDs) else { return base }
        var copy = base
        guard scope.emptiesTrash else {
            copy = ConfirmationCopy(title: base.title, message: "\(base.message) \(inTheTrash(holdings.count))", confirmLabel: base.confirmLabel,
                                    isDestructive: base.isDestructive, cancelLabel: base.cancelLabel, detail: base.detail)
            copy.paths = base.paths
            copy.pathsMore = base.pathsMore
            copy.note = base.note
            return copy
        }
        let amount = unbroken(CleanFigure.amount(scope.bytes, mark: scope.mark))
        var lines = ["\(items(holdings.count)) · \(amount). Everything in the Trash is deleted for good and can’t be put back."]
        if let cleanStartedAt {
            let older = holdings.bytes(before: cleanStartedAt)
            if older.bytes > 0 {
                lines.append("\(older.isFloor ? "At least " : "")\(unbroken(CleanCopy.bytes(older.bytes))) of it was there before this clean.")
            }
        }
        lines.append(CleanCopy.emptyTrashReach)
        copy = ConfirmationCopy(title: base.title, message: lines.joined(separator: " "), confirmLabel: base.confirmLabel,
                                isDestructive: base.isDestructive, cancelLabel: base.cancelLabel, detail: base.detail)
        copy.paths = holdings.named.prefix(listed).map(\.path)
        copy.showsNames = true
        let more = holdings.count - UInt64(copy.paths.count)
        copy.pathsMore = more > 0 ? (copy.paths.isEmpty ? items(more) : "and \(more) more") : nil
        return copy
    }

    static func inTheTrash(_ count: UInt64) -> String { "This also deletes the \(items(count)) in the Trash." }

    private static func items(_ count: UInt64) -> String { "\(count) \(count == 1 ? "item" : "items")" }

    /// An amount with no break inside it, so a dialog never wraps a number away from its unit.
    private static func unbroken(_ amount: String) -> String { amount.replacingOccurrences(of: " ", with: "\u{00A0}") }
}
