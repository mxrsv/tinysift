import Foundation
import TinyEngine

/// The numbers behind the hero tiles of Clean, Apps and Storage. Foundation only, so the native checks compile and
/// test them; the hero views only lay them out. Every total is saturating and never a guess.
enum HeroFigures {}

// MARK: Clean, before a move

extension HeroFigures {
    /// What this scan can clean, per section, with each path counted once exactly as `CleanState.movableBytes` counts it.
    /// Report-only items are never movable. It changes only with the scan and the held items, so `CleanState` keeps it
    /// between selection ticks.
    struct CleanMovable: Equatable {
        static let groups = CleanState.Group.allCases.filter { $0 != .reportOnly }

        /// All movable bytes, tool-pruned caches included: what a scan found.
        let total: UInt64
        /// The hero's whole: `total` less the caches a prune handles (`CleanSplit.toPrune`), which never count in the selected
        /// amount either, so ticking everything reaches it.
        let heroTotal: UInt64
        /// Some movable item left out unreadable entries, so the sizes are lower bounds.
        var isLowerBound: Bool { uncertainty.unreadable }
        let uncertainty: CleanSizeUncertainty
        private let movable: [CleanState.Group: UInt64]
        private let movableUncertainty: [CleanState.Group: CleanSizeUncertainty]
        /// Each kept path's components → its section. A selected item inside a kept path counts in that path's section,
        /// so no section's selected part can outgrow its movable part.
        private let owners: [[String]: CleanState.Group]
        /// Candidate ID → its own category's section, for a selected item no kept path covers.
        private let sectionOfCandidate: [String: CleanState.Group]
        /// Candidates a prune handles in this delete mode.
        private let prunedIDs: Set<String>

        @MainActor init(categories: [FfiCleanCategory], held: Set<String>, mode: FfiDeleteMode = .trash) {
            let selectable = categories.filter(CleanState.isSelectable)
            var sectionOfCandidate: [String: CleanState.Group] = [:]
            var prunedIDs = Set<String>()
            for category in selectable {
                for candidate in category.candidates { sectionOfCandidate[candidate.id] = CleanState.group(of: category) }
                if CleanState.prunes(category, mode: mode) { prunedIDs.formUnion(category.candidates.map(\.id)) }
            }
            let kept = CleanState.withoutOverlaps(selectable.flatMap(\.candidates).filter { !held.contains($0.id) })
            var owners: [[String]: CleanState.Group] = [:]
            var movable: [CleanState.Group: UInt64] = [:]
            var limits: [CleanState.Group: CleanSizeUncertainty] = [:]
            for candidate in kept {
                guard let group = sectionOfCandidate[candidate.id] else { continue }
                owners[CleanReviewPresentation.components(candidate.path)] = group
                if prunedIDs.contains(candidate.id) { continue }
                movable[group] = movable[group, default: 0].saturatingAdd(candidate.sizeBytes)
                limits[group] = limits[group, default: CleanSizeUncertainty()].union(CleanSizeUncertainty([candidate]))
            }
            for category in selectable where !category.unreadable.isEmpty && !CleanState.prunes(category, mode: mode) {
                let group = CleanState.group(of: category)
                limits[group] = limits[group, default: CleanSizeUncertainty()].union(CleanSizeUncertainty(unreadable: true))
            }
            self.total = CleanState.bytes(kept)
            self.heroTotal = CleanState.bytes(kept.filter { !prunedIDs.contains($0.id) })
            self.prunedIDs = prunedIDs
            self.uncertainty = limits.values.reduce(CleanSizeUncertainty()) { $0.union($1) }
            self.movable = movable
            self.movableUncertainty = limits
            self.owners = owners
            self.sectionOfCandidate = sectionOfCandidate
        }

