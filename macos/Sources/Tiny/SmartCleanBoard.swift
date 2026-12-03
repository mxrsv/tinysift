import Foundation
import TinyEngine

// Smart Clean's board (R1, R2, R5, D12): four cards grouped by what removing them does. Logic
// only: no SwiftUI, no disk reads. It adds no rule of its own: a group's items are `CleanHeadroomBasis.ownClean(in:part:)` (FG4), the
// selection is `CleanState.selection`, and every figure comes from `CleanHeadroomBasis.selection`, the pass the round button reads.
//
// Public API
//   SmartCleanBoard.cards                    the one table: each card's groups, each group's categories and part (R1)
//   SmartCleanBoard.reportOnly               the categories on no card's figure (MN1)
//   SmartCleanBoard.make(clean:basis:)       the cards with something found, their groups ranked, the ticked sum (R2, R8)
//   CleanState.toggle(board:)                a click on a card's tick or name: off or partly picked → pick all; on → clear (R5, D11)
//   SmartCleanBoard.reviewID(_:) / card(ofReview:)   the Review column's ID of a card's own panel (R6)
//   SmartCleanBoard.tickedGroups(clean:basis:)  the groups `Review Selected…` lists: any item of theirs ticked (R7)
//   SmartCleanBoard.rule(_:)                    the first line of a card's Review box: its selection rule in words (D13)
//   SmartCleanBoardConfirmation                 the ConfirmDialog's short list: a row per ticked card, the irreversible first (R9, D14)
//   SmartCleanScheduleMenu.items(...)           Scan automatically's toolbar menu: the choices, the current one checked, next and last (R13)

enum SmartCleanBoard {
    enum CardID: String, CaseIterable, Sendable {
        case caches, developer, yourFiles, trash
    }

    /// One group of a card: categories and the part of them it holds (HC29's idle or recent build output, or the safe items of a `CleanCatalog.ticksSafeItemsOnly` category).
    struct Group: Equatable, Sendable {
        let id: String
        let name: String
        let categoryIDs: Set<String>
        var part: CleanBuildOutputPart = .idle
    }

    struct Card: Equatable, Sendable {
        let id: CardID
        let name: String
        let groups: [Group]

        var categoryIDs: Set<String> { groups.reduce(into: []) { $0.formUnion($1.categoryIDs) } }
    }

    private static func group(_ id: String, _ name: String, _ ids: [String], _ part: CleanBuildOutputPart = .idle) -> Group {
        Group(id: id, name: name, categoryIDs: Set(ids), part: part)
    }

    /// R1: every Smart Clean category, and each part of a split one, on exactly one card. `SmartCleanBoardTests` holds it to the catalogue.
    static let cards: [Card] = [
        Card(id: .caches, name: "Caches & build files", groups: [
            group("pkg", "Package caches", ["cargo", "npm", "pnpm", "yarn", "uv", "bun-cache", "pip-cache", "go-cache", "gradle-maven",
                                            "conda-cache", "dev-tool-caches"]),
            group("xcode-build", "Xcode & Simulators", ["xcode-derived", "xcode-caches", "ios-simulators", "simulator-devices"]),
            group("app", "App caches", ["user-caches", "electron-app-caches"]),
            group("out", "Project output", ["node-modules", "rust-targets", "build-folders", "python-caches"]),
            group("xcode-previews", "Xcode previews", ["xcode-previews"]),
            group("browser", "Browser caches", ["browser-caches", "browser-profiles"]),
            group("homebrew", "Homebrew", ["homebrew"]),
            group("editors", "Editors", ["vscode", "jetbrains"]),
            group("chat", "Chat & Streaming", ["chat-caches", "streaming-caches"]),
            group("logs", "Logs & Crash Reports", ["user-logs", "crash-reports", "agent-logs"]),
            group("font", "Font & Quick Look", ["font-quicklook-caches"]),
            group("test-browsers", "Test browsers", ["puppeteer"]),
            group("agent-versions", "Agent versions", ["agent-releases"], .safe),
            group("runtimes-unused", "Unused simulator systems", ["simulator-runtimes"], .safe),
        ]),
        Card(id: .developer, name: "Developer data", groups: [
            group("models", "AI models", ["huggingface", "lmstudio-models"]),
            group("recent", "Recent projects", ["node-modules", "rust-targets", "build-folders"], .recent),
            group("docker", "Docker", ["docker"]),
            group("device-support", "Device support", ["xcode-devicesupport"]),
            group("archives", "Xcode archives", ["xcode-archives"]),
            group("runtimes", "Simulator systems", ["simulator-runtimes"], .review),
            group("codex", "Codex leftovers", ["codex-runtimes", "codex-releases"]),
            group("agent-old", "Old agent versions", ["agent-releases"], .review),
            group("toolchains", "Old toolchains", ["nvm-versions", "rustup-toolchains"]),
            group("android", "Android SDK", ["android-sdk"]),
        ]),
        Card(id: .yourFiles, name: "Your files", groups: [
            group("downloads", "Old downloads", ["downloads-old"]),
            group("installers", "Updates & Installers", ["device-updates", "macos-installers"]),
            group("transcripts", "Agent transcripts", ["agent-transcripts"]),
            group("mail", "Mail attachments", ["mail-attachments"]),
            group("screenshots", "Old screenshots", ["screenshots-old"]),
            group("offline", "Offline site data", ["browser-offline-data"]),
            group("gatekeeper", "Gatekeeper history", ["quarantine"]),
        ]),
        Card(id: .trash, name: "Trash", groups: [group("trash", "Trash", ["trash"])]),
    ]

