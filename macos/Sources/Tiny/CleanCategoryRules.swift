import Foundation
import TinyEngine

/// What a category is to the app, decided from Rust's description alone: whether it can be acted on or ticked, how it is grouped, what a
/// scan ticks for you. Nothing here reads the state of a scan.
extension CleanState {
    /// What the app acts on: moves to the Trash (or deletes or prunes in the delete mode), empties the Trash, requests a
    /// runtime's removal, or deletes as administrator. Report-only categories are shown, never acted on.
    nonisolated static func isActionable(_ category: FfiCleanCategory) -> Bool {
        switch category.desktopAction {
        case .moveToTrash, .emptyTrash, .requestRemoval, .removeWithTool, .deleteAsAdministrator: return true
        case .reportOnly: return false
        }
    }

    /// Only the Trash row may be Destructive: it is emptied after an explicit tick and never preselected.
    nonisolated static func isSelectable(_ category: FfiCleanCategory) -> Bool {
        isActionable(category) && category.status == .found && !category.candidates.isEmpty
            && (category.risk != .destructive || category.desktopAction == .emptyTrash)
    }

    /// The category's risk pill asks for review. Build output is a Review category of Safe idle projects, so it asks only
    /// when some project is active or its activity is unknown.
    nonisolated static func asksForReview(_ category: FfiCleanCategory) -> Bool {
        category.section == .buildOutput ? category.candidates.contains { $0.risk != .safe } : category.risk != .safe
    }

    /// Removed for good in either delete mode: no Trash route exists for them.
    nonisolated static func isPermanentByNature(_ category: FfiCleanCategory) -> Bool {
        switch category.desktopAction {
        case .emptyTrash, .requestRemoval, .removeWithTool, .deleteAsAdministrator: return true
        case .moveToTrash, .reportOnly: return false
        }
    }

    /// Before a preview: whether cleaning the category removes its items for good in `mode`. Rust decides per item; it
    /// keeps a rebuilt folder on the Trash route when it carries one of your files along.
    nonisolated static func isPermanent(_ category: FfiCleanCategory, mode: FfiDeleteMode) -> Bool {
        if isPermanentByNature(category) { return true }
        guard mode == .permanent, category.desktopAction == .moveToTrash else { return false }
        // A model goes to the Trash in either mode, as core's `trash_in_every_mode` says (AM5), and so does a macOS installer.
        return [.rebuilt, .buildOutput].contains(group(of: category)) && !CleanModelNames.categories.contains(category.id)
            && !CleanCatalog.trashInEveryMode.contains(category.id)
    }

    /// Before a preview, for one item: as its category says, except a cache no app claims (`owningAppUnknown`), which core sends to
    /// the Trash in every mode (tinysift-core `trash_plan::removal_for`, mxrsv/tinysift#32): nothing says an app makes it again, so
    /// only the Trash can give it back. A route with no Trash at all (a tool, a request, Empty Trash) stays permanent.
    nonisolated static func isPermanent(_ candidate: FfiCleanCandidate, in category: FfiCleanCategory, mode: FfiDeleteMode) -> Bool {
        isPermanentByNature(category) || (isPermanent(category, mode: mode) && !isUnclaimed(candidate) && !isTrashOnly(candidate, in: category))
    }

    /// A single item core sends to the Trash in every mode although its category is deleted for good (`item_trash_only`,
    /// mxrsv/tinysift#35): an installer's backup of a replaced agent release, `<version>.backup.<stamp>`.
    nonisolated static func isTrashOnly(_ candidate: FfiCleanCandidate, in category: FfiCleanCategory) -> Bool {
        guard category.id == "agent-releases" else { return false }
        let name = (candidate.path as NSString).lastPathComponent
        return name.first?.isASCII == true && name.first?.isNumber == true && name.contains(".backup.")
    }

