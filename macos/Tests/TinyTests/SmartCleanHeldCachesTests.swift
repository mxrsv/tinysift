import Foundation
import TinyEngine

/// What an open app holds back on the Smart Clean sheet (spec 2026-12-25-held-app-caches, AC4 to AC7). Fakes only: no app is asked to quit,
/// no tool is stopped and nothing is cleaned.
@MainActor enum SmartCleanHeldCachesTests {
    static func run() async throws {
        try theLineSaysWhatCanBeDone()
        try nestedFoldersCountOnce()
        try await openAppsAreSaidOnceAndNeverCounted()
        try await theListNamesTheAppsOnlyWhenTheScanTicksNothing()
        try await anEmptyListOwnsWhatItSkipped()
        try onlyWhatAScanTicksCounts()
        try await theConfirmationNamesTheAppsItSkips()
        try manyAppsAreOneLineAndOneNameIsOneRow()
        try cleanAsksAgainOnlyWhenItsAnswerStands()
        try await cleanComesBackAfterTheScanUnlessTheSheetClosed()
        try anUnmeasuredFolderHasNoSize()
        try await aGoneAppScansItsCategoriesAndTicksWhatItHeld()
        try await aTickClearedBeforeTheAppOpenedStaysCleared()
        try aKeptFolderIsNotOffered()
        try await tinySiftNeverNamesItself()
        try await anAppTheSampleMissedIsNamed()
        try await nothingScansUnlessTheAppIsGone()
        try await cancelLeavesTheRestToScan()
        try await aToolIsStoppedOnlyThroughItsConfirmation()
        print("PASS: 19 held cache checks (the line's words and button for each state, nested folders once, open apps outside the list and "
              + "the total, named there only when the scan ticks nothing, an empty list that owns what it skipped, no app for what a scan never ticks, the confirmation with its apps, "
              + "one line until Show and one name in one row, every skipped one counted whether or not it can be closed, "
              + "its return after a quit and none after a Cancel or a closed sheet, no size where none was measured, only the held categories scanned with the freed "
              + "folders ticked and every other tick kept, a tick cleared before the app opened still cleared, a Kept folder never offered, TinySift's own never named, an app the process sample missed still named, no scan "
              + "after a refusal, Cancel starts no scan and offers one, Stop asks first)")
    }

    private typealias T = CleanTests
    private typealias Held = SmartCleanHeldCaches
    private struct CheckFailure: Error { let message: String; init(_ message: String) { self.message = message } }

    private static let chrome = "/c/Google/Chrome/Default/Cache"

    private static func held(_ category: FfiCleanCategory, _ folders: [(String, String, UInt64)]) -> FfiCleanCategory {
        var category = category
        category.held = folders.map { FfiHeldCache(path: $0.0, process: $0.1, sizeBytes: $0.2) }
        return category
    }

    /// App Caches with sccache and Chrome's folder held beside a free item, Browser Caches all held by Chrome, Logs free.
    private static func before() -> [FfiCleanCategory] {
        [held(T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1"), T.candidate("uc-2", size: 50, path: "/c/uc-2")]),
              [("/c/Mozilla.sccache", "sccache", 5_000), ("/c/Google", "Google Chrome", 3_000)]),
         held(T.category("browser-caches"), [(chrome, "Google Chrome", 2_000)]),
         T.category("user-logs", candidates: [T.candidate("lg-1", size: 300, path: "/l/lg-1")])]
    }

    /// Chrome has quit.
    private static func after() -> [FfiCleanCategory] {
        [held(T.category("user-caches", candidates: [T.candidate("uc-3", size: 100, path: "/c/uc-1"), T.candidate("uc-4", size: 50, path: "/c/uc-2"),
                                                     T.candidate("uc-5", size: 3_000, path: "/c/Google")]),
              [("/c/Mozilla.sccache", "sccache", 5_000)]),
         T.category("browser-caches", candidates: [T.candidate("bc-1", size: 2_000, path: chrome)]),
         T.category("user-logs", candidates: [T.candidate("lg-2", size: 300, path: "/l/lg-1")])]
    }

