import Foundation
import TinyEngine

/// Settings › General › Export and Import (Settings spec S4, S14, S15, AC5). Fakes and suites of their own only: no file is written and no folder read.
@MainActor enum SettingsFileTests {
    static func run() async throws {
        DeeperSettingsSwitch.override = true
        CleanChoicesSwitch.override = true
        defer {
            DeeperSettingsSwitch.override = nil
            CleanChoicesSwitch.override = nil
            CriticalLevels.apply([:])
            SizeUnit.apply(.gb)
        }
        try everyKeyIsWrittenOrLeftOutOnPurpose()
        try defaultsComeBackAsTheyWere()
        try everyChoiceCrossesToAnotherMac()
        try consentIsNeverInTheFile()
        try otherFilesAreRefused()
        try aWrongValueIsSkippedAndNamed()
        try oneValueMakesRoomForAnother()
        try foldersAndPathsAreOnlyAdded()
        try await importAppliesWhatItShowed()
        try await aBusyAppImportsNothing()
        try aFileLongerThanAnyPersonsIsRefused()
        try await anImportedScheduleNeverCleansByItself()
        print("PASS: 12 settings file checks (a file longer than any person's refused, every stored key is in the file or left out on purpose, defaults and every choice come back the same, no consent "
              + "switch in it, a newer or foreign file refused, a value no setting offers skipped and named, values that depend on each other settle, folders and "
              + "kept paths only added, import writes what it showed and names what core refused, nothing imported while busy, an imported schedule never cleans by itself)")
    }

    private static let home = "/Users/you"

    private static func store() -> (AppSettings, UserDefaults, () -> Void) {
        let name = "tinysift-settings-file-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (AppSettings(defaults: defaults), defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func plan(_ file: SettingsFile, _ settings: AppSettings, kept: [String] = []) -> SettingsFile.Plan {
        SettingsFile.plan(file, settings: settings, keptPaths: kept, home: home,
                          judged: FakeCleanEngine().checkProjectFolders(SettingsFile.newProjectFolders(file, settings: settings, home: home)))
    }

    /// Values a person can choose, none of them a default.
    private static func fill(_ settings: AppSettings) {
        settings.menuBarOnlyAtLogin = false
        settings.menuBarReadingOrder = [.network, .cpu, .ram, .freeDisk, .agentLimit, .battery, .thermal]
        settings.menuBarReadingsOn = [.network, .ram]
        settings.menuBarStyle = .numbers
        settings.refreshInterval = 5
        settings.networkUnit = .bits
        settings.sizeUnit = .gib
        settings.processOrder = .name
        settings.alertsPaused = true
        settings.quietHoursOn = true
        settings.quietHours = AlertMute.Hours(from: 23, to: 6)
        settings.alertToasts = false
        settings.alertsNotifying = [.cpuMaxed, .hot]
        settings.alertLevels[.cpuMaxed] = 80
        settings.alertLevels[.scheduledScan] = 40
        settings.warningLevels = WarningLevels(cpu: 79, disk: 72)
        settings.alertCPUMinutes = 15
        settings.alertMemoryAtWarning = true
        settings.alertAgainMinutes = 60
        settings.agentToolsOn = [.claudeCode]
        settings.scanSchedule = .daily
        settings.scanHour = 4
        settings.scanNeedsPower = false
        settings.buildOutputIdleDays = 30
        settings.startsDeletingForGood = true
        settings.smartCleanGroupsOff = ["browser-caches", "logs"]
    }