    /// MN1: found and reported, never on a card's figure, the selection or Clean (`SmartCleanManual` tells them).
    static let reportOnly: Set<String> = ["ollama-models", "system-simulator-caches", "simulator-runtime-images"]

    /// The categories split into parts across groups, and the parts that cover each.
    static let splitParts: [String: Set<CleanBuildOutputPart>] = [
        "node-modules": [.idle, .recent], "rust-targets": [.idle, .recent], "build-folders": [.idle, .recent], "agent-releases": [.safe, .review],
        "simulator-runtimes": [.safe, .review],
    ]

    static func card(_ id: CardID) -> Card { cards.first { $0.id == id }! }
}

/// One drawn card: its figures from one pass, its mark, its groups ranked largest first.
struct SmartCleanBoardCard: Equatable, Identifiable {
    struct GroupRow: Equatable, Identifiable {
        let id: String
        let name: String
        /// What the group's tick takes that the scan measured; a prune's part is `pruneBytes` (D12).
        let bytes: UInt64
        let pruneBytes: UInt64
    }

    let id: SmartCleanBoard.CardID
    let name: String
    /// The measured part of what a click on the card takes (R2): never a prune's upper bound.
    let bytes: UInt64
    /// The prunes inside, at most (`+ Docker up to 5,60 GB`).
    let pruneBytes: UInt64
    let isFloor: Bool
    /// The ticked part, measured and prune.
    let selectedBytes: UInt64
    let selectedPruneBytes: UInt64
    let mark: SmartCleanCard.Mark
    let groups: [GroupRow]
    /// Every item a click takes.
    let pool: Set<String>
}

extension SmartCleanBoard {
    struct Layout: Equatable {
        /// Cards with something found, in slot order (never reordered by a tick or a size).
        let cards: [SmartCleanBoardCard]
        /// What Clean takes: the ticked items, each path once, under the consent rule.
        let selection: CleanRemoval
        /// HC32: Clean's figure, measured, and the prunes apart (`Clean up to …`, D12): the whole selection in one pass, so an item ticked
        /// outside every drawn card (ticked on another Clean screen, a card whose click takes nothing) is counted as Clean takes it.
        let sumBytes: UInt64
        let sumPruneBytes: UInt64
        /// Part of what is ticked could not be read: the sum is a floor, as a card's lead is (`+`).
        var sumIsFloor = false
        /// The prune groups the selection takes, by name: what Clean's tooltip names, never a group left unticked.
        var selectedPruneNames: [String] = []