        /// The hero for `effective`, which must be `CleanState.effectiveSelection` (already deduplicated).
        @MainActor func figures(selecting effective: [FfiCleanCandidate]) -> Clean {
            let counted = effective.filter { !prunedIDs.contains($0.id) }
            var selected: [CleanState.Group: UInt64] = [:]
            var limits: [CleanState.Group: CleanSizeUncertainty] = [:]
            for candidate in counted {
                guard let group = section(of: candidate) else { continue }
                selected[group] = selected[group, default: 0].saturatingAdd(candidate.sizeBytes)
                limits[group] = limits[group, default: CleanSizeUncertainty()].union(CleanSizeUncertainty([candidate]))
            }
            let sections = Self.groups.compactMap { group -> Clean.Section? in
                let part = Clean.Section(group: group, selectedBytes: selected[group, default: 0], movableBytes: movable[group, default: 0],
                                         selectedUncertainty: limits[group, default: CleanSizeUncertainty()],
                                         movableUncertainty: movableUncertainty[group, default: CleanSizeUncertainty()])
                return part.movableBytes > 0 || part.selectedBytes > 0 ? part : nil
            }
            return Clean(selectedCount: effective.count, selectedBytes: CleanState.bytes(counted), movableBytes: heroTotal,
                         isLowerBound: isLowerBound, sections: sections, uncertainty: uncertainty)
        }

        private func section(of candidate: FfiCleanCandidate) -> CleanState.Group? {
            let parts = CleanReviewPresentation.components(candidate.path)
            for depth in 0...parts.count {
                if let group = owners[Array(parts.prefix(depth))] { return group }
            }
            return sectionOfCandidate[candidate.id]
        }
    }

    /// "*selected* of at least *movable*", the selected item count, and one bar part per section.
    struct Clean: Equatable {
        struct Section: Equatable, Identifiable {
            let group: CleanState.Group
            let selectedBytes: UInt64
            let movableBytes: UInt64
            var selectedUncertainty = CleanSizeUncertainty()
            var movableUncertainty = CleanSizeUncertainty()
            var id: CleanState.Group { group }
        }

        let selectedCount: Int
        let selectedBytes: UInt64
        let movableBytes: UInt64
        let isLowerBound: Bool
        /// Rebuilt automatically, Project build output, then Your files; a section with nothing in it is left out. The parts
        /// add up to the totals.
        let sections: [Section]
        var uncertainty = CleanSizeUncertainty()
    }

    /// What a selection does when cleaned (OC6): the bytes it frees, moves to the Trash, and asks a tool to remove, plus
    /// the part of the freed bytes deleted as administrator. Report-only items are never in it.
    struct CleanSplit: Equatable {
        var toFree: UInt64 = 0
        /// Shared blocks or a tool's estimate can make `toFree` an upper bound.
        var toFreeIsUpperBound: Bool { freeUncertainty.upperBound }
        /// What tool-pruned caches (uv, pnpm) would free at most; kept out of `toFree` and `total`, because a prune keeps what a
        /// project still uses and often frees far less than the cache's size.
        var toPrune: UInt64 = 0
        var pruneUncertainty = CleanSizeUncertainty()
        var toTrash: UInt64 = 0
        var requested: UInt64 = 0
        /// Part of `toFree`; non-zero means one authentication dialog before anything changes.
        var needingAdmin: UInt64 = 0
        /// Something is deleted, pruned, emptied or requested: the action reads "Clean…".
        var removesForGood = false
        var freeUncertainty = CleanSizeUncertainty()
        var trashUncertainty = CleanSizeUncertainty()
        var requestedUncertainty = CleanSizeUncertainty()
        var adminUncertainty = CleanSizeUncertainty()

        var uncertainty: CleanSizeUncertainty { freeUncertainty.union(trashUncertainty).union(requestedUncertainty) }

        /// The selected amount: what it frees, moves and requests.
        var total: UInt64 { toFree.saturatingAdd(toTrash).saturatingAdd(requested) }

