import Foundation
import TinyEngine

/// The cask adapter: the core's records mapped from hand-built values, and the cancel and error bridge on a real session that
/// never reaches `brew` (a task cancelled before the call stops at the token, before Homebrew is even looked up).
enum CaskAdapterTests {
    static func run() async throws {
        try catalogueSetsAvailabilityFromThisMac()
        try outdatedTreatsAnUnknownRunStateAsRunning()
        try updatesFlagAnAppTheMacDoesNotHave()
        try installPreviewKeepsTheCoresWords()
        try updatePreviewMapsEveryItem()
        try previewsCarryBrewEnvWarnings()
        try progressNamesTheCask()
        try reportKeepsDoneFailedAndSkippedApart()
        try await errorsKeepTheirMeaning()
        try await cancellingTheTaskStopsBeforeBrew()
        try refreshOutcomesKeepTheirMeaning()
        print("PASS: 11 cask adapter checks (catalogue, unknown run state, missing app, install refusals, update preview, brew.env warnings, progress, report, errors, cancel bridge, refresh outcomes)")
    }

    /// The background refresh's ending (UP1): no network is `offline`, which is not the day's
    /// attempt; any other end is `ended`.
    private static func refreshOutcomesKeepTheirMeaning() throws {
        func ended(_ kind: FfiCaskFailureKind) -> FfiIndexRefresh {
            .ended(failure: FfiCaskFailure(kind: kind, problem: "p", recovery: "r", subject: nil, detail: nil))
        }
        try check(CaskMapping.refresh(.refreshed) == .refreshed && CaskMapping.refresh(.deferred) == .deferred, "refreshed and deferred")
        try check(CaskMapping.refresh(ended(.network)) == .offline, "no network is offline")
        try check(CaskMapping.refresh(ended(.timedOut)) == .ended && CaskMapping.refresh(ended(.brewFailed)) == .ended, "a timeout or a failure ended")
    }

    private static func catalogueSetsAvailabilityFromThisMac() throws {
        func app(_ token: String, _ group: FfiCaskGroup, onThisMac: Bool, tracked: Bool = false) -> FfiCaskCatalogueApp {
            FfiCaskCatalogueApp(token: token, name: token.capitalized, blurb: "\(token) blurb", group: group, bundleId: "com.example.\(token)",
                                onThisMac: onThisMac, trackedByHomebrew: tracked)
        }
        let mapped = CaskMapping.catalogue([app("ghostty", .recommended, onThisMac: false), app("iterm2", .recommended, onThisMac: true),
                                            app("zed", .more, onThisMac: false, tracked: true)])
        try check(mapped.map(\.id) == ["ghostty", "iterm2", "zed"] && mapped.map(\.name) == ["Ghostty", "Iterm2", "Zed"]
                  && mapped[0].blurb == "ghostty blurb", "the token, name and blurb carry over in the core's order")
        try check(mapped.map(\.group) == [.recommended, .recommended, .more], "the group carries over")
        try check(mapped.map(\.bundleId) == ["com.example.ghostty", "com.example.iterm2", "com.example.zed"],
                  "the bundle identifier carries over, so an app is opened and drawn by identity, never by name")
        try check(mapped.map(\.availability) == [.available, .onThisMac, .available],
                  "on this Mac is the core's identity match; an app Homebrew still lists but the Mac lost stays available")
        try check(mapped.map(\.trackedByHomebrew) == [false, false, true] && mapped.map(\.hasStaleHomebrewRecord) == [false, false, true],
                  "Homebrew's record carries over, and only a listed app the Mac does not have is stale")
        let installed = CaskMapping.catalogue([app("iterm2", .recommended, onThisMac: true, tracked: true)])
        try check(installed[0].trackedByHomebrew && !installed[0].hasStaleHomebrewRecord, "an installed app Homebrew tracks is not stale")
        try check(CaskMapping.status(.present(path: "/opt/homebrew/bin/brew", warnings: [])) == .present && CaskMapping.status(.missing) == .missing,
                  "Homebrew is present or missing")
    }

    private static func outdatedTreatsAnUnknownRunStateAsRunning() throws {
        func cask(_ token: String, _ state: FfiAppRunState, refusal: FfiCaskFailure? = nil) -> FfiOutdatedCask {
            FfiOutdatedCask(token: token, name: token.capitalized, fromVersion: "1.0", version: "2.0", downloadHost: "github.com", refusal: refusal,
                            appPath: "/Applications/\(token).app", runState: state)
        }
        let admin = failure(.needsAdministrator, "It asks for a password.", "Use Terminal.")
        let mapped = CaskMapping.outdated([cask("a", .notRunning), cask("b", .running), cask("c", .unknown(detail: "no process list")),
                                           cask("d", .notRunning, refusal: admin)], appIsPresent: { _ in true })
        try check(mapped.map(\.isRunning) == [false, true, true, false], "unknown is running: its update would be refused, so the app is never offered")
        try check(mapped[0] == CaskUpdate(id: "a", name: "A", from: "1.0", to: "2.0", isRunning: false, appPath: "/Applications/a.app"),
                  "versions, names and the core's app path carry over")
        try check(mapped[3].refusal == CaskRefusal(problem: "It asks for a password.", recovery: "Use Terminal."), "a refusal keeps the core's words")
    }

