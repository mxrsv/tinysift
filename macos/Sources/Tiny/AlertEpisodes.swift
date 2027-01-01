import Foundation

/// One notification per episode (AL3): an alert fires when its reading reaches the level
/// (CPU after 5 minutes at or above it, or `tuning`'s) and not again until the reading has been back under the level for 10 minutes (or
/// `tuning`'s). Pure: the caller
/// hands it the readings and the time, and posts what it returns. In memory only, so a relaunch starts every alert afresh, except a
/// fired run-out episode, which the caller keeps through `runOutsFired` and `restore(_:at:)` (AC-A3), and, with the toasts on, every
/// fired episode, kept through `fired` and `restore(fired:at:)` (menubar-toasts T6).
///
/// An episode that steps up to critical (a hot Mac from Serious to Critical, a low limit to 0%) returns one more notice, marked
/// `stepUp`, the first time it does (menubar-toasts T13).
struct AlertEpisodes: Sendable {
    /// What the person chose in Settings › Alerts; the two constants below are its defaults.
    var tuning = AlertTuning.standard {
        didSet { if tuning.memoryAtWarning != oldValue.memoryAtWarning { memoryLevelChanged() } }
    }
    /// AL3: CPU has to stay at or above its level this long.
    static let cpuHold: TimeInterval = 5 * 60
    /// AL3: this long under the level ends an episode.
    static let normalFor: TimeInterval = 10 * 60
    /// The record reads every 10 s; a longer silence (sleep, a stalled read) restarts the 5-minute and the 10-minute clocks, so neither
    /// ever covers time nobody measured. An episode that fired stays fired across it.
    static let gap: TimeInterval = 3 * MachineRecord.sampleInterval

    private struct Subject: Sendable {
        var atLevelSince: Date?
        var normalSince: Date?
        var fired = false
        /// The episode has told its step up to critical, or started at it (T13).
        var criticalFired = false
        var lastSeen: Date
        /// Brought back from before a relaunch and not read since: kept until its first reading, for up to `normalFor`, so the first ticks
        /// before the limits are read do not forget it (T6).
        var restoredAt: Date?
    }

    /// What `observe` says of one reading.
    private enum Fire { case none, start, stepUp }

    /// By subject: an alert's name, or for a limit the alert, the tool and the window.
    private var subjects: [String: Subject] = [:]
    /// The run-out alert's windows by subject, with the reset of the period their episode belongs to (UG-A3: once per window per
    /// episode). A reading of the next period starts the subject over.
    private var runOutWindows: [String: RunOutEpisode] = [:]

    /// The run-out episodes that have fired and not ended (UG-A3, FU71), by tool and then window.
    var runOutsFired: [RunOutEpisode] {
        runOutWindows.filter { subjects[$0.key]?.fired == true }.values
            .sorted { ($0.tool.rawValue, $0.minutes) < ($1.tool.rawValue, $1.minutes) }
    }

    /// CA2/AL1: the scan alert's episode. A scheduled scan is a reading taken a day or more after the last, far over the 10 minutes of
    /// normal that end an episode (AL3), so one scan under the level ends it and the next scan at the level notifies again.
    private(set) var scanFired = false

    /// A scheduled scan found `bytes` (`isLowerBound`: at least). The notice goes out when the alert is on, the figure reaches `levelGB`
    /// and the last scan did not already (once per episode). A scan under the level ends the episode. Switched off, it does nothing.
    ///
    /// `mayFire` false is a figure the user's own scan or clean left (AL1: only a scheduled scan notifies): it can end an episode, by
    /// being under the level, and never start one.
    ///
    /// `bytes` is what starts ticked, so cleaning it ends the episode; `found` is everything the scan found, for the notice's words alone.
    mutating func scanFinished(bytes: UInt64, isLowerBound: Bool, found: CleanFound? = nil, on: Bool, levelGB: Int,
                               mayFire: Bool = true) -> AlertNotice? {
        guard on else { return nil }
        guard bytes >= UInt64(max(levelGB, 0)) * Self.gigabyte else {
            scanFired = false
            return nil
        }
        guard mayFire, !scanFired else { return nil }
        scanFired = true
        return AlertCopy.scanNotice(bytes: bytes, isLowerBound: isLowerBound, found: found)
    }

