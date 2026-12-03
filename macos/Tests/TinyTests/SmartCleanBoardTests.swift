import Foundation
import TinyEngine

/// The Smart Clean board (AC1, AC2, AC4): every category on exactly one card, the Caches
/// card exactly the start set, each card's measured figure apart from its prune, the four cards adding up, and a whole-card tick.
@MainActor enum SmartCleanBoardTests {
    private typealias T = CleanTests

    static func run() async throws {
        try everyCategoryHasOneCard()
        try await theBusyMacsFigures()
        try await aWholeCardTickTakesItsFigure()
        try await aDashKeepsTicksBeyondTheClick()
        try await cleanCountsATickOutsideEveryDrawnCard()
        try await theConfirmationAddsUpWhereTwoCardsShareAPath()
        try await theTrashSwitchKeepsTheCachesRowTruthful()
        try await cleanCarriesTheSumsOneMark()
        try await doneKeepsCleanForWhatIsTicked()
        try await anInUseItemGoesOnTheCardThatHoldsIt()
        try donesPruneLinesAreTheLatestRunsOnly()
        try everySkippedCategoryCounts()
        try unreadGroupsMarkTheirCard()
        try await theNoticesAreTodaysPages()
        print("PASS: 14 SmartCleanBoard checks (every catalogue category and part on exactly one card or report only, Caches = the start set; the busy Mac with a pnpm prune: each card measured apart from its prune, four cards and prunes adding up; a card's tick picks its figure, a dash picks all and keeps Review's ticks, a full card clears; Clean counts a tick outside every drawn card; the confirmation's rows add up to its title over a shared path; the Trash switch: Caches starts with a dash and its row names the Trash; Clean, the dialog and the run carry the sum's floor mark; Done keeps Clean for what is ticked; an in-use Xcode archive is on Developer data; Done's prune lines are the latest run's; every skipped category counts; an unread group marks its card; the notices and Not cleaned's Scan Again during a run)")
    }

    /// AC1 (R1): every category the catalogue offers sits on exactly one group or in the report-only set; a split category's parts each once;
    /// the Caches card holds exactly `startsSelected` minus `neverStartSelected`.
    private static func everyCategoryHasOneCard() throws {
        var seen: [String: [String]] = [:]
        for card in SmartCleanBoard.cards {
            for group in card.groups {
                for id in group.categoryIDs { seen["\(id)/\(SmartCleanBoard.splitParts[id] == nil ? "all" : "\(group.part)")", default: []].append(group.id) }
            }
        }
        for id in SmartCleanBoard.reportOnly { seen["\(id)/all", default: []].append("report-only") }
        for id in CleanCatalog.offeredIDs {
            let keys = SmartCleanBoard.splitParts[id].map { $0.map { "\(id)/\($0)" } } ?? ["\(id)/all"]
            for key in keys { try check(seen[key]?.count == 1, "R1: \(key) is on \(seen[key] ?? []) (exactly one card or report only)") }
        }
        let placed = Set(seen.keys.map { String($0.split(separator: "/")[0]) })
        try check(placed.isSubset(of: Set(CleanCatalog.offeredIDs)), "R1: the board names categories the catalogue does not offer: \(placed.subtracting(CleanCatalog.offeredIDs).sorted())")
        let caches = SmartCleanBoard.card(.caches)
        let cacheIDs = caches.groups.reduce(into: Set<String>()) { $0.formUnion($1.categoryIDs) }
        let starts = CleanCatalog.startsSelected.subtracting(CleanCatalog.neverStartSelected)
        try check(cacheIDs == starts, "R1: Caches & build files must be exactly the start set; extra \(cacheIDs.subtracting(starts).sorted()), missing \(starts.subtracting(cacheIDs).sorted())")
        try check(SmartCleanBoard.cards.filter { $0.id != .caches }.allSatisfy { $0.categoryIDs.isDisjoint(with: CleanCatalog.tickedAhead.subtracting(SmartCleanBoard.splitParts.keys)) },
                  "R1: a category ticked ahead sits outside Caches")
    }

    /// The busy Mac with a pnpm store on Caches: a prune while deleting for good, so the ticked card carries a prune line (AC2).
    static func busyWithPnpm() -> [FfiCleanCategory] {
        SmartCleanFigureRuleTests.busyMac() + [T.category("pnpm", candidates: [T.candidate("pnpm-0", size: 1_200 * mb, path: "/busy/pnpm/store")],
                                                          comesBack: .redownload, prunes: true)]
    }

