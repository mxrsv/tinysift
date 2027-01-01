import Foundation
import TinyEngine

// What the three-pane Review sheet shows and which ticks it starts from (RV1–RV3,
// CS2, CS3, CR6, SC3). Logic only: no SwiftUI, no disk reads. The sheet owns its ticks; nothing here reads `CleanState.selection`.
//
// Public API
//   CleanReviewPanesModel(clean:screen:)           groups, categories and items of one Clean screen, built from the current discovery
//   .groups / .categories(in:) / .items(in:)       the three panes; amounts are what each pane's own Clean removes (CR6)
//   .startTicked                                   CS2: every item a row's Clean takes; the rest start unticked
//   .footer(for:ticked:)                           unique-path count and size of the ticked items of one category (CS3)
//   .defaultGroupID(preferred:) / .defaultCategoryID(in:)   what the sheet opens on
//   CleanReviewPanesCache                          keeps the model between renders; the sheet owns one

@MainActor struct CleanReviewPanesModel {
    struct Group: Identifiable, Equatable {
        let id: String
        let title: String
        /// What the group's own Clean removes, or the reported size of a report-only group.
        let amount: String
        let isReportOnly: Bool
    }

    struct Category: Identifiable, Equatable {
        let id: String
        let name: String
        /// The engine's own label, only when the plain name hides it.
        let tool: String?
        let amount: String
        let isReportOnly: Bool
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let name: String
        /// The path as shown (`~` for home); a runtime has no path and shows its kind.
        let path: String
        let fullPath: String
        /// One fact: `In use · edited today`, `Idle for 41 days`, `In use by tail`, `KEPT`; empty when the engine gave none.
        let fact: String
        let size: String
        let startsTicked: Bool
        /// No checkbox at all: the category is report only (SC3).
        let showsCheckbox: Bool
        /// A checkbox that can change: not for an item a Kept path holds.
        let canTick: Bool
        let canReveal: Bool
        /// Said in place of the folder: a transcript named by its project shows its session's ID instead.
        var detail: String? = nil
    }

    /// What the footer says about the ticked items of one category, and what Clean would be asked to run: the scope's `candidateIDs` are the
    /// ticked items without the paths core would leave out, so the confirmation and the run speak for exactly the figures here.
    struct Footer: Equatable {
        let isReportOnly: Bool
        let scope: CleanControlScope

        var categoryName: String { scope.name }
        var count: Int { scope.items }
        var totals: CleanScopeTotals { scope.totals }
        var candidateIDs: Set<String> { scope.candidateIDs }
        var amount: String? { count == 0 ? nil : CleanReviewPanesModel.amount(totals) }
        var summary: String { count == 0 ? "Nothing ticked" : "\(CleanCopy.items(count)) · \(amount ?? "")" }
        var cleanTitle: String { amount.map { "Clean \($0)…" } ?? "Clean…" }
    }

    nonisolated static let none = "—"

    let screen: CleanCatalog.Screen
    private(set) var groups: [Group] = []
    private(set) var startTicked: Set<String> = []

    private var live: [String: FfiCleanCategory] = [:]
    private var groupCategories: [String: [String]] = [:]
    private var categoryAmounts: [String: String] = [:]
    private var categoryBytes: [String: UInt64] = [:]
    private var heldFacts: [String: String] = [:]
    /// The days each category's results were scanned with (`CleanState.idleDays(for:)`), so the sheet keeps the rule its rows were sorted by.
    private var idleDays: [String: Int] = [:]
    private let consent: CleanConsentIndex
    private let itemsMemo = ItemsMemo()

    /// `items(in:)` does not depend on ticks, so each category is built once.
    private final class ItemsMemo {
        var byCategory: [String: [Item]] = [:]
    }
    private let mode: FfiDeleteMode
    private let now: Date
    private let home: String

