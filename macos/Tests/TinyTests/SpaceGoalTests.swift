import Foundation
import TinyEngine

/// The space goal (widget-board D371): the sizes a query names, what Search says of them, the sheet's line, and that only Add ticks. Fakes
/// only: core's pick is scripted and nothing is cleaned.
@MainActor enum SpaceGoalTests {
    static func run() async throws {
        defer { SpaceGoalSwitch.override = nil }
        SpaceGoalSwitch.override = true
        try aSizeIsAGoal()
        try otherWordsAreNot()
        try aGoalReadsAsTyped()
        try searchTellsWhereItStands()
        try searchSaysWhatIsNotKnown()
        try notEnoughLooksFurther()
        try await coreIsAskedOverWhatTheSheetOffers()
        try await onlyAddTicks()
        try await aNewScanDropsTheAnswer()
        try await theSheetOpensAtTheGoal()
        try theSwitchTurnsItOff()
        print("PASS: 11 space goal checks (sizes typed in several ways, no goal in a port or a name, written back as typed, a goal with its bar and groups, "
              + "nothing promised before a scan or an answer, where else to look, core asked for what the ticks leave, the costly last, Add alone ticks, "
              + "a new scan drops the answer, the sheet at its goal, nothing with the switch off)")
    }

    private typealias T = CleanTests
    private typealias Sources = SearchCommandSources
    private static let gb: UInt64 = 1_000_000_000

    // MARK: Typed

    private static func aSizeIsAGoal() throws {
        func meant(_ query: String, _ goal: SpaceGoal) throws {
            let parsed = SpaceGoal.parse(query)
            try check(parsed?.first == goal && parsed?.count == 2, "\(query): \(String(describing: parsed))")
        }
        for query in ["40 GB", "40gb", " 40  gb ", "40 gb free", "I need 40 GB", "make 40 GB free", "40g", "need 40 gigs of space"] { try meant(query, .free(40 * gb)) }
        for query in ["40 GB more", "free up 40 GB", "free 40gb", "clean 40 GB", "delete 40 gb", "another 40 GB", "free up 40 GB more"] { try meant(query, .more(40 * gb)) }
        try meant("1.5 TB", .free(1_500 * gb))
        try meant("1,5 tb", .free(1_500 * gb))
        try meant("0.500 GB", .free(gb / 2))
        try meant("1,000 GB", .free(1_000 * gb))
        try meant("500 MB", .free(gb / 2))
    }

    private static func otherWordsAreNot() throws {
        for query in ["", "40", "8080", "gb", "40 GB model", "llama 40 GB", "40 apps", "0 GB", "-4 GB", "1.2.3 GB", "40. GB", "999999 TB", "simulator", "4k video 40 gb"] {
            try check(SpaceGoal.parse(query) == nil, "\(query) is no goal: \(String(describing: SpaceGoal.parse(query)))")
        }
    }

    private static func aGoalReadsAsTyped() throws {
        let english = Locale(identifier: "en_US")
        try check(SpaceGoal.words(40 * gb, locale: english) == "40 GB" && SpaceGoal.words(1_500 * gb, locale: english) == "1.5 TB", "no empty decimal")
        try check(SpaceGoal.words(gb / 2, locale: english) == "500 MB", "a whole number of MB stays: \(SpaceGoal.words(gb / 2, locale: english))")
        try check(SpaceGoal.words(100 * gb, locale: english) == "100 GB" && SpaceGoal.words(40 * gb, locale: Locale(identifier: "vi_VN")) == "40 GB", "nor in another locale")
        try check(SpaceGoal.free(40 * gb).gap(free: 15 * gb) == 25 * gb && SpaceGoal.free(10 * gb).gap(free: 15 * gb) == 0, "what is free counts toward a total")
        try check(SpaceGoal.more(40 * gb).gap(free: 15 * gb) == 40 * gb, "and not toward more")
    }

    // MARK: Search

