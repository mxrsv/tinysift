import Foundation
import TinyEngine

// Smart Clean's cards (SL3–SL7, AC-H8). Logic only: no SwiftUI, no disk reads. A card is
// a catalogue group; selecting it is `CleanState.selection`, the one selection store, grouped by card. Every figure the cards, the
// round button, the reading and the ring show comes from one unique-path pass over that selection (`CleanHeadroomBasis.selection`).
//
// Public API
//   CleanCatalog.cardNames / startsSelected     the cards' short names (the spec's table, as the mock shows them), SL6's start set
//   SmartCleanCard                               one card: family, figure, the selected part, its mark (on, off, mixed)
//   SmartCleanCards.make(clean:basis:)           the cards with something found, largest first, and the groups an open app held back
//   CleanState.toggle(card:)                     a click on a card: select what its figure counts, or clear all of its items (FG4)

extension CleanCatalog {
    /// The names a Smart Clean card shows (the spec's group table, shortened as the approved mock shows them). The card screens keep
    /// `Card.title` until the cut-over removes them.
    static let cardNames: [String: String] = [
        "user-caches": "App Caches", "browser-caches": "Browser Caches", "chat": "Chat & Streaming", "logs": "Logs & Crash Reports",
        "font-quicklook-caches": "Font & Quick Look", "adv": "Gatekeeper History",
        "pkg": "Package Caches", "out": "Project Output", "recent": "Recent Projects", "ed": "Editors", "xc": "Xcode & Simulators", "models": "AI Models",
        "ai": "AI & Automation", "tools": "Old Toolchains",
        "android-sdk": "Android SDK", "xcode-previews": "Xcode Previews", "homebrew": "Homebrew", "docker": "Docker",
        "downloads-old": "Old Downloads", "screenshots-old": "Old Screenshots", "mail-attachments": "Mail Attachments",
        "browser-offline-data": "Offline Site Data", "agent-transcripts": "Agent Transcripts", "installers": "Updates & Installers", "trash": "Trash",
    ]

    /// What a scan selects in a category it had no earlier result for (SL6, HC13): the kinds that rebuild themselves (CS1), and Project
    /// Output, whose idle projects only `CleanState.preselected` lets through, so that card starts partial.
    static let startsSelected: Set<String> = tickedAhead.union(["node-modules", "rust-targets", "build-folders", "python-caches"])

    /// Rebuilt categories a full scan (the release screen's Scan this Mac) still never ticks (HC13): Docker's prunes are the user's
    /// choice. A scan of IDs follows `startsSelected`, which leaves them out already.
    static let neverStartSelected: Set<String> = ["docker"]

    /// The candidate IDs of `neverStartSelected` in `found`.
    static func startsUnselected(_ found: FfiDiscovery) -> Set<String> {
        Set(found.categories.filter { neverStartSelected.contains($0.id) }.flatMap(\.candidates).map(\.id))
    }

    /// HC29: the build output of projects in use leaves Project Output for its own card, over the same categories. Its caption names no
    /// number: the window is the days of the scan (CA1), and nothing draws this caption today.
    static let recentProjects = Card(id: "recent", title: "Recent Projects", pill: "Review first", tone: .warn,
                                     caption: "Build output of projects you are working on",
                                     categoryIDs: ["node-modules", "rust-targets", "build-folders"], isGroup: true)

    /// Every Smart Clean card with its family and the build output it holds, in catalogue order: Recent Projects follows Project Output.
    /// While the Projects page is on (`ProjectsPageSwitch`, spec D9) Project Output and Recent Projects are gone, and Xcode & Simulators
    /// no longer holds the build files of one project (`xcode-derived`): the page owns them, so no cleanup is offered twice.
    /// A folder's Smart Clean keeps them all (`CleanState.smartCards`): the page lists the whole home only.
    static var smartCards: [SmartEntry] { smartCards(projectsOn: ProjectsPageSwitch.isOn) }

    typealias SmartEntry = (card: Card, family: Screen, part: CleanBuildOutputPart)