        /// The one mark Clean's figure carries, on the button, the dialog's title and the run's `of` (R8, D15): `+` when part could not be
        /// read or a ticked card holds a prune, whose own tool may free more than the measured sum; never `up to` or `about`.
        var sumMark: CleanSizeMark { CleanSizeMark(unreadable: sumIsFloor || sumPruneBytes > 0, upperBound: false) }
        /// Clean's figure with its mark: the measured sum only, the prunes said apart by `pruneLine` (D15); nil when nothing is ticked.
        var sumFigure: String? {
            shownBytes > 0 ? CleanFigure.amount(shownBytes, mark: shownMark) : nil
        }
        /// What Clean, the sidebar, the dialog's title and the run's `of` show: the measured sum with its mark, or, when only prunes are
        /// ticked, the prunes' own bound (`up to 5,60 GB`), never `0 KB+`.
        var shownBytes: UInt64 { sumBytes > 0 ? sumBytes : sumPruneBytes }
        var shownMark: CleanSizeMark { sumBytes > 0 ? sumMark : CleanSizeMark(unreadable: sumIsFloor, upperBound: true) }
        /// What the `+` holds when a ticked card has a prune, hung under Clean (D15): `+ Docker up to 5,60 GB`; nil without one.
        var pruneLine: String? {
            guard sumPruneBytes > 0 else { return nil }
            let names = selectedPruneNames
            return "+ \(names.isEmpty ? "Prunes" : SmartCleanCards.list(names)) up to \(CleanCopy.bytes(sumPruneBytes))"
        }
    }

    /// Every group's items by group ID: what one selection pass splits into.
    @MainActor static func groupItems(_ basis: CleanHeadroomBasis) -> [String: Set<String>] {
        var items: [String: Set<String>] = [:]
        for card in cards {
            for group in card.groups { items[group.id] = basis.ownClean(in: group.categoryIDs, part: group.part).candidateIDs }
        }
        return items
    }

    /// Every card's items: the union of its groups'.
    @MainActor static func pool(of id: CardID, basis: CleanHeadroomBasis) -> Set<String> {
        card(id).groups.reduce(into: Set<String>()) { $0.formUnion(basis.ownClean(in: $1.categoryIDs, part: $1.part).candidateIDs) }
    }

    /// Every item a card holds, whatever a click takes of it: what clearing the card unticks.
    @MainActor static func members(of id: CardID, basis: CleanHeadroomBasis) -> Set<String> {
        card(id).groups.reduce(into: Set<String>()) { $0.formUnion(basis.members(of: $1.categoryIDs, part: $1.part)) }
    }

    @MainActor static func make(clean: CleanState, basis: CleanHeadroomBasis) -> Layout {
        let scope = SmartCleanPlaces.scanSet
        let groupItems = groupItems(basis)
        var cardMembers: [String: Set<String>] = [:]
        for card in cards { cardMembers[card.id.rawValue] = members(of: card.id, basis: basis) }
        let (selection, selectedByCard) = basis.selection(clean.selection, in: scope, groups: cardMembers)
        var drawn: [SmartCleanBoardCard] = []
        for card in cards {
            let pool = card.groups.reduce(into: Set<String>()) { $0.formUnion(groupItems[$1.id] ?? []) }
            guard !pool.isEmpty else { continue }
            // One pass over the card's own items: what a click selects, each path once (FG4).
            let (own, byGroup) = basis.selection(pool, in: scope, groups: Dictionary(uniqueKeysWithValues: card.groups.map { ($0.id, groupItems[$0.id] ?? []) }))
            let totals = own.totals
            guard totals.bytes > 0 || totals.pruneBytes > 0 else { continue }
            let rows = card.groups.compactMap { group -> SmartCleanBoardCard.GroupRow? in
                guard let part = byGroup[group.id], part.bytes > 0 || part.pruneBytes > 0 else { return nil }
                return SmartCleanBoardCard.GroupRow(id: group.id, name: group.name, bytes: part.bytes, pruneBytes: part.pruneBytes)
            }
            .sorted { ($0.bytes + $0.pruneBytes, $1.name) > ($1.bytes + $1.pruneBytes, $0.name) }
            let ticked = (cardMembers[card.id.rawValue] ?? pool).intersection(clean.selection)
            let mark: SmartCleanCard.Mark = ticked.isEmpty ? .off : ticked.isSuperset(of: pool) ? .on : .mixed
            let part = selectedByCard[card.id.rawValue] ?? CleanScopeTotals()
            drawn.append(SmartCleanBoardCard(id: card.id, name: card.name, bytes: totals.bytes, pruneBytes: totals.pruneBytes,
                                             isFloor: totals.isFloor, selectedBytes: part.bytes, selectedPruneBytes: part.pruneBytes,
                                             mark: mark, groups: rows, pool: pool))
        }
        let totals = selection.totals
        // The ticked prunes group by group, so the tooltip names only what Clean runs.
        let prunes = totals.pruneBytes > 0 ? basis.selection(clean.selection, in: scope, groups: groupItems).1 : [:]
        let pruneNames = cards.flatMap(\.groups).filter { (prunes[$0.id]?.pruneBytes ?? 0) > 0 }.map(\.name)
        return Layout(cards: drawn, selection: selection, sumBytes: totals.bytes, sumPruneBytes: totals.pruneBytes,
                      sumIsFloor: totals.isFloor || drawn.contains { $0.isFloor && $0.mark != .off }, selectedPruneNames: pruneNames)
    }
}