    init(clean: CleanState, screen: CleanCatalog.Screen, basis: CleanHeadroomBasis? = nil, home: String = NSHomeDirectory()) {
        let basis = basis ?? clean.headroomBasis
        let gone = clean.goneIDs
        self.screen = screen
        mode = clean.deleteMode
        now = clean.currentDate
        self.home = home
        consent = basis.consent
        live = Dictionary(clean.categories.map { ($0.id, CleanState.withoutGone($0, gone: gone)) }, uniquingKeysWith: { first, _ in first })
        idleDays = Dictionary(uniqueKeysWithValues: live.keys.map { ($0, clean.idleDays(for: $0)) })
        for candidate in live.values.flatMap(\.candidates) {
            if let reason = clean.protection.guards(for: candidate.id).first { heldFacts[candidate.id] = Self.sentenceCase(CleanCopy.protectionPill(reason)) }
        }
        var ranked: [(index: Int, group: Group, bytes: UInt64)] = []
        for (index, card) in (CleanCatalog.cards[screen] ?? []).enumerated() {
            let ids = card.categoryIDs.filter { live[$0] != nil }
            groupCategories[card.id] = ids
            let reportOnly = !ids.isEmpty && ids.allSatisfy { CleanState.isReportOnly(live[$0]!) }
            let removal = basis.ownClean(in: Set(ids))
            startTicked.formUnion(removal.candidateIDs)
            let amount = reportOnly ? CleanCopy.bytes(ids.reduce(0) { $0 + (live[$1]?.totalBytes ?? 0) }) : Self.amount(removal.totals)
            ranked.append((index, Group(id: card.id, title: card.title, amount: amount, isReportOnly: reportOnly), removal.totals.bytes))
            for id in ids {
                let category = live[id]!
                let totals = basis.ownClean(in: [id]).totals
                categoryBytes[id] = totals.bytes
                categoryAmounts[id] = CleanState.isReportOnly(category) ? CleanCopy.bytes(category.totalBytes) : Self.amount(totals)
            }
        }
        // Largest first by what the group's Clean removes; before a scan the catalogue's order; report only last (CR2, CR3).
        groups = ranked.sorted { a, b in
            if a.group.isReportOnly != b.group.isReportOnly { return !a.group.isReportOnly }
            return a.bytes != b.bytes ? a.bytes > b.bytes : a.index < b.index
        }.map(\.group)
    }

    // MARK: Panes

    func categories(in groupID: String) -> [Category] {
        (groupCategories[groupID] ?? []).compactMap { id in
            guard let category = live[id] else { return nil }
            return Category(id: id, name: Self.name(of: category), tool: CleanCatalog.toolName(of: id, engineLabel: category.label),
                            amount: categoryAmounts[id] ?? Self.none, isReportOnly: CleanState.isReportOnly(category))
        }
    }

    func items(in categoryID: String) -> [Item] {
        if let built = itemsMemo.byCategory[categoryID] { return built }
        guard let category = live[categoryID] else { return [] }
        let shows = isTickable(category)
        let rows = CleanReviewPresentation.sections([category], home: home).first?.blocks.flatMap(\.rows) ?? []
        let built = rows.map { row -> Item in
            let candidate = row.candidate
            let held = heldFacts[candidate.id]
            let runtime = CleanCopy.runtimeName(candidate) != nil
            return Item(id: candidate.id, name: row.name, path: runtime ? row.parentPath : CleanReviewPresentation.abbreviate(candidate.path, home: home),
                        fullPath: candidate.path, fact: held ?? Self.fact(of: candidate, in: category, now: now, idleDays: idleDays[categoryID] ?? AppSettings.Default.buildOutputIdleDays, mode: mode), size: CleanCopy.reviewSize(row.size),
                        startsTicked: startTicked.contains(candidate.id), showsCheckbox: shows, canTick: shows && held == nil, canReveal: !runtime,
                        detail: CleanReviewPresentation.agentProject(candidate) == nil ? nil : CleanReviewPresentation.sessionLabel(path: candidate.path))
        }
        itemsMemo.byCategory[categoryID] = built
        return built
    }

    /// Above the items of a category that has no checkboxes, or instead of them when it has no items.
    func note(for categoryID: String) -> String? {
        guard let category = live[categoryID] else { return nil }
        if case .reportOnly(let reason) = category.desktopAction {
            return "Report only. " + (CleanModelNames.reportOnly(categoryID: categoryID) ?? CleanCopy.reportOnly(reason))
        }
        if CleanState.isReportOnly(category) { return "Report only." }
        if category.candidates.isEmpty {
            let leftOut = SandboxAndWebCaches.leftOut([category])
            return CleanCopy.rowStatus(of: category) ?? (leftOut.isEmpty ? "Nothing found." : SandboxAndWebCaches.couldNotCheck(leftOut) + ".")
        }
        return nil
    }

    func defaultGroupID(preferred: String?) -> String? {
        groups.first { $0.id == preferred }?.id ?? groups.first?.id
    }

    /// The category with the most to clean, as in the mock; the first one when none has anything.
    func defaultCategoryID(in groupID: String) -> String? {
        let ids = groupCategories[groupID] ?? []
        return ids.max { (categoryBytes[$0] ?? 0) < (categoryBytes[$1] ?? 0) } ?? ids.first
    }

    // MARK: Footer

