import Foundation
import TinyEngine

// Everything Smart Clean found, and what of it is ready to clean (spec 2026-12-27-found-more-unticked). The scan also lists the simulator
// systems simulators use and the packages npx downloaded; those, a pnpm store and the caches no app claims are groups of their own that
// nothing ticks ahead. Logic only; `BoardReviewSheet` draws the two sections and `BoardClean` the tile's two figures.
//
// Public API
//   FoundMore           the added groups, their words, and which groups a scan ticks something of
//   FoundMoreSections   the sheet's two sections: `Ready to clean`, then `Also found, not selected`

enum FoundMore {
    static let simulatorsID = "simulators"
    static let unknownID = "unknown-caches"
    static let npxID = "npx-packages"
    static let pnpmID = "pnpm"

    /// The categories whose caches no app claims move from App Caches to `unknownID`.
    static let claimedOrNot: Set<String> = ["user-caches", "electron-app-caches", "sandbox-caches"]

    /// Never ticked ahead. pnpm alone decides what a prune takes. Deleting a system simulators use makes those
    /// simulators unavailable, so the next scan would tick them, and their apps' data, for deletion.
    static let notTickedAhead: Set<String> = ["pnpm", "simulator-devices"]

    /// Whether `category`'s unclaimed caches are a group of their own.
    static func splits(_ categoryID: String) -> Bool { claimedOrNot.contains(categoryID) }

    /// What is known of the group's size is a ceiling its tool decides under, so only its ticked part counts as found.
    static func countsOnlyTicks(_ cardID: String) -> Bool { cardID == pnpmID }

    /// Select all leaves the added groups to a tick of their own.
    static func skipsSelectAll(_ cardID: String) -> Bool {
        [simulatorsID, unknownID, npxID, pnpmID].contains(cardID)
    }

    /// Items their own line ticks, or their group's box while the group is open over them: never a closed group's box, nor Select all.
    static func needsOwnTick(_ categoryID: String) -> Bool { categoryID == "simulator-devices" }

    /// The sheet's header when all that was found is outside the total.
    static let nothingReady = "Nothing ready to clean"
    static let simulatorsRestore = "Xcode downloads them again"
    static let simulatorsStop = "The simulators that use them stop working until then."

    /// The most names a group's line lists.
    static let named = 3

    /// The line under an added group's name; nil for any other group.
    static func about(_ card: CleanCatalog.Card, categories: [FfiCleanCategory]) -> String? {
        switch card.id {
        case simulatorsID:
            let systems = categories.filter { card.categoryIDs.contains($0.id) }.flatMap(\.candidates)
                .sorted { $0.sizeBytes != $1.sizeBytes ? $0.sizeBytes > $1.sizeBytes : $0.id < $1.id }
            return names(systems.compactMap(system)).map { "\($0) · \(simulatorsRestore)" } ?? simulatorsRestore
        case unknownID, npxID, pnpmID: return card.caption
        default: return nil
        }
    }

    /// `iOS 26.0.1`: a system without its build.
    private static func system(_ candidate: FfiCleanCandidate) -> String? {
        for case let .simulatorRuntime(identifier, version, _) in candidate.evidence {
            return CleanCopy.runtimeName(identifier: identifier, version: version, build: "")
        }
        return nil
    }

    /// `A, B, C and 2 more`; nil for no name.
    static func names(_ all: [String]) -> String? {
        guard !all.isEmpty else { return nil }
        let rest = all.count - named
        return all.prefix(named).joined(separator: ", ") + (rest > 0 ? " and \(rest) more" : "")
    }

    /// The packages an npx folder was made for; nil for any other item, or when npx left no list of them.
    static func packages(_ candidate: FfiCleanCandidate) -> String? {
        for case .npxPackages(let all) in candidate.evidence { return names(all) }
        return nil
    }

    /// A simulator uses this system.
    static func isUsedSystem(_ candidate: FfiCleanCandidate) -> Bool {
        candidate.evidence.contains { if case .simulatorsUse = $0 { true } else { false } }
    }

    /// The groups a scan ticks something of. It follows what was found and never the ticks, so no row changes section under a click.
    @MainActor static func ready(in clean: CleanState) -> Set<String> {
        let starts = Set(clean.categories.filter { CleanCatalog.startsSelected.contains($0.id) }
            .flatMap { CleanState.startingItems(of: $0, held: clean.protection.heldIDs, mode: clean.deleteMode) }.map(\.id))
        return Set(SmartCleanCards.groups(clean.cachedHeadroomBasis, clean.smartCards).filter { !$0.value.isDisjoint(with: starts) }.keys)
    }

    /// What open apps held of the scan the tile stands on: this session's, or the kept one's before it.
    @MainActor static func heldBytes(in clean: CleanState, kept: CleanLastScan?) -> UInt64 {
        guard SmartCleanStatus.of(clean).mode == .idle else { return heldBytes(in: clean) }
        return kept?.held ?? 0
    }

    /// What open apps hold back that joins the found total: each folder once.
    @MainActor static func heldBytes(in clean: CleanState) -> UInt64 {
        SmartCleanHeldCaches.bytes(heldFolders(in: clean))
    }

    /// The folders `heldBytes` counts, a folder inside another included: all of them, or those in `categoryIDs`.
    @MainActor static func heldFolders(in clean: CleanState, of categoryIDs: Set<String>? = nil) -> [FfiHeldCache] {
        SmartCleanHeldCaches.offered(clean.heldCategories, entries: clean.smartCards)
            .filter { categoryIDs?.contains($0.id) ?? true }.flatMap(\.held)
    }