    private static func reading(_ target: UInt64, ticked: UInt64, whole: UInt64, adds: Set<String> = []) -> SpaceGoalReading {
        SpaceGoalReading(target: target, free: 15 * gb, ticked: ticked, whole: whole, adds: adds, groups: [
            .init(id: "user-caches", name: "App Caches", bytes: ticked), .init(id: FoundMore.simulatorsID, name: "Simulators", bytes: whole - ticked, suggested: true),
        ].filter { $0.bytes > 0 })
    }

    private static func sources(_ readings: [SpaceGoal: SpaceGoalReading] = [:], clean: Sources.SmartClean = .init(phase: .results, found: "28 GB", cleanable: true)) -> Sources {
        var sources = Sources()
        sources.smartClean = clean
        sources.trash = .init(size: "3.1 GB", items: 214)
        sources.goal = .init(free: 15 * gb, total: 494 * gb, readings: readings, places: [
            .init(screen: .largeFiles, title: "Large Files", found: "48.3 GB"), .init(screen: .projects, title: "Projects", found: nil),
        ])
        return sources
    }

    private static func rows(_ query: String, _ sources: Sources) -> [SearchItem] {
        SearchCommands.results(SearchSampleData.sources(), sources, query: query).items
    }

    private static func searchTellsWhereItStands() throws {
        let reached = reading(40 * gb, ticked: 21 * gb, whole: 29 * gb, adds: ["sr-1"])
        let found = rows("40 GB", sources([.free(40 * gb): reached]))
        try check(found.prefix(2).map(\.id) == ["goal:free", "goal:more"] && found[0].group == .cleanup, "both meanings, first: \(found.map(\.id))")
        guard let about = found[0].about, let meter = about.meter else { throw CheckFailure("the goal has a bar") }
        try check(about.facts.map(\.label) == ["App Caches", "Simulators"] && about.facts.allSatisfy { $0.symbol != nil }, "its groups: \(about.facts)")
        try check(meter.now + meter.gain > meter.goal && meter.now + meter.gain < 1, "the bar passes its goal: \(meter)")
        try check(found[0].opens == .run(.reviewForGoal(40 * gb), "Review in Smart Clean…"), "Return opens the sheet: \(found[0].opens)")
        try check(found[1].opens == .run(.reviewForGoal(55 * gb, more: 40 * gb), "Review in Smart Clean…"), "more counts from now: \(found[1].opens)")
        try check(rows("delete 40 GB", sources()).first?.id == "goal:more", "a verb before a size uninstalls nothing")
        for action in found.prefix(2).flatMap(\.sideActions) {
            guard case .run(let command, _) = action else { continue }
            switch command {
            case .reviewForGoal, .scanForGoal, .reviewSmartClean, .type: break
            default: throw CheckFailure("a goal only opens and scans: \(command)")
            }
        }
        // Enough already: Return asks for more, in words that are a goal again.
        let enough = rows("10 GB", sources())[0]
        guard case .run(.type(let words), _) = enough.opens else { throw CheckFailure("enough already: \(enough.opens)") }
        try check(SpaceGoal.parse(words)?.first == .more(10 * gb) && enough.value == nil, "it types what it offers: \(words)")
        for (query, bytes) in [("1.25 GB", 1_250_000_000), ("1.1250 GB", 1_125_000_000)] as [(String, UInt64)] {
            guard case .run(.type(let words), _) = rows(query, sources())[0].opens else { throw CheckFailure("\(query) is free already") }
            try check(SpaceGoal.parse(words)?.first == .more(bytes), "\(query) is typed back as it is: \(words)")
        }
        try check(rows("900 GB", sources())[0].about?.status == "More than this disk holds", "no promise past the disk")
    }