    func footer(for categoryID: String, ticked: Set<String>) -> Footer {
        func footer(_ name: String, isReportOnly: Bool, ids: Set<String> = [], totals: CleanScopeTotals = CleanScopeTotals()) -> Footer {
            Footer(isReportOnly: isReportOnly, scope: CleanControlScope(name: name, candidateIDs: ids, categoryIDs: [categoryID], totals: totals))
        }
        guard let category = live[categoryID] else { return footer("", isReportOnly: false) }
        let name = Self.name(of: category)
        guard isTickable(category) else {
            // An app that is running has no items to tick, but what the footer would have taken is still left out (CS3).
            return footer(name, isReportOnly: true, totals: CleanScopeTotals(isFloor: Self.appIsRunning(category)))
        }
        let chosen = category.candidates.filter { ticked.contains($0.id) && heldFacts[$0.id] == nil }
        // The request is this category's ticked items alone (CS2: a tick elsewhere never runs), so a Review item ticked in another category
        // does not lift the block: a path above it is left out here as it is in the run (the FFI consent rule).
        let kept = consent.without(chosen, requested: Set(chosen.map(\.id)))
        let unique = CleanState.withoutOverlaps(kept)
        let bytes = CleanState.bytes(unique)
        let pruned = CleanState.prunes(category, mode: mode)
        let limits = CleanSizeUncertainty(unique)
        let totals = CleanScopeTotals(count: unique.count, bytes: pruned ? 0 : bytes, pruneBytes: pruned ? bytes : 0, lostOverlap: unique.count < kept.count,
                                      isFloor: limits.unreadable || !category.unreadable.isEmpty || Self.appIsRunning(category), uncertainty: limits)
        return footer(name, isReportOnly: false, ids: Set(kept.map(\.id)), totals: totals)
    }

    private func isTickable(_ category: FfiCleanCategory) -> Bool {
        CleanState.isSelectable(category) && !CleanState.isReportOnly(category) && !CleanCatalog.neverOffered.contains(category.id)
    }

    private static func appIsRunning(_ category: FfiCleanCategory) -> Bool {
        if case .appRunning = category.status { return true }
        return false
    }

    // MARK: Copy

    private static func sentenceCase(_ pill: String) -> String { pill.lowercased().prefix(1).uppercased() + pill.lowercased().dropFirst() }

    static func name(of category: FfiCleanCategory) -> String { CleanCatalog.displayName(of: category.id, engineLabel: category.label) }

    /// The figure with its mark, `3,42 GB+` for a floor (CS3); a pruned cache frees at most its size, so `up to`.
    nonisolated static func amount(_ totals: CleanScopeTotals) -> String {
        if totals.bytes > 0 { return totals.mark.write(CleanCopy.bytes(totals.bytes)) }
        if totals.pruneBytes > 0 { return CleanSizeMark.upTo.write(CleanCopy.bytes(totals.pruneBytes)) }
        return none
    }

    /// One fact for the row (RV1): how long a project has sat idle or that it is in use, when a file was last opened or changed. An app
    /// cache names its owner, then, given `mode`, where Clean sends it, then when it last changed, so a mixed card says which row has no Undo.
    static func fact(of candidate: FfiCleanCandidate, in category: FfiCleanCategory, now: Date, idleDays: Int, mode: FfiDeleteMode? = nil) -> String {
        if CleanState.isSensitive(candidate) { return "Looks private" }
        if let process = candidate.inUseBy { return CleanCopy.heldAtScan(by: process) }
        for case .simulatorsUse(let count) in candidate.evidence { return CleanCopy.simulatorsUse(count) }
        if category.id == "pnpm" { return ToolLeftovers.pnpmFact(candidate.evidence) }
        if SmartCleanBuildOutput.covers(category.id), let words = projectFact(candidate, now: now) { return words }
        let activity = lastActivity(candidate.evidence)
        let leftover = ToolLeftovers.name(categoryID: category.id, path: candidate.path).map { _ in ToolLeftovers.headlessChromeOrigin }
        if let owner = leftover ?? owner(candidate.evidence) {
            let route = mode.map { CleanRoute.of(candidate, in: category, mode: $0).words }
            // The route before the age: a narrow row cuts the line at its end, and where it goes matters more than when it changed.
            return [owner, route, activity.map { "Modified \(ago(daysSince($0, now)))" }].compactMap { $0 }.joined(separator: " · ")
        }
        // A project's folder, whatever its category says: its own dates tell whether someone is working in it.
        let isProject = CleanState.group(of: category) == .buildOutput
            || candidate.evidence.contains { if case .manifestModified = $0 { true } else if case .lastCommit = $0 { true } else { false } }
        if isProject {
            guard let activity else { return "Activity unknown" }
            let age = daysSince(activity, now)
            if isInUse(lastActivity: activity, now: now, idleDays: idleDays) { return "In use · edited \(ago(age))" }
            return candidate.risk == .safe ? "Idle for \(days(age))" : "Edited \(ago(age))"
        }
        switch CleanState.group(of: category) {
        case .yourFiles:
            // Age 0 reads "today", never "for 0 days" (RP6).
            for case .lastOpened(let at) in candidate.evidence {
                let age = daysSince(at, now)
                return age == 0 ? "Opened today" : "Not opened for \(days(age))"
            }
            for case .modified(let at) in candidate.evidence {
                let age = daysSince(at, now)
                return age == 0 ? "Modified today" : "Not modified for \(days(age))"
            }
        case .buildOutput, .rebuilt, .reportOnly:
            if let activity { return "Modified \(ago(daysSince(activity, now)))" }
        }
        return candidate.risk == .safe ? "" : "Review first"
    }

