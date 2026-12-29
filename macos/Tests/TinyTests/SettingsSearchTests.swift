import Foundation
import TinyEngine

/// Search in Settings, GB or GiB, and the folders to search for projects (Settings spec S5, S7, S8; AC6, AC8). Fakes only.
@MainActor enum SettingsSearchTests {
    static func run() async throws {
        DeeperSettingsSwitch.override = true
        CleanChoicesSwitch.override = true
        defer {
            DeeperSettingsSwitch.override = nil
            CleanChoicesSwitch.override = nil
            SizeUnit.apply(.gb)
        }
        try diskFindsItsRows()
        try wordsAndNoMatch()
        try offRowsAreNotListed()
        try gibChangesDiskAndMemoryTogether()
        try gbReadsAsItAlwaysDid()
        try theChoiceIsApplied()
        try await addedFoldersReachTheScan()
        print("PASS: 7 settings search, size unit and project folder checks (disk finds its three rows, a row's words find it, no match, rows behind a switch "
              + "listed only with it on, GiB changes disk and memory together, GB unchanged, the switch off applies neither, added folders reach the scan)")
    }

    private static func find(_ query: String) -> [SearchWords.Setting] { SettingsSearch.results(query, in: SettingsSearch.entries(alerts: true)) }

    private static func diskFindsItsRows() throws {
        let titles = find("disk").map(\.title)
        for wanted in [AlertTuningCopy.diskWarning, AlertTuning.standard.title(.diskFull), MenuBarReading.freeDisk.title] {
            try check(titles.contains(wanted), "\(wanted) in \(titles)")
        }
        try check(find("disk").first { $0.title == MenuBarReading.freeDisk.title }?.section == .menuBar, "each opens its own section")
    }

    private static func wordsAndNoMatch() throws {
        try check(find("gigabytes").map(\.title) == [SizeUnit.rowTitle] && find("  GiB ").first?.title == SizeUnit.rowTitle, "a row's other words find it")
        try check(find("backup").map(\.title) == [SettingsFile.exportTitle], "Export too")
        try check(find("zebra").isEmpty && find("   ").isEmpty, "nothing for no match, or for spaces")
        let all = SettingsSearch.entries(alerts: true)
        for section in SettingsSection.listed(hasAlerts: true) { try check(all.contains { $0.section == section }, "\(section) has a row") }
        try check(Set(all.map { "\($0.section)\($0.title)" }).count == all.count, "no row twice")
        try check(!SettingsSearch.entries(alerts: false).contains { $0.section == .alerts }, "no Alerts page, no alert rows")
    }

    private static func offRowsAreNotListed() throws {
        DeeperSettingsSwitch.override = false
        CleanChoicesSwitch.override = false
        defer {
            DeeperSettingsSwitch.override = true
            CleanChoicesSwitch.override = true
        }
        try check(SearchWords.listed == SearchWords.settings, "today's list, with both switches off")
    }

    private static func gibChangesDiskAndMemoryTogether() throws {
        SizeUnit.apply(.gib)
        defer { SizeUnit.apply(.gb) }
        let en = Locale(identifier: "en_US")
        try check(ResourceFormat.diskSize(5 << 30, locale: en) == "5.0 GiB" && ResourceFormat.diskSize(300 << 20, locale: en) == "300 MiB", "disk")
        try check(ResourceFormat.diskSize((1 << 30) - 1, locale: en) == "1.0 GiB" && ResourceFormat.diskSize((1 << 40) - 1, locale: en) == "1.0 TiB", "no 1024 of a unit")
        try check(ResourceFormat.bytes(2_147_483_648).hasSuffix(" GiB") && ResourceFormat.bytes(0) == "0 KiB", "memory: \(ResourceFormat.bytes(2_147_483_648))")
        try check(ResourceFormat.fileBytes(8 << 10) == "8 KiB" && ResourceFormat.fileBytes(1_010).hasSuffix(" bytes") && LookOverviewModel.decimalGB(256 << 30) == "256", "small files and whole disks")
        try check(MenuBarItemState.words("5 GiB") == "5 gibibytes", "VoiceOver says the unit")
        try check(ResourceFormat.gb == "GiB", "the name every page writes")
    }

    private static func gbReadsAsItAlwaysDid() throws {
        let en = Locale(identifier: "en_US")
        try check(ResourceFormat.diskSize(5_000_000_000, locale: en) == "5.0 GB" && ResourceFormat.diskSize(999_600_000, locale: en) == "1.0 GB"
                  && ResourceFormat.diskSize(999_400_000, locale: en) == "999 MB" && ResourceFormat.diskSize(999_960_000_000, locale: en) == "1.0 TB", "disk in thousands")
        try check(ResourceFormat.bytes(0) == "0 KB", "memory")
    }

    private static func theChoiceIsApplied() throws {
        let name = "tinysift-size-unit-" + UUID().uuidString, defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        try check(settings.appliedSizeUnit == .gb, "GB until it is changed")
        settings.sizeUnit = .gib
        try check(settings.appliedSizeUnit == .gib, "then the choice")
        DeeperSettingsSwitch.override = false
        try check(settings.appliedSizeUnit == .gb && settings.appliedProjectFolders.isEmpty, "not with the switch off")
        DeeperSettingsSwitch.override = true
        settings.projectFolders = ["/u/code", "/u/code", "x", "/"]
        settings.reset()
        try check(settings.sizeUnit == .gb && settings.projectFolders == ["/u/code"], "Reset returns the unit and keeps the folders, each once")
    }

    private static func addedFoldersReachTheScan() async throws {
        let name = "tinysift-project-folders-" + UUID().uuidString, defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let engine = FakeCleanEngine(), settings = AppSettings(defaults: defaults)
        let app = AppState(cleanEngine: engine, cleanDefaults: defaults, settings: settings)
        settings.projectFolders = ["/u/code", "/u/gone"]
        await app.clean.scan(categoryIDs: ["user-caches"])?.value
        DeeperSettingsSwitch.override = false
        await app.clean.scan(categoryIDs: ["user-caches"])?.value
        DeeperSettingsSwitch.override = true
        let given = await engine.requestedOptions.map(\.projectFolders)
        try check(given == [["/u/code", "/u/gone"], []], "as they are stored, none with the switch off: \(given)")
        let gone = await app.clean.checkProjectFolders(["/u/gone"])
        try check(ProjectFolders.refusal(.searched) == nil && gone == [.missing], "a folder that is gone says so")
        for found in [FfiProjectFolder.alreadySearched, .missing, .outsideHome, .linked, .installed, .cloud] {
            try check(ProjectFolders.refusal(found) != nil && ProjectFolders.note(found) != nil, "every refusal has words")
        }
    }
}