        /// Rust's preview: blocks shared only inside the selection count once.
        init(_ preview: FfiPreview, categories: [FfiCleanCategory] = []) {
            toFree = preview.bytesToFree
            freeUncertainty = CleanSizeUncertainty(upperBound: preview.bytesToFreeIsUpperBound)
            toTrash = preview.bytesToTrash
            requested = preview.bytesRequested
            needingAdmin = preview.bytesNeedingAdmin
            removesForGood = preview.items.contains(where: \.permanent)
            // Only roots in the authorized preview contribute to its totals. An unreadable unselected/excluded item
            // cannot qualify a measured selection, and a covered child is already represented by its measured root.
            let byID = Dictionary(categories.flatMap(\.candidates).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let requestedCategories = Set(categories.filter { $0.desktopAction == .requestRemoval }.map(\.id))
            let pruned = Set(categories.filter(\.prunes).map(\.id))
            for item in preview.items {
                guard let candidate = byID[item.candidateId] else { continue }
                let limits = CleanSizeUncertainty([candidate])
                if requestedCategories.contains(item.categoryId) { requestedUncertainty = requestedUncertainty.union(limits) }
                else if item.permanent && pruned.contains(item.categoryId) {
                    toPrune = toPrune.saturatingAdd(item.sizeBytes)
                    pruneUncertainty = pruneUncertainty.union(limits)
                }
                else if item.permanent { freeUncertainty = freeUncertainty.union(limits) }
                else { trashUncertainty = trashUncertainty.union(limits) }
                if item.needsAdmin { adminUncertainty = adminUncertainty.union(limits) }
            }
            // Core leaves every "up to" removal (prunes, Bun, pip, Docker) out of `bytesToFree` already (FG1); subtracting
            // `toPrune` again would understate what surely goes.
        }

        /// Before the first preview: a plain sum of `effective` (already deduplicated), each item routed by its category
        /// and `mode` as Rust would.
        init(selecting effective: [FfiCleanCandidate], categories: [FfiCleanCategory], mode: FfiDeleteMode) {
            self.init(selecting: effective, categoryOf: Self.selectableCategoryOf(categories), mode: mode)
        }

        /// Each selectable category's items by ID: what the split routes by. Build it once per discovery when splitting many sets
        /// (`CleanHeadroomBasis`); it walks every candidate.
        static func selectableCategoryOf(_ categories: [FfiCleanCategory]) -> [String: FfiCleanCategory] {
#if TINY_LOGIC_CHECKS
            SmartCleanWorkCount.categoryMaps += 1
#endif
            var categoryOf: [String: FfiCleanCategory] = [:]
            for category in categories where CleanState.isSelectable(category) {
                for candidate in category.candidates { categoryOf[candidate.id] = category }
            }
            return categoryOf
        }

        init(selecting effective: [FfiCleanCandidate], categoryOf: [String: FfiCleanCategory], mode: FfiDeleteMode) {
            for candidate in effective {
                guard let category = categoryOf[candidate.id] else { continue }
                let size = candidate.sizeBytes
                let limits = CleanSizeUncertainty([candidate])
                // Per item, as core decides it: a cache no app claims goes to the Trash beside a rebuilt one it deletes.
                let permanent = CleanState.isPermanent(candidate, in: category, mode: mode)
                if category.desktopAction == .requestRemoval {
                    requested = requested.saturatingAdd(size)
                    requestedUncertainty = requestedUncertainty.union(limits)
                } else if permanent && category.prunes {
                    toPrune = toPrune.saturatingAdd(size)
                    pruneUncertainty = pruneUncertainty.union(limits)
                } else if permanent {
                    toFree = toFree.saturatingAdd(size)
                    freeUncertainty = freeUncertainty.union(limits)
                    if category.needsAdmin {
                        needingAdmin = needingAdmin.saturatingAdd(size)
                        adminUncertainty = adminUncertainty.union(limits)
                    }
                } else {
                    toTrash = toTrash.saturatingAdd(size)
                    trashUncertainty = trashUncertainty.union(limits)
                }
                removesForGood = removesForGood || permanent
            }
        }
    }
}

// MARK: Clean, after a run

extension HeroFigures {
    /// The payoff: what was freed or, when the run removed nothing for good, what went to the Trash, or, when it only
    /// requested runtimes' removal, what it requested; and every outcome with its count and size so failures stay
    /// visible. Freed, moved and requested are never added together.
    struct CleanResult: Equatable {
        struct Outcome: Equatable, Identifiable {
            let outcome: CleanOutcome
            let count: Int
            let bytes: UInt64
            var id: CleanOutcome { outcome }
        }