    static func smartCards(projectsOn: Bool) -> [SmartEntry] {
        Screen.allCases.flatMap { screen in
            (cards[screen] ?? []).flatMap { card -> [SmartEntry] in
                if card.id == "out" { return projectsOn ? [] : [(card, screen, .idle), (recentProjects, screen, .recent)] }
                if projectsOn, card.categoryIDs.contains("xcode-derived") {
                    let kept = Card(id: card.id, title: card.title, pill: card.pill, tone: card.tone, caption: card.caption,
                                    categoryIDs: card.categoryIDs.filter { $0 != "xcode-derived" }, isGroup: card.isGroup)
                    return [(kept, screen, .idle)]
                }
                return [(card, screen, CleanBuildOutputPart.idle)]
            }
        }
    }

    /// The categories Smart Clean scans and sums: every one the card screens offer, less the Projects page's while it is on.
    static var smartCleanIDs: [String] { smartCleanIDs(projectsOn: ProjectsPageSwitch.isOn) }

    static func smartCleanIDs(projectsOn: Bool) -> [String] {
        projectsOn ? offeredIDs.filter { !ProjectsPageSwitch.categoryIDs.contains($0) } : offeredIDs
    }
}

struct SmartCleanCard: Equatable, Identifiable {
    enum Mark: Equatable { case on, off, mixed }

    /// The catalogue group's ID.
    let id: String
    let name: String
    let family: CleanCatalog.Screen
    let categoryIDs: [String]
    /// What a click on the card selects (y, FG4): its `ownClean`, each path once, nothing Kept, private-looking or already gone.
    let available: CleanFigure
    let availableBytes: UInt64
    /// The part of the round button's scope inside this card (x), from the same pass as the button.
    let selected: CleanFigure
    let selectedBytes: UInt64
    let mark: Mark

    var isSelected: Bool { mark != .off }
    /// "3.10 GB" when the whole card or none of it is selected; the partial card reads "3.10 GB of 9.30 GB" (SL5).
    var shown: CleanFigure { mark == .mixed || selectedBytes > availableBytes ? selected : available }
    var figure: String { shown.text }
    var of: String? { mark == .mixed ? "of \(available.text)" : nil }

    /// VoiceOver's value for the checkbox, the words `CleanCheckbox` uses (SL6: a checkbox with a mixed state).
    var accessibilityValue: String {
        switch mark {
        case .on: "ticked"
        case .mixed: "partly ticked"
        case .off: "not ticked"
        }
    }

    var accessibilityLabel: String {
        if mark == .mixed { return "\(name), \(selected.spoken) of \(available.spoken)" }
        return "\(name), \(selectedBytes > availableBytes ? selected.spoken : available.spoken)"
    }
}

