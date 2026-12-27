import Foundation
import TinyEngine

// Smart Clean's cards (SL3–SL7, AC-H8). Logic only: no SwiftUI, no disk reads. A card is
// a catalogue group; selecting it is `CleanState.selection`, the one selection store, grouped by card. Every figure the cards, the
// round button, the reading and the ring show comes from one unique-path pass over that selection (`CleanHeadroomBasis.selection`).
//
// Public API
//   CleanCatalog.cardNames / startsSelected     the cards' short names (the spec's table, as the mock shows them), SL6's start set
//   SmartCleanCard                               one card: family, figure, the selected part, its mark (on, off, mixed)
//   SmartCleanCards.make(clean:basis:)           the cards with something found, largest first, the groups an open app held back and
//                                                the scanned groups with nothing to clean, each with why (`SmartCleanEmptyCard`)
//   CleanState.toggle(card:)                     a click on a card: select its `cardClick`, or clear all of its items (FG4)

extension CleanCatalog {
    /// The names a Smart Clean card shows (the spec's group table, shortened as the approved mock shows them). The card screens keep
    /// `Card.title` until the cut-over removes them.
    static let cardNames: [String: String] = [
        "user-caches": "App Caches", "browser-caches": "Browser Caches", "chat": "Chat & Streaming", "logs": "Logs & Crash Reports",
        "font-quicklook-caches": "Font & Quick Look", "adv": "Gatekeeper History",
        "pkg": "Package Caches", "out": "Project Output", "recent": "Recent Projects", "ed": "Editors", "xc": "Xcode & Simulators", "models": "AI Models",
        "agent-versions": "Old Agent Versions", "test-browsers": "Test Browsers", "tools": "Old Toolchains",
        "android-sdk": "Android SDK", "xcode-previews": "Xcode Previews", "homebrew": "Homebrew",
        "downloads-old": "Old Downloads", "screenshots-old": "Old Screenshots", "mail-attachments": "Mail Attachments",
        "group-caches": "Shared App Caches", "app-offline-data": "Offline App Data",
        "browser-offline-data": "Offline Site Data", "agent-transcripts": "Agent Transcripts", "installers": "Updates & Installers", "trash": "Trash",
    ]

    /// What a scan selects in a category it had no earlier result for (SL6, HC13): the kinds that rebuild themselves (CS1), and Project
    /// Output, whose idle projects only `CleanState.preselected` lets through, so that card starts partial.
    static let startsSelected: Set<String> = tickedAhead.union(["node-modules", "rust-targets", "build-folders", "python-caches"])

    /// HC29: the build output of projects in use leaves Project Output for its own card, over the same categories. Its caption names no
    /// number: the window is the days of the scan (CA1), and nothing draws this caption today.
    /// Its pill says the found figure leaves it out (D3 of the build-output spec).
    static let recentProjects = Card(id: recentProjectsID, title: "Recent Projects", pill: SmartCleanBuildOutputCopy.notCounted, tone: .warn,
                                     caption: "Build output of projects you are working on",
                                     categoryIDs: ["node-modules", "rust-targets", "build-folders", "python-caches"], isGroup: true)

    static let projectOutputID = "out"
    static let recentProjectsID = "recent"

    /// Every Smart Clean card with its family and the build output it holds, in catalogue order: Recent Projects follows Project Output.
    /// While the Projects page is on (`ProjectsPageSwitch`, spec D9) Xcode & Simulators no longer holds the build files of one project
    /// (`xcode-derived`): the page owns them. The page lists the rest of the build output too, and a folder one screen took leaves the
    /// other (`AppState.shareWrites`), so no cleanup is offered twice.
    /// A folder's Smart Clean keeps DerivedData (`CleanState.smartCards`): the page lists the whole home only.
    static var smartCards: [SmartEntry] { smartCards(projectsOn: ProjectsPageSwitch.isOn) }

    typealias SmartEntry = (card: Card, family: Screen, part: CleanBuildOutputPart)

