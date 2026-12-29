import Foundation
import TinyEngine

/// The board's Applications sheet (spec 2026-12-13-widget-board, D97, D207 to D217; `BoardApplicationsSheet`): the header counts the apps
/// in the tile's words, `Uninstall…` on a running app asks before anything quits and opens the review only after the quit, a refused quit
/// is said and the next press reviews, a blocked app says why, the review, the update review and the report take the list's place with
/// Back to it, Close drops an open review and waits while a move runs, and a finished run leaves its result line. Fake engines answer.
@MainActor enum BoardApplicationsSheetTests {
    static func run() async throws {
        try await theCaptionCountsTheAppsAsTheTileDoes()
        try await aQuietAppOpensItsReviewAtOnce()
        try await aRunningAppIsAskedFirstAndCancelChangesNothing()
        try await theReviewOpensOnlyAfterTheAppQuit()
        try await aRefusedQuitIsSaidAndTheNextPressReviews()
        try await aSheetClosedDuringTheQuitOpensNoReview()
        try await aBlockedAppSaysWhyAndOpensNothing()
        try await anAppOnlyTerminalRemovesSaysSoBeforeAnyQuit()
        try await aHomebrewAppsResultSaysWhereItStands()
        try await aHeldPressNamesTheWait()
        try await closeDropsAnOpenReviewAndWaitsForAMove()
        try await aFinishedRunLeavesItsLineAndShowDetails()
        try await theUpdateReviewTakesTheListsPlace()
        try await aQuitForAnUninstallHoldsTheUpdatesAndOpensNoReviewOverOne()
        try await aRefusedQuitIsReportedOnTheLineAlone()
        try theFocusIdOfAnActionNamesItsRow()
        try theTileOpensTheSheet()
        try await searchShowsAnAppsRowUntilThePersonMovesOn()
        try await anAskFromTheDiskSheetOpensThatReviewAndBackLeaves()
        try await anAskThatCannotOpenSaysWhy()
        try await aHeldAskWaitsThenOpens()
        try await aNewerAskEndsTheOneStillQuitting()
        try await searchsUpdateOpensTheReviewOnceItIsRead()
        print("PASS: 23 board Applications sheet checks (the caption's app count, a quiet app's review at once, a running app asked before it quits with nothing sent on Cancel, the review only after the quit, a refused quit said and reviewed on the next press, no review after the sheet closed, a blocked app's reason, a cask only Terminal removes said with its command and no quit, a Homebrew result with Try Again until Homebrew has let go, a held press naming the wait with Stop for the measurement, Close dropping a review and refused mid-move, the result line with Show Details and the report in place, the update review in place with Back, a quit for an uninstall holding the update controls and opening no review over an update flow, a refused quit said once on the line with no toast, an action's focus id mapped to its row, the tile opening the sheet, an ask from the disk sheet opening that review with Back to the disk, an ask that cannot open saying why, a held ask waiting then opening, a newer ask ending the one still quitting, the row Search opened the sheet at)")
    }