    private static func searchSaysWhatIsNotKnown() throws {
        let waiting = rows("40 GB", sources())[0]
        try check(waiting.about?.meter == nil && waiting.about?.facts.count == 1, "core has not answered: the free space alone")
        let answer = [SpaceGoal.free(40 * gb): reading(40 * gb, ticked: 29 * gb, whole: 29 * gb)]
        for clean in [Sources.SmartClean(), .init(phase: .results, found: "28 GB"), .init(phase: .results, failed: true, cleanable: true)] {
            let row = rows("40 GB", sources(answer, clean: clean))[0]
            guard case .run(.scanForGoal(40_000_000_000, _), _) = row.opens else { throw CheckFailure("it scans first: \(row.opens)") }
            try check(row.about?.meter == nil && row.extra == [.run(.reviewSmartClean, "Open Smart Clean")], "and says no figure")
        }
        try check(rows("40 GB", sources(answer, clean: .init(phase: .scanning)))[0].about?.status == "Smart Clean is scanning now", "a scan runs")
        // A setting the results depend on changed: they say nothing now.
        var dropped = sources(answer)
        dropped.goal?.needsScan = true
        guard case .run(.scanForGoal, _) = rows("40 GB", dropped)[0].opens else { throw CheckFailure("dropped results are scanned again") }
        // The disk was not read: the words find what they find, as before.
        var none = sources()
        none.goal = nil
        try check(!rows("40 GB", none).contains { $0.id.hasPrefix("goal:") }, "no goal without a disk")
    }

    private static func notEnoughLooksFurther() throws {
        let short = reading(100 * gb, ticked: 21 * gb, whole: 29 * gb, adds: ["sr-1"])
        let results = SearchCommands.results(SearchSampleData.sources(), sources([.free(100 * gb): short]), query: "100 GB")
        guard let more = results.sections.first(where: { $0.group == .elsewhere }) else { throw CheckFailure("it says where else to look") }
        try check(more.items.map(\.title) == ["Large Files", "Projects", "Empty Trash…"], "\(more.items.map(\.title))")
        try check(results.items[0].about?.facts.last?.label == "Still missing" && results.items[0].about?.meter == nil, "and what is missing")
        let covered = SearchCommands.results(SearchSampleData.sources(), sources([.free(40 * gb): reading(40 * gb, ticked: 29 * gb, whole: 29 * gb)]), query: "40 GB")
        // A little for the Trash is not the way to the goal; enough of it is.
        func note(trash: UInt64) -> String? {
            var some = short
            some.toTrash = trash
            return rows("100 GB", sources([.free(100 * gb): some]))[0].about?.note
        }
        try check(note(trash: gb)?.contains("places on the left") == true && note(trash: 60 * gb) == SpaceGoalStrip.trashLine + ".", "\(note(trash: gb) ?? "")")
        try check(!covered.sections.contains { $0.group == .elsewhere }, "not when it is enough")
    }

    // MARK: The sheet

