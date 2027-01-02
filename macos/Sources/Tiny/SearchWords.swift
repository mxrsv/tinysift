import Foundation

// Search by what a person wants to do (widget-board D284): the everyday words that lead to a page or a setting, and the line that says
// what a page is for. Logic only: search opens the place a word names and starts nothing there.
//
// Public API
//   SearchWords.page(_:)            a page's line and the words that find it
//   SearchWords.cleanup             the cleanup groups search lists by name, and the words that find each (D370)
//   SearchWords.settings            the settings search lists, each with its section
//   SearchWords.score(_:query:typos:)   how well a query matches such words

enum SearchWords {
    struct Page: Equatable, Sendable {
        let line: String
        let words: [String]
    }

    /// One result of the Settings group: a row or a whole section, named as Settings names it.
    struct Setting: Equatable, Sendable {
        let title: String
        let section: SettingsSection
        let words: [String]

        /// `Settings › Clean`; a result that is the section itself reads `Settings`.
        var place: String { title == section.title ? "Settings" : "Settings › \(section.title)" }
    }

    /// Nil for a page search does not list. No word is a product's name: `chrome` finds Chrome, not Browsers.
    static func page(_ screen: AppState.Screen) -> Page? {
        switch screen {
        case .smartClean:
            Page(line: "Free up space: caches, logs, the Trash and more",
                 words: ["clean", "cleanup", "cache", "caches", "clear cache", "junk", "logs", "temporary files", "trash", "empty trash", "free up space",
                         "free space"])
        case .largeFiles:
            Page(line: "The biggest files in your home folder", words: ["big files", "huge files", "large videos", "movies", "find files"])
        case .duplicates:
            Page(line: "Files you have more than once", words: ["duplicate files", "copies", "same files", "identical"])
        case .projects:
            Page(line: "Build output your projects can make again",
                 words: ["node_modules", "build output", "build folder", "dependencies", "target", "repos"])
        case .docker:
            Page(line: "Docker’s images, containers and build cache", words: ["containers", "images", "volumes"])
        case .browsers:
            Page(line: "What your browsers keep on this Mac", words: ["browser cache", "web cache", "extensions", "open tabs"])
        case .storage:
            Page(line: "What fills your startup disk", words: ["disk", "disk space", "disk usage", "hard drive", "startup disk", "full disk"])
        case .apps:
            Page(line: "Remove an app and what it leaves behind",
                 words: ["uninstall", "uninstaller", "remove app", "delete app", "leftovers", "installed apps", "update apps", "homebrew"])
        case .loginItems:
            Page(line: "What starts on its own when you log in", words: ["startup items", "launch at login", "autostart", "background items", "launch agents"])
        case .cpu:
            Page(line: "Which apps use the processor", words: ["processor", "slow mac", "cpu usage", "heat", "thermal", "temperature"])
        case .memory:
            Page(line: "Which apps use memory", words: ["ram", "memory pressure", "swap"])
        case .agents:
            Page(line: "Coding agents at work and their limits", words: ["ai agents", "sessions", "limits", "usage limit", "tokens"])
        case .overview, .network, .battery, .clean, .cachesLogs, .developer, .filesTrash:
            nil
        }
    }

    /// One cleanup group of its own row: a Smart Clean card, or what the Projects sheet lists.
    struct Cleanup: Equatable, Sendable {
        /// The Smart Clean card's ID, or the category's for what Projects lists.
        let id: String
        let name: String
        let line: String
        let words: [String]
    }

    static let derivedData = "xcode-derived"

    /// What Xcode leaves, in the order a tie keeps: an app's name or a macOS process answered these words alone. The names are the sheets' own.
    static let cleanup: [Cleanup] = [
        cleanup(FoundMore.simulatorsID, "Simulator systems you can download again", ["simulator", "ios simulator", "simulator runtimes"]),
        cleanup("xc", "Archives, device support and simulator caches", ["simulator", "simulators", "ios simulator", "xcode cache", "archives", "device support"]),
        Cleanup(id: derivedData, name: CleanCatalog.plainNames[derivedData] ?? "", line: "DerivedData, listed by project", words: ["derived data", "DerivedData"]),
        cleanup("xcode-previews", "SwiftUI preview builds and their simulators", ["swiftui previews"]),
    ]

    private static func cleanup(_ card: String, _ line: String, _ words: [String]) -> Cleanup {
        Cleanup(id: card, name: CleanCatalog.cardNames[card] ?? "", line: line, words: words)
    }

    static let openAtLogin = "Open at login"

