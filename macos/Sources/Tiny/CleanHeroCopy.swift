import Foundation
import TinyEngine

/// Clean hero, button and banner wording (CL7–CL9, CL11).
enum CleanHeroCopy {
    /// "up to 1,1 GB", "1,1 GB+", "about 1,1 GB", or the bare size when it is measured (CL6, SM4).
    static func amount(_ value: UInt64, uncertainty: CleanSizeUncertainty) -> String {
        CleanCopy.amount(value, uncertainty: uncertainty)
    }

    // MARK: Hero

    /// The item count under the figure.
    static func itemCount(_ count: Int) -> String { count == 0 ? "Nothing selected" : CleanCopy.items(count) }

    /// What follows the big figure: "selected of about 48,17 GB you can clean".
    static func selectedOf(_ movable: UInt64, uncertainty: CleanSizeUncertainty) -> String {
        "selected of \(amount(movable, uncertainty: uncertainty)) you can clean"
    }

    /// What VoiceOver reads for the whole figure.
    static func spoken(_ split: HeroFigures.CleanSplit, movable: UInt64, uncertainty: CleanSizeUncertainty, count: Int) -> String {
        let total = CleanCopy.spokenAmount(movable, uncertainty: uncertainty)
        let selected = CleanCopy.spokenAmount(split.total, uncertainty: split.uncertainty)
        return "\(selected) selected of \(total) you can clean, \(CleanCopy.items(count)). \(CleanCopy.splitLine(split))"
    }

    /// The compact line that stays visible when part of the selection needs administrator rights (OC8).
    static func adminLine(_ split: HeroFigures.CleanSplit) -> String? {
        split.needingAdmin > 0 ? CleanCopy.adminShare(split.needingAdmin, uncertainty: split.adminUncertainty) : nil
    }

    static func adminSpokenLine(_ split: HeroFigures.CleanSplit) -> String? {
        split.needingAdmin > 0 ? "\(CleanCopy.spokenAmount(split.needingAdmin, uncertainty: split.adminUncertainty)) \(CleanCopy.adminSpoken)" : nil
    }

    /// A section's share for the ⓘ: "8 KB of about 15,77 GB", "none of 853,4 MB+".
    static func sectionShare(selected: UInt64, of movable: UInt64, selectedUncertainty: CleanSizeUncertainty,
                             movableUncertainty: CleanSizeUncertainty) -> String {
        guard selectedUncertainty != CleanSizeUncertainty() || movableUncertainty != CleanSizeUncertainty() else {
            return CleanCopy.sectionShare(selected: selected, of: movable)
        }
        let total = amount(movable, uncertainty: movableUncertainty)
        return selected == 0 ? "none of \(total)" : "\(amount(selected, uncertainty: selectedUncertainty)) of \(total)"
    }

    static let markKey = [
        "+  At least: some entries could not be read, so the real size can be larger.",
        "up to  Shared blocks or a tool's own estimate; cleaning frees at most this.",
        "about  Both apply: an incomplete estimate, neither an upper nor a lower bound."
    ]

    /// The ⓘ that replaces the legend: each section's share, what the selection does with its amounts, the three marks (`+`, `up to`, `about`),
    /// then the rules behind the amount.
    static func details(_ hero: HeroFigures.Clean, split: HeroFigures.CleanSplit) -> String {
        let shares = hero.sections.map { section in
            "\(CleanCopy.groupTitle(section.group)): " + sectionShare(selected: section.selectedBytes, of: section.movableBytes,
                                                                     selectedUncertainty: section.selectedUncertainty,
                                                                     movableUncertainty: section.movableUncertainty)
        }
        let doing = split.total > 0 ? [CleanCopy.splitLine(split)] : []
        return ([shares, doing, markKey, [CleanCopy.selectionRules]].filter { !$0.isEmpty }.map { $0.joined(separator: "\n") })
            .joined(separator: "\n\n")
    }

    // MARK: Button