    private static func everyKeyIsWrittenOrLeftOutOnPurpose() throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        fill(settings)
        settings.leftOutFolders = ["\(home)/Private"]
        settings.projectFolders = ["\(home)/Work"]
        let stored = Set(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("settings.") })
        let file = SettingsFile.make(settings: settings, keptPaths: [], home: home)
        // An item is named for its key, or for its key and one member of it.
        let written = Set(file.settings.keys.map { String($0.prefix { $0 != "." }) })
        let named: [String: String] = ["agentToolsOff": "agentTools", "smartCleanGroupsOff": "smartCleanGroups", "leftOutFolders": "", "projectFolders": ""]
        for key in stored {
            let short = String(key.dropFirst("settings.".count)), item = named[short] ?? short
            try check(item.isEmpty || written.contains(item), "\(key) is in the file")
        }
        for key in SettingsFile.left { try check(!written.contains(String(key.dropFirst("settings.".count))), "\(key) is not") }
    }

    private static func defaultsComeBackAsTheyWere() throws {
        let (settings, _, cleanup) = store()
        defer { cleanup() }
        let file = SettingsFile.make(settings: settings, keptPaths: [], home: home)
        let back = try SettingsFile.read(try file.data())
        try check(back == file, "the JSON reads back as it was written")
        let found = plan(back, settings)
        try check(found.changesNothing && found.skipped.isEmpty, "and changes nothing: \(found)")
    }

    private static func everyChoiceCrossesToAnotherMac() throws {
        let (first, _, cleanFirst) = store(), (second, _, cleanSecond) = store()
        defer { cleanFirst(); cleanSecond() }
        fill(first)
        let file = try SettingsFile.read(try SettingsFile.make(settings: first, keptPaths: [], home: home).data())
        let found = plan(file, second)
        try check(found.skipped.isEmpty, "nothing is skipped: \(found.skipped)")
        SettingsFile.apply(found, to: second)
        for item in SettingsFileItem.all() { try check(item.read(first) == item.read(second), "\(item.key) crosses") }
        try check(second.warningLevels == WarningLevels(cpu: 79, disk: 72) && second.menuBarReadingsOn == [.network, .ram], "with the ones that depend on others")
        try check(found.changes.first { $0.key == "sizeUnit" }.map { "\($0.title) \($0.from) \($0.to)" } == "Sizes GB GiB", "each row names its old and new value")
        try check(found.changes.filter(\.warns).map(\.key) == ["startsDeletingForGood"], "deleting for good asks for a second look")
        try check(found.turnsAlertsOn && found.schedulesScans, "an alert turned on asks macOS")
    }

    private static func consentIsNeverInTheFile() throws {
        let (settings, _, cleanup) = store()
        defer { cleanup() }
        settings.sharesUsage = true
        settings.addsToCleanedTotal = false
        settings.asksClaudeServer = false
        settings.scanAlsoCleans = true
        let text = String(decoding: try SettingsFile.make(settings: settings, keptPaths: [], home: home).data(), as: UTF8.self)
        for word in ["sharesUsage", "addsToCleanedTotal", "asksClaudeServer", "scanAlsoCleans", "globalShortcut"] {
            try check(!text.contains(word), "\(word) stays on this Mac")
        }
        let (other, _, cleanOther) = store()
        defer { cleanOther() }
        let found = plan(SettingsFile(settings: ["scanAlsoCleans": .flag(true), "sharesUsage": .flag(true)]), other)
        try check(found.changesNothing && found.skipped.map(\.title) == ["scanAlsoCleans", "sharesUsage"], "a file that names them is not obeyed")
        SettingsFile.apply(found, to: other)
        try check(!other.scanAlsoCleans && !other.sharesUsage, "and nothing is written")
    }

    private static func otherFilesAreRefused() throws {
        func refusal(_ text: String) -> SettingsFile.Refusal? {
            do { _ = try SettingsFile.read(Data(text.utf8)); return nil } catch { return error }
        }
        try check(refusal("") == .notSettings && refusal("[1]") == .notSettings && refusal(#"{"format":1,"settings":{}}"#) == .notSettings, "not ours")
        try check(refusal(#"{"app":"TinySift","format":2,"anything":[]}"#) == .newer, "a newer format says so, whatever it holds")
        try check(refusal(#"{"app":"TinySift","format":1,"settings":{}}"#) == nil, "the lists may be absent")
    }

    private static func aWrongValueIsSkippedAndNamed() throws {
        let (settings, _, cleanup) = store()
        defer { cleanup() }
        settings.refreshInterval = 5
        let text = #"{"app":"TinySift","format":1,"settings":{"refreshInterval":3,"networkUnit":true,"alertLevels.cpuMaxed":500,"processOrder":"name","#
            + #""sizeUnit":{"a":[1.5]},"tomorrow":1}}"#
        let found = plan(try SettingsFile.read(Data(text.utf8)), settings)
        try check(found.changes.map(\.key) == ["processOrder"], "only the good value: \(found.changes.map(\.key))")
        try check(found.skipped.map(\.title) == ["Network speed", "Sizes", "tomorrow", "Update readings every", "Alert at: \(AlertTuning.standard.title(.cpuMaxed))"].sorted(by: order(found)),
                  "the rest is named: \(found.skipped.map(\.title))")
        try check(settings.refreshInterval == 5, "and a plan writes nothing")
        let rows = SettingsFile.question(found, home: home).rows
        try check(rows.count == 6 && rows.filter { $0.warning?.hasPrefix("Skipped.") == true }.count == 5 && Set(rows.map(\.id)).count == 6, "the question lists them all")
    }

    /// The order the plan gives them in, so the check above compares names only.
    private static func order(_ plan: SettingsFile.Plan) -> (String, String) -> Bool {
        let titles = plan.skipped.map(\.title)
        return { (titles.firstIndex(of: $0) ?? .max) < (titles.firstIndex(of: $1) ?? .max) }
    }

    private static func oneValueMakesRoomForAnother() throws {
        let (settings, _, cleanup) = store()
        defer { cleanup() }
        let ids = SmartCleanGroups.all.map(\.id), first = ids[0]
        // Only the first group is on here; the file has every one on but that one.
        settings.smartCleanGroupsOff = Set(ids.dropFirst())
        let file = SettingsFile(settings: Dictionary(uniqueKeysWithValues: ids.map { ("smartCleanGroups." + $0, .flag($0 != first)) }))
        let found = plan(file, settings)
        SettingsFile.apply(found, to: settings)
        try check(found.skipped.isEmpty && settings.smartCleanGroupsOff == [first], "the last one on goes off after another came on")
        let none = plan(SettingsFile(settings: Dictionary(uniqueKeysWithValues: ids.map { ("smartCleanGroups." + $0, .flag(false)) })), settings)
        try check(none.skipped.count == 1, "a file with every group off leaves one on")
        SettingsFile.apply(none, to: settings)
        try check(settings.smartCleanGroupsOff.count == ids.count - 1, "and never reads as all on")
    }

    private static func foldersAndPathsAreOnlyAdded() throws {
        let (settings, _, cleanup) = store()
        defer { cleanup() }
        settings.leftOutFolders = ["\(home)/Private"]
        settings.projectFolders = ["\(home)/Work"]
        let file = SettingsFile.make(settings: settings, keptPaths: ["\(home)/Kept", "/Volumes/Disk/x"], home: home)
        try check(file.leftOutFolders == ["~/Private"] && file.projectFolders == ["~/Work"] && file.keptPaths == ["~/Kept", "/Volumes/Disk/x"], "the home is written as ~")

        var other = SettingsFile(settings: [:])
        other.leftOutFolders = ["~/Private/deep", "~/Photos", "~", "/", home, "/Users", "relative", "~/a/../b"]
        other.projectFolders = ["~/Work", "~/Code", "~/gone", "~/cloud", "~/inside", "~/Code"]
        other.keptPaths = ["~/Kept", "~/New", "~/New", "~/x//y"]
        let found = plan(other, settings, kept: ["\(home)/Kept"])
        try check(found.leftOutFolders == ["\(home)/Photos"], "new folders only: \(found.leftOutFolders)")
        try check(found.projectFolders == ["\(home)/Code", "\(home)/gone"], "one not here yet is kept for later: \(found.projectFolders)")
        try check(found.keptPaths == ["\(home)/New"], "each path once: \(found.keptPaths)")
        try check(Set(found.skipped.map(\.title)) == [home, "/Users", "\(home)/cloud"], "refused ones are named: \(found.skipped.map(\.title))")
    }

    private static func importAppliesWhatItShowed() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let engine = FakeCleanEngine(), app = AppState(cleanEngine: engine, cleanDefaults: defaults, settings: settings)
        await app.clean.loadProtection()?.value
        settings.leftOutFolders = []
        var plan = SettingsFile.Plan()
        let sizes = SettingsFile.plan(SettingsFile(settings: ["sizeUnit": .text("gib"), "smartCleanGroups.logs": .flag(false)]), settings: settings, keptPaths: [], judged: [])
        plan.changes = sizes.changes
        plan.leftOutFolders = ["/u/left"]
        plan.projectFolders = ["/u/code"]
        plan.keptPaths = ["/u/one", "/u/gone", "/u/two"]
        let refused = await app.importSettings(plan) ?? []
        try check(settings.sizeUnit == .gib && settings.smartCleanGroupsOff == ["logs"], "the values")
        try check(settings.leftOutFolders == ["/u/left"] && engine.leftOut.given == [["/u/left"]] && settings.projectFolders == ["/u/code"], "the folders, core told")
        let saved = await engine.savedRules.map(\.path)
        try check(saved == ["/u/one", "/u/two"], "the paths core takes, past the one it refuses: \(saved)")
        try check(refused.map(\.path) == ["/u/gone"] && refused[0].reason == "there is nothing at that path", "and that one is named: \(refused)")
        try check(SettingsFile.done(refused, home: "/u") == "Settings imported. Not added: ~/gone (there is nothing at that path)", "in the page's words")
        try await app.clean.scan(categoryIDs: ["user-caches"])?.value
        let options = await engine.requestedOptions.last
        try check(options?.projectFolders == ["/u/code"], "the next scan looks in the folder")
    }

    private static func aBusyAppImportsNothing() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let app = AppState(cleanEngine: FakeCleanEngine(), cleanDefaults: defaults, settings: settings)
        let scan = app.clean.scan(categoryIDs: app.clean.smartScanIDs)
        var plan = SettingsFile.Plan()
        plan.projectFolders = ["/u/code"]
        let refused = await app.importSettings(plan)
        try check(refused == nil && settings.projectFolders.isEmpty, "a running scan holds the import")
        app.importsSettings = true
        try check(!app.isQuietForScheduledScan, "no scheduled scan starts during one")
        app.importsSettings = false
        try check(SettingsFile.done(nil) == SettingsFile.busy, "and the page says nothing was imported")
        await scan?.value
    }

    private static func aFileLongerThanAnyPersonsIsRefused() throws {
        var file = SettingsFile(settings: [:])
        file.keptPaths = (0...SettingsFile.most).map { "/k/\($0)" }
        let data = try JSONEncoder().encode(file)
        try check((try? SettingsFile.read(data)) == nil, "too many paths")
        file.keptPaths?.removeLast()
        try check((try? SettingsFile.read(JSONEncoder().encode(file))) != nil, "the most that may be")
    }

    private static func anImportedScheduleNeverCleansByItself() async throws {
        let (settings, defaults, cleanup) = store()
        defer { cleanup() }
        let app = AppState(cleanEngine: FakeCleanEngine(), cleanDefaults: defaults, settings: settings)
        settings.scanAlsoCleans = true
        _ = await app.importSettings(plan(SettingsFile(settings: ["scanSchedule": .text("weekly")]), settings))
        try check(settings.scanSchedule == .weekly && !settings.scanAlsoCleans, "an old yes under a schedule that was off does not come back")
        settings.scanAlsoCleans = true
        _ = await app.importSettings(plan(SettingsFile(settings: ["scanSchedule": .text("monthly")]), settings))
        try check(settings.scanSchedule == .monthly && settings.scanAlsoCleans, "one that stands is kept")
    }
}