extension CleanState {
    /// R5, D11, D12: a click on a board card's tick or name. A card with nothing or part of it picked picks what its figure counts (a dash
    /// picks all, as a macOS mixed checkbox); a fully picked card clears every item it holds.
    /// Picking adds the card's figure to what is ticked and keeps the rest: an item outside the click (private-looking, in use) the person
    /// ticked in Review stays ticked.
    func toggle(board id: SmartCleanBoard.CardID) {
        let basis = cachedHeadroomBasis
        let pool = SmartCleanBoard.pool(of: id, basis: basis)
        let members = SmartCleanBoard.members(of: id, basis: basis)
        if !pool.isEmpty && selection.isSuperset(of: pool) {
            setTicks(of: members.union(pool), to: [])
        } else {
            setTicks(of: pool, to: pool)
        }
    }
}

extension SmartCleanBoard {
    /// The Review column's ID of a card's own panel (R6): it never names a catalogue group, so today's table marks no row for it.
    static func reviewID(_ id: CardID) -> String { "board:\(id.rawValue)" }

    static func card(ofReview id: String) -> CardID? {
        guard id.hasPrefix("board:") else { return nil }
        return CardID(rawValue: String(id.dropFirst("board:".count)))
    }

    /// R7: the groups `Review Selected…` lists, in slot order: those with any item ticked.
    @MainActor static func tickedGroups(clean: CleanState, basis: CleanHeadroomBasis) -> [String] {
        cards.flatMap(\.groups).filter { !basis.members(of: $0.categoryIDs, part: $0.part).isDisjoint(with: clean.selection) }.map(\.id)
    }

    /// The report-only categories (MN1) a card's Review shows as sections without ticks, never counted (AM6: Ollama beside AI models).
    static let reportOnlyCard: [String: CardID] = [
        "ollama-models": .developer, "simulator-runtime-images": .developer, "system-simulator-caches": .caches,
    ]

    /// D13: the first line of a card's Review box, its selection rule in words.
    static func rule(_ id: CardID) -> String {
        switch id {
        case .caches: "Everything here rebuilds itself or downloads again, so it starts ticked."
        case .developer: "Nothing here is ticked ahead: tools and data you set up yourself. Tick what you no longer need."
        case .yourFiles: "Nothing here is ticked ahead: these are your files. Tick what you want to move."
        case .trash: "Emptying the Trash deletes everything in it for good."
        }
    }

    /// A card's SF Symbol (Caches draws `BroomGlyph` in its place), on the card and on its row in Clean's confirmation.
    static func symbol(_ id: CardID) -> String {
        switch id {
        case .caches: "paintbrush"
        case .developer: "shippingbox"
        case .yourFiles: "folder"
        case .trash: "trash"
        }
    }

    /// The Clean family whose tone marks a card's Review panel.
    static func family(_ id: CardID) -> CleanCatalog.Screen {
        switch id {
        case .caches: .cachesLogs
        case .developer: .developer
        case .yourFiles, .trash: .filesTrash
        }
    }
}

