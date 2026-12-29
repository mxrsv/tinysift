import Foundation
import Observation
import TinyEngine

// The newer versions the Applications sheet offers besides Homebrew's (D322): one check a person's visit starts, one review, one run that
// replaces apps one after the other. Nothing is checked in the background and nothing runs before the review's button.

/// How replacing one app ended.
enum AppReplaceOutcome: Equatable, Sendable {
    case replaced
    /// The app is open, so nothing was replaced.
    case open
    /// Stop ended it before anything was replaced.
    case stopped
    case failed(String)
}

@MainActor @Observable
final class AppReleasesState {
    /// What a finished run did, until Done.
    struct Report: Equatable {
        struct Failure: Equatable { let name: String, problem: String }
        var updated: [AppRelease] = []
        var failed: [Failure] = []
    }

    /// The outside world; checks answer from memory.
    struct Services {
        var fetcher: any ReleaseFetching
        var facts: @Sendable (_ path: String, _ name: String) -> AppBundleFacts?
        var isOpen: @MainActor (_ path: String) -> Bool
        var replace: @MainActor (_ release: AppRelease, _ onStage: @escaping @MainActor (CaskStage) -> Void) async -> AppReplaceOutcome
        var country = Locale.current.region?.identifier ?? "US"
        var system = AppVersion.system
        /// TinySift itself, which has its own updater (`AppUpdater`).
        var own = Bundle.main.bundleIdentifier ?? ""
    }

    /// A check this fresh is not repeated when the sheet opens again; Check for Updates always checks.
    static let fresh: TimeInterval = 6 * 60 * 60
    /// When a source did not answer. A Mac that reached nobody asks again at the next visit.
    static let retry: TimeInterval = 10 * 60

    private(set) var releases: [AppRelease] = []
    private(set) var checking = false
    private(set) var checkedAt: Date?
    /// The last check left a source out that may answer soon.
    private(set) var incomplete = false
    /// The last check reached nobody.
    private(set) var offline = false
    /// The bundle paths under review; nil with no review open.
    private(set) var reviewing: Set<String>?
    /// The ticks of the review: paths of `.here` releases.
    private(set) var selection: Set<String> = []
    /// Agreed to in the review, and waiting for Homebrew's part of the same run.
    private(set) var waiting: [AppRelease] = []
    private(set) var queue: [AppRelease] = []
    private(set) var current: AppRelease?
    private(set) var stage = CaskStage.working
    private(set) var stopping = false
    /// Apps Homebrew's part of the same run took first, so the line counts on.
    private(set) var before = 0
    private(set) var report: Report?

    @ObservationIgnored private let services: Services
    @ObservationIgnored private let actions: ActionState
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var run: Task<Void, Never>?
    /// Told when a run replaced an app, so the list is read again.
    @ObservationIgnored var onUpdated: @MainActor () -> Void = {}

    init(services: Services, actions: ActionState, now: @escaping () -> Date = Date.init) {
        self.services = services
        self.actions = actions
        self.now = now
    }

    var isRunning: Bool { current != nil || !waiting.isEmpty }
    /// A review or a run holds the sheet's other writes.
    var holds: Bool { reviewing != nil || isRunning }

    // MARK: Check

    /// Apps Homebrew manages stay with it; an app that comes with macOS updates with macOS.
    static func looksAfter(_ app: FfiInstalledApp) -> Bool { app.homebrew == nil && LookAppSource.engine(app.blockedReason) == nil }

    /// The sheet opened on its list: checks unless a recent check still stands. An app updated or removed since leaves the list either way.
    @discardableResult
    func checkIfNeeded(_ apps: [FfiInstalledApp]) -> Task<Void, Never>? {
        if let checkedAt, !offline, now().timeIntervalSince(checkedAt) < (incomplete ? Self.retry : Self.fresh) {
            if !holds { prune(apps) }
            return nil
        }
        return check(apps)
    }

