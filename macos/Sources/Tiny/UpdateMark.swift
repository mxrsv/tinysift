import Foundation

/// What the box at the end of the sidebar's rail shows (UF1 to UF4).
enum UpdateMark: Equatable, Sendable {
    /// No check has answered yet, the found version was skipped, or the build has no feed: the rail draws no box.
    case none
    /// An update was found and is not installed yet; the version as Sparkle displays it.
    case available(String)
    /// The latest check found nothing newer than this running version.
    case upToDate(String)
    /// A check the rail started is running.
    case checking
    /// A check the rail started failed.
    case failed
}

/// What survives a relaunch: the update found and not installed yet, and the build a check last found current.
struct UpdateRecord: Codable, Equatable, Sendable {
    struct Pending: Codable, Equatable, Sendable {
        /// Sparkle's comparable version (`CFBundleVersion` of the update).
        let build: String
        let display: String
    }

    var pending: Pending?
    var confirmedBuild: String?
}

/// Turns Sparkle's answers into the rail's mark. Logic only, so the native checks drive it without Sparkle; `AppUpdater`
/// feeds it from Sparkle's delegates and saves `record`.
struct UpdateTracker: Equatable {
    private(set) var record: UpdateRecord
    private(set) var mark: UpdateMark
    let build: String
    let display: String

    /// `isNewer(candidate, running)` compares builds the way Sparkle does. A pending update the running build has reached was
    /// installed, so it is dropped; running exactly that build counts as up to date, since the check that found it found
    /// nothing newer. A build a check found current stays up to date until the build changes.
    init(record: UpdateRecord, build: String, display: String, isNewer: (String, String) -> Bool) {
        var record = record
        if let pending = record.pending, !isNewer(pending.build, build) {
            record.pending = nil
            if pending.build == build { record.confirmedBuild = build }
        }
        if record.confirmedBuild != build { record.confirmedBuild = nil }
        self.record = record
        self.build = build
        self.display = display
        mark = .none
        mark = settled
    }

    /// The mark the record alone gives, with no check running.
    private var settled: UpdateMark {
        if let pending = record.pending { return .available(pending.display) }
        return record.confirmedBuild == nil ? .none : .upToDate(display)
    }

    /// The rail's own check began.
    mutating func checkStarted() { mark = .checking }

    mutating func found(build: String, display: String) {
        record = UpdateRecord(pending: .init(build: build, display: display), confirmedBuild: nil)
        mark = settled
    }

    mutating func notFound() {
        record = UpdateRecord(pending: nil, confirmedBuild: build)
        mark = settled
    }

    /// The user chose Skip This Version: nothing to install, and nothing confirmed current either.
    mutating func skipped() {
        record = UpdateRecord()
        mark = settled
    }

    /// A check ended. Only the rail's own check shows a failure; a scheduled check that fails leaves the mark as it was.
    mutating func cycleFinished(failed: Bool) {
        guard mark == .checking else { return }
        mark = failed ? .failed : settled
    }
}