// MARK: Confirmation (R9, D12, D14)

/// What the ConfirmDialog says when Clean is pressed on the board, in its short list form (D14): one row per ticked card with what
/// removing it does in a few words and its figure. The row that cannot be undone first (the Trash emptied for good), then Developer data,
/// each prune by its own tool, what moves to the Trash, and last the caches apps and tools make again; one quiet line when the Trash is
/// emptied. Group and project names stay in Review Selected…. Pure over `Pick`s, so a test reads the rows without a dialog.
enum SmartCleanBoardConfirmation {
    struct Prune: Equatable {
        let name: String
        let bytes: UInt64
    }

    /// A ticked card: its measured part split by where it goes, its ticked groups largest first, its prunes.
    struct Pick: Equatable {
        let card: SmartCleanBoard.CardID
        let name: String
        var deleted: UInt64 = 0
        var toTrash: UInt64 = 0
        var requested: UInt64 = 0
        var groups: [String] = []
        var prunes: [Prune] = []

        var measured: UInt64 { deleted + toTrash + requested }
    }

    /// One row of the dialog: the card whose symbol and tone it draws (a prune row draws its card's), its name, its consequence and its
    /// figure.
    struct Row: Equatable {
        let card: SmartCleanBoard.CardID
        let name: String
        let consequence: String
        let figure: String
        var cannotBeUndone = false
    }

    /// The dialog's list: its rows and the one quiet line under them.
    struct List: Equatable {
        let rows: [Row]
        var note: String?

        /// The rows as one text, for VoiceOver and the scene's log.
        var text: String {
            (rows.map { "\($0.name) · \($0.consequence) · \($0.figure)" } + [note].compactMap { $0 }).joined(separator: "\n")
        }
    }

    static let cannotBeUndone = "Can’t be undone"
    static let someToTrash = "Some to the Trash"
    static let deletedForGood = "Deleted for good"
    static let ownTool = "Its own tool decides"
    static let movesToTrash = "Moves to the Trash"
    /// A simulator runtime has no Trash route: macOS removes it for good, freeing its space later, so it is never called deleted.
    static let removedForGood = "Removed for good"
    static let rebuild = "Rebuild themselves"
    static let rebuildToTrash = "Rebuild, to the Trash"
    static let rebuildSomeToTrash = "Rebuild, some to the Trash"
    /// A Safe simulator runtime sits on Caches (`ticksSafeItemsOnly`), but it comes back only when downloaded again in Xcode
    /// (`CleanCatalog.comeBackOnlyByHand`): its bytes are `requested`, and the row never says they all rebuild themselves.
    static let rebuildRuntimesByHand = "Rebuild, runtimes by hand"
    static let rebuildSomeToTrashRuntimesByHand = "Rebuild, some to the Trash, runtimes by hand"
    static let trashReach = "Also empties the Trash on your other disks, and anything added meanwhile."

