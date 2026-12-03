import Foundation

/// One notification per episode (AL3): an alert fires when its reading reaches the level
/// (CPU after 5 minutes at or above it) and not again until the reading has been back under the level for 10 minutes. Pure: the caller
/// hands it the readings and the time, and posts what it returns. In memory only, so a relaunch starts every alert afresh, except a
/// fired run-out episode, which the caller keeps through `runOutsFired` and `restore(_:at:)` (AC-A3).
struct AlertEpisodes: Sendable {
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
        var lastSeen: Date
    }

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

    /// CA2/AL1: the scan alert's episode. A scheduled scan is a reading taken a week or more after the last, far over the 10 minutes of
    /// normal that end an episode (AL3), so one scan under the level ends it and the next scan at the level notifies again.
    private(set) var scanFired = false

    /// A scheduled scan found `bytes` (`isLowerBound`: at least). The notice goes out when the alert is on, the figure reaches `levelGB`
    /// and the last scan did not already (once per episode). A scan under the level ends the episode. Switched off, it does nothing.
    ///
    /// `mayFire` false is a figure the user's own scan or clean left (AL1: only a scheduled scan notifies): it can end an episode, by
    /// being under the level, and never start one.
    mutating func scanFinished(bytes: UInt64, isLowerBound: Bool, on: Bool, levelGB: Int, mayFire: Bool = true) -> AlertNotice? {
        guard on else { return nil }
        guard bytes >= UInt64(max(levelGB, 0)) * Self.gigabyte else {
            scanFired = false
            return nil
        }
        guard mayFire, !scanFired else { return nil }
        scanFired = true
        return AlertCopy.scanNotice(bytes: bytes, isLowerBound: isLowerBound)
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

    /// The notices the readings call for now, for the alerts that are on, at their levels. An alert switched off forgets its episode, so
    /// switching it on while the reading is at its level notifies once.
    mutating func evaluate(_ readings: AlertReadings, on: Set<AlertKind>, levels: [AlertKind: Int], at now: Date) -> [AlertNotice] {
        var notices: [AlertNotice] = []
        var seen = Set<String>()
        func check(_ kind: AlertKind, _ subject: String = "", atLevel: Bool?, limit: AlertReadings.Limit? = nil) {
            let id = Self.id(kind, subject)
            seen.insert(id)
            if observe(id, atLevel: atLevel, hold: kind.holds, at: now) {
                notices.append(AlertCopy.notice(kind, subject: subject, readings: readings, limit: limit, at: now))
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
                    check(kind, "\(limit.tool.rawValue).\(limit.minutes)", atLevel: low, limit: limit)
                }
            case .cpuMaxed:
                check(kind, atLevel: readings.cpu.map { $0 >= level(kind) })
            case .memoryCritical:
                check(kind, atLevel: readings.memoryPressure.map { $0 == .critical })
            case .hot:
                check(kind, atLevel: readings.thermal >= .serious)
            case .scheduledScan:
                // Fed by `scanFinished`, once per scan, not by the record's ticks.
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
        }
        runOutWindows = runOutWindows.filter { subjects[$0.key] != nil }
        return notices
    }

    /// One reading of one subject; true when a notification goes out now. An unknown reading (`nil`) changes nothing.
    private mutating func observe(_ id: String, atLevel: Bool?, hold: TimeInterval, at now: Date) -> Bool {
        var subject = subjects[id] ?? Subject(lastSeen: now)
        defer { subjects[id] = subject }
        guard let atLevel else { return false }
        if now.timeIntervalSince(subject.lastSeen) > Self.gap {
            subject.atLevelSince = nil
            subject.normalSince = nil
        }
        subject.lastSeen = now
        if atLevel {
            subject.normalSince = nil
            let since = subject.atLevelSince ?? now
            subject.atLevelSince = since
            guard !subject.fired, now.timeIntervalSince(since) >= hold else { return false }
            subject.fired = true
            return true
        }
        subject.atLevelSince = nil
        guard subject.fired else { return false }
        let since = subject.normalSince ?? now
        subject.normalSince = since
        if now.timeIntervalSince(since) >= Self.normalFor {
            subject.fired = false
            subject.normalSince = nil
        }
        return false
    }
}