    /// Smart Clean's build output: why no scan ticks it, in the Projects sheet's words, or what core went by when it sorted the folder
    /// (`project_quiet`). Nil for a virtualenv in git that no
    /// process works beside, which keeps the rule every other project folder has.
    private static func projectFact(_ candidate: FfiCleanCandidate, now: Date) -> String? {
        let evidence = candidate.evidence, marks = CleanState.careMarks(candidate)
        if let why: FfiUntickedReason = marks.contains(.editedInside) ? .editedInside : marks.contains(.hardToRestore) ? .hardToRestore : nil {
            let project = evidence.contains(.workedIn) ? "in use" : evidence.contains(.notGitRepo) ? "not in git" : nil
            return [ProjectsModel.whyUnticked(why), project].compactMap { $0 }.joined(separator: " · ")
        }
        if evidence.contains(.workedIn) { return "In use by a running program" }
        if marks.contains(.jobMayNeedIt) { return ProjectsModel.whyUnticked(.jobMayNeedIt) }
        if evidence.contains(.notGitRepo) {
            let edited = lastActivity(evidence).map { "edited \(ago(daysSince($0, now)))" }
            return [SmartCleanBuildOutputCopy.notInGit, edited].compactMap { $0 }.joined(separator: " · ")
        }
        guard !evidence.contains(.venvMarker) else { return nil }
        let stopped = evidence.lazy.compactMap { fact -> Int64? in if case .lastActivity(let at) = fact { at } else { nil } }.first
        guard let age = stopped.map({ daysSince($0, now) }) else { return "Activity unknown" }
        guard candidate.risk == .safe else { return "In use · edited \(ago(age))" }
        let idle = age == 0 ? "edited today" : "idle for \(days(age))"
        return evidence.contains(.mergedBranch) ? "Merged · \(idle)" : idle.prefix(1).uppercased() + idle.dropFirst()
    }

    static let noOwner = "No app claims it"

    /// When the item last changed: `today`, `12 days ago`; nil when core gave no date.
    static func age(of candidate: FfiCleanCandidate, now: Date) -> String? { lastActivity(candidate.evidence).map { ago(daysSince($0, now)) } }

    /// The app or tool core named as a cache's owner; nil when none claims it.
    static func ownerName(of candidate: FfiCleanCandidate) -> String? { owner(candidate.evidence).flatMap { $0 == noOwner ? nil : $0 } }

    /// The app or tool core named as a cache's owner, or that none claims it; nil for an item that is not a cache.
    private static func owner(_ evidence: [FfiEvidence]) -> String? {
        for fact in evidence {
            switch fact {
            case .owningApp(let name): return name
            case .owningAppUnknown: return noOwner
            default: continue
            }
        }
        return nil
    }

    private static func lastActivity(_ evidence: [FfiEvidence]) -> Int64? {
        evidence.compactMap { fact -> Int64? in
            switch fact {
            case .modified(let at), .lastCommit(let at), .manifestModified(_, let at), .lastActivity(let at): at
            default: nil
            }
        }.max()
    }

    /// Core's line (`older_than`): a project is idle only when more than `idleDays` whole days of seconds have passed, so at exactly
    /// that many it is still in use. Whole seconds, as core counts them.
    static func isInUse(lastActivity: Int64, now: Date, idleDays: Int) -> Bool {
        Int64(now.timeIntervalSince1970.rounded(.down)) - lastActivity <= Int64(idleDays) * 86_400
    }

    private static func daysSince(_ unixSeconds: Int64, _ now: Date) -> Int { max(0, Int((now.timeIntervalSince1970 - Double(unixSeconds)) / 86_400)) }
    private static func days(_ count: Int) -> String { "\(count) \(count == 1 ? "day" : "days")" }
    private static func ago(_ count: Int) -> String { count == 0 ? "today" : count == 1 ? "yesterday" : "\(count) days ago" }
}

