import Foundation
import TinyEngine

/// The background check for app updates (P1: AC-U3, AC-U4's native half, AC-U6 to AC-U8).
/// Scripted engines only: `brew` never runs, and nothing is previewed, updated or moved.
@MainActor enum AppUpdatesTests {
    static func run() async throws {
        try scheduleRule()
        try await launchRefreshesWhenDueAndAReLaunchOnlyReads()
        try await aRefreshThatNeverStartedLeavesTheAttempt()
        try await theRefreshWaitsForAReviewAndAReviewWaitsForIt()
        try await refreshOnUpdatesNeverRefreshes()
        try await installedLoadsWithoutThePage()
        try await theMarkIsTheSetSeenInAVisibleWindow()
        try await noHomebrewSpawnsNothing()
        try await oneCheckAtATime()
        try await switchedOffAsksNothing()
        try await aFinishedRunDoesNotHoldTheRefresh()
        try await anotherFeaturesReviewHoldsTheRefresh()
        try await aBusyBackgroundReadKeepsTheList()
        try await aVisitBeforeTheCheckEndsForgetsNothing()
        try await aRunningUpdateIsThePagesOwnNotice()
        print("PASS: 15 app update checks (a running update's progress and Stop are the page's own notice, a finished run waiting for Done does not hold the refresh, another feature's review or write holds it, a busy background read keeps the list, a visit before the launch check ends forgets nothing, schedule rule, launch refresh then a list-only relaunch, an attempt that never started, refresh and review wait for each other, Refresh on Updates, Installed without the page, the mark is the set seen in a visible window, no Homebrew, one check at a time, switch off)")
    }

    private final class Clock {
        var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    }

    private struct Rig {
        let state: AppState
        let cask: FakeCaskEngine
        let uninstall: FakeUninstallEngine
        let clock: Clock
        let suite: String
        let cleanup: () -> Void
    }

