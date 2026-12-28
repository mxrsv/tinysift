import Foundation
import TinyEngine

/// The board's Smart Clean Review sheet (spec 2026-12-13-widget-board, step 4; AC9, AC10): the ticks start as the code sets them; groups
/// come largest first; report-only groups and a kept scan have no tick; Clean sends only the ticked
/// IDs through the app's one preview and confirmation; the footer is the confirmation's split in its words (D55); the sheet's ticks are the
/// selection a group popover reads (D54); the Trash alone confirms as "Empty the Trash?" with Cancel the default (D28). Every engine is
/// `FakeCleanEngine`: nothing is cleaned.
@MainActor enum BoardReviewTests {
    static func run() async throws {
        try await ticksStartAsTheCodeSetsThem()
        try await groupsComeLargestFirst()
        try await reportOnlyGroupsAndAKeptScanHaveNoTick()
        try await cleanSendsOnlyTheTickedIDs()
        try await cancelSendsNothingAndKeepsTheTicks()
        try await theFooterIsTheConfirmationsSplit()
        try await theSheetsTicksAreTheSelection()
        try await theTrashAloneAsksToEmptyTheTrash()
        try theCleanTargetsOpenTheSheet()
        try await aFailedPreviewSaysWhyAndHoldsClean()
        try await aFailedFirstScanSaysWhyAndOffersTheScan()
        try await aStoppedScanIsNoWarning()
        try await selectAllTicksEveryGroupOrClearsThem()
        try await folderSmartCleanOpensFromDiskAndKeepsTile()
        try await ticksHoldStillWhileACleansPreviewLoads()
        try await aTickAfterAnotherDropOfThePreviewIsNotPutBack()
        try await theHeadlineFollowsAPreviewThatLeftAnItemOut()
        try await aPreviewThatTakesNothingSaysWhy()
        try await theFigureFollowsTheTicks()
        try await everyGroupNotReadIsInOneRow()
        try await everyRowSaysWhatItsGroupIs()
        print("PASS: 20 board Review sheet checks (every row says what its group is unless an app in use takes the line, a Clean whose preview takes nothing says why and gives the ticks back, the headline follows a preview that left an item out, the button's prune included, ticks and Select all hold still while a Clean's preview loads, a tick after another drop of the preview is not put back, "
              + "the figure, its bar and the count follow the ticks, every group not read in full is in one row and none of them reads as clean, "
              + "Select all ticks every group as its own tick would or clears them all, in three states, "
              + "locked with the rows; a failed preview says why and holds Clean, a failed first scan says why and offers Scan this Mac, folder Smart Clean and Large Files Here from disk keep the tile, start ticks, largest first, no tick on report-only "
              + "groups or a kept scan, Clean sends only the ticked IDs, Cancel sends nothing, the footer is the confirmation's split, one "
              + "selection, Empty the Trash with Cancel the default, CLEAN's arrow, children and More open the sheet)")
    }

    private typealias T = CleanTests