    /// The core's path says where a cask would install, not that the app is there: a path that names no installed bundle leaves the
    /// update out of the list and flags it in the review. A cask with no path (an installer with no app) is kept and never flagged.
    private static func updatesFlagAnAppTheMacDoesNotHave() throws {
        let present: (String) -> Bool = { $0 == "/Applications/A.app" }
        func cask(_ token: String, _ path: String?) -> FfiOutdatedCask {
            FfiOutdatedCask(token: token, name: token.capitalized, fromVersion: "1.0", version: "2.0", downloadHost: nil, refusal: nil, appPath: path, runState: .notRunning)
        }
        let listed = CaskMapping.outdated([cask("a", "/Applications/A.app"), cask("b", "/Applications/B.app"), cask("c", nil)], appIsPresent: present)
        try check(listed.map(\.id) == ["a", "c"], "a path that is not an installed bundle leaves the update out of the list; no path never does")
        try check(listed.allSatisfy { !$0.appMissing }, "nothing in the list is flagged")
        func item(_ token: String, _ path: String?) -> FfiCaskPreviewItem {
            FfiCaskPreviewItem(token: token, name: token.capitalized, fromVersion: "1.0", version: "2.0", downloadHost: nil, command: "brew upgrade --cask \(token)",
                               refusal: nil, appPath: path, runState: .notRunning)
        }
        let review = FfiCaskPreview(previewId: "m1", action: .update, items: [item("a", "/Applications/A.app"), item("b", "/Applications/B.app"), item("c", nil)],
                                    warnings: [], expiresInSeconds: 900, expiresAt: 1_900)
        let reviewed = try CaskMapping.updatePreview(review, appIsPresent: present)
        try check(reviewed.updates.map(\.appMissing) == [false, true, false], "the review flags the same apps")
        try check(CaskUpdate(id: "a", name: "A", from: "1", to: "2", isRunning: false).appMissing == false, "nothing is flagged by default")
    }

    private static func installPreviewKeepsTheCoresWords() throws {
        let app = CaskApp(id: "zed", name: "Zed", blurb: "Code editor", group: .recommended, availability: .available)
        func item(_ token: String = "zed", host: String? = "github.com", refusal: FfiCaskFailure? = nil) -> FfiCaskPreviewItem {
            FfiCaskPreviewItem(token: token, name: "Zed", fromVersion: nil, version: "0.151.0", downloadHost: host, command: "brew install --cask \(token)",
                               refusal: refusal, appPath: nil, runState: .notRunning)
        }
        func review(_ items: [FfiCaskPreviewItem], action: FfiCaskAction = .install) -> FfiCaskPreview {
            FfiCaskPreview(previewId: "k1", action: action, items: items, warnings: [], expiresInSeconds: 900, expiresAt: 1_900)
        }
        let plain = try CaskMapping.installPreview(review([item()]), app: app)
        try check(plain == CaskInstallPreview(previewId: "k1", app: app, version: "0.151.0", downloadHost: "github.com", command: "brew install --cask zed",
                                              needsAdministrator: false, lifetime: 900, refusal: nil),
                  "the preview wraps the app it was asked for, with the core's version, host, command and lifetime")
        let hostless = try CaskMapping.installPreview(review([item(host: nil)]), app: app)
        try check(hostless.downloadHost == CaskMapping.unknownHost, "a missing host never shows as empty")

        let admin = try CaskMapping.installPreview(review([item(refusal: failure(.needsAdministrator))]), app: app)
        try check(admin.needsAdministrator && admin.refusal == nil, "the password refusal is the flag alone; Swift's own words say what to run")
        let manual = try CaskMapping.installPreview(review([item(refusal: failure(.manualInstaller, "zed only comes with an installer.", "Run it in Terminal."))]), app: app)
        try check(!manual.needsAdministrator && manual.refusal == CaskRefusal(problem: "zed only comes with an installer.", recovery: "Run it in Terminal."),
                  "a manual installer travels with the core's problem and recovery")

        try check(throwsBridge { _ = try CaskMapping.installPreview(review([item("ghostty")]), app: app) }, "a preview for another cask is refused")
        try check(throwsBridge { _ = try CaskMapping.installPreview(review([item(), item()]), app: app) }, "an install has exactly one item")
        try check(throwsBridge { _ = try CaskMapping.installPreview(review([item()], action: .update), app: app) }, "an update preview is not an install")
    }