    static func list(_ picks: [Pick], emptiesTrash: Bool) -> List {
        var ranked: [(rank: Int, row: Row)] = []
        for pick in picks {
            let measured = pick.measured
            switch pick.card {
            case .trash:
                if measured > 0 { ranked.append((0, Row(card: .trash, name: pick.name, consequence: cannotBeUndone, figure: amount(measured), cannotBeUndone: true))) }
            case .developer:
                if measured > 0 { ranked.append((1, Row(card: .developer, name: pick.name, consequence: route(pick), figure: amount(measured)))) }
            case .yourFiles:
                // Updates and installers download again, so the permanent delete mode removes them for good: say so (code review).
                let consequence = route(pick)
                if measured > 0 { ranked.append((pick.deleted > 0 ? 1 : 3, Row(card: .yourFiles, name: pick.name, consequence: consequence, figure: amount(measured)))) }
            case .caches:
                // What goes to the Trash is said: with Settings' Trash switch on, or a cache no app claims, a cache is not freed now.
                let consequence =
                    pick.requested > 0
                    ? (pick.toTrash > 0 ? rebuildSomeToTrashRuntimesByHand : rebuildRuntimesByHand)
                    : pick.toTrash == 0 ? rebuild : pick.toTrash == measured ? rebuildToTrash : rebuildSomeToTrash
                if measured > 0 { ranked.append((4, Row(card: .caches, name: pick.name, consequence: consequence, figure: amount(measured)))) }
            }
            for prune in pick.prunes where prune.bytes > 0 {
                ranked.append((2, Row(card: pick.card, name: prune.name, consequence: ownTool, figure: "up to \(amount(prune.bytes))")))
            }
        }
        let rows = ranked.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element.row)
        return List(rows: rows, note: emptiesTrash ? trashReach : nil)
    }

    /// Where a Developer data or Your files row goes: the Trash, part of it, or nowhere it can be got back from. A requested runtime
    /// removal counts with what is deleted (code review of #121: Review simulator runtimes read "Moves to the Trash").
    private static func route(_ pick: Pick) -> String {
        if pick.deleted == 0 && pick.requested == 0 { return movesToTrash }
        if pick.toTrash > 0 { return someToTrash }
        return pick.requested > 0 ? removedForGood : deletedForGood
    }

    /// An amount that never wraps between its number and its unit.
    static func amount(_ bytes: UInt64) -> String { CleanCopy.bytes(bytes).replacingOccurrences(of: " ", with: "\u{00A0}") }

    /// The ticked cards as `Pick`s: each card's ticked items, split by where they go, its groups with a measured part ticked, largest
    /// first, and its ticked prunes. One pass over the whole selection (the pass Clean's figure reads), so a path two cards share counts
    /// once and the rows add up to the title.
    @MainActor static func picks(clean: CleanState, basis: CleanHeadroomBasis) -> [Pick] {
        var groups: [String: Set<String>] = [:]
        for card in SmartCleanBoard.cards {
            var whole = Set<String>()
            for group in card.groups {
                let items = basis.members(of: group.categoryIDs, part: group.part)
                groups[key(card.id, group.id)] = items
                whole.formUnion(items)
            }
            groups[card.id.rawValue] = whole
        }
        let (_, parts) = basis.selectionParts(clean.selection, in: SmartCleanPlaces.scanSet, groups: groups)
        var picks: [Pick] = []
        for card in SmartCleanBoard.cards {
            guard let whole = parts[card.id.rawValue], whole.totals.bytes > 0 || whole.totals.pruneBytes > 0 else { continue }
            let rows = card.groups.compactMap { group in parts[key(card.id, group.id)].map { (group.name, $0.totals) } }
            var pick = Pick(card: card.id, name: card.name, deleted: whole.deletedBytes, toTrash: whole.trashBytes, requested: whole.requestedBytes)
            pick.groups = rows.filter { $0.1.bytes > 0 }.sorted { ($0.1.bytes, $1.0) > ($1.1.bytes, $0.0) }.map(\.0)
            pick.prunes = rows.filter { $0.1.pruneBytes > 0 }.map { Prune(name: $0.0, bytes: $0.1.pruneBytes) }
            picks.append(pick)
        }
        return picks
    }

    private static func key(_ card: SmartCleanBoard.CardID, _ group: String) -> String { "\(card.rawValue)/\(group)" }

    /// The dialog's list for what the board's Clean takes now.
    @MainActor static func list(clean: CleanState, removal: CleanRemoval) -> List {
        list(picks(clean: clean, basis: clean.cachedHeadroomBasis),
             emptiesTrash: !removal.candidateIDs.isDisjoint(with: CleanCopy.trashRows(clean.categories)))
    }
}

// MARK: What a scan or a run left (R10, R12, RM2)

extension SmartCleanBoard {
    /// The board group that holds an item: the group whose categories hold its category, in the part that holds it where a category is
    /// split (an Xcode archive on Developer data, an idle `.next` on Caches). Read from the discovery, so an item a run took still has one.
    static func group(of candidate: FfiCleanCandidate, in category: FfiCleanCategory) -> (card: CardID, group: Group)? {
        let inBuildOutput = CleanState.group(of: category) == .buildOutput
        for card in cards {
            for group in card.groups where group.categoryIDs.contains(category.id) {
                if splitParts[category.id] == nil || group.part.holds(candidate, inBuildOutput: inBuildOutput) { return (card.id, group) }
            }
        }
        return nil
    }