    @discardableResult
    func check(_ apps: [FfiInstalledApp]) -> Task<Void, Never>? {
        guard !checking, !holds else { return nil }
        checking = true
        let services = services
        let asked = apps.filter(Self.looksAfter).map { ($0.path, $0.name) }
        return Task {
            let answer = await Task.detached {
                let facts = asked.compactMap { path, name in services.facts(path, name) }.filter { $0.identifier != services.own }
                return await AppReleaseCheck.run(facts, with: services.fetcher, country: services.country, system: services.system)
            }.value
            checking = false
            offline = answer.offline
            incomplete = answer.incomplete
            // What a source said before still stands while it does not answer.
            let kept = releases.filter { answer.unanswered.contains($0.path) }
            releases = (answer.releases + kept).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            // An app may have been updated while the answers came in.
            prune(apps)
            checkedAt = now()
        }
    }

    /// Leaves out apps that are gone, that Homebrew took over, or whose bundle changed since they were read.
    private func prune(_ apps: [FfiInstalledApp]) {
        releases = offered(in: apps).filter { release in services.facts(release.path, release.name).map(release.isInstalledOver) ?? false }
    }

    /// The newer versions of these listed apps: what the sheet and the board both count. An app Homebrew has an update for goes through
    /// Homebrew alone: core cannot tell every cask from its name, so `looksAfter` may miss one.
    func offered(in apps: [FfiInstalledApp], besides casks: [CaskUpdate] = []) -> [AppRelease] {
        guard !releases.isEmpty else { return [] }
        let listed = Set(apps.filter(Self.looksAfter).map(\.path)).subtracting(casks.compactMap(\.appPath))
        return releases.filter { listed.contains($0.path) }
    }

    /// How many the last check found, for the board; nil before the first check. With no rows (the list is being read again, or its read
    /// failed) what the check found stands.
    func found(in apps: [FfiInstalledApp], besides casks: [CaskUpdate]) -> Int? {
        guard checkedAt != nil else { return nil }
        guard apps.isEmpty else { return offered(in: apps, besides: casks).count }
        let brewed = Set(casks.compactMap(\.appPath))
        return releases.filter { !brewed.contains($0.path) }.count
    }

    // MARK: Review

    func open(_ paths: [String]) {
        let offered = releases.filter { paths.contains($0.path) }
        guard !holds, !offered.isEmpty else { return }
        reviewing = Set(offered.map(\.path))
        selection = Set(offered.filter { $0.way == .here && !services.isOpen($0.path) }.map(\.path))
    }

    func close() {
        reviewing = nil
        selection = []
    }

    var reviewed: [AppRelease] { releases.filter { reviewing?.contains($0.path) == true } }

    /// The ticked apps that are closed now, in the list's order.
    func chosen(running: Set<String>) -> [AppRelease] {
        reviewed.filter { $0.way == .here && selection.contains($0.path) && !running.contains($0.path) }
    }

    func toggle(_ path: String) {
        guard reviewed.contains(where: { $0.path == path && $0.way == .here }) else { return }
        if selection.remove(path) == nil { selection.insert(path) }
    }

    // MARK: Run

    /// Replaces the apps agreed to, once Homebrew's part of the run (`first`) has ended. Stop during that part starts none of these; a
    /// part Homebrew refused before anything ran (`went` false) puts the review back.
    @discardableResult
    func update(_ chosen: [AppRelease], after first: Task<Void, Never>? = nil, before: Int = 0,
                went: @escaping @MainActor () -> Bool = { true }) -> Task<Void, Never>? {
        guard !chosen.isEmpty, !isRunning, let reviewed = reviewing else { return nil }
        let ticks = selection
        close()
        report = nil
        stopping = false
        waiting = chosen
        self.before = before
        let task = Task {
            await first?.value
            waiting = []
            if stopping, went() {
                // Homebrew may have finished its part well: these did not run, and the result says so.
                report = Report(failed: chosen.map { .init(name: $0.name, problem: AppReleasesCopy.stopped) })
                stopping = false
                return
            }
            guard went(), await replaceAll(chosen) else {
                stopping = false
                reviewing = reviewed
                selection = ticks
                return
            }
        }
        run = task
        return task
    }

