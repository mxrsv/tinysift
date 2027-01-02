import Foundation

// Search in Settings (Settings spec S5): the rows a search lists, and which of them a query finds. Logic only; the list and its field are
// `LookSettingsSideList`'s, and a found row is marked by `SettingsRow` (`settingsFound`).
//
// Public API
//   SettingsSearch.entries(alerts:)       every row with its section, in Settings' order
//   SettingsSearch.results(_:in:)         the rows a query finds, best first

enum SettingsSearch {
    static let prompt = "Search"
    static let none = "No settings match"

    /// The rows ⌘K lists too (`SearchWords.settings`), then the ones too small to stand among pages and apps there.
    static func entries(alerts: Bool, tuning: AlertTuning = .standard) -> [SearchWords.Setting] {
        typealias Setting = SearchWords.Setting
        var rows = SearchWords.settings
        rows += [
            Setting(title: "Open in the menu bar only at login", section: .general, words: ["window at login"]),
            Setting(title: UsageSharingCopy.cleanedTotalTitle, section: .general, words: ["statistics", "share"]),
            Setting(title: ClaudeServerAsk.title, section: .agents, words: ["token", "api"]),
            Setting(title: "Check for Updates…", section: .updates, words: ["update now"]),
            Setting(title: "User Guide", section: .about, words: ["help", "documentation"]),
            Setting(title: "Privacy Policy", section: .about, words: ["privacy"]),
        ]
        if let release = WhatsNewRelease.latest {
            rows.append(Setting(title: release.title, section: .updates, words: ["what's new", "changelog", "release notes"]))
        }
        rows += MenuBarReading.allCases.map { Setting(title: $0.title, section: .menuBar, words: ["reading", "numbers"] + $0.searchWords) }
        rows += AgentTool.allCases.map { Setting(title: $0.displayName, section: .agents, words: ["agent", "tool"]) }
        if alerts {
            rows += [Setting(title: AlertsCopy.toastsTitle, section: .alerts, words: ["toast", "popover"])]
            rows += AlertKind.rows.map { Setting(title: tuning.title($0), section: .alerts, words: ["alert", "notify"]) }
        }
        let order = SettingsSection.listed(hasAlerts: alerts)
        // Stable by section: within one, the order above.
        return order.flatMap { section in rows.filter { $0.section == section } }
    }

    static func results(_ query: String, in entries: [SearchWords.Setting]) -> [SearchWords.Setting] {
        let typed = SearchIndex.Query(query)
        guard !typed.folded.isEmpty else { return [] }
        let scored = entries.enumerated().compactMap { index, entry -> (score: Int, index: Int, entry: SearchWords.Setting)? in
            let score = max(SearchIndex.score(entry.title, query: typed), SearchWords.score(entry.words, query: typed))
            return score > 0 ? (score, index, entry) : nil
        }
        return scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }.map(\.entry)
    }
}