    /// Something a scan of this session never ticks is ticked: the person did it.
    @MainActor static func isTickedByHand(in clean: CleanState) -> Bool {
        let left = notTickedAhead.union([npxID])
        return clean.categories.contains { left.contains($0.id) && $0.candidates.contains { clean.selection.contains($0.id) } }
    }
}

/// The Review sheet's groups in two sections (the approved picture, 2026-12-27).
struct FoundMoreSections: Equatable {
    static let readyTitle = "Ready to clean"
    static let restTitle = "Also found, not selected"
    /// Once the person ticked something there.
    static let restTickedTitle = "Also found"

    /// The caches of open apps, one line with no box.
    struct OpenApps: Equatable {
        static let title = "Caches of open apps"
        static let leftAlone = "left alone while they run"
        /// The whole line of a kept list, which names no app.
        static let keptAbout = "Left alone while they run"
        static let symbol = "macwindow"

        let names: String
        let bytes: UInt64
        var about: String { "\(names) · \(Self.leftAlone)" }
        var figure: String { CleanCopy.bytes(bytes) }
    }

    /// Xcode's DerivedData, which Projects cleans: a way there, with no box and in no total.
    struct XcodeBuild: Equatable {
        static let categoryID = "xcode-derived"
        static let groupID = "xc"
        static let title = "Xcode build files"
        static let symbol = "folder"
        private static let cleanedIn = "Cleaned in Projects"

        /// What Projects' last scan found, for 7 days; nil when it is older, or that scan did not read them.
        let bytes: UInt64?
        /// Projects has scanned this Mac, however long ago.
        let scanned: Bool

        /// Nil when Projects' last scan found none.
        init?(bytes: UInt64?, scanned: Bool) {
            guard bytes != 0 else { return nil }
            self.bytes = bytes
            self.scanned = scanned
        }

        var about: String {
            guard bytes == nil else { return "\(Self.cleanedIn) · not in the total" }
            return scanned ? Self.cleanedIn : "\(Self.cleanedIn) · not scanned yet"
        }
        var figure: String? { bytes.map(CleanCopy.bytes) }
    }

    enum Line: Equatable, Identifiable {
        case group(String)
        case openApps
        case xcodeBuild

        var id: String {
            switch self {
            case .group(let id): id
            case .openApps: "open-apps"
            case .xcodeBuild: "xcode-build"
            }
        }
    }

    struct Section: Equatable {
        let title: String
        let total: String
        let lines: [Line]
    }

    let ready: Section?
    let rest: Section?
    let openApps: OpenApps?
    let xcodeBuild: XcodeBuild?

    /// `cards`: the groups with a figure, in the list's order; `rows`: every group listed, those with nothing but locked caches last.
    /// Nil when nothing but what a scan ticks was found: one list needs no heading. Xcode's build files alone are a second list only with a
    /// size, since nothing else says they were found.
    init?(cards: [SmartCleanCard], rows: [String], ready: Set<String>, openApps: OpenApps?, xcodeBuild: XcodeBuild? = nil) {
        let byID = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let first = rows.filter { ready.contains($0) && byID[$0] != nil }, others = rows.filter { !first.contains($0) }
        guard !others.isEmpty || openApps != nil || xcodeBuild?.bytes != nil else { return nil }
        self.openApps = openApps
        self.xcodeBuild = xcodeBuild
        let readyCards = first.compactMap { byID[$0] }, restCards = others.compactMap { byID[$0] }
        self.ready = first.isEmpty ? nil : Section(title: Self.readyTitle, total: Self.readyTotal(readyCards), lines: first.map(Line.group))
        var lines = others.map(Line.group)
        if let openApps {
            // Largest first, as the groups; before a group whose size is no part of the total.
            let at = others.firstIndex { id in byID[id].map { $0.countsOnlyTicks || $0.availableBytes < openApps.bytes } ?? true }
            lines.insert(.openApps, at: at ?? lines.count)
        }
        if xcodeBuild != nil {
            // Under Xcode's own group, or last when that one is ready to clean or has nothing.
            lines.insert(.xcodeBuild, at: lines.firstIndex(of: .group(XcodeBuild.groupID)).map { $0 + 1 } ?? lines.count)
        }
        let bytes = restCards.reduce(openApps?.bytes ?? 0) { $0.saturatingAdd($1.foundBytes) }
        rest = Section(title: restCards.contains(where: \.isSelected) ? Self.restTickedTitle : Self.restTitle,
                       total: bytes > 0 ? CleanFigure.amount(bytes, mark: CleanSizeMark.combined(restCards.map(\.foundMark))) : "", lines: lines)
    }

    /// `2.8 GB`, or `2.1 of 2.8 GB` once part of it is unticked.
    private static func readyTotal(_ cards: [SmartCleanCard]) -> String {
        let found = cards.reduce(UInt64(0)) { $0.saturatingAdd($1.foundBytes) }
        let ticked = cards.reduce(UInt64(0)) { $0.saturatingAdd($1.selectedBytes) }
        let all = CleanFigure(bytes: found, mark: CleanSizeMark.combined(cards.map(\.foundMark)))
        guard ticked < found else { return CleanFigure.amount(max(ticked, found), mark: all.mark) }
        let part = CleanFigure(bytes: ticked, mark: CleanSizeMark.combined(cards.filter(\.isSelected).map(\.selected.mark)))
        return "\(CleanFigure.part(part, of: all)) of \(all.text)"
    }
}