        /// Rust's freed total when the run was planned to remove something for good, its moved total otherwise, and its
        /// requested total when runtime requests are all it did.
        let leadBytes: UInt64
        let leadsWithFreed: Bool
        /// Nothing was freed or moved, only runtimes' removal requested: macOS frees their space later, so the hero
        /// never says "freed" for them.
        let leadsWithRequested: Bool
        let leadIsUpperBound: Bool
        /// Items freed, moved or requested.
        let doneCount: Int
        let itemCount: Int
        /// The authentication dialog was cancelled before any change: nothing was done.
        let authenticationCancelled: Bool
        /// Every outcome in report order, empty ones included. Freed, moved and requested carry Rust's totals (blocks
        /// shared between deleted items counted once), the rest the scan sizes of their rows.
        let outcomes: [Outcome]

        var notDoneCount: Int { itemCount - doneCount }

        /// The path list's first tab: Failed when something failed, otherwise the first outcome with items.
        var openingTab: CleanOutcome? {
            outcomes.first { $0.outcome == .failed && $0.count > 0 }?.outcome ?? outcomes.first { $0.count > 0 }?.outcome
        }

        /// `frees` says whether the confirmed preview removed anything for good.
        init(_ report: FfiRemovalReport, frees: Bool) {
            let sections = CleanReportSections(report)
            // Locals: `&&` takes its right side as a closure, which may not read `self` before every member is set.
            let requestedOnly = frees && sections.rows(.freed).isEmpty && sections.rows(.moved).isEmpty
                && !sections.rows(.requested).isEmpty
            let freed = frees && !requestedOnly
            leadsWithRequested = requestedOnly
            leadsWithFreed = freed
            leadBytes = requestedOnly ? report.bytesRequested : frees ? report.bytesFreed : report.bytesMovedToTrash
            leadIsUpperBound = freed && report.bytesFreedIsUpperBound
            itemCount = report.results.count
            authenticationCancelled = report.authenticationCancelled
            outcomes = CleanOutcome.allCases.map { outcome in
                let rows = sections.rows(outcome)
                let bytes = switch outcome {
                case .freed: report.bytesFreed
                case .moved: report.bytesMovedToTrash
                case .requested: report.bytesRequested
                // What is still there: core's measured leftover for a failed removal (RM1), the scan size for the rest.
                case .failed, .skipped, .notAttempted: rows.reduce(UInt64(0)) { $0.saturatingAdd(CleanFailureGroup.left($1)) }
                }
                return Outcome(outcome: outcome, count: rows.count, bytes: bytes)
            }
            doneCount = outcomes.filter(\.outcome.isDone).reduce(0) { $0 + $1.count }
        }
    }
}

// MARK: Apps

extension HeroFigures {
    /// "*total* in *N* apps", how many run, and the largest apps with the rest folded into "others".
    struct Apps: Equatable {
        struct Part: Equatable, Identifiable {
            let id: String
            let name: String
            let bytes: UInt64
        }

        static let topCount = 5

        let totalBytes: UInt64
        let count: Int
        let runningCount: Int
        /// The largest apps, at most `topCount`.
        let top: [Part]
        /// The apps after `top`; zero when there are no more.
        let othersCount: Int
        let othersBytes: UInt64

        /// `running` holds bundle paths, as `AppState.runningBundlePaths` does.
        init(_ apps: [FfiInstalledApp], running: Set<String>) {
            let ranked = Self.largestFirst(apps)
            let rest = ranked.dropFirst(Self.topCount)
            totalBytes = apps.reduce(0) { $0.saturatingAdd($1.sizeBytes) }
            count = apps.count
            runningCount = apps.filter { running.contains($0.path) }.count
            top = ranked.prefix(Self.topCount).map { Part(id: $0.appId, name: $0.name, bytes: $0.sizeBytes) }
            othersCount = rest.count
            othersBytes = rest.reduce(0) { $0.saturatingAdd($1.sizeBytes) }
        }