    /// No installed app claims the item (`FfiEvidence.owningAppUnknown`): core moves it to the Trash in either delete mode.
    nonisolated static func isUnclaimed(_ candidate: FfiCleanCandidate) -> Bool {
        candidate.evidence.contains(.owningAppUnknown)
    }

    /// What a click on a whole row or card takes of `candidates`, all it could. A cache no app claims may be the only copy of something (a
    /// script's work folder in ~/Library/Caches), so it waits for a tick on its own row, unless nothing else there has a size: then
    /// the click is about it, and without it the card would read "Nothing to clean" and open nothing. Select all leaves such a card out
    /// (`SmartCleanCard.isUnclaimed`).
    nonisolated static func leavingUnclaimed(_ candidates: [FfiCleanCandidate]) -> [FfiCleanCandidate] {
        let claimed = candidates.filter { !isUnclaimed($0) }
        return claimed.contains { $0.sizeBytes > 0 } ? claimed : candidates
    }

    /// A virtualenv Smart Clean offers with the other build output: no build and no app writes one again, only an install by hand, so no
    /// confirmation holding one says so.
    nonisolated static func isVirtualenv(_ candidate: FfiCleanCandidate) -> Bool {
        candidate.evidence.contains(.venvMarker)
    }

    /// A virtualenv the person makes again from its package list; one with none, or with edits inside, is hard to get back instead.
    nonisolated static func isMadeByHand(_ candidate: FfiCleanCandidate) -> Bool { isVirtualenv(candidate) && !comesBackChanged(candidate) }

    /// Called idle on a manifest's age alone, outside git (`notGitRepo`): its activity is unknown, so a scan never ticks
    /// it, as it never ticks unknown-activity build output (Fable review 2026-11-10, SC24).
    nonisolated static func isIdleUnproven(_ candidate: FfiCleanCandidate) -> Bool {
        candidate.evidence.contains(.notGitRepo)
    }

    /// Core's reasons never to tick build output for the user, however idle its project: slow or impossible to restore as it was,
    /// changed by hand, or a background job or a linked command may need it.
    nonisolated static func careMarks(_ candidate: FfiCleanCandidate) -> [FfiEvidence] {
        candidate.evidence.filter { [.hardToRestore, .editedInside, .jobMayNeedIt].contains($0) }
    }

    nonisolated static func staysUnticked(_ candidate: FfiCleanCandidate) -> Bool { !careMarks(candidate).isEmpty }

    /// No tool makes it again as it was (hand edits, versions nothing recorded), so no confirmation holding one says so.
    nonisolated static func comesBackChanged(_ candidate: FfiCleanCandidate) -> Bool {
        careMarks(candidate).contains { $0 != .jobMayNeedIt }
    }

    /// Nobody works on it, as far as core can tell, yet a scan leaves it to the person: its project is outside git (`isIdleUnproven`), or is
    /// idle and only what makes the folder hard to get back keeps it from Safe (`idleProject`).
    nonisolated static func isIdleUnticked(_ candidate: FfiCleanCandidate) -> Bool {
        isIdleUnproven(candidate) || candidate.evidence.contains(.idleProject)
    }

    /// Ticked only by itself or on a line that names it, never with its whole group: a closed row does not say it holds one.
    nonisolated static func asksForItsOwnTick(_ candidate: FfiCleanCandidate) -> Bool {
        isIdleUnproven(candidate) || comesBackChanged(candidate)
    }

    /// Apps and tools make the item again by themselves: rebuilt data or build output, never a model, an item no app claims, one that would
    /// not come back as it was, one someone must install again, nothing a scan leaves to a tick by category (`startsSelected`, `ticksSafeItemsOnly`), and nothing
    /// without a Trash route while Settings moves rebuilt items there (`mode`), as `preselected`.
    static func isMadeAgain(_ candidate: FfiCleanCandidate, in category: FfiCleanCategory, mode: FfiDeleteMode) -> Bool {
        (group(of: category) == .buildOutput || group(of: category) == .rebuilt && CleanCatalog.startsSelected.contains(category.id))
            && !(mode == .trash && isPermanentByNature(category)) && !CleanModelNames.categories.contains(category.id)
            && !isUnclaimed(candidate) && !isVirtualenv(candidate) && !isIdleUnproven(candidate) && !staysUnticked(candidate)
            && !CleanCatalog.notMadeAgain.contains(category.id)
            && (candidate.risk == .safe || !CleanCatalog.ticksSafeItemsOnly.contains(category.id))
    }

