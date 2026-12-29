import Foundation
import TinyEngine

// The words of Smart Clean's Review panel (RP4, RP10). Logic only. Every line of the box is a
// fact the code checks: how the card's items come back (`FfiComesBack`), where they go (the delete mode and each category's route),
// what the run re-checks (SF2), what is never offered or taken. "Put Back" is never promised: Clean moves files with
// `NSFileManager`, not Finder (`restoreFromTrash`).
//
// Public API
//   CleanReviewFact                      one line of the box: an SF Symbol, the sentence, and whether it cannot be undone
//   CleanCopy.reviewFacts(cardID:...)    the box's lines for one card, the for-good warning first when Clean deletes its items for good
//   CleanCopy.afterCleaning(_:categories:)   the board's one line on what follows from cleaning a group that needs a decision
//   CleanCopy.trashAdded(_:now:)         "Added 12 days ago", "Added today"; nil without a date

struct CleanReviewFact: Hashable, Sendable {
    let symbol: String
    let text: String
    /// Bold, with the system Orange warning icon: removing it can't be undone (RP4).
    var cannotBeUndone = false

    static func warning(_ text: String) -> CleanReviewFact {
        CleanReviewFact(symbol: "exclamationmark.triangle", text: text, cannotBeUndone: true)
    }
}

extension CleanCopy {
    /// Your files: the Trash route, in `restoreFromTrash`'s words (no Put Back).
    static let reviewMovesToTrash = "Moves to the Trash. It stays there until the Trash is emptied."
    /// SF2: the run re-checks each item and skips one whose size, date or identity changed since the scan.
    static let reviewChangedSkipped = "A file changed since the scan is skipped."
    static let reviewTrashForGood = "Emptying deletes for good. There is no Undo."
    static let reviewTrashFinder = "Emptied through Finder, which also empties the Trash in iCloud Drive and on your other disks."
    static let reviewProjectComesBack = "Comes back on the project’s next install or build."
    static let reviewGitTracked = "Folders with files git tracks are never offered."
    static let reviewKeptNeverTouched = "Kept paths are never touched."
    static let reviewXcodeRebuilds = "Xcode makes build files again on the next build."
    static let reviewArchivesLost = "Archives can’t be made again."
    /// UR-M2: said first when Clean deletes a card's items for good, so it is read before the lines that soften it.
    static let reviewDeletesForGood = "Clean deletes these for good. There is no Undo."
    static let reviewNotRecoverable = "Removing it can’t be undone."
    /// mxrsv/tinysift#32: said when the card deletes for good but holds a cache no app claims, which core moves to the Trash instead.
    static let reviewUnclaimedToTrash = "Caches no app claims go to the Trash."
    /// Test Browsers: a test run asks for its browser, it never downloads it.
    static let reviewTestBrowsersByHand = "Comes back only when you install it again with its npx command."
    /// Old Toolchains: nothing installs an old Node version or Rust toolchain again by itself.
    static let reviewToolchainsByHand = "Comes back only when you install it again with nvm or rustup."
    static let xcodeArchivesID = "xcode-archives"

    private static let undoSymbol = "arrow.uturn.backward"
    private static let shieldSymbol = "checkmark.shield"
    private static let rebuildSymbol = "arrow.clockwise"
    private static let lockSymbol = "lock"
    private static let clockSymbol = "clock"
    private static let finderSymbol = "macwindow"

    /// The box of `cardID`. The cards drawn on the mock keep the lines the owner approved; any other card takes its lines from the facts
    /// of its categories: how they come back, a tool's own prune, and that Kept paths are never taken. `categories` are the card's;
    /// `idleDays` is the setting Project Output's results were scanned with.
    static func reviewFacts(cardID: String, categories: [FfiCleanCategory], mode: FfiDeleteMode, idleDays: Int) -> [CleanReviewFact] {
        var lines = cardFacts(cardID: cardID, categories: categories, mode: mode, idleDays: idleDays)
        let warns = deletesForGood(categories, mode: mode) && !alreadySaysForGood(lines)
        if unclaimedToTrash(categories, mode: mode) {
            lines.insert(CleanReviewFact(symbol: undoSymbol, text: reviewUnclaimedToTrash), at: 0)
            // AC-R4: a box has two or three lines, so the Trash line takes the place of the last one.
            if lines.count + (warns ? 1 : 0) > 3 { lines.removeLast() }
        }
        return warns ? [.warning(reviewDeletesForGood)] + lines : lines
    }

    /// Some item of the card would be deleted for good by its category in `mode`, but no app claims it, so it goes to the Trash.
    private static func unclaimedToTrash(_ categories: [FfiCleanCategory], mode: FfiDeleteMode) -> Bool {
        categories.contains { category in
            CleanState.isPermanent(category, mode: mode) && category.candidates.contains { !CleanState.isPermanent($0, in: category, mode: mode) }
        }
    }

