import Foundation

/// What one Clean control runs and says (CS2, CR6): its name, the items it would run and the figure on it. The row's and the round
/// button's figures come from one query, `CleanHeadroomBasis`, so the number on the control is the number in its confirmation.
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
    /// Smart Clean's board (R9, D14): the dialog's short list, one row per ticked card with its
    /// consequence and figure, in place of the preview's sentences (`SmartCleanBoardConfirmation`).
    var list: SmartCleanBoardConfirmation.List?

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
}

/// The confirmation of a row's or the round button's Clean (CS4): the existing copy for the preview, with the scope named.
/// Cancel takes Return and Escape and the action is red only when it cannot be undone: both come from `ConfirmDialog` and
/// from `CleanCopy.confirmation`, which this adds to and does not replace.
enum CleanCardsConfirmation {
    static func copy(_ base: ConfirmationCopy, scope: CleanControlScope) -> ConfirmationCopy {
        if let list = scope.list { return board(base, scope: scope, list: list) }
        let title: String
        if scope.emptiesTrash {
            title = "Empty the Trash?"
        } else if base.title.hasPrefix("Prune") {
            title = "Prune \(scope.name)?"
        } else {
            title = base.isDestructive ? "Clean \(scope.name)?" : "Move \(scope.name) to the Trash?"
        }
        // The amount sits in the message, so it never wraps between its number and its unit.
        let amount = CleanFigure.amount(scope.bytes, mark: scope.mark).replacingOccurrences(of: " ", with: "\u{00A0}")
        let named = scope.folder.map { FolderScopeCopy.confirmScope(items: scope.items, folder: $0) }
            ?? "\(CleanCopy.items(scope.items)) · \(amount) from \(scope.name)."
        let message = [named, base.message, scope.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return ConfirmationCopy(title: title, message: message,
                                confirmLabel: scope.emptiesTrash ? "Empty Trash" : base.confirmLabel, isDestructive: base.isDestructive,
                                cancelLabel: base.cancelLabel, detail: base.detail)
    }

    /// The board's list form (R9, D14): the title is Clean's own figure, exactly the board button's (HC27), the rows stand in for the
    /// message, and the action is `Clean`.
    static func board(_ base: ConfirmationCopy, scope: CleanControlScope, list: SmartCleanBoardConfirmation.List) -> ConfirmationCopy {
        // The preview's facts no row says stay in the note: the one password prompt, runtimes macOS removes later, that an imported model does not download again.
        var list = list
        let kept = SmartCleanSelectedToClean.lines(of: base.message).filter { line in
            line == CleanCopy.passwordPrompt || line.hasPrefix("macOS removes") || line == CleanModelNames.importedStays
        }
        if !kept.isEmpty { list.note = ([list.note].compactMap { $0 } + kept).joined(separator: " ") }
        var copy = ConfirmationCopy(title: "Clean \(CleanFigure.amount(scope.bytes, mark: scope.mark))?", message: list.text,
                                    confirmLabel: "Clean", isDestructive: base.isDestructive, cancelLabel: base.cancelLabel)
        copy.list = list
        return copy
    }
}