    /// Switching the alert off forgets its episode, so switching it on with space still found notifies once.
    mutating func forgetScan() { scanFired = false }

    /// A scan episode that fired before a relaunch stays fired.
    mutating func restoreScan(fired: Bool) { scanFired = fired }

    /// The size a figure in GB means: the app's decimal bytes (`ResourceFormat`), as the figure on the Alerts row is read.
    static let gigabyte: UInt64 = 1_000_000_000

    /// Run-out episodes that fired before a relaunch stay fired, so the same episode does not notify again (AC-A3).
    mutating func restore(_ episodes: [RunOutEpisode], at now: Date) {
        for episode in episodes where episode.resetsAt > now {
            let id = Self.id(.limitRunOut, episode.subject)
            subjects[id] = Subject(fired: true, lastSeen: now)
            runOutWindows[id] = episode
        }
    }

    private static func id(_ kind: AlertKind, _ subject: String) -> String { subject.isEmpty ? kind.rawValue : "\(kind.rawValue).\(subject)" }

    /// Every episode that has fired and not ended, and which of them has told its step up to critical (T6, T13). A run-out is left
    /// to `runOutsFired`, which keeps its window's reset: brought back here without it, a window that reset meanwhile would hold the
    /// next window's run-out as already told.
    var fired: FiredEpisodes {
        let kept = subjects.filter { !$0.key.hasPrefix("\(AlertKind.limitRunOut.rawValue).") }
        return FiredEpisodes(ids: kept.filter(\.value.fired).keys.sorted(), critical: kept.filter(\.value.criticalFired).keys.sorted())
    }

    /// Episodes that fired before a relaunch stay fired (T6): the same full disk, busy CPU or low limit is told once.
    mutating func restore(fired: FiredEpisodes, at now: Date) {
        for id in fired.ids where subjects[id] == nil {
            subjects[id] = Subject(fired: true, criticalFired: fired.critical.contains(id), lastSeen: now, restoredAt: now)
        }
    }

    /// `Memory alert at` moved. Now at critical only: an episode told at warning ends, so critical is still told. Now at warning too: one told
    /// at critical has no step up left to tell.
    private mutating func memoryLevelChanged() {
        let id = Self.id(.memoryCritical, "")
        guard let subject = subjects[id], subject.fired else { return }
        if tuning.memoryAtWarning {
            subjects[id]?.criticalFired = true
        } else if !subject.criticalFired {
            subjects[id] = nil
        }
    }