    /// "Clean 8 KB…", "Move 312,4 MB to Trash…", "Clean up to 1,1 GB…"; "Clean…" with nothing selected (OC5, CL8).
    static func buttonLabel(count: Int, total: UInt64, uncertainty: CleanSizeUncertainty, removesForGood: Bool,
                            prune: UInt64 = 0) -> String {
        guard count > 0 else { return "Clean…" }
        if total == 0 && prune > 0 { return "Prune caches…" }
        let size = amount(total, uncertainty: uncertainty)
        return removesForGood ? "Clean \(size)…" : "Move \(size) to Trash…"
    }

    /// FG1 on the release screen: the button names what the selection surely frees ("Clean 8 KB…"); what only moves to the Trash keeps
    /// "Move 312,4 MB to Trash…"; a selection that frees nothing for good now (prunes, requests, Trash moves beside them) reads "Clean…",
    /// and the ⓘ and the confirmation name each part.
    static func buttonLabel(count: Int, split: HeroFigures.CleanSplit) -> String {
        guard count > 0, split.removesForGood else {
            return buttonLabel(count: count, total: split.total, uncertainty: split.uncertainty, removesForGood: false, prune: split.toPrune)
        }
        if split.toFree > 0 { return "Clean \(amount(split.toFree, uncertainty: split.freeUncertainty))…" }
        return split.toTrash == 0 && split.requested == 0 && split.toPrune > 0 ? "Prune caches…" : "Clean…"
    }

    /// The button's tooltip: what it does, or what to do when it cannot.
    static func buttonHelp(canReview: Bool, loading: Bool, failed: Bool) -> String {
        if !canReview { return "Select items, or scan again" }
        if loading { return "Checking the selection…" }
        if failed { return "The selection could not be checked. Change it to try again." }
        return "Asks you to confirm before anything changes"
    }

    // MARK: Banner

    static let unreadableBanner = "Some folders could not be read, so a few sizes are estimates."

    // MARK: After a run

    /// "Deleted 167,3 MB · Moved 312,4 MB to the Trash · 1 item not cleaned"; zero parts are left out, nothing at all is nil.
    static func resultLine(deletedBytes: UInt64, movedBytes: UInt64, notCleaned: Int, requestedBytes: UInt64 = 0,
                           deletedIsUpperBound: Bool = false) -> String? {
        var parts: [String] = []
        if deletedBytes > 0 { parts.append("Deleted \(CleanSizeMark(unreadable: false, upperBound: deletedIsUpperBound).write(CleanCopy.bytes(deletedBytes)))") }
        if movedBytes > 0 { parts.append("Moved \(CleanCopy.bytes(movedBytes)) to the Trash") }
        if requestedBytes > 0 { parts.append("\(CleanCopy.bytes(requestedBytes)) requested") }
        if notCleaned > 0 { parts.append("\(CleanCopy.items(notCleaned)) not cleaned") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func resultLine(_ summary: CleanRunSummary) -> String? {
        resultLine(deletedBytes: summary.deletedBytes, movedBytes: summary.movedBytes, notCleaned: summary.notCleaned,
                   requestedBytes: summary.requestedBytes, deletedIsUpperBound: summary.deletedIsUpperBound)
    }

    /// The result hero's figure after a run: freed when anything was deleted, else moved, else requested.
    /// Freed, moved and requested are never added together. Nil when the run changed nothing.
    static func resultFigure(_ summary: CleanRunSummary) -> (mark: CleanSizeMark, bytes: UInt64, suffix: String)? {
        if summary.deletedBytes > 0 { return (summary.deletedIsUpperBound ? .upTo : .exact, summary.deletedBytes, "freed") }
        if summary.movedBytes > 0 { return (.exact, summary.movedBytes, "moved to the Trash") }
        if summary.requestedBytes > 0 { return (.exact, summary.requestedBytes, "requested, macOS frees it later") }
        return nil
    }

    /// The caption over the result figure: what else the run left, or that it finished.
    static func resultCaption(_ summary: CleanRunSummary) -> String {
        summary.notCleaned > 0 ? "\(CleanCopy.items(summary.notCleaned)) not cleaned" : "Clean finished"
    }

    static let resultDetails = "Details"
}