    static func smartCards(projectsOn: Bool) -> [SmartEntry] {
        let owned = projectsOn ? Set(ProjectsPageSwitch.ownedIDs) : []
        return Screen.allCases.flatMap { screen in
            (cards[screen] ?? []).flatMap { card -> [SmartEntry] in
                if card.id == projectOutputID {
                    return [(card, screen, .idle), (recentProjects, screen, .recent)]
                }
                if !owned.isDisjoint(with: card.categoryIDs) {
                    let kept = Card(id: card.id, title: card.title, pill: card.pill, tone: card.tone, caption: card.caption,
                                    categoryIDs: card.categoryIDs.filter { !owned.contains($0) }, isGroup: card.isGroup)
                    return [(kept, screen, .idle)]
                }
                return [(card, screen, CleanBuildOutputPart.idle)]
            }
        }
    }

    /// The categories Smart Clean scans and sums: every one the card screens offer, less the Projects page's while it is on.
    static var smartCleanIDs: [String] { smartCleanIDs(projectsOn: ProjectsPageSwitch.isOn) }

    static func smartCleanIDs(projectsOn: Bool) -> [String] {
        projectsOn ? offeredIDs.filter { !ProjectsPageSwitch.ownedIDs.contains($0) } : offeredIDs
    }
}

struct SmartCleanCard: Equatable, Identifiable {
    enum Mark: Equatable { case on, off, mixed }

    /// Where a click on the whole card stands. It leaves some build output to its own tick (`CleanHeadroomBasis.ownTicks`), so it can be
    /// done while the card is partly ticked, or have nothing to take at all.
    enum Click: Equatable { case open, done, nothing }

    /// The catalogue group's ID.
    let id: String
    let name: String
    let family: CleanCatalog.Screen
    let categoryIDs: [String]
    /// What the card's ticks take (y, FG4): its `ownClean`, each path once, nothing Kept, private-looking or already gone. A click on the
    /// card selects all of it but what asks for its own tick (`CleanHeadroomBasis.cardClick`).
    let available: CleanFigure
    let availableBytes: UInt64
    /// The part of the round button's scope inside this card (x), from the same pass as the button.
    let selected: CleanFigure
    let selectedBytes: UInt64
    let mark: Mark
    /// Recent Projects: projects someone works in, listed last. The found figure counts only what
    /// is ticked of it, and Select all leaves it out (D3 of the build-output spec).
    var isInUse = false
    /// Set when no build gives back anything in it, so its row must not say the next one does.
    var noBuild: NoBuildRestores?
    /// All a click takes is caches no app claims (`CleanState.leavingUnclaimed`): Select all neither ticks nor waits for it, since only a
    /// click on the card itself is about them.
    var isUnclaimed = false
    var click = Click.open

    var isSelected: Bool { mark != .off }
    /// The card's part of what a scan found, as the found figure, its bar and Last scan count it.
    var foundBytes: UInt64 { isInUse ? selectedBytes : availableBytes }
    var foundMark: CleanSizeMark { isInUse ? selected.mark : available.mark }
    /// "3.10 GB" when the whole card or none of it is selected; the partial card reads "3.10 GB of 9.30 GB" (SL5).
    var shown: CleanFigure { mark == .mixed || selectedBytes > availableBytes ? selected : available }
    var figure: String { shown.text }
    /// Ticked in Review beyond what a click takes: "5 GB", never "5 GB of 300 MB".
    var isPart: Bool { mark == .mixed && selectedBytes <= availableBytes }
    var of: String? { isPart ? "of \(available.text)" : nil }

    /// VoiceOver's value for the checkbox, the words `CleanCheckbox` uses (SL6: a checkbox with a mixed state).
    var accessibilityValue: String {
        switch mark {
        case .on: "ticked"
        case .mixed: "partly ticked"
        case .off: "not ticked"
        }
    }

    var accessibilityLabel: String {
        if isPart { return "\(name), \(selected.spoken) of \(available.spoken)" }
        return "\(name), \(selectedBytes > availableBytes ? selected.spoken : available.spoken)"
    }
}

