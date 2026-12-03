import Foundation

/// UR-G5: when the app may quit and reopen itself, and the order of the two steps. A fake launcher counts them; nothing starts or quits.
@MainActor enum AppRelaunchTests {
    private final class FakeRelauncher: AppRelauncher {
        var starts = 0, quits = 0
        let succeeds: Bool
        /// Runs while the new copy is starting: a check begins work there.
        var whileStarting: () -> Void = {}
        init(succeeds: Bool) { self.succeeds = succeeds }
        func startNewInstance() async -> Bool { starts += 1; whileStarting(); return succeeds }
        func quitThisInstance() { quits += 1 }
    }

    static func run() async throws {
        try await decidesFromWhatRuns()
        try await relaunchesInOrderAndStaysOpenOnFailure()
        try offersTheButtonUntilAccessIsObserved()
        print("PASS: 3 relaunch checks (blocked while work runs, the new copy starts before this one quits and this one stays when work began meanwhile, shown until access is observed)")
    }

    private static func decidesFromWhatRuns() async throws {
        try check(AppRelaunch.blockedReason(.init()) == nil, "nothing running: it may relaunch")
        try check(AppRelaunch.blockedReason(.init(actionRunning: true)) != nil, "a running action blocks it")
        try check(AppRelaunch.blockedReason(.init(cleanBusy: true))?.hasPrefix("Clean is working") == true, "Clean working blocks it, by name")
        try check(AppRelaunch.blockedReason(.init(writeElsewhere: true)) != nil, "a write on another screen blocks it")
        try check(AppRelaunch.blockedReason(.init(scanElsewhere: RunningScan.largeFiles.holdsUp))?.hasPrefix("Large Files is scanning") == true,
                  "another feature's scan blocks it, in that scan's words")
        for reason in [AppRelaunch.blockedReason(.init(actionRunning: true)), AppRelaunch.blockedReason(.init(cleanBusy: true))] {
            try check(reason?.hasSuffix("Wait for it to finish.") == true, "the reason says what to do")
        }
    }

    private static func relaunchesInOrderAndStaysOpenOnFailure() async throws {
        let works = FakeRelauncher(succeeds: true)
        let launched = await AppRelaunch.perform({ .init() }, using: works)
        try check(launched == .relaunching && works.starts == 1 && works.quits == 1, "it starts the new copy once, then quits this one once")
        let fails = FakeRelauncher(succeeds: false)
        let failed = await AppRelaunch.perform({ .init() }, using: fails)
        try check(failed == .couldNotStart && fails.starts == 1 && fails.quits == 0, "a failed start leaves this copy open")
        let busy = FakeRelauncher(succeeds: true)
        let outcome = await AppRelaunch.perform({ .init(actionRunning: true) }, using: busy)
        try check(outcome == .blocked(AppRelaunch.blockedReason(.init(actionRunning: true)) ?? "") && busy.starts == 0 && busy.quits == 0,
                  "while work runs it neither starts nor quits")
        // Work that begins while the new copy starts: the second copy is open, this one is not quit, and the row can say so.
        let racing = FakeRelauncher(succeeds: true)
        var activity = AppRelaunch.Activity()
        racing.whileStarting = { activity.cleanBusy = true }
        let raced = await AppRelaunch.perform({ activity }, using: racing)
        try check(raced == .secondCopyOpen && racing.starts == 1 && racing.quits == 0, "work that began while the new copy started keeps this one open")
        try check(AppRelaunch.secondCopyNote.contains("second copy") && AppRelaunch.secondCopyNote.contains("stays until"),
                  "the row says a second copy is open and this one stays until the work ends")
    }

    private static func offersTheButtonUntilAccessIsObserved() throws {
        try check(AppRelaunch.offered(for: .blocked("scope")), "blocked access offers it")
        try check(AppRelaunch.offered(for: .notVerified("scope")), "access that could not be verified offers it")
        try check(!AppRelaunch.offered(for: .observed("scope")), "observed access does not")
        try check(!AppRelaunch.offered(for: .checking), "an unanswered check does not flash it")
    }
}