    /// The titles are the rows' and sections' own (`GeneralSettingsView`, `CleanSettingsView`, ...): a renamed row is renamed here too. A row
    /// only some Macs show (`Look`) is left out.
    static let settings: [Setting] = [
        Setting(title: openAtLogin, section: .general, words: ["start at login", "launch at login", "startup", "autostart"]),
        Setting(title: "Global shortcut", section: .general, words: ["hotkey", "keyboard shortcut"]),
        Setting(title: UsageSharingCopy.settingTitle, section: .general, words: ["analytics", "telemetry", "usage data"]),
        Setting(title: SettingsFile.exportTitle, section: .general, words: ["backup", "save settings", "another mac"]),
        Setting(title: SettingsFile.importTitle, section: .general, words: ["restore", "load settings", "another mac"]),
        Setting(title: "Reset all settings", section: .general, words: ["defaults", "restore settings"]),
        Setting(title: SettingsSection.menuBar.title, section: .menuBar, words: ["menu bar icon", "status bar", "readings"]),
        Setting(title: "Update readings every", section: .monitor, words: ["refresh", "interval"]),
        Setting(title: "Network speed", section: .monitor, words: ["mbps", "bandwidth"]),
        Setting(title: SizeUnit.rowTitle, section: .monitor, words: ["units", "gb", "gib", "gigabytes", "gibibytes", "decimal", "binary"]),
        Setting(title: ProcessOrder.title, section: .monitor, words: ["process list", "order"]),
        Setting(title: SettingsSection.alerts.title, section: .alerts, words: ["notifications", "notify", "warnings"]),
        Setting(title: AlertTuningCopy.pause, section: .alerts, words: ["mute", "do not disturb", "silence"]),
        Setting(title: AlertTuningCopy.quiet, section: .alerts, words: ["night", "do not disturb", "mute"]),
        Setting(title: AlertTuningCopy.cpuHold, section: .alerts, words: ["delay", "minutes"]),
        Setting(title: AlertTuningCopy.memory, section: .alerts, words: ["memory pressure", "ram"]),
        Setting(title: AlertTuningCopy.again, section: .alerts, words: ["repeat", "minutes"]),
        Setting(title: AlertTuningCopy.cpuWarning, section: .alerts, words: ["orange", "color"]),
        Setting(title: AlertTuningCopy.diskWarning, section: .alerts, words: ["orange", "color"]),
        Setting(title: "Claude Code limits", section: .agents, words: ["usage limit"]),
        Setting(title: ScanScheduleCopy.title, section: .clean, words: ["schedule", "scheduled scan", "auto scan", "weekly", "monthly"]),
        Setting(title: LowSpaceCopy.title, section: .clean, words: ["disk full", "free space", "auto clean", "clean automatically"]),
        Setting(title: SmartCleanGroups.title, section: .clean, words: ["categories", "turn off group"]),
        Setting(title: LeftOutFolders.title, section: .clean, words: ["exclude folder", "ignore folder", "skip folder"]),
        Setting(title: ProjectFolders.title, section: .clean, words: ["repos", "code folder", "add folder", "build output"]),
        Setting(title: "Build output is idle after", section: .clean, words: ["idle projects"]),
        Setting(title: "Use Trash for rebuilt items", section: .clean, words: ["move to trash", "delete for good"]),
        Setting(title: DeleteForGood.settingTitle, section: .clean, words: ["skip the trash", "delete permanently"]),
        Setting(title: "Kept paths", section: .clean, words: ["exclude", "ignore", "whitelist", "protect folder", "never clean"]),
        Setting(title: SettingsSection.permissions.title, section: .permissions, words: ["full disk access", "privacy", "finder automation"]),
        Setting(title: "Automatically check for updates", section: .updates, words: ["check for updates", "new version"]),
        Setting(title: SettingsSection.about.title, section: .about, words: ["help", "version", "user guide", "privacy policy"]),
    ]

    /// The least of a word that counts as typed toward one: two letters start too many.
    private static let prefixLength = 3
    private static let typoLength = 4

    /// A word or phrase typed whole counts as an item's own name (4), above an app that only starts with it: `cache` is Smart Clean before
    /// `CacheDelete`. Its start, or several words that each start one, count 2. A typo counts 1, only when `typos` is on.
    static func score(_ words: [String], query: SearchIndex.Query, typos: Bool = false) -> Int {
        guard !query.folded.isEmpty, !words.isEmpty else { return 0 }
        let read = words.map { FoldCache.shared.read($0) }
        if read.contains(where: { $0.folded == query.folded }) { return 4 }
        func starts(_ typed: String) -> Bool {
            typed.count >= prefixLength && read.contains { word in
                word.folded.hasPrefix(typed) || word.words.contains { $0.hasPrefix(typed) }
            }
        }
        if starts(query.folded) { return 2 }
        // `free up space`: a short word between the others says nothing on its own.
        let told = query.tokens.filter { $0.count >= prefixLength || $0.contains(where: \.isNumber) }
        if query.tokens.count > 1, !told.isEmpty, told.allSatisfy(starts) { return 2 }
        guard typos, query.folded.count >= typoLength else { return 0 }
        return words.contains { SearchIndex.score($0, query: query, typos: true) > 0 } ? 1 : 0
    }
}