    /// The first group that names a category (a skipped or unread category is named by its group, as the cards do).
    static func groupName(ofCategory id: String) -> String? {
        cards.flatMap(\.groups).first { $0.categoryIDs.contains(id) }?.name
    }

    /// R10, HC4: per card, in slot order, what the last run could not remove because it was in use, as `520 MB in use by Xcode`. An item
    /// goes on the card whose group holds it (an Xcode archive on Developer data, never by the list's catalogue group).
    @MainActor static func inUse(clean: CleanState, appName: OpenAppName = .system) -> [(card: CardID, line: String)] {
        var groups: [String: Set<String>] = [:]
        for category in clean.categories {
            for candidate in category.candidates {
                if let (card, _) = group(of: candidate, in: category) { groups[card.rawValue, default: []].insert(candidate.id) }
            }
        }
        let lines = SmartCleanRefreshResults.inUse(clean: clean, groups: groups, appName: appName)
        return cards.compactMap { card in lines[card.id.rawValue].map { (card.id, $0) } }
    }

    /// D12: one line per prune the latest run made (`Docker freed 0,40 GB of up to 5,60 GB · keeps what's in use`), from core's measured
    /// `prunedBytes` against the scan's figure. `prunedBytes` keeps every run since the scan, so only `latest`'s items count, as Freed does.
    static func pruneLines(pruned: [String: UInt64], latest: Set<String>, categories: [FfiCleanCategory]) -> [String] {
        var found: [String: (FfiCleanCategory, FfiCleanCandidate)] = [:]
        for category in categories {
            for candidate in category.candidates where found[candidate.id] == nil { found[candidate.id] = (category, candidate) }
        }
        var freed: [String: (freed: UInt64, upTo: UInt64)] = [:]
        for (id, bytes) in pruned where latest.contains(id) {
            guard let (category, candidate) = found[id] else { continue }
            let name = group(of: candidate, in: category)?.group.name ?? category.label
            freed[name, default: (0, 0)].freed += bytes
            freed[name, default: (0, 0)].upTo += candidate.sizeBytes
        }
        return freed.keys.sorted().compactMap { name in
            freed[name].map { "\(name) freed \(CleanCopy.bytes($0.freed)) of up to \(CleanCopy.bytes($0.upTo)) · keeps what's in use" }
        }
    }

    /// R12, HC35: the apps the scan found open, by core's process name in discovery order, each with the groups it kept from being scanned.
    /// Every skipped category counts, whether or not the rest of its group was found or later cleaned, so Results and Done say the same.
    static func skipped(categories: [FfiCleanCategory]) -> [(app: String, names: [String])] {
        var skipped: [(app: String, names: [String])] = []
        for category in categories where SmartCleanPlaces.scanSet.contains(category.id) {
            guard case .appRunning(let app) = category.status else { continue }
            let name = groupName(ofCategory: category.id) ?? category.label
            if let at = skipped.firstIndex(where: { $0.app == app }) {
                if !skipped[at].names.contains(name) { skipped[at].names.append(name) }
            } else {
                skipped.append((app, [name]))
            }
        }
        return skipped
    }

    /// RM2 on the board: per card, the groups the scan could not read in full (`CleanCopy.isLowerBound`), for its orange line and
    /// `Allow access…`.
    static func unread(categories: [FfiCleanCategory]) -> [CardID: [String]] {
        var names: [CardID: [String]] = [:]
        for category in categories where CleanCopy.isLowerBound(category) {
            for card in cards {
                for group in card.groups where group.categoryIDs.contains(category.id) && names[card.id]?.contains(group.name) != true {
                    names[card.id, default: []].append(group.name)
                }
            }
        }
        return names
    }

    /// The card's warning line for `unread`'s groups.
    static func unreadLine(_ names: [String]) -> String {
        "Couldn’t read part of \(names.count == 1 ? names[0] : "\(names.count) groups")"
    }

    static let waitForClean = "Wait for the clean to finish."