    /// App Caches 20 GB, ticked; npm 5 GB with no tick left; a simulator system in use 8 GB, which the scan never ticks; an unavailable simulator.
    private static func found() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [T.candidate("uc-1", size: 20 * gb, path: "/c/uc-1")]),
            T.category("npm", candidates: [T.candidate("npm-1", size: 5 * gb, path: "/u/.npm/_cacache")], comesBack: .redownload),
            T.category("simulator-runtimes", risk: .review, desktop: .requestRemoval, candidates: [
                T.candidate("sr-1", risk: .review, size: 8 * gb, path: "<simulator-runtime:1>", evidence: [CleanRemovalTests.runtimeEvidence, .simulatorsUse(count: 2)]),
            ], comesBack: .redownload),
            T.category("simulator-devices", desktop: .removeWithTool, candidates: [T.candidate("sd-1", size: gb, path: "<simulator-device:1>")]),
        ]
    }

    private static func make() async -> (AppState, FakeCleanEngine, () -> Void) {
        let name = "tinysift-space-goal-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let engine = FakeCleanEngine()
        await engine.useCategories(found())
        let state = AppState(cleanEngine: engine, markerDirectory: directory, cleanDefaults: defaults)
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        return (state, engine, {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }

    private static func strip(_ state: AppState, _ goal: SpaceGoal, free: UInt64) -> SpaceGoalStrip {
        let picks = state.spaceGoal.picks(for: goal, in: state.clean)
        return .make(.make(clean: state.clean, target: goal.target(free: free), free: free, picks: picks ?? []), answered: picks != nil)
    }

    private static func coreIsAskedOverWhatTheSheetOffers() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        let clean = state.clean
        clean.setTicks(of: ["npm-1"], to: [])
        let before = clean.selection
        await engine.answerGoal { _, _, _ in ["npm-1"] }
        await state.spaceGoal.ask([.free(40 * gb), .more(30 * gb), .more(10 * gb)], free: 15 * gb, clean: clean)
        let asked = await engine.goalsAsked
        try check(before == ["uc-1"] && asked.map(\.gap) == [5 * gb + SpaceGoalState.step, 10 * gb + SpaceGoalState.step], "what the ticks leave, nothing for what they reach: \(asked.map(\.gap))")
        // What is made or downloaded again first; the systems simulators use only after all of it, and never an item with a tick of its own.
        try check(asked[0].ticked == ["npm-1"] && asked[0].among.isEmpty, "\(asked[0])")
        try check(clean.selection == before, "asking ticks nothing")
        await state.spaceGoal.ask([.free(10 * gb)], free: 15 * gb, clean: clean)
        try check(await engine.goalsAsked.count == 2 && state.spaceGoal.picks(for: .free(10 * gb), in: clean) == [], "free already: nothing to ask")
        try check(state.spaceGoal.picks(for: .free(40 * gb), in: clean) == nil, "an older goal's answer is dropped")
        // Caches the person unticked are offered again before anything costlier.
        clean.setTicks(of: before, to: [])
        await state.spaceGoal.ask([.free(40 * gb)], free: 15 * gb, clean: clean)
        let last = await engine.goalsAsked.last
        try check(Set(last?.ticked ?? []) == ["uc-1", "npm-1"] && last?.among == [], "\(last?.ticked ?? [])")
        // Nothing else would do: the system simulators use is asked about by itself.
        await engine.answerGoal { _, ticked, _ in ticked.isEmpty ? ["sr-1"] : [] }
        await state.spaceGoal.ask([.free(90 * gb)], free: 15 * gb, clean: clean)
        try check(await engine.goalsAsked.last?.among == ["sr-1"] && state.spaceGoal.picks(for: .free(90 * gb), in: clean) == ["sr-1"], "last of all")
    }

    private static func onlyAddTicks() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        let clean = state.clean
        clean.setTicks(of: clean.selection, to: ["uc-1"])
        try check(strip(state, .free(40 * gb), free: 15 * gb).add == nil, "nothing is suggested before core answers")
        await engine.answerGoal { _, _, _ in ["uc-1", "sr-1"] }
        await state.spaceGoal.ask([.free(40 * gb)], free: 15 * gb, clean: clean)
        let short = strip(state, .free(40 * gb), free: 15 * gb)
        try check(short.mark == .goal && short.add == ["sr-1"] && short.lit == [FoundMore.simulatorsID], "\(short)")
        try check(short.line.contains(SpaceGoalStrip.systemsCost) && short.button?.hasPrefix("Add ") == true, "it says what that costs: \(short.line)")
        try check(clean.selection == ["uc-1"], "the line ticks nothing")
        state.addForSpaceGoal(short.add ?? [])
        try check(clean.selection == ["uc-1", "sr-1"] && clean.phase == .ready, "Add ticks it and starts nothing")
        let reached = strip(state, .free(40 * gb), free: 15 * gb)
        try check(reached.mark == .reached && reached.add == nil && reached.lit.isEmpty, "\(reached)")
        // The ticks reach it, whatever core took: no more is offered.
        clean.setTicks(of: clean.selection, to: ["uc-1"])
        try check(strip(state, .free(30 * gb), free: 15 * gb).mark == .reached, "20 GB of ticks reach 30")
        // Of a longer answer only what the goal still needs, in core's order; all of it when free space fell.
        func adds(_ target: UInt64) -> Set<String> { SpaceGoalReading.make(clean: clean, target: target, free: 15 * gb, picks: ["npm-1", "sr-1"]).adds }
        try check(adds(40 * gb) == ["npm-1"] && adds(41 * gb) == ["npm-1", "sr-1"] && adds(90 * gb) == ["npm-1", "sr-1"] && adds(35 * gb).isEmpty, "no more than it needs")
        // More than there is.
        await state.spaceGoal.ask([.free(100 * gb)], free: 15 * gb, clean: clean)
        let far = strip(state, .free(100 * gb), free: 15 * gb)
        let more = SpaceGoalStrip.make(.make(clean: clean, target: 100 * gb, free: 15 * gb, picks: []), answered: true, more: 85 * gb)
        try check(more.title.hasSuffix("(85 GB more than before)"), "the amount typed is there: \(more.title)")
        try check(far.add == ["sr-1"] && far.line.contains("bring it to"), "it says how far: \(far.line)")
        clean.setTicks(of: ["sr-1"], to: ["sr-1"])
        try check(strip(state, .free(100 * gb), free: 15 * gb).line == SpaceGoalStrip.elsewhere, "then where else to look")
    }

    private static func aNewScanDropsTheAnswer() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        await engine.answerGoal { _, _, _ in ["sr-1"] }
        await state.spaceGoal.ask([.free(60 * gb)], free: 15 * gb, clean: state.clean)
        try check(state.spaceGoal.picks(for: .free(60 * gb), in: state.clean) == ["sr-1"], "an answer")
        let key = SpaceGoalState.key([.free(60 * gb)], free: 15 * gb, clean: state.clean)
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        try check(state.spaceGoal.picks(for: .free(60 * gb), in: state.clean) == nil, "its items may be gone")
        try check(SpaceGoalState.key([.free(60 * gb)], free: 15 * gb, clean: state.clean) != key, "and it is asked again")
        await engine.answerGoal(nil)
        await state.spaceGoal.ask([.free(60 * gb)], free: 15 * gb, clean: state.clean)
        try check(state.spaceGoal.picks(for: .free(60 * gb), in: state.clean) == nil, "a core that cannot say suggests nothing")
    }

    private static func theSheetOpensAtTheGoal() async throws {
        let (state, engine, cleanup) = await make()
        defer { cleanup() }
        state.statsSearchOpen = true
        try check(state.run(.reviewForGoal(40 * gb)) && !state.statsSearchOpen, "Search closes")
        try check(state.boardSheet == .review(.goal(40 * gb)) && !state.clean.isBusy, "the sheet, with nothing started")
        let scans = await engine.discoveryCount
        state.boardSheet = nil
        _ = state.run(.scanForGoal(40 * gb))
        try check(state.boardSheet == .review(.goal(40 * gb)), "the scan's sheet keeps the goal: \(String(describing: state.boardSheet))")
        for _ in 0..<200 where state.clean.phase == .scanning { try await Task.sleep(for: .milliseconds(5)) }
        try check(await engine.discoveryCount == scans + 1, "and it scans once")
        try check(await engine.executed.isEmpty, "nothing is cleaned")
    }

    private static func theSwitchTurnsItOff() throws {
        SpaceGoalSwitch.override = nil
        defer { SpaceGoalSwitch.override = true }
        try check(!SpaceGoalSwitch.isOn, "off in this build")
    }

    private struct CheckFailure: Error { let message: String; init(_ message: String) { self.message = message } }
    private static func check(_ condition: Bool, _ message: String) throws { if !condition { throw CheckFailure("SpaceGoalTests: \(message)") } }
}
