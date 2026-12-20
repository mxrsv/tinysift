import Foundation

/// The sentences `CaskState` raises itself: busy, expired, refused, stopped and unknown. Each says what happened to the Mac
/// and what to do next. Labels, tab text and the review sheet's own lines belong to the views.
enum CaskStateCopy {
    /// After Stop: the app Homebrew is on still finishes (status-display SR5).
    /// Core stops a cask still downloading at once; one `brew` is installing finishes first (core `cask.rs`, Cancel).
    static func stopping(_ name: String, stage: CaskStage) -> String {
        stage == .downloading || name.isEmpty ? "Stopping…" : "Stopping after \(name)…"
    }

    static let busy = "Another operation is running, so nothing was started. Try again when it finishes."
    /// A review waits for the background `brew update` (UP2).
    static let refreshing = "Homebrew is refreshing its list of updates. Try again when it finishes."
    static let nothingTicked = "Select at least one app to update."

    static func expired(after seconds: UInt64?) -> String {
        "This review expired\(ActionCopy.lifetime(seconds)). Nothing was run; review again."
    }

    /// Why a list could not be read. It never names the list: the failed stage's title already says which, and repeating it
    /// would only restate the title.
    static func listError(_ error: any Error) -> String {
        switch error as? CaskEngineError {
        case .busy?: "Another operation is running. Try again when it finishes."
        case .refused(let problem, let recovery)?: "\(problem) \(recovery)"
        default: "Nothing was changed. \(error.localizedDescription)"
        }
    }

    static func previewError(_ error: any Error) -> (text: String, listAgain: Bool) {
        switch error as? CaskEngineError {
        case .busy?: ("Another operation is running, so this was not reviewed. Check again when it finishes.", false)
        case .previewInvalid?: ("The list is out of date. Nothing was changed; refresh it.", true)
        case .refused(let problem, let recovery)?: ("\(problem) \(recovery)", false)
        default: ("TinySift could not review this. Nothing was changed. \(error.localizedDescription)", false)
        }
    }

    /// A refusal before `brew` ran anything.
    static func executeError(_ error: CaskEngineError) -> String {
        switch error {
        case .busy: busy
        case .previewInvalid: "This review is no longer valid. Nothing was run; review again."
        case .refused(let problem, let recovery): "\(problem) \(recovery)"
        }
    }

    /// A refusal in the core's own words; `name` leads it when the sheet lists several apps and the words do not say which.
    static func refusal(_ refusal: CaskRefusal, named name: String? = nil) -> String {
        (name.map { "\($0): " } ?? "") + "\(refusal.problem) \(refusal.recovery)"
    }

    static func needsAdministrator(_ name: String, command: String) -> String {
        "“\(name)” needs your administrator password, which Homebrew cannot ask for here. Nothing was installed. Run `\(command)` in Terminal instead."
    }

    /// `Update…` or `Try Again` pressed after a run, and the list read again no longer holds the app.
    static func noUpdateNow(_ name: String) -> String { "“\(name)” has no update to review now. The list was read again." }

    static func quitFirst(_ names: [String]) -> String {
        "Quit \(names.joined(separator: ", ")) first, then review again. Nothing was updated."
    }

    static func installSummary(_ name: String) -> String { "Install “\(name)” with Homebrew" }

    static func updateSummary(_ tokens: [String]) -> String {
        "Update \(tokens.count) \(tokens.count == 1 ? "app" : "apps") with Homebrew (\(tokens.joined(separator: ", ")))"
    }

    static func unknownOutcome(_ summary: String) -> ActionNotice {
        ActionNotice(tone: .unknown, text: "TinySift could not confirm the result of: \(summary). Check the lists again before trying again; nothing is repeated automatically.")
    }

    /// A run that was stopped or could not be confirmed leaves every cask in an unknown state, so each is reported as a failure
    /// with the way to find out.
    static let stoppedProblem = "Stopped before it finished."

    static func stopped(_ tokens: [String], installing: Bool) -> [CaskRunReport.Failure] {
        tokens.map {
            CaskRunReport.Failure(token: $0, problem: stoppedProblem,
                                  recovery: installing ? "Check Get apps to see whether it installed, and install it again if not."
                                                       : "Check Updates to see whether it updated, and update it again if not.")
        }
    }

    static func unconfirmed(_ tokens: [String], installing: Bool) -> [CaskRunReport.Failure] {
        tokens.map {
            CaskRunReport.Failure(token: $0, problem: "TinySift could not confirm the result.",
                                  recovery: installing ? "Check Get apps before installing it again; nothing is repeated automatically."
                                                       : "Check Updates before updating it again; nothing is repeated automatically.")
        }
    }
}