    private static func updatePreviewMapsEveryItem() throws {
        func item(_ token: String, from: String? = "1.0", state: FfiAppRunState = .notRunning, refusal: FfiCaskFailure? = nil,
                  appPath: String? = nil) -> FfiCaskPreviewItem {
            FfiCaskPreviewItem(token: token, name: token.capitalized, fromVersion: from, version: "2.0", downloadHost: nil, command: "brew upgrade --cask \(token)",
                               refusal: refusal, appPath: appPath, runState: state)
        }
        func review(_ items: [FfiCaskPreviewItem], action: FfiCaskAction = .update) -> FfiCaskPreview {
            FfiCaskPreview(previewId: "k2", action: action, items: items, warnings: [], expiresInSeconds: 600, expiresAt: 1_600)
        }
        let mapped = try CaskMapping.updatePreview(review([item("a"), item("b", state: .running), item("c", state: .unknown(detail: "x")),
                                                           item("d", refusal: failure(.manualInstaller, "Manual.", "Terminal."))]))
        try check(mapped.previewId == "k2" && mapped.lifetime == 600 && mapped.updates.map(\.id) == ["a", "b", "c", "d"], "the preview keeps its id, lifetime and order")
        try check(mapped.updates.map(\.isRunning) == [false, true, true, false] && mapped.updates[3].refusal == CaskRefusal(problem: "Manual.", recovery: "Terminal."),
                  "running, unknown and refused items are told apart")
        try check(mapped.updates[0] == CaskUpdate(id: "a", name: "A", from: "1.0", to: "2.0", isRunning: false), "from and to carry over")
        let located = try CaskMapping.updatePreview(review([item("a", appPath: "/Applications/A.app"), item("b")]))
        try check(located.updates.map(\.appPath) == ["/Applications/A.app", nil], "the review keeps the core's app path, and a cask without one stays without")
        try check(throwsBridge { _ = try CaskMapping.updatePreview(review([item("a", from: nil)])) }, "an update without an installed version is malformed")
        try check(throwsBridge { _ = try CaskMapping.updatePreview(review([item("a")], action: .install)) }, "an install preview is not an update")
    }

    /// The user's `brew.env` overrides travel with the review, for both actions, as plain file and variable.
    private static func previewsCarryBrewEnvWarnings() throws {
        let app = CaskApp(id: "zed", name: "Zed", blurb: "Code editor", group: .recommended, availability: .available)
        let warnings = [FfiBrewEnvWarning(file: "/Users/me/.homebrew/brew.env", variable: "HOMEBREW_NO_SUDO"),
                        FfiBrewEnvWarning(file: "/opt/homebrew/etc/homebrew/brew.env", variable: "HOMEBREW_UPGRADE_GREEDY")]
        let expected = [CaskEnvWarning(file: "/Users/me/.homebrew/brew.env", variable: "HOMEBREW_NO_SUDO"),
                        CaskEnvWarning(file: "/opt/homebrew/etc/homebrew/brew.env", variable: "HOMEBREW_UPGRADE_GREEDY")]
        func item(_ token: String, action: FfiCaskAction) -> FfiCaskPreviewItem {
            FfiCaskPreviewItem(token: token, name: token.capitalized, fromVersion: action == .update ? "1.0" : nil, version: "2.0", downloadHost: nil,
                               command: "brew x \(token)", refusal: nil, appPath: nil, runState: .notRunning)
        }
        func review(_ action: FfiCaskAction, warnings: [FfiBrewEnvWarning]) -> FfiCaskPreview {
            FfiCaskPreview(previewId: "w1", action: action, items: [item("zed", action: action)], warnings: warnings, expiresInSeconds: 900, expiresAt: 1_900)
        }
        let install = try CaskMapping.installPreview(review(.install, warnings: warnings), app: app)
        try check(install.warnings == expected, "an install review keeps each brew.env warning, in the core's order")
        let update = try CaskMapping.updatePreview(review(.update, warnings: warnings))
        try check(update.warnings == expected, "an update review keeps them too")
        let none = try CaskMapping.installPreview(review(.install, warnings: []), app: app)
        try check(none.warnings.isEmpty && CaskInstallPreview(previewId: "p", app: app, version: "1", downloadHost: "h", command: "c",
                                                              needsAdministrator: false, lifetime: 1).warnings.isEmpty,
                  "no warning is the default, and never invented")
    }

    private static func progressNamesTheCask() throws {
        let mapped = CaskMapping.progress(FfiCaskProgress(token: "cursor", stage: .installing, position: 1, total: 3))
        try check(mapped == CaskProgress(token: "cursor", stage: .installing, position: 1, total: 3), "the token, stage and place in the batch carry over")
        let stages = [FfiCaskStage.downloading, .installing, .working].map { CaskMapping.progress(FfiCaskProgress(token: "a", stage: $0, position: 0, total: 1)).stage }
        try check(stages == [.downloading, .installing, .working], "every stage maps to its own")
    }