/// A scanned group that holds nothing a tick takes (owner, 2026-12-11, which replaces HC34's "empty cards are not drawn"): the table
/// lists it dimmed under the groups found, with why, so a short result still shows everything the scan looked at.
struct SmartCleanEmptyCard: Equatable, Identifiable {
    enum Reason: Equatable {
        /// Its categories were read and hold nothing.
        case nothingFound
        /// A run already took everything it held (HC39).
        case cleaned
        /// Something is there, and no tick takes it: kept paths, items TinySift only reports, or nothing with a size.
        case nothingToClean
        /// What is there needs an administrator, which the app never asks for (`FfiCleanCategory.needsAdmin`, or report only for that reason).
        case needsAdministrator
        /// Its app is open, so the scan skipped it (SL4a): core's process name.
        case held(app: String)
        /// The scan could not read all of it, so nothing says it is clean (UR-M4, T3): the group is named in `BoardUnreadNotice` too.
        case unread
        /// It found nothing, and macOS kept Safari's folders from it (`needsAccess`), so nothing says it is clean.
        case needsAccess
        /// It offers nothing, and left these apps' data out because it could not read or check it (`SandboxAndWebCaches.leftOut`).
        case leftOut([String])
        /// The scan of one of its categories failed.
        case failed

        /// The row's words: `Nothing found`, `Quit Google Chrome to scan`.
        @MainActor func text(_ appName: OpenAppName) -> String {
            switch self {
            case .nothingFound: "Nothing found"
            case .cleaned: "Cleaned"
            case .nothingToClean: "Nothing to clean"
            case .needsAdministrator: "Needs an administrator"
            case .held(let app): "Quit \(appName(app)) to scan"
            case .unread: "Could not be read"
            case .needsAccess: Self.needsAccessText
            case .leftOut(let apps): SandboxAndWebCaches.couldNotCheck(apps)
            case .failed: "Scan failed"
            }
        }

        /// Safari's is the one folder core refuses for want of Full Disk Access (`FfiRefusedPath.needsAccess`).
        static let needsAccessText = "Needs Full Disk Access to read Safari"
    }

    /// The catalogue group's ID.
    let id: String
    let name: String
    let reason: Reason
}

enum SmartCleanCards {
    struct Layout: Equatable {
        /// Cards with something found, largest first and the one in use last; the catalogue's order breaks a tie, so nothing moves when the
        /// selection changes.
        let cards: [SmartCleanCard]
        /// What the round button cleans: the selected items of every card, each path once, under the consent rule.
        let selection: CleanRemoval
        /// Per family, the selected bytes (the ring's arcs, SL7).
        let familyBytes: [CleanCatalog.Screen: UInt64]
        /// HC32: the round button's figure, the sum of the selected cards (`SmartCleanButton.sum`).
        var sum = CleanFigure(bytes: 0)
        var sumBytes: UInt64 = 0
        /// Groups the scan skipped because their app is open, by core's process name in first-seen order (SL4a).
        var skipped: [(app: String, names: [String])] = []
        /// UR-M4: the cards a scan left out because macOS refused the read (nothing found and unreadable paths listed), by their names,
        /// largest first as the catalogue lists them. A scan that failed in another way is not here.
        var refused: [String] = []
        /// The scanned groups with nothing a tick takes, in the catalogue's order, each with why. A group no category of which has a
        /// result (a folder's scan reads build output only) was not looked at and is not here.
        var empty: [SmartCleanEmptyCard] = []

        /// SL4a, HC35–HC37: "Quit Visual Studio Code and Codex to scan Editors and AI & Automation."; nil when nothing was skipped.
        @MainActor func skippedLine(_ appName: OpenAppName) -> String? {
            guard !skipped.isEmpty else { return nil }
            return "Quit \(SmartCleanCards.list(skippedApps(appName))) to scan \(SmartCleanCards.list(skipped.flatMap(\.names)))."
        }

        /// The apps the line names, as it names them (UR-M3's Quit says them to VoiceOver).
        @MainActor func skippedApps(_ appName: OpenAppName) -> [String] { skipped.map { appName($0.app) } }

        static func == (lhs: Layout, rhs: Layout) -> Bool {
            lhs.cards == rhs.cards && lhs.selection == rhs.selection && lhs.familyBytes == rhs.familyBytes
                && lhs.skipped.elementsEqual(rhs.skipped) { $0.app == $1.app && $0.names == $1.names } && lhs.sum == rhs.sum && lhs.sumBytes == rhs.sumBytes
                && lhs.refused == rhs.refused && lhs.empty == rhs.empty
        }
    }

