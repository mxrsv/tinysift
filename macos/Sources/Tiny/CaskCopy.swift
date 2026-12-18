import Foundation

/// User-facing copy for Get apps, Updates, their review sheets and the no-Homebrew stage.
/// Core decides what runs; Swift explains it. Nothing here promises what `brew` cannot report: no percent, no sizes.
enum CaskCopy {
    // MARK: Tabs

    static func tabTitle(_ tab: AppsTab) -> String {
        switch tab {
        case .installed: "Installed"
        case .getApps: "Get apps"
        case .updates: "Updates"
        case .leftovers: "Leftovers"
        }
    }

    // MARK: Get apps list

    static let columnApp = "APP"
    static let columnVersion = "VERSION"
    static let install = "Install…"
    static let open = "Open"
    static let done = "Done"
    static let installed = "Installed"
    static let updated = "Updated"
    static let onThisMac = "On this Mac"

    /// The exact figure, for VoiceOver and the sheet; the row prints it compact.
    static func installsSpoken(_ count: Int) -> String { "\(count.formatted()) installs in 30 days" }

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

    /// VoiceOver only: the tile's figure already names the stage.
    static let homebrewWorking = "Homebrew is working"
    static let stop = "Stop"
    /// Why every other button dims while a run goes on (A5).
    static let actionsWait = "Other actions wait until this finishes."

    /// VoiceOver hears each change of stage, since the figure is only text.
    static func announce(_ stage: CaskStage, _ verb: Verb, name: String) -> String { "\(stageLine(stage, verb)) \(name)" }

    // MARK: Get apps tile

    static func installedSpoken(_ name: String) -> String { "\(name) installed" }
    static let installedUnit = "installed with Homebrew"

    static func installedNote(_ preview: CaskInstallPreview) -> String {
        "Cask \(preview.app.id). Uninstall moves it to the Trash, like any app."
    }

    static let installFailedUnit = "was not installed"

    // MARK: Updates tile

    static let homebrewPill = "Homebrew"
    static let updatesCaption = "Updates"
    static let updateAll = "Update All…"
    static let update = "Update…"
    /// Always true: the list is what Homebrew tracks, as of its last `brew update`, which TinySift never runs (spec: Decisions).
    static let updatesFootnote =
        "Lists apps Homebrew installed. Apps that update themselves may not be listed. Versions are as of your last Homebrew update."

    static let updatesAvailable = "available"
    static func updatesAvailableSpoken(_ count: Int) -> String { "\(count) \(count == 1 ? "update" : "updates") available" }

    /// "Cursor is running. Quit it before updating it." The running apps among the updates, named once; Homebrew cannot replace
    /// an app that is open, and TinySift does not quit it for this.
    static func runningNote(_ names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        let list = names.formatted(.list(type: .and))
        return names.count == 1 ? "\(list) is running. Quit it before updating it." : "\(list) are running. Quit them before updating them."
    }

    /// "Updates · 1 of 2": where the batch is. Position counts from one here, as a person counts.
    static func updatesProgress(position: Int, of total: Int) -> String {
        total > 1 ? "\(updatesCaption) · \(position) of \(total)" : updatesCaption
    }
    static let appsUpdated = "updated"
    /// Look v2's finished tile: the number, then what it counts (`1 app updated`, `2 apps updated`).
    static func appsUpdatedUnit(_ count: Int) -> String { count == 1 ? "app updated" : "apps updated" }
    static func updatedSpoken(_ count: Int) -> String { "\(count == 1 ? "1 app" : "\(count) apps") updated" }

    /// What a run left on its old version: "Cursor is still on 0.41.3. Quit it, then update." Only a running app that was not
    /// quit (`skipped`) is told to quit; one the person unticked just says where it is.
    static func stillOld(_ left: [CaskUpdate], skipped: Set<String>) -> String? {
        guard !left.isEmpty else { return nil }
        let still = left.map { "\($0.name) is still on \($0.from)." }.joined(separator: " ")
        let quit = left.filter { skipped.contains($0.id) }
        guard !quit.isEmpty else { return still }
        let who = quit.count == left.count ? (quit.count == 1 ? "it" : "them") : quit.map(\.name).formatted(.list(type: .and))
        return "\(still) Quit \(who), then update."
    }

    // MARK: Update rows

    /// A queued row, and one Homebrew has moved past: whether it updated is only known when the run reports.
    static let waiting = "Waiting"
    static let finished = "Finished"

    static func versions(_ update: CaskUpdate) -> String { "\(update.from) → \(update.to)" }
    static func versionsSpoken(_ update: CaskUpdate) -> String { "from \(update.from) to \(update.to)" }
    static let running = "running"

    /// An update whose app bundle TinySift could not find (the core's path is not an installed app): updating would install it again.
    static let appMissingNote = "TinySift could not find this app. Updating would install it again."

    static func updateHelp(_ update: CaskUpdate) -> String {
        update.isRunning ? "Review the \(update.name) update. \(quitFirst)" : "Review the \(update.name) update"
    }

    // MARK: Failures

    static let failedPill = "Failed"
    static func failureCount(_ count: Int) -> String { count == 1 ? "1 failed" : "\(count) failed" }

    // MARK: Install sheet

    static func installTitle(_ name: String) -> String { "Install \(name)" }
    /// Only what is always true: a cask can skip its checksum and Homebrew's app folder can be changed, so no path or promise.
    static let installLine = "Homebrew downloads it and installs it."
    static let factApp = "App"
    static let factCask = "Homebrew cask"
    static let factVersion = "Version"
    static let factInstalls = "Installs"
    static let factHost = "Downloads from"
    static let factRuns = "Runs"
    static let analyticsSource = " · Homebrew analytics"

    static func installsFact(_ count: Int) -> String { "\(count.formatted()) in 30 days" }

    static let needsNetwork = "Needs the network"
    static func checking(_ name: String) -> String { "Checking \(name) with Homebrew…" }
    static func installForward(_ name: String) -> String { "Install \(name)" }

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

    static func staleCommand(_ token: String) -> String { "brew uninstall --cask \(token)" }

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

    /// What a list is doing while it loads: the title says it, so nothing beside the spinner repeats it.
    static func listLoadingTitle(_ tab: AppsTab) -> String {
        switch tab {
        case .installed: "Reading installed apps"
        case .getApps: "Reading the app list"
        case .updates: "Scanning for updates…"
        case .leftovers: LeftoversCopy.scanningTitle
        }
    }

    static func listFailedTitle(_ tab: AppsTab) -> String {
        switch tab {
        case .installed: "The installed apps couldn’t finish loading"
        case .getApps: "The app list couldn’t finish loading"
        case .updates: "The updates couldn’t finish loading"
        case .leftovers: LeftoversCopy.failedTitle
        }
    }

    /// Reading a list asks Homebrew and the Mac and changes neither.
    static let listLoadingCaption = "Nothing is changed."
    static let tryAgain = "Try Again"

    // MARK: No Homebrew

    static let missingTitle = "Homebrew isn’t on this Mac"
    static let missingText = "TinySift installs and updates apps with Homebrew. It never installs Homebrew itself."
    static let checkAgain = "Check Again"
    static let openBrewSite = "Open brew.sh"
    static let missingCaption = "Uninstall and Quit work without it."
}