    /// The notices the readings call for now, for the alerts that are on, at their levels. An alert switched off forgets its episode, so
    /// switching it on while the reading is at its level notifies once.
    mutating func evaluate(_ readings: AlertReadings, on: Set<AlertKind>, levels: [AlertKind: Int], at now: Date) -> [AlertNotice] {
        var notices: [AlertNotice] = []
        var seen = Set<String>()
        func check(_ kind: AlertKind, _ subject: String = "", atLevel: Bool?, critical: Bool = false, limit: AlertReadings.Limit? = nil) {
            let id = Self.id(kind, subject)
            seen.insert(id)
            switch observe(id, atLevel: atLevel, critical: critical, hold: kind == .cpuMaxed ? tuning.cpuHold : 0, at: now) {
            case .none: break
            case .start: notices.append(AlertCopy.notice(kind, subject: subject, readings: readings, limit: limit, at: now, tuning: tuning))
            case .stepUp: notices.append(AlertCopy.notice(kind, subject: subject, readings: readings, limit: limit, at: now, stepUp: true, tuning: tuning))
            }
        }
        func level(_ kind: AlertKind) -> Double {
            guard let spec = kind.level else { return 0 }
            return Double(spec.clamped(levels[kind] ?? spec.standard))
        }
        for kind in AlertKind.allCases where on.contains(kind) {
            switch kind {
            case .diskFull:
                let full: Bool? = if let used = readings.diskUsed, let total = readings.diskTotal, total > 0 {
                    Double(used) / Double(total) * 100 >= level(kind)
                } else { nil }
                check(kind, atLevel: full)
            case .limitLow:
                for limit in readings.limits {
                    // A window past its reset is the next period, which starts empty: under the level.
                    let low = limit.resetsAt > now && 100 - limit.usedPercent <= level(kind)
                    let spent = low && Int(max(0, 100 - limit.usedPercent).rounded()) == 0
                    check(kind, "\(limit.tool.rawValue).\(limit.minutes)", atLevel: low, critical: spent, limit: limit)
                }
            case .cpuMaxed:
                check(kind, atLevel: readings.cpu.map { $0 >= level(kind) })
            case .memoryCritical:
                let critical = readings.memoryPressure == .critical
                // Only an episode that can start at "warning" has a step up to tell.
                check(kind, atLevel: readings.memoryPressure.map { critical || tuning.memoryAtWarning && $0 == .warning },
                      critical: tuning.memoryAtWarning && critical)
            case .hot:
                check(kind, atLevel: readings.thermal >= .serious, critical: readings.thermal == .critical)
            case .scheduledScan, .lowSpace:
                // Fed by `scanFinished` and `LowSpaceWatch`, once per scan, not by the record's ticks.
                break
            case .limitRunOut:
                for limit in readings.limits {
                    let window = RunOutEpisode(tool: limit.tool, minutes: limit.minutes, resetsAt: limit.resetsAt)
                    let id = Self.id(kind, window.subject)
                    if let known = runOutWindows[id], window.resetsAt.timeIntervalSince(known.resetsAt) > LimitHistory.sameWindowTolerance {
                        subjects[id] = nil
                    }
                    runOutWindows[id] = window
                    check(kind, window.subject, atLevel: limit.forecast.atLevel, limit: limit)
                }
            }
        }
        // A fired run-out episode outlives a tick without its window (the first ticks after a launch come before the first limits
        // read, a tool switched off and on) until its window resets; every other subject not read this tick is forgotten.
        let keepsRunOuts = on.contains(.limitRunOut)
        subjects = subjects.filter { id, subject in
            seen.contains(id) || keepsRunOuts && subject.fired && (runOutWindows[id].map { $0.resetsAt > now } ?? false)
                || subject.restoredAt.map { now.timeIntervalSince($0) < tuning.normalFor } ?? false
        }
        runOutWindows = runOutWindows.filter { subjects[$0.key] != nil }
        return notices
    }

    /// One reading of one subject: whether its episode starts now, steps up to critical now, or neither. An unknown reading (`nil`)
    /// changes nothing.
    private mutating func observe(_ id: String, atLevel: Bool?, critical: Bool, hold: TimeInterval, at now: Date) -> Fire {
        var subject = subjects[id] ?? Subject(lastSeen: now)
        defer { subjects[id] = subject }
        guard let atLevel else { return .none }
        subject.restoredAt = nil
        if now.timeIntervalSince(subject.lastSeen) > Self.gap {
            subject.atLevelSince = nil
            subject.normalSince = nil
        }
        subject.lastSeen = now
        if atLevel {
            subject.normalSince = nil
            let since = subject.atLevelSince ?? now
            subject.atLevelSince = since
            if subject.fired {
                guard critical, !subject.criticalFired else { return .none }
                subject.criticalFired = true
                return .stepUp
            }
            guard now.timeIntervalSince(since) >= hold else { return .none }
            subject.fired = true
            subject.criticalFired = critical
            return .start
        }
        subject.atLevelSince = nil
        guard subject.fired else { return .none }
        let since = subject.normalSince ?? now
        subject.normalSince = since
        if now.timeIntervalSince(since) >= tuning.normalFor {
            subject.fired = false
            subject.criticalFired = false
            subject.normalSince = nil
        }
        return .none
    }
}

/// The episodes that have fired and not ended, as kept across a relaunch (menubar-toasts T6): their subjects, and those whose step up to
/// critical was told (T13).
struct FiredEpisodes: Equatable, Sendable, Codable {
    var ids: [String] = []
    var critical: [String] = []
}

/// Where fired episodes outlive a relaunch while the toasts are on (T6).
struct FiredEpisodeStore {
    static let key = "alerts.firedEpisodes"
    let defaults: UserDefaults

    func load() -> FiredEpisodes {
        guard let data = defaults.data(forKey: Self.key), let stored = try? JSONDecoder().decode(FiredEpisodes.self, from: data) else {
            return FiredEpisodes()
        }
        return stored
    }

    func save(_ fired: FiredEpisodes) {
        if fired.ids.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else if let data = try? JSONEncoder().encode(fired) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
