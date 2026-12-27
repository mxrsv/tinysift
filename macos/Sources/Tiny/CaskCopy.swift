import Foundation

/// User-facing copy for Get apps, Updates, their review sheets and the no-Homebrew stage.
/// Core decides what runs; Swift explains it. Nothing here promises what `brew` cannot report: no percent, no sizes.
enum CaskCopy {
    // MARK: Tabs

    // MARK: Get apps list

    static let install = "Install…"
    static let open = "Open"
    static let done = "Done"
    static let installed = "Installed"
    static let updated = "Updated"
    static let onThisMac = "On this Mac"

    // MARK: Progress

    enum Verb { case install, update }

    /// What Homebrew is doing, as one word. Stage text only: `brew` reports no reliable percentage.
    static func stageWord(_ stage: CaskStage, _ verb: Verb) -> String {
        switch stage {
        case .downloading: "Downloading"
        case .installing: "Installing"
        case .working: verb == .install ? "Working" : "Updating"
        }
    }

    static func stageLine(_ stage: CaskStage, _ verb: Verb) -> String { stageWord(stage, verb) + "…" }

    static let stop = "Stop"

    /// VoiceOver hears each change of stage, since the figure is only text.
    static func announce(_ stage: CaskStage, _ verb: Verb, name: String) -> String { "\(stageLine(stage, verb)) \(name)" }

    // MARK: Get apps tile

    // MARK: Updates tile

    static func updatedSpoken(_ count: Int) -> String { "\(count == 1 ? "1 app" : "\(count) apps") updated" }
    static let updateAll = "Update All…"
    static let update = "Update…"

    // MARK: Update rows

    /// A queued row, and one Homebrew has moved past: whether it updated is only known when the run reports.
    static let waiting = "Waiting"
    static let finished = "Finished"

    static func versions(_ update: CaskUpdate) -> String { "\(update.from) → \(update.to)" }
    static func versionsSpoken(_ update: CaskUpdate) -> String { "from \(update.from) to \(update.to)" }
    static let running = "running"

    /// An update whose app bundle TinySift could not find (the core's path is not an installed app): updating would install it again.
    static let appMissingNote = "TinySift could not find this app. Updating would install it again."

    // MARK: Failures

    // MARK: Install sheet

    static func installTitle(_ name: String) -> String { "Install \(name)" }

    static let needsNetwork = "Needs the network"
    static func checking(_ name: String) -> String { "Checking \(name) with Homebrew…" }

    // MARK: Update sheet

    static func updateSheetTitle(_ count: Int?) -> String { count == 1 ? "Review update" : "Review updates" }
    static let updateLine = "Homebrew replaces each app with its new version."
    /// Homebrew cannot replace an app that is open, and TinySift quits nothing for this: the person does.
    static let quitFirst = "Quit it before updating it."
    /// The recovery buttons of a notice that stopped a review; the sentence itself comes from the state.
    static let reviewAgain = "Review Again"
    static let closeAndRefresh = "Close and Refresh"
    static let checkingUpdates = "Checking the updates with Homebrew…"

    static func selected(_ chosen: Int, of total: Int) -> String { "\(chosen) of \(total) apps selected" }

    static func updateForward(_ chosen: Int) -> String {
        chosen == 0 ? "Update" : "Update \(chosen) \(chosen == 1 ? "app" : "apps")"
    }

    static func updateRowSpoken(_ update: CaskUpdate) -> String {
        "Update \(update.name), \(versionsSpoken(update))\(update.isRunning ? ", running. \(quitFirst)" : "")"
            + (update.appMissing ? ". \(appMissingNote)" : "")
    }

    // MARK: Homebrew record without an app

    // MARK: brew.env

    /// One warning in plain words. The core matches the variable by name only and never reads its value, so each sentence says
    /// what the setting can do, never what it does.
    static func envWarning(_ warning: CaskEnvWarning) -> String {
        let file = (warning.file as NSString).abbreviatingWithTildeInPath
        let sets = "\(file) sets \(warning.variable)."
        switch warning.variable {
        case "HOMEBREW_NO_SUDO":
            return "\(sets) If that lets Homebrew use sudo, a run can wait for an administrator password TinySift cannot give."
        case "HOMEBREW_NO_AUTO_UPDATE":
            return "\(sets) If that turns auto-update on, Homebrew can update itself first and the run takes longer."
        case let name where name.hasPrefix("HOMEBREW_UPGRADE_GREEDY"):
            return "\(sets) If that turns on greedy upgrades, Homebrew can list apps that update themselves and replace them."
        default:
            return "\(sets) Homebrew applies it over TinySift’s settings."
        }
    }

    // MARK: Reading and failing to read a list

    static let tryAgain = "Try Again"

    // MARK: No Homebrew

    static let checkAgain = "Check Again"
    static let openBrewSite = "Open brew.sh"
}