    private static func process(_ pid: UInt32, _ name: String, _ path: String) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: nil, startTime: 1, cpuPercent: 0, cpuMeasured: true,
                       memoryBytes: 1, executablePath: path, refusal: nil)
    }

    private static let running = [AppGroup(id: "chrome", name: "Google Chrome", bundlePath: "/Applications/Google Chrome.app", members: [
        process(1, "Google Chrome", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")])]

    private static func scanned() async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        await engine.useCategories(before())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (clean, engine, cleanup)
    }

    private static func review(_ clean: CleanState, _ flow: SmartCleanHeldFlow = SmartCleanHeldFlow()) -> BoardReview {
        BoardReview.make(clean: clean, busy: false, now: Date(), appName: OpenAppName { _ in nil }, xcode: .absent,
                         heldLine: { flow.line($0, running: running) }, adding: flow.adding)
    }

    private static func ticked(_ clean: CleanState) -> Set<String> {
        Set(clean.categories.flatMap(\.candidates).filter { clean.selection.contains($0.id) }.map(\.path))
    }

    private static func theLineSaysWhatCanBeDone() throws {
        func action(_ name: String, _ tool: FfiToolState?, gone: Bool = false) -> Held.Action { Held.action(name, running: running, tool: tool, gone: gone) }
        try check(action("Google Chrome", nil) == .quit, "an app with a window is quit")
        try check(action("sccache", nil) == .none && action("sccache", .stoppable) == .stop && action("sccache", .inUse(by: "cargo")) == .inUse,
                  "a tool waits for core's word, then stops unless a build uses it")
        try check(action("sccache", .unknown(detail: "x")) == .none && action("helper", .unsupported) == .none, "no answer, no button")
        try check(action("sccache", .notRunning) == .scan && action("Slack", .notRunning) == .scan
                  && action("Slack", nil, gone: true) == .scan, "gone since the scan: Scan, whoever closed it")
        try check(action("helper", .unsupported, gone: true) == .none, "it runs again: no Scan")
        func line(_ name: String, _ action: Held.Action, _ work: Held.Line.Work? = nil) -> [String?] {
            let line = Held.Line(held: .init(process: name, app: name, bytes: 1), action: action, working: work)
            return [line.text, line.button]
        }
        try check(line("Google Chrome", .quit) == ["Google Chrome is open", "Quit…"], "open")
        try check(line("Google Chrome", .quit, .quitting) == ["Quitting Google Chrome…", "Cancel"], "the wait")
        try check(line("sccache", .stop) == ["sccache runs in the background", "Stop…"], "background")
        try check(line("sccache", .inUse) == ["sccache is in use by a build", nil], "a build: no button")
        try check(line("helper", .none) == ["helper is open", nil], "nothing to press")
        try check(line("Slack", .scan) == ["Slack is closed", "Scan"], "closed")
    }

    private static func nestedFoldersCountOnce() throws {
        func folder(_ path: String, _ bytes: UInt64) -> FfiHeldCache { FfiHeldCache(path: path, process: "p", sizeBytes: bytes) }
        try check(Held.bytes([folder("/c/Google/Chrome", 2), folder("/c/Google", 3), folder("/c/Googler", 4), folder("/c/Google", 3)]) == 7,
                  "a folder inside another is part of it, a longer name is not")
    }

    /// AC4 on the app's side, behaviors 1 and 2.
    private static func openAppsAreSaidOnceAndNeverCounted() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let flow = SmartCleanHeldFlow()
        await flow.readTools(["sccache"]) { _ in .inUse(by: "cargo") }
        try check(Held.skipped(review(clean, flow).openApps) == "2 open apps skipped · \(CleanCopy.bytes(8_000))", "a tool in use is skipped too, and said")
        await flow.readTools(["sccache"]) { _ in .stoppable }
        let sheet = review(clean, flow)
        try check(sheet.rows.map(\.id) == ["logs", "user-caches"], "a group held whole is not listed: \(sheet.rows.map(\.id))")
        try check(!sheet.emptySections.flatMap(\.groups).contains { $0.id == "browser-caches" }, "nor said to hold nothing")
        try check(sheet.openApps.map(\.id) == ["sccache", "Google Chrome"] && sheet.openApps.map(\.line.held.bytes) == [5_000, 3_000],
                  "each app once, over its groups, largest first: \(sheet.openApps)")
        try check(sheet.openApps.last.map { Set($0.groups) } == ["App Caches", "Browser Caches"], "with its groups")
        try check(sheet.summary.map { $0.ticked > 0 && $0.ticked < 1 } == true, "what they hold is gray in the bar, as nothing ticks it")
        try check(Held.skipped(sheet.openApps) == "2 open apps skipped · \(CleanCopy.bytes(8_000))", Held.skipped(sheet.openApps) ?? "nil")
        try check(sheet.countWords.contains("2 of 2") && sheet.listedApps.isEmpty && sheet.sections?.openApps?.bytes == 8_000,
                  "one line for them all, no group of the count: \(sheet.countWords)")
        try check(sheet.canClean && sheet.cleanHeld == nil, "Clean works without quitting")
        try check(Held.name("sccache", appName: OpenAppName { _ in nil }) == "sccache", "a command keeps its own name")
    }

    private static func theListNamesTheAppsOnlyWhenTheScanTicksNothing() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        clean.setTicks(in: Set(clean.categories.map(\.id)), to: [])
        try check(review(clean).listedApps.isEmpty, "no word of them beside groups to tick: \(review(clean).listedApps)")
        var alone = before()
        alone[0].candidates = []
        alone[2].candidates = []
        await engine.useCategories(alone)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let nothing = review(clean)
        try check(nothing.body == .nothing && nothing.listedApps.map(\.id) == ["sccache", "Google Chrome"], "nothing else was found: \(nothing.body)")
        try check(!nothing.skipsUnsaid, "every one it skipped has a line")
        // A cache nothing can clean lists its group, with no box to tick.
        alone[2].locked = [FfiLockedCache(path: "/s/v3", reason: .noMatchingPnpm, sizeBytes: 1_000)]
        await engine.useCategories(alone)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let locked = review(clean)
        try check(locked.body == .groups && locked.listedApps.map(\.id) == ["sccache", "Google Chrome"], "nothing to tick: \(locked.rows.map(\.id))")
        // Right after a clean: only what waits for the person's own tick is left, so Clean is off and no confirmation can name the app.
        alone[2].locked = []
        alone.append(T.category("downloads-old", risk: .review, candidates: [T.candidate("dl-1", risk: .review, size: 700, path: "/d/old.zip")]))
        await engine.useCategories(alone)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let rest = review(clean)
        try check(rest.rows.map(\.id) == ["downloads-old"] && !rest.canClean && rest.listedApps.isEmpty && rest.sections?.openApps?.names == "sccache, Google Chrome",
                  "nothing ticked, one line for the apps: \(rest.rows.map(\.id)) \(String(describing: rest.sections))")
        // One group, two categories: a Kept rule holds what a scan ticks, and the archives beside it wait for the person.
        alone.append(T.category("xcode-caches", candidates: [T.candidate("xcc-1", size: 900, path: "/x/caches")]))
        alone.append(T.category("xcode-archives", risk: .review, candidates: [T.candidate("ar-1", risk: .review, size: 800, path: "/x/app.xcarchive")]))
        await engine.configure { $0.addRule("/x/caches") }
        await engine.useCategories(alone)
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        let kept = review(clean)
        try check(clean.protection.heldIDs == ["xcc-1"], "the rule holds it: \(clean.protection.heldIDs)")
        try check(!kept.canClean && kept.listedApps.isEmpty && kept.sections?.openApps?.names == "sccache, Google Chrome", "kept, so not ticked: \(kept.rows.map(\.id))")
    }

    /// An app whose files no scan ticks has no line, so an empty list never says all was looked at.
    private static func anEmptyListOwnsWhatItSkipped() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        for (id, app) in [("cargo", "cargo"), ("mail-attachments", "Mail")] {
            await engine.useCategories([T.category(id, status: .appRunning(app: app)), T.category("user-logs")])
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            let sheet = review(clean)
            // A scan ticks cargo's files, so its line says it was skipped, with no size; it never ticks Mail's.
            try check(sheet.body == .nothing && sheet.listedApps.map(\.id) == (id == "cargo" ? ["cargo"] : []) && sheet.skipsUnsaid
                      && sheet.nothingWords == BoardReviewGap.nothingInTheRest, "\(id): \(sheet.nothingWords)")
        }
        await engine.useCategories([T.category("user-logs")])
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(!review(clean).skipsUnsaid && review(clean).nothingWords == BoardClean.nothing, "nothing was skipped")
    }

    /// Offline Site Data is never ticked, so it is no reason to quit a browser and in no figure.
    private static func onlyWhatAScanTicksCounts() throws {
        let offline = held(T.category("browser-offline-data"), [("/c/Google/Offline", "Google Chrome", 9_000)])
        func apps(_ categories: [FfiCleanCategory]) -> [Held.OpenApp] {
            Held.apps(categories: categories, entries: CleanCatalog.smartCards, appName: OpenAppName { _ in nil }, line: { .init(held: $0, action: .quit) })
        }
        try check(apps([offline]).isEmpty, "nothing of it would be cleaned")
        let both = [held(T.category("browser-caches"), [(chrome, "Google Chrome", 2_000)]), offline]
        try check(apps(both).map(\.line.held.bytes) == [2_000] && apps(both).first?.groups == ["Browser Caches"], "only the caches: \(apps(both))")
        try check(Held.skipped(apps(both)) == "1 open app skipped · \(CleanCopy.bytes(2_000))", "and the line agrees")
        // Skipped whole and not measured: named without a size.
        let editors = T.category("vscode", status: .appRunning(app: "Code"))
        try check(apps([editors]).map(\.line.held.bytes) == [nil] && Held.skipped(apps([editors])) == "1 open app skipped", "no size, no figure")
        try check(Held.skipped(apps(both + [editors])) == "2 open apps skipped · at least \(CleanCopy.bytes(2_000))", "one unsized: a lower bound")
    }

    private static func theConfirmationNamesTheAppsItSkips() async throws {
        let (clean, _, cleanup) = await scanned()
        defer { cleanup() }
        let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        let scope = BoardReviewClean.scope(removal: removal, clean: clean)
        let base = CleanCardsConfirmation.copy(SmartCleanSelectedToClean.confirmationBase(removal: removal, clean: clean), scope: scope)
        try check(base.title.contains("450") && !base.message.contains("the selected groups"), "the title says how much: \(base)")
        let flow = SmartCleanHeldFlow()
        await flow.readTools(["sccache"]) { _ in .inUse(by: "cargo") }
        let asked = Held.confirmation(base, apps: review(clean, flow).openApps, added: "Added", note: "Still open", icon: { $0 })
        try check(asked.apps.map(\.id) == ["sccache", "Google Chrome"] && asked.apps.map(\.button) == ["", "Quit…"]
                  && asked.apps.last?.icon == "Google Chrome", "a tool a build uses has a row and no button: \(asked.apps)")
        try check(asked.apps.first?.caption.hasPrefix("In use by a build") == true, "and says why: \(asked.apps)")
        let unknown = Held.confirmation(base, apps: review(clean).openApps)
        try check(unknown.appsLine == asked.appsLine && unknown.apps.map(\.button) == ["", "Quit…"], "so has one nothing is known of: \(unknown.apps)")
        try check(asked.message == base.message && asked.appsLine == "2 open apps skipped · \(CleanCopy.bytes(8_000))" && asked.title == base.title && asked.confirmLabel == base.confirmLabel
                  && asked.isDestructive == base.isDestructive, "it says they are skipped and asks the same thing: \(asked)")
        try check(asked.added == "Added" && asked.appsNote == "Still open", "with what the last one did")
        try check(Held.confirmation(base, apps: []) == base, "no open app, no other word")
        var trash = base
        trash.sections = [ConfirmationCopy.Section(title: "In the Trash", amount: "1 KB", count: 1, bytes: 1_000)]
        try check(Held.confirmation(trash, apps: review(clean, flow).openApps) == trash, "nor when only the Trash is emptied")
        var ticking = asked
        ticking.tick = ConfirmationCopy.Tick(label: "l", note: "n", startsOn: false, ids: ["dl-1"], title: "t", message: "m", confirmLabel: "Clean", rows: [])
        let ticked = ticking.ticked
        try check(ticked.title == "t" && ticked.apps == asked.apps && ticked.appsLine == asked.appsLine && ticked.added == "Added"
                  && ticked.appsNote == "Still open", "ticking the box to delete for good keeps the open apps: \(ticked)")
        for (response, runs, forGood) in [(ConfirmResponse.cancel, false, false), (.confirm, true, false), (.confirmTicked, true, true),
                                          (.closeApp("Google Chrome", unticked: false), false, false)] {
            var ran: Bool?, told = false
            ConfirmDialog.answer(response, ticked: { told = true }, finish: { ran = $0 })
            try check(ran == runs && told == forGood, "only the action's own button cleans: \(response)")
        }
        let folder = BoardReviewClean.scope(removal: removal, clean: clean, folder: "~/Developer")
        try check(!folder.leadsWithFigure, "a folder's names the folder")
    }

    /// Seven open apps, `claude` and `Claude` among them, are one line and six rows behind its Show.
    private static func manyAppsAreOneLineAndOneNameIsOneRow() throws {
        let sizes: [(String, UInt64)] = [("claude", 37), ("Slack", 873), ("Claude", 14), ("Figma", 253), ("Notion", 63), ("Code", 23), ("Winch", 8)]
        let category = held(T.category("user-caches"), sizes.map { ("/c/\($0.0)-\($0.1)", $0.0, $0.1) })
        func apps(_ categories: [FfiCleanCategory], _ action: @escaping (String) -> Held.Action = { _ in .quit }) -> [Held.OpenApp] {
            Held.apps(categories: categories, entries: CleanCatalog.smartCards, appName: OpenAppName { _ in nil },
                      line: { .init(held: $0, action: action($0.process)) })
        }
        let six = apps([category])
        try check(six.map(\.id) == ["Slack", "Figma", "Notion", "Claude", "Code", "Winch"], "largest first: \(six.map(\.id))")
        try check(six[3].line.held.bytes == 51 && six[3].line.held.others == ["claude"] && six[3].groups == ["App Caches"], "one Claude: \(six[3])")
        try check(Held.skipped(six) == "6 open apps skipped · \(CleanCopy.bytes(1_271))", "one line counts all of it")
        let gone = apps([category]) { _ in .scan }
        try check(gone[3].line.held.others == ["claude"], "still one once both are closed")
        let base = ConfirmationCopy(title: "Clean?", message: "m", confirmLabel: "Clean", isDestructive: true)
        let asked = Held.confirmation(base, apps: six), back = Held.confirmation(base, apps: six, open: true)
        try check(asked.message == "m" && asked.apps.count == 6 && !asked.appsOpen && back.appsOpen, "the apps wait for Show, unless it was pressed")
        // A command in a terminal is not the app of that name.
        let apart = apps([category]) { $0 == "claude" ? .none : .quit }
        try check(apart.first { $0.id == "Claude" }?.line.held.bytes == 14 && apart.contains { $0.id == "claude" }, "apart: \(apart.map(\.id))")
        let whole = T.category("vscode", status: .appRunning(app: "claude"))
        try check(Held.scope(of: six[3].line.held.processes, in: [category, whole, T.category("user-logs")]) == ["user-caches", "vscode"],
                  "both are scanned again")
    }

    private static func cleanAsksAgainOnlyWhenItsAnswerStands() throws {
        try check(Held.asksAgain(after: .scanned, refused: nil) && Held.asksAgain(after: .nothingHeld, refused: nil)
                  && Held.asksAgain(after: .notClosed, refused: .declined) && Held.asksAgain(after: .notClosed, refused: .stillOpen), "it comes back")
        try check(!Held.asksAgain(after: .notClosed, refused: .blocked) && !Held.asksAgain(after: .cancelled, refused: nil)
                  && !Held.asksAgain(after: .notScanned, refused: nil), "not over another question, a Cancel or a stopped scan")
        try check(Held.stayedOpen("Slack", .stillOpen) != nil && Held.stayedOpen("Slack", .declined) == nil
                  && Held.stayedOpen("Slack", .refused("why")) == "why", "why it is open, unless the person said no")
        try check(Held.added(from: "Slack", bytes: 0) == nil
                  && Held.added(from: "Slack", bytes: 2_000) == "Added \(CleanCopy.bytes(2_000)) from Slack", "what it added")
        let all = Set(after().flatMap(\.candidates).map(\.id))
        try check(Held.freed(by: ["Google Chrome"], before: before(), now: after(), ticked: all) == 3_000,
                  "its folders once, and no other item ticked meanwhile")
        try check(Held.freed(by: ["Google Chrome"], before: before(), now: after(), ticked: ["uc-3", "lg-2"]) == 0, "none of it ticked")
        let skipped = [T.category("browser-caches", status: .appRunning(app: "Google Chrome"))]
        try check(Held.freed(by: ["Google Chrome"], before: skipped, now: after(), ticked: all) == 2_000, "a category kept back whole")
    }

    /// With no window to hold the dialog the board says it could not ask: that word is the sign that Clean came back.
    private static func cleanComesBackAfterTheScanUnlessTheSheetClosed() async throws {
        for closes in [false, true] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-held-\(UUID().uuidString)")
            let suite = "tinysift-held-\(UUID().uuidString)"
            guard let defaults = UserDefaults(suiteName: suite) else { throw CheckFailure("no defaults") }
            defer {
                defaults.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: directory)
            }
            let engine = FakeCleanEngine()
            await engine.useCategories(before())
            let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
            await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            state.openReviewSheet()
            await engine.useCategories(after())
            let line = Held.Line(held: .init(process: "Google Chrome", app: "Google Chrome", bytes: 3_000), action: .scan)
            state.boardCloseHeld(line, in: state.clean, asksAgain: true)
            if closes { state.boardSheet = nil }
            for _ in 0..<400 where state.heldFlow.work != nil { try await Task.sleep(nanoseconds: 5_000_000) }
            for _ in 0..<(closes ? 20 : 400) where state.clean.error == nil { try await Task.sleep(nanoseconds: 5_000_000) }
            let removed = await engine.callLog.contains("execute")
            try check(!removed && ticked(state.clean).contains(chrome), "nothing is cleaned and what it held is ticked")
            try check((state.clean.error?.message == ActionCopy.confirmationUnavailable.text) == !closes,
                      "closes \(closes): \(String(describing: state.clean.error))")
        }
    }

    /// Core names a held folder in every scan and measures it only when asked: with no size the line shows none, never "Zero KB".
    private static func anUnmeasuredFolderHasNoSize() throws {
        let unmeasured = [held(T.category("user-caches"), [("/c/Google", "Google Chrome", 0)])]
        let lines = Held.byCard(categories: unmeasured, entries: CleanCatalog.smartCards, appName: OpenAppName { _ in nil })
        try check(lines.values.flatMap { $0 }.map(\.bytes) == [nil], "an unmeasured folder has no size: \(lines)")
    }

    /// A folder unticked while listed, then held by its app, comes back unticked; so does one in a category skipped whole. One that
    /// was only never ticked, since a rescan ticks nothing new, is ticked once its app lets go.
    private static func aTickClearedBeforeTheAppOpenedStaysCleared() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        await engine.useCategories(after())
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        clean.toggle(candidate: "uc-5")
        clean.toggle(candidate: "bc-1")
        await engine.useCategories(before())
        for _ in 0..<2 { await clean.scan(categoryIDs: ["user-caches", "browser-caches"])?.value }
        await engine.useCategories(after())
        await clean.scan(categoryIDs: ["user-caches", "browser-caches"])?.value
        try check(ticked(clean) == ["/c/uc-1", "/c/uc-2", "/l/lg-1"], "cleared by hand: \(ticked(clean))")

        var skipped = after()
        skipped[1] = T.category("browser-caches", status: .appRunning(app: "Google Chrome"))
        for categories in [skipped, after()] {
            await engine.useCategories(categories)
            await clean.scan(categoryIDs: ["browser-caches"])?.value
        }
        try check(!ticked(clean).contains(chrome), "cleared, then its whole category skipped: \(ticked(clean))")

        let (fresh, other, _, end) = T.make()
        defer { end() }
        var without = after()
        without[0].candidates.removeAll { $0.path == "/c/Google" }
        await other.useCategories(without)
        await fresh.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        await other.useCategories(after())
        await fresh.scan(categoryIDs: ["user-caches"])?.value
        try check(!ticked(fresh).contains("/c/Google"), "a rescan ticks nothing new")
        for categories in [before(), after()] {
            await other.useCategories(categories)
            await fresh.scan(categoryIDs: ["user-caches"])?.value
        }
        try check(ticked(fresh).contains("/c/Google"), "nobody cleared it, so it is ticked once Chrome is gone: \(ticked(fresh))")
    }

    private static func aKeptFolderIsNotOffered() throws {
        func rule(_ path: String) -> FfiProtectionRule { FfiProtectionRule(id: path, path: path, scope: .directory, pathExists: true) }
        for path in ["/c/Google", "/c", "/c/Google/Chrome"] {
            let left = Held.withoutKept(before(), rules: [rule(path)])[0].held.map(\.process)
            try check(left == (path == "/c" ? [] : ["sccache"]), "\(path): \(left)")
        }
        try check(Held.withoutKept(before(), rules: [rule("/c/Goo")])[0].held.count == 2, "a rule beside it keeps nothing")
    }

    /// Core reports TinySift's own cache folder as held by TinySift, which runs in every scan. It is no app to quit, and in no count or size.
    private static func tinySiftNeverNamesItself() async throws {
        let own = ProcessInfo.processInfo.processName
        let group = AppGroup(id: "own", name: "TinySift", bundlePath: "/Applications/TinySift.app", members: [
            process(2, own, "/Applications/TinySift.app/Contents/MacOS/\(own)")])
        let cases: [[(String, String, UInt64)]] = [[], [("/c/Google", "Google Chrome", 3_000)]]
        for others in cases {
            let (clean, engine, _, cleanup) = T.make()
            defer { cleanup() }
            await engine.useCategories([held(T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1")]),
                                             [("/c/com.mxrsv.tinysift", own, 283)] + others)])
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            let flow = SmartCleanHeldFlow()
            let sheet = BoardReview.make(clean: clean, busy: false, now: Date(), appName: OpenAppName { _ in nil }, xcode: .absent,
                                         heldLine: { flow.line($0, running: running + [group]) })
            try check(sheet.openApps.map(\.id) == others.map { $0.1 }, "only other apps: \(sheet.openApps.map(\.id))")
            try check(Held.skipped(sheet.openApps) == (others.isEmpty ? nil : "1 open app skipped · \(CleanCopy.bytes(3_000))"),
                      "its size is in no figure: \(Held.skipped(sheet.openApps) ?? "nil")")
        }
    }

    /// The process sample is older than Chrome, which macOS lists as open: the confirmation still names it with its size, and its Quit reads
    /// it again. The app is made up and not running, so nothing can be asked to quit.
    private static func anAppTheSampleMissedIsNamed() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-held-\(UUID().uuidString)")
        let suite = "tinysift-held-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { throw CheckFailure("no defaults") }
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let name = "Tiny Check Browser", bundle = "/nonexistent/\(name).app"
        let engine = FakeCleanEngine()
        await engine.useCategories([held(T.category("user-caches", candidates: [T.candidate("uc-1", size: 100, path: "/c/uc-1")]),
                                         [("/c/Check", name, 2_000)])])
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        // Core's word is that the process runs and is no tool to stop.
        await state.heldFlow.readTools([name]) { _ in .unsupported }
        func open(_ executable: String) -> [Held.OpenApp] {
            state.runningApps = { [RunningApp(pid: 999_999, name: name, executablePath: executable)] }
            return state.boardOpenApps(in: state.clean, running: state.openAppGroups())
        }
        try check(state.groups.isEmpty, "the sample has not seen it")
        let helper = open("\(bundle)/Contents/Frameworks/Other.app/Contents/MacOS/\(name)")
        try check(helper.first?.line.action == Held.Action.none && Held.skipped(helper) == "\(name) skipped · \(CleanCopy.bytes(2_000))",
                  "a helper is no app to quit, and is still counted: \(helper)")
        let apps = open("\(bundle)/Contents/MacOS/\(name)")
        try check(Held.skipped(apps) == "1 open app skipped · \(CleanCopy.bytes(2_000))", "named with its size: \(apps)")
        try check(apps.first?.line.action == .quit, "and with its Quit")
        guard let line = apps.first?.line else { return }
        let before = await engine.callLog.count
        state.boardCloseHeld(line, in: state.clean)
        for _ in 0..<400 where state.heldFlow.work != nil { try await Task.sleep(nanoseconds: 5_000_000) }
        let after = await engine.callLog.count
        try check(state.heldFlow.work == nil && state.actions.pending == nil && after == before, "macOS does not list it: no question and no scan")
        // It closed while the line stood: nothing to ask, and what it held is scanned.
        await engine.setToolState(.notRunning)
        state.boardCloseHeld(line, in: state.clean)
        for _ in 0..<400 where state.heldFlow.work != nil { try await Task.sleep(nanoseconds: 5_000_000) }
        let scans = await engine.callLog.count
        try check(state.heldFlow.work == nil && state.actions.pending == nil && scans > after, "closed: scanned without a question")
    }

    private static func line(_ name: String, in clean: CleanState, _ flow: SmartCleanHeldFlow) throws -> Held.Line {
        guard let line = review(clean, flow).openApps.first(where: { $0.id == name })?.line else { throw CheckFailure("no line for \(name)") }
        return line
    }

    private static func scan(_ clean: CleanState) -> @MainActor ([String]) async -> Bool {
        { ids in
            guard let task = clean.scan(categoryIDs: ids) else { return false }
            await task.value
            return !clean.scanCancelled && !clean.scanFailed
        }
    }

    /// AC5.
    private static func aGoneAppScansItsCategoriesAndTicksWhatItHeld() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        // The person cleared one item and the logs: neither comes back ticked.
        clean.toggle(candidate: "uc-2")
        clean.toggle(candidate: "lg-1")
        try check(ticked(clean) == ["/c/uc-1"], "the start: \(ticked(clean))")
        await engine.useCategories(after())
        let flow = SmartCleanHeldFlow()
        var waiting: BoardReview?
        await flow.start(try line("Google Chrome", in: clean, flow), groups: "Browser Caches", categories: { clean.categories }, close: { action in
            waiting = review(clean, flow)
            return action == .quit
        }, scan: scan(clean))?.value
        try check(waiting?.footerWords == "Adding Browser Caches" && waiting?.cleanHeld != nil, "Clean waits and the footer says for what")
        try check(waiting?.openApps.first { $0.id == "Google Chrome" }?.line.working == .quitting, "the line waits")
        let asked = await engine.requestedOptions.last?.categories ?? []
        try check(Set(asked) == ["user-caches", "browser-caches"], "only what Chrome held is scanned: \(asked)")
        let measured = await engine.requestedOptions.map(\.measureHeld)
        try check(measured.allSatisfy { $0 }, "every scan asks for the held folders' sizes: \(measured)")
        try check(ticked(clean) == ["/c/uc-1", "/c/Google", chrome], "what it held is ticked, every other tick is as it was: \(ticked(clean))")
        try check(flow.work == nil && flow.gone.isEmpty, "the flow ends")
        let calls = await engine.callLog
        try check(!calls.contains { $0.hasPrefix("remove") || $0.hasPrefix("preview") }, "nothing is cleaned or asked: \(calls)")
    }

    /// AC6.
    private static func nothingScansUnlessTheAppIsGone() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        let start = ticked(clean), scans = await engine.requestedOptions.count
        let flow = SmartCleanHeldFlow()
        await flow.start(try line("Google Chrome", in: clean, flow), groups: "Browser Caches", categories: { clean.categories },
                         close: { _ in false }, scan: scan(clean))?.value
        let now = await engine.requestedOptions.count
        try check(now == scans && ticked(clean) == start && flow.work == nil && flow.gone.isEmpty, "a quit that was declined, refused or timed out scans nothing")
        let back = try line("Google Chrome", in: clean, flow)
        try check(back.action == .quit, "the line returns")
    }

    private static func cancelLeavesTheRestToScan() async throws {
        let (clean, engine, cleanup) = await scanned()
        defer { cleanup() }
        let scans = await engine.requestedOptions.count
        let flow = SmartCleanHeldFlow()
        var stopped = false
        await flow.start(try line("Google Chrome", in: clean, flow), groups: "Browser Caches", categories: { clean.categories }, close: { _ in
            flow.cancel(stopScan: { stopped = true })
            return true
        }, scan: scan(clean))?.value
        let now = await engine.requestedOptions.count
        try check(now == scans && !stopped && flow.work == nil, "Cancel during the wait starts no scan and stops none")
        try check(Held.action("Google Chrome", running: [], tool: nil, gone: flow.gone.contains("Google Chrome")) == .scan, "an app gone after it offers Scan")
    }

    /// AC7 on the app's side; core's checks are its own tests.
    private static func aToolIsStoppedOnlyThroughItsConfirmation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-held-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        for (answer, isGone) in [(FfiToolStop.stopped, true), (.refused(state: .inUse(by: "cargo")), false), (.stillRunning, false)] {
            let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, stopTool: { _ in answer },
                                      marker: InFlightMarker(directory: directory))
            async let stopped = AppQuitControl.stop(tool: "sccache", actions: actions)
            while actions.pending == nil { await Task.yield() }
            guard let request = actions.pending else { throw CheckFailure("no question") }
            try check(request.title == "Stop sccache?" && request.message == "The next Rust build starts it again.", request.title)
            actions.confirm(request)
            let result = await stopped
            try check(result.appIsGone == isGone && (isGone || result != .declined), "\(answer): \(result)")
        }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, stopTool: { _ in .stopped },
                                  marker: InFlightMarker(directory: directory))
        async let declined = AppQuitControl.stop(tool: "sccache", actions: actions)
        while actions.pending == nil { await Task.yield() }
        actions.cancel()
        let result = await declined
        try check(result == .declined, "Cancel stops nothing")
    }
}
