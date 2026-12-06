import Foundation

// The Browsers table page as data (visual-axis fixes, 2026-12-05, mock `browsers(S)`): the switch that routes to it, and the hero row's
// figure, label and sentence. The hero adds nothing of its own: its figure while something is ticked is the Clean plan's, what the one
// forward button takes (`BrowsersPageModel.plan`); otherwise it is what the scan found in Space. Logic only; `LookBrowsersTable` draws it.
//
// Public API
//   BrowsersTableSwitch.built       the table page replaces the two-column page: development builds only (`TINY_SNAPSHOTS`), until the
//                                   maintainer turns it on for release
//   BrowsersTableHero.of(_:canClean:)   the hero's label, figure, sentence and the ticked share of what was found
//   BrowsersTableHero.names(_:)     "Chrome", "Chrome and Brave", "Chrome, Brave and Arc"

/// The table page ships behind a development-only switch (AGENTS.md "Native macOS rules"): on in the dev app and its scenes, which compile
/// `TINY_SNAPSHOTS`, off in a distribution build and in the native logic checks. The cut-over deletes the switch and the old page.
enum BrowsersTableSwitch {
    #if TINY_SNAPSHOTS
    static let built = true
    #else
    static let built = false
    #endif
}

struct BrowsersTableHero: Equatable {
    /// Something is ticked and Clean can run: the figure is what the button takes.
    let ready: Bool
    let bytes: UInt64
    let isFloor: Bool
    /// The words after the figure: `2 of 9 profiles`, `in 9 profiles, quit Chrome to clean`.
    let sentence: String
    /// What Clean takes of what the scan found in Space, 0 to 1: the hero strip's blue part.
    let share: Double
    /// What the scan found in Space.
    let found: UInt64
    /// The figure in words where the plan takes no bytes (`492 cookies`); nil draws the byte figure.
    let written: String?

    var label: String { ready ? "Ready to clean" : "Found" }

    /// `canClean`: Clean's own path would accept a press now (nothing scanning, working or holding it back).
    static func of(_ page: BrowsersPageModel, canClean: Bool) -> BrowsersTableHero {
        let profiles = page.profiles
        // What the scan found to clean: each profile's Space and its offline site data, so the strip reads the plan the button takes.
        let parts = profiles.flatMap { [$0.space.bytes, $0.offline.bytes].compactMap { $0 } }
        let found = parts.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
        let floor = parts.contains { $0.isFloor }
        let plan = page.plan
        let count = profiles.count
        let noun = count == 1 ? "profile" : "profiles"
        let ready = canClean && !plan.isEmpty
        let share = found == 0 ? 0 : min(1, Double(plan.bytes) / Double(found))
        if ready {
            let ticked = profiles.filter { !page.plan($0.key).isEmpty }.count
            // Only Privacy ticked: no bytes to show, so the figure is what the button says (cookies, history entries).
            return BrowsersTableHero(ready: true, bytes: plan.bytes, isFloor: plan.isFloor, sentence: "\(ticked) of \(count) \(noun)",
                                     share: share, found: found, written: plan.bytes == 0 ? BrowsersCopy.cleanFigure(plan) : nil)
        }
        let base = "in \(count) \(noun)"
        let running = page.groups.filter { $0.browser.isRunning }.map { $0.browser.shortName }
        let sentence: String
        if !plan.isEmpty {
            // Ticked, but Clean is held back (a scan, a Clean under way): the button's tooltip says why.
            sentence = base
        } else if !running.isEmpty && found > 0 {
            sentence = "\(base), quit \(names(running)) to clean"
        } else if found == 0 {
            sentence = "\(base), nothing to clean"
        } else {
            sentence = "\(base), none ticked"
        }
        return BrowsersTableHero(ready: false, bytes: found, isFloor: floor, sentence: sentence, share: share, found: found, written: nil)
    }

    /// `Chrome`, `Chrome and Brave`, `Chrome, Brave and Arc`.
    static func names(_ list: [String]) -> String {
        switch list.count {
        case 0: return ""
        case 1: return list[0]
        default: return list.dropLast().joined(separator: ", ") + " and " + list[list.count - 1]
        }
    }
}
