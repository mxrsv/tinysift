import Foundation
import TinyEngine

// The tick on Smart Clean's confirmation that deletes this clean's own files for good instead of moving them to the Trash
// (spec 2026-12-26-delete-for-good). Logic only; core decides which items may (`FfiPreviewItem.canSkipTrash`) and judges them again.
//
// Public API
//   DeleteForGoodSwitch.isOn                       whether this build and the Develop menu offer the tick
//   FfiPreview.deletingForGood(_:)                 the preview as it reads once those items are deleted and not moved
//   DeleteForGood.tick(clean:scope:startsOn:)      the tick for the current preview; nil when no item may skip the Trash

/// On in development and canary builds only until the maintainer turns it on for release; there the Develop menu turns it off and on
/// again at once (`DevFlags`). Checks and scenes set `override`.
enum DeleteForGoodSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.deleteForGood) }
}

extension FfiPreview {
    /// Every figure and sentence of a run comes from its preview, so a run that deletes `ids` reads this one. An item core does not let
    /// skip the Trash stays as it was.
    func deletingForGood(_ ids: Set<String>) -> FfiPreview {
        var copy = self
        var bytes: UInt64 = 0
        copy.items = items.map { item in
            guard ids.contains(item.candidateId), item.canSkipTrash else { return item }
            var item = item
            item.permanent = true
            item.canSkipTrash = false
            bytes = bytes.saturatingAdd(item.sizeBytes)
            return item
        }
        copy.bytesToFree = bytesToFree.saturatingAdd(bytes)
        copy.bytesToTrash = bytesToTrash >= bytes ? bytesToTrash - bytes : 0
        return copy
    }
}

enum DeleteForGood {
    static let settingTitle = "Delete your files for good too"
    static let settingNote = "Starts each Smart Clean with the box ticked; you can still untick it. "
        + "It covers single files in old downloads, screenshots and Mail attachments, except those whose name looks private."
    static let tickNote = "Your files skip the Trash and free space now."
    static let unclaimedStay = "The rest goes to the Trash: TinySift can’t tell which app it belongs to."

    /// The tick for the preview now held, and the dialog's words once it is ticked. A clean that also empties the Trash has none: its
    /// dialog already says everything there goes for good.
    @MainActor static func tick(clean: CleanState, scope: CleanControlScope, startsOn: Bool) -> ConfirmationCopy.Tick? {
        guard DeleteForGoodSwitch.isOn, let preview = clean.preview, !clean.previewEmptiesTrash else { return nil }
        let goes = preview.items.filter(\.canSkipTrash).sorted { $0.sizeBytes != $1.sizeBytes ? $0.sizeBytes > $1.sizeBytes : $0.path < $1.path }
        guard !goes.isEmpty else { return nil }
        let ids = goes.map(\.candidateId)
        let after = preview.deletingForGood(Set(ids))
        let split = HeroFigures.CleanSplit(after, categories: clean.categories)
        let models = CleanModelNames.confirmationLine(after.items.map { (categoryID: $0.categoryId, path: $0.path) })
        let words = CleanCardsConfirmation.copy(CleanCopy.confirmation(after, split: split, byHand: clean.previewInstalledAgain, models: models),
                                                scope: scope.taking(items: after.items.count, split: split))
        let candidates = Dictionary(clean.categories.flatMap(\.candidates).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let limits = CleanSizeUncertainty(ids.compactMap { candidates[$0] })
        let bytes = goes.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
        let amount = CleanHeroCopy.amount(bytes, uncertainty: limits).replacingOccurrences(of: " ", with: "\u{00A0}")
        let stays = after.items.filter { !$0.permanent }
        let unclaimed = !stays.isEmpty && stays.allSatisfy { candidates[$0.candidateId].map(CleanState.isUnclaimed) == true }
        // Only single files reach here (core's `can_skip_trash`). Every file by name, never only the largest: nothing brings one back.
        let rows = goes.map { item in
            let size = CleanHeroCopy.amount(item.sizeBytes, uncertainty: CleanSizeUncertainty([candidates[item.candidateId]].compactMap { $0 }))
            return ConfirmationCopy.Row(id: item.candidateId, title: (item.path as NSString).lastPathComponent,
                                        caption: FolderScopePath.display((item.path as NSString).deletingLastPathComponent), trailing: size)
        }
        return ConfirmationCopy.Tick(label: "Also delete \(amount) for good", note: tickNote, startsOn: startsOn, ids: ids, title: words.title,
                                     message: words.message, confirmLabel: words.confirmLabel, rows: rows,
                                     stays: unclaimed ? unclaimedStay : split.toTrash == 0 && !stays.isEmpty ? staysFreeingNothing(stays.count) : nil)
    }

    /// Items core sized at nothing (a clone, a file kept in iCloud): the message counts bytes, so it would pass over them.
    static func staysFreeingNothing(_ count: Int) -> String {
        "\(CleanCopy.items(count)) that would free no space \(count == 1 ? "goes" : "go") to the Trash."
    }
}