    /// An app with the switch on. `suite` reuses a store, as a relaunch does.
    private static func make(suite: String? = nil, clock: Clock = Clock()) -> Rig {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-app-updates-\(UUID().uuidString)")
        let name = suite ?? "tiny-app-updates-\(UUID().uuidString)"
        let marker = InFlightMarker(directory: directory)
        let cask = FakeCaskEngine(marker: marker), uninstall = FakeUninstallEngine(marker: marker)
        let state = AppState(uninstallEngine: uninstall, caskEngine: cask, markerDirectory: directory,
                             cleanDefaults: UserDefaults(suiteName: name)!, now: { clock.now })
        state.appUpdatesOn = true
        state.appUpdates.installedRetry = .milliseconds(5)
        return Rig(state: state, cask: cask, uninstall: uninstall, clock: clock, suite: name, cleanup: {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: name)
        })
    }

    /// Status audit 2026-12-11: a running update's `Updating X… N of M` and its Stop never showed. The run holds the window's running
    /// banner, which the window leaves to the page while a CLEAN feature writes (`cleanFeatureWrites`), and the page stepped aside for
    /// any banner. The page now steps aside only for a toast the window draws (`drawsActionToast`).
    private static func aRunningUpdateIsThePagesOwnNotice() async throws {
        let rig = make()
        defer { rig.cleanup() }
        await rig.state.cask.loadOutdated()?.value
        await rig.state.cask.openUpdate(["ghostty"])?.value
        await rig.cask.holdExecute()
        let run = rig.state.cask.update()
        try await waitFor("the update to reach its engine") { await rig.cask.heldCount == 1 }
        try check(rig.state.cask.isExecuting && rig.state.cask.stage != nil, "the update runs")
        guard case .running? = rig.state.actions.banner else { throw CheckFailure(message: "the update holds the running banner") }
        try check(rig.state.cleanFeatureWrites && !rig.state.drawsActionToast,
                  "the window draws no toast for it, so the page draws its progress and Stop")
        await rig.cask.release(report: CaskRunReport(done: ["ghostty"], failed: [], skipped: []))
        await run?.value
        try check(!rig.state.cask.isExecuting && !rig.state.drawsActionToast, "nothing runs or waits to be read after it")
    }

    private static func waitFor(_ what: String, _ condition: @escaping () async -> Bool) async throws {
        for _ in 0..<2_000 where !(await condition()) { try await Task.sleep(for: .milliseconds(1)) }
        let reached = await condition()
        try check(reached, "timed out waiting for \(what)")
    }

    /// Launch, and wait for the check and the Installed list.
    private static func launch(_ rig: Rig) async throws {
        await rig.state.startAppUpdates(tick: nil)?.value
        try await waitFor("Installed to load") { rig.state.uninstall.apps.count == 2 }
    }

    private static let day = UpdateCheckSchedule.refreshInterval

    // MARK: Checks

    /// AC-U3: due exactly when the last attempt is more than a day old; only a refresh that ran moves it; a list read never does.
    private static func scheduleRule() throws {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        try check(UpdateCheckSchedule.never.refreshDue(at: start), "never refreshed: due")
        let tried = UpdateCheckSchedule.never.recording(.refreshed, at: start)
        try check(!tried.refreshDue(at: start.addingTimeInterval(day)), "a day to the second: not due")
        try check(tried.refreshDue(at: start.addingTimeInterval(day + 1)), "more than a day: due")
        try check(tried.refreshDue(at: start.addingTimeInterval(-60)), "an attempt in the future (clock set back): due")
        try check(UpdateCheckSchedule.never.recording(.ended, at: start).lastRefreshAttempt == start, "a timeout or a Homebrew failure counts as an attempt")
        try check(tried.recording(.offline, at: start.addingTimeInterval(day + 9)) == tried, "no network is not the day's attempt (a wake before the network)")
        try check(tried.recording(.deferred, at: start.addingTimeInterval(9)) == tried && tried.recording(nil, at: start.addingTimeInterval(9)) == tried,
                  "a refresh that never started leaves the attempt")
        let read = tried.recordingListRead(at: start.addingTimeInterval(5))
        try check(read.lastRefreshAttempt == start && read.lastListRead == start.addingTimeInterval(5), "a list read moves only its own time")
    }

    /// AC-U7, AC-U3, the AC-U11 sequence on fakes: a first launch refreshes and reads once and the row says 3 updates; a relaunch
    /// within a day reads only, and keeps the count until Applications is opened.
    private static func launchRefreshesWhenDueAndAReLaunchOnlyReads() async throws {
        let first = make()
        defer { first.cleanup() }
        try await launch(first)
        let calls = await first.cask.calls
        try check(calls == ["homebrew", "refresh", "homebrew", "outdated"], "launch: one refresh, then one list read: \(calls)")
        let listed = await first.uninstall.calls
        try check(listed == ["list"], "Installed is read once after launch: \(listed)")
        try check(first.state.sidebarMark(of: .apps) == .result("3 updates"), "the row says 3 updates: \(String(describing: first.state.sidebarMark(of: .apps)))")
        try check(first.state.appUpdates.schedule.lastRefreshAttempt == first.clock.now && first.state.appUpdates.schedule.lastListRead == first.clock.now,
                  "both times are stored")

        first.clock.now = first.clock.now.addingTimeInterval(3_600)
        let again = make(suite: first.suite, clock: first.clock)
        try check(again.state.appUpdates.schedule.lastRefreshAttempt == first.clock.now.addingTimeInterval(-3_600), "the times survive a new AppState")
        try await launch(again)
        let relaunched = await again.cask.calls
        try check(relaunched == ["homebrew", "homebrew", "outdated"], "a relaunch within a day reads the list only: \(relaunched)")
        try check(again.state.sidebarMark(of: .apps) == .result("3 updates"), "the count stays until Applications is opened")
        let asked = await again.cask.previewCount + again.cask.executeCount
        try check(asked == 0, "the check never asks for a preview or a run (UP7)")
    }

    /// AC-U3: a refresh core defers (Homebrew's lock, the gate) leaves the attempt, so the next tick tries again; a lost network
    /// moves it; a list failure after a refresh that ran does not make the refresh due again, and shows the triangle (UP5).
    private static func aRefreshThatNeverStartedLeavesTheAttempt() async throws {
        let rig = make()
        defer { rig.cleanup() }
        await rig.cask.useRefresh(.deferred)
        try await launch(rig)
        try check(rig.state.appUpdates.schedule.lastRefreshAttempt == nil, "a deferred refresh is not an attempt")
        try check(rig.state.sidebarMark(of: .apps) == .result("3 updates"), "the launch still reads the list")
        await rig.cask.useRefresh(.ended)
        await rig.cask.failList(with: CaskEngineError.refused(problem: "Homebrew reported an error.", recovery: "Try again."))
        await rig.state.appUpdates.check(launch: false).value
        try check(rig.state.appUpdates.schedule.lastRefreshAttempt == rig.clock.now, "a refresh that ended (a timeout, Homebrew's failure) is an attempt")
        try check(!rig.state.appUpdates.schedule.refreshDue(at: rig.clock.now.addingTimeInterval(60)), "a failed list read does not make it due again")
        try check(rig.state.sidebarMark(of: .apps) == .failed, "a failed list read is the orange triangle")
    }

    /// AC-U4 native half, UP2, UP4: no refresh while a review is open; while it runs, a review does not open (the button names the
    /// refresh), a manual read joins it, and the row's spinner shows during the refresh itself.
    private static func theRefreshWaitsForAReviewAndAReviewWaitsForIt() async throws {
        let rig = make()
        defer { rig.cleanup() }
        await rig.state.cask.loadOutdated()?.value
        await rig.state.cask.openUpdate(["ghostty"])?.value
        try check(rig.state.cask.flow != .idle, "a review is open")
        try check(rig.state.cask.refreshIndex() == nil, "no refresh while a review is open")
        rig.state.cask.close()

        await rig.cask.holdRefresh()
        let refresh = rig.state.cask.refreshIndex()
        try await waitFor("the refresh to reach its engine") { await rig.cask.heldRefreshCount == 1 }
        try check(rig.state.sidebarJobs(of: .apps).contains(.reading) && rig.state.runningScans.contains(.caskList),
                  "the row's spinner shows during the refresh itself")
        try check(rig.state.cask.openUpdate(["ghostty"]) == nil && rig.state.cask.waitReason == CaskStateCopy.refreshing,
                  "a review waits, and says it waits for the refresh")
        try check(rig.state.cask.loadOutdated() == nil && rig.state.cask.loadCatalogue() == nil, "a list read joins the refresh")
        await rig.cask.releaseRefresh()
        let outcome = await refresh?.value
        try check(outcome == .refreshed && !rig.state.cask.refreshing, "the refresh ends")
    }

    /// AC-U3: Refresh on Updates reads at once and never runs `brew update`.
    private static func refreshOnUpdatesNeverRefreshes() async throws {
        let rig = make()
        defer { rig.cleanup() }
        try await launch(rig)
        rig.state.screen = .apps
        await rig.state.cask.loadOutdated()?.value
        let calls = await rig.cask.calls
        try check(calls.filter { $0 == "refresh" }.count == 1 && calls.last == "outdated", "Refresh reads the list only: \(calls)")
    }

    /// AC-U6: a write holding the gate at launch leaves Installed Waiting; it loads once the gate frees, Applications never opened.
    /// A Homebrew run that changed an app reads it again.
    private static func installedLoadsWithoutThePage() async throws {
        let rig = make()
        defer { rig.cleanup() }
        await rig.uninstall.failList(with: FfiError.Busy)
        await rig.state.startAppUpdates(tick: nil)?.value
        try await waitFor("Installed to wait") { rig.state.uninstall.isWaitingToList }
        await rig.uninstall.failList(with: nil)
        try await waitFor("Installed to load") { rig.state.uninstall.apps.count == 2 }
        try check(!rig.state.showsApplications, "Applications never opened")
        let before = await rig.uninstall.calls.filter { $0 == "list" }.count
        await rig.state.cask.openUpdate(["ghostty"])?.value
        await rig.state.cask.update()?.value
        try await waitFor("Installed to be read after the run") { await rig.uninstall.calls.filter { $0 == "list" }.count == before + 1 }
    }

    /// AC-U7: the mark is the set of token and version, seen only in a visible window, and remembered across launches.
    private static func theMarkIsTheSetSeenInAVisibleWindow() async throws {
        let rig = make()
        defer { rig.cleanup() }
        rig.state.screen = .apps
        rig.state.visible = false
        try await launch(rig)
        try check(rig.state.sidebarMark(of: .apps) == .result("3 updates"), "a check that ends while Applications sits in a hidden window shows its mark")
        rig.state.visible = true
        try check(rig.state.sidebarMark(of: .apps) == nil, "showing the window on Applications counts as seen")
        rig.state.screen = .overview
        try check(rig.state.sidebarMark(of: .apps) == nil, "seen stays seen")

        let same = make(suite: rig.suite, clock: rig.clock)
        try await launch(same)
        try check(same.state.sidebarMark(of: .apps) == nil, "a relaunch with the same set shows no mark")

        let other = make(suite: rig.suite, clock: rig.clock)
        await other.cask.useUpdates([CaskUpdate(id: "ghostty", name: "Ghostty", from: "1.1.0", to: "1.3.0", isRunning: false),
                                     CaskUpdate(id: "zed", name: "Zed", from: "0.150.0", to: "0.151.0", isRunning: true),
                                     CaskUpdate(id: "cursor", name: "Cursor", from: "0.4.0", to: "0.5.0", isRunning: false)])
        try await launch(other)
        try check(other.state.sidebarMark(of: .apps) == .result("3 updates"), "three other updates are news, though still three")
    }

    /// AC-U8: without Homebrew the check spawns nothing past the status and the row has no mark.
    private static func noHomebrewSpawnsNothing() async throws {
        let rig = make()
        defer { rig.cleanup() }
        await rig.cask.useStatus(.missing)
        try await launch(rig)
        let calls = await rig.cask.calls
        try check(calls == ["homebrew"], "no list, no refresh: \(calls)")
        try check(rig.state.sidebarMark(of: .apps) == nil && rig.state.appUpdates.schedule == .never, "no mark, nothing stored")
    }

    /// UP4: a check asked while one runs is that one.
    private static func oneCheckAtATime() async throws {
        let rig = make()
        defer { rig.cleanup() }
        await rig.cask.holdRefresh()
        let first = rig.state.appUpdates.check(launch: true)
        try await waitFor("the refresh to start") { await rig.cask.heldRefreshCount == 1 }
        let second = rig.state.appUpdates.check(launch: false)
        try check(first == second && rig.state.appUpdates.isRunning, "the second ask joins the first")
        await rig.cask.releaseRefresh()
        await first.value
        let refreshes = await rig.cask.calls.filter { $0 == "refresh" }.count
        try check(refreshes == 1 && !rig.state.appUpdates.isRunning, "one refresh ran")
    }

    /// AU21: with the switch off nothing starts, so a release asks Homebrew nothing until a tab opens.
    private static func switchedOffAsksNothing() async throws {
        let rig = make()
        defer { rig.cleanup() }
        rig.state.appUpdatesOn = false
        try check(rig.state.startAppUpdates(tick: nil) == nil, "nothing starts")
        await Task.yield()
        let calls = await rig.cask.calls, listed = await rig.uninstall.calls
        try check(calls.isEmpty && listed.isEmpty, "nothing was asked: \(calls) \(listed)")
    }

    /// Build review C1: a run's result waiting for Done is no open review, so the hourly refresh still runs.
    private static func aFinishedRunDoesNotHoldTheRefresh() async throws {
        let rig = make()
        defer { rig.cleanup() }
        try await launch(rig)
        await rig.state.cask.openUpdate(["ghostty"])?.value
        await rig.state.cask.update()?.value
        try check(rig.state.cask.report != nil && !rig.state.cask.holdsReview, "the result tile waits for Done")
        rig.clock.now = rig.clock.now.addingTimeInterval(day + 1)
        await rig.state.appUpdates.check(launch: false).value
        let refreshes = await rig.cask.calls.filter { $0 == "refresh" }.count
        try check(refreshes == 2 && rig.state.appUpdates.schedule.lastRefreshAttempt == rig.clock.now, "the tick refreshed")
    }

    /// Build review C2: `brew update` holds core's cask slot and every write waits for it, so it does not start while another
    /// feature has a review open or a write running; that is no attempt.
    private static func anotherFeaturesReviewHoldsTheRefresh() async throws {
        let rig = make()
        defer { rig.cleanup() }
        var open = true
        await rig.state.startAppUpdates(tick: nil)?.value
        rig.state.appUpdates.otherWorkOpen = { open }
        let first = await rig.cask.calls.filter { $0 == "refresh" }.count
        rig.clock.now = rig.clock.now.addingTimeInterval(day + 1)
        await rig.state.appUpdates.check(launch: false).value
        let held = await rig.cask.calls.filter { $0 == "refresh" }.count
        try check(held == first && rig.state.appUpdates.schedule.refreshDue(at: rig.clock.now), "no refresh while another review is open")
        open = false
        await rig.state.appUpdates.check(launch: false).value
        let later = await rig.cask.calls.filter { $0 == "refresh" }.count
        try check(later == first + 1, "the next tick refreshes")
    }

    /// Build review C4: when another operation holds core's gate as the background reads, the row keeps what it had (UP2: no mark).
    private static func aBusyBackgroundReadKeepsTheList() async throws {
        let rig = make()
        defer { rig.cleanup() }
        try await launch(rig)
        rig.clock.now = rig.clock.now.addingTimeInterval(day + 1)
        await rig.cask.failList(with: CaskEngineError.busy)
        await rig.state.appUpdates.check(launch: false).value
        try check(rig.state.cask.updates.count == 3 && rig.state.sidebarMark(of: .apps) == .result("3 updates"),
                  "contention is no failure: \(String(describing: rig.state.sidebarMark(of: .apps)))")
        await rig.state.cask.loadOutdated()?.value
        try check(rig.state.sidebarMark(of: .apps) == .failed, "a read the person asked for still says it could not read")
    }

    /// Build review C3: a visit to Applications while the launch check still runs does not forget the set seen last time.
    private static func aVisitBeforeTheCheckEndsForgetsNothing() async throws {
        let rig = make()
        defer { rig.cleanup() }
        try await launch(rig)
        rig.state.screen = .apps
        rig.state.screen = .overview
        let again = make(suite: rig.suite, clock: rig.clock)
        await again.cask.holdRefresh()
        rig.clock.now = rig.clock.now.addingTimeInterval(day + 1)
        let running = again.state.startAppUpdates(tick: nil)
        try await waitFor("the refresh to start") { await again.cask.heldRefreshCount == 1 }
        again.state.screen = .apps
        again.state.screen = .overview
        await again.cask.releaseRefresh()
        await running?.value
        try check(again.state.sidebarMark(of: .apps) == nil, "the same set as last time is still seen")
    }
}