    @MainActor static func make(clean: CleanState, basis: CleanHeadroomBasis) -> Layout {
        let entries = clean.smartCards
        let scope = clean.smartScanSet
        let cardItems = groups(basis, entries)
        let (selection, selectedByGroup) = basis.selection(clean.selection, in: scope, groups: cardItems)
        let ticked = clean.selection
        var ranked: [(index: Int, card: SmartCleanCard)] = []
        var skipped: [(app: String, names: [String])] = []
        var refused: [String] = []
        var empty: [SmartCleanEmptyCard] = []
        let gone = clean.goneIDs
        let outcomes = clean.runOutcomes == nil && clean.alreadyRemovedIDs.isEmpty ? [:] : clean.itemOutcomes()
        let byID = Dictionary(clean.categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, entry) in entries.enumerated() {
            let ids = Set(entry.card.categoryIDs)
            let name = CleanCatalog.cardNames[entry.card.id] ?? entry.card.title
            let isInUse = entry.part == .recent
            // FG4: the figure is exactly what the card's ticks take, so a click never shows less than the card promised, `ownTicks` apart.
            let own = basis.ownClean(in: ids, part: entry.part)
            let pool = own.candidateIDs
            let (bytes, mark) = CleanCardsAdapter.amount(own.totals)
            guard !pool.isEmpty, bytes > 0 else {
                // Nobody works in a project: there is nothing to say, and Project Output says what the same categories could not read.
                if isInUse { continue }
                let found = entry.card.categoryIDs.compactMap { byID[$0] }
                // A group skipped because its app is open is also said under the cards (SL4a), where its Quit is. Every scanned group
                // with nothing to clean is listed with why (`empty`), a run that took everything the card held included (HC39).
                let held = found.lazy.compactMap { if case .appRunning(let app) = $0.status { app } else { nil } }.first
                if let app = held {
                    if let at = skipped.firstIndex(where: { $0.app == app }) { skipped[at].names.append(name) } else { skipped.append((app, [name])) }
                } else if isRefused(found) {
                    refused.append(name)
                }
                if let reason = emptyReason(found, heldBy: held, gone: gone) {
                    empty.append(SmartCleanEmptyCard(id: entry.card.id, name: name, reason: reason))
                }
                continue
            }
            let isUnclaimed = entry.card.categoryIDs.contains { id in
                byID[id]?.candidates.contains { pool.contains($0.id) && CleanState.isUnclaimed($0) } == true
            }
            // Every ticked item the card holds counts, a private-looking one ticked in Review too, so the mark matches the part the button adds.
            let on = (cardItems[entry.card.id] ?? pool).intersection(ticked)
            let state: SmartCleanCard.Mark = on.isEmpty ? .off : on.isSuperset(of: pool) ? .on : .mixed
            let clicked = basis.cardClick(in: ids, part: entry.part)
            let part = selectedByGroup[entry.card.id] ?? CleanScopeTotals()
            let (partBytes, partMark) = CleanCardsAdapter.amount(part)
            ranked.append((index, SmartCleanCard(id: entry.card.id, name: name, family: entry.family, categoryIDs: entry.card.categoryIDs,
                                                 available: CleanFigure(bytes: bytes, mark: mark), availableBytes: bytes,
                                                 selected: CleanFigure(bytes: partBytes, mark: partMark), selectedBytes: partBytes, mark: state,
                                                 isInUse: isInUse,
                                                 noBuild: entry.card.id == CleanCatalog.projectOutputID ? basis.noBuildRestores(in: ids, part: entry.part) : nil,
                                                 isUnclaimed: isUnclaimed,
                                                 click: clicked.isEmpty ? .nothing : clicked.isSubset(of: ticked) ? .done : .open)))
        }
        let cards = ranked.sorted {
            if $0.card.isInUse != $1.card.isInUse { return $1.card.isInUse }
            return $0.card.availableBytes != $1.card.availableBytes ? $0.card.availableBytes > $1.card.availableBytes : $0.index < $1.index
        }.map(\.card)
        var families: [CleanCatalog.Screen: UInt64] = [:]
        for entry in entries { families[entry.family, default: 0] += selectedByGroup[entry.card.id]?.bytes ?? 0 }
        let sum = SmartCleanButton.sum(whole: selection, byGroup: selectedByGroup)
        return Layout(cards: cards, selection: selection, familyBytes: families,
                      sum: CleanFigure(bytes: sum.bytes, mark: sum.mark), sumBytes: sum.bytes, skipped: skipped, refused: refused, empty: empty)
    }