    private static func reportKeepsDoneFailedAndSkippedApart() throws {
        func result(_ token: String, _ outcome: FfiCaskOutcome) -> FfiCaskItemResult {
            FfiCaskItemResult(token: token, name: token.capitalized, appPath: nil, outcome: outcome)
        }
        let download = failure(.network, "Homebrew could not download Zed.", "Check your connection, then update it again.")
        let update = CaskMapping.report(FfiCaskReport(action: .update, results: [result("ghostty", .done), result("zed", .failed(failure: download)),
                                                                                 result("cursor", .cancelled), result("obsidian", .notAttempted)],
                                                      doneCount: 1, failedCount: 1, cancelled: true))
        try check(update.done == ["ghostty"] && update.skipped == ["obsidian"], "done and never-reached casks are listed apart")
        try check(update.failed.count == 2 && update.failed[0] == CaskRunReport.Failure(token: "zed", problem: "Homebrew could not download Zed.", recovery: "Check your connection, then update it again."),
                  "a failure keeps the core's problem and recovery")
        try check(update.failed[1].token == "cursor" && update.failed[1].problem.contains("Stopped") && update.failed[1].recovery.contains("Check Updates"),
                  "the cask a stop interrupted is a failure that says how to find out, not a skip")
        let install = CaskMapping.report(FfiCaskReport(action: .install, results: [result("zed", .cancelled)], doneCount: 0, failedCount: 0, cancelled: true))
        try check(install.done.isEmpty && install.skipped.isEmpty && install.failed.first?.recovery.contains("Check Get apps") == true, "an interrupted install points at Get apps")
    }

    private static func errorsKeepTheirMeaning() async throws {
        try check(CaskMapping.error(.Busy) as? CaskEngineError == .busy, "busy stays busy")
        try check(CaskMapping.error(.PreviewInvalid(detail: "expired")) as? CaskEngineError == .previewInvalid, "an expired or spent preview asks for a new review")
        try check(CaskMapping.error(.Cancelled) is CancellationError, "a token cancelled before anything started is a stop, not an unknown outcome")
        let running = failure(.appRunning, "Zed is open.", "Quit Zed, then try again.")
        try check(CaskMapping.error(.Failed(failure: running)) as? CaskEngineError == .refused(problem: "Zed is open.", recovery: "Quit Zed, then try again."),
                  "a refusal keeps the core's problem and recovery")
        let invalid = CaskMapping.error(.InvalidInput(detail: "repeated token zed")) as? CaskEngineError
        guard case .refused(let problem, let recovery)? = invalid else { throw CheckFailure(message: "invalid input is a refusal") }
        try check(problem.contains("repeated token zed") && recovery.contains("Nothing was run"), "invalid input says nothing ran and keeps the diagnostic")
        let operation = CaskMapping.error(.Operation(detail: "the app list is unreadable"))
        try check(operation is CaskBridgeError && operation.localizedDescription == "the app list is unreadable" && !(operation is CaskEngineError),
                  "an unexpected failure reads as its detail and stays an unknown outcome")

        do {
            _ = try await CaskMapping.translated { () async throws -> Int in throw FfiCaskError.Busy }
            throw CheckFailure(message: "translated must throw")
        } catch let error as CaskEngineError {
            try check(error == .busy, "translated rethrows a cask error as the state's error")
        }
        do {
            _ = try await CaskMapping.translated { () async throws -> Int in throw NSError(domain: "bridge", code: 7) }
            throw CheckFailure(message: "translated must throw")
        } catch let error as NSError {
            try check(error.domain == "bridge" && error.code == 7, "an error that is not a cask error passes through untouched")
        }
    }

    /// A pre-cancelled task reaches the real session, which refuses at the token: no Homebrew lookup, no `brew`.
    private static func cancellingTheTaskStopsBeforeBrew() async throws {
        let engine = Engine()
        let run = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await engine.installExecute("k0", token: "zed", progress: { _ in })
        }
        run.cancel()
        do {
            _ = try await run.value
            throw CheckFailure(message: "a cancelled run must throw")
        } catch is CancellationError {
            // The task's cancellation reached the core's token and came back as the plain Swift stop.
        }
    }

    private static func failure(_ kind: FfiCaskFailureKind, _ problem: String = "Problem.", _ recovery: String = "Recovery.") -> FfiCaskFailure {
        FfiCaskFailure(kind: kind, problem: problem, recovery: recovery, subject: nil, detail: nil)
    }

    private static func throwsBridge(_ body: () throws -> Void) -> Bool {
        do {
            try body()
            return false
        } catch {
            return error is CaskBridgeError
        }
    }
}
