import AppKit
import TinyEngine

@MainActor enum UpdaterTests {
    /// Called only from the disposable bundle created by test-native.sh. No feed is fetched.
    static func configuredStartup() throws {
        guard let identifier = Bundle.main.bundleIdentifier,
              identifier.hasPrefix("com.mxrsv.tinysift.updater-check."),
              Bundle.main.object(forInfoDictionaryKey: "SUEnableAutomaticChecks") as? Bool == false else {
            throw CheckFailure(message: "updater startup check requires its isolated test bundle")
        }
        defer { UserDefaults.standard.removePersistentDomain(forName: identifier) }
        _ = NSApplication.shared
        let delegate = TinyAppDelegate()
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        try check(delegate.updater.isAvailable && delegate.updater.canCheckForUpdates,
                  "configured startup enables the real Sparkle updater")
        try check(!delegate.updater.automaticallyChecksForUpdates, "Settings reads the existing automatic-check choice")
        try check(UserDefaults.standard.persistentDomain(forName: identifier)?["SUEnableAutomaticChecks"] == nil,
                  "starting does not manufacture an automatic-check preference")
        delegate.updater.setAutomaticallyChecksForUpdates(true)
        try check(delegate.updater.automaticallyChecksForUpdates && UserDefaults.standard.bool(forKey: "SUEnableAutomaticChecks"),
                  "an explicit Settings change uses Sparkle's persisted preference and KVO state")
        let enabledAfterRelaunch = AppUpdater()
        enabledAfterRelaunch.start()
        try check(enabledAfterRelaunch.isAvailable && enabledAfterRelaunch.automaticallyChecksForUpdates
                  && UserDefaults.standard.bool(forKey: "SUEnableAutomaticChecks"),
                  "a fresh adapter preserves an enabled automatic-check preference")
        delegate.updater.setAutomaticallyChecksForUpdates(false)
        try check(!delegate.updater.automaticallyChecksForUpdates && !UserDefaults.standard.bool(forKey: "SUEnableAutomaticChecks"),
                  "turning automatic checks off persists in Sparkle")
        try check(delegate.updater.canCheckForUpdates, "manual checking remains available with automatic checks off")
        delegate.updater.start()
        try check(delegate.updater.canCheckForUpdates, "starting twice keeps the updater available")
        let relaunched = AppUpdater()
        relaunched.start()
        try check(relaunched.isAvailable && !relaunched.automaticallyChecksForUpdates,
                  "a fresh adapter preserves Sparkle's saved choice")
        print("PASS: configured Sparkle startup (real controller, persisted auto-check choice, manual check eligibility, repeated start, no network check)")
    }

    static func run() throws {
        try configurationRequiresHTTPSAndPublicKey()
        try terminationWaitsForMutations()
        try theRailMarkFollowsSparkle()
        try theRailMarkSurvivesARelaunch()
        print("PASS: 4 updater checks (configuration, termination during tracked mutations, rail mark, rail mark after relaunch)")
    }

    /// Plain numeric builds, compared the way the tests need; the app uses Sparkle's comparator.
    private static func newer(_ candidate: String, _ running: String) -> Bool {
        candidate.compare(running, options: .numeric) == .orderedDescending
    }

    private static func tracker(_ record: UpdateRecord = UpdateRecord(), build: String = "14") -> UpdateTracker {
        UpdateTracker(record: record, build: build, display: build == "14" ? "0.7.2" : "0.7.3", isNewer: newer)
    }

    /// Sidebar foot UF1, UF4.
    private static func theRailMarkFollowsSparkle() throws {
        var rail = tracker()
        try check(rail.mark == .none, "before any check the rail draws no box")
        rail.found(build: "15", display: "0.7.3")
        try check(rail.mark == .available("0.7.3"), "a found update shows the blue box with its version")
        rail.cycleFinished(failed: true)
        try check(rail.mark == .available("0.7.3"), "a scheduled check that fails leaves the box as it was")
        rail.skipped()
        try check(rail.mark == .none && rail.record == UpdateRecord(), "Skip This Version removes the box and confirms nothing")
        rail.notFound()
        try check(rail.mark == .upToDate("0.7.2") && rail.record.confirmedBuild == "14", "no update found: up to date, this build")
        rail.checkStarted()
        try check(rail.mark == .checking, "the rail's own check spins in the box")
        rail.cycleFinished(failed: true)
        try check(rail.mark == .failed, "the rail's own check that fails shows the triangle")
        rail.checkStarted()
        rail.found(build: "15", display: "0.7.3")
        rail.cycleFinished(failed: false)
        try check(rail.mark == .available("0.7.3"), "the rail's check that finds an update turns the box blue")
        try check(MenuBarMenuItem.installTitle("0.7.3") == "Install Update 0.7.3…", "the right-click item names the waiting version")
    }