    /// UR-M2: some item of the card goes by a route with no Trash in `mode` (the Trash row, a tool's own prune, rebuilt and build output
    /// under `Use Trash for rebuilt items` off). A card whose items all go to the Trash never says so. Mixed: the warning, so a card
    /// is never softer than its hardest route.
    private static func deletesForGood(_ categories: [FfiCleanCategory], mode: FfiDeleteMode) -> Bool {
        categories.contains { category in category.candidates.contains { CleanState.isPermanent($0, in: category, mode: mode) } }
    }

    /// The card already carries a warning of that kind (the Trash's `Emptying deletes for good`, a category that is not recoverable).
    private static func alreadySaysForGood(_ lines: [CleanReviewFact]) -> Bool {
        lines.contains { $0.text == reviewTrashForGood || $0.text == reviewNotRecoverable }
    }

    private static func cardFacts(cardID: String, categories: [FfiCleanCategory], mode: FfiDeleteMode, idleDays: Int) -> [CleanReviewFact] {
        switch cardID {
        case "downloads-old", "screenshots-old", "mail-attachments":
            return [CleanReviewFact(symbol: undoSymbol, text: reviewMovesToTrash), CleanReviewFact(symbol: shieldSymbol, text: reviewChangedSkipped)]
        case "trash":
            return [.warning(reviewTrashForGood), CleanReviewFact(symbol: finderSymbol, text: reviewTrashFinder)]
        case "recent":
            return [CleanReviewFact(symbol: rebuildSymbol, text: reviewProjectComesBack), CleanReviewFact(symbol: shieldSymbol, text: reviewGitTracked),
                    CleanReviewFact(symbol: lockSymbol, text: reviewKeptNeverTouched)]
        case "out":
            let days = "\(idleDays) \(idleDays == 1 ? "day" : "days")"
            return [CleanReviewFact(symbol: rebuildSymbol, text: reviewProjectComesBack),
                    CleanReviewFact(symbol: clockSymbol, text: "A scan ticks worktrees merged or idle for a day, and other projects idle for more than \(days).")]
        case "xc":
            // The warning is about archives: it stands only when this scan found some. Without them the card says what every card can.
            let archives = categories.contains { $0.id == xcodeArchivesID && !$0.candidates.isEmpty }
            return [CleanReviewFact(symbol: rebuildSymbol, text: reviewXcodeRebuilds),
                    archives ? .warning(reviewArchivesLost) : CleanReviewFact(symbol: lockSymbol, text: reviewKeptNeverTouched)]
        case "tools":
            return [CleanReviewFact(symbol: rebuildSymbol, text: reviewToolchainsByHand), CleanReviewFact(symbol: lockSymbol, text: reviewKeptNeverTouched)]
        case "test-browsers":
            return [CleanReviewFact(symbol: rebuildSymbol, text: reviewTestBrowsersByHand), CleanReviewFact(symbol: lockSymbol, text: reviewKeptNeverTouched)]
        case "models":
            return [CleanReviewFact(symbol: undoSymbol, text: CleanModelNames.reviewTrash),
                    CleanReviewFact(symbol: rebuildSymbol, text: CleanModelNames.reviewComesBack),
                    CleanReviewFact(symbol: lockSymbol, text: reviewKeptNeverTouched)]
        default:
            return generalFacts(categories, mode: mode)
        }
    }

    /// A card not drawn on the mock: how its items come back (when its categories agree), then a tool's prune, then Kept paths.
    private static func generalFacts(_ categories: [FfiCleanCategory], mode: FfiDeleteMode) -> [CleanReviewFact] {
        var lines: [CleanReviewFact] = []
        let kinds = Set(categories.compactMap(\.comesBack).map(comesBackKind))
        if kinds.count == 1, let kind = kinds.first { lines.append(kind) }
        if categories.contains(where: { CleanState.prunes($0, mode: mode) }) { lines.append(CleanReviewFact(symbol: shieldSymbol, text: pruneNote)) }
        lines.append(CleanReviewFact(symbol: lockSymbol, text: reviewKeptNeverTouched))
        return lines
    }

    private static func comesBackKind(_ fact: FfiComesBack) -> CleanReviewFact {
        switch fact {
        case .appRecreates: CleanReviewFact(symbol: rebuildSymbol, text: "Apps make these again when they need them.")
        case .redownload: CleanReviewFact(symbol: rebuildSymbol, text: "Downloaded again when it is needed.")
        case .rebuild: CleanReviewFact(symbol: rebuildSymbol, text: "Made again on the next build.")
        case .trashOnly: CleanReviewFact(symbol: undoSymbol, text: reviewMovesToTrash)
        case .notRecoverable: .warning(reviewNotRecoverable)
        }
    }