    /// Why `Not cleaned`'s Scan Again is off: a clean runs (a scan would queue behind it and drop its Done), or core's gate is held.
    static func scanAgainBlocked(running: Bool, scanBlockedReason: String?) -> String? {
        running ? waitForClean : scanBlockedReason
    }
}

/// The board's action row on Results and Done (R7, R8): Clean for what is ticked now, with the sum's one mark, and Review Selected…. Done
/// keeps both live for what a Stop left ticked or the person ticks again (SR-2, owner item 23). Pure, so a test reads it without a view.
struct SmartCleanBoardActionRow: Equatable {
    static let cleanTitle = "Clean"
    static let nothingTicked = "Tick a card to clean it."

    let cleanTitle: String
    let cleanEnabled: Bool
    /// Why Clean is off; never `nothingTicked` while something is ticked.
    let cleanHelp: String?
    let reviewEnabled: Bool
    let reviewHelp: String?

    /// `inert`: why Clean does nothing now (a scan or a clean runs, another feature's scan holds writes up).
    static func make(layout: SmartCleanBoard.Layout, tickedGroups: [String], inert: String?) -> Self {
        let ticked = !layout.selection.isEmpty
        let enabled = ticked && inert == nil
        return Self(cleanTitle: [cleanTitle, layout.sumFigure].compactMap { $0 }.joined(separator: " "), cleanEnabled: enabled,
                    cleanHelp: enabled ? nil : ticked ? inert : nothingTicked,
                    reviewEnabled: !tickedGroups.isEmpty, reviewHelp: tickedGroups.isEmpty ? nothingTicked : nil)
    }
}

/// The board's notice, one at a time on the shared floating notice, as today's page says them (`LookSmartCleanPage`): another feature's
/// run with Stop, then a failed scan, preview or run with Scan Again, then the Finder consent note before a Clean that empties the Trash.
enum SmartCleanBoardNotice: Equatable {
    case running(String, stoppable: Bool)
    case failed(String, rescan: Bool, quiet: Bool)
    case finderConsent(blocked: Bool)

    static let waitingForAuthentication = "Waiting for authentication… macOS asks once. Cancel there and nothing changes."

    /// `emptiesTrash`: what is ticked now empties the Trash; `finder`: Finder automation as the guides read it, nil without them.
    @MainActor static func of(clean: CleanState, state: SmartCleanRefreshState, emptiesTrash: Bool, finder: PermissionObservation?) -> Self? {
        if clean.phase == .executing {
            // The board's own run is its action row's progress.
            guard state != .cleaning else { return nil }
            let line = clean.progress.map { update in update.total.map { "\(update.completed) of \($0) · \(update.message)" } ?? update.message }
            if clean.waitingForAuthentication { return .running(waitingForAuthentication, stoppable: false) }
            return .running((clean.reportFrees ? "Cleaning…" : "Moving items to the Trash…") + (line.map { " " + $0 } ?? ""), stoppable: true)
        }
        if let error = clean.error { return .failed(error.message, rescan: error.needsRescan, quiet: clean.stoppedScanSaid) }
        guard clean.phase == .ready, emptiesTrash, let finder else { return nil }
        switch finder {
        case .observed: return nil
        case .blocked: return .finderConsent(blocked: true)
        case .checking, .notVerified: return .finderConsent(blocked: false)
        }
    }
}

// MARK: Scan automatically (R13, D8)

/// The toolbar calendar's menu on the board: `Scan automatically` over Off, Every week and Every month with the current one checked,
/// then the next scan (when on, L6) and the last one as disabled items. `lines` are the card's entries, last then next
/// (`ScanAutomaticallyCard.lines`).
enum SmartCleanScheduleMenu {
    static let title = "Scan automatically"

    static func items(schedule: ScanSchedule, lines: [ScanScheduleLine], pick: @escaping (ScanSchedule) -> Void) -> [LookMenuItem] {
        let choices = ScanSchedule.allCases.map { step in
            LookMenuItem(title: step.title, checked: step == schedule, section: title) { pick(step) }
        }
        let facts = lines.reversed().map { line in
            LookMenuItem(title: [line.what, line.detail].filter { !$0.isEmpty }.joined(separator: " · "), enabled: false) {}
        }
        return choices + facts
    }
}
