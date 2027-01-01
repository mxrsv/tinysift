import Foundation

// What Settings › Alerts lets the person tune beside each alert's own switch and level (Settings spec S6, S18, S23). Logic only: no view.
//
// Public API
//   AlertTuning       how long CPU stays high, how long normal ends an episode, whether memory alerts at "warning"
//   AlertMute         Pause all alerts and quiet hours: whether an alert may say anything now
//   WarningLevels     where CPU and the startup disk turn amber, always under the level that turns them red

struct AlertTuning: Equatable, Sendable {
    static let cpuMinutesChoices = [1, 5, 15]
    static let againMinutesChoices = [10, 30, 60]
    static let standard = AlertTuning()

    var cpuMinutes = Int(AlertEpisodes.cpuHold / 60)
    var againMinutes = Int(AlertEpisodes.normalFor / 60)
    var memoryAtWarning = false

    var cpuHold: TimeInterval { TimeInterval(cpuMinutes * 60) }
    var normalFor: TimeInterval { TimeInterval(againMinutes * 60) }

    /// `5 minutes`, `1 minute`.
    static func words(_ minutes: Int) -> String { minutes == 1 ? "1 minute" : "\(minutes) minutes" }

    /// The alert's name on its row and in its notice, with what this tuning changes in it.
    func title(_ kind: AlertKind) -> String {
        switch kind {
        case .cpuMaxed: "CPU maxed out for \(Self.words(cpuMinutes))"
        case .memoryCritical where memoryAtWarning: "Memory pressure high"
        default: kind.title
        }
    }

    /// The same in a notice: memory at critical says critical, also where the alert starts at warning.
    func title(_ kind: AlertKind, readings: AlertReadings) -> String {
        kind == .memoryCritical && readings.memoryPressure == .critical ? kind.title : title(kind)
    }
}

/// S23, S18: while this mutes, an alert posts no notification and drops no toast; its episode still counts as told, so nothing arrives in
/// a burst afterwards. What the app draws (the board's disk chip, colours) does not change.
struct AlertMute: Equatable, Sendable {
    static let standardFrom = 22
    static let standardTo = 7

    var paused = false
    /// Quiet from this hour to that one, over midnight when `from` is the later; nil without quiet hours.
    var quiet: Hours?

    struct Hours: Equatable, Sendable {
        var from: Int
        var to: Int

        func holds(hour: Int) -> Bool { from < to ? (from..<to).contains(hour) : hour >= from || hour < to }
    }

    func mutes(at now: Date, calendar: Calendar = .current) -> Bool {
        paused || quiet?.holds(hour: calendar.component(.hour, from: now)) == true
    }
}

/// S6: where CPU and the startup disk turn amber.
struct WarningLevels: Equatable, Sendable {
    static let cpuRange = 50...89
    static let diskRange = 70...94
    static let standard = WarningLevels()

    /// Percent of all cores.
    var cpu = 70
    /// Percent of the startup disk used.
    var disk = 85

    /// The choices a warning has under its alert's level: it stops one below it.
    static func spec(for kind: AlertKind, under critical: Int) -> AlertLevel? {
        switch kind {
        case .cpuMaxed: spec(cpuRange, standard.cpu, "%", under: critical)
        case .diskFull: spec(diskRange, standard.disk, "% used", under: critical)
        case .limitLow, .memoryCritical, .hot, .limitRunOut, .scheduledScan, .lowSpace: nil
        }
    }

    private static func spec(_ range: ClosedRange<Int>, _ standard: Int, _ unit: String, under critical: Int) -> AlertLevel {
        let top = max(range.lowerBound, min(range.upperBound, critical - 1))
        return AlertLevel(range: range.lowerBound...top, standard: min(standard, top), unit: unit)
    }

    /// An alert's level stops one above its warning.
    func alertSpec(for kind: AlertKind) -> AlertLevel? {
        guard let spec = kind.level, let warning = self[kind] else { return kind.level }
        let bottom = min(spec.range.upperBound, max(spec.range.lowerBound, warning + 1))
        return AlertLevel(range: bottom...spec.range.upperBound, standard: max(spec.standard, bottom), unit: spec.unit)
    }

    subscript(kind: AlertKind) -> Int? {
        switch kind {
        case .cpuMaxed: cpu
        case .diskFull: disk
        case .limitLow, .memoryCritical, .hot, .limitRunOut, .scheduledScan, .lowSpace: nil
        }
    }
}

/// The words of Settings › Alerts' own options.
enum AlertTuningCopy {
    static let all = "All alerts"
    static let pause = "Pause all alerts"
    static let pauseNote = "No notification, and nothing under the menu bar item. The board still shows what needs attention."
    static let quiet = "Quiet hours"
    static let quietNote = "An alert that comes in these hours is dropped, not kept for later."
    static let quietFrom = "Quiet from"
    static let quietTo = "Quiet until"
    static let timing = "When to alert"
    static let cpuHold = "CPU stays high for"
    static let again = "Alert again after normal for"
    static let memory = "Memory alert at"
    static let memoryWarning = "Warning"
    static let memoryCritical = "Critical"
    static let warnings = "Turn orange at"
    static let cpuWarning = "CPU warning at"
    static let diskWarning = "Disk warning at"
    static let warningsNote = "Shown in color and as a warning in the menu bar popover. No notification."

    /// Under a `Notify` switch outside the Alerts page: why it may say nothing.
    static func held(_ mute: AlertMute) -> String? {
        if mute.paused { return "All alerts are paused in Settings › Alerts." }
        return mute.quiet.map { "Not during quiet hours, \(ScanScheduleCopy.clock($0.from)) to \(ScanScheduleCopy.clock($0.to))." }
    }

    static func minutes(_ value: Int) -> String { "\(value) min" }
}

/// The words Settings › Alerts and Settings › Clean's `Scan automatically` share.
enum AlertsCopy {
    static let turnedOff = "Notifications are turned off for TinySift in macOS."
    static let toastsTitle = "Show alerts under the menu bar item"
    static let toastsNote = "Each alert below shows once under TinySift’s menu bar item, even when it doesn’t notify. Click it to open its reading."
}