    private static let mb: UInt64 = 1_000_000

    /// AC2 (R2, R8): on the busy Mac with a pnpm prune a scan ticks exactly Caches, its measured lead apart from pnpm's prune; Developer
    /// data leads with its measured part and Docker's prune apart; the four cards plus their prunes add up to the whole; Clean is the ticked
    /// cards' measured sum, `+` with the prune on its own line when a ticked card holds one (D15).
    private static func theBusyMacsFigures() async throws {
        let (clean, cleanup) = await scanned(busyWithPnpm())
        defer { cleanup() }
        let layout = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
        let byID = Dictionary(uniqueKeysWithValues: layout.cards.map { ($0.id, $0) })
        try check(layout.cards.map(\.id) == [.caches, .developer, .yourFiles, .trash], "AC2: four cards in slot order: \(layout.cards.map(\.id))")
        try check(byID[.caches]?.bytes == 47_650 * mb && byID[.caches]?.pruneBytes == 1_200 * mb && byID[.caches]?.mark == .on,
                  "AC2: Caches 47,65 GB measured + pnpm up to 1,20 GB, fully ticked: \(String(describing: byID[.caches]))")
        try check(byID[.caches]?.groups.contains { $0.id == "pkg" && $0.pruneBytes == 1_200 * mb } == true, "AC2: pnpm's prune sits on Package caches")
        try check(byID[.developer]?.bytes == 26_500 * mb && byID[.developer]?.pruneBytes == 5_600 * mb && byID[.developer]?.mark == .mixed,
                  "AC2: Developer data 26,50 GB measured + Docker up to 5,60 GB, Recent projects preselected: \(String(describing: byID[.developer]))")
        try check(byID[.developer]?.groups.contains { $0.id == "docker" && $0.bytes == 0 && $0.pruneBytes == 5_600 * mb } == true, "AC2: Docker's row is its prune")
        try check(byID[.yourFiles]?.bytes == 3_830 * mb && byID[.yourFiles]?.pruneBytes == 0 && byID[.trash]?.bytes == 15_900 * mb && byID[.trash]?.pruneBytes == 0,
                  "AC2: Your files 3,83 GB, Trash 15,90 GB, no prune")
        // D15 (2026-12-01): Clean shows the measured sum with `+`, the prune said on its own line, never `up to` inside the button.
        try check(layout.sumBytes == (47_650 + 6_200) * mb && layout.sumPruneBytes == 1_200 * mb && layout.sumMark == .atLeast
                  && layout.sumFigure == CleanFigure.amount((47_650 + 6_200) * mb, mark: .atLeast)
                  && layout.pruneLine == "+ Package caches up to \(CleanCopy.bytes(1_200 * mb))",
                  "AC2: Clean is Caches plus Recent projects measured part with +, the prune apart: \(layout.sumFigure ?? "") / \(layout.pruneLine ?? "")")
        clean.toggle(board: .developer)
        let both = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
        try check(both.sumBytes == (47_650 + 26_500) * mb && both.sumPruneBytes == (1_200 + 5_600) * mb,
                  "AC2: with Developer data Clean is up to the sum: \(both.sumBytes) + \(both.sumPruneBytes)")
        for card in both.cards where card.mark != .on { clean.toggle(board: card.id) }
        let all = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
        let cards = all.cards.reduce(UInt64(0)) { $0 + $1.bytes + $1.pruneBytes }
        try check(cards == (47_650 + 1_200 + 26_500 + 5_600 + 3_830 + 15_900) * mb && all.sumBytes + all.sumPruneBytes == cards,
                  "AC2: the four cards and their prunes add up to the whole, and Clean with every card ticked is that whole: \(cards) vs \(all.sumBytes + all.sumPruneBytes)")
    }