    private static func theRailMarkSurvivesARelaunch() throws {
        let pending = UpdateRecord(pending: .init(build: "15", display: "0.7.3"), confirmedBuild: nil)
        try check(tracker(pending).mark == .available("0.7.3"), "a waiting update survives a relaunch")
        try check(tracker(pending, build: "15").mark == .upToDate("0.7.3") && tracker(pending, build: "15").record.pending == nil,
                  "relaunched on the update the last check found: installed, and that check said it is the newest")
        try check(tracker(pending, build: "16").mark == .none, "relaunched past it: this build has not been checked yet")
        let current = UpdateRecord(pending: nil, confirmedBuild: "14")
        try check(tracker(current).mark == .upToDate("0.7.2"), "up to date survives a relaunch of the same build")
        try check(tracker(current, build: "15").mark == .none, "a different build has not been checked yet")
    }

    private static func configurationRequiresHTTPSAndPublicKey() throws {
        let key = Data(repeating: 7, count: 32).base64EncodedString()
        let feed = "https://updates.example.com/appcast.xml"
        try check(AppUpdater.isConfigured(["SUFeedURL": feed, "SUPublicEDKey": key]), "valid HTTPS feed and key")
        for url in ["http://updates.example.com/appcast.xml", "file:///tmp/feed.xml", "https:///",
                    "https://name:password@example.com/feed", "https://example.com/feed#fragment",
                    "https://example.com/a b.xml"] {
            try check(!AppUpdater.isConfigured(["SUFeedURL": url, "SUPublicEDKey": key]), "unsafe feed rejected: \(url)")
        }
        for invalid in ["", "not-base64", Data(repeating: 7, count: 31).base64EncodedString()] {
            try check(!AppUpdater.isConfigured(["SUFeedURL": feed, "SUPublicEDKey": invalid]), "invalid key rejected")
        }
        try check(!AppUpdater.isConfigured([:]), "development builds do not check updates")
        try check(!AppUpdater.isConfigured(["SUFeedURL": feed]), "feed without verification key rejected")
        let unavailable = AppUpdater()
        unavailable.setAutomaticallyChecksForUpdates(true)
        unavailable.checkForUpdates()
        try check(!unavailable.isAvailable && !unavailable.canCheckForUpdates && !unavailable.automaticallyChecksForUpdates,
                  "an unavailable updater cannot change preferences or check a feed")
    }

    private static func terminationWaitsForMutations() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = AppState(markerDirectory: directory)
        let delegate = TinyAppDelegate(state: state)
        let app = NSApplication.shared
        try check(delegate.applicationShouldTerminate(app) == .terminateNow, "idle app may quit")
        let operation = UUID()
        try check(state.actions.beginTracked(operation, summary: "Fake cleanup"), "fake mutation holds shared guard")
        try check(delegate.applicationShouldTerminate(app) == .terminateCancel, "update termination cannot interrupt cleanup")
        try check(state.actions.isRunning && state.actions.notice?.tone == .warning, "refusal leaves operation intact and explains retry")
        state.actions.endTracked(operation)
        try check(delegate.applicationShouldTerminate(app) == .terminateNow, "retry may quit after operation finishes")
        // Tracked operations also cover Always keep writes through CleanState.
        let write = UUID()
        try check(state.actions.beginTracked(write, summary: "Fake protection write"), "second mutation starts")
        try check(delegate.applicationShouldTerminate(app) == .terminateCancel, "later mutations are rechecked on every request")
        state.actions.endTracked(write)
        try check(delegate.applicationShouldTerminate(app) == .terminateNow, "completed writes release termination")
    }
}
