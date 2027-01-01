import Foundation
import TinyEngine

/// The label a release leaves beside the app's name (spec 2026-12-13-widget-board, D369): it stands until its panel is closed once, and
/// each row opens its feature in front. Fakes only.
@MainActor enum WhatsNewTests {
    static func run() throws {
        try theLabelStandsUntilItIsPutAway()
        try aNewcomerSeesNone()
        try aReleaseWithNothingToShowSaysNothing()
        try theNotesAreShortAndOpenSomething()
        try theLabelFitsItsWindow()
        try aRowOpensItsFeatureInFront()
        print("PASS: 6 what's new checks (the label stands until put away, and the next release's comes; none for a newcomer; none for fixes only; "
              + "at most three rows that Settings can find; the words by window width; a row opens in front and leaves the label)")
    }

    private static func release(_ version: String) -> WhatsNewRelease {
        WhatsNewRelease(version: version, items: [WhatsNewItem(symbol: "gift", title: "A", caption: "B", place: .applications)])
    }

    private static func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "tinysift-whats-new-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    private static func theLabelStandsUntilItIsPutAway() throws {
        try withDefaults { defaults in
            let first = WhatsNew(defaults: defaults) { release("0.17.8") }
            try check(first.labelled?.title == "New in 0.17.8", "an update shows its label")
            try check(WhatsNew(defaults: defaults) { release("0.17.8") }.labelled != nil, "and again after a relaunch, until it is put away")
            first.putAway()
            try check(first.labelled == nil && first.release != nil, "put away, Settings still has it")
            try check(WhatsNew(defaults: defaults) { release("0.17.8") }.labelled == nil, "for good")
            try check(WhatsNew(defaults: defaults) { release("0.17.9") }.labelled?.version == "0.17.9", "the next release with notes has its own")
        }
    }

    private static func aNewcomerSeesNone() throws {
        try withDefaults { defaults in
            // What `TinyAppDelegate` does on a fresh install.
            WhatsNew(defaults: defaults) { release("0.17.8") }.putAway()
            try check(WhatsNew(defaults: defaults) { release("0.17.8") }.labelled == nil, "not on the second launch either")
        }
    }

    private static func aReleaseWithNothingToShowSaysNothing() throws {
        try withDefaults { defaults in
            let none = WhatsNew(defaults: defaults) { nil }
            none.putAway()
            try check(none.labelled == nil && none.release == nil && defaults.string(forKey: WhatsNew.seenKey) == nil, "no label, no row, nothing kept")
        }
    }

    private static func theNotesAreShortAndOpenSomething() throws {
        defer { MonitorGrainsSwitch.override = nil }
        for grains in [true, false] {
            MonitorGrainsSwitch.override = grains
            guard let latest = WhatsNewRelease.latest else { continue }
            try check((1...WhatsNewRelease.limit).contains(latest.items.count), "one to three rows: \(latest.items.count)")
            try check(Set(latest.items.map(\.id)).count == latest.items.count, "no title twice")
            try check(latest.items.contains { $0.place == .page(.monitor) } == grains, "the Monitor row goes with its switch")
            let rows = SettingsSearch.entries(alerts: true)
            try check(rows.contains { $0.title == latest.title && $0.section == .updates }, "Settings' search finds the row")
            for case .settings(let section, let row) in latest.items.map(\.place) {
                try check(rows.contains { $0.title == row && $0.section == section }, "\(row) is a row of \(section)")
            }
        }
    }

    private static func theLabelFitsItsWindow() throws {
        let words = [740, 800, 1024].map { WhatsNewFit(window: $0).words(release("0.17.8")) }
        try check(words == [nil, "New", "New in 0.17.8"], "\(words)")
    }

    private static func aRowOpensItsFeatureInFront() throws {
        let (state, _, cleanup) = GuidedCleanTests.make(fullDisk: .observed("read"))
        let route = SettingsRoute.shared
        defer {
            cleanup()
            route.section = nil
            route.row = nil
        }
        // A sheet left open behind Settings would stand over the tab.
        state.openProcessesSheet(.cpu)
        state.showSettings(.updates)
        state.openWhatsNew(.page(.monitor))
        try check(state.boardPage == .monitor && !state.settingsShowing && state.boardSheet == nil, "the Monitor tab, with nothing over it")
        state.guided.go(to: .welcome)
        state.boardAfterDisk = BoardAfterDisk(run: UUID(), sheet: .review(.top))
        state.showSettings(.updates)
        state.openWhatsNew(.page(.monitor))
        try check(state.guidedCard == nil && state.boardAfterDisk == nil, "no onboarding card over it, and no old sheet to open later")
        state.openWhatsNew(.settings(.clean, row: LowSpaceCopy.title))
        try check(state.settingsShowing && route.section == .clean && route.row == LowSpaceCopy.title, "Settings on the section and its row")
        state.openWhatsNew(.applications)
        try check(!state.settingsShowing && state.boardSheet?.kind == .applications, "the Applications sheet, on the board")
    }
}
