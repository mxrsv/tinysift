import Foundation
import TinyEngine

/// The section checkbox: it ticks and clears like each row's checkbox, and never empties the Trash. Fixtures only.
@MainActor enum CleanSectionSelectionTests {
    static func run() async throws {
        try await sectionTicksAndClearsItsRows()
        try await activeProjectsTickOnClick()
        try await buildOutputLeftMixedIsNotOn()
        print("PASS: 3 clean section selection checks (tick all, clear all, mixed, private items, Trash left out; active projects tick, a private-only row opens its review)")
    }

    private typealias T = CleanTests

    private static func sectionTicksAndClearsItsRows() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        let section = [
            T.category("logs", candidates: [T.candidate("l1"), T.candidate("l2")]),
            T.category("docs", risk: .review, candidates: [T.candidate("d1", risk: .review),
                                                           T.candidate("d2", risk: .review, evidence: [.sensitive(reason: "key")])],
                       comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [T.candidate("t1", risk: .destructive)],
                       comesBack: .notRecoverable)]
        await engine.useCategories(section)
        await clean.scan()?.value
        for id in clean.selection { clean.toggle(candidate: id) }
        try check(clean.checkState(ofSection: section) == .off, "nothing ticked")
        clean.toggle(section: section)
        try check(clean.selection == ["l1", "l2", "d1"], "ticks every row as its own checkbox would: no private item, no Trash")
        try check(clean.checkState(ofSection: section) == .on, "every row the section acts on is ticked, a private item aside")
        clean.toggle(candidate: "l2")
        try check(clean.checkState(ofSection: section) == .mixed, "a row with something a click would still add makes the section mixed")
        clean.toggle(candidate: "l1")
        try check(clean.checkState(ofSection: section) == .mixed, "a row with nothing ticked makes the section mixed")
        clean.toggle(section: section)
        try check(clean.selection.isEmpty, "a click on a mixed section clears it")
        clean.toggle(candidate: "t1")
        clean.toggle(section: section)
        try check(clean.selection == ["l1", "l2", "d1", "t1"] && clean.checkState(ofSection: section) == .on,
                  "the Trash row keeps its own tick and does not count for the section")
    }

    /// A scan leaves active projects unticked, so a build output section with an idle project ticked is mixed, not on.
    private static func buildOutputLeftMixedIsNotOn() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        let build = T.category("node-modules", risk: .review, candidates: [T.candidate("idle"), T.candidate("active", risk: .review, evidence: [.notGitRepo])],
                               comesBack: .rebuild(command: "npm install"))
        await engine.useCategories([build])
        await clean.scan()?.value
        try check(clean.selection == ["idle"] && clean.checkState(ofSection: [build]) == .mixed, "an idle project ticked, an active one not: mixed")
        clean.toggle(section: [build])
        try check(clean.selection.isEmpty, "a click on a mixed section clears it")
        clean.toggle(section: [build])
        try check(clean.selection == ["idle", "active"] && clean.checkState(ofSection: [build]) == .on, "the next click ticks every project")
    }

    /// Build output whose projects are all active: never ticked for you, but a click ticks them like any Review row. A row
    /// whose items all look private has nothing a click could add, so it opens its review and the section leaves it out.
    private static func activeProjectsTickOnClick() async throws {
        let (clean, engine, _, cleanup) = T.make()
        defer { cleanup() }
        let build = T.category("node-modules", risk: .review, candidates: [
            T.candidate("n1", risk: .review, evidence: [.notGitRepo]),
            T.candidate("n2", risk: .review, evidence: [.notGitRepo])
        ], comesBack: .rebuild(command: "npm install"))
        let keys = T.category("keys", risk: .review, candidates: [T.candidate("k1", risk: .review, evidence: [.sensitive(reason: "key")])],
                              comesBack: .trashOnly)
        await engine.useCategories([build, keys])
        await clean.scan()?.value
        try check(clean.selection.isEmpty, "an active project is never selected for you")
        try check(clean.sectionRows([build, keys]).map(\.id) == ["node-modules"], "the section acts on the active projects, not on private items")
        clean.click(category: build)
        try check(clean.selection == ["n1", "n2"] && !clean.reviewing, "a click ticks every active project")
        try check(clean.checkState(ofSection: [build, keys]) == .on, "every project ticked: the section is on")
        clean.click(category: keys)
        try check(clean.reviewing && clean.selection == ["n1", "n2"], "a private-only row opens its review and ticks nothing")
    }
}