    /// Spec 2026-12-24-kept-lists-and-group-reasons, AC7: the catalogue's caption on every live and kept row; an app in use replaces it.
    private static func everyRowSaysWhatItsGroupIs() async throws {
        GroupReasonsSwitch.override = true
        defer { GroupReasonsSwitch.override = nil }
        let captions = Dictionary(CleanCatalog.smartCards.map { ($0.card.id, $0.card.caption) }, uniquingKeysWith: { first, _ in first })
        try check(captions.values.allSatisfy { !$0.isEmpty }, "every catalogue card has a caption")
        let kept = BoardReview.kept(captions.keys.map { CleanLastScan.Card(id: $0, found: 1_000, ticked: 0) }, age: nil)
        try check(kept.rows.count == captions.count && kept.rows.allSatisfy { $0.about == captions[$0.id] }, "a kept scan's rows say it")
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories([
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1"), T.candidate("uc-2", size: 200, path: "/c/uc-2")]),
            T.category("user-logs", candidates: [T.candidate("lg-1", size: 300, path: "/l/lg-1")]),
        ])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        func rows() -> [BoardReview.Row] { BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent).rows }
        let logs = rows().first { $0.id == "logs" }
        try check(logs?.about == captions["logs"] && logs?.inUse == nil, "a live row says what the group is: \(String(describing: logs?.about))")
        // A Clean that Slack held one item of: its line takes the caption's place.
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: ["uc-1", "uc-2"])
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        let results = [
            FfiRemovalResult(candidateId: "uc-1", categoryId: "user-caches", path: "/c/uc-1", sizeBytes: 100,
                             outcome: .skipped(reason: .appRunning, detail: "Slack"), extent: .notRemoved, cause: .inUse),
            FfiRemovalResult(candidateId: "uc-2", categoryId: "user-caches", path: "/c/uc-2", sizeBytes: 200, outcome: .deleted,
                             extent: .removed, bytesFreed: 200),
        ]
        var report = T.removal(results.map(\.outcome))
        report.results = results
        await engine.answerRemoval(with: report)
        await clean.finishConfirmation(true, previewId: preview.previewId)?.value
        let caches = rows().first { $0.id == "user-caches" }
        try check(caches?.inUse?.hasSuffix("in use by Slack") == true && caches?.about == nil,
                  "an app in use replaces it: \(String(describing: caches))")
        GroupReasonsSwitch.override = false
        try check(rows().allSatisfy { $0.about == nil }, "off, no caption")
    }

    // MARK: Fixtures

    /// App caches (uc-1 100, uc-2 200), Logs (lg-1 300), Downloaded packages (cg-1 400, cg-2 500), Android SDK pruned by its tool (sdk-1
    /// 600, never ticked ahead), Old Downloads (dl-1 900, Review), the Trash (tr-1 1,500) and the administrator's simulator cache (report-only).
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1"), T.candidate("uc-2", size: 200, path: "/c/uc-2")]),
            T.category("user-logs", candidates: [T.candidate("lg-1", size: 300, path: "/l/lg-1")]),
            T.category("cargo", candidates: [T.candidate("cg-1", size: 400, path: "/d/cargo/cg-1"), T.candidate("cg-2", size: 500, path: "/d/cargo/cg-2")],
                       comesBack: .redownload),
            T.category("android-sdk", risk: .review, desktop: .removeWithTool,
                       candidates: [T.candidate("sdk-1", risk: .review, size: 600, path: "/u/Library/Android/sdk/system-images")],
                       comesBack: .redownload, prunes: true),
            T.category("downloads-old", risk: .review, candidates: [T.candidate("dl-1", risk: .review, size: 900, path: "/u/Downloads/dl-1")],
                       comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash,
                       candidates: [T.candidate("tr-1", risk: .destructive, size: 1_500, path: "/u/.Trash")], comesBack: .notRecoverable),
            T.category("system-simulator-caches", desktop: .reportOnly(reason: .needsAdministrator),
                       candidates: [T.candidate("dyld", size: 700, path: "/Library/Developer/CoreSimulator/Caches/dyld")], needsAdmin: true),
        ]
    }

    private static func scanned(_ categories: [FfiCleanCategory] = universe()) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(categories)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func review(_ clean: CleanState) -> BoardReview {
        BoardReview.make(clean: clean, busy: false, now: Date(), xcode: .absent)
    }

    /// D254: the found figure over a part per row in the rows' order, the ticked amount as Clean shows it, the footer's count; a kept scan
    /// shows its figure with nothing ticked.
    private static func theFigureFollowsTheTicks() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        tick(["logs"], in: clean)
        let one = review(clean)
        try check(one.summary?.parts.map(\.id) == one.rows.map(\.id), "a part per row, in the rows' order")
        try check(one.summary?.parts.filter { $0.ticked > 0 }.map(\.id) == ["logs"], "only the ticked group is green")
        try check(one.summary?.selected == "\(CleanCopy.bytes(300)) selected" && one.cleanTitle.contains(CleanCopy.bytes(300)), "the amount Clean shows")
        try check(one.countWords == "1 of \(one.rows.count) groups selected", one.countWords)
        try check(one.caption == one.age && one.caption?.hasPrefix("scanned ") == true, "the header says only the scan's age: \(one.caption ?? "nil")")
        tick([], in: clean)
        let none = review(clean)
        try check(none.summary?.selected == "Nothing selected" && none.countWords == "0 of \(none.rows.count) groups selected" && !none.canClean,
                  "nothing ticked says so twice, by amount and by count")
        let kept = BoardReview.kept([CleanLastScan.Card(id: "xc", found: 12_100_000_000, ticked: 5)], age: "scanned 2 days ago")
        try check(kept.summary?.selected == nil && kept.summary?.parts.map(\.ticked) == [0] && kept.countWords == BoardReview.keptNote,
                  "a kept scan ticks nothing and asks for a scan")
    }

    /// D255, D256: a group the scan could not read or failed on is in the warning row with its reason, and never in the grid.
    private static func everyGroupNotReadIsInOneRow() async throws {
        var partly = T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1")])
        partly.unreadable = [FfiUnreadablePath(path: "/c/locked", entries: 1, detail: "Operation not permitted")]
        var refused = T.category("font-quicklook-caches")
        refused.unreadable = [FfiUnreadablePath(path: "/c/fonts", entries: 3, detail: "Operation not permitted")]
        let (clean, _, cleanup) = await scanned([partly, refused, T.category("chat-caches", status: .appRunning(app: "Slack")),
                                                 T.category("homebrew", status: .failed(detail: "brew exited 1")), T.category("browser-caches")])
        defer { cleanup() }
        let sheet = BoardReview.make(clean: clean, busy: false, now: Date(), appName: OpenAppName { $0 }, xcode: .absent)
        try check(sheet.gap?.groups.map(\.id) == ["font-quicklook-caches", "user-caches", "homebrew"], "\(sheet.gap?.groups.map(\.id) ?? [])")
        try check(sheet.gap?.groups.map(\.cause) == [.unread, .partly, .failed], "each with its cause")
        try check(sheet.openApps.map(\.id) == ["Slack"], "a group an open app holds is not in the row: Clean's confirmation names its app")
        try check(sheet.gap?.accessHelps == true, "two of them were not read")
        try check(sheet.emptySections.flatMap(\.groups).map(\.id) == ["browser-caches"], "only a group that was read is said to hold nothing")

        let safari = FfiRefusedPath(path: "/c/safari", reason: "macOS keeps Safari's data private without Full Disk Access", needsAccess: true)
        for items in [[], [T.candidate("br-1", size: 100, path: "/c/chrome")]] {
            let (closed, _, done) = await scanned([T.category("browser-caches", candidates: items, refused: [safari])])
            defer { done() }
            let sheet = review(closed)
            try check(sheet.gap?.groups.map(\.name) == ["Browser Caches"] && sheet.gap?.groups.first?.cause == .needsAccess && sheet.gap?.accessHelps == true,
                      "Safari kept private is named with \(items.count) other items: \(String(describing: sheet.gap))")
            // The Result sheet's line, which draws no gap row.
            try check(BoardResult.unread(clean: closed) == ["Browser Caches"], "the Result sheet names it too")
            let cards = SmartCleanCards.make(clean: closed, basis: closed.cachedHeadroomBasis).cards
            try check(cards.allSatisfy { $0.available.mark == .exact }, "the other browsers' figure stays exact")
            try check(sheet.emptySections.isEmpty && sheet.rows.count == items.count, "never as nothing to clean, and what was found keeps its row")
        }

        let (read, _, end) = await scanned()
        defer { end() }
        let whole = review(read)
        try check(whole.gap == nil, "a scan that read everything has no row")
        try check(whole.manual.map(\.id) == ["system-simulator-caches"] && !whole.emptySections.contains { $0.reason == .administrator },
                  "its own line says a group needs an administrator, so no heading says it again: \(whole.emptySections)")
        let alone = T.category("system-simulator-caches", desktop: .reportOnly(reason: .needsAdministrator),
                               candidates: [T.candidate("dyld", size: 0, path: "/Library/Developer/CoreSimulator/Caches/dyld")], needsAdmin: true)
        let (unsaid, _, finish) = await scanned([alone])
        defer { finish() }
        let bare = review(unsaid)
        try check(bare.manual.isEmpty && bare.emptySections.filter { $0.reason == .administrator }.flatMap(\.groups).map(\.id) == ["xc"],
                  "with no line of its own the heading stays: \(bare.emptySections)")
    }

    /// Only these groups ticked, each as its click takes it.
    private static func tick(_ cards: [String], in clean: CleanState) {
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        for card in cards { clean.toggle(card: card) }
    }

    /// The sheet's Clean with the dialog answered by `answer`; returns the copy it showed and whether the run's hook fired.
    private static func pressClean(_ clean: CleanState, answer: Bool) async throws -> (copy: ConfirmationCopy?, confirmed: Bool) {
        var shown: ConfirmationCopy?
        var confirmed = false
        BoardReviewClean.request(clean: clean, busy: false, confirmed: { confirmed = true }, present: { _, copy, _, decide in
            shown = copy
            decide(answer)
        })
        try await until { shown != nil }
        // The run and a Cancel's restored ticks reach the main actor on tasks of their own.
        for _ in 0..<40 { await Task.yield() }
        return (shown, confirmed)
    }

    private static func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        throw CheckFailure(message: "the flow never reached the state the check waits for")
    }

    // MARK: Checks

    /// AC9, D30: each row's tick is the one the Smart Clean page shows after the scan (`startsSelected` through `scopedStart`): what comes
    /// back by itself is ticked, Old Downloads, the tool's prune and the Trash wait.
    private static func ticksStartAsTheCodeSetsThem() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let sheet = review(clean)
        let page = Dictionary(SmartCleanRefreshResults.make(clean: clean).rows.map { ($0.id, $0.check) }, uniquingKeysWith: { first, _ in first })
        try check(sheet.body == .groups, "the scan's groups: \(sheet.body)")
        for row in sheet.rows { try check(row.check == page[row.id], "\(row.id) ticks as the page does: \(String(describing: row.check))") }
        let ticks = Dictionary(sheet.rows.map { ($0.id, $0.check) }, uniquingKeysWith: { first, _ in first })
        try check(ticks["user-caches"] == .on && ticks["logs"] == .on && ticks["pkg"] == .on, "what comes back by itself starts ticked: \(ticks)")
        try check(ticks["downloads-old"] == .off && ticks["trash"] == .off && ticks["android-sdk"] == .off,
                  "Old Downloads, the prune and the Trash wait: \(ticks)")
        try check(sheet.canClean && sheet.cleanTitle == SmartCleanBand(SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)).cleanTitle,
                  "Clean names the round button's figure: \(sheet.cleanTitle)")
    }

    /// D29, D30, D258: one flat list, largest first in CLEAN's order (`BoardClean.ordered`); a group opens at its own row.
    private static func groupsComeLargestFirst() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let sheet = review(clean)
        let source = OverviewCleanLists.source(clean: clean, now: Date())
        let largest = BoardClean.ordered(source.cards.map { (id: $0.id, bytes: $0.availableBytes, mark: $0.available.mark) }).prefix(4).map(\.id)
        try check(sheet.rows.count > 4 && Array(sheet.rows.prefix(4).map(\.id)) == largest, "largest first: \(sheet.rows.map(\.id)) vs \(largest)")
        try check(sheet.row(for: .group("logs")) == "logs" && sheet.row(for: .top) == nil, "a group at its row, the arrow at the top")
        let trash = sheet.rows.first { $0.id == "trash" }
        try check(trash?.pill == "Can’t undo" && trash?.pillWarns == true, "the Trash's pill is red: \(String(describing: trash))")
    }

    /// B12 (release 0.17): 0.16.4's tick-all, over the sheet's groups. Its box reads off, mixed and on from the rows' ticks; its click
    /// ticks every group with what that group's own tick takes, a partly ticked one included, and clears them all when every one is on;
    /// it changes nothing while the rows' ticks are locked; a kept scan has no Select all.
    private static func selectAllTicksEveryGroupOrClearsThem() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        tick([], in: clean)
        try check(review(clean).allCheck == .off, "nothing ticked: Select all is off")

        // What each group's own tick takes, ticked one by one from none.
        for row in review(clean).rows { SmartCleanRefreshResults.perform(.tick(cardID: row.id), in: clean, openReview: { _ in }) }
        let byRows = clean.selection
        tick(["user-caches"], in: clean)
        try check(review(clean).allCheck == .mixed, "some groups ticked: Select all is mixed")

        BoardReview.tickAll(in: clean)
        let all = review(clean)
        try check(all.allCheck == .on && all.rows.allSatisfy { $0.check == .on },
                  "from mixed it ticks every group: \(all.rows.map { "\($0.id) \(String(describing: $0.check))" })")
        try check(clean.selection == byRows, "taking exactly what the rows' own ticks take: \(clean.selection.sorted()) vs \(byRows.sorted())")
        try check(!clean.selection.contains("dyld"), "and nothing report-only")

        BoardReview.tickAll(in: clean)
        let cleared = review(clean)
        try check(cleared.allCheck == .off && cleared.rows.allSatisfy { $0.check == .off } && !cleared.canClean,
                  "with every group on, it clears them all: \(clean.selection.sorted())")

        BoardReview.tickAll(in: clean)
        clean.toggle(candidate: "uc-1")
        try check(review(clean).rows.first { $0.id == "user-caches" }?.check == .mixed && review(clean).allCheck == .mixed,
                  "a group partly ticked by hand makes it mixed")
        BoardReview.tickAll(in: clean)
        try check(clean.selection == byRows && review(clean).allCheck == .on, "and a click ticks that group whole again: \(clean.selection.sorted())")

        tick(["user-caches"], in: clean)
        await engine.holdDiscovery()
        let rescan = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        let held = clean.selection
        let locked = review(clean)
        try check(locked.locked == CleanReviewPanelModel.lockReason(clean) && locked.locked != nil && locked.allCheck != nil,
                  "while a scan runs, Select all shows under the rows' lock: \(String(describing: locked.locked))")
        BoardReview.tickAll(in: clean)
        try check(clean.selection == held, "and its click changes no tick")
        await engine.releaseDiscovery()
        await rescan?.value

        let kept = BoardReview.kept([CleanLastScan.Card(id: "xc", found: 12_100_000_000, ticked: 0)], age: "scanned 2 days ago")
        try check(kept.allCheck == nil, "a kept scan has no Select all")
    }

    /// AC9, D30: a report-only group is listed with its size and its one action, never with a tick, and is in no figure; after a relaunch
    /// the last scan's groups show their figures with no tick until a scan.
    private static func reportOnlyGroupsAndAKeptScanHaveNoTick() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let sheet = review(clean)
        try check(!sheet.rows.contains { $0.id == "system-simulator-caches" }, "report-only is not a tickable group")
        try check(sheet.manual.map(\.id) == ["system-simulator-caches"] && sheet.manual.first?.actionTitle == "Copy Command",
                  "it is listed with its size and action: \(sheet.manual)")
        try check(!SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection.candidateIDs.contains("dyld"), "and in no figure")

        let kept = BoardReview.kept([CleanLastScan.Card(id: "xc", found: 12_100_000_000, ticked: 0),
                                     CleanLastScan.Card(id: "user-caches", found: 5_300_000_000, ticked: 5_300_000_000)], age: "scanned 2 days ago")
        try check(kept.body == .kept && kept.rows.allSatisfy { $0.check == nil && !$0.discloses }, "a kept scan's rows have no tick: \(kept.rows)")
        try check(kept.rows.map(\.id) == ["xc", "user-caches"] && kept.footer == BoardReview.keptNote, "largest first, and Scan Again to clean")
    }

    /// AC9: Clean previews exactly the ticked items and runs that one preview; nothing outside the selection reaches the engine.
    private static func cleanSendsOnlyTheTickedIDs() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        tick(["user-caches", "downloads-old"], in: clean)
        let ticked = clean.selection
        try check(ticked == ["uc-1", "uc-2", "dl-1"], "the ticks: \(ticked.sorted())")
        let (copy, confirmed) = try await pressClean(clean, answer: true)
        try check(copy != nil && confirmed, "the confirmation appeared and the run started")
        try await until { await !engine.executed.isEmpty }
        let previews = await engine.previewRequests
        try check(previews.last.map(Set.init) == ticked, "the preview names only the ticked IDs: \(String(describing: previews.last))")
        let executed = await engine.executed
        try check(executed.count == 1, "one run of that preview: \(executed)")
    }

    /// A Cancel sends nothing to the engine's run and leaves the ticks as they were.
    private static func cancelSendsNothingAndKeepsTheTicks() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        tick(["user-caches", "logs"], in: clean)
        let before = clean.selection
        let (copy, confirmed) = try await pressClean(clean, answer: false)
        try check(copy != nil && !confirmed, "the dialog was answered Cancel")
        let executed = await engine.executed
        try check(executed.isEmpty, "nothing ran: \(executed)")
        try check(clean.selection == before, "the ticks stay: \(clean.selection.sorted())")
    }

    /// D55: the footer is the confirmation's split in `CleanCopy`'s words, with "at most" for what a tool prunes; its parts are the
    /// selection's (each path once, Kept paths left out), the same split the dialog speaks from.
    private static func theFooterIsTheConfirmationsSplit() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        tick(["user-caches", "downloads-old", "android-sdk"], in: clean)
        let sheet = review(clean)
        let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        let split = SmartCleanSelectedToClean.split(removal: removal, clean: clean)
        try check(sheet.footer == CleanCopy.splitLine(split), "the footer is the split line: \(String(describing: sheet.footer))")
        let labels = CleanCopy.splitParts(split).map(\.label)
        try check(labels.contains("Tool prune") && labels.contains(where: { $0 == "Frees" || $0 == "To the Trash" }), "its parts: \(labels)")
        try check(split.toFree.saturatingAdd(split.toTrash) == removal.deletedBytes.saturatingAdd(removal.trashBytes) && split.toPrune == 600,
                  "the parts add up to the selection: \(split)")
        tick([], in: clean)
        let none = review(clean)
        try check(none.footer == nil && !none.canClean, "nothing ticked: no split, and Clean is off")
    }

    /// D54: the sheet's tick and a group popover's (`CleanState.toggle(card:)`) write the one selection; each reads the other's.
    private static func theSheetsTicksAreTheSelection() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        tick([], in: clean)
        SmartCleanRefreshResults.perform(.tick(cardID: "user-caches"), in: clean, openReview: { _ in })
        try check(clean.selection == ["uc-1", "uc-2"], "the sheet's tick is the selection: \(clean.selection.sorted())")
        clean.toggle(card: "logs")
        let rows = Dictionary(review(clean).rows.map { ($0.id, $0.check) }, uniquingKeysWith: { first, _ in first })
        try check(rows["logs"] == .on && rows["user-caches"] == .on, "the sheet reads a tick made elsewhere: \(rows)")
        clean.toggle(candidate: "uc-1")
        let row = review(clean).rows.first { $0.id == "user-caches" }
        try check(row?.check == .mixed && row?.of != nil, "a part ticked reads x of y: \(String(describing: row))")
    }

    /// AC10, D28: the Trash alone asks "Empty the Trash?" with the app's message (`CleanCopy.confirmation` under the Trash's name and its
    /// reach sentence), "Empty Trash" red, and Cancel the default for Return and Escape.
    private static func theTrashAloneAsksToEmptyTheTrash() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        tick(["trash"], in: clean)
        let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        let scope = BoardReviewClean.scope(removal: removal, clean: clean)
        try check(scope.emptiesTrash && scope.name == "the Trash" && scope.candidateIDs == ["tr-1"], "the scope is the Trash: \(scope.name)")
        let (copy, _) = try await pressClean(clean, answer: false)
        guard let copy else { throw CheckFailure(message: "no dialog") }
        try check(copy.title == "Empty the Trash?" && copy.confirmLabel == "Empty Trash" && copy.isDestructive, "the title and the red button: \(copy)")
        try check(copy.message.hasPrefix("1 item · ") && copy.message.contains("from the Trash.") && copy.message.contains(CleanCopy.emptyTrashReach),
                  "the app's message, naming the Trash: \(copy.message)")
        try check(copy.cancelLabel == "Cancel" && ConfirmDialogPanel.cancelKeyCodes == [36, 76, 53], "Cancel takes Return and Escape")
        try check(clean.selection == ["tr-1"], "Cancel keeps the tick")
    }

    /// D29, D258: Smart Clean's arrow opens the sheet at its top.
    private static func theCleanTargetsOpenTheSheet() throws {
        let cards = BoardFixtureCards.cards([("xc", 900), ("models", 800), ("user-caches", 700), ("homebrew", 600), ("logs", 500), ("pkg", 400)])
        let board = BoardClean(phase: .results, cards: cards, lastScan: nil, pills: [:], now: Date())
        try check(board.smart.target == .smartClean, "the arrow: \(String(describing: board.smart.target))")
    }
}