    /// Looks private (recovery codes, keys, ...): never selected by a category-level action.
    static func isSensitive(_ candidate: FfiCleanCandidate) -> Bool {
        candidate.evidence.contains { if case .sensitive = $0 { return true } else { return false } }
    }

    /// A running process held the item when the scan ended (`FfiCleanCandidate.inUseBy`): a Clean would skip it, so no scan and no
    /// category-level action ticks it, and no figure counts it. A tick by hand stands, and the run asks again.
    nonisolated static func isHeldByProcess(_ candidate: FfiCleanCandidate) -> Bool { candidate.inUseBy != nil }

    /// What a scan ticks for you. Rebuilt automatically: every item, Safe or Review, because apps and tools make them
    /// again (OC23), except a virtualenv outside git (`isIdleUnproven`) and a Review item of `CleanCatalog.ticksSafeItemsOnly`. Project Output's
    /// categories (`SmartCleanBuildOutput`): only core's Safe items, what nobody works on. Your files and the Trash row: nothing. Private-looking items, build output core
    /// leaves to the person (`staysUnticked`), caches no app claims (`isUnclaimed`), items a rule holds and items a running
    /// process holds (`isHeldByProcess`) are never ticked.
    /// Deletion as administrator is never preselected, so a default Clean asks for no password; `includingAdministrator`
    /// adds it for what a click on its category ticks, and `includingYourFiles` adds the Safe items of Your files and caches
    /// no app claims for the same click (`clickAdds` puts those last). With the Settings switch on (`.trash`), what else has no Trash route (runtimes) is not preselected
    /// either, so the default selection only moves to the Trash.
    /// Core leaves out a path that would carry an unselected item (one inside it, or a Review or private-looking one at the
    /// same path), so such a path is not preselected. One pass is enough: an item dropped here holds an unticked item, and
    /// every path above it already holds that one.
    static func preselected(_ discovery: FfiDiscovery, held: Set<String> = [], mode: FfiDeleteMode = .permanent,
                            includingAdministrator: Bool = false, includingYourFiles: Bool = false) -> Set<String> {
        // A category no card offers (Docker, SC1) never starts ticked, even when an all-categories scan returns it.
        let eligible = discovery.categories.flatMap {
            startingItems(of: $0, held: held, mode: mode, includingAdministrator: includingAdministrator, includingYourFiles: includingYourFiles)
        }
        let ticked = Set(eligible.map(\.id))
        let consent = CleanConsentIndex(discovery.categories.flatMap(\.candidates))
        return Set(eligible.filter { !consent.blocks($0.path, unless: ticked) }.map(\.id))
    }

    /// `preselected`'s rule for one category, before the paths of its items meet those of others.
    static func startingItems(of category: FfiCleanCategory, held: Set<String>, mode: FfiDeleteMode, includingAdministrator: Bool = false,
                              includingYourFiles: Bool = false) -> [FfiCleanCandidate] {
        guard isSelectable(category), category.desktopAction != .emptyTrash, !CleanCatalog.neverOffered.contains(category.id),
              includingAdministrator || category.desktopAction != .deleteAsAdministrator,
              !(mode == .trash && isPermanentByNature(category)) else { return [] }
        let safeOnly = SmartCleanBuildOutput.covers(category.id)
        return category.candidates.filter { candidate in
            guard !isSensitive(candidate), !held.contains(candidate.id), !isIdleUnproven(candidate), !isHeldByProcess(candidate),
                  !staysUnticked(candidate), includingYourFiles || !isUnclaimed(candidate) else { return false }
            if safeOnly, candidate.risk != .safe { return false }
            switch group(of: category) {
            // A model downloads again only when asked, or never when imported: a scan never ticks one (AM4).
            case .rebuilt: return !CleanModelNames.categories.contains(category.id)
                && (candidate.risk == .safe || !CleanCatalog.ticksSafeItemsOnly.contains(category.id))
            case .buildOutput: return true
            case .yourFiles: return includingYourFiles && candidate.risk == .safe
            case .reportOnly: return false
            }
        }
    }