    /// Why a group with nothing a tick takes is empty; nil when the scan has no result for any of its categories, so nothing can be
    /// said about it. `found`: the group's categories in the discovery; `gone`: what a run already removed.
    nonisolated static func emptyReason(_ found: [FfiCleanCategory], heldBy app: String?, gone: Set<String>) -> SmartCleanEmptyCard.Reason? {
        guard !found.isEmpty else { return nil }
        if let app { return .held(app: app) }
        if isRefused(found) { return .unread }
        if found.contains(where: { if case .failed = $0.status { true } else { false } }) { return .failed }
        let left = found.filter { category in category.candidates.contains { !gone.contains($0.id) } }
        if left.contains(where: { $0.needsAdmin || $0.desktopAction == .reportOnly(reason: .needsAdministrator) }) { return .needsAdministrator }
        // Core lists a folder macOS refused as an item of no size (the Trash, a browser's cache), so the group is not empty, only unread.
        let unread = found.contains { category in
            !category.unreadable.isEmpty || category.candidates.contains { $0.unreadableEntries > 0 && !gone.contains($0.id) }
        }
        // Said before "nothing to clean" too: what is there may be Kept while another app's data was left out.
        let leftOut = SandboxAndWebCaches.leftOut(found)
        if !left.isEmpty { return unread ? .unread : leftOut.isEmpty ? .nothingToClean : .leftOut(leftOut) }
        if found.contains(where: { !$0.candidates.isEmpty }) { return .cleaned }
        if needsAccess(found) { return .needsAccess }
        return leftOut.isEmpty ? .nothingFound : .leftOut(leftOut)
    }

    /// Core left a folder out because macOS keeps it private without Full Disk Access. It is refused, not unreadable, so what else the
    /// categories found keeps its exact figure.
    nonisolated static func needsAccess(_ categories: [FfiCleanCategory]) -> Bool {
        categories.contains { $0.refused.contains(where: \.needsAccess) }
    }

    /// UR-M4: a card whose categories found nothing, and one of them lists paths it could not read. Rust has no `denied` status: a refused
    /// folder is an unreadable path on a category that found nothing (`CleanScopeScan.noPermission`). The count includes errors other than
    /// a refusal, so the words say `left out`; a provider that swallows its own read error still reads as nothing found.
    nonisolated static func isRefused(_ categories: [FfiCleanCategory]) -> Bool {
        categories.contains { $0.status == .found && $0.candidates.isEmpty && !$0.unreadable.isEmpty }
    }

    /// SL8, HC29: when a Clean takes Recent Projects' items, the projects it names, largest first: "app, kit and 3 more rebuild on their
    /// next install or build." A project is the folder holding the build output. One that loses a folder no build gives
    /// back, or not as it was, is not named.
    @MainActor static func rebuildNote(for removal: CleanRemoval, basis: CleanHeadroomBasis, categories: [FfiCleanCategory]) -> String? {
        let recent = basis.members(of: Set(CleanCatalog.recentProjects.categoryIDs), part: .recent).intersection(removal.candidateIDs)
        guard !recent.isEmpty else { return nil }
        // Project Output may take another folder of the same project.
        let taken = categories.flatMap(\.candidates).filter { removal.candidateIDs.contains($0.id) }
        let lost = taken.filter { CleanState.comesBackChanged($0) || CleanState.isVirtualenv($0) }
        let changed = Set(lost.map { projectFolder(of: $0.path) })
        var bytes: [URL: UInt64] = [:]
        for item in taken where recent.contains(item.id) && !changed.contains(projectFolder(of: item.path)) {
            bytes[projectFolder(of: item.path), default: 0] += item.sizeBytes
        }
        guard !bytes.isEmpty else { return nil }
        return "\(listed(bytes)) \(bytes.count == 1 ? "rebuilds on its" : "rebuild on their") next install or build."
    }