    static let afterCleaningLead = "After cleaning:"
    static let afterTestBrowsers = "Tests that need them stop working until you run the tool’s install command again."
    static let afterGatekeeper = "macOS asks once more before it opens a download you approved."
    static let afterSharedCaches = "The apps that share them make them again when needed."
    static let afterUnknownCaches = "They may not come back by themselves."
    static let afterYourFiles = "They wait in the Trash until you empty it."
    static let afterXcodeRest = "Xcode makes or downloads most of it again when needed."
    static let afterRuntimes = "Simulator systems come back only when you download them again in Xcode."
    static let afterSimulators = "Data inside a deleted simulator is gone."
    /// No build writes a virtualenv again (`CleanState.isVirtualenv`).
    static let afterVirtualenvs = "Python environments come back only when you create them again."
    static let afterTrash = "They’re gone for good."

    /// The pills of a group that needs a decision: Recent Projects has the last one while Smart Clean offers build output.
    static let decidingPills: Set<String> = ["Review first", "Your files", "Large downloads", "Can’t undo", SmartCleanBuildOutputCopy.notCounted]

    /// What follows from cleaning `card`, for a group that needs a decision (`decidingPills`); nil for one that rebuilds itself, downloads
    /// again or comes back with the next build. `categories` are what the scan found of it: Xcode's line says
    /// only what follows for the kinds found, and Recent Projects names Python environments only where it holds one. Project Output's line
    /// goes by what its pill does (`noBuild`): only `Review first` has one.
    static func afterCleaning(_ card: CleanCatalog.Card, categories: [FfiCleanCategory], noBuild: NoBuildRestores? = nil) -> String? {
        if card.id == FoundMore.simulatorsID {
            let used = categories.flatMap(\.candidates).contains(where: FoundMore.isUsedSystem)
            return used ? "\(afterRuntimes) \(FoundMore.simulatorsStop)" : afterRuntimes
        }
        guard decidingPills.contains(card.pill) || card.id == CleanCatalog.projectOutputID else { return nil }
        switch card.id {
        case "trash": return afterTrash
        case "adv": return afterGatekeeper
        case "test-browsers": return afterTestBrowsers
        case "tools": return reviewToolchainsByHand
        case "group-caches": return afterSharedCaches
        case FoundMore.unknownID: return afterUnknownCaches
        case "models": return CleanModelNames.reviewComesBack
        case CleanCatalog.projectOutputID: return noBuild == .byHand ? afterVirtualenvs : nil
        case "recent":
            let found = categories.filter(CleanState.isActionable).flatMap(\.candidates)
            let virtualenvs = found.contains { $0.evidence.contains(.venvMarker) }
            // A folder no build gives back as it was says so itself, and the group's click leaves it.
            let rebuilt = found.isEmpty || found.contains { !$0.evidence.contains(.venvMarker) && !CleanState.comesBackChanged($0) }
            let lines = [rebuilt ? reviewProjectComesBack : nil, virtualenvs ? afterVirtualenvs : nil].compactMap { $0 }
            return lines.isEmpty ? nil : lines.joined(separator: " ")
        case "xc":
            // What Clean cannot take (a report-only category) has nothing to follow.
            let found = Set(categories.filter { CleanState.isActionable($0) && !$0.candidates.isEmpty }.map(\.id))
            let runtimes: Set<String> = ["simulator-runtimes", "simulator-runtime-images"]
            var lines: [String] = []
            if found.contains("xcode-derived") { lines.append(reviewXcodeRebuilds) }
            if found.isEmpty || !found.subtracting(runtimes.union([xcodeArchivesID, "xcode-derived", "simulator-devices"])).isEmpty { lines.append(afterXcodeRest) }
            if !found.isDisjoint(with: runtimes) { lines.append(afterRuntimes) }
            if found.contains("simulator-devices") { lines.append(afterSimulators) }
            if found.contains(xcodeArchivesID) { lines.append(reviewArchivesLost) }
            return lines.joined(separator: " ")
        default: return card.pill == "Your files" ? afterYourFiles : nil
        }
    }

    /// RP10: when APFS recorded the item's arrival in the Trash. Age 0 reads "today", never "0 days".
    static func trashAdded(_ addedAt: Int64?, now: Date) -> String? {
        guard let addedAt else { return nil }
        let days = max(0, Int((now.timeIntervalSince1970 - Double(addedAt)) / 86_400))
        return days == 0 ? "Added today" : "Added \(days) \(days == 1 ? "day" : "days") ago"
    }
}