extension BoardReviewTests {
    /// Build review, 2026-12-14: a preview that fails shows no dialog; the sheet says why in the app's words and Clean is off with that
    /// reason, never a press that does nothing.
    fileprivate static func aFailedPreviewSaysWhyAndHoldsClean() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        await engine.failPreview(with: .Busy)
        var shown = false
        BoardReviewClean.request(clean: clean, busy: false, present: { _, _, _, decide in shown = true; decide(false) })
        try await until { await !engine.previewRequests.isEmpty }
        for _ in 0..<40 { await Task.yield() }
        let sheet = review(clean)
        try check(!shown, "no dialog appeared")
        try check(sheet.notice != nil && sheet.notice == clean.error?.message, "the sheet says why: \(String(describing: sheet.notice))")
        try check(sheet.cleanHeld != nil, "Clean is off with a reason: \(String(describing: sheet.cleanHeld))")
    }

    /// Build review, 2026-12-14: a first scan that failed leaves nothing kept; the sheet says why and offers the tile's own start.
    fileprivate static func aFailedFirstScanSaysWhyAndOffersTheScan() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(universe())
        await engine.failDiscover(with: .Busy)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let sheet = review(clean)
        try check(sheet.body == .never && sheet.rows.isEmpty, "nothing found to list: \(sheet.body)")
        try check(sheet.notice != nil, "the failure is said: \(String(describing: sheet.notice))")
    }

    /// D267: a scan the person stopped is said in the header with no warning line, over the last scan's groups or with nothing kept; a
    /// failure after it warns again.
    fileprivate static func aStoppedScanIsNoWarning() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        await engine.failDiscover(with: .Cancelled)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let stopped = review(clean)
        try check(stopped.stopped && stopped.notice == nil, "no warning line: \(String(describing: stopped.notice))")
        try check(stopped.caption?.hasPrefix(BoardReview.scanStopped) == true,
                  "the header says it: \(stopped.caption ?? "nil")")
        await engine.failDiscover(with: .Busy)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let failed = review(clean)
        try check(!failed.stopped && failed.notice != nil, "a failed scan still warns: \(String(describing: failed.notice))")

        let (first, firstEngine, _, firstCleanup) = T.make()
        defer { firstCleanup() }
        await firstEngine.failDiscover(with: .Cancelled)
        await first.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let never = review(first)
        try check(never.body == .never && never.notice == nil && never.caption == BoardReview.scanStopped,
                  "nothing kept: \(never.caption ?? "nil")")
    }

    /// Release 0.17 B11: a tick changed while a Clean's preview loads used to drop that preview, so no dialog appeared, and the press then
    /// put the ticks from before it back: the item just unticked was ticked again, silently, for the next Clean to take. The sheet's ticks
    /// now lock while the preview loads, as they do while a run goes: a group's tick and an item's tick do nothing, the sheet says why,
    /// and the dialog that follows takes exactly what is ticked on screen.
    fileprivate static func ticksHoldStillWhileACleansPreviewLoads() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        tick(["user-caches", "logs"], in: clean)
        let before = clean.selection
        let asked = await engine.previewRequests.count
        await engine.holdPreviews()
        var shown: ConfirmationCopy?
        BoardReviewClean.request(clean: clean, busy: false, present: { _, copy, _, decide in shown = copy; decide(false) })
        try await until { await engine.heldPreviewCount == 1 }
        try check(clean.previewLoading, "the preview is loading")
        // The person unticks a group, then one item of another, while the preview loads.
        SmartCleanRefreshResults.perform(.tick(cardID: "logs"), in: clean, openReview: { _ in })
        let item = BoardReviewItems(clean: clean, cardID: "user-caches", home: "/u")?.items.first { $0.id == "uc-1" }
        guard let item else { throw CheckFailure(message: "the group lists uc-1") }
        BoardReviewItems.toggle(item, in: clean)
        // Select all (B12) is refused under the same lock.
        BoardReview.tickAll(in: clean)
        try check(clean.selection == before, "no tick changes while the preview loads: \(clean.selection.sorted())")
        try check(review(clean).locked == CleanReviewPanelModel.lockedReason, "the sheet says the ticks wait: \(String(describing: review(clean).locked))")
        await engine.releasePreviews()
        try await until { shown != nil }
        for _ in 0..<40 { await Task.yield() }
        let previews = await engine.previewRequests.dropFirst(asked)
        try check(previews.count == 1 && previews.last.map(Set.init) == before, "one preview, of the ticks on screen: \(Array(previews))")
        try check(clean.selection == before && !clean.previewLoading, "Cancel leaves the ticks as they were: \(clean.selection.sorted())")
        try check(review(clean).locked == nil, "the ticks unlock once the dialog is answered")
        SmartCleanRefreshResults.perform(.tick(cardID: "logs"), in: clean, openReview: { _ in })
        try check(clean.selection == ["uc-1", "uc-2"], "a tick works again: \(clean.selection.sorted())")
    }

    /// Release 0.17 B11, build review: something other than a tick can drop the preview while it loads (here the Settings switch for
    /// rebuilt items; also the idle days or a Kept rule). That opens the ticks before the press puts them back, so an item unticked then
    /// was ticked again. The press now puts back only the ticks still as it staged them: what changed since stays as it is.
    fileprivate static func aTickAfterAnotherDropOfThePreviewIsNotPutBack() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        tick(["user-caches", "logs"], in: clean)
        let before = clean.selection
        await engine.holdPreviews()
        var shown = false
        BoardReviewClean.request(clean: clean, busy: false, present: { _, _, _, decide in shown = true; decide(false) })
        try await until { await engine.heldPreviewCount == 1 }
        clean.setTrashesRebuilt(!clean.trashesRebuilt)
        try check(!clean.previewLoading && review(clean).locked == nil, "the switch dropped the preview and the ticks are open")
        let item = BoardReviewItems(clean: clean, cardID: "user-caches", home: "/u")?.items.first { $0.id == "uc-1" }
        guard let item else { throw CheckFailure(message: "the group lists uc-1") }
        BoardReviewItems.toggle(item, in: clean)
        try check(clean.selection == before.subtracting(["uc-1"]), "the person unticked uc-1: \(clean.selection.sorted())")
        await engine.releasePreviews()
        // The press answers on tasks of its own once the dropped preview returns.
        for _ in 0..<40 { await Task.yield() }
        try await Task.sleep(nanoseconds: 50_000_000)
        for _ in 0..<40 { await Task.yield() }
        try check(!shown, "no dialog: the preview it waited for was dropped")
        // The press has answered: its restore gave the scope back (`settleScope`), which nothing else in this check does.
        try check(clean.cleanScope == nil, "the press answered and gave its scope back: \(String(describing: clean.cleanScope))")
        try check(clean.selection == before.subtracting(["uc-1"]), "uc-1 stays unticked, the rest as before: \(clean.selection.sorted())")
    }

    /// Release 0.17 C6 on the board: the button adds a prune-only card's `up to` to its figure, so the headline of a preview that left a
    /// kept item out counts it the same way and says less only by what core left out.
    fileprivate static func theHeadlineFollowsAPreviewThatLeftAnItemOut() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        tick(["pkg", "android-sdk"], in: clean)
        func headline(_ bytes: UInt64) -> String {
            let amount = CleanFigure.amount(bytes, mark: .upTo).replacingOccurrences(of: " ", with: "\u{00A0}")
            return "Clean \(amount)?"
        }
        let asked = try await pressClean(clean, answer: false).copy
        try check(asked?.title == headline(1_500), "the button's figure while the preview agrees: \(String(describing: asked?.title))")
        await engine.configure { $0.addRule("/d/cargo/cg-2") }
        let left = try await pressClean(clean, answer: false).copy
        try check(left?.title == headline(1_000), "without the item a new rule keeps: \(String(describing: left?.title))")
    }

    /// A press whose every ticked item core keeps (rules made since the scan) has nothing to confirm: it says why instead of ending in
    /// silence, and the ticks come back.
    fileprivate static func aPreviewThatTakesNothingSaysWhy() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        tick(["pkg"], in: clean)
        let ticked = clean.selection
        try check(ticked == ["cg-1", "cg-2"], "the packages are ticked: \(ticked.sorted())")
        await engine.configure {
            $0.addRule("/d/cargo/cg-1")
            $0.addRule("/d/cargo/cg-2")
        }
        var shown = false
        var confirmed = false
        BoardReviewClean.request(clean: clean, busy: false, confirmed: { confirmed = true }, present: { _, _, _, _ in shown = true })
        try await until { clean.actions.notice != nil }
        for _ in 0..<40 { await Task.yield() }
        try check(!shown && !confirmed, "nothing to confirm, nothing ran")
        try check(clean.actions.notice?.tone == .warning, "the press is answered with a warning: \(String(describing: clean.actions.notice))")
        try check(clean.selection == ticked, "the ticks come back: \(clean.selection.sorted())")
    }

    /// B4 (D103): Clean Inside from the Startup disk sheet opens Review in place with a crumb back to the disk, shows the folder chip,
    /// names the folder in confirmation, never changes the Smart Clean tile's figures, and Find Large Files Here follows the disk sheet.
    fileprivate static func folderSmartCleanOpensFromDiskAndKeepsTile() async throws {
        let suite = "tinysift-board-review-folder-\(UUID().uuidString)"
        let store = UserDefaults(suiteName: suite)!
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            store.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: markers)
        }
        let cleanEngine = FakeFolderCleanEngine()
        let filesEngine = FakeLargeFilesEngine()
        let folderPath = NSHomeDirectory() + "/dev"
        await cleanEngine.home.useCategories([T.category("user-caches", candidates: [T.candidate("uc-1", size: 4_000_000_000, path: "/c/uc-1")])])
        await cleanEngine.folder.useCategories([T.category("node-modules", candidates: [T.candidate("nm-1", size: 2_000_000_000, path: "\(folderPath)/app/node_modules")])])
        let app = AppState(cleanEngine: cleanEngine, largeFilesEngine: filesEngine, markerDirectory: markers, cleanDefaults: store)
        await app.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let tileBefore = app.boardClean(now: Date())

        app.openDiskSheet()
        await app.openSmartClean(folder: folderPath, fromStorage: true)?.value
        try check(app.boardSheet == .review(.top), "Clean Inside opens Review in place: \(String(describing: app.boardSheet))")
        try check(app.boardTrail == [.disk], "Startup disk stays behind Review for Back: \(app.boardTrail)")
        try check(app.actions.notice == nil, "no not-yet toast posted: \(String(describing: app.actions.notice))")
        guard let folder = app.smartCleanFolder else { throw CheckFailure(message: "smartCleanFolder expected") }
        let sheet = BoardReview.make(clean: folder.clean, busy: false, now: Date(), xcode: .absent, folder: folder.display)
        try check(sheet.folder == "~/dev", "folder scope chip: \(String(describing: sheet.folder))")
        let removal = SmartCleanCards.make(clean: folder.clean, basis: folder.clean.cachedHeadroomBasis).selection
        let scope = BoardReviewClean.scope(removal: removal, clean: folder.clean, folder: folder.display)
        try check(scope.folder == "~/dev", "confirmation scope names the folder: \(String(describing: scope.folder))")
        let tileAfter = app.boardClean(now: Date())
        try check(tileAfter.smart.state == tileBefore.smart.state, "Smart Clean tile keeps whole Mac's figure")

        // Release 0.17 C3 on a folder: Back while the Clean's preview loads drops it, so the folder can be left at once.
        await cleanEngine.home.holdPreviews()
        folder.clean.setTicks(in: ["node-modules"], to: ["nm-1"])
        var asked = 0
        app.boardRequestClean(present: { _, _, _, decide in asked += 1; decide(false) })
        try await until { await cleanEngine.home.heldPreviewCount == 1 }
        try check(folder.clean.previewLoading, "the folder's preview is loading")
        app.boardBack()
        try check(app.boardSheet == .disk, "Back returns to the Startup disk sheet")
        try check(!folder.clean.holdsFolderPage && folder.clean.selection == ["nm-1"], "the Clean is dropped and the tick stays")
        await cleanEngine.home.releasePreviews()
        try await Task.sleep(nanoseconds: 50_000_000)
        try check(asked == 0 && folder.clean.pendingConfirmation == nil, "no confirmation over the disk sheet")
        app.leaveSmartCleanFolder()
        try check(app.smartCleanFolder == nil, "leaving returns to the whole Mac")

        await app.openLargeFiles(folder: folderPath, fromStorage: true)?.value
        try check(app.boardSheet == .largeFiles && app.boardTrail == [.disk] && app.largeFilesFolder?.path == folderPath,
                  "Find Large Files Here follows the disk sheet and scans the folder")
    }
}

/// Found cards by id and size, as the scenes' `BoardFixture.cards` builds them (that one is in scene builds only).
private enum BoardFixtureCards {
    static func cards(_ list: [(String, UInt64)]) -> [SmartCleanCard] {
        let families = Dictionary(CleanCatalog.smartCards.map { ($0.card.id, $0.family) }, uniquingKeysWith: { first, _ in first })
        return list.compactMap { id, bytes in
            families[id].map { family in
                SmartCleanCard(id: id, name: CleanCatalog.cardNames[id] ?? id, family: family, categoryIDs: [], available: CleanFigure(bytes: bytes),
                               availableBytes: bytes, selected: CleanFigure(bytes: 0), selectedBytes: 0, mark: .off)
            }
        }
    }
}
