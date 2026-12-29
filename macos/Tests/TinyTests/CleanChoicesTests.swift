import Foundation
import TinyEngine

/// Settings › Clean's `Smart Clean groups` and `Folders to leave alone` (Settings spec S8, S25, S26). Fakes only: nothing is scanned or cleaned.
@MainActor enum CleanChoicesTests {
    static func run() async throws {
        CleanChoicesSwitch.override = true
        defer { CleanChoicesSwitch.override = nil }
        try theStoreKeepsOnlyWhatCanApply()
        try whatMayJoinTheFolderList()
        try await aGroupThatIsOffIsNotScannedTickedOrCounted()
        try await appCachesTakesTheUnknownAppsWithIt()
        try await aGroupReadForAnotherIsNeverTakenByTheSchedule()
        try await aFolderAroundAHiddenGroupStays()
        try await turningAGroupOffTakesOnlyItsTicks()
        try await aKeptScanForgetsTheGroup()
        try await whatAnOpenAppHoldsOfAGroupThatIsOffIsNotFound()
        try await theFoldersReachCoreFirstAndDropWhatWasFound()
        try await aBusyCoreIsAskedAgain()
        try await offTheFeatureAppliesNothing()
        print("PASS: 12 clean choice checks (what an open app holds of a group that is off is not found, App Caches takes the unknown apps' caches with it, the store drops unknown groups and a list of them all, the home and folders above it refused, a group "
              + "that is off neither scanned nor ticked nor counted, one read for another group never taken by the schedule, turning one off keeps "
              + "every other tick, a kept scan forgets the group, folders reach core before they are stored and drop old results, a busy core is asked again, a folder around a hidden group stays, the switch off "
              + "applies nothing)")
    }

    private typealias T = CleanTests

    private static func suite() -> (UserDefaults, () -> Void) {
        let name = "tinysift-clean-choices-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func launch() async -> (AppState, FakeCleanEngine, AppSettings, UserDefaults, () -> Void) {
        let (defaults, cleanup) = suite()
        let engine = FakeCleanEngine(), settings = AppSettings(defaults: defaults)
        await engine.useCategories([
            T.category("user-caches", candidates: [T.candidate("app", size: 500, path: "/u/Library/Caches/app")]),
            T.category("browser-caches", candidates: [T.candidate("web", size: 300, path: "/u/Library/Caches/web")]),
            T.category("user-logs", candidates: [T.candidate("log", size: 100, path: "/u/Library/Logs/log")]),
        ])
        return (AppState(cleanEngine: engine, cleanDefaults: defaults, settings: settings), engine, settings, defaults, cleanup)
    }