    // MARK: Groups

    /// How the Clean screen sections its tiles, by what the user can expect after cleanup. Display order.
    enum Group: CaseIterable { case rebuilt, buildOutput, yourFiles, reportOnly }

    struct GroupSection: Identifiable {
        let group: Group
        let categories: [FfiCleanCategory]
        var id: Group { group }
    }

    struct Layout {
        /// Non-empty groups in display order.
        var sections: [GroupSection]
        /// Scanned, movable categories with nothing to offer: one line, no tiles.
        var checkedEmpty: [FfiCleanCategory]
    }

    /// Rust's section decides; an unregistered category (no section) is never described as rebuilt, so it lands under
    /// "Your files".
    nonisolated static func group(of category: FfiCleanCategory) -> Group {
        guard isActionable(category) else { return .reportOnly }
        switch category.section {
        case .rebuilt?: return .rebuilt
        case .buildOutput?: return .buildOutput
        case .yourFiles?, nil: return .yourFiles
        }
    }

    /// Categories with another status (app running, unavailable, failed), unreadable
    /// entries or refused paths keep their tile: they tell the user what was skipped and why.
    static func layout(_ categories: [FfiCleanCategory]) -> Layout {
        let empty = { (category: FfiCleanCategory) in
            isActionable(category) && category.status == .found && category.candidates.isEmpty
                && category.unreadable.isEmpty && category.refused.isEmpty
        }
        let shown = categories.filter { !empty($0) }
        let sections = Group.allCases.map { group in GroupSection(group: group, categories: shown.filter { self.group(of: $0) == group }) }
        return Layout(sections: sections.filter { !$0.categories.isEmpty }, checkedEmpty: categories.filter(empty))
    }

    /// Whether moving `ancestor` moves `path`: the same path or one inside it, per component as Rust's
    /// `Path::starts_with` (so "/a/b/" and "/a//b" are "/a/b").
    nonisolated static func contains(_ ancestor: String, _ path: String) -> Bool {
        CleanReviewPresentation.contains(ancestor, path)
    }

    /// Duplicates and paths inside another item removed, so each path counts once (as Rust's preview does).
    static func withoutOverlaps(_ candidates: [FfiCleanCandidate]) -> [FfiCleanCandidate] {
        // Component order, as Rust's `partition_overlaps`, puts every descendant
        // right after its ancestor; plain string order would put "com.x.y" first.
        let sorted = candidates
            .map { (candidate: $0, components: $0.path.split(separator: "/")) }
            .sorted { $0.components.lexicographicallyPrecedes($1.components) }
        // The components are already split for the sort: `contains` on the paths would split them again per item.
        var kept: [(candidate: FfiCleanCandidate, components: [Substring])] = []
        for entry in sorted {
            if let last = kept.last, entry.components.starts(with: last.components) { continue }
            kept.append(entry)
        }
        return kept.map(\.candidate)
    }

    /// The scan finished and found nothing to move, nothing report-only and no provider that failed or was skipped. A
    /// category with an unreadable or refused path keeps its tile, since it tells what was skipped.
    nonisolated static func foundNothing(_ categories: [FfiCleanCategory]) -> Bool {
        categories.allSatisfy { $0.status == .found && $0.candidates.isEmpty && $0.unreadable.isEmpty && $0.refused.isEmpty }
    }
}