enum SmartCleanCards {
    struct Layout: Equatable {
        /// Cards with something found, largest first; the catalogue's order breaks a tie, so nothing moves when the selection changes.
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
                && lhs.refused == rhs.refused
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
        let outcomes = clean.runOutcomes == nil && clean.alreadyRemovedIDs.isEmpty ? [:] : clean.itemOutcomes()
        let byID = Dictionary(clean.categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, entry) in entries.enumerated() {
            let ids = Set(entry.card.categoryIDs)
            let name = CleanCatalog.cardNames[entry.card.id] ?? entry.card.title
            // FG4: the figure is exactly what a click selects, so a click never shows less than the card promised.
            let click = basis.ownClean(in: ids, part: entry.part)
            let pool = click.candidateIDs
            let (bytes, mark) = CleanCardsAdapter.amount(click.totals)
            guard !pool.isEmpty, bytes > 0 else {
                let found = entry.card.categoryIDs.compactMap { byID[$0] }
                // A run that took everything the card held leaves nothing to show: the card goes (HC39).
                // A group skipped because its app is open is said under the cards (SL4a); one with nothing found is not drawn (HC34).
                if let app = found.lazy.compactMap({ if case .appRunning(let app) = $0.status { app } else { nil } }).first {
                    if let at = skipped.firstIndex(where: { $0.app == app }) { skipped[at].names.append(name) } else { skipped.append((app, [name])) }
                } else if isRefused(found) {
                    refused.append(name)
                }
                continue
            }
            // Every ticked item the card holds counts, a private-looking one ticked in Review too, so the mark matches the part the button adds.
            let on = (cardItems[entry.card.id] ?? pool).intersection(ticked)
            let state: SmartCleanCard.Mark = on.isEmpty ? .off : on.isSuperset(of: pool) ? .on : .mixed
            let part = selectedByGroup[entry.card.id] ?? CleanScopeTotals()
            let (partBytes, partMark) = CleanCardsAdapter.amount(part)
            ranked.append((index, SmartCleanCard(id: entry.card.id, name: name, family: entry.family, categoryIDs: entry.card.categoryIDs,
                                                 available: CleanFigure(bytes: bytes, mark: mark), availableBytes: bytes,
                                                 selected: CleanFigure(bytes: partBytes, mark: partMark), selectedBytes: partBytes, mark: state)))
        }
        let cards = ranked.sorted { $0.card.availableBytes != $1.card.availableBytes ? $0.card.availableBytes > $1.card.availableBytes : $0.index < $1.index }
            .map(\.card)
        var families: [CleanCatalog.Screen: UInt64] = [:]
        for entry in entries { families[entry.family, default: 0] += selectedByGroup[entry.card.id]?.bytes ?? 0 }
        let sum = SmartCleanButton.sum(whole: selection, byGroup: selectedByGroup)
        return Layout(cards: cards, selection: selection, familyBytes: families,
                      sum: CleanFigure(bytes: sum.bytes, mark: sum.mark), sumBytes: sum.bytes, skipped: skipped, refused: refused)
    }

    /// UR-M4: a card whose categories found nothing, and one of them lists paths it could not read. Rust has no `denied` status: a refused
    /// folder is an unreadable path on a category that found nothing (`CleanScopeScan.noPermission`). The count includes errors other than
    /// a refusal, so the words say `left out`; a provider that swallows its own read error still reads as nothing found.
    nonisolated static func isRefused(_ categories: [FfiCleanCategory]) -> Bool {
        categories.contains { $0.status == .found && $0.candidates.isEmpty && !$0.unreadable.isEmpty }
    }

    /// SL8, HC29: when a Clean takes Recent Projects' items, the projects it names, largest first: "app, kit and 3 more rebuild on their
    /// next install or build." A project is the folder holding the build output.
    @MainActor static func rebuildNote(for removal: CleanRemoval, basis: CleanHeadroomBasis, categories: [FfiCleanCategory]) -> String? {
        let recent = basis.members(of: Set(CleanCatalog.recentProjects.categoryIDs), part: .recent).intersection(removal.candidateIDs)
        guard !recent.isEmpty else { return nil }
        var bytes: [String: UInt64] = [:]
        for item in categories.flatMap(\.candidates) where recent.contains(item.id) {
            bytes[projectName(of: item.path), default: 0] += item.sizeBytes
        }
        let names = bytes.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        let listed = names.count > rebuildNoteNames
            ? names.prefix(rebuildNoteNames).joined(separator: ", ") + " and \(names.count - rebuildNoteNames) more"
            : list(names)
        return "\(listed) \(names.count == 1 ? "rebuilds on its" : "rebuild on their") next install or build."
    }

    /// The project a build output folder belongs to: the folder holding it, or the one above `target` when core offers a Rust target's
    /// children because its `deploy/` holds a program keypair (CE-A2).
    nonisolated static func projectName(of path: String) -> String {
        let holder = URL(fileURLWithPath: path).deletingLastPathComponent()
        return holder.lastPathComponent == "target" ? holder.deletingLastPathComponent().lastPathComponent : holder.lastPathComponent
    }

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
    static let rebuildNoteNames = 3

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
    /// in use only on Recent Projects.
    func toggle(card id: String) {
        guard let entry = smartCards.first(where: { $0.card.id == id }) else { return }
        let ids = Set(entry.card.categoryIDs)
        let basis = cachedHeadroomBasis
        let members = basis.members(of: ids, part: entry.part)
        setTicks(of: members, to: members.isDisjoint(with: selection) ? basis.ownClean(in: ids, part: entry.part).candidateIDs : [])
    }
}