    private static func theStoreKeepsOnlyWhatCanApply() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults), every = Set(SmartCleanGroups.all.map(\.id))
        settings.smartCleanGroupsOff = ["browser-caches", "no-such-group"]
        try check(settings.smartCleanGroupsOff == ["browser-caches"], "a group no version has does nothing")
        settings.smartCleanGroupsOff = every
        try check(settings.smartCleanGroupsOff.isEmpty, "a list of them all reads as none")
        try check(!every.contains(CleanCatalog.recentProjectsID) && SmartCleanGroups.hiddenCards(["out"]) == ["out", "recent"], "Recent Projects follows Project Output")
        let one = every.subtracting(["logs"])
        try check(SmartCleanGroups.setting("logs", on: false, in: one) == nil && SmartCleanGroups.setting("trash", on: true, in: one) == one.subtracting(["trash"]),
                  "the last group on stays on")
        defaults.set(["/a", "b", "/", "/a"], forKey: AppSettings.Key.leftOutFolders)
        try check(settings.leftOutFolders == ["/a"], "only absolute folders, each once")
        settings.smartCleanGroupsOff = ["logs"]
        settings.reset()
        try check(settings.smartCleanGroupsOff.isEmpty && settings.leftOutFolders == ["/a"], "Reset turns every group on and keeps the folders")
        let words = AppSettings.resetCopy(namesLook: false).message
        try check(words.contains("which groups Smart Clean leaves out") && words.contains("folders to leave alone, permissions"), "and says both: \(words)")
    }

    private static func whatMayJoinTheFolderList() throws {
        func refusal(_ path: String) -> String? { LeftOutFolders.refusal(path, in: ["/u/me/work"], home: "/u/me") }
        try check(["/", "/u", "/u/me", "me"].allSatisfy { refusal($0) == LeftOutFolders.homeRefused }, "nothing that holds the home")
        try check(["/u/me/work", "/u/me/work/app"].allSatisfy { refusal($0) == LeftOutFolders.listed }, "nor what is left alone already")
        try check(["/u/me/workshop", "/u/me/Documents", "/Volumes/Disk"].allSatisfy { refusal($0) == nil }, "any other folder may")
    }

    private static func aGroupThatIsOffIsNotScannedTickedOrCounted() async throws {
        let (app, engine, settings, _, cleanup) = await launch()
        defer { cleanup() }
        settings.smartCleanGroupsOff = ["logs"]
        app.applyCleanChoices()
        app.clean.overlapPartners = [:]
        let logs = Set((SmartCleanGroups.all.first { $0.id == "logs" }?.categoryIDs) ?? [])
        await app.clean.scan(categoryIDs: app.clean.smartScanIDs)?.value
        let asked = Set(await engine.requestedIDs.last ?? [])
        try check(!asked.isEmpty && asked.isDisjoint(with: logs), "its categories are not asked for")
        try check(SmartCleanStatus.of(app.clean).mode == .results && app.clean.lastScan != nil, "the scan is still Smart Clean's whole one")
        try check(app.clean.lastScan?.cards?.contains { $0.id == "logs" } == false, "and its record has no such group")
        let review = BoardReview.make(clean: app.clean, busy: false, now: Date(), xcode: .absent)
        try check(!review.rows.contains { $0.id == "logs" } && review.groupsOff == 1 && review.places == app.clean.smartScanIDs.count,
                  "the sheet lists the rest and says one is off: \(review.groupsOff)")
        try check(review.canLeaveOut.contains("user-caches") && !review.canLeaveOut.contains("logs"), "a listed group's menu can turn it off")
    }

    /// Caches of unknown apps is a second group over App Caches' categories, so they stay in the scan unless both go.
    private static func appCachesTakesTheUnknownAppsWithIt() async throws {
        let (app, _, settings, _, cleanup) = await launch()
        defer { cleanup() }
        settings.smartCleanGroupsOff = [CleanCatalog.appCachesID]
        app.applyCleanChoices()
        try check(!app.clean.smartCards.contains { $0.card.id == CleanCatalog.appCachesID || $0.card.id == FoundMore.unknownID }, "neither group is listed")
        try check(app.clean.hiddenCategories.isSuperset(of: FoundMore.claimedOrNot) && FoundMore.claimedOrNot.isDisjoint(with: app.clean.smartScanIDs),
                  "and no scan names what they hold")
        try check(!SmartCleanGroups.all.contains { $0.id == FoundMore.unknownID }, "it has no switch of its own")
    }

    /// App Caches lists the folder a browser's cache is in, so its scan reads Browser Caches too, off or not.
    private static func aGroupReadForAnotherIsNeverTakenByTheSchedule() async throws {
        let (app, engine, settings, _, cleanup) = await launch()
        defer { cleanup() }
        settings.smartCleanGroupsOff = ["browser-caches"]
        app.applyCleanChoices()
        await app.clean.scan(categoryIDs: app.clean.smartScanIDs)?.value
        let asked = await engine.requestedIDs.last ?? []
        try check(asked.contains("browser-caches"), "the nested group is read")
        try check(app.clean.categories.contains { $0.id == "browser-caches" } && !app.clean.selection.contains("web"), "but never ticked")
        _ = await app.clean.cleanUnattended(stillWanted: { true })
        let skipped = await engine.unattendedSkips.last ?? []
        try check(skipped.contains("browser-caches"), "and core is told not to take it")
    }

    /// The logs folder of an app whose group is off: without that group's own items its folder would read as free to take.
    private static func aFolderAroundAHiddenGroupStays() async throws {
        let (app, engine, settings, _, cleanup) = await launch()
        defer { cleanup() }
        await engine.useCategories([
            T.category("user-logs", candidates: [T.candidate("log", path: "/u/Library/Logs/log"), T.candidate("around", path: "/u/Library/Logs/JetBrains")]),
            T.category("jetbrains", candidates: [T.candidate("inside", path: "/u/Library/Logs/JetBrains/IDE")]),
        ])
        let clean = app.clean
        let group = SmartCleanGroups.all.first { $0.categoryIDs.contains("jetbrains") }?.id ?? ""
        try check(!group.isEmpty, "a group has jetbrains")
        settings.smartCleanGroupsOff = [group]
        app.applyCleanChoices()
        for step in ["first", "second", "after the folders changed"] {
            if step.hasPrefix("after") { app.changeLeftOutFolders(["/u/keep"]) }
            await clean.scan(categoryIDs: clean.smartScanIDs)?.value
            let asked = await engine.requestedIDs.last ?? []
            try check(asked.contains("jetbrains"), "\(step) scan reads the hidden group again")
            try check(clean.selection == ["log"], "\(step) scan leaves the folder around it unticked: \(clean.selection.sorted())")
        }
        app.setSmartCleanGroup(group, on: true)
        await clean.scan(categoryIDs: clean.smartScanIDs)?.value
        try check(clean.selection.isSuperset(of: ["log", "inside"]), "turned on, the next scan starts it as a first one: \(clean.selection.sorted())")
        await engine.useCategories([
            T.category("user-logs", candidates: [T.candidate("log", path: "/u/Library/Logs/log")]),
            T.category("jetbrains", candidates: [T.candidate("one", path: "/u/ide/one"), T.candidate("two", path: "/u/ide/two")]),
        ])
        await clean.scan(categoryIDs: clean.smartScanIDs)?.value
        app.setSmartCleanGroup(group, on: false)
        app.setSmartCleanGroup(group, on: true)
        clean.setTicks(of: ["one", "two"], to: ["one"])
        await clean.scan(categoryIDs: clean.smartScanIDs)?.value
        try check(clean.selection.contains("one") && !clean.selection.contains("two"), "a tick made since stays: \(clean.selection.sorted())")
    }

    private static func aBusyCoreIsAskedAgain() async throws {
        let (app, engine, settings, _, cleanup) = await launch()
        defer { cleanup() }
        engine.leftOut.busy = true
        settings.leftOutFolders = ["/u/keep"]
        app.applyCleanChoices()
        try check(!app.leftOutFoldersStand && engine.leftOut.given.isEmpty, "refused, and known to be")
        engine.leftOut.busy = false
        let scan = app.clean.scan(categoryIDs: app.clean.smartScanIDs)
        app.applyCleanChoices()
        try check(!app.leftOutFoldersStand && engine.leftOut.given.isEmpty, "a page that scans holds it too")
        await scan?.value
        for _ in 0..<50 where !app.leftOutFoldersStand { try await Task.sleep(for: .milliseconds(100)) }
        try check(app.leftOutFoldersStand && engine.leftOut.given == [["/u/keep"]], "core has the list once it is free")
    }

    private static func turningAGroupOffTakesOnlyItsTicks() async throws {
        let (app, _, settings, _, cleanup) = await launch()
        defer { cleanup() }
        let clean = app.clean
        await clean.scan(categoryIDs: clean.smartScanIDs)?.value
        clean.setTicks(of: ["app", "web", "log"], to: ["app", "web", "log"])
        let before = clean.lastScan?.bytes ?? 0
        try check(app.setSmartCleanGroup("browser-caches", on: false) && settings.smartCleanGroupsOff == ["browser-caches"], "the group turns off")
        try check(clean.selection == ["app", "log"], "only its tick goes: \(clean.selection.sorted())")
        try check(clean.lastScan?.bytes == before - 300 && clean.error == nil, "Last scan follows, with no new scan: \(clean.lastScan?.bytes ?? 0)")
        try check(app.setSmartCleanGroup("browser-caches", on: true) && clean.selection == ["app", "log"], "turned on again it is listed, not ticked")
        try check(clean.smartCards.contains { $0.card.id == "browser-caches" }, "and listed")
        let scan = clean.scan(categoryIDs: clean.smartScanIDs)
        try check(!app.setSmartCleanGroup("logs", on: false) && settings.smartCleanGroupsOff.isEmpty, "a running scan holds the switches")
        await scan?.value
    }

    private static func aKeptScanForgetsTheGroup() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        CleanLastScan(bytes: 800, isLowerBound: false, finishedAt: Date(), cards: [.init(id: "user-caches", found: 600, ticked: 500),
                                                                                   .init(id: "browser-caches", found: 300, ticked: 300)]).save(to: defaults)
        let app = AppState(cleanEngine: FakeCleanEngine(), cleanDefaults: defaults, settings: settings)
        app.setSmartCleanGroup("browser-caches", on: false)
        try check(app.clean.lastScan?.bytes == 500 && app.clean.lastScan?.cards?.map(\.id) == ["user-caches"], "what an earlier session found of it goes")
        try check(CleanLastScan.load(from: defaults) == app.clean.lastScan, "on disk too")
        CleanLastScan(bytes: 500, isLowerBound: false, finishedAt: Date(), cards: [.init(id: "user-caches", found: 600, ticked: 500)], held: 900).save(to: defaults)
        let next = AppState(cleanEngine: FakeCleanEngine(), cleanDefaults: defaults, settings: settings)
        try check(next.clean.lastScan?.held == 900, "a launch with the group off keeps the record")
        next.setSmartCleanGroup("browser-caches", on: true)
        try check(next.clean.lastScan?.held == 900, "so does turning it on")
        next.setSmartCleanGroup("logs", on: false)
        try check(next.clean.lastScan == nil && CleanLastScan.load(from: defaults) == nil, "what open apps held is no one group's, so that record goes whole")
    }

    /// Core reports the folder a browser's cache is in under App Caches too.
    private static func whatAnOpenAppHoldsOfAGroupThatIsOffIsNotFound() async throws {
        let (app, engine, settings, _, cleanup) = await launch()
        defer { cleanup() }
        var caches = T.category("user-caches", candidates: [T.candidate("free", path: "/c/free")])
        caches.held = [FfiHeldCache(path: "/c/Google", process: "Google Chrome", sizeBytes: 50), FfiHeldCache(path: "/c/Notes", process: "Notes", sizeBytes: 7)]
        var browsers = T.category("browser-caches", candidates: [])
        browsers.held = [FfiHeldCache(path: "/c/Google/Chrome", process: "Google Chrome", sizeBytes: 40)]
        await engine.useCategories([caches, browsers])
        await app.clean.scan(categoryIDs: app.clean.smartScanIDs)?.value
        try check(FoundMore.heldBytes(in: app.clean) == 57, "with every group on, each folder once")
        settings.smartCleanGroupsOff = ["browser-caches"]
        app.applyCleanChoices()
        try check(FoundMore.heldBytes(in: app.clean) == 7, "the folder around the browser's goes with it: \(FoundMore.heldBytes(in: app.clean))")
        settings.smartCleanGroupsOff = ["user-caches"]
        app.applyCleanChoices()
        try check(FoundMore.heldBytes(in: app.clean) == 40, "the browser's own stays when App Caches goes: \(FoundMore.heldBytes(in: app.clean))")
    }

    private static func theFoldersReachCoreFirstAndDropWhatWasFound() async throws {
        let (app, engine, settings, defaults, cleanup) = await launch()
        defer { cleanup() }
        await app.clean.scan(categoryIDs: app.clean.smartScanIDs)?.value
        engine.leftOut.busy = true
        try check(!app.changeLeftOutFolders(["/u/keep"]) && settings.leftOutFolders.isEmpty && !app.clean.selection.isEmpty, "refused by core, nothing changes")
        engine.leftOut.busy = false
        try check(app.changeLeftOutFolders(["/u/keep"]) && settings.leftOutFolders == ["/u/keep"] && engine.leftOut.given == [["/u/keep"]], "core has it, then the store")
        try check(app.clean.selection.isEmpty && app.clean.discovery == nil && app.clean.phase == .idle && app.clean.lastScan == nil, "what was found before cannot be cleaned")
        app.settingsChanged()
        try check(engine.leftOut.given.count == 1, "the store's change is not given twice")
        let next = FakeCleanEngine()
        _ = AppState(cleanEngine: next, cleanDefaults: defaults, settings: settings)
        try check(next.leftOut.given == [["/u/keep"]], "the next launch gives core the list before any scan")
    }

    private static func offTheFeatureAppliesNothing() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.smartCleanGroupsOff = ["logs"]
        settings.leftOutFolders = ["/u/keep"]
        CleanChoicesSwitch.override = false
        defer { CleanChoicesSwitch.override = true }
        let engine = FakeCleanEngine()
        let app = AppState(cleanEngine: engine, cleanDefaults: defaults, settings: settings)
        try check(app.clean.smartScanIDs == SmartCleanPlaces.scanIDs && engine.leftOut.given.isEmpty, "a release scans as before")
        try check(!AppSettings.resetCopy(namesLook: false).message.contains("leave"), "and Reset does not name what is not there")
    }
}