    /// AC4 (R5, D12): from nothing, a card's tick selects exactly what its figure counts; a dash picks all; a fully picked card clears.
    private static func aWholeCardTickTakesItsFigure() async throws {
        let (clean, cleanup) = await scanned(SmartCleanFigureRuleTests.busyMac())
        defer { cleanup() }
        let all = Set(clean.categories.map(\.id))
        for card in SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis).cards {
            clean.setTicks(in: all, to: [])
            clean.toggle(board: card.id)
            let after = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
            let picked = after.cards.first { $0.id == card.id }
            try check(picked?.mark == .on && picked?.selectedBytes == card.bytes && picked?.selectedPruneBytes == card.pruneBytes,
                      "AC4: \(card.id)'s tick takes its figure \(card.bytes)+\(card.pruneBytes), took \(picked?.selectedBytes ?? 0)+\(picked?.selectedPruneBytes ?? 0)")
            try check(after.sumBytes == card.bytes && after.sumPruneBytes == card.pruneBytes, "AC4: Clean is \(card.id) alone")
            if let one = card.pool.first { clean.setTicks(of: [one], to: []) }
            let dash = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis).cards.first { $0.id == card.id }
            if card.pool.count > 1 {
                try check(dash?.mark == .mixed, "AC4: \(card.id) with one item unticked shows a dash")
                clean.toggle(board: card.id)
                try check(SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis).cards.first { $0.id == card.id }?.mark == .on, "D12: a dash picks the whole card")
            } else {
                clean.toggle(board: card.id)
            }
            clean.toggle(board: card.id)
            try check(SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis).cards.first { $0.id == card.id }?.mark == .off, "AC4: a full card's tick clears it")
        }
        clean.setTicks(in: all, to: [])
        clean.toggle(board: .developer)
        let picked = clean.selection
        let ids = Set(clean.categories.flatMap { category in category.candidates.filter { picked.contains($0.id) }.map { _ in category.id } })
        try check(ids.isSuperset(of: ["docker", "huggingface", "xcode-archives", "xcode-devicesupport", "node-modules", "android-sdk"]),
                  "AC4: Developer data's tick selects Docker, AI models, archives, device support, Recent Projects and Android SDK: \(ids.sorted())")
    }

    /// Finding 7: a dash click picks the card's whole click and keeps an item the person ticked in Review beyond it (private-looking);
    /// a full card's click still clears every item it holds.
    private static func aDashKeepsTicksBeyondTheClick() async throws {
        let (clean, cleanup) = await scanned([
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/one"), T.candidate("uc-2", size: 200, path: "/c/two"),
                                                   T.candidate("uc-secret", size: 50, path: "/c/secret", evidence: [.sensitive(reason: "key")])]),
        ])
        defer { cleanup() }
        clean.setTicks(of: ["uc-secret", "uc-1"], to: ["uc-secret"])
        let dash = try card(clean, .caches).mark
        try check(dash == .mixed && clean.selection.contains("uc-secret"), "a Review tick beyond the click, one item unticked: a dash")
        clean.toggle(board: .caches)
        try check(clean.selection.isSuperset(of: ["uc-1", "uc-2", "uc-secret"]), "a dash picks the whole click and keeps the private item: \(clean.selection.sorted())")
        let part = try card(clean, .caches).selectedBytes
        try check(part == 350 && SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis).sumBytes == 350,
                  "the kept tick is in the card's part and in Clean")
        clean.toggle(board: .caches)
        try check(clean.selection.isDisjoint(with: ["uc-1", "uc-2", "uc-secret"]), "a full card's click clears every item it holds: \(clean.selection.sorted())")
    }

    /// Hypothesis (c): an item can be ticked on no drawn card (Your files holds only a private-looking item, so its click takes nothing and
    /// it is not drawn, but another Clean screen's Review ticked it). Clean counts it, as it removes it: the whole selection is the figure.
    private static func cleanCountsATickOutsideEveryDrawnCard() async throws {
        let (clean, cleanup) = await scanned([
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/one")]),
            T.category("mail-attachments", risk: .review, candidates: [T.candidate("mail-0", risk: .review, size: 700, path: "/u/mail/secret.p12",
                                                                                   evidence: [.sensitive(reason: "key")])], comesBack: .trashOnly),
        ])
        defer { cleanup() }
        clean.setTicks(of: ["mail-0"], to: ["mail-0"])
        let layout = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
        try check(layout.cards.map(\.id) == [.caches] && layout.selection.candidateIDs.contains("mail-0"),
                  "(c) such an item exists: Your files is not drawn, Clean takes it: \(layout.cards.map(\.id)) \(layout.selection.candidateIDs.sorted())")
        try check(layout.sumBytes == 800, "(c) Clean's figure counts it, as the list's whole − inCards does: \(layout.sumBytes)")
        let rows = SmartCleanBoardConfirmation.picks(clean: clean, basis: clean.headroomBasis)
        try check(rows.reduce(0) { $0 + $1.measured } == 800 && rows.contains { $0.card == .yourFiles }, "(c) the dialog names it on Your files' row: \(rows)")
    }

    /// Hypothesis (b): with one path on two cards (an app cache and an old download, neither held back by the consent rule), the dialog's
    /// rows add up to its title. Two passes, one per card, counted the shared path twice (1,2 kB of rows under an 800 B title); one pass.
    private static func theConfirmationAddsUpWhereTwoCardsShareAPath() async throws {
        let (clean, cleanup) = await scanned([
            T.category("user-caches", candidates: [T.candidate("uc-a", size: 100, path: "/s/a"), T.candidate("uc-shared", size: 400, path: "/s/shared")]),
            T.category("downloads-old", risk: .review, candidates: [T.candidate("dl-shared", size: 400, path: "/s/shared"),
                                                                    T.candidate("dl-b", risk: .review, size: 300, path: "/u/b")], comesBack: .trashOnly),
        ])
        defer { cleanup() }
        clean.toggle(board: .yourFiles)
        let layout = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
        let picks = SmartCleanBoardConfirmation.picks(clean: clean, basis: clean.headroomBasis)
        let rows = picks.reduce(UInt64(0)) { $0 + $1.measured + $1.prunes.reduce(0) { $0 + $1.bytes } }
        try check(layout.sumBytes == 800 && rows == layout.sumBytes + layout.sumPruneBytes,
                  "(b) the shared path counts once, in the title and in the rows: title \(layout.sumBytes), rows \(rows) (\(picks))")
    }

    /// Hypothesis (a): with Settings' `Move rebuilt items to the Trash` on, the start set leaves out what has no Trash route (Homebrew, its
    /// tool removes it), so Caches starts with a dash, not fully ticked; its dialog row says the Trash, not only that the caches rebuild.
    private static func theTrashSwitchKeepsTheCachesRowTruthful() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        clean.setTrashesRebuilt(true)
        await engine.useCategories(SmartCleanFigureRuleTests.busyMac())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(clean.deleteMode == .trash, "the switch is on")
        let start = try card(clean, .caches).mark
        try check(start == .mixed && !clean.selection.contains("homebrew-0") && clean.selection.contains("xcode-derived-0"),
                  "(a) Caches starts with a dash: Homebrew has no Trash route, the rest is ticked")
        typealias C = SmartCleanBoardConfirmation
        let row = { C.list(C.picks(clean: clean, basis: clean.headroomBasis), emptiesTrash: false).rows.first { $0.card == .caches }?.consequence }
        try check(row() == C.rebuildToTrash, "(a) everything ticked on Caches goes to the Trash, and the row says so: \(row() ?? "")")
        clean.toggle(board: .caches)
        try check(clean.selection.contains("homebrew-0") && row() == C.rebuildSomeToTrash, "(a) with Homebrew picked, some goes to the Trash: \(row() ?? "")")
        try check(C.list([C.Pick(card: .caches, name: "Caches & build files", deleted: 10)], emptiesTrash: false).rows.first?.consequence == C.rebuild,
                  "deleted for good, the caches rebuild themselves")
    }

    /// Finding 3: a ticked card that could not be read in full leads with `+`; Clean's button, the dialog's title and the run's `of` carry
    /// that same mark, from one source (`Layout.sumMark`).
    private static func cleanCarriesTheSumsOneMark() async throws {
        var unread = T.candidate("uc-1", size: 1_000, path: "/c/one")
        unread.unreadableEntries = 3
        let (clean, cleanup) = await scanned([T.category("user-caches", candidates: [unread, T.candidate("uc-2", size: 500, path: "/c/two")])])
        defer { cleanup() }
        let layout = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
        let figure = CleanFigure.amount(1_500, mark: .atLeast)
        try check(layout.cards.first?.isFloor == true && layout.sumMark == .atLeast && layout.sumFigure == figure, "the sum is a floor as the card is: \(layout.sumFigure ?? "")")
        let row = SmartCleanBoardActionRow.make(layout: layout, tickedGroups: ["app"], inert: nil)
        try check(row.cleanTitle == "Clean \(figure)", "the button: \(row.cleanTitle)")
        let scope = SmartCleanRefreshConfirmation.boardScope(removal: layout.selection, clean: clean)
        let copy = CleanCardsConfirmation.copy(SmartCleanSelectedToClean.confirmationBase(removal: layout.selection, clean: clean), scope: scope)
        try check(copy.title.replacingOccurrences(of: "\u{00A0}", with: " ") == "Clean \(figure)?", "the dialog's title: \(copy.title)")
        let plan = SmartCleanRefreshRunPlan(board: clean)
        try check(plan.totalBytes == 1_500 && plan.totalMark == .atLeast, "the run's of: \(plan.totalBytes) \(plan.totalMark)")
    }

    /// Finding 2: Done is no dead end. Clean takes what is ticked now (a Stop's unreached ticks, SR-2, or new ticks) and Review Selected…
    /// lists it; off only with nothing ticked or while something holds writes up, and then its tooltip says why, never `Tick a card` while
    /// a tick is there.
    private static func doneKeepsCleanForWhatIsTicked() async throws {
        let (clean, cleanup) = await scanned(SmartCleanFigureRuleTests.busyMac())
        defer { cleanup() }
        let ticked = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis)
        let groups = SmartCleanBoard.tickedGroups(clean: clean, basis: clean.headroomBasis)
        let live = SmartCleanBoardActionRow.make(layout: ticked, tickedGroups: groups, inert: nil)
        try check(live.cleanEnabled && live.cleanHelp == nil && live.reviewEnabled && live.cleanTitle == "Clean \(ticked.sumFigure ?? "")",
                  "ticks: Clean and Review Selected… are live: \(live)")
        let held = SmartCleanBoardActionRow.make(layout: ticked, tickedGroups: groups, inert: "Another operation is running")
        try check(!held.cleanEnabled && held.cleanHelp == "Another operation is running", "held: the tooltip names why, not `Tick a card`: \(held)")
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        let none = SmartCleanBoardActionRow.make(layout: SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis),
                                                 tickedGroups: SmartCleanBoard.tickedGroups(clean: clean, basis: clean.headroomBasis), inert: nil)
        try check(!none.cleanEnabled && none.cleanHelp == SmartCleanBoardActionRow.nothingTicked && !none.reviewEnabled && none.cleanTitle == "Clean",
                  "nothing ticked: both off, `Tick a card`: \(none)")
    }

    /// Finding 5: an Xcode archive a run left in use goes on Developer data, the board card whose group holds it, not on the card the
    /// list's catalogue group maps to; Show opens that card's own panel.
    private static func anInUseItemGoesOnTheCardThatHoldsIt() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(SmartCleanFigureRuleTests.busyMac())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: ["xcode-archives-0", "npm-0"])
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        let results = [
            FfiRemovalResult(candidateId: "xcode-archives-0", categoryId: "xcode-archives", path: "/busy/xcode-archives", sizeBytes: 4_100 * mb,
                             outcome: .skipped(reason: .appRunning, detail: "Xcode"), extent: .notRemoved, cause: .inUse),
            FfiRemovalResult(candidateId: "npm-0", categoryId: "npm", path: "/busy/npm", sizeBytes: 3_500 * mb, outcome: .deleted, extent: .removed,
                             bytesFreed: 3_500 * mb),
        ]
        var report = T.removal(results.map(\.outcome))
        report.results = results
        await engine.answerRemoval(with: report)
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        let lines = SmartCleanBoard.inUse(clean: clean, appName: OpenAppName { _ in nil })
        try check(lines.map(\.card) == [.developer] && lines.first?.line == "\(CleanCopy.bytes(4_100 * mb)) in use by Xcode",
                  "the archive's line is on Developer data: \(lines)")
        try check(SmartCleanBoard.card(ofReview: SmartCleanBoard.reviewID(lines[0].card)) == .developer, "Show opens Developer data's own panel")
    }

    /// Finding 6: `prunedBytes` keeps every run since the scan; Done's lines read the latest run's prunes only, as Freed does.
    private static func donesPruneLinesAreTheLatestRunsOnly() throws {
        let docker = T.category("docker", risk: .review, desktop: .removeWithTool,
                                candidates: [T.candidate("dk-0", risk: .review, size: 4_100 * mb, path: "<docker:images>"),
                                             T.candidate("dk-1", risk: .review, size: 1_500 * mb, path: "<docker:build-cache>")],
                                comesBack: .redownload, prunes: true)
        let pnpm = T.category("pnpm", candidates: [T.candidate("pn-0", size: 900 * mb, path: "/p/store")], comesBack: .redownload, prunes: true)
        let lines = SmartCleanBoard.pruneLines(pruned: ["dk-0": 400 * mb, "dk-1": 100 * mb, "pn-0": 300 * mb], latest: ["dk-0", "npm-0"],
                                               categories: [docker, pnpm])
        try check(lines == ["Docker freed \(CleanCopy.bytes(400 * mb)) of up to \(CleanCopy.bytes(4_100 * mb)) · keeps what's in use"],
                  "only the latest run's Docker prune, against its own item's figure: \(lines)")
        try check(SmartCleanBoard.pruneLines(pruned: ["pn-0": 300 * mb], latest: ["pn-0"], categories: [docker, pnpm]).first?.hasPrefix("Package caches freed") == true,
                  "a pnpm prune is named by its board group")
    }

    /// The skipped count (Results 3, Done 6 on the worst scene): today's line counts a group only when nothing else of it was found, so a
    /// group a run emptied started counting at Done. The board counts every category an open app kept from the scan, in both states.
    private static func everySkippedCategoryCounts() throws {
        let categories = [
            T.category("chat-caches", status: .appRunning(app: "Slack")),
            T.category("npm", candidates: [T.candidate("npm-0", size: 100, path: "/n")]),
            T.category("cargo", status: .appRunning(app: "RustRover")),
            T.category("vscode", status: .appRunning(app: "Code")),
            T.category("jetbrains", status: .appRunning(app: "RustRover")),
        ]
        let skipped = SmartCleanBoard.skipped(categories: categories)
        try check(skipped.map(\.app) == ["Slack", "RustRover", "Code"] && skipped.map(\.names) == [["Chat & Streaming"], ["Package caches", "Editors"], ["Editors"]],
                  "every skipped category, Package caches although npm was found: \(skipped)")
    }

    /// RM2 on the board: a group the scan could not read in full marks its card (the orange line and `Allow access…`).
    private static func unreadGroupsMarkTheirCard() throws {
        var mail = T.candidate("mail-0", risk: .review, size: 100, path: "/u/mail")
        mail.unreadableEntries = 2
        let unread = SmartCleanBoard.unread(categories: [T.category("mail-attachments", risk: .review, candidates: [mail], comesBack: .trashOnly),
                                                         T.category("npm", candidates: [T.candidate("npm-0", size: 100, path: "/n")])])
        try check(unread == [.yourFiles: ["Mail attachments"]] && SmartCleanBoard.unreadLine(["Mail attachments"]) == "Couldn’t read part of Mail attachments",
                  "only the unread group's card, by its group name: \(unread)")
    }

    /// Finding 1 and hypothesis (d): a failed preview says so with today's notice; the Finder consent note before a Clean that empties the
    /// Trash, with Open Automation Settings when refused; none once Finder answered. `Not cleaned`'s Scan Again is off while a clean runs.
    private static func theNoticesAreTodaysPages() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(SmartCleanFigureRuleTests.busyMac())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        typealias N = SmartCleanBoardNotice
        try check(N.of(clean: clean, state: .results, emptiesTrash: true, finder: .notVerified("")) == .finderConsent(blocked: false)
                  && N.of(clean: clean, state: .results, emptiesTrash: true, finder: .blocked("")) == .finderConsent(blocked: true),
                  "the consent note before a Clean that empties the Trash")
        try check(N.of(clean: clean, state: .results, emptiesTrash: true, finder: .observed("")) == nil
                  && N.of(clean: clean, state: .results, emptiesTrash: false, finder: .blocked("")) == nil
                  && N.of(clean: clean, state: .results, emptiesTrash: true, finder: nil) == nil, "no note once Finder answered, nor without the Trash")
        await engine.failPreview(with: .PreviewInvalid(detail: "the scan changed; scan again"))
        await clean.requestPreview()?.value
        guard let error = clean.error else { throw CheckFailure(message: "a failed preview leaves an error") }
        try check(N.of(clean: clean, state: .results, emptiesTrash: true, finder: .blocked("")) == .failed(error.message, rescan: error.needsRescan, quiet: false),
                  "a Clean whose preview failed says so, before the consent note: \(error.message)")
        try check(SmartCleanBoard.scanAgainBlocked(running: true, scanBlockedReason: nil) == SmartCleanBoard.waitForClean
                  && SmartCleanBoard.scanAgainBlocked(running: false, scanBlockedReason: nil) == nil
                  && SmartCleanBoard.scanAgainBlocked(running: false, scanBlockedReason: "held") == "held", "(d) Scan Again is off while a clean runs")
    }

    private static func card(_ clean: CleanState, _ id: SmartCleanBoard.CardID) throws -> SmartCleanBoardCard {
        guard let card = SmartCleanBoard.make(clean: clean, basis: clean.headroomBasis).cards.first(where: { $0.id == id }) else {
            throw CheckFailure(message: "no card \(id)")
        }
        return card
    }

    private static func scanned(_ categories: [FfiCleanCategory]) async -> (CleanState, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, cleanup)
    }
}
