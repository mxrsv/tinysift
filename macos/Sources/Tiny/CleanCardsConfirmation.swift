import Foundation

/// What one Clean control runs and says (CS2, CR6): its name, the items it would run and the figure on it. The row's and the round
/// button's figures come from one query, `CleanHeadroomBasis`, so the number on the control is the number in its confirmation, unless
/// core's preview takes something else (`taking(items:split:)`).
struct CleanControlScope: Equatable {
    /// "Project build files" for a row, "Developer" for the round button.
    let name: String
    /// Every item it runs, before overlapping paths merge.
    let candidateIDs: Set<String>
    /// The categories that contribute at least one item.
    let categoryIDs: Set<String>
    let totals: CleanScopeTotals
    /// One more sentence for the confirmation: the projects whose build output it takes (SL8, HC29).
    var note: String?
    /// The figure on the control when it is not this scope's own total: Smart Clean's round button names the selected cards added up
    /// (HC32), and its confirmation must say the same number (HC27).
    var shown: Shown?
    /// Smart Clean on one folder: the folder's `~/` path, which the confirmation names in place of the scope's name and figure
    /// (FS9).
    var folder: String?
    /// The confirmation leads with the figure (`Clean 6.7 GB?`) instead of the scope's name: the whole Mac's Smart Clean.
    var leadsWithFigure = false

    struct Shown: Equatable {
        let bytes: UInt64
        let mark: CleanSizeMark
    }

    var items: Int { totals.count }
    var bytes: UInt64 { shown?.bytes ?? CleanCardsAdapter.amount(totals).0 }
    var mark: CleanSizeMark { shown?.mark ?? CleanCardsAdapter.amount(totals).1 }

    init(name: String, candidateIDs: Set<String>, categoryIDs: Set<String>, totals: CleanScopeTotals) {
        self.name = name
        self.candidateIDs = candidateIDs
        self.categoryIDs = categoryIDs
        self.totals = totals
    }

    init(name: String, removal: CleanRemoval) {
        self.init(name: name, candidateIDs: removal.candidateIDs, categoryIDs: removal.categoryIDs, totals: removal.totals)
    }

    var isEmpty: Bool { candidateIDs.isEmpty }
    var emptiesTrash: Bool { categoryIDs == ["trash"] }

    /// This scope as core's preview takes it, for the confirmation's headline: `items` and `split` are the preview's. The same count and
    /// figure leave the scope as it is, so the number on the button is the number in its dialog. They differ when core left an item out
    /// (a Kept rule saved since Swift last read the rules, a folder holding an item that stays) or counts blocks the items share with each
    /// other; the headline then says what goes, with the marks of the sentences under it. A tool's prune is counted as on the button:
    /// apart from what surely goes, except where the button added it or nothing else is left.
    func taking(items count: Int, split: HeroFigures.CleanSplit) -> CleanControlScope {
        let pruneOnButton = shown.map { $0.bytes > totals.bytes ? $0.bytes - totals.bytes : 0 } ?? 0
        let prune = split.total == 0 ? split.toPrune : min(pruneOnButton, split.toPrune)
        let taken = split.total.saturatingAdd(prune)
        guard count != items || CleanFigure.sizeText(taken) != CleanFigure.sizeText(bytes) else { return self }
        let limits = split.uncertainty.union(CleanSizeUncertainty(upperBound: prune > 0))
        var scope = CleanControlScope(name: name, candidateIDs: candidateIDs, categoryIDs: categoryIDs,
                                      totals: CleanScopeTotals(count: count, bytes: split.total, pruneBytes: split.toPrune,
                                                               isFloor: limits.unreadable, uncertainty: limits))
        scope.shown = Shown(bytes: taken, mark: CleanSizeMark(limits))
        scope.note = note
        scope.folder = folder
        scope.leadsWithFigure = leadsWithFigure
        return scope
    }
}

/// The confirmation of a row's or the round button's Clean (CS4): the existing copy for the preview, with the scope named and the orange
/// line kept.
/// Cancel takes Return and Escape and the action is red only when it cannot be undone: both come from `ConfirmDialog` and
/// from `CleanCopy.confirmation`, which this adds to and does not replace.
enum CleanCardsConfirmation {
    static func copy(_ base: ConfirmationCopy, scope: CleanControlScope) -> ConfirmationCopy {
        // The amount never wraps between its number and its unit.
        let amount = CleanFigure.amount(scope.bytes, mark: scope.mark).replacingOccurrences(of: " ", with: "\u{00A0}")
        if scope.leadsWithFigure, scope.bytes > 0, !scope.emptiesTrash, !base.title.hasPrefix("Prune") {
            var copy = ConfirmationCopy(title: base.isDestructive ? "Clean \(amount)?" : "Move \(amount) to the Trash?",
                                        message: [base.message, scope.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "),
                                        confirmLabel: base.isDestructive ? "Clean \(amount)" : base.confirmLabel, isDestructive: base.isDestructive)
            copy.cancelLabel = base.cancelLabel
            copy.detail = base.detail
            copy.warning = base.warning
            return copy
        }
        let title: String
        if scope.emptiesTrash {
            title = "Empty the Trash?"
        } else if base.title.hasPrefix("Prune") {
            title = "Prune \(scope.name)?"
        } else {
            title = base.isDestructive ? "Clean \(scope.name)?" : "Move \(scope.name) to the Trash?"
        }
        let named = scope.folder.map { FolderScopeCopy.confirmScope(items: scope.items, folder: $0) }
            ?? "\(CleanCopy.items(scope.items)) · \(amount) from \(scope.name)."
        let message = [named, base.message, scope.note].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: " ")
        return ConfirmationCopy(title: title, message: message,
                                confirmLabel: scope.emptiesTrash ? "Empty Trash" : base.confirmLabel, isDestructive: base.isDestructive,
                                cancelLabel: base.cancelLabel, detail: base.detail, warning: base.warning)
    }
}
