import Foundation

// Plain values the Get apps and Updates screens draw and the cask engine returns. The adapter over the core FFI maps into
// these (CaskMapping); views and state never see FFI records. Swift names IDs (cask tokens), never paths.

/// One app in the curated Get apps list.
struct CaskApp: Identifiable, Equatable, Sendable {
    enum Group: Equatable, Sendable { case recommended, more }
    enum Availability: Equatable, Sendable { case available, onThisMac }

    /// The Homebrew cask token, for example `ghostty`.
    let id: String
    let name: String
    let blurb: String
    let group: Group
    let availability: Availability
    /// Homebrew keeps a record of the cask, whether or not its app is still on the Mac. Set for an app that is installed too.
    var trackedByHomebrew: Bool = false
    /// The app's bundle identifier, from the core's catalogue (matched by identity, never by name). Empty when the source has none.
    var bundleId: String = ""

    /// Homebrew lists it but the app is gone (an app moved to the Trash outside Homebrew): an install is refused until the
    /// record is removed in Terminal.
    var hasStaleHomebrewRecord: Bool { availability == .available && trackedByHomebrew }
}

/// A setting in a `brew.env` file that Homebrew applies over the environment TinySift runs it with.
struct CaskEnvWarning: Equatable, Sendable {
    let file: String
    let variable: String
}

/// Why the core would refuse to run something, in its own words: what is wrong, and what to do about it.
struct CaskRefusal: Equatable, Sendable {
    let problem: String
    let recovery: String
}

/// What an install will do, shown in the review sheet before the forward button. Single use; it expires.
struct CaskInstallPreview: Equatable, Sendable {
    let previewId: String
    let app: CaskApp
    let version: String
    let downloadHost: String
    /// The exact command, shown verbatim, for example `brew install --cask ghostty`.
    let command: String
    /// Refused in this scope: a non-interactive `brew` would block on the password prompt.
    let needsAdministrator: Bool
    /// Seconds the preview stays valid.
    let lifetime: UInt64
    /// Any other refusal the core raised (a cask that only comes with an installer to open by hand), in its own words.
    /// The administrator case is `needsAdministrator`, never both.
    var refusal: CaskRefusal?
    /// The user's `brew.env` overrides something the core relies on. Shown beside the review; it never blocks it.
    var warnings: [CaskEnvWarning] = []
}

/// One app Homebrew can update.
struct CaskUpdate: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let from: String
    let to: String
    /// A running app is unticked by default and cannot be updated until the user quits it. Also true when the core could not
    /// tell whether it is open: its run would refuse, so "quit it first" is the safe thing to say.
    let isRunning: Bool
    /// The core would refuse to update it (it asks for an administrator password). Unticked by default, like a running app.
    var refusal: CaskRefusal?
    /// Where the cask's `app` artifact lands (the core's `appPath`): for the row's icon only, and only after `InstalledBundle`
    /// accepts it, because it is where Homebrew puts the app, not proof that the app is there.
    var appPath: String?
    /// The core named a path for the app and no installed bundle is there (the app was removed outside Homebrew, or its cask renamed
    /// the bundle). Updating would install it again, so it starts unticked like a running app, but it is never blocked. Only the
    /// review sets it: the list leaves such an app out (`CaskMapping.outdated`).
    var appMissing = false
}

struct CaskUpdatePreview: Equatable, Sendable {
    let previewId: String
    let updates: [CaskUpdate]
    let lifetime: UInt64
    var warnings: [CaskEnvWarning] = []
}

/// How a refresh of Homebrew's index (`brew update`) ended (UP2). None is a failure the
/// person sees: `deferred` is tried again on the next tick, `ended` leaves no mark.
enum IndexRefreshOutcome: Equatable, Sendable {
    /// `brew update` finished.
    case refreshed
    /// Something else held Homebrew or core's gate: nothing ran to an end, and the attempt does not count.
    case deferred
    /// No network: a Mac often wakes before its network is back, so this is not the day's attempt; the next tick tries again.
    case offline
    /// It ran and stopped: a timeout, or a failure of Homebrew's own. The attempt counts.
    case ended
}

/// Stage text only: `brew` reports no reliable percentage.
enum CaskStage: Equatable, Sendable { case downloading, installing, working }

/// One progress report from a run: the cask `brew` is on and what it is doing there. `position` counts from zero among `total`.
struct CaskProgress: Equatable, Sendable {
    let token: String
    let stage: CaskStage
    let position: Int
    let total: Int
}

enum HomebrewStatus: Equatable, Sendable { case present, missing }

/// The result of an install or update run, per cask token.
struct CaskRunReport: Equatable, Sendable {
    struct Failure: Equatable, Sendable {
        let token: String
        let problem: String
        let recovery: String
    }

    let done: [String]
    let failed: [Failure]
    /// Tokens left alone, for example a running app that was not quit.
    let skipped: [String]
}

/// Where one cask stands in an update run, as its row draws it. Progress carries no per-cask outcome, so a cask the run has moved
/// past is only `passed` until the report says whether it updated or failed.
enum CaskRowStatus: Equatable, Sendable {
    /// Not part of the run.
    case idle
    /// In the run, not reached yet.
    case waiting
    case working(CaskStage)
    case passed
    case updated
    case failed(CaskRunReport.Failure)
}

enum CaskRunRows {
    /// A cask's row while a run executes. `queue` is the run's tokens in the order the core runs them (one at a time) and `current`
    /// the token its last progress named. Before the first progress the run is on the first cask.
    static func status(of token: String, queue: [String], current: String?, stage: CaskStage) -> CaskRowStatus {
        guard let index = queue.firstIndex(of: token) else { return .idle }
        guard let reached = reached(in: queue, current: current) else { return .waiting }
        if index == reached { return .working(stage) }
        return index < reached ? .passed : .waiting
    }

    /// The place in `queue` the run is at, from zero; nil when `current` names a cask outside the run.
    static func reached(in queue: [String], current: String?) -> Int? {
        guard let current else { return queue.isEmpty ? nil : 0 }
        return queue.firstIndex(of: current)
    }

    /// A cask's row once the run has reported.
    static func status(of token: String, report: CaskRunReport) -> CaskRowStatus {
        if report.done.contains(token) { return .updated }
        if let failure = report.failed.first(where: { $0.token == token }) { return .failed(failure) }
        return .idle
    }
}

/// Whether a path names an app bundle this Mac really has. The icons and Open use only these: Launch Services also remembers
/// copies in the Trash, on a mounted disk image or in Homebrew's Caskroom, and the core's `appPath` says where a cask would
/// install, not that the app is there. A bundle counts only when it sits under `/Applications` or `~/Applications` (the roots the
/// core scans, subfolders included) and exists. The path is only tidied (`..` and `.` removed); symlinks are not followed, so an
/// app that is linked into `/Applications` still counts.
enum InstalledBundle {
    static func accepts(path: String, home: String = NSHomeDirectory(),
                        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let tidy = URL(fileURLWithPath: path).standardizedFileURL.path
        let roots = ["/Applications/", URL(fileURLWithPath: home).standardizedFileURL.path + "/Applications/"]
        guard tidy.hasSuffix(".app"), roots.contains(where: tidy.hasPrefix), exists(tidy) else { return false }
        return true
    }

    /// The first of `urls` that is an installed bundle: Launch Services lists every copy it knows, in no useful order.
    static func first(of urls: [URL], home: String = NSHomeDirectory(),
                      exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> URL? {
        urls.first { accepts(path: $0.path, home: home, exists: exists) }
    }
}