    /// False when it could not start: other work took its place.
    private func replaceAll(_ apps: [AppRelease]) async -> Bool {
        let marker = UUID()
        guard actions.beginTracked(marker, summary: AppReleasesCopy.summary(apps.map(\.name))) else { return false }
        queue = apps
        var done = Report()
        for app in apps {
            if stopping { done.failed.append(.init(name: app.name, problem: AppReleasesCopy.stopped)); continue }
            current = app
            stage = .working
            let outcome = await services.replace(app) { [weak self] in self?.stage = $0 }
            // The version in the bundle decides, not what the updater said.
            if let now = services.facts(app.path, app.name), !app.isInstalledOver(now) {
                done.updated.append(app)
                continue
            }
            switch outcome {
            case .replaced: done.failed.append(.init(name: app.name, problem: AppReleasesCopy.unconfirmed(app)))
            case .open: done.failed.append(.init(name: app.name, problem: AppReleasesCopy.quitFirst(app.name)))
            case .stopped: done.failed.append(.init(name: app.name, problem: AppReleasesCopy.stopped))
            case .failed(let why): done.failed.append(.init(name: app.name, problem: why))
            }
        }
        actions.endTracked(marker)
        current = nil
        queue = []
        run = nil
        stopping = false
        let updated = Set(done.updated.map(\.path))
        releases.removeAll { updated.contains($0.path) }
        report = done
        if !updated.isEmpty { onUpdated() }
        return true
    }

    /// Ends a download; an app being replaced finishes, and the ones after it are not started.
    func stop() {
        guard isRunning, !stopping else { return }
        stopping = true
        if current != nil { run?.cancel() }
    }

    func dismissReport() { report = nil }
}

/// The words for updates from any source.
enum AppReleasesCopy {
    static func headline(_ count: Int) -> String { count == 1 ? "1 app has a newer version." : "\(count) apps have a newer version." }
    static let here = "Updated here"
    static let hereText = "TinySift downloads each one from its developer, checks its signature and replaces the app."
    static let hereWithHomebrew = "Homebrew updates its own apps. TinySift downloads the others from their developers, checks their signatures and replaces them."
    static let onlyHomebrew = "Homebrew replaces each app with its new version."
    static let store = "In the App Store"
    static let storeText = "Only the App Store can update these."
    static let openStore = "Open App Store"
    static let itself = "Updates itself"
    static let itselfText = "Open the app and it installs its own update."
    static func open(_ name: String) -> String { "Open \(name)" }
    static let withHomebrew = "with Homebrew"
    static let offline = "TinySift couldn’t check for new versions. Check your internet connection."

    static func versions(_ release: AppRelease) -> String { "\(release.from) → \(release.to)" }
    static func spoken(_ release: AppRelease) -> String { "Update \(release.name), from \(release.from) to \(release.to)" }
    static func quitFirst(_ name: String) -> String { "\(name) is open. Quit it, then update it." }
    static let anotherVersion = "Its developer offers another version now. Check for updates again."
    static let changed = "The app changed since the check. Check for updates again."
    static let notTheFile = "The download is not the file its developer listed. Check for updates again."
    static let notTheApp = "The download is not this app’s new version."
    static let noRoom = "There is not enough free space for the download."
    static let notUnpacked = "The download could not be unpacked. Check that the disk has free space."
    static let unsigned = "It has no Developer ID signature to hold a new version to. Open the app to update it."
    static let unverified = "The new version’s signature could not be verified."
    static func leftIn(_ path: String) -> String { "The new version could not be put in place, nor the old one put back. Move the old one out of its temporary folder now, before macOS empties it. It is at \(path)" }
    static let otherSigner = "The new version is not signed by this app’s developer."
    static let notNotarized = "macOS does not accept the new version: Apple has not checked it."
    static let otherMac = "The new version does not run on this Mac."
    static func notAllowed(_ name: String) -> String {
        "macOS did not let TinySift change \(name). Allow TinySift under App Management in System Settings, Privacy & Security, then update again."
    }
    static let stopped = "Stopped. This version was not installed."
    static func unconfirmed(_ release: AppRelease) -> String { "It is still on \(release.from)." }

    static func summary(_ names: [String]) -> String {
        "Update \(names.count) \(names.count == 1 ? "app" : "apps") (\(names.joined(separator: ", ")))"
    }
}