    /// The projects a confirmation names, by their folders, largest first: "app, kit, web and 3 more". Two of one name are told apart by
    /// the folder each is in: "work/app and old/app". `withFolder`: the ones that always say it.
    nonisolated static func listed(_ bytes: [URL: UInt64], withFolder: Set<URL> = []) -> String {
        let folders = bytes.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.path < $1.key.path }.map(\.key)
        let end = { (folder: URL, depth: Int) in folder.pathComponents.filter { $0 != "/" }.suffix(depth).joined(separator: "/") }
        var names = folders.map { end($0, withFolder.contains($0) ? 2 : 1) }
        for depth in 2 ... max(2, folders.map(\.pathComponents.count).max() ?? 2) {
            let shared = Dictionary(grouping: names, by: { $0 }).filter { $0.value.count > 1 }
            if shared.isEmpty { break }
            for (index, folder) in folders.enumerated() where shared[names[index]] != nil { names[index] = end(folder, depth) }
        }
        return names.count > namedProjects ? names.prefix(namedProjects).joined(separator: ", ") + " and \(names.count - namedProjects) more" : list(names)
    }

    /// The project a build output folder belongs to: the folder holding it, the one above `target` when core offers a Rust target's
    /// children because its `deploy/` holds a program keypair (CE-A2), or the one above `vendor` for Bundler's `vendor/bundle`.
    nonisolated static func projectFolder(of path: String) -> URL {
        let folder = URL(fileURLWithPath: path), holder = folder.deletingLastPathComponent()
        let isInside = holder.lastPathComponent == "target" || (holder.lastPathComponent == "vendor" && folder.lastPathComponent == "bundle")
        return isInside ? holder.deletingLastPathComponent() : holder
    }

    nonisolated static func projectName(of path: String) -> String { projectFolder(of: path).lastPathComponent }

    /// What the round button's Clean confirms (HC27, SL8): its items, the figure the button shows (the selected cards added up, HC32) and
    /// the projects Recent Projects takes.
    @MainActor static func confirmationScope(name: String, removal: CleanRemoval, clean: CleanState) -> CleanControlScope {
        let basis = clean.cachedHeadroomBasis
        let layout = make(clean: clean, basis: basis)
        var scope = CleanControlScope(name: name, removal: removal)
        scope.shown = .init(bytes: layout.sumBytes, mark: layout.sum.mark)
        scope.note = rebuildNote(for: removal, basis: basis, categories: clean.categories)
        return scope
    }

    /// "A", "A and B", "A, B and C".
    static func list(_ names: [String]) -> String {
        names.dropLast().joined(separator: ", ") + (names.count > 1 ? " and " : "") + (names.last ?? "")
    }

    /// How many projects the confirmation names before "and N more".
    static let namedProjects = 3

    /// Every Smart Clean card's items by card ID: how one whole-selection pass is split per card.
    @MainActor static func groups(_ basis: CleanHeadroomBasis, _ entries: [CleanCatalog.SmartEntry]) -> [String: Set<String>] {
        Dictionary(uniqueKeysWithValues: entries.map { ($0.card.id, basis.members(of: Set($0.card.categoryIDs), part: $0.part)) })
    }
}

extension SmartCleanCards {
    /// Owner, 2026-11-06: cards at least about 180 pt wide, never more than five to a row, stretched to fill their column.
    static let minimumWidth = 180.0
    static let maximumColumns = 5
    static let gap = Double(Theme.Space.cluster)

    static func columns(width: Double) -> Int {
        min(maximumColumns, max(1, Int((width + gap) / (minimumWidth + gap))))
    }
}

extension CleanState {
    /// SL6, FG4: a click (or Space) on a card. Anything of the card selected clears all of its items; otherwise it selects what the card's
    /// figure counts: its `ownClean`, never private-looking items, Kept paths or report-only categories, and the build output of projects
    /// in use only on Recent Projects. Build output that asks for a tick of its own stays out (`cardClick`).
    func toggle(card id: String) {
        guard let entry = smartCards.first(where: { $0.card.id == id }) else { return }
        let ids = Set(entry.card.categoryIDs)
        let basis = cachedHeadroomBasis
        let members = basis.members(of: ids, part: entry.part)
        setTicks(of: members, to: members.isDisjoint(with: selection) ? basis.cardClick(in: ids, part: entry.part) : [])
    }

    /// Select all on one card: it ends with exactly what its click ticks, and what asks for a tick of its own stays as the user left it.
    func fill(card id: String) {
        guard let entry = smartCards.first(where: { $0.card.id == id }) else { return }
        let ids = Set(entry.card.categoryIDs)
        let basis = cachedHeadroomBasis
        setTicks(of: basis.members(of: ids, part: entry.part).subtracting(basis.ownTicks(in: ids)), to: basis.cardClick(in: ids, part: entry.part))
    }
}