        /// The Apps list order: largest first, then by name.
        static func largestFirst(_ apps: [FfiInstalledApp]) -> [FfiInstalledApp] {
            apps.sorted { $0.sizeBytes != $1.sizeBytes ? $0.sizeBytes > $1.sizeBytes : $0.name < $1.name }
        }
    }
}

// MARK: The pointer on a hero bar

extension HeroFigures {
    /// The part of a hero bar that is lit once the pointer has entered or left part `index`. Entering lights it. Leaving clears it
    /// only while it is still the lit one: moving to a neighbour can deliver that part's "enter" before this part's "leave".
    static func lit(_ lit: Int?, pointerAt index: Int, inside: Bool) -> Int? {
        inside ? index : (lit == index ? nil : lit)
    }
}

// MARK: Apps, after an uninstall

extension HeroFigures {
    /// The payoff of one uninstall run. Every item of the review lands in exactly one part: moved, not moved (the run
    /// failed, skipped or did not attempt it), your data left unticked, or left in place (shared, unverified or another
    /// item left unticked). The bar carries the first three; what is left in place is only counted.
    struct Uninstall: Equatable {
        struct Part: Equatable {
            var count = 0
            var bytes: UInt64 = 0

            func adding(_ size: UInt64) -> Part { Part(count: count + 1, bytes: bytes.saturatingAdd(size)) }
        }

        /// Rust's moved total: the hero number.
        let movedBytes: UInt64
        let moved: Part
        let notMoved: Part
        let unselectedData: Part
        let leftInPlace: Int
        /// The app bundle itself went to the Trash.
        let appMoved: Bool

        /// `items` is the review the run came from and `chosen` the item IDs it was asked to move.
        init(_ report: FfiUninstallReport, items: [FfiUninstallItem], chosen: Set<String>) {
            var moved = Part(), notMoved = Part(), unselected = Part(), left = 0
            for result in report.results {
                if result.outcome == .movedToTrash { moved = moved.adding(result.sizeBytes) }
                else { notMoved = notMoved.adding(result.sizeBytes) }
            }
            for item in items where !chosen.contains(item.itemId) {
                if item.ownership.isPersonsData { unselected = unselected.adding(item.sizeBytes) } else { left += 1 }
            }
            movedBytes = report.bytesMovedToTrash
            self.moved = moved
            self.notMoved = notMoved
            unselectedData = unselected
            leftInPlace = left
            appMoved = report.bundleMoved
        }
    }
}

// MARK: Storage

extension HeroFigures {
    /// The scanned folder's total, and its share of the startup disk when the disk was read.
    struct Storage: Equatable {
        /// The whole disk: the folder, the rest of the used space, then free space.
        struct Disk: Equatable {
            /// The folder's part, at most the used space: clones each count the blocks they share, so sizes can exceed what the disk holds.
            let folderBytes: UInt64
            let otherUsedBytes: UInt64
            let freeBytes: UInt64
            let totalBytes: UInt64
        }

        /// "Home" for the home folder, otherwise the folder's own name.
        let folderName: String
        /// The folder's real total, for the number and the legend.
        let folderBytes: UInt64
        /// Some folders could not be read completely: the total is "at least".
        let isLowerBound: Bool
        /// `nil` without a usable disk reading: then the strip holds only the folder.
        let disk: Disk?

        init(_ report: FfiStorageReport, disk: FfiDiskCapacity?, home: String = NSHomeDirectory(), sameVolume: Bool = false) {
            folderName = StorageState.displayName(report.root.path, home: home)
            folderBytes = report.root.bytes
            isLowerBound = report.incomplete
            self.disk = (sameVolume ? disk : nil).flatMap { disk in
                StorageState.usedBytes(disk).map { used in
                    let folder = min(report.root.bytes, used)
                    return Disk(folderBytes: folder, otherUsedBytes: used - folder, freeBytes: disk.availableBytes, totalBytes: disk.totalBytes)
                }
            }
        }
    }
}