    /// D284: the sheet opened from Search marks that app's row and presses nothing; a filter, a sort, another row or an uninstall lets go of it.
    private static func searchShowsAnAppsRowUntilThePersonMovesOn() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let sheet = rig.sheet
        sheet.query = "saf"
        sheet.show(discord)
        try check(sheet.query.isEmpty && sheet.shownApp == discord, "an old filter cannot hide the row asked for")
        try check(sheet.revealing, "the list has the row to bring into view")
        sheet.revealed()
        try check(!sheet.revealing && sheet.shownApp == discord, "once it has, it scrolls and takes the focus for it no more; the mark stays")
        try check(sheet.face == .list && !sheet.uninstall.isOpen && rig.quits.sent == 0, "nothing is pressed for the person")
        sheet.focused(discord + "#uninstall")
        sheet.focused(nil)
        try check(sheet.shownApp == discord, "its own actions keep it")
        sheet.focused("/Applications/Safari.app")
        try check(sheet.shownApp == nil, "another row takes its place")
        sheet.show(discord)
        sheet.query = "d"
        try check(sheet.shownApp == nil, "a filter lets go of it")
        sheet.show(discord)
        sheet.sort = sheet.sort.picking(.name)
        try check(sheet.shownApp == nil, "so does a sort")
        sheet.show(discord)
        guard let row = sheet.rows(running: []).first(where: { $0.app.path == discord }) else { throw CheckFailure(message: "Discord is listed") }
        await sheet.uninstallPressed(row)?.value
        try check(sheet.shownApp == nil && sheet.face == .review, "and so does its review")
    }

    private static let discord = "/Applications/Discord.app"
    private static let target = AppQuitTarget(name: "Discord", bundlePath: discord, pid: 42, launchDate: Date(timeIntervalSince1970: 10))

    /// What a check's quit requests did: how many were sent and what AppKit answered.
    @MainActor private final class Quits {
        var sent = 0
        var answer = AppQuitOutcome.exited
    }

    private struct Rig {
        let sheet: BoardApplicationsSheet
        let uninstall: FakeUninstallEngine
        let cask: FakeCaskEngine
        let actions: ActionState
        let quits: Quits
        let cleanup: () -> Void
    }

    private static func make(live: Bool = false, measuring: Bool = false, resolution: AppQuit.Resolution? = nil) async -> Rig {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-apps-\(UUID().uuidString)")
        let marker = InFlightMarker(directory: directory)
        let quits = Quits()
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in
            quits.sent += 1
            return quits.answer
        }, marker: marker)
        let engine = FakeUninstallEngine(marker: marker), caskEngine = FakeCaskEngine(marker: marker)
        let uninstall = UninstallState(engine: engine, actions: actions), cask = CaskState(engine: caskEngine, actions: actions)
        let sheet = BoardApplicationsSheet(uninstall: uninstall, cask: cask, actions: actions, measuring: { measuring },
                                           isLive: { _ in live }, resolveQuit: { _, _ in resolution ?? .ready(target) })
        await uninstall.list()?.value
        return Rig(sheet: sheet, uninstall: engine, cask: caskEngine, actions: actions, quits: quits,
                   cleanup: { try? FileManager.default.removeItem(at: directory) })
    }

    private static func row(_ rig: Rig, _ name: String) throws -> AppsTableRow {
        guard let row = rig.sheet.rows(running: [discord]).first(where: { $0.app.name == name }) else { throw CheckFailure(message: "no row \(name)") }
        return row
    }

    private static func until(_ what: String, _ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        try check(condition(), "timed out waiting for \(what)")
    }

    private static func theCaptionCountsTheAppsAsTheTileDoes() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let listing = rig.sheet.uninstall.listing
        try check(BoardApplicationsSheet.caption(listing: listing, sizing: nil) == "2 apps", "the loaded count")
        let tile = BoardApps(installed: .count(rig.sheet.uninstall.apps.count), updates: nil, loginItemsOn: .reading).tiles[0]
        try check(tile.state == .value("2") && tile.caption == "apps", "the tile gives the same count")
        try check(BoardApplicationsSheet.caption(listing: .loaded(Array(rig.sheet.uninstall.apps.prefix(1))), sizing: nil) == "1 app", "one app")
        try check(BoardApplicationsSheet.caption(listing: .loading, sizing: rig.sheet.uninstall.apps) == "2 apps", "names are in while sizes load")
        for state: UninstallState.Listing in [.idle, .loading, .waiting(nil), .failed("no")] {
            try check(BoardApplicationsSheet.caption(listing: state, sizing: nil).isEmpty, "no invented count: \(state)")
        }
    }

    private static func aQuietAppOpensItsReviewAtOnce() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        try check(rig.sheet.face == .list, "the sheet opens on the list")
        await rig.sheet.uninstallPressed(try row(rig, "Discord"))?.value
        try check(rig.sheet.face == .review && rig.sheet.uninstall.phase == .reviewing && rig.sheet.uninstall.preview != nil, "the review takes the list's place")
        try check(rig.actions.pending == nil && rig.quits.sent == 0, "nothing was asked or quit")
        let executed = await rig.uninstall.executeCount
        try check(executed == 0, "opening the review moves nothing")
        rig.sheet.back()
        try check(rig.sheet.face == .list && rig.sheet.uninstall.phase == .closed && rig.sheet.uninstall.preview == nil, "Back returns to the list and drops the preview")
    }

    private static func aRunningAppIsAskedFirstAndCancelChangesNothing() async throws {
        let rig = await make(live: true)
        defer { rig.cleanup() }
        let task = rig.sheet.uninstallPressed(try row(rig, "Discord"))
        try await until("the question") { rig.actions.pending != nil }
        let asked = rig.actions.pending
        try check(asked?.title == "Quit “Discord” to uninstall it?" && asked?.confirmLabel == "Quit" && asked?.isDestructive == false,
                  "the question is requestBeforeUninstall's: \(String(describing: asked?.title))")
        try check(rig.sheet.quitting == discord && rig.quits.sent == 0 && rig.sheet.face == .list, "nothing quits and nothing opens before the answer")
        rig.actions.cancel()
        await task?.value
        let previews = await rig.uninstall.previewCount
        try check(rig.quits.sent == 0 && previews == 0 && rig.sheet.face == .list && rig.sheet.quitting == nil && rig.sheet.failedQuits.isEmpty && rig.sheet.line == nil,
                  "Cancel sends nothing, previews nothing and leaves no line")
    }

    private static func theReviewOpensOnlyAfterTheAppQuit() async throws {
        let rig = await make(live: true)
        defer { rig.cleanup() }
        let task = rig.sheet.uninstallPressed(try row(rig, "Discord"))
        try await until("the question") { rig.actions.pending != nil }
        var previews = await rig.uninstall.previewCount
        try check(previews == 0, "no preview while the question stands")
        guard let request = rig.actions.pending else { throw CheckFailure(message: "no question") }
        rig.actions.confirm(request)
        await task?.value
        previews = await rig.uninstall.previewCount
        try check(rig.quits.sent == 1 && previews == 1 && rig.sheet.face == .review, "one confirmed quit, then the review")
    }

    private static func aRefusedQuitIsSaidAndTheNextPressReviews() async throws {
        let rig = await make(live: true)
        defer { rig.cleanup() }
        rig.quits.answer = .stillRunning
        let task = rig.sheet.uninstallPressed(try row(rig, "Discord"))
        try await until("the question") { rig.actions.pending != nil }
        guard let request = rig.actions.pending else { throw CheckFailure(message: "no question") }
        rig.actions.confirm(request)
        await task?.value
        var previews = await rig.uninstall.previewCount
        try check(previews == 0 && rig.sheet.face == .list, "an app that did not quit gets no review by itself")
        try check(rig.sheet.line == BoardApplicationsSheet.Line(mark: .warning, title: "Discord didn’t quit. It may be asking to save a document.", dismiss: .quit),
                  "the result line says so: \(String(describing: rig.sheet.line))")
        try check(rig.sheet.failedQuits == [discord], "the failed quit is remembered")
        try check(rig.actions.notice == nil, "and no toast says it again: \(String(describing: rig.actions.notice))")
        await rig.sheet.uninstallPressed(try row(rig, "Discord"))?.value
        previews = await rig.uninstall.previewCount
        try check(previews == 1 && rig.sheet.face == .review && rig.quits.sent == 1 && rig.actions.pending == nil,
                  "the next Uninstall… opens the review without asking again")
        try check(rig.sheet.line == nil && rig.sheet.failedQuits.isEmpty, "and the line goes")
    }

    private static func aSheetClosedDuringTheQuitOpensNoReview() async throws {
        let rig = await make(live: true)
        defer { rig.cleanup() }
        var shown = true
        rig.sheet.isShown = { shown }
        let task = rig.sheet.uninstallPressed(try row(rig, "Discord"))
        try await until("the question") { rig.actions.pending != nil }
        guard let request = rig.actions.pending else { throw CheckFailure(message: "no question") }
        shown = false
        rig.actions.confirm(request)
        await task?.value
        let previews = await rig.uninstall.previewCount
        try check(previews == 0 && rig.sheet.uninstall.phase == .closed, "a quit that ends after the sheet left opens no review behind it")
    }

    /// D300: the disk sheet's Uninstall… is this list's own press on that app: a review, nothing moved, and Back leaves the sheet; a review
    /// opened from the list goes back to the list.
    private static func anAskFromTheDiskSheetOpensThatReviewAndBackLeaves() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        var left = 0
        rig.sheet.leave = { left += 1 }
        rig.sheet.query = "zzz"
        await answer(rig, "Discord")?.value
        let executed = await rig.uninstall.executeCount
        try check(rig.sheet.face == .review && rig.sheet.uninstall.app?.path == discord && rig.sheet.returnsOnBack && executed == 0, "that app's review, nothing moved")
        rig.sheet.back()
        try check(rig.sheet.uninstall.phase == .closed && left == 1 && !rig.sheet.returnsOnBack, "Back drops the review and leaves")
        await rig.sheet.uninstallPressed(try row(rig, "Discord"))?.value
        rig.sheet.back()
        try check(left == 1 && rig.sheet.face == .list, "a review from the list goes back to the list")

        let live = await make(live: true)
        defer { live.cleanup() }
        let task = answer(live, "Discord", running: [discord])
        try await until("the question") { live.actions.pending != nil }
        live.actions.cancel()
        await task?.value
        let previews = await live.uninstall.previewCount
        try check(live.quits.sent == 0 && previews == 0 && live.sheet.face == .list, "a running app is asked first; Cancel changes nothing")
    }

    private static func anAskThatCannotOpenSaysWhy() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let safari = answer(rig, "Safari")
        try check(safari == nil && rig.sheet.line?.title == "Part of macOS, can’t be removed.", "a system app: \(String(describing: rig.sheet.line))")
        let gone = answer(rig, "Gone")
        try check(gone == nil && rig.sheet.line?.title == "Gone is not in the list of apps TinySift can uninstall.", "an app not listed")
        let previews = await rig.uninstall.previewCount
        try check(previews == 0 && rig.sheet.asked == nil, "nothing was previewed and nothing waits")
    }

    /// An ask made while something holds the list waits, says for what, and opens once that ends; its × or a press on the sheet drops it.
    private static func aHeldAskWaitsThenOpens() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        rig.sheet.uninstall.scanElsewhere = { "Homebrew’s lists are loading" }
        let held = answer(rig, "Discord")
        try check(held == nil && !rig.sheet.canAnswer && rig.sheet.line == BoardApplicationsSheet.Line(
            mark: .running, title: "Homebrew’s lists are loading.", detail: "The review of Discord opens after that.", dismiss: .ask),
                  "the line says what it waits for: \(String(describing: rig.sheet.line))")
        rig.sheet.uninstall.scanElsewhere = { nil }
        try check(rig.sheet.canAnswer && rig.sheet.line == nil, "the hold ended")
        await rig.sheet.answer(running: [])?.value
        try check(rig.sheet.face == .review && rig.sheet.uninstall.app?.path == discord, "its review opens")
        rig.sheet.back()
        let drops: [@MainActor () -> Void] = [{ rig.sheet.dismiss(.ask) }, { _ = rig.sheet.close() }, { _ = rig.sheet.updateAllPressed() },
                                                { rig.sheet.query = "x" }, { rig.sheet.waitPressed = true }, { rig.sheet.segment = .leftovers }]
        for drop in drops {
            rig.sheet.uninstall.scanElsewhere = { "Clean is scanning" }
            rig.sheet.ask(BoardUninstallAsk(path: discord, name: "Discord"))
            drop()
            rig.sheet.uninstall.scanElsewhere = { nil }
            rig.sheet.dismiss(.wait)
            try check(rig.sheet.asked == nil && !rig.sheet.canAnswer, "dropped, so nothing opens later")
        }
        await rig.uninstall.holdList()
        let relist = rig.sheet.uninstall.list(keepingRows: true)
        rig.sheet.ask(BoardUninstallAsk(path: discord, name: "Discord"))
        try check(!rig.sheet.canAnswer && rig.sheet.line?.title == "Wait for the current action to finish.", "a quiet relist is named too: \(String(describing: rig.sheet.line))")
        try await until("the relist") { rig.sheet.uninstall.isListing }
        for _ in 0..<400 where await rig.uninstall.heldListCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        await rig.uninstall.releaseList()
        await relist?.value
        try check(rig.sheet.canAnswer && rig.sheet.line == nil, "and the ask can open after it")
        rig.sheet.dismiss(.ask)
        let idle = BoardApplicationsSheet(uninstall: UninstallState(engine: rig.uninstall, actions: rig.actions), cask: rig.sheet.cask,
                                          actions: rig.actions, measuring: { false }, isLive: { _ in false }, resolveQuit: { _, _ in .ready(target) })
        idle.ask(BoardUninstallAsk(path: discord, name: "Discord"))
        try check(!idle.canAnswer && idle.line == nil, "no answer before the names are in; the list says it is reading")
    }

    /// Search's `Update…` (D340) waits for the list and the check, opens the review and updates nothing; closing the sheet drops it.
    private static func searchsUpdateOpensTheReviewOnceItIsRead() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        rig.sheet.ask(.all)
        try check(!rig.sheet.canAnswerUpdate, "every app waits for the check")
        await rig.sheet.cask.loadOutdated()?.value
        try check(rig.sheet.canAnswerUpdate, "which is in")
        await rig.sheet.answerUpdate(running: [])?.value
        let executed = await rig.cask.executeCount
        try check(rig.sheet.face == .updates && rig.sheet.askedUpdate == nil && executed == 0, "the review opens and updates nothing")
        rig.sheet.back()
        await rig.cask.useUpdates([CaskUpdate(id: "discord", name: "Discord", from: "1.0", to: "1.1", isRunning: false, appPath: discord)])
        await rig.sheet.cask.loadOutdated()?.value
        rig.sheet.query = "zzz"
        rig.sheet.ask(.app(path: discord))
        await rig.sheet.answerUpdate(running: [])?.value
        try check(rig.sheet.face == .updates && rig.sheet.cask.updatePreview?.updates.count == 1, "one app's review, whatever the filter held")
        await rig.sheet.updateChosen(running: [])?.value
        try check(rig.sheet.cask.report != nil, "the run ended")
        rig.sheet.ask(.all)
        try check(rig.sheet.askedUpdate == nil && rig.sheet.cask.report != nil, "a result nobody has closed is not closed by an ask")
        rig.sheet.cask.close()
        rig.sheet.back()
        rig.sheet.ask(.app(path: "/Applications/Gone.app"))
        try check(rig.sheet.answerUpdate(running: []) == nil && rig.sheet.face == .list, "an app that is gone opens nothing")
        rig.sheet.uninstall.scanElsewhere = { "Homebrew’s lists are loading" }
        rig.sheet.ask(.app(path: discord))
        try check(!rig.sheet.canAnswerUpdate && rig.sheet.answerUpdate(running: []) == nil && rig.sheet.line == BoardApplicationsSheet.Line(
            mark: .running, title: "Homebrew’s lists are loading.", detail: "The review of Discord opens after that.", dismiss: .ask),
                  "a held one waits and says for what: \(String(describing: rig.sheet.line))")
        rig.sheet.dismiss(.ask)
        rig.sheet.uninstall.scanElsewhere = { nil }
        try check(rig.sheet.askedUpdate == nil && rig.sheet.line == nil && rig.sheet.face == .list, "its × drops it, and nothing opens later")
        rig.sheet.ask(.all)
        try check(rig.sheet.close() && rig.sheet.askedUpdate == nil && !rig.sheet.canAnswerUpdate, "a closed sheet drops the ask")
    }

    /// A newer ask, or closing the sheet, ends the one whose app is still quitting: its review never opens over what was asked next.
    private static func aNewerAskEndsTheOneStillQuitting() async throws {
        let rig = await make(live: true)
        defer { rig.cleanup() }
        let first = answer(rig, "Discord")
        try await until("the question") { rig.actions.pending != nil }
        rig.sheet.ask(BoardUninstallAsk(path: "/Applications/Safari.app", name: "Safari"))
        guard let request = rig.actions.pending else { throw CheckFailure(message: "no question") }
        rig.actions.confirm(request)
        await first?.value
        let previews = await rig.uninstall.previewCount
        try check(previews == 0 && rig.sheet.face == .list && rig.sheet.uninstall.app == nil, "Discord quit, and its review stays shut")

        let closed = await make(live: true)
        defer { closed.cleanup() }
        let task = answer(closed, "Discord")
        try await until("the question") { closed.actions.pending != nil }
        try check(closed.sheet.close(), "the sheet closes over the question")
        guard let late = closed.actions.pending else { throw CheckFailure(message: "no question") }
        closed.actions.confirm(late)
        await task?.value
        let after = await closed.uninstall.previewCount
        try check(after == 0, "no review after the sheet closed, even while a new one shows")
    }

    private static func answer(_ rig: Rig, _ name: String, running: Set<String> = []) -> Task<Void, Never>? {
        rig.sheet.ask(BoardUninstallAsk(path: "/Applications/\(name).app", name: name))
        return rig.sheet.answer(running: running)
    }

    private static func aBlockedAppSaysWhyAndOpensNothing() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let safari = try row(rig, "Safari")
        try check(!rig.sheet.uninstallControl(safari).enabled, "Uninstall… is off")
        try check(BoardApplicationsSheet.caption(of: safari, active: true) == "Part of macOS, can’t be removed.", "the reason is words on hover or focus")
        try check(BoardApplicationsSheet.caption(of: safari, active: false) == nil, "and not otherwise")
        let discordRow = try row(rig, "Discord")
        try check(BoardApplicationsSheet.caption(of: discordRow, active: false) == nil && BoardApplicationsSheet.caption(of: discordRow, active: true) == nil,
                  "a running app has no caption line: Running sits after its name")
        let press = rig.sheet.uninstallPressed(safari)
        try check(press == nil && !rig.sheet.waitPressed, "a press does nothing")
        let previews = await rig.uninstall.previewCount
        try check(previews == 0 && rig.sheet.face == .list, "no preview")
    }

    /// D321: nothing would follow the quit, so the app is not asked to.
    private static func anAppOnlyTerminalRemovesSaysSoBeforeAnyQuit() async throws {
        let rig = await make(live: true)
        defer { rig.cleanup() }
        let sheet = rig.sheet, command = "brew uninstall --cask discord"
        var app = try row(rig, "Discord").app
        app.homebrew = FfiHomebrewCask(token: "discord", command: command, refusal: .needsPassword)
        await rig.uninstall.useApps([app])
        await sheet.uninstall.list()?.value
        let listed = try row(rig, "Discord")
        try check(BoardApplicationsSheet.caption(of: listed, active: true) == "With Homebrew", "the row says where the app is from")
        let expected = BoardApplicationsSheet.Line(mark: .warning, title: "Homebrew needs your password to remove Discord.",
                                                   detail: "Run the command in Terminal. Homebrew deletes the app without the Trash.", action: .copyCommand(command), dismiss: .homebrew)
        try check(sheet.uninstallPressed(listed) == nil && sheet.line == expected, "the line carries the command: \(String(describing: sheet.line))")
        try check(rig.quits.sent == 0 && sheet.quitting == nil && sheet.face == .list, "nothing was asked to quit and no review opened")
        sheet.dismiss(.homebrew)
        try check(sheet.line == nil, "its × takes it away")
        sheet.ask(BoardUninstallAsk(path: discord, name: "Discord"))
        try check(sheet.canAnswer && sheet.answer(running: []) == nil && sheet.line == expected, "an ask from another sheet gets the same line")
        try check(!sheet.returnsOnBack, "and there is no review to come back from")
        app.homebrew?.refusal = .neededByAnother
        await rig.uninstall.useApps([app])
        await sheet.uninstall.list()?.value
        sheet.uninstallPressed(try row(rig, "Discord"))
        try check(sheet.line?.action == nil && sheet.line?.title == "Another Homebrew app needs Discord.", "a command Homebrew refuses is not offered")
    }

    private static func aHomebrewAppsResultSaysWhereItStands() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let sheet = rig.sheet, uninstall = sheet.uninstall
        func removal(_ outcome: FfiHomebrewOutcome) -> FfiHomebrewRemoval { FfiHomebrewRemoval(token: "discord", outcome: outcome) }
        var report = UninstallTests.report([("app", .movedToTrash)], stopped: nil)
        report.homebrew = removal(.stillListed(detail: "Error: it broke"))
        await rig.uninstall.useReport(report)
        await rig.uninstall.useRetries([removal(.removed)])
        await sheet.uninstallPressed(try row(rig, "Discord"))?.value
        guard uninstall.requestMove() != nil, let id = uninstall.pendingConfirmation else { throw CheckFailure(message: "no confirmation") }
        await uninstall.finishConfirmation(true, previewId: id)?.value
        uninstall.close()
        try check(sheet.line == BoardApplicationsSheet.Line(mark: .warning, title: "Homebrew still lists Discord", detail: "The app is in the Trash.",
                                                            action: .retryHomebrew(enabled: true), dismiss: .payoff),
                  "the failure and its step: \(String(describing: sheet.line))")
        await uninstall.retryHomebrew()?.value
        try check(sheet.line?.title == "Discord uninstalled" && sheet.line?.detail?.contains("removed from Homebrew") == true
                    && sheet.line?.action == .showDetails, "then the plain result: \(String(describing: sheet.line))")
    }

    private static func aHeldPressNamesTheWait() async throws {
        let rig = await make(measuring: true)
        defer { rig.cleanup() }
        let held = rig.sheet.uninstallPressed(try row(rig, "Discord"))
        try check(held == nil && rig.sheet.waitPressed, "a press while the disk is measured is heard")
        try check(rig.sheet.line == BoardApplicationsSheet.Line(mark: .running, title: "Waiting for the disk measurement to finish.", action: .stopMeasurement, dismiss: .wait),
                  "the line names the wait with Stop: \(String(describing: rig.sheet.line))")
        rig.sheet.dismiss(.wait)
        try check(rig.sheet.line == nil, "its × takes it away")
        let scanning = await make()
        defer { scanning.cleanup() }
        scanning.sheet.uninstall.scanElsewhere = { "Clean is scanning" }
        _ = scanning.sheet.uninstallPressed(try row(scanning, "Discord"))
        try check(scanning.sheet.line == BoardApplicationsSheet.Line(mark: .running, title: "Clean is scanning.", dismiss: .wait),
                  "another feature's scan is named, with no Stop: \(String(describing: scanning.sheet.line))")
    }

    private static func closeDropsAnOpenReviewAndWaitsForAMove() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let uninstall = rig.sheet.uninstall
        await rig.sheet.uninstallPressed(try row(rig, "Discord"))?.value
        try check(rig.sheet.close() && uninstall.phase == .closed && uninstall.preview == nil, "Close drops the review and its preview")
        await rig.sheet.uninstallPressed(try row(rig, "Discord"))?.value
        await rig.uninstall.holdExecute()
        guard uninstall.requestMove() != nil, let id = uninstall.pendingConfirmation else { throw CheckFailure(message: "no confirmation") }
        let run = uninstall.finishConfirmation(true, previewId: id)
        for _ in 0..<400 {
            if await rig.uninstall.heldCount == 1 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        try check(uninstall.phase == .executing && rig.sheet.face == .review, "the move runs in the review's place")
        try check(!rig.sheet.close(), "Close waits while a move runs")
        rig.sheet.back()
        try check(uninstall.phase == .executing, "Back cannot end a move either")
        await rig.uninstall.release(report: UninstallTests.report([("app", .movedToTrash), ("cache", .movedToTrash)], stopped: nil))
        await run?.value
    }

    private static func aFinishedRunLeavesItsLineAndShowDetails() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let uninstall = rig.sheet.uninstall
        await rig.sheet.uninstallPressed(try row(rig, "Discord"))?.value
        guard uninstall.requestMove() != nil, let id = uninstall.pendingConfirmation else { throw CheckFailure(message: "no confirmation") }
        await uninstall.finishConfirmation(true, previewId: id)?.value
        let executions = await rig.uninstall.executions
        try check(executions.count == 1 && Set(executions[0].items) == ["app", "cache"], "exactly the ticked ids move: \(executions)")
        // What the host does when a run finishes.
        uninstall.close()
        let line = rig.sheet.line
        try check(rig.sheet.face == .list && line?.action == .showDetails && line?.dismiss == .payoff && line?.title == "Discord uninstalled"
                    && line?.detail?.hasSuffix(" moved to the Trash") == true, "the list shows the result line with Show Details: \(String(describing: line))")
        rig.sheet.show("/Applications/Safari.app")
        rig.sheet.showDetails()
        try check(rig.sheet.face == .report, "the report takes the list's place")
        try check(rig.sheet.shownApp == nil, "and lets go of the row Search opened the sheet at")
        rig.sheet.back()
        try check(rig.sheet.face == .list && rig.sheet.line != nil, "Back keeps the line")
        rig.sheet.dismiss(.payoff)
        try check(rig.sheet.line == nil && uninstall.payoff == nil, "its × drops the result")
    }

    private static func theUpdateReviewTakesTheListsPlace() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        try check(!rig.sheet.updateAllControl.enabled, "Update All is off before the check has read anything")
        await rig.sheet.cask.loadOutdated()?.value
        try check(rig.sheet.updateAllControl.enabled && AppsTableCopy.updateAll(rig.sheet.updates.count) == "Update All (3)…", "three updates")
        rig.sheet.show(discord)
        await rig.sheet.updateAllPressed()?.value
        try check(rig.sheet.shownApp == nil, "the review lets go of the row Search opened the sheet at")
        try check(rig.sheet.face == .updates && rig.sheet.cask.updatePreview != nil, "the update review takes the list's place")
        let executed = await rig.cask.executeCount
        try check(executed == 0, "opening it updates nothing")
        rig.sheet.back()
        try check(rig.sheet.face == .list && !rig.sheet.cask.isOpen, "Back returns to the list")
        await rig.sheet.updateAllPressed()?.value
        try check(rig.sheet.close() && !rig.sheet.cask.isOpen, "Close drops the update review")
    }

    private static func aQuitForAnUninstallHoldsTheUpdatesAndOpensNoReviewOverOne() async throws {
        let rig = await make(live: true)
        defer { rig.cleanup() }
        await rig.sheet.cask.loadOutdated()?.value
        try check(rig.sheet.updateAllControl.enabled, "Update All is on before the press")
        let discordRow = try row(rig, "Discord")
        let task = rig.sheet.uninstallPressed(discordRow)
        try await until("the question") { rig.actions.pending != nil }
        try check(!rig.sheet.updateAllControl.enabled, "Update All is held while the quit runs")
        if let update = rig.sheet.updates.first, let updateRow = rig.sheet.rows(running: [discord]).first(where: { $0.update?.id == update.id }) {
            try check(!rig.sheet.rowUpdateControl(updateRow, update).enabled, "so is a row's Update")
        }
        // An update flow that opens by another way meanwhile (the control is held here, not the model).
        _ = rig.sheet.cask.openUpdate(rig.sheet.updates.map(\.id))
        guard let request = rig.actions.pending else { throw CheckFailure(message: "no question") }
        rig.actions.confirm(request)
        await task?.value
        let previews = await rig.uninstall.previewCount
        try check(rig.quits.sent == 1 && previews == 0 && !rig.sheet.uninstall.isOpen && rig.sheet.face == .updates,
                  "the app quit and no uninstall review opens over the update review")
        try check(rig.actions.notice?.tone != .warning, "and no warning toast is posted for it")
    }

    private static func aRefusedQuitIsReportedOnTheLineAlone() async throws {
        let rig = await make(live: true, resolution: .unavailable("Discord can’t be quit from here."))
        defer { rig.cleanup() }
        await rig.sheet.uninstallPressed(try row(rig, "Discord"))?.value
        try check(rig.sheet.line == BoardApplicationsSheet.Line(mark: .warning, title: "Discord can’t be quit from here.", dismiss: .quit),
                  "the line carries the reason: \(String(describing: rig.sheet.line))")
        try check(rig.actions.notice == nil, "and no toast repeats it: \(String(describing: rig.actions.notice))")
        // The page keeps its toast: the same quit with the default still posts.
        let page = await make(live: true)
        defer { page.cleanup() }
        let outcome = await AppQuitControl.quit(.unavailable("No."), actions: page.actions)
        try check(outcome == .refused("No.") && page.actions.notice?.text == "No.", "AppQuitControl posts a refusal unless told not to")
    }

    private static func theFocusIdOfAnActionNamesItsRow() throws {
        let path = "/Applications/Discord.app"
        try check(BoardApplicationsSheet.rowID(of: path) == path, "a row's own id is itself")
        for name in BoardApplicationsSheet.actionNames {
            try check(BoardApplicationsSheet.rowID(of: "\(path)#\(name)") == path, "\(name) maps to its row")
        }
        try check(BoardApplicationsSheet.rowID(of: "/Applications/C#.app") == "/Applications/C#.app", "a # in a name is not an action")
        try check(BoardApplicationsSheet.rowID(of: "/Applications/C#.app#uninstall") == "/Applications/C#.app", "and an action after it still maps")
    }

    private static func theTileOpensTheSheet() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-apps-state-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = InFlightMarker(directory: directory)
        let state = AppState(uninstallEngine: FakeUninstallEngine(marker: marker), caskEngine: FakeCaskEngine(marker: marker), markerDirectory: directory)
        state.openDiskSheet()
        state.boardFollow(.largeFiles)
        state.screen = .apps
        try check(state.screen == .overview && state.boardSheet == .applications && state.boardTrail.isEmpty && state.actions.notice == nil,
                  "the tile, Search and the menu bar open the sheet as a new trail, with no toast: \(String(describing: state.boardSheet))")
        try check(!state.uninstall.isOpen && !state.cask.isOpen, "opening it reviews nothing")
        state.boardSheet = nil
        state.openFromPopoverBoard(.screen(.apps))
        try check(state.boardSheet == .applications, "the menu bar popover's tile opens it too")
    }
}
